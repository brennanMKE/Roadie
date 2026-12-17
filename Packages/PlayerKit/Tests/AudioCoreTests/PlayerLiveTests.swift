import AVFoundation
import Foundation
import PlayerKitTestFixtures
import Testing
@testable import AudioCore

/// A real `Player` playing an Internet radio stream (#0281) from a scripted opener, rendered offline: the test
/// decides when bytes arrive and when audio is pulled, so nothing touches the network or a speaker.
@MainActor
@Suite(.serialized) struct PlayerLiveTests {
    /// Queues the station (plus `after`), plays, pushes `seconds` of stream and waits for `.playing`.
    @discardableResult
    func startPlaying(_ rig: LiveRig, _ source: ScriptedLiveSource, seconds: Double = 1, after: [Track] = []) async
        -> Bool {
        rig.player.enqueue([LiveFixtures.track()] + after)
        rig.player.play()
        source.push(rig.nextBytes(seconds: seconds), chunk: 1000)
        return await waitUntil { rig.player.state == .playing }
    }

    func log(_ player: Player) -> LiveEventLog {
        let log = LiveEventLog()
        player.addEventObserver { log.events.append($0) }
        return log
    }

    @Test func liveTrackPlaysAfterPreroll() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        rig.player.enqueue([LiveFixtures.track()])
        rig.player.play()
        #expect(rig.player.state == .loading)
        #expect(rig.player.isLive)
        source.push(rig.nextBytes(seconds: 1), chunk: 1000)
        #expect(await waitUntil { rig.player.state == .playing })
        #expect(rig.player.isLive)
        #expect(rig.player.queue.current?.duration == 0)
        #expect(rig.opener.openCount == 1)
        #expect(rig.player.errorMessage == nil)
        #expect(await waitUntil { rig.player.currentFormat == PlaybackFormat(sampleRate: 44_100, channels: 2) })
        #expect(rig.player.liveMetadata?.stationName == "Test FM")
        #expect(rig.player.liveMetadata?.bitrateKbps == 64)
        var heard = false
        for _ in 0..<20 where try rig.renderBlock() > 0.05 { heard = true }
        #expect(heard)
    }

    @Test func currentTimeCountsPlayedAudio() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        #expect(await startPlaying(rig, source, seconds: 2))
        #expect(rig.player.currentTime == 0)
        try await rig.renderScheduled(seconds: 0.5)
        rig.player.updateCurrentTime()
        let played = Double(rig.rendered) / 44_100
        #expect(played >= 0.49)
        #expect(abs(rig.player.currentTime - played) < 0.05, "currentTime \(rig.player.currentTime), rendered \(played)")
    }

    @Test func seekIsANoOpOnALiveTrack() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        let events = log(rig.player)
        #expect(await startPlaying(rig, source))
        rig.player.seek(to: 30)
        #expect(rig.player.currentTime < 1)
        #expect(events.seeks == 0)
        #expect(rig.player.state == .playing)
        #expect(rig.opener.openCount == 1)
    }

    @Test func streamTitlesReachLiveMetadataAndFireAnEvent() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        let events = log(rig.player)
        #expect(await startPlaying(rig, source, seconds: 2))
        #expect(await waitUntil { events.titles.count >= 2 })
        #expect(Array(events.titles.prefix(2)) == ["Song One", "Song Two"])
        #expect(rig.player.liveMetadata?.streamTitle == events.titles.last)
        #expect(rig.player.liveMetadata?.stationName == "Test FM")
    }

    @Test func starvedSourceStallsAndResumes() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        #expect(await startPlaying(rig, source, seconds: 0.5))
        #expect(try await rig.renderUntilBuffering())
        #expect(rig.player.state == .playing)
        rig.player.updateCurrentTime()
        let heldAt = rig.player.currentTime
        for _ in 0..<20 { #expect(try rig.renderBlock() <= 0.01) }
        rig.player.updateCurrentTime()
        #expect(abs(rig.player.currentTime - heldAt) < 512.0 / 44_100)

        source.push(rig.nextBytes(seconds: 1), chunk: 1000)
        #expect(await waitUntil { !rig.player.isBuffering })
        #expect(rig.player.state == .playing)
        var heard = false
        for _ in 0..<20 where try rig.renderBlock() > 0.05 { heard = true }
        #expect(heard)
    }

    @Test func analyzerRingAdvancesWhilePlayingAndStopsWhileStalled() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        let analyzer = rig.player.analyzer
        #expect(await startPlaying(rig, source, seconds: 1))
        #expect(await waitUntil { analyzer.isInstalled })
        let before = analyzer.ring.writeCount
        for i in 0..<40 {
            try rig.renderBlock()
            if i % 8 == 0 { try await Task.sleep(for: .milliseconds(10)) }
        }
        #expect(await waitUntil { analyzer.ring.writeCount >= before + 8192 }, "the visualizer sees the stream")
        #expect(await waitUntil { analyzer.latestFrame() != nil })
        let frame = try #require(analyzer.latestFrame())
        let map = try #require(analyzer.columnMap)
        let peakColumn = frame.spectrum.firstIndex(of: frame.spectrum.max()!)!
        #expect(map.ranges[peakColumn].contains(map.bin(forFrequency: 440)))

        #expect(try await rig.renderUntilBuffering())
        for i in 0..<40 {
            try rig.renderBlock()
            if i % 8 == 0 { try await Task.sleep(for: .milliseconds(10)) }
        }
        try await Task.sleep(for: .milliseconds(50))
        // Stalled: the node is paused, so the newest samples the visualizer reads are silence.
        var latest = [Float](repeating: 1, count: 4096)
        #expect(analyzer.ring.copyLatest(count: latest.count, into: &latest))
        #expect(latest.map(abs).max()! < 0.01)
    }

    @Test func pauseClosesTheSourceAndPlayReopensIt() async throws {
        let first = ScriptedLiveSource(info: LiveFixtures.info())
        let second = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(first), .source(second)])
        defer { rig.cleanup() }
        #expect(await startPlaying(rig, first, seconds: 2))
        try await rig.renderScheduled(seconds: 0.3)
        rig.player.pause()
        #expect(rig.player.state == .paused)
        #expect(first.cancelled)
        #expect(rig.player.live == nil)
        let pausedAt = rig.player.currentTime
        #expect(pausedAt > 0.25)

        rig.player.play()
        #expect(rig.player.state == .loading)
        #expect(await waitUntil { rig.opener.openCount == 2 })
        second.push(rig.nextBytes(seconds: 2), chunk: 1000)
        #expect(await waitUntil { rig.player.state == .playing })
        #expect(rig.player.currentTime >= pausedAt)
        try await rig.renderScheduled(seconds: 0.3)
        rig.player.updateCurrentTime()
        #expect(rig.player.currentTime > pausedAt + 0.25, "time continues from the pause: \(rig.player.currentTime)")
    }

    @Test func stopClosesTheSource() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        #expect(await startPlaying(rig, source))
        rig.player.stop()
        #expect(source.cancelled)
        #expect(rig.player.state == .stopped)
        #expect(rig.player.live == nil)
        #expect(rig.player.liveMetadata == nil)
        #expect(!rig.player.isLive)
        #expect(!rig.player.isBuffering)
        #expect(rig.player.currentTime == 0)
    }

    @Test func nextMovesOnFromALiveTrack() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        let file = try Track.file(at: AudioFixtures.url(.toneFwav))
        #expect(await startPlaying(rig, source, after: [file]))
        rig.player.next()
        #expect(source.cancelled)
        #expect(rig.player.queue.currentIndex == 1)
        #expect(await waitUntil { rig.player.state == .playing })
        #expect(rig.player.live == nil)
        #expect(!rig.player.isLive)
        #expect(rig.player.liveMetadata == nil)
    }

    @Test func droppedConnectionReconnects() async throws {
        let first = ScriptedLiveSource(info: LiveFixtures.info())
        let second = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(first), .source(second)])
        defer { rig.cleanup() }
        let events = log(rig.player)
        #expect(await startPlaying(rig, first, seconds: 2))
        let feeder = try #require(rig.feeder)
        try await rig.renderScheduled(seconds: 0.2)
        first.finish()
        #expect(await waitUntil { rig.opener.openCount == 2 })
        second.push(rig.nextBytes(seconds: 1), chunk: 1000)
        let scheduled = feeder.framesScheduled
        try await rig.renderScheduled(seconds: 0.3)
        #expect(await waitUntil { feeder.framesScheduled > scheduled })
        #expect(rig.feeder === feeder, "the same feeder keeps playing")
        #expect(events.failures.isEmpty)
        #expect(rig.player.state == .playing)
        #expect(rig.player.errorMessage == nil)
    }

    @Test func givingUpGoesThroughTrackFailed() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])   // every reconnect after it fails
        defer { rig.cleanup() }
        let events = log(rig.player)
        #expect(await startPlaying(rig, source))
        source.finish()
        #expect(await waitUntil { rig.player.state == .stopped })
        #expect(rig.opener.openCount == 6, "the first connect plus five retries")
        #expect(events.failures.count == 1)
        #expect(events.failures.first?.message == "Couldn't reach Test Station.")
        #expect(rig.player.errorMessage == "Couldn't reach Test Station.")
    }

    @Test func firstConnectFailureFailsTheTrackAtOnce() async throws {
        let rig = try LiveRig([.failure(LiveError.http(status: 404))])
        defer { rig.cleanup() }
        let events = log(rig.player)
        rig.player.enqueue([LiveFixtures.track()])
        rig.player.play()
        #expect(await waitUntil { rig.player.state == .stopped })
        #expect(rig.opener.openCount == 1)
        #expect(events.failures.map(\.message) == ["The station answered with HTTP 404."])
    }

    @Test func noGaplessPreScheduleBehindALiveTrack() async throws {
        let source = ScriptedLiveSource(info: LiveFixtures.info())
        let rig = try LiveRig([.source(source)])
        defer { rig.cleanup() }
        let file = try Track.file(at: AudioFixtures.url(.toneFwav))
        #expect(await startPlaying(rig, source, after: [file]))
        try await rig.renderScheduled(seconds: 0.2)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!rig.player.hasPreScheduledNext)
        #expect(rig.player.queue.currentIndex == 0)
    }

    @Test func fileTrackResolverRefusesAStream() async throws {
        do {
            _ = try await FileTrackResolver().localURL(for: LiveFixtures.track())
            Issue.record("a stream resolved to a file")
        } catch AudioCoreError.notAFile(let url) {
            #expect(url == LiveFixtures.stationURL)
        }
        #expect(AudioCoreError.notAFile(LiveFixtures.stationURL).localizedDescription
            == "This is an Internet radio stream, not a file.")
    }
}
