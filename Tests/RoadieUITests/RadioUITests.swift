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

    // MARK: The Radio Stations window (#0284)

    var radioWindow: XCUIElement { roadie.app.windows["radio"] }

    /// Launches with the fixture station and the starter list (no `radio-stations.json`), then opens the window (⌥⌘R).
    func launchStations(file: StaticString = #filePath, line: UInt = #line) {
        launch(windows: [.main, .playlist], extra: radioArguments + ["-RoadieRadioStations", "starter"])
        XCTAssertTrue(roadie.main.play.waitForExistence(timeout: 10), "main.play never appeared", file: file, line: line)
        if !(roadie.probe?.queue.isEmpty ?? true) { clickMenuBar("Playlist", "Clear Playlist", file: file, line: line) }
        openStations(file: file, line: line)
    }

    func openStations(file: StaticString = #filePath, line: UInt = #line) {
        roadie.app.typeKey("r", modifierFlags: [.command, .option])
        XCTAssertTrue(
            element(AXID.Radio.list).waitForExistence(timeout: 5), "⌥⌘R didn't open Radio Stations", file: file,
            line: line)
    }

    /// The row's name text (the identifier is on the name).
    func stationRow(_ name: String) -> XCUIElement {
        roadie.app.staticTexts.matching(identifier: AXID.Radio.row(name)).firstMatch
    }

    func select(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = stationRow(name)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no row \(name)", file: file, line: line)
        row.click()
    }

    var stationNames: [String] { roadie.probe?.radioStations ?? [] }

    func testStationsWindowPlaysAStation() {
        launchStations()
        XCTAssertTrue(radioWindow.exists || roadie.app.windows["Radio Stations"].exists, "no Radio Stations window")
        let groove = stationRow("Groove Salad")
        XCTAssertTrue(groove.waitForExistence(timeout: 5), "no Groove Salad row")
        groove.doubleClick()
        roadie.waitForPlaying()
        XCTAssertTrue(
            roadie.wait { self.roadie.probe?.queue.map(\.title) == ["Groove Salad"] }, "probe: \(roadie.probeJSON)")
        XCTAssertTrue(
            roadie.waitForValue(element(AXID.Main.marquee)) { $0.contains("1. Groove Salad - Roadie Test - Song") },
            "marquee: \(roadie.value(of: element(AXID.Main.marquee)))")
        XCTAssertTrue(element(AXID.Radio.playing).waitForExistence(timeout: 5), "no speaker on the playing row")

        select("Drone Zone")
        roadie.app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        XCTAssertTrue(
            roadie.wait { self.roadie.probe?.queue.map(\.title) == ["Drone Zone"] }, "Return: \(roadie.probeJSON)")

        let fluid = stationRow("Fluid")
        XCTAssertTrue(fluid.waitForExistence(timeout: 5), "no Fluid row")
        fluid.rightClick()
        let add = roadie.app.menuItems["Add to Playlist"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Add to Playlist in the context menu")
        add.click()
        XCTAssertTrue(
            roadie.wait { self.roadie.probe?.queue.map(\.title) == ["Drone Zone", "Fluid"] },
            "Add to Playlist: \(roadie.probeJSON)")
    }

    func testAddEditDeleteStation() {
        launchStations()
        let app = roadie.app
        app.typeKey("n", modifierFlags: .command)
        let url = element(AXID.Radio.Sheet.url)
        XCTAssertTrue(url.waitForExistence(timeout: 5), "⌘N didn't open the station sheet")
        let save = element(AXID.Radio.Sheet.save)
        XCTAssertFalse(save.isEnabled, "Add enabled with no URL")
        url.click()
        url.typeText("https://radio.example.com/live")
        XCTAssertTrue(roadie.wait { save.isEnabled }, "Add not enabled with a URL")
        save.click()
        XCTAssertTrue(stationRow("radio.example.com").waitForExistence(timeout: 5), "no added row")
        XCTAssertTrue(roadie.wait { self.stationNames.last == "radio.example.com" }, "probe: \(roadie.probeJSON)")

        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(url.waitForExistence(timeout: 5), "⌘N didn't open the sheet again")
        url.click()
        url.typeText("https://ice6.somafm.com/groovesalad-128-mp3")
        let error = element(AXID.Radio.Sheet.error)
        XCTAssertTrue(
            roadie.waitForValue(error) { $0.contains("Already in the list as Groove Salad.") } || error.label
                == "Already in the list as Groove Salad.",
            "error: \(error.label) / \(roadie.value(of: error))")
        XCTAssertFalse(save.isEnabled, "Add enabled on a duplicate URL")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(roadie.wait { !url.exists }, "Cancel didn't close the sheet")

        select("radio.example.com")
        app.typeKey("i", modifierFlags: .command)
        let name = element(AXID.Radio.Sheet.name)
        XCTAssertTrue(name.waitForExistence(timeout: 5), "⌘I didn't open the sheet")
        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText("Example FM")
        save.click()
        XCTAssertTrue(stationRow("Example FM").waitForExistence(timeout: 5), "no renamed row")
        XCTAssertTrue(roadie.wait { self.stationNames.last == "Example FM" }, "probe: \(roadie.probeJSON)")

        select("Example FM")
        app.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: [])
        XCTAssertTrue(roadie.wait { self.stationNames.count == 22 }, "⌫ didn't delete: \(roadie.probeJSON)")
        XCTAssertFalse(stationNames.contains("Example FM"))
    }

    func testReorderStationsPersists() {
        launchStations()
        let source = stationRow("DEF CON Radio")
        let target = stationRow("Groove Salad")
        XCTAssertTrue(source.waitForExistence(timeout: 5), "no DEF CON Radio row")
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no Groove Salad row")
        let start = source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        start.press(forDuration: 1.0, thenDragTo: end)
        XCTAssertTrue(
            roadie.wait { Array(self.stationNames.prefix(2)) == ["DEF CON Radio", "Groove Salad"] },
            "drag didn't reorder: \(roadie.probeJSON)")
        roadie.terminate()
        launch(windows: [.main, .playlist], keepingDefaults: true, extra: radioArguments)
        XCTAssertTrue(roadie.main.play.waitForExistence(timeout: 10))
        XCTAssertTrue(
            roadie.wait { Array(self.stationNames.prefix(2)) == ["DEF CON Radio", "Groove Salad"] },
            "after relaunch: \(roadie.probeJSON)")
    }

    func testRestoreStarterStations() {
        launchStations()
        select("Groove Salad")
        for _ in 0..<3 {
            let count = stationNames.count
            roadie.app.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: [])
            XCTAssertTrue(roadie.wait { self.stationNames.count == count - 1 }, "⌫ didn't delete: \(roadie.probeJSON)")
        }
        XCTAssertEqual(stationNames.count, 19)
        XCTAssertFalse(stationNames.contains("Groove Salad"))
        let more = element(AXID.Radio.more)
        XCTAssertTrue(more.waitForExistence(timeout: 5), "no More menu")
        more.click()
        let restore = roadie.app.menuItems["Restore Starter Stations"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5), "no Restore Starter Stations")
        restore.click()
        let status = element(AXID.Radio.status)
        XCTAssertTrue(status.waitForExistence(timeout: 5), "no status line")
        XCTAssertTrue(
            roadie.waitForValue(status) { $0.contains("Added 3 stations.") } || status.label == "Added 3 stations.",
            "status: \(status.label)")
        XCTAssertEqual(stationNames.count, 22)
        XCTAssertEqual(Array(stationNames.suffix(3)), ["Groove Salad", "DEF CON Radio", "Drone Zone"])
    }

    // MARK: Save to Radio Stations (#0285)

    func testSaveStreamToRadioStations() {
        launch(windows: [.main, .playlist], extra: radioArguments + ["-RoadieRadioStations", "starter"])
        XCTAssertTrue(roadie.main.play.waitForExistence(timeout: 10), "main.play never appeared")
        if !(roadie.probe?.queue.isEmpty ?? true) { clickMenuBar("Playlist", "Clear Playlist") }
        clickMenuBar("Playlist", "Add URL…")
        let field = roadie.element(AXID.PL.AddURL.url)
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the stream sheet never opened")
        field.click()
        field.typeText("https://radio.example.test/roadie.mp3")
        let name = roadie.element(AXID.PL.AddURL.name)
        name.click()
        name.typeText("Roadie Test FM")
        roadie.click(roadie.element(AXID.PL.AddURL.add))
        XCTAssertTrue(
            roadie.wait { self.roadie.probe?.queue.map(\.title) == ["Roadie Test FM"] }, "probe: \(roadie.probeJSON)")

        let row = roadie.playlist.row(0)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no playlist row 0")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
        let save = roadie.app.menuItems["Save to Radio Stations"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 3), "row menu has no Save to Radio Stations")
        save.click()
        XCTAssertTrue(
            roadie.wait { self.stationNames.last == "Roadie Test FM" }, "not saved: \(roadie.probeJSON)")
        let file = URL(fileURLWithPath: dataDirectory).appending(path: "radio-stations.json")
        XCTAssertTrue(
            roadie.wait {
                ((try? String(contentsOf: file, encoding: .utf8)) ?? "").contains("radio.example.test")
            }, "radio-stations.json has no radio.example.test")

        openStations()
        XCTAssertTrue(stationRow("Roadie Test FM").waitForExistence(timeout: 5), "the window doesn't list it")
        roadie.app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(roadie.wait { !self.element(AXID.Radio.list).exists }, "Radio Stations didn't close")

        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
        XCTAssertTrue(roadie.app.menuItems["File Info…"].firstMatch.waitForExistence(timeout: 3), "no row menu")
        XCTAssertFalse(save.exists, "Save to Radio Stations offered for a listed stream")
        roadie.app.typeKey(.escape, modifierFlags: [])
    }

    func testAddURLSheetOpensRadioStations() {
        launchRadio()
        if !(roadie.probe?.queue.isEmpty ?? true) { clickMenuBar("Playlist", "Clear Playlist") }
        clickMenuBar("Playlist", "Add URL…")
        let saved = roadie.element(AXID.PL.AddURL.savedStations)
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "the stream sheet has no Saved Stations…")
        saved.click()
        XCTAssertTrue(roadie.wait { !saved.exists }, "the sheet didn't close")
        XCTAssertTrue(element(AXID.Radio.list).waitForExistence(timeout: 5), "Radio Stations didn't open")
        XCTAssertEqual(roadie.probe?.queue.count, 0, "probe: \(roadie.probeJSON)")
    }
}
