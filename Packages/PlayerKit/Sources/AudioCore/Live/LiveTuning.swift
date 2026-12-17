import Foundation

/// The numbers live playback uses (#0281), grouped so tests can shrink them.
public struct LiveTuning: Sendable {
    public var prerollSeconds: TimeInterval = 2
    public var resumeSeconds: TimeInterval = 1
    public var windowBuffers = 8
    public var bufferSeconds: TimeInterval = 0.25
    public var requestTimeout: TimeInterval = 10
    public var drift = LiveDriftPolicy()
    public var reconnect = LiveReconnectPolicy()

    public init() {}
}
