import AppKit
import Carbon.HIToolbox
import SkinKit
import XCTest

@testable import Roadie

/// The recorder's states and keys, on a real first responder in an off-screen window (#0279).
@MainActor
final class ShortcutRecorderTests: XCTestCase {
    private var window: NSWindow!
    private var recorder: ShortcutRecorderView!
    private var other: NSView!
    private var committed: [ShortcutBinding] = []
    private var accepts = true

    override func setUp() async throws {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        recorder = ShortcutRecorderView(frame: NSRect(x: 0, y: 0, width: 130, height: 24))
        recorder.title = "Play"
        recorder.displayString = "X"
        recorder.onCommit = { [weak self] in
            self?.committed.append($0)
            return self?.accepts ?? false
        }
        other = FocusableView(frame: NSRect(x: 0, y: 50, width: 130, height: 24))
        window.contentView?.addSubview(recorder)
        window.contentView?.addSubview(other)
        recorder.nextKeyView = other
        other.nextKeyView = recorder
    }

    override func tearDown() async throws {
        window.close()
        window = nil
        recorder = nil
        other = nil
        committed = []
        accepts = true
    }

    private final class FocusableView: NSView {
        override var acceptsFirstResponder: Bool { true }
        override var canBecomeKeyView: Bool { true }
    }

    private func key(
        _ characters: String, _ keyCode: Int, _ flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false
    ) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: isRepeat,
                keyCode: UInt16(keyCode)))
    }

    private func startRecording() {
        XCTAssertTrue(recorder.accessibilityPerformPress())
        XCTAssertTrue(recorder.isRecording)
    }

    func testFocusDoesNotStartRecording() {
        XCTAssertTrue(window.makeFirstResponder(recorder))
        XCTAssertFalse(recorder.isRecording)
    }

    func testSpaceStartsRecordingWhenIdle() throws {
        window.makeFirstResponder(recorder)
        recorder.keyDown(with: try key(" ", kVK_Space))
        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(committed, [], "the Space that starts recording isn't recorded")
        // Held down, it repeats: that isn't a key to record.
        recorder.keyDown(with: try key(" ", kVK_Space, isRepeat: true))
        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(committed, [])
    }

    func testAccessibilityPressStartsRecording() {
        XCTAssertTrue(recorder.accessibilityPerformPress())
        XCTAssertTrue(recorder.isRecording)
        XCTAssertTrue(window.firstResponder === recorder)
    }

    func testKeyCommitsAndEndsRecording() throws {
        startRecording()
        recorder.keyDown(with: try key("A", kVK_ANSI_A, .shift))
        XCTAssertEqual(committed, [ShortcutBinding(key: "a", modifiers: .shift)])
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(recorder.displayString, "⇧A")
        XCTAssertTrue(window.firstResponder === recorder, "a keyboard user keeps their place")
    }

    func testSpaceIsRecordedWhileRecording() throws {
        startRecording()
        recorder.keyDown(with: try key(" ", kVK_Space))
        XCTAssertEqual(committed, [ShortcutBinding(key: "space")])
        XCTAssertFalse(recorder.isRecording)
    }

    func testEscapeCancels() throws {
        startRecording()
        recorder.keyDown(with: try key("\u{1B}", kVK_Escape))
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(committed, [])
        XCTAssertEqual(recorder.displayString, "X")
    }

    func testTabCancelsAndRecordsNothing() throws {
        startRecording()
        recorder.keyDown(with: try key("\t", kVK_Tab))
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(committed, [])
        XCTAssertTrue(window.firstResponder === other, "Tab moves on")

        startRecording()
        recorder.keyDown(with: try key("\u{19}", kVK_Tab, .shift))
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(committed, [])
        XCTAssertTrue(window.firstResponder === other, "⇧Tab moves back")
    }

    func testRefusedKeyKeepsRecording() throws {
        accepts = false
        startRecording()
        recorder.keyDown(with: try key("a", kVK_ANSI_A))
        XCTAssertEqual(committed.count, 1)
        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(recorder.displayString, "X")

        // A key the normaliser won't take is a refusal too, and never reaches onCommit.
        recorder.keyDown(with: try key("ab", kVK_ANSI_A))
        XCTAssertEqual(committed.count, 1)
        XCTAssertTrue(recorder.isRecording)

        accepts = true
        recorder.keyDown(with: try key("a", kVK_ANSI_A, .command))
        XCTAssertFalse(recorder.isRecording)
    }

    func testKeyEquivalentSwallowedOnlyWhileRecording() throws {
        let event = try key("c", kVK_ANSI_C, [.control, .command])
        window.makeFirstResponder(recorder)
        XCTAssertFalse(recorder.performKeyEquivalent(with: event), "idle: the menu bar gets it")
        XCTAssertEqual(committed, [])

        startRecording()
        XCTAssertTrue(recorder.performKeyEquivalent(with: event))
        XCTAssertEqual(committed, [ShortcutBinding(key: "c", modifiers: [.control, .command])])
    }

    func testAccessibilityLabelAndValue() {
        XCTAssertTrue(recorder.isAccessibilityElement())
        XCTAssertEqual(recorder.accessibilityRole(), .button)
        XCTAssertEqual(recorder.accessibilityLabel(), "Play shortcut")
        XCTAssertEqual(recorder.accessibilityValue() as? String, "X")
        startRecording()
        XCTAssertEqual(recorder.accessibilityValue() as? String, "Press a shortcut…")
    }
}

final class ShortcutRowTextTests: XCTestCase {
    func testWarningTextNamesTheOtherAction() {
        XCTAssertEqual(ShortcutWarning.reserved.text, "Reserved by macOS. Choose a different shortcut.")
        XCTAssertEqual(ShortcutWarning.usedBy(.pause).text, "Used by Pause")
        XCTAssertEqual(ShortcutWarning.usedByMenu("Skin Library…").text, "Used by Skin Library… in the menu bar")
        XCTAssertEqual(ShortcutWarning.playlistKey("Queue").text, "In the playlist editor's list this key is Queue.")
    }
}
