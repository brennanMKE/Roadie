import AVFoundation
import Foundation

public struct Track: Identifiable, Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        /// A local file. QueueStore drops kinds it does not know.
        case file(URL)
        /// An Internet radio stream: endless, forward-only, played by `Player+Live` (#0281).
        case stream(URL)

        /// The stream's URL; nil for a file.
        public var streamURL: URL? {
            if case .stream(let url) = self { return url }
            return nil
        }

        public var isStream: Bool { streamURL != nil }
    }

    /// Per queue entry, so the same file can be queued twice.
    public let id: UUID
    public var title: String
    public var artist: String
    public var album: String?
    public var duration: TimeInterval
    /// kbps
    public var bitrate: Int?
    /// Hz
    public var sampleRate: Double?
    public var channels: Int?
    public var source: Source

    public init(
        id: UUID = UUID(),
        title: String,
        artist: String,
        album: String? = nil,
        duration: TimeInterval,
        bitrate: Int? = nil,
        sampleRate: Double? = nil,
        channels: Int? = nil,
        source: Source
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.channels = channels
        self.source = source
    }
}

extension Track {
    /// An Internet radio stream track (#0282): no artist, no duration.
    public static func stream(_ url: URL, title: String) -> Track {
        Track(title: title, artist: "", duration: 0, source: .stream(url))
    }

    /// Minimal local-file constructor: title is the file name, artist is empty, and
    /// duration / sample rate / channels come from `AVAudioFile`.
    public static func file(at url: URL) throws -> Track {
        let file = try AVAudioFile(forReading: url)
        let format = file.fileFormat
        let rate = format.sampleRate
        return Track(
            title: url.deletingPathExtension().lastPathComponent,
            artist: "",
            duration: rate > 0 ? Double(file.length) / rate : 0,
            sampleRate: rate,
            channels: Int(format.channelCount),
            source: .file(url)
        )
    }
}
