import Foundation

/// Keeps a live stream close to live (#0281): once more than `highWater` seconds wait to play, drop down to
/// `lowWater`.
public struct LiveDriftPolicy: Sendable {
    public var highWater: TimeInterval = 15
    public var lowWater: TimeInterval = 4

    public init() {}

    public func framesToDrop(queuedFrames: Int64, sampleRate: Double) -> Int64 {
        guard sampleRate > 0, Double(queuedFrames) > highWater * sampleRate else { return 0 }
        return queuedFrames - Int64(lowWater * sampleRate)
    }
}
