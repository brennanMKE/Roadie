/// Consumer side of the always-on mono ring, at display rate (main actor in the app): the mono twin of
/// `StereoFeedReader`. Each `read` returns the samples that played since the previous one, paced by elapsed time a
/// delivery behind the write head, so a visualizer fed once per tick sees smooth audio although the tap delivers
/// ~100 ms bursts. It has its own cursor, so it never disturbs `AnalyzerTap.frame(elapsed:)`.
public final class MonoFeedReader {
    public static let maxFrames = 4_096
    /// Frames returned by the first read after a reset.
    public static let window = 1_024

    private let tap: AnalyzerTap
    private var cursor: VisReadCursor
    private var lastEnd: Int?
    private var lastRate: Double = 0
    private let buffer: UnsafeMutablePointer<Float>

    public init(tap: AnalyzerTap) {
        self.tap = tap
        let ring = tap.ring
        cursor = VisReadCursor(window: Self.window, readable: ring.capacity - ring.maxChunk)
        buffer = .allocate(capacity: Self.maxFrames)
        buffer.initialize(repeating: 0, count: Self.maxFrames)
    }

    deinit { buffer.deallocate() }

    /// nil until a window's worth has flowed, or when nothing new played (paused, stopped, stalled).
    /// The returned pointer is valid until the next `read`. One channel.
    public func read(elapsed dt: Double) -> (samples: UnsafeBufferPointer<Float>, frames: Int, sampleRate: Double)? {
        let rate = tap.sampleRate
        if rate != lastRate {
            reset()
            lastRate = rate
        }
        guard rate > 0 else { return nil }
        let ring = tap.ring
        guard let end = cursor.next(writeCount: ring.writeCount, elapsed: dt, sampleRate: rate) else { return nil }
        if let lastEnd, end <= lastEnd { return nil }
        // A jump past maxFrames (the main thread stalled) keeps just the newest frames: re-lag, never replay.
        let count = min(end - (lastEnd ?? end - Self.window), Self.maxFrames)
        guard ring.copy(count: count, endingAt: end, into: buffer) else { return nil }
        lastEnd = end
        return (UnsafeBufferPointer(start: buffer, count: count), count, rate)
    }

    public func reset() {
        cursor.reset()
        lastEnd = nil
    }
}
