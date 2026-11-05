/// A key and its modifiers, as the Shortcuts settings store it (#0277). `key` is a lowercase single character or a name
/// from `namedKeys`, so what the recorder saves is what a key press resolves to.
public struct ShortcutBinding: Codable, Hashable, Sendable {
    public var key: String
    public var modifiers: MainMenuShortcut.Modifiers

    public init(key: String, modifiers: MainMenuShortcut.Modifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// The one normaliser, for the recorder and the resolver. Nil for empty, multi-character and unknown function keys,
    /// and for Tab and Esc, which the recorder and keyboard navigation need.
    public init?(
        charactersIgnoringModifiers characters: String,
        command: Bool, control: Bool, option: Bool, shift: Bool
    ) {
        var modifiers: MainMenuShortcut.Modifiers = []
        if command { modifiers.insert(.command) }
        if control { modifiers.insert(.control) }
        if option { modifiers.insert(.option) }
        if shift { modifiers.insert(.shift) }

        if let name = Self.eventKeys[characters] {
            self.init(key: name, modifiers: modifiers)
            return
        }
        guard characters.count == 1, Self.isTypedCharacter(characters), let character = characters.first else { return nil }
        // A symbol or digit carries ⇧ in its character (⇧1 is "!"); a letter is lowercased, so Caps Lock changes nothing.
        if !character.isLetter { modifiers.remove(.shift) }
        self.init(key: characters.lowercased(), modifiers: modifiers)
    }

    /// ⌃⌥⇧⌘ order, then the key: "⌃⌘Z", "Space", "←".
    public var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + (Self.namedKeys[key]?.glyph ?? key.uppercased())
    }

    /// The characters AppKit and `KeyEquivalent` want.
    public var menuShortcut: MainMenuShortcut {
        MainMenuShortcut(Self.namedKeys[key]?.character ?? key, modifiers)
    }

    /// The key is known, the modifiers are ones Roadie has, and a menu bar row includes ⌘ (design §3).
    public func isValid(in scope: ShortcutScope) -> Bool {
        guard isKnownKey, modifiers.isSubset(of: [.command, .control, .option, .shift]) else { return false }
        return scope == .skinnedWindow || modifiers.contains(.command)
    }

    private var isKnownKey: Bool {
        Self.namedKeys[key] != nil || (key.count == 1 && Self.isTypedCharacter(key) && key == key.lowercased())
    }

    /// A character a key types: not a control character, whitespace or AppKit's private-use function keys.
    private static func isTypedCharacter(_ text: String) -> Bool {
        guard let scalar = text.unicodeScalars.first else { return false }
        return scalar.properties.generalCategory != .control && scalar.properties.generalCategory != .privateUse
            && !scalar.properties.isWhitespace
    }

    /// Each named key's AppKit character and its glyph.
    private static let namedKeys: [String: (character: String, glyph: String)] = {
        var keys: [String: (character: String, glyph: String)] = [
            "up": ("\u{F700}", "↑"), "down": ("\u{F701}", "↓"), "left": ("\u{F702}", "←"), "right": ("\u{F703}", "→"),
            "space": (" ", "Space"), "return": ("\r", "↩"), "delete": ("\u{8}", "⌫"),
            "home": ("\u{F729}", "↖"), "end": ("\u{F72B}", "↘"), "pageUp": ("\u{F72C}", "⇞"), "pageDown": ("\u{F72D}", "⇟"),
        ]
        for number in 1...20 {
            let character = String(Character(Unicode.Scalar(UInt32(0xF703 + number))!))
            keys["f\(number)"] = (character, "F\(number)")
        }
        return keys
    }()

    /// What a key press reports for each named key. Delete arrives as `\u{7F}`, not the key equivalent's `\u{8}`.
    private static let eventKeys: [String: String] = {
        var keys = Dictionary(uniqueKeysWithValues: namedKeys.map { ($0.value.character, $0.key) })
        keys["\u{8}"] = nil
        keys["\u{7F}"] = "delete"
        keys["\u{F728}"] = "delete"
        keys["\u{3}"] = "return"
        return keys
    }()
}
