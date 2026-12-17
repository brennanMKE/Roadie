import Foundation

/// What the system should show right now. Plain data so the mapping stays unit-testable.
public struct NowPlayingSnapshot: Sendable, Equatable {
    public var title: String
    public var artist: String
    public var album: String?
    public var duration: TimeInterval
    public var elapsed: TimeInterval
    public var state: PlaybackState
    /// An Internet radio stream: no duration, no scrubber (#0282).
    public var isLiveStream: Bool

    public init(
        title: String, artist: String, album: String? = nil,
        duration: TimeInterval, elapsed: TimeInterval, state: PlaybackState, isLiveStream: Bool = false
    ) {
        self.isLiveStream = isLiveStream
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsed = elapsed
        self.state = state
    }
}

extension NowPlayingSnapshot {
    /// A queue track's snapshot. A stream shows its StreamTitle (else the station) as the title and the station as
    /// the artist once there is a StreamTitle (#0282).
    public static func forTrack(
        _ track: Track, liveMetadata: LiveMetadata?, elapsed: TimeInterval, state: PlaybackState
    ) -> NowPlayingSnapshot {
        guard track.source.isStream else {
            return NowPlayingSnapshot(
                title: track.title, artist: track.artist, album: track.album,
                duration: track.duration, elapsed: elapsed, state: state)
        }
        let streamTitle = liveMetadata?.streamTitle
        return NowPlayingSnapshot(
            title: streamTitle ?? track.title, artist: streamTitle == nil ? "" : track.title,
            duration: 0, elapsed: elapsed, state: state, isLiveStream: true)
    }
}

extension PlaybackState: Equatable {}
