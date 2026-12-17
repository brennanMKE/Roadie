import AVFoundation
import Foundation
import PlayerKitTestFixtures
import Testing
@testable import AudioCore

/// A live stream in real time (muted) through the real `HTTPLiveSourceOpener` and `LoopbackHTTPStreamServer`
/// (#0281). Opt-in like the other real-time tests: `AUDIOCORE_REALTIME=1`, which only the VM's full tier sets.
@MainActor
@Suite(.serialized) struct PlayerLiveRealtimeTests {
    @Test(.enabled(if: RealtimeAudio.isAvailable))
    func liveStreamPlaysInRealTimeOverLoopbackHTTP() async throws {
        let fixture = LiveFixtures.fixture(metaInterval: 4000)
        let server = try await LoopbackHTTPStreamServer(routes: [
            "/live.mp3": .live(fixture, contentType: "audio/mpeg", headers: ["icy-name": "Loopback FM"],
                               bytesPerSecond: 10_000),
        ])
        defer { server.stop() }
        let player = Player(liveSources: HTTPLiveSourceOpener(userAgent: "RoadieTest/1", timeout: 5))
        var tuning = LiveTuning()
        tuning.prerollSeconds = 0.5
        player.liveTuning = tuning
        player.volume = 0   // silent
        player.enqueue([Track(title: "Loopback", artist: "", duration: 0, source: .stream(server.url("/live.mp3")))])
        player.play()
        #expect(await waitUntil(timeoutMillis: 10_000) { player.state == .playing })
        #expect(player.liveMetadata?.stationName == "Loopback FM")
        #expect(await waitUntil { player.analyzer.isInstalled })
        let before = player.analyzer.ring.writeCount
        #expect(await waitUntil(timeoutMillis: 10_000) { player.currentTime > 1 })
        #expect(player.analyzer.ring.writeCount > before + 22_050)
        #expect(await waitUntil(timeoutMillis: 10_000) { player.liveMetadata?.streamTitle != nil })
        #expect(player.errorMessage == nil)
        player.stop()
        #expect(player.state == .stopped)
    }
}
