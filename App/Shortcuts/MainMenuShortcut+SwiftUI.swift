import SkinKit
import SwiftUI

extension KeyboardShortcut {
    /// SkinKit's shortcut as a menu bar item's. `key` is one character, in AppKit's spelling (`\u{F702}`, `\r`).
    init(_ shortcut: MainMenuShortcut) {
        var modifiers: EventModifiers = []
        if shortcut.modifiers.contains(.command) { modifiers.insert(.command) }
        if shortcut.modifiers.contains(.option) { modifiers.insert(.option) }
        if shortcut.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if shortcut.modifiers.contains(.control) { modifiers.insert(.control) }
        self.init(KeyEquivalent(Character(shortcut.key)), modifiers: modifiers)
    }
}
