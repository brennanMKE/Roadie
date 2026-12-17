import AVFoundation
import AudioToolbox
import Foundation
import os

private let log = Logger(subsystem: "co.sstools.roadie", category: "Live")

/// Decodes a live MP3 or ADTS AAC byte stream (#0281) into PCM buffers in the graph's format: `AudioFileStream`
/// finds the packets in bytes that arrive in any chunking, `AVAudioConverter` decodes them and converts the rate
/// and channels. Not thread-safe: one pump owns it.
final class LiveAudioDecoder {
    /// Bytes fed without a format before the stream is judged not to be audio.
    static let formatSearchLimit = 65_536
    /// The fewest bytes handed to `AudioFileStreamParseBytes` at once. Fed a byte at a time, the MP3 parser silently
    /// stops producing packets at the first padded frame and never recovers (#0281), and a live source can hand over
    /// tiny pieces (an ICY metadata boundary splits the audio anywhere), so bytes are staged until there are this many.
    static let minimumParseBytes = 1024

    let outputFormat: AVAudioFormat
    let bufferFrames: AVAudioFrameCount
    /// The stream's own rate and channels, once known.
    private(set) var sourceFormat: PlaybackFormat?

    private var streamID: AudioFileStreamID?
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?
    private var inputDescription: AudioStreamBasicDescription?
    private var current: AVAudioPCMBuffer?
    private var finished: [AVAudioPCMBuffer] = []
    private var bytesWithoutFormat = 0
    private var discontinuity = false
    private var staged = Data()
    private var pendingError: (any Error)?

    init(hint: LiveCodecHint, outputFormat: AVAudioFormat, bufferFrames: AVAudioFrameCount) throws {
        self.outputFormat = outputFormat
        self.bufferFrames = max(bufferFrames, 256)
        var id: AudioFileStreamID?
        let status = AudioFileStreamOpen(
            Unmanaged.passUnretained(self).toOpaque(),
            { context, stream, property, _ in
                Unmanaged<LiveAudioDecoder>.fromOpaque(context).takeUnretainedValue().propertyChanged(stream, property)
            },
            { context, bytes, packets, data, descriptions in
                Unmanaged<LiveAudioDecoder>.fromOpaque(context).takeUnretainedValue()
                    .packetsArrived(bytes: bytes, packets: packets, data: data, descriptions: descriptions)
            },
            hint.fileTypeID, &id)
        guard status == noErr, let id else { throw LiveError.notAudio }
        streamID = id
    }

    deinit {
        if let streamID { AudioFileStreamClose(streamID) }
    }

    /// Parses `audio` and returns every full output buffer it completed.
    func feed(_ audio: Data) throws -> [AVAudioPCMBuffer] {
        guard streamID != nil, !audio.isEmpty else { return [] }
        staged.append(audio)
        guard staged.count >= Self.minimumParseBytes else { return [] }
        defer { finished.removeAll() }
        try parseStaged()
        return finished
    }

    /// Parses whatever is staged and returns the rest of the audio, the partly filled buffer included.
    func flush() -> [AVAudioPCMBuffer] {
        defer {
            finished.removeAll()
            current = nil
        }
        try? parseStaged()
        if let current, current.frameLength > 0 { return finished + [current] }
        return finished
    }

    private func parseStaged() throws {
        guard let streamID, !staged.isEmpty else { return }
        let audio = staged
        staged = Data()
        let flags: AudioFileStreamParseFlags = discontinuity ? .discontinuity : []
        discontinuity = false
        let status = audio.withUnsafeBytes { raw in
            AudioFileStreamParseBytes(streamID, UInt32(raw.count), raw.baseAddress, flags)
        }
        if let pendingError {
            self.pendingError = nil
            throw pendingError
        }
        if converter == nil {
            bytesWithoutFormat += audio.count
            if status != noErr || bytesWithoutFormat > Self.formatSearchLimit { throw LiveError.notAudio }
        } else if status != noErr {
            // The parser finds the next frame sync itself; no discontinuity flag here.
            log.debug("live stream parse status \(status, privacy: .public)")
        }
    }

    // MARK: Callbacks

