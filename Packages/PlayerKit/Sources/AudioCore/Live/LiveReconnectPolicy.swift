import Foundation

/// When to reconnect a live stream that dropped while playing (#0281, design §3.3): after 1, 2, 4, 8 and 15 s,
/// then give up; at once on a permanent error.
public struct LiveReconnectPolicy: Sendable {
    public enum Decision: Equatable, Sendable {
        case retry(after: TimeInterval)
        case giveUp
    }

    public var delays: [TimeInterval] = [1, 2, 4, 8, 15]
    public private(set) var failures = 0

    public init() {}

    public mutating func failed(_ error: any Error) -> Decision {
        if let live = error as? LiveError, live.isPermanent { return .giveUp }
        failures += 1
        guard failures <= delays.count else { return .giveUp }
        return .retry(after: delays[failures - 1])
    }

    /// Audio decoded on a new connection: the backoff starts over.
    public mutating func connected() { failures = 0 }
}
