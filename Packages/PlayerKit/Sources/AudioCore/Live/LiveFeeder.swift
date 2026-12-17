import AVFoundation
import Foundation
import os

private let log = Logger(subsystem: "co.sstools.roadie", category: "Live")

/// What a live feeder tells the player, from its own thread (#0281).
enum LiveFeederEvent: Sendable {
    /// The preroll is on the node.
    case started
    /// The node ran out of audio.
    case stalled
    /// Audio is flowing again after a stall.
    case resumed
    case failed(any Error)
}

/// Keeps the player node fed from a FIFO of decoded live buffers, on its own thread (#0281). Waits for
/// `prerollSeconds`, then keeps at most `windowBuffers` on the node. Refills on `.dataConsumed` (offline
/// rendering never fires `.dataPlayedBack`, and a live track never ends, so no buffer needs it). Drift: when the
/// FIFO holds more than the drift policy's high water, whole buffers are dropped from its head.
final class LiveFeeder: @unchecked Sendable {
    typealias Events = @Sendable (LiveFeederEvent) -> Void

    private let node: AVAudioPlayerNode
    private let format: AVAudioFormat
    private let tuning: LiveTuning
    private let events: Events

    private let cond = NSCondition()
    private var fifo: [AVAudioPCMBuffer] = []
    private var fifoFrames: Int64 = 0
    private var outstanding = 0
    private var scheduled: Int64 = 0
    private var dropped: Int64 = 0
    private var cancelled = false
    private var started = false
    private var stalled = false

    init(node: AVAudioPlayerNode, format: AVAudioFormat, tuning: LiveTuning, events: @escaping Events) {
        self.node = node
        self.format = format
        self.tuning = tuning
        self.events = events
    }

    // MARK: Diagnostics

    var queuedFrames: Int64 { cond.withLock { fifoFrames } }
    var framesScheduled: Int64 { cond.withLock { scheduled } }
    var droppedFrames: Int64 { cond.withLock { dropped } }
    var outstandingBuffers: Int { cond.withLock { outstanding } }
    var isStalled: Bool { cond.withLock { stalled } }

    // MARK: Lifecycle

    func start() {
        let thread = Thread { [self] in run() }
        thread.name = "Roadie.live-feeder"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func cancel() {
        cond.lock()
        cancelled = true
        fifo.removeAll()
        fifoFrames = 0
        cond.broadcast()
        cond.unlock()
    }

    /// Adds decoded buffers (any thread).
    func push(_ buffers: [AVAudioPCMBuffer]) {
        guard !buffers.isEmpty else { return }
        cond.lock()
        guard !cancelled else {
            cond.unlock()
            return
        }
        for buffer in buffers where buffer.frameLength > 0 {
            fifo.append(buffer)
            fifoFrames += Int64(buffer.frameLength)
        }
        let excess = tuning.drift.framesToDrop(queuedFrames: fifoFrames, sampleRate: format.sampleRate)
        var removed: Int64 = 0
        while removed < excess, let head = fifo.first {
            fifo.removeFirst()
            removed += Int64(head.frameLength)
            fifoFrames -= Int64(head.frameLength)
        }
        dropped += removed
        cond.broadcast()
        cond.unlock()
        if removed > 0 { log.info("live stream fell behind: dropped \(removed, privacy: .public) frames") }
    }

    // MARK: The loop

    private var prerollFrames: Int64 { Int64(tuning.prerollSeconds * format.sampleRate) }
    private var resumeFrames: Int64 { Int64(tuning.resumeSeconds * format.sampleRate) }

    private func run() {
        do {
            try loop()
        } catch {
            guard !cond.withLock({ cancelled }) else { return }
            events(.failed(error))
        }
    }

    private func loop() throws {
        let window = max(tuning.windowBuffers, 1)
        while true {
            cond.lock()
            // Wait until there is something to do: cancelled, or room on the node and enough queued.
            while !cancelled {
                let threshold: Int64 = !started ? prerollFrames : stalled ? resumeFrames : 1
                if outstanding < window && !fifo.isEmpty && fifoFrames >= max(threshold, 1) { break }
                if started && !stalled && outstanding == 0 && fifo.isEmpty {
                    stalled = true
                    cond.unlock()
                    events(.stalled)
                    cond.lock()
                    continue
                }
                cond.wait(until: Date().addingTimeInterval(0.05))
            }
            if cancelled {
                cond.unlock()
                return
            }
            var batch: [AVAudioPCMBuffer] = []
            while outstanding + batch.count < window, !fifo.isEmpty {
                let buffer = fifo.removeFirst()
                fifoFrames -= Int64(buffer.frameLength)
                batch.append(buffer)
            }
            outstanding += batch.count
            cond.unlock()

            for buffer in batch { try schedule(buffer) }

            cond.lock()
            let first = !started
            started = true
            let resumed = stalled
            stalled = false
            cond.unlock()
            if first { events(.started) }
            if resumed { events(.resumed) }
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer) throws {
        let expected = node.outputFormat(forBus: 0)
        // A wrong format raises an Objective-C exception inside the node.
        guard buffer.format.sampleRate == expected.sampleRate, buffer.format.channelCount == expected.channelCount,
              buffer.format.commonFormat == expected.commonFormat else { throw AudioCoreError.unsupportedStreamFormat }
        guard !cond.withLock({ cancelled }) else { return }
        cond.withLock { scheduled += Int64(buffer.frameLength) }
        node.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [self] _ in consumed() }
    }

    private func consumed() {
        cond.lock()
        outstanding = max(outstanding - 1, 0)
        cond.broadcast()
        cond.unlock()
    }
}

extension NSCondition {
    fileprivate func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
