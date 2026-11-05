import Foundation

/// A Winamp transport hotkey, pressed bare while a skinned window is key.
public enum WinampHotkey: Sendable, CaseIterable {
    case previous, play, pause, stop, next
    /// Space: pauses while playing, else plays (#0274).
    case playPause
    case seekBack, seekForward, volumeUp, volumeDown
    case toggleShuffle, toggleRepeat, openFile, jumpToFile
}

/// Winamp's bare-key bindings (Z X C V B, arrows, S R L J), plus Space for play/pause, and the seek and volume steps they apply.
public enum WinampHotkeys {
    public static let seekStep: TimeInterval = 5
    /// Webamp's `adjustVolume(±1)` on its 0–100 scale.
    public static let volumeStep: Float = 0.01

    /// The hotkey for a key press at the default bindings; see `ShortcutMap`.
    public static func hotkey(
        charactersIgnoringModifiers characters: String,
        command: Bool, control: Bool, option: Bool, shift: Bool, isRepeat: Bool
    ) -> WinampHotkey? {
        ShortcutMap.defaults.hotkey(
            charactersIgnoringModifiers: characters, command: command, control: control, option: option, shift: shift,
            isRepeat: isRepeat)
    }

    /// `elapsed` moved by `seekStep`, clamped to the track; nil when the length is unknown.
    public static func seekTarget(elapsed: TimeInterval, duration: TimeInterval, forward: Bool) -> TimeInterval? {
        guard duration > 0 else { return nil }
        let target = elapsed + (forward ? seekStep : -seekStep)
        return min(max(target, 0), duration)
    }

    /// `volume` moved by `volumeStep`, clamped to 0...1.
    public static func nudgedVolume(_ volume: Float, up: Bool) -> Float {
        min(max(volume + (up ? volumeStep : -volumeStep), 0), 1)
    }
}
