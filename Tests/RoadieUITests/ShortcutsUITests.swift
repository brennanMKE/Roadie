import XCTest

/// Settings › Shortcuts (#0279, design docs/design/shortcuts.md). Keys are recorded through the real recorder, on test
/// mode's defaults suite. The form is taller than the window, so each control is revealed before it's used. Run only in
/// the Tart guest: scripts/verify.sh --ui.
final class ShortcutsUITests: RoadieUITestCase {
    private static let prompt = "Press a shortcut…"

    private func recorder(_ action: String) -> XCUIElement { element(AXID.Shortcuts.recorder(action)) }
    private func reset(_ action: String) -> XCUIElement { element(AXID.Shortcuts.reset(action)) }
    private func warning(_ action: String) -> XCUIElement { element(AXID.Shortcuts.warning(action)) }
    private var resetAll: XCUIElement { element(AXID.Shortcuts.resetAll) }

    private func launchReady() {
        launch()
        XCTAssertTrue(roadie.main.play.waitForExistence(timeout: 10), "main.play never appeared")
    }

    /// Settings (⌘,) on the Shortcuts tab.
    private func openShortcuts(file: StaticString = #filePath, line: UInt = #line) {
        roadie.app.typeKey(",", modifierFlags: .command)
        let tab = roadie.app.toolbars.buttons["Shortcuts"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Settings has no Shortcuts tab", file: file, line: line)
        tab.click()
        XCTAssertTrue(recorder("previous").waitForExistence(timeout: 10), "the tab shows no recorders", file: file, line: line)
    }

    private func closeSettings(file: StaticString = #filePath, line: UInt = #line) {
        roadie.app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(roadie.wait { !self.settingsWindow.exists }, "⌘W didn't close Settings", file: file, line: line)
    }

    private func expectValue(_ action: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            roadie.wait { self.roadie.value(of: self.recorder(action)) == expected },
            "\(action) shows \"\(roadie.value(of: recorder(action)))\", expected \(expected)", file: file, line: line)
    }

    private func startRecording(_ action: String, file: StaticString = #filePath, line: UInt = #line) {
        reveal(recorder(action), file: file, line: line)
        roadie.click(recorder(action), file: file, line: line)
        expectValue(action, Self.prompt, file: file, line: line)
    }

    private func record(
        _ action: String, _ key: String, _ modifiers: XCUIElement.KeyModifierFlags = [], shows expected: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        startRecording(action, file: file, line: line)
        roadie.app.typeKey(key, modifierFlags: modifiers)
        expectValue(action, expected, file: file, line: line)
    }

    /// The state is still `expected` a moment later: a key that shouldn't fire had time to.
    private func expectStays(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(state, expected, "probe: \(roadie.probeJSON)", file: file, line: line)
    }

    private func expectWarning(_ action: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(warning(action).waitForExistence(timeout: 5), "\(action) shows no warning", file: file, line: line)
        XCTAssertTrue(
            warning(action).label.contains(text), "\(action) warns \"\(warning(action).label)\", expected \(text)",
            file: file, line: line)
    }

    func testRecordBareKeyThenPressItInMainWindow() {
        launchPlaying()
        openShortcuts()
        record("pause", "a", shows: "A")
        closeSettings()
        focusMain()
        roadie.app.typeKey("a", modifierFlags: [])
        expectState("paused")
        roadie.app.typeKey("x", modifierFlags: [])
        expectState("playing")
        roadie.app.typeKey("c", modifierFlags: [])
        expectStays("playing")
    }

    func testEveryWinampKeyHasARow() {
        launchReady()
        openShortcuts()
        // The form scrolls inside a window of a usual size; it doesn't grow to hold all the rows.
        let height = settingsWindow.frame.height
        XCTAssertTrue((400...700).contains(height), "Settings is \(height) tall on this tab")
        let rows = [
            ("previous", "Z"), ("play", "X"), ("pause", "C"), ("stop", "V"), ("next", "B"), ("playPause", "Space"),
            ("seekBack", "←"), ("seekForward", "→"), ("volumeUp", "↑"), ("volumeDown", "↓"),
            ("toggleShuffle", "S"), ("toggleRepeat", "R"), ("openFile", "L"), ("jumpToFile", "J"),
            ("menu.previous", "⌃⌘Z"), ("menu.play", "⌃⌘X"), ("menu.pause", "⌃⌘C"), ("menu.stop", "⌃⌘V"), ("menu.next", "⌃⌘B"),
            ("menu.seekBack", "⌃⌘←"), ("menu.seekForward", "⌃⌘→"), ("menu.volumeUp", "⌃⌘↑"), ("menu.volumeDown", "⌃⌘↓"),
            ("menu.toggleShuffle", "⌃⌘S"), ("menu.toggleRepeat", "⌃⌘R"), ("menu.openFile", "⌘O"), ("menu.jumpToFile", "⌘J"),
        ]
        XCTAssertEqual(rows.count, 27)
        for (action, value) in rows {
            reveal(recorder(action))
            expectValue(action, value)
            XCTAssertFalse(warning(action).exists, "\(action) warns at its default")
        }
    }

