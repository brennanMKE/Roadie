import Foundation

/// Why a live stream (#0281) can't be played or was given up on.
public enum LiveError: Error, LocalizedError, Equatable, SourceScopedError {
    case http(status: Int)
    case oggUnsupported
    case hlsUnsupported
    case notAudio
    case noStreamsInPlaylist
    case playlistTooLarge
    case playlistTooDeep
    case unreachable(station: String)

    public var errorDescription: String? {
        switch self {
        case .http(let status): "The station answered with HTTP \(status)."
        case .oggUnsupported: "This station streams Ogg, which Roadie can't play yet."
        case .hlsUnsupported: "HLS streams aren't supported yet."
        case .notAudio: "This isn't an audio stream Roadie can play."
        case .noStreamsInPlaylist: "The station's playlist has no streams Roadie can play."
        case .playlistTooLarge: "The station's playlist is too large."
        case .playlistTooDeep: "The station's playlists point to each other too many times."
        case .unreachable(let station): "Couldn't reach \(station)."
        }
    }

    /// One station failing never stops the whole source.
    public var affectsWholeSource: Bool { false }

    /// Retrying won't help: a 4xx, a format Roadie can't play, or a broken playlist.
    public var isPermanent: Bool {
        switch self {
        case .http(let status): (400..<500).contains(status)
        case .oggUnsupported, .hlsUnsupported, .notAudio, .noStreamsInPlaylist, .playlistTooLarge, .playlistTooDeep: true
        case .unreachable: false
        }
    }
}
