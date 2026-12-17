# Shortcuts in Settings

Design for [#0276](../../issues/0276.md), milestone M21. Written 2026-11-04 against Roadie at `0f9c9bf`, with Batty's
`docs/shortcuts.md` and `BattyKit/Sources/BattyKit/Shortcuts/` as the reference for the UI. Section 9 turns it into
child issues #0277–#0279.

The user, 2026-11-04:

> Keep the Winamp 2 keys but let the user change any of them in Settings in a Shortcut section.

So the defaults are exactly today's keys, and every one of them gets a row. Nothing new becomes a default. Two
additions were considered and dropped by the user: ⌘←/⌘→ previous/next, and ↑/↓ moving the playlist selection. ↑/↓ stay
volume in every skinned window. (Return already plays the selection once the list has focus, and stays as it is.)

## 1. Decisions

| Question | Decision | Why |
|---|---|---|
| Are the bare key and the ⌃⌘ menu item one binding or two? | **Two rows.** One row is one binding: `Play` (X) and `Play` in the menu bar (⌃⌘X) | Nothing is derived, so nothing surprises. See §2 |
| Which actions? | Every `WinampHotkey` case in the window section (14), and every menu item that is the twin of one (13): 27 rows | "Any of them" |
| Rules for a row | Window rows: any key. Menu bar rows: **must include ⌘** | §3: keeps typing, and the Visualization window's keys |
| Where it lives | Pure `ShortcutBinding`, `ShortcutAction`, `ShortcutMap` in SkinKit; `ShortcutsStore` (`@Observable`) in App, owned by `PlayerModel` | The logic is tested without AppKit; defaults come from `configuration.defaults` |
| Persistence | Sparse JSON in `keyboardShortcuts`, decoded entry by entry | §5 |
| Routing | No `NSEvent` monitor. `SkinWindow.keyDown` and menu key equivalents, as today | Batty's monitor exists because of its terminal view; Roadie has none |
| Visualization window | **Out of scope.** Its keys stay literal, Z X C V B and ↑ ↓ included | §4 |
| Playlist list's Q, Delete, Return | **Stay fixed**; a window row using one gets a warning | Not Winamp's global keys (`docs/music-selection-features.md`), and they need no scope machinery |
| Repeat rule | Follows the **action**: seek and volume repeat, the rest don't | §6 |

## 2. One row, one binding

Today's defaults don't follow a formula, which rules out deriving the menu shortcut from the key:

| Action | Window key | Menu bar |
|---|---|---|
| Previous, Play, Pause, Stop, Next | Z X C V B | ⌃⌘Z ⌃⌘X ⌃⌘C ⌃⌘V ⌃⌘B |
| Play/Pause | Space | none |
| Seek back, forward | ← → | ⌃⌘← ⌃⌘→ |
| Volume up, down | ↑ ↓ | ⌃⌘↑ ⌃⌘↓ |
| Shuffle, Repeat | S R | ⌃⌘S ⌃⌘R |
| Play File… | L | ⌘O |
| Jump to File… | J | ⌘J |

Deriving "⌃⌘ + the key" also breaks on rebinding: Play moved to P would claim ⌃⌘P, Playlist Windowshade. With two rows,
moving Play to P changes one thing. The cost is a longer list (Batty has 33 rows), split into two sections:

- **Skinned Windows**: "These work while the main, equalizer or playlist window is in front."
- **Menu Bar**: "These work anywhere in Roadie, and must include ⌘."

## 3. Typing, and who gets a key first

AppKit offers a key to the menu bar's key equivalents before any view. A bare `z` as a key equivalent would take that
letter from the Library's search and Jump to File. So:

- A window row never becomes a key equivalent. `SkinWindow.keyDown` handles it at the end of the responder chain, in
  the three skinned windows only. Library, Jump to File and Settings are other windows and never reach it.
- A menu bar row must include ⌘. The recorder refuses anything else (beep, a hint under the row, an announcement), and
  decoding drops a stored one, so it can't arrive from a hand-edited or older file.
- ⌃-only and ⌥-only combos are refused on a menu bar row by the same ⌘ rule: ⌃A and ⌃K edit text, ⌥ types characters.
  A window row may use them, as it may any key: `keyDown` gets ⌃A only after everything ahead of it passed on it, so a
  text field keeps its keys.

## 4. The Visualization window

Its keys are `VisKeyMap`'s, in a plain `NSWindow` whose host view is first responder. It isn't a `SkinWindow`, so window
rows can't reach it, and `VisKeyMap` ignores anything with ⌘ or ⌃, so a menu bar row (always ⌘) can't take one of its
keys. Rebinding therefore can't stop ←/→ changing the preset, and no code in that window changes. A test pins it. The
cost: Z X C V B there stay Z X C V B after the main window's are rebound, which the help page says.

## 5. Model and persistence

```swift
// SkinKit/Shortcuts/
struct ShortcutBinding: Codable, Hashable, Sendable {
    var key: String                         // "z", "!", "space", "left", "return", "delete", "f5", "pageUp"…
    var modifiers: MainMenuShortcut.Modifiers
    init?(charactersIgnoringModifiers:command:control:option:shift:)   // the one normaliser
    var displayString: String               // ⌃⌥⇧⌘ order, then the key: "⌃⌘Z", "Space", "←"
    var menuShortcut: MainMenuShortcut      // AppKit's characters: "\u{F702}", " ", "\r", "\u{8}"
    func isValid(in scope: ShortcutScope) -> Bool
}
enum ShortcutScope { case skinnedWindow, menuBar }
enum ShortcutAction: String, CaseIterable, Sendable {   // rawValue: the persistence key, append-only
    case previous, play, … , jumpToFile                 // "previous", …
    case menuPrevious = "menu.previous", …
    var scope: ShortcutScope; var hotkey: WinampHotkey; var title: String
    var defaultBinding: ShortcutBinding; var repeats: Bool
}
struct ShortcutMap: Equatable, Sendable {
    static let defaults: ShortcutMap
    func binding(for: ShortcutAction) -> ShortcutBinding
    func hotkey(charactersIgnoringModifiers:command:control:option:shift:isRepeat:) -> WinampHotkey?
    func warning(for: ShortcutAction) -> ShortcutWarning?
    mutating func set(_:for:) -> Bool; mutating func reset(_:); mutating func resetAll()
    init(data: Data?); func encoded() -> Data?
}
```

The normaliser serves the recorder and the resolver, so what is recorded is what matches:

- Letters are lowercased, so Caps Lock changes nothing, and ⇧ comes from the flag.
- A shifted symbol drops ⇧, because the character carries it: ⇧1 is `"!"` with no ⇧. AppKit's key equivalents read it
  the same way.
- Enter is `return`; forward delete is `delete`.
- Tab, ⇧Tab and Esc aren't bindable (nil): the recorder needs them, and so does keyboard navigation.

`WinampHotkeys.hotkey(...)` keeps its signature and calls `ShortcutMap.defaults`, so `WinampHotkeysTests` stays
unchanged as the proof that the defaults are today's keys.

Format, in `configuration.defaults` under `keyboardShortcuts`:

```json
{"version": 1, "bindings": {"play": {"key": "a", "modifiers": 0}}}
```

- **Sparse**: only rows that differ from the default. Reset removes the entry, and a later change of default reaches
  everyone who didn't touch that row.
- **Tolerant**: each entry decodes alone. An unknown action, a malformed entry, a key name this version doesn't know or
  a modifier bit Roadie doesn't have, or a menu bar row without ⌘ falls back to that row's default and keeps the rest. Garbage data is all defaults. A higher
  `version` still reads what it can.

## 6. The repeat rule

Today's rule is arrows repeat, letters don't, and those are the same thing as seek and volume repeat, transport
doesn't. Rebinding separates the two. It follows the action: Seek on `a` repeats while held, Play on ↑ doesn't re-fire.

## 7. Warnings

Warn and save, as Batty does, except the refusal in §3. A row shows at most one, in this order:

| Warning | When | Text |
|---|---|---|
| `.reserved` | ⌘Q ⌘H ⌥⌘H ⌘M ⌘W ⌘\` ⌘, ⌘Space ⌃⌘Space ⌃⌘Q ⇧⌘3 ⇧⌘4 ⇧⌘5 | Reserved by macOS. Choose a different shortcut. |
| `.usedBy(action)` | Another row with the same binding and a different `hotkey`, in any section. Both rows warn; the first in catalog order wins | Used by Pause |
| `.usedByMenu(title)` | A fixed menu bar shortcut (`ShortcutMap.fixedMenuBar`): ⌘S, ⌘K, ⌘L, ⌥⌘R, ⌘1–3, ⌃⌘W/E/P/L, ⌥⌘O, ⇧⌘O, ⌘], ⌘[, ⇧⌘R, ⌥⌘1–3, ⌥⌘L, ⌥⌘S, ⇧⌘K, ⌥⌘K, ⌘N, ⌘I, ⌘⌫, ⌥⌘W, ⌘?, ⌘Q (`.reserved` shows first), Edit's ⌘A/C/V/X/Z and ⇧⌘Z | Used by Skin Library… in the menu bar |
| `.playlistKey(title)` | A window row on bare Q, Delete or Return | In the playlist editor's list this key is Queue. |

⌘Tab isn't listed because Tab can't be bound. ⇧⌘3, 4 and 5 are stored as ⌘#, ⌘$ and ⌘%, because §5 drops ⇧ from a symbol,
so they match a US layout only. On another layout the binding saves without the warning. Fixing that would mean storing
key codes, which isn't worth it for an advisory.

The window row Play on ⌃⌘X beside the menu row Play on ⌃⌘X is harmless (same `hotkey`), so no warning. The defaults show
none, which a test pins.

## 8. How a change reaches everything

There are no notifications. Everything reads the map when it needs it:

- **`SkinWindow.keyDown`** calls a closure for the current map on each key.
- **SwiftUI menu bar**: `PlaybackMenuItems` is already a view "so the items re-evaluate"; reading
  `model.shortcuts.map` in its body makes Observation update `.keyboardShortcut` at once. File › Open… moves into a
  small view for the same reason (`Commands` bodies aren't re-evaluated).
- **Skinned menus**: `MainMenuState` gains `shortcuts: ShortcutMap = .defaults`, and `MainMenu` reads from it instead of
  its literals. `mainMenuState` is built on each pop-up, so it is always current, and it can't drift from the menu bar.
  `shortcutsMatchMenuBar` keeps passing at the defaults.

**Recorder and accessibility.** Batty starts recording on first responder and can record Tab, which traps a keyboard
user. Roadie's recorder is a button: focus doesn't record. A click, Space, Return or AXPress starts it. While recording,
the next key commits, Esc cancels, Tab cancels and moves on, a click anywhere else cancels (a local mouse monitor that lives only while recording; keys are still not routed through a monitor, §1), and modifier-only presses do nothing.
`performKeyEquivalent` swallows the key only while recording, so a menu item doesn't fire. VoiceOver reads a button
labelled "Play shortcut" with value "X" or "Press a shortcut…", and commits and refusals are announced. A focus ring
shows with Full Keyboard Access.

**Test hooks.** None are needed: UI tests record through the real recorder on test mode's defaults suite. The store
takes `configuration.defaults` and never names `.standard`.

## 9. Children

1. #0277: the model in SkinKit, and `MainMenu` reading it. No App change.
2. #0278: the App reads the map: store, `SkinWindow`, menu bar. Nothing a user can see changes.
3. #0279: Settings › Shortcuts, the recorder, UI tests, help, changelog, test inventory.
