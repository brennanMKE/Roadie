#if DEBUG
import AVFoundation
import AudioCore
import Foundation

/// The UI tests' Internet radio station (#0282): any URL answers with a local mp3 looped forever, paced at its byte
/// rate, with an ICY title every `metaInterval` audio bytes that changes every two seconds. Never touches the network.
final class FixtureLiveSourceOpener: LiveSourceOpening, @unchecked Sendable {
    static let metaInterval = 8000
    let audio: URL
    private let lock = NSLock()
    private var openCount = 0

    init(audio: URL) {
        self.audio = audio
    }

    /// Connections opened so far (the probe's `live.opens`).
    var opens: Int { lock.withLock { openCount } }

    func open(_ url: URL) async throws -> any LiveByteSource {
        lock.withLock { openCount += 1 }
        let data = try Data(contentsOf: audio)
        let frames = Self.strippingID3(data)
        guard !frames.isEmpty else { throw URLError(.cannotDecodeContentData) }
        let info = LiveStreamInfo(
            url: url, contentType: "audio/mpeg", codec: .mp3, metaInterval: Self.metaInterval,
            name: "Roadie Test Radio", bitrateKbps: 128, genre: "Test")
        return FixtureLiveSource(info: info, audio: frames, bytesPerSecond: Self.byteRate(of: audio, size: frames.count))
    }

    /// The file's bytes per second of audio (size ÷ duration); 128 kbps when the duration can't be read.
    static func byteRate(of url: URL, size: Int) -> Int {
        guard let file = try? AVAudioFile(forReading: url), file.fileFormat.sampleRate > 0 else { return 16_000 }
        let seconds = Double(file.length) / file.fileFormat.sampleRate
        guard seconds > 0.5 else { return 16_000 }
        return max(Int(Double(size) / seconds), 1000)
    }

    /// The mp3 frames alone: a leading ID3v2 tag and a trailing ID3v1 `TAG` would make the parser resync mid-stream.
    static func strippingID3(_ data: Data) -> Data {
        var bytes = Data(data)
        if bytes.count > 10, bytes.starts(with: Array("ID3".utf8)) {
            let b = Array(bytes.prefix(10))
            let size = Int(b[6] & 0x7F) << 21 | Int(b[7] & 0x7F) << 14 | Int(b[8] & 0x7F) << 7 | Int(b[9] & 0x7F)
            let footer = b[5] & 0x10 != 0 ? 10 : 0
            let total = 10 + size + footer
            bytes = total < bytes.count ? Data(bytes.dropFirst(total)) : Data()
        }
        if bytes.count > 128, bytes.suffix(128).starts(with: Array("TAG".utf8)) {
            bytes = Data(bytes.dropLast(128))
        }
        return bytes
    }
}

/// One fixture connection: the first three seconds at once (so the preroll fills), then 0.1 s slices.
final class FixtureLiveSource: LiveByteSource, @unchecked Sendable {
    let info: LiveStreamInfo
    let bytes: AsyncThrowingStream<Data, any Error>
    private let task: Task<Void, Never>

    init(info: LiveStreamInfo, audio: Data, bytesPerSecond: Int) {
        self.info = info
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self)
        bytes = stream
        let metaInterval = info.metaInterval ?? FixtureLiveSourceOpener.metaInterval
        let task = Task.detached {
            let start = Date()
            var audioOffset = 0
            var untilMeta = metaInterval
            func next(_ count: Int) -> Data {
                var out = Data()
                var remaining = count
                while remaining > 0 {
                    let take = min(remaining, untilMeta, audio.count - audioOffset)
                    out.append(audio[audio.startIndex + audioOffset ..< audio.startIndex + audioOffset + take])
                    audioOffset = (audioOffset + take) % audio.count
                    untilMeta -= take
                    remaining -= take
                    if untilMeta == 0 {
                        let song = 1 + Int(Date().timeIntervalSince(start)) / 2
                        out.append(ICYMetadata.block(streamTitle: "Roadie Test - Song \(song)"))
                        untilMeta = metaInterval
                    }
                }
                return out
            }
            continuation.yield(next(bytesPerSecond * 3))
            let slice = max(bytesPerSecond / 10, 1)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { break }
                continuation.yield(next(slice))
            }
            continuation.finish()
        }
        self.task = task
        continuation.onTermination = { _ in task.cancel() }
    }

    func cancel() {
        task.cancel()
    }
}

/// UI and unit tests without the fixture: a stream fails at once instead of reaching the network.
struct OfflineLiveSourceOpener: LiveSourceOpening {
    func open(_ url: URL) async throws -> any LiveByteSource {
        throw URLError(.notConnectedToInternet)
    }
}
#endif