    private func propertyChanged(_ stream: AudioFileStreamID, _ property: AudioFileStreamPropertyID) {
        guard property == kAudioFileStreamProperty_ReadyToProducePackets else { return }
        var description = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_DataFormat, &size, &description) == noErr
        else { return }
        if let inputDescription, converter != nil, inputDescription.mSampleRate == description.mSampleRate,
           inputDescription.mChannelsPerFrame == description.mChannelsPerFrame,
           inputDescription.mFormatID == description.mFormatID {
            return
        }
        var cookieSize: UInt32 = 0
        var cookie: Data?
        if AudioFileStreamGetPropertyInfo(stream, kAudioFileStreamProperty_MagicCookieData, &cookieSize, nil) == noErr,
           cookieSize > 0 {
            var bytes = [UInt8](repeating: 0, count: Int(cookieSize))
            if AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_MagicCookieData, &cookieSize, &bytes) == noErr {
                cookie = Data(bytes.prefix(Int(cookieSize)))
            }
        }
        guard let format = AVAudioFormat(streamDescription: &description),
              let converter = AVAudioConverter(from: format, to: outputFormat) else {
            pendingError = LiveError.notAudio
            return
        }
        if let cookie { converter.magicCookie = cookie }
        self.converter = converter
        inputFormat = format
        inputDescription = description
        sourceFormat = PlaybackFormat(sampleRate: description.mSampleRate, channels: Int(description.mChannelsPerFrame))
        log.info("live stream format: \(description.mSampleRate, privacy: .public) Hz, \(description.mChannelsPerFrame, privacy: .public) ch")
    }

    private func packetsArrived(
        bytes: UInt32, packets: UInt32, data: UnsafeRawPointer, descriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?
    ) {
        guard let converter, let inputFormat, packets > 0, bytes > 0 else { return }
        var maxPacket: Int = 0
        if let descriptions {
            for i in 0..<Int(packets) { maxPacket = max(maxPacket, Int(descriptions[i].mDataByteSize)) }
        } else {
            maxPacket = Int(bytes) / Int(packets)
        }
        // The capacity must hold every byte handed over (packets may be padded, or CBR without descriptions):
        // copying more than packetCapacity × maximumPacketSize overruns the heap.
        let perPacket = max(maxPacket, (Int(bytes) + Int(packets) - 1) / Int(packets), 1)
        let compressed = AVAudioCompressedBuffer(
            format: inputFormat, packetCapacity: AVAudioPacketCount(packets), maximumPacketSize: perPacket)
        compressed.data.copyMemory(from: data, byteCount: Int(bytes))
        compressed.byteLength = bytes
        compressed.packetCount = AVAudioPacketCount(packets)
        if let descriptions, let target = compressed.packetDescriptions {
            target.update(from: descriptions, count: Int(packets))
        }
        nonisolated(unsafe) var supplied = false
        nonisolated(unsafe) let input = compressed
        while true {
            guard let scratch = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: bufferFrames) else { return }
            var error: NSError?
            let status = converter.convert(to: scratch, error: &error) { _, outStatus in
                if supplied {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                supplied = true
                outStatus.pointee = .haveData
                return input
            }
            if scratch.frameLength > 0 { append(scratch) }
            switch status {
            case .haveData:
                continue
            case .error:
                log.info("live stream decode error: \(error?.localizedDescription ?? "?", privacy: .public)")
                discontinuity = true
                return
            default:
                return
            }
        }
    }

    /// Copies `scratch` into the output buffers, `bufferFrames` each.
    private func append(_ scratch: AVAudioPCMBuffer) {
        let channels = Int(outputFormat.channelCount)
        var offset: AVAudioFrameCount = 0
        while offset < scratch.frameLength {
            if current == nil { current = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: bufferFrames) }
            guard let target = current, let source = scratch.floatChannelData, let destination = target.floatChannelData
            else { return }
            let take = min(scratch.frameLength - offset, target.frameCapacity - target.frameLength)
            for channel in 0..<channels {
                (destination[channel] + Int(target.frameLength))
                    .update(from: source[channel] + Int(offset), count: Int(take))
            }
            target.frameLength += take
            offset += take
            if target.frameLength == target.frameCapacity {
                finished.append(target)
                current = nil
            }
        }
    }
}
