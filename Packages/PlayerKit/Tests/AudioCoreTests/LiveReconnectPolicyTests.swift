import Foundation
import Testing
@testable import AudioCore

@Suite struct LiveReconnectPolicyTests {
    let dropped = URLError(.networkConnectionLost)

    @Test func retriesAfterOneTwoFourEightFifteenSeconds() {
        var policy = LiveReconnectPolicy()
        let decisions = (0..<5).map { _ in policy.failed(dropped) }
        #expect(decisions == [1, 2, 4, 8, 15].map { .retry(after: $0) })
    }

    @Test func givesUpAfterTheFifthFailedRetry() {
        var policy = LiveReconnectPolicy()
        for _ in 0..<5 { _ = policy.failed(dropped) }
        #expect(policy.failed(dropped) == .giveUp)
    }

    @Test func givesUpAtOnceOn4xx() {
        var policy = LiveReconnectPolicy()
        #expect(policy.failed(LiveError.http(status: 404)) == .giveUp)
        var other = LiveReconnectPolicy()
        #expect(other.failed(LiveError.http(status: 503)) == .retry(after: 1))
    }

    @Test func permanentErrorsGiveUpAtOnce() {
        for error in [LiveError.oggUnsupported, .hlsUnsupported, .notAudio, .noStreamsInPlaylist, .playlistTooLarge,
                      .playlistTooDeep] {
            var policy = LiveReconnectPolicy()
            #expect(policy.failed(error) == .giveUp, "\(error)")
        }
    }

    @Test func connectedResetsTheBackoff() {
        var policy = LiveReconnectPolicy()
        _ = policy.failed(dropped)
        _ = policy.failed(dropped)
        policy.connected()
        #expect(policy.failures == 0)
        #expect(policy.failed(dropped) == .retry(after: 1))
    }
}
