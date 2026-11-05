import SkinKit
import SwiftUI

/// The Playback menu: the Library window, then the transport, on the user's menu bar shortcuts (`ShortcutsStore`). The bare keys are
/// handled by `SkinWindow`.
struct PlaybackCommands: Commands {
    let model: PlayerModel

    var body: some Commands {
        CommandMenu("Playback") {
            OpenLibraryWindowButton(model: model)
            Divider()
            PlaybackMenuItems(model: model)
        }
    }
}

/// A view of its own so the items re-evaluate when the observed transport state or a shortcut changes.
private struct PlaybackMenuItems: View {
    let model: PlayerModel

    var body: some View {
        Button("Previous") { model.perform(WinampHotkey.previous) }
            .keyboardShortcut(shortcut(.menuPrevious))
        Button("Play") { model.perform(WinampHotkey.play) }
            .keyboardShortcut(shortcut(.menuPlay))
        Button("Pause") { model.perform(WinampHotkey.pause) }
            .keyboardShortcut(shortcut(.menuPause))
        Button("Stop") { model.perform(WinampHotkey.stop) }
            .keyboardShortcut(shortcut(.menuStop))
        Button("Next") { model.perform(WinampHotkey.next) }
            .keyboardShortcut(shortcut(.menuNext))
        Divider()
        Button("Jump to File\u{2026}") { model.showJumpToFile() }
            .keyboardShortcut(shortcut(.menuJumpToFile))
        Divider()
        Button("Seek Back 5 Seconds") { model.perform(WinampHotkey.seekBack) }
            .keyboardShortcut(shortcut(.menuSeekBack))
            .disabled(model.positionFraction == nil)
        Button("Seek Forward 5 Seconds") { model.perform(WinampHotkey.seekForward) }
            .keyboardShortcut(shortcut(.menuSeekForward))
            .disabled(model.positionFraction == nil)
        Divider()
        Button("Volume Up") { model.perform(WinampHotkey.volumeUp) }
            .keyboardShortcut(shortcut(.menuVolumeUp))
        Button("Volume Down") { model.perform(WinampHotkey.volumeDown) }
            .keyboardShortcut(shortcut(.menuVolumeDown))
        Divider()
        Toggle("Shuffle", isOn: Binding(get: { model.isShuffled }, set: { _ in model.toggleShuffle() }))
            .keyboardShortcut(shortcut(.menuToggleShuffle))
        Toggle("Repeat", isOn: Binding(get: { model.isRepeating }, set: { _ in model.toggleRepeat() }))
            .keyboardShortcut(shortcut(.menuToggleRepeat))
        Divider()
        Button("Save Queue as Playlist\u{2026}") { model.saveQueue() }
            .disabled(!model.canSaveQueue)
        Button("Load Playlist from Library\u{2026}") { model.pickLibraryPlaylist() }
            .disabled(!model.canLoadLibraryPlaylist)
        Button("Favorite Current Track") { model.favoriteCurrentTrack() }
            .keyboardShortcut("l", modifiers: [.command, .control])
            .disabled(!model.canFavoriteCurrentTrack)
    }

    private func shortcut(_ action: ShortcutAction) -> KeyboardShortcut {
        KeyboardShortcut(model.shortcuts.map.binding(for: action).menuShortcut)
    }
}
