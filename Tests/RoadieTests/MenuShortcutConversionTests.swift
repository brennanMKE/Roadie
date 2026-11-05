import AppKit
import SkinKit
import SwiftUI
import XCTest

@testable import Roadie

/// `KeyboardShortcut.init(_: MainMenuShortcut)`, from what a binding hands the menu bar (#0278).
@MainActor
final class MenuShortcutConversionTests: PlayerModelTestCase {
    func testConvertsLettersArrowsAndNamedKeys() {
        let expected: [(String, KeyEquivalent)] = [
            ("z", "z"), ("left", .leftArrow), ("right", .rightArrow), ("up", .upArrow), ("down", .downArrow),
            ("space", .space), ("return", .return), ("delete", .delete), ("pageUp", .pageUp), ("f5", "\u{F708}"),
        ]
        for (key, equivalent) in expected {
            let shortcut = KeyboardShortcut(ShortcutBinding(key: key, modifiers: .command).menuShortcut)
            XCTAssertEqual(shortcut.key.character, equivalent.character, key)
            XCTAssertEqual(shortcut.modifiers, .command, key)
        }
        let all = KeyboardShortcut(MainMenuShortcut("x", [.command, .control, .option, .shift]))
        XCTAssertEqual(all.modifiers, [.command, .control, .option, .shift])
    }

    /// Every key equivalent of the hosted app's menu bar is a row's default, or a warning can name it (#0277 review).
    /// The Library window's ⌘N and ⌘⌫ are buttons, not menu items, so this doesn't reach them.
    func testFixedMenuBarCoversTheRealMenuBar() async throws {
        try await waitUntil("the SwiftUI menu bar") { NSApp.mainMenu?.items.contains { $0.title == "Playback" } == true }
        let known = ShortcutAction.allCases.map(\.defaultBinding.menuShortcut)
            + ShortcutMap.fixedMenuBar.map(\.0)
            + ShortcutMap.reserved.map(\.menuShortcut)
        var unknown: [String] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let submenu = item.submenu { walk(submenu) }
                // The system's Dictation and Emoji items use Globe, which no binding has, so they aren't bare D and E.
                guard !item.keyEquivalent.isEmpty, !item.keyEquivalentModifierMask.contains(.function) else { continue }
                let shortcut = Self.shortcut(of: item)
                if !known.contains(shortcut) { unknown.append("\(item.title): \(shortcut)") }
            }
        }
        walk(try XCTUnwrap(NSApp.mainMenu))
        XCTAssertEqual(unknown, [])
    }

    /// An uppercase key equivalent is AppKit's spelling of ⇧.
    private static func shortcut(of item: NSMenuItem) -> MainMenuShortcut {
        let mask = item.keyEquivalentModifierMask
        var modifiers: MainMenuShortcut.Modifiers = []
        if mask.contains(.command) { modifiers.insert(.command) }
        if mask.contains(.option) { modifiers.insert(.option) }
        if mask.contains(.control) { modifiers.insert(.control) }
        let key = item.keyEquivalent.lowercased()
        if mask.contains(.shift) || key != item.keyEquivalent { modifiers.insert(.shift) }
        return MainMenuShortcut(key, modifiers)
    }
}
