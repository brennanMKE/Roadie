import AppKit
import SkinKit
import XCTest

@testable import Roadie

/// The skinned windows' `keyDown` follows the model's store, through the real controller's wiring (#0278).
@MainActor
final class SkinWindowShortcutTests: PlayerModelTestCase {
    private var received: [WinampHotkey] = []

    override func tearDown() async throws {
        received = []
        try await super.tearDown()
    }

    /// A controller on `model`, recording its window's hotkeys. It must outlive the key presses.
    private func makeController(_ model: PlayerModel, kind: SkinWindowKind = .main) -> SkinWindowController {
        let controller: SkinWindowController
        switch kind {
        case .main: controller = SkinWindowController(kind: kind, model: model, rootView: PlayerView())
        case .equalizer: controller = SkinWindowController(kind: kind, model: model, rootView: EqualizerView())
        case .playlist: controller = SkinWindowController(kind: kind, model: model, rootView: PlaylistView())
        }
        controller.window.onHotkey = { [weak self] in self?.received.append($0) }
        return controller
    }

    private func press(_ characters: String, isRepeat: Bool = false, in controller: SkinWindowController) throws {
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: isRepeat, keyCode: 0))
        controller.window.keyDown(with: event)
    }

    func testDefaultKeysReachTheHotkeyHandler() throws {
        let model = try makeModel()
        let expected: [(String, WinampHotkey)] = [
            ("z", .previous), ("x", .play), ("c", .pause), ("v", .stop), ("b", .next), (" ", .playPause),
            ("\u{F702}", .seekBack), ("\u{F703}", .seekForward), ("\u{F700}", .volumeUp), ("\u{F701}", .volumeDown),
            ("s", .toggleShuffle), ("r", .toggleRepeat), ("l", .openFile), ("j", .jumpToFile),
        ]
        for kind in [SkinWindowKind.main, .equalizer, .playlist(model.playlist.steps)] {
            let controller = makeController(model, kind: kind)
            received = []
            for (key, _) in expected { try press(key, in: controller) }
            XCTAssertEqual(received, expected.map(\.1))
        }
    }

    func testReboundKeyReachesTheHotkeyHandler() throws {
        let model = try makeModel()
        model.shortcuts.set(ShortcutBinding(key: "p"), for: .play)
        for kind in [SkinWindowKind.main, .equalizer, .playlist(model.playlist.steps)] {
            let controller = makeController(model, kind: kind)
            received = []
            try press("p", in: controller)
            XCTAssertEqual(received, [.play])
        }
    }

    func testOldKeyNoLongerFires() throws {
        let model = try makeModel()
        let controller = makeController(model)
        try press("x", in: controller)
        XCTAssertEqual(received, [.play])
        received = []
        model.shortcuts.set(ShortcutBinding(key: "p"), for: .play)
        try press("x", in: controller)
        XCTAssertEqual(received, [])
    }

    func testEveryWindowRowCanBeReboundInAWindow() throws {
        let model = try makeModel()
        let controller = makeController(model)
        let rows = ShortcutAction.allCases.filter { $0.scope == .skinnedWindow }
        XCTAssertEqual(rows.count, 14)
        for row in rows {
            model.shortcuts.resetAll()
            XCTAssertTrue(model.shortcuts.set(ShortcutBinding(key: "p"), for: row))
            received = []
            try press("p", in: controller)
            XCTAssertEqual(received, [row.hotkey], row.rawValue)
        }
    }

    func testSeekRepeatsAfterRebinding() throws {
        let model = try makeModel()
        let controller = makeController(model)
        model.shortcuts.set(ShortcutBinding(key: "a"), for: .seekBack)
        try press("a", isRepeat: true, in: controller)
        XCTAssertEqual(received, [.seekBack])
    }

    func testTransportDoesNotRepeatAfterRebinding() throws {
        let model = try makeModel()
        let controller = makeController(model)
        model.shortcuts.set(ShortcutBinding(key: "up"), for: .play)
        try press("\u{F700}", isRepeat: true, in: controller)
        XCTAssertEqual(received, [])
        try press("\u{F700}", in: controller)
        XCTAssertEqual(received, [.play])
    }
}
