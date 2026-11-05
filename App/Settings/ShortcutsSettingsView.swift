import SkinKit
import SwiftUI

/// Settings › Shortcuts (#0279, design docs/design/shortcuts.md): a row per `ShortcutAction`, in the skinned windows'
/// section and the menu bar's. A recorded key works at once, because everything reads the store's map.
struct ShortcutsSettingsView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let store = player.shortcuts
        VStack(spacing: 12) {
            Form {
                section("Skinned Windows", "These work while the main, equalizer or playlist window is in front.", .skinnedWindow, store)
                section("Menu Bar", "These work anywhere in Roadie, and must include ⌘.", .menuBar, store)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Reset All to Defaults") { store.resetAll() }
                    .disabled(store.map == .defaults)
                    .accessibilityIdentifier(AXID.Shortcuts.resetAll)
            }
        }
        // An ideal height, because the form's own is all 27 rows. The window opens at 450 and can still change size; the
        // form scrolls inside whatever it gets.
        .frame(minHeight: 300, idealHeight: 450, maxHeight: .infinity)
    }

    private func section(_ title: String, _ caption: String, _ scope: ShortcutScope, _ store: ShortcutsStore) -> some View {
        Section {
            ForEach(ShortcutAction.allCases.filter { $0.scope == scope }, id: \.self) { action in
                ShortcutRow(action: action, store: store)
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// One row: the title, the recorder, Reset, and under them the row's warning or the hint for a refused key.
struct ShortcutRow: View {
    static let refusalHint = "Menu bar shortcuts must include ⌘."

    let action: ShortcutAction
    let store: ShortcutsStore

    /// A key was refused; the hint shows until the next recording.
    @State private var refused = false

    var body: some View {
        let current = store.map.binding(for: action)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(action.title)
                Spacer()
                ShortcutRecorder(
                    title: spokenTitle, displayString: current.displayString,
                    identifier: AXID.Shortcuts.recorder(action.rawValue), refusalText: Self.refusalHint,
                    onRecordingStarted: { refused = false },
                    onCommit: commit)
                    .frame(width: 130, height: 24)
                Button("Reset") {
                    refused = false
                    store.reset(action)
                }
                .controlSize(.small)
                .disabled(current == action.defaultBinding)
                .accessibilityLabel("Reset \(spokenTitle) shortcut")
                .accessibilityIdentifier(AXID.Shortcuts.reset(action.rawValue))
            }
            if let note = refused ? Self.refusalHint : store.map.warning(for: action)?.text {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(note)
                }
                .font(.caption)
                .foregroundStyle(Color.orange)
                .skinDisplay(AXID.Shortcuts.warning(action.rawValue), label: note, value: note)
            }
        }
    }

    /// VoiceOver's name for the row. Both sections have a Play, and every row has a Reset.
    private var spokenTitle: String {
        action.scope == .menuBar ? "Menu bar \(action.title)" : action.title
    }

    private func commit(_ binding: ShortcutBinding) -> Bool {
        let accepted = store.set(binding, for: action)
        refused = !accepted
        return accepted
    }
}
