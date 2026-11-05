import Testing
@testable import SkinKit

struct ShortcutBindingTests {
    private func event(_ c: String, command: Bool = false, control: Bool = false, option: Bool = false,
                       shift: Bool = false) -> ShortcutBinding? {
        ShortcutBinding(charactersIgnoringModifiers: c, command: command, control: control, option: option, shift: shift)
    }

    @Test func eventNormalisesCapsLockAndShift() {
        #expect(event("Z") == ShortcutBinding(key: "z"))
        #expect(event("z") == ShortcutBinding(key: "z"))
        #expect(event("Z", shift: true) == ShortcutBinding(key: "z", modifiers: .shift))
    }

    @Test func shiftedSymbolsDropShift() {
        #expect(event("!", shift: true) == ShortcutBinding(key: "!"))
        #expect(event("1", shift: true) == ShortcutBinding(key: "1"))
        #expect(event("#", command: true, shift: true) == ShortcutBinding(key: "#", modifiers: .command))
        #expect(event("\u{F702}", shift: true) == ShortcutBinding(key: "left", modifiers: .shift))
    }

    @Test func enterAndForwardDeleteShareANamedKey() {
        #expect(event("\r")?.key == "return")
        #expect(event("\u{3}")?.key == "return")
        #expect(event("\u{7F}")?.key == "delete")
        #expect(event("\u{F728}")?.key == "delete")
    }

    @Test func tabAndEscapeAreNotBindable() {
        for c in ["\t", "\u{19}", "\u{1B}", "", "ab", "\r\n", "\u{F72F}"] { #expect(event(c) == nil) }
        #expect(event("\t", shift: true) == nil)
    }

    @Test func displayUsesMacModifierOrder() {
        let all = event("z", command: true, control: true, option: true, shift: true)
        #expect(all?.displayString == "⌃⌥⇧⌘Z")
        #expect(ShortcutBinding(key: "x", modifiers: [.command, .control]).displayString == "⌃⌘X")
    }

    @Test func namedKeysDisplayGlyphs() {
        let expected = [
            "left": "←", "right": "→", "up": "↑", "down": "↓", "space": "Space", "return": "↩", "delete": "⌫",
            "home": "↖", "end": "↘", "pageUp": "⇞", "pageDown": "⇟", "f5": "F5", "f20": "F20",
        ]
        for (key, glyph) in expected { #expect(ShortcutBinding(key: key).displayString == glyph) }
    }

    @Test func menuShortcutUsesAppKitCharacters() {
        let expected = [
            "up": "\u{F700}", "down": "\u{F701}", "left": "\u{F702}", "right": "\u{F703}", "space": " ", "return": "\r",
            "delete": "\u{8}", "home": "\u{F729}", "end": "\u{F72B}", "pageUp": "\u{F72C}", "pageDown": "\u{F72D}",
            "f1": "\u{F704}", "f20": "\u{F717}", "z": "z",
        ]
        for (key, character) in expected {
            #expect(ShortcutBinding(key: key, modifiers: .command).menuShortcut == MainMenuShortcut(character))
        }
    }

    @Test func menuScopeRequiresCommand() {
        #expect(ShortcutBinding(key: "z", modifiers: .command).isValid(in: .menuBar))
        #expect(!ShortcutBinding(key: "z").isValid(in: .menuBar))
        #expect(!ShortcutBinding(key: "z", modifiers: .control).isValid(in: .menuBar))
        #expect(!ShortcutBinding(key: "z", modifiers: .option).isValid(in: .menuBar))
    }

    @Test func windowScopeAcceptsABareKey() {
        #expect(ShortcutBinding(key: "z").isValid(in: .skinnedWindow))
        #expect(ShortcutBinding(key: "f5").isValid(in: .skinnedWindow))
        #expect(!ShortcutBinding(key: "warp").isValid(in: .skinnedWindow))
        #expect(!ShortcutBinding(key: "Z").isValid(in: .skinnedWindow))
        #expect(!ShortcutBinding(key: "\t").isValid(in: .skinnedWindow))
        #expect(!ShortcutBinding(key: "z", modifiers: MainMenuShortcut.Modifiers(rawValue: 1 << 9)).isValid(in: .skinnedWindow))
    }
}