    func testRebindSpaceAndAnArrow() {
        launchPlaying()
        openShortcuts()
        record("playPause", "p", shows: "P")
        record("volumeUp", "u", shows: "U")
        closeSettings()
        focusMain()
        let volume = percent(AXID.Main.volume) ?? 50
        roadie.app.typeKey("u", modifierFlags: [])
        XCTAssertTrue(roadie.wait { (self.percent(AXID.Main.volume) ?? 0) > volume }, "U didn't raise the volume")
        roadie.app.typeKey(XCUIKeyboardKey.space.rawValue, modifierFlags: [])
        expectStays("playing")
        roadie.app.typeKey("p", modifierFlags: [])
        expectState("paused")
    }

    func testRecordMenuShortcutFiresAndOldOneDoesNot() {
        launchPlaying()
        openShortcuts()
        record("menu.stop", "v", [.option, .command], shows: "⌥⌘V")
        closeSettings()
        focusMain()
        roadie.app.typeKey("v", modifierFlags: [.option, .command])
        expectState("stopped")
        roadie.app.typeKey("x", modifierFlags: [])
        roadie.waitForPlaying()
        roadie.app.typeKey("v", modifierFlags: [.control, .command])
        expectStays("playing")

        let playback = roadie.app.menuBars.menuBarItems["Playback"]
        playback.click()
        XCTAssertTrue(playback.menuItems["Stop"].waitForExistence(timeout: 5), "Playback › Stop missing")
        closeMenus()

        openShortcuts()
        reveal(recorder("menu.stop"))
        expectValue("menu.stop", "⌥⌘V")
    }

    /// File › Open… is a view of its own, apart from the Playback menu's items.
    func testRecordOpenFileShortcutFires() {
        launchReady()
        var opens: Int { roadie.probe?.panelRequests?.filter { $0 == "openFiles replace=true" }.count ?? 0 }
        focusMain()
        roadie.app.typeKey("o", modifierFlags: .command)
        XCTAssertTrue(roadie.wait { opens == 1 }, "⌘O didn't open at its default; probe: \(roadie.probeJSON)")

        openShortcuts()
        record("menu.openFile", "p", [.option, .command], shows: "⌥⌘P")
        closeSettings()
        focusMain()
        roadie.app.typeKey("p", modifierFlags: [.option, .command])
        XCTAssertTrue(roadie.wait { opens == 2 }, "⌥⌘P didn't open; probe: \(roadie.probeJSON)")
        roadie.app.typeKey("o", modifierFlags: .command)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(opens, 2, "⌘O still opens; probe: \(roadie.probeJSON)")
    }

    func testMenuRowRefusesABareKey() {
        launchReady()
        openShortcuts()
        startRecording("menu.play")
        roadie.app.typeKey("a", modifierFlags: [])
        expectWarning("menu.play", "Menu bar shortcuts must include ⌘.")
        expectValue("menu.play", Self.prompt)
        roadie.app.typeKey(.escape, modifierFlags: [])
        expectValue("menu.play", "⌃⌘X")
    }

    func testEscapeCancelsRecording() {
        launchReady()
        openShortcuts()
        startRecording("play")
        roadie.app.typeKey(.escape, modifierFlags: [])
        expectValue("play", "X")
        roadie.app.typeKey("k", modifierFlags: [])
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        expectValue("play", "X")
    }

    /// Recording ends on a click anywhere else; otherwise the next key, pressed for something else, rebinds the row.
    func testClickingElsewhereEndsRecording() {
        launchReady()
        openShortcuts()
        func expectIdle(_ action: String, shows value: String, line: UInt = #line) {
            expectValue(action, value, line: line)
            roadie.app.typeKey("m", modifierFlags: [])
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            expectValue(action, value, line: line)
        }

        // Another row's Reset.
        record("stop", "k", shows: "K")
        startRecording("play")
        roadie.click(reset("stop"))
        expectValue("stop", "V")
        expectIdle("play", shows: "X")

        // The row's own Reset.
        record("play", "a", shows: "A")
        startRecording("play")
        roadie.click(reset("play"))
        expectIdle("play", shows: "X")

        // Reset All, with this row already at its default.
        record("play", "a", shows: "A")
        startRecording("stop")
        roadie.click(resetAll)
        expectValue("play", "X")
        expectIdle("stop", shows: "V")
    }

