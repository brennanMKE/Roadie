import XCTest

/// Internet radio on the local queue (#0282): Playlist › Add URL… plays a stream from the Debug fixture station
/// (`-RoadieRadio fixture`, a Tone mp3 looped with ICY titles), never the network. Run only in the Tart guest.
final class RadioUITests: RoadieUITestCase {
    static let streamURL = "http://radio.example/live"

    /// The fixture station's arguments: any stream URL plays `01 Tone A.mp3` looped.
    var radioArguments: [String] {
        ["-RoadieRadio", "fixture", "-RoadieRadioAudio", music("Tone Artist/Tone Album/01 Tone A.mp3")]
    }

    func launchRadio(windows: Windows = [.main, .playlist]) {
        launch(windows: windows, extra: radioArguments)
        XCTAssertTrue(roadie.main.play.waitForExistence(timeout: 10), "main.play never appeared")
    }

    /// Playlist › Add URL…, types `url`, Add.
    func addStream(_ url: String = RadioUITests.streamURL, file: StaticString = #filePath, line: UInt = #line) {
        clickMenuBar("Playlist", "Add URL…", file: file, line: line)
        let field = roadie.element(AXID.PL.AddURL.url)
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the stream sheet never opened", file: file, line: line)
        field.click()
        field.typeText(url)
        roadie.click(roadie.element(AXID.PL.AddURL.add), file: file, line: line)
    }

    /// The main window's time in seconds ("elapsed 00:42" → 42).
    var shownSeconds: Int? {
        let value = roadie.value(of: element(AXID.Main.time))
        guard let clock = value.split(separator: " ").last else { return nil }
        let parts = clock.replacingOccurrences(of: "-", with: "").split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    func playStream(file: StaticString = #filePath, line: UInt = #line) {
        // A retry restores the first attempt's queue.json; an append then wouldn't start an idle-but-full player.
        if !(roadie.probe?.queue.isEmpty ?? true) { clickMenuBar("Playlist", "Clear Playlist", file: file, line: line) }
        addStream(file: file, line: line)
        roadie.waitForPlaying(file: file, line: line)
        XCTAssertTrue(
            roadie.wait { self.roadie.probe?.live?.isLive == true }, "not live: \(roadie.probeJSON)", file: file, line: line)
    }

    func testAddURLPlaysAStreamWithTheVisualizer() {
        launchRadio()
        playStream()
        let titles = roadie.probe?.queue.map(\.title) ?? []
        XCTAssertEqual(titles.last, "radio.example", "queue \(titles)")
        XCTAssertTrue(
            roadie.waitForValue(element(AXID.Main.marquee)) { $0.contains("radio.example - Roadie Test - Song") },
            "marquee: \(roadie.value(of: element(AXID.Main.marquee)))")
        let start = shownSeconds ?? 0
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(roadie.wait { (self.shownSeconds ?? 0) > start }, "the time didn't count up from \(start)")
        XCTAssertTrue(
            roadie.waitForValue(element(AXID.Main.kbps)) { $0.contains("128") },
            "kbps: \(roadie.value(of: element(AXID.Main.kbps)))")
        let before = roadie.probe?.mainVisualizer?.framesDrawn ?? 0
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(
            roadie.wait { (self.roadie.probe?.mainVisualizer?.framesDrawn ?? 0) > before + 10 },
            "framesDrawn didn't rise from \(before): probe \(roadie.probeJSON)")
        let shot = XCTAttachment(screenshot: element(AXID.Main.visualizer).screenshot())
        shot.name = "main.visualizer.stream"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testLiveStreamIgnoresSeek() {
        launchRadio()
        playStream()
        let opens = roadie.probe?.live?.opens ?? 0
        XCTAssertGreaterThan(opens, 0, "probe: \(roadie.probeJSON)")
        let started = Date()
        let before = shownSeconds ?? 0
        // Playback › Seek Forward 5 Seconds is disabled for a stream; clicking it does nothing.
        let seek = roadie.app.menuBars.menuBarItems["Playback"]
        seek.click()
        let item = seek.menuItems["Seek Forward 5 Seconds"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Playback › Seek Forward 5 Seconds missing")
        XCTAssertFalse(item.isEnabled, "Seek Forward is enabled on a live stream")
        roadie.app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        element(AXID.Main.position).coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).click()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(roadie.probe?.state, "playing", "probe: \(roadie.probeJSON)")
        XCTAssertEqual(roadie.probe?.live?.opens, opens, "a seek reconnected: \(roadie.probeJSON)")
        let passed = Int(Date().timeIntervalSince(started).rounded(.up))
        let after = shownSeconds ?? 0
        XCTAssertLessThanOrEqual(after, before + passed + 1, "the time jumped from \(before) to \(after)")
    }
}
