import Testing
@testable import SkinKit

struct ShortcutMapTests {
    private func press(_ map: ShortcutMap, _ c: String, command: Bool = false, control: Bool = false,
                       isRepeat: Bool = false) -> WinampHotkey? {
        map.hotkey(charactersIgnoringModifiers: c, command: command, control: control, option: false, shift: false,
                   isRepeat: isRepeat)
    }

    private func rebind(_ action: ShortcutAction, _ binding: ShortcutBinding) -> ShortcutMap {
        var map = ShortcutMap()
        let accepted = map.set(binding, for: action)
        #expect(accepted)
        return map
    }

    @Test func defaultsHaveNoWarnings() {
        for action in ShortcutAction.allCases { #expect(ShortcutMap.defaults.warning(for: action) == nil) }
    }

    @Test func reboundKeyResolves() {
        #expect(press(rebind(.play, ShortcutBinding(key: "a")), "a") == .play)
    }

    @Test func oldKeyStopsAfterRebinding() {
        #expect(press(rebind(.play, ShortcutBinding(key: "a")), "x") == nil)
    }

    @Test func everyWindowRowCanBeRebound() {
        for action in ShortcutAction.allCases where action.scope == .skinnedWindow {
            #expect(press(rebind(action, ShortcutBinding(key: "f5")), "\u{F708}") == action.hotkey)
        }
    }

    @Test func windowRowTakesControlOnlyAndOptionOnly() {
        let control = rebind(.play, ShortcutBinding(key: "a", modifiers: .control))
        #expect(press(control, "a", control: true) == .play)
        #expect(press(control, "a") == nil)
        let option = rebind(.play, ShortcutBinding(key: "a", modifiers: .option))
        #expect(
            option.hotkey(charactersIgnoringModifiers: "a", command: false, control: false, option: true, shift: false,
                          isRepeat: false) == .play)
    }

    @Test func seekOnALetterRepeats() {
        #expect(press(rebind(.seekForward, ShortcutBinding(key: "a")), "a", isRepeat: true) == .seekForward)
    }

    @Test func playOnAnArrowDoesNotRepeat() {
        let map = rebind(.play, ShortcutBinding(key: "up"))
        #expect(press(map, "\u{F700}") == .play)
        #expect(press(map, "\u{F700}", isRepeat: true) == nil)
    }

    @Test func menuRowsAreNotResolvedInWindows() {
        #expect(press(.defaults, "x", command: true, control: true) == nil)
        #expect(press(.defaults, "o", command: true) == nil)
    }

    @Test func settingTheDefaultRemovesTheOverride() {
        var map = rebind(.play, ShortcutBinding(key: "a"))
        #expect(map != .defaults)
        let accepted = map.set(ShortcutBinding(key: "x"), for: .play)
        #expect(accepted)
        #expect(map == .defaults)
    }

    @Test func resetAllClearsOverrides() {
        var map = rebind(.play, ShortcutBinding(key: "a"))
        let accepted = map.set(ShortcutBinding(key: "g", modifiers: .command), for: .menuPlay)
        #expect(accepted)
        map.reset(.play)
        #expect(map.binding(for: .play) == ShortcutAction.play.defaultBinding)
        #expect(map != .defaults)
        map.resetAll()
        #expect(map == .defaults)
    }

    @Test func duplicateBindingWarnsBothRowsAndFirstWins() {
        let map = rebind(.play, ShortcutBinding(key: "c"))
        #expect(map.warning(for: .play) == .usedBy(.pause))
        #expect(map.warning(for: .pause) == .usedBy(.play))
        #expect(press(map, "c") == .play)
        #expect(map.warning(for: .pause)?.text == "Used by Play")
    }

    @Test func reservedBindingWarns() {
        for binding in [
            ShortcutBinding(key: "q", modifiers: .command),
            ShortcutBinding(key: "space", modifiers: .command),
            ShortcutBinding(key: "#", modifiers: .command),
        ] {
            #expect(rebind(.menuPlay, binding).warning(for: .menuPlay) == .reserved)
        }
    }

    @Test func fixedMenuBindingWarns() {
        let map = rebind(.menuPlay, ShortcutBinding(key: "k", modifiers: .command))
        #expect(map.warning(for: .menuPlay) == .usedByMenu("Skin Library\u{2026}"))
        #expect(map.warning(for: .menuPlay)?.text == "Used by Skin Library\u{2026} in the menu bar")
        let delete = rebind(.menuPlay, ShortcutBinding(key: "delete", modifiers: .command))
        #expect(delete.warning(for: .menuPlay) == .usedByMenu("Delete Playlist"))
        let radio = rebind(.menuPlay, ShortcutBinding(key: "r", modifiers: [.command, .option]))
        #expect(radio.warning(for: .menuPlay) == .usedByMenu("Radio Stations"))
        let edit = rebind(.menuPlay, ShortcutBinding(key: "i", modifiers: .command))
        #expect(edit.warning(for: .menuPlay) == .usedByMenu("Edit Station\u{2026}"))
    }

    @Test func playlistKeyWarns() {
        let map = rebind(.play, ShortcutBinding(key: "q"))
        #expect(map.warning(for: .play) == .playlistKey("Queue"))
        #expect(map.warning(for: .play)?.text == "In the playlist editor's list this key is Queue.")
        #expect(rebind(.play, ShortcutBinding(key: "delete")).warning(for: .play) == .playlistKey("Remove"))
        #expect(rebind(.play, ShortcutBinding(key: "return")).warning(for: .play) == .playlistKey("Play"))
    }

    @Test func sameHotkeyInBothSectionsDoesNotWarn() {
        let map = rebind(.play, ShortcutBinding(key: "x", modifiers: [.control, .command]))
        #expect(map.warning(for: .play) == nil)
        #expect(map.warning(for: .menuPlay) == nil)
    }

    @Test func setRefusesABareMenuBinding() {
        var map = ShortcutMap()
        let accepted = map.set(ShortcutBinding(key: "a"), for: .menuPlay)
        #expect(!accepted)
        #expect(map == .defaults)
    }
}
