import MusicBackendKit
import SwiftUI

/// Playlist › Add URL… on the local queue (#0282): a station's stream URL and an optional name. `done` gets the URL
/// and name on Add, nil on Cancel.
struct AddURLSheet: View {
    let done: (_ url: String?, _ name: String) -> Void
    /// Saved Stations… (#0285): closes the sheet like Cancel, then opens the Radio Stations window.
    var showSavedStations: () -> Void = {}
    @State private var url = ""
    @State private var name = ""

    var body: some View {
        Form {
            TextField("Stream URL", text: $url, prompt: Text("https://"))
                .accessibilityIdentifier(AXID.PL.AddURL.url)
            TextField("Name", text: $name, prompt: Text("Optional, defaults to the host"))
                .accessibilityIdentifier(AXID.PL.AddURL.name)
            HStack {
                Button("Saved Stations…") {
                    done(nil, "")
                    showSavedStations()
                }
                .buttonStyle(.link)
                .accessibilityIdentifier(AXID.PL.AddURL.savedStations)
                Spacer()
                Button("Cancel") { done(nil, "") }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(AXID.PL.AddURL.cancel)
                Button("Add") { done(url, name) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(RadioURLInput.parse(url) == nil)
                    .accessibilityIdentifier(AXID.PL.AddURL.add)
            }
        }
        .padding()
        .frame(width: 380)
    }
}
