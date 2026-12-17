import Foundation
import Testing
@testable import AudioCore

@Suite struct LiveDriftPolicyTests {
    let policy = LiveDriftPolicy()
    let rate = 44_100.0

    @Test func nothingDroppedUpToFifteenSeconds() {
        for seconds in [0.0, 1, 4, 14.9, 15] {
            #expect(policy.framesToDrop(queuedFrames: Int64(seconds * rate), sampleRate: rate) == 0, "\(seconds) s")
        }
    }

    @Test func dropsDownToFourSecondsPastFifteen() {
        let queued = Int64(20 * rate)
        let drop = policy.framesToDrop(queuedFrames: queued, sampleRate: rate)
        #expect(queued - drop == Int64(4 * rate))
        #expect(policy.framesToDrop(queuedFrames: Int64(15 * rate) + 1, sampleRate: rate) == Int64(11 * rate) + 1)
    }
}
