import Foundation

/// Why a row's binding may not do what it says (design §7). A row shows at most one; the binding is still saved.
public enum ShortcutWarning: Equatable, Sendable {
    case reserved
    case usedBy(ShortcutAction)
    case usedByMenu(String)
    case playlistKey(String)

    public var text: String {
        switch self {
        case .reserved: "Reserved by macOS. Choose a different shortcut."
        case .usedBy(let action): "Used by \(action.title)"
        case .usedByMenu(let title): "Used by \(title) in the menu bar"
        case .playlistKey(let title): "In the playlist editor's list this key is \(title)."
        }
    }
}

/// The user's bindings: sparse overrides of each row's default (#0277).
public struct ShortcutMap: Equatable, Sendable {
    public static let defaults = ShortcutMap()

    private var overrides: [ShortcutAction: ShortcutBinding] = [:]

    public init() {}

    public func binding(for action: ShortcutAction) -> ShortcutBinding {
        overrides[action] ?? action.defaultBinding
    }

    /// False and no change when the binding isn't valid for the row. Setting the default removes the override.
    @discardableResult
    public mutating func set(_ binding: ShortcutBinding, for action: ShortcutAction) -> Bool {
        guard binding.isValid(in: action.scope) else { return false }
        overrides[action] = binding == action.defaultBinding ? nil : binding
        return true
    }

    public mutating func reset(_ action: ShortcutAction) {
        overrides[action] = nil
    }

    public mutating func resetAll() {
        overrides = [:]
    }

    /// The hotkey for a key press in a skinned window: the first window row with that binding, nil on a repeat unless
    /// the row repeats. Menu bar rows aren't searched: AppKit handles those, and a disabled item falling through must
    /// stay unhandled.
    public func hotkey(
        charactersIgnoringModifiers characters: String,
        command: Bool, control: Bool, option: Bool, shift: Bool, isRepeat: Bool
    ) -> WinampHotkey? {
        guard
            let pressed = ShortcutBinding(
                charactersIgnoringModifiers: characters, command: command, control: control, option: option, shift: shift),
            let action = ShortcutAction.allCases.first(where: { $0.scope == .skinnedWindow && binding(for: $0) == pressed }),
            !isRepeat || action.repeats
        else { return nil }
        return action.hotkey
    }

    public func warning(for action: ShortcutAction) -> ShortcutWarning? {
        let bound = binding(for: action)
        if Self.reserved.contains(bound) { return .reserved }
        if let other = ShortcutAction.allCases.first(where: { $0.hotkey != action.hotkey && binding(for: $0) == bound }) {
            return .usedBy(other)
        }
        if let fixed = Self.fixedMenuBar.first(where: { $0.0 == bound.menuShortcut }) {
            return .usedByMenu(fixed.1)
        }
        if action.scope == .skinnedWindow, let key = Self.playlistKeys.first(where: { $0.0 == bound }) {
            return .playlistKey(key.1)
        }
        return nil
    }

    /// macOS's own combos. ⌘Tab isn't listed because Tab isn't bindable; ⇧⌘3, 4 and 5 are their shifted symbols, since
    /// the normaliser drops ⇧ there.
    public static let reserved: [ShortcutBinding] = [
        ShortcutBinding(key: "q", modifiers: .command),
        ShortcutBinding(key: "h", modifiers: .command),
        ShortcutBinding(key: "h", modifiers: [.option, .command]),
        ShortcutBinding(key: "m", modifiers: .command),
        ShortcutBinding(key: "w", modifiers: .command),
        ShortcutBinding(key: "`", modifiers: .command),
        ShortcutBinding(key: ",", modifiers: .command),
        ShortcutBinding(key: "space", modifiers: .command),
        ShortcutBinding(key: "space", modifiers: [.control, .command]),
        ShortcutBinding(key: "q", modifiers: [.control, .command]),
        ShortcutBinding(key: "#", modifiers: .command),
        ShortcutBinding(key: "$", modifiers: .command),
        ShortcutBinding(key: "%", modifiers: .command),
    ]

    /// The playlist editor's list keeps these (design §7): `PlaylistWindowOverlays.keyDown`.
    public static let playlistKeys: [(ShortcutBinding, String)] = [
        (ShortcutBinding(key: "q"), "Queue"),
        (ShortcutBinding(key: "delete"), "Remove"),
        (ShortcutBinding(key: "return"), "Play"),
    ]

