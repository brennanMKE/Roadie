import SkinKit
import SwiftUI
import XCTest

@testable import Roadie

/// `KeyboardShortcut.init(_: MainMenuShortcut)`, from what a binding hands the menu bar (#0278).
final class MenuShortcutConversionTests: XCTestCase {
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
}
