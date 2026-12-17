import AudioToolbox
import Foundation

/// Which decoder a stream's bytes need (#0281).
public enum LiveCodecHint: Equatable, Sendable {
    case mp3
    case adts
    /// Unknown: `AudioFileStream` guesses from the bytes.
    case sniff

    /// "MP3" / "AAC" for File Info; nil when unknown (#0282).
    public var displayName: String? {
        switch self {
        case .mp3: "MP3"
        case .adts: "AAC"
        case .sniff: nil
        }
    }

    public var fileTypeID: AudioFileTypeID {
        switch self {
        case .mp3: kAudioFileMP3Type
        case .adts: kAudioFileAAC_ADTSType
        case .sniff: 0
        }
    }
}

/// Tells audio from playlists and follows PLS/M3U to the stream URLs inside (#0281, design §3.2).
public enum LiveURLResolution {
    public static let maxDepth = 4
    public static let maxEntries = 8
    public static let maxPlaylistBytes = 65_536

    public enum Kind: Equatable, Sendable {
        case audio(LiveCodecHint)
        case playlist
        case refused(LiveError)
    }

    private static let playlistExtensions: Set<String> = ["pls", "m3u", "m3u8"]
    private static let playlistTypes: Set<String> = [
        "audio/x-scpls", "audio/x-mpegurl", "audio/mpegurl", "application/vnd.apple.mpegurl", "application/x-mpegurl",
    ]
    private static let oggTypes: Set<String> = ["audio/ogg", "application/ogg", "audio/opus"]
    private static let mp3Types: Set<String> = ["audio/mpeg", "audio/mp3", "audio/mpeg3"]
    private static let adtsTypes: Set<String> = ["audio/aac", "audio/aacp", "audio/x-aac"]

    /// The media type, lower-cased, without parameters.
    static func mediaType(_ contentType: String?) -> String? {
        guard let contentType else { return nil }
        let type = contentType.split(separator: ";", maxSplits: 1).first.map(String.init) ?? contentType
        let trimmed = type.trimmingCharacters(in: .whitespaces).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func classify(url: URL, contentType: String?) -> Kind {
        let type = mediaType(contentType)
        if playlistExtensions.contains(url.pathExtension.lowercased()) || type.map(playlistTypes.contains) == true {
            return .playlist
        }
        if let type, oggTypes.contains(type) { return .refused(.oggUnsupported) }
        return .audio(codecHint(contentType: contentType))
    }

    public static func codecHint(contentType: String?) -> LiveCodecHint {
        guard let type = mediaType(contentType) else { return .sniff }
        if mp3Types.contains(type) { return .mp3 }
        if adtsTypes.contains(type) { return .adts }
        return .sniff
    }

    /// The http(s) stream URLs a playlist names, in order, at most `maxEntries`.
    public static func streamURLs(fromPlaylist body: Data, url: URL) throws -> [URL] {
        guard body.count <= maxPlaylistBytes else { throw LiveError.playlistTooLarge }
        let text = PlaylistFile.decode(body, pathExtension: url.pathExtension)
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        if lines.contains(where: { $0.uppercased().hasPrefix("#EXTM3U") })
            && lines.contains(where: { $0.uppercased().hasPrefix("#EXT-X-") }) {
            throw LiveError.hlsUnsupported
        }
        let entries = PlaylistFile.parse(
            body, format: PlaylistFile.format(for: url, data: body), pathExtension: url.pathExtension)
        var urls: [URL] = []
        for entry in entries {
            guard let resolved = URL(string: entry.location, relativeTo: url)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(), scheme == "http" || scheme == "https" else { continue }
            urls.append(resolved)
            if urls.count == maxEntries { break }
        }
        guard !urls.isEmpty else { throw LiveError.noStreamsInPlaylist }
        return urls
    }
}