    /// The menu bar's shortcuts that aren't rows, from `RoadieApp`, `SkinsCommands`, `PlaybackCommands`, `MainMenu`,
    /// `PlaylistMenu`, `LibraryWindowView`, `ArtistListView`, `RadioStationsWindowView`, and the system's items: the Edit menu, Close All (⌥⌘W) and
    /// Help (⌘?).
    public static let fixedMenuBar: [(MainMenuShortcut, String)] = {
        let control: MainMenuShortcut.Modifiers = [.control, .command]
        let option: MainMenuShortcut.Modifiers = [.option, .command]
        let shift: MainMenuShortcut.Modifiers = [.shift, .command]
        return [
            (MainMenuShortcut("s"), "Save Playlist\u{2026}"),
            (MainMenuShortcut("k"), "Skin Library\u{2026}"),
            (MainMenuShortcut("l"), "Library"),
            (MainMenuShortcut("r", option), "Radio Stations"),
            (MainMenuShortcut("1"), "Player"),
            (MainMenuShortcut("2"), "Equalizer"),
            (MainMenuShortcut("3"), "Playlist Editor"),
            (MainMenuShortcut("q"), "Quit Roadie"),
            (MainMenuShortcut("w", control), "Windowshade"),
            (MainMenuShortcut("e", control), "EQ Windowshade"),
            (MainMenuShortcut("p", control), "Playlist Windowshade"),
            (MainMenuShortcut("l", control), "Favorite Current Track"),
            (MainMenuShortcut("o", option), "Add to Playlist\u{2026}"),
            (MainMenuShortcut("o", shift), "Open Skin\u{2026}"),
            (MainMenuShortcut("]"), "Next Skin"),
            (MainMenuShortcut("["), "Previous Skin"),
            (MainMenuShortcut("r", shift), "Random Skin"),
            (MainMenuShortcut("1", option), "Sort by Title"),
            (MainMenuShortcut("2", option), "Sort by File Name"),
            (MainMenuShortcut("3", option), "Sort by Path and File Name"),
            (MainMenuShortcut("l", option), "Load Playlist\u{2026}"),
            (MainMenuShortcut("s", option), "Save Playlist\u{2026}"),
            (MainMenuShortcut("k", shift), "Visualization"),
            (MainMenuShortcut("k", option), "Visualization Settings\u{2026}"),
            (MainMenuShortcut("n"), "New Playlist"),
            (MainMenuShortcut("i"), "Edit Station\u{2026}"),
            (MainMenuShortcut("\u{8}"), "Delete Playlist"),
            (MainMenuShortcut("w", option), "Close All"),
            (MainMenuShortcut("?"), "Roadie Help"),
            (MainMenuShortcut("a"), "Select All"),
            (MainMenuShortcut("c"), "Copy"),
            (MainMenuShortcut("v"), "Paste"),
            (MainMenuShortcut("x"), "Cut"),
            (MainMenuShortcut("z"), "Undo"),
            (MainMenuShortcut("z", shift), "Redo"),
        ]
    }()

    // MARK: Persistence

    /// Reads what it can (design §5): garbage is all defaults, a higher version still reads, and an entry that is
    /// unknown, malformed or invalid falls back to that row's default and keeps the rest.
    public init(data: Data?) {
        guard let data, let file = try? JSONDecoder().decode(StoredFile.self, from: data) else { return }
        for (name, entry) in file.bindings {
            guard let action = ShortcutAction(rawValue: name), let binding = entry.binding else { continue }
            set(binding, for: action)
        }
    }

    /// `{"version": 1, "bindings": {"play": {"key": "a", "modifiers": 0}}}`, or nil when there are no overrides.
    public func encoded() -> Data? {
        guard !overrides.isEmpty else { return nil }
        let bindings = Dictionary(uniqueKeysWithValues: overrides.map { ($0.key.rawValue, $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(EncodedFile(version: 1, bindings: bindings))
    }

    private struct EncodedFile: Encodable {
        let version: Int
        let bindings: [String: ShortcutBinding]
    }

    private struct StoredFile: Decodable {
        let bindings: [String: StoredEntry]
    }

    /// Decodes alone, so one bad entry can't fail the rest.
    private struct StoredEntry: Decodable {
        let binding: ShortcutBinding?

        init(from decoder: Decoder) throws {
            binding = try? ShortcutBinding(from: decoder)
        }
    }
}
