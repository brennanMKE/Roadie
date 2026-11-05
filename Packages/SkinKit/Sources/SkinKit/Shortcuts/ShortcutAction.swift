/// Where a row's binding works: `SkinWindow.keyDown` in the skinned windows, or a key equivalent in the menu bar.
public enum ShortcutScope: Sendable {
    case skinnedWindow, menuBar
}

/// One row of Settings › Shortcuts (#0277). Raw values are the persistence keys and are append-only; the order is
/// Settings' order and the tie-break for duplicate bindings.
public enum ShortcutAction: String, CaseIterable, Sendable {
    case previous, play, pause, stop, next, playPause
    case seekBack, seekForward, volumeUp, volumeDown
    case toggleShuffle, toggleRepeat, openFile, jumpToFile

    case menuPrevious = "menu.previous"
    case menuPlay = "menu.play"
    case menuPause = "menu.pause"
    case menuStop = "menu.stop"
    case menuNext = "menu.next"
    case menuSeekBack = "menu.seekBack"
    case menuSeekForward = "menu.seekForward"
    case menuVolumeUp = "menu.volumeUp"
    case menuVolumeDown = "menu.volumeDown"
    case menuToggleShuffle = "menu.toggleShuffle"
    case menuToggleRepeat = "menu.toggleRepeat"
    case menuOpenFile = "menu.openFile"
    case menuJumpToFile = "menu.jumpToFile"

    public var scope: ShortcutScope {
        rawValue.hasPrefix("menu.") ? .menuBar : .skinnedWindow
    }

    public var hotkey: WinampHotkey {
        switch self {
        case .previous, .menuPrevious: .previous
        case .play, .menuPlay: .play
        case .pause, .menuPause: .pause
        case .stop, .menuStop: .stop
        case .next, .menuNext: .next
        case .playPause: .playPause
        case .seekBack, .menuSeekBack: .seekBack
        case .seekForward, .menuSeekForward: .seekForward
        case .volumeUp, .menuVolumeUp: .volumeUp
        case .volumeDown, .menuVolumeDown: .volumeDown
        case .toggleShuffle, .menuToggleShuffle: .toggleShuffle
        case .toggleRepeat, .menuToggleRepeat: .toggleRepeat
        case .openFile, .menuOpenFile: .openFile
        case .jumpToFile, .menuJumpToFile: .jumpToFile
        }
    }

    public var title: String {
        switch hotkey {
        case .previous: "Previous"
        case .play: "Play"
        case .pause: "Pause"
        case .stop: "Stop"
        case .next: "Next"
        case .playPause: "Play/Pause"
        case .seekBack: "Seek Back 5 Seconds"
        case .seekForward: "Seek Forward 5 Seconds"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .toggleShuffle: "Shuffle"
        case .toggleRepeat: "Repeat"
        case .openFile: "Play File\u{2026}"
        case .jumpToFile: "Jump to File\u{2026}"
        }
    }

    public var defaultBinding: ShortcutBinding {
        let controlCommand: MainMenuShortcut.Modifiers = [.control, .command]
        switch self {
        case .previous: return ShortcutBinding(key: "z")
        case .play: return ShortcutBinding(key: "x")
        case .pause: return ShortcutBinding(key: "c")
        case .stop: return ShortcutBinding(key: "v")
        case .next: return ShortcutBinding(key: "b")
        case .playPause: return ShortcutBinding(key: "space")
        case .seekBack: return ShortcutBinding(key: "left")
        case .seekForward: return ShortcutBinding(key: "right")
        case .volumeUp: return ShortcutBinding(key: "up")
        case .volumeDown: return ShortcutBinding(key: "down")
        case .toggleShuffle: return ShortcutBinding(key: "s")
        case .toggleRepeat: return ShortcutBinding(key: "r")
        case .openFile: return ShortcutBinding(key: "l")
        case .jumpToFile: return ShortcutBinding(key: "j")
        case .menuPrevious: return ShortcutBinding(key: "z", modifiers: controlCommand)
        case .menuPlay: return ShortcutBinding(key: "x", modifiers: controlCommand)
        case .menuPause: return ShortcutBinding(key: "c", modifiers: controlCommand)
        case .menuStop: return ShortcutBinding(key: "v", modifiers: controlCommand)
        case .menuNext: return ShortcutBinding(key: "b", modifiers: controlCommand)
        case .menuSeekBack: return ShortcutBinding(key: "left", modifiers: controlCommand)
        case .menuSeekForward: return ShortcutBinding(key: "right", modifiers: controlCommand)
        case .menuVolumeUp: return ShortcutBinding(key: "up", modifiers: controlCommand)
        case .menuVolumeDown: return ShortcutBinding(key: "down", modifiers: controlCommand)
        case .menuToggleShuffle: return ShortcutBinding(key: "s", modifiers: controlCommand)
        case .menuToggleRepeat: return ShortcutBinding(key: "r", modifiers: controlCommand)
        case .menuOpenFile: return ShortcutBinding(key: "o", modifiers: .command)
        case .menuJumpToFile: return ShortcutBinding(key: "j", modifiers: .command)
        }
    }

    /// Seek and volume repeat while held, in the window section, whatever key they are on (design §6).
    public var repeats: Bool {
        switch self {
        case .seekBack, .seekForward, .volumeUp, .volumeDown: true
        default: false
        }
    }
}