    func testRecordingDoesNotFireTheMenu() {
        launchPlaying()
        openShortcuts()
        record("stop", "c", [.control, .command], shows: "⌃⌘C")
        expectStays("playing")
    }

    func testResetRowAndResetAll() {
        launchReady()
        openShortcuts()
        XCTAssertFalse(reset("play").isEnabled, "Reset is enabled at the default")
        XCTAssertFalse(resetAll.isEnabled, "Reset All is enabled with nothing changed")
        record("play", "a", shows: "A")
        XCTAssertTrue(roadie.wait { self.reset("play").isEnabled }, "Reset didn't enable after a change")
        roadie.click(reset("play"))
        expectValue("play", "X")
        XCTAssertTrue(roadie.wait { !self.reset("play").isEnabled }, "Reset stayed enabled at the default")

        record("play", "a", shows: "A")
        record("stop", "k", shows: "K")
        XCTAssertTrue(roadie.wait { self.resetAll.isEnabled }, "Reset All didn't enable")
        roadie.click(resetAll)
        expectValue("stop", "V")
        reveal(recorder("play"))
        expectValue("play", "X")
        XCTAssertTrue(roadie.wait { !self.resetAll.isEnabled }, "Reset All stayed enabled")
    }

    func testConflictAndReservedWarnings() {
        launchReady()
        openShortcuts()
        record("play", "c", shows: "C")
        expectWarning("play", "Used by Pause")
        expectWarning("pause", "Used by Play")
        roadie.click(reset("play"))
        XCTAssertTrue(roadie.wait { !self.warning("play").exists && !self.warning("pause").exists }, "the warnings stayed")

        record("menu.next", "q", .command, shows: "⌘Q")
        expectWarning("menu.next", "Reserved by macOS")
        XCTAssertEqual(roadie.app.state, .runningForeground, "⌘Q quit while recording")

        record("next", "q", shows: "Q")
        expectWarning("next", "this key is Queue")
    }

    func testBindingsSurviveRelaunch() {
        launchPlaying()
        openShortcuts()
        record("pause", "a", shows: "A")
        roadie.terminate()

        launchPlaying(keepingDefaults: true)
        openShortcuts()
        reveal(recorder("pause"))
        expectValue("pause", "A")
        closeSettings()
        focusMain()
        roadie.app.typeKey("a", modifierFlags: [])
        expectState("paused")
    }

    func testTextFieldKeepsTypingARecordedKey() {
        launchPlaying()
        openShortcuts()
        record("play", "a", shows: "A")
        closeSettings()
        focusMain()
        roadie.app.typeKey("c", modifierFlags: [])
        expectState("paused")
        roadie.app.typeKey("j", modifierFlags: .command)
        let search = element(AXID.Jump.search)
        XCTAssertTrue(search.waitForExistence(timeout: 5), "⌘J didn't open Jump to File")
        roadie.app.typeText("a")
        XCTAssertTrue(roadie.wait { self.roadie.value(of: search) == "a" }, "the field holds \"\(roadie.value(of: search))\"")
        expectStays("paused")
    }

    func testVisualizationKeysIgnoreRebinding() {
        launchPlaying(
            windows: [.main],
            extra: ["-RoadieVisRenderer", "classic", "-visualization.order", "sequential", "-RoadieVisSeed", "1"]
                + RoadieUIApp.Visualization.flashNoticeShown)
        openShortcuts()
        record("seekForward", "m", shows: "M")
        record("previous", "k", shows: "K")
        closeSettings()
        focusMain()
        let vis = roadie.visualization
        vis.open()
        XCTAssertTrue(vis.window.waitForExistence(timeout: 5), "vis.window never appeared")
        vis.window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).click()

        let changes = vis.probe?.presetChanges ?? 0
        roadie.app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertTrue(roadie.wait { (vis.probe?.presetChanges ?? 0) > changes }, "→ didn't change the preset: \(roadie.probeJSON)")

        roadie.app.typeKey("v", modifierFlags: [])
        expectState("stopped")
        roadie.app.typeKey("b", modifierFlags: [])
        roadie.app.typeKey("v", modifierFlags: [])
        expectState("stopped")
        if roadie.probe?.currentIndex == 0 {
            roadie.app.typeKey("b", modifierFlags: [])
            roadie.app.typeKey("v", modifierFlags: [])
            expectState("stopped")
        }
        let row = roadie.probe?.currentIndex ?? 1
        roadie.app.typeKey("z", modifierFlags: [])
        roadie.expectCurrentRow(row - 1)
    }
}
