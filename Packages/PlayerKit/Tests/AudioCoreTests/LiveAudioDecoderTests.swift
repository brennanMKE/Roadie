import AVFoundation
import AudioToolbox
import Foundation
import PlayerKitTestFixtures
import Testing
@testable import AudioCore

@Suite struct LiveAudioDecoderTests {
    static let stereo44 = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    /// Feeds `data` in `chunk`-byte pieces; returns every buffer, flush included.
    static func decode(
        _ data: Data, hint: LiveCodecHint, chunk: Int, format: AVAudioFormat = stereo44
    ) throws -> (frames: Int, buffers: [AVAudioPCMBuffer], decoder: LiveAudioDecoder) {
        let decoder = try LiveAudioDecoder(
            hint: hint, outputFormat: format, bufferFrames: AVAudioFrameCount(format.sampleRate / 4))
        var buffers: [AVAudioPCMBuffer] = []
        var offset = 0
        while offset < data.count {
            let end = min(offset + chunk, data.count)
            buffers += try decoder.feed(data.subdata(in: offset..<end))
            offset = end
        }
        buffers += decoder.flush()
        return (buffers.reduce(0) { $0 + Int($1.frameLength) }, buffers, decoder)
    }

    static func peak(_ buffers: [AVAudioPCMBuffer], channel: Int) -> Float {
        var peak: Float = 0
        for buffer in buffers {
            let samples = buffer.floatChannelData![channel]
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(samples[i])) }
        }
        return peak
    }

    @Test func decodesMP3InOddChunkSizes() throws {
        let mp3 = LiveFixtures.mp3Audio
        var counts: [Int] = []
        for chunk in [1, 7, 417, 4096] {
            let result = try Self.decode(mp3, hint: .mp3, chunk: chunk)
            counts.append(result.frames)
            #expect(abs(Double(result.frames) - 2.5 * 44_100) <= 3 * 1152, "chunk \(chunk): \(result.frames) frames")
            #expect(Self.peak(result.buffers, channel: 0) > 0.1)
        }
        #expect(counts.max()! - counts.min()! <= 1152, "\(counts)")
    }

    @Test func decodesADTSAAC() throws {
        let result = try Self.decode(LiveFixtures.adtsAudio, hint: .adts, chunk: 1000)
        #expect(abs(Double(result.frames) - 2.5 * 44_100) <= 3 * 1024, "\(result.frames) frames")
        #expect(Self.peak(result.buffers, channel: 0) > 0.1)
        #expect(Self.peak(result.buffers, channel: 1) > 0.1)
    }

    @Test func convertsToTheGraphRate() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let result = try Self.decode(LiveFixtures.mp3Audio, hint: .mp3, chunk: 4096, format: format)
        #expect(result.buffers.allSatisfy { $0.format.sampleRate == 48_000 })
        #expect(abs(Double(result.frames) - 2.5 * 48_000) <= 3 * 1254, "\(result.frames) frames")
    }

    @Test func upmixesMonoToStereo() throws {
        let dir = try ProgressiveFixtures.makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "mono.aac")
        try Self.writeMonoADTS(to: url, seconds: 1)
        let result = try Self.decode(try Data(contentsOf: url), hint: .adts, chunk: 333)
        #expect(result.decoder.sourceFormat?.channels == 1)
        #expect(result.frames > 40_000)
        #expect(Self.peak(result.buffers, channel: 0) > 0.1)
        #expect(Self.peak(result.buffers, channel: 1) > 0.1)
    }

    @Test func reportsTheSourceFormat() throws {
        let result = try Self.decode(LiveFixtures.mp3Audio, hint: .mp3, chunk: 4096)
        #expect(result.decoder.sourceFormat == PlaybackFormat(sampleRate: 44_100, channels: 2))
        let aac = try Self.decode(LiveFixtures.adtsAudio, hint: .adts, chunk: 4096)
        #expect(aac.decoder.sourceFormat == PlaybackFormat(sampleRate: 44_100, channels: 2))
    }

    @Test func garbageBeforeTheFormatFails() throws {
        let garbage = Data(repeating: 0, count: LiveAudioDecoder.formatSearchLimit + 8192)
        #expect(throws: LiveError.notAudio) {
            _ = try Self.decode(garbage, hint: .mp3, chunk: 4096)
        }
    }

    @Test func garbageAfterTheFormatResyncs() throws {
        let mp3 = LiveFixtures.mp3Audio
        let half = mp3.count / 2
        var data = mp3.prefix(half)
        data.append(Data(repeating: 0, count: 3000))
        data.append(Data(repeating: 0xFF, count: 7))
        data.append(mp3.suffix(from: mp3.startIndex + half + 101))
        let result = try Self.decode(Data(data), hint: .mp3, chunk: 1024)
        #expect(Double(result.frames) > 2.5 * 44_100 * 0.8, "\(result.frames) frames")
    }

    /// A mono ADTS AAC sine, written by ExtAudioFile.
    static func writeMonoADTS(to url: URL, seconds: Double) throws {
        let rate = 44_100.0
        var aac = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        var file: ExtAudioFileRef?
        var status = ExtAudioFileCreateWithURL(
            url as CFURL, kAudioFileAAC_ADTSType, &aac, nil, AudioFileFlags.eraseFile.rawValue, &file)
        guard status == noErr, let file else { throw LiveTestError() }
        defer { ExtAudioFileDispose(file) }
        let pcm = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        var client = pcm.streamDescription.pointee
        status = ExtAudioFileSetProperty(
            file, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        guard status == noErr else { throw LiveTestError() }
        let frames = Int(rate * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        let samples = buffer.floatChannelData![0]
        for i in 0..<frames { samples[i] = Float(0.5 * sin(2 * .pi * 660 * Double(i) / rate)) }
        status = ExtAudioFileWrite(file, UInt32(frames), buffer.audioBufferList)
        guard status == noErr else { throw LiveTestError() }
    }
}
