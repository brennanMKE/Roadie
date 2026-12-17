import LocalPlayback
import SwiftUI

/// Add or edit one station (#0284). Add/Save is disabled unless the form validates.
struct RadioStationSheet: View {
    enum Mode: Identifiable {
        case add
        case edit(RadioStation)
        var id: String {
            switch self {
            case .add: "add"
            case .edit(let station): station.id.uuidString
            }
        }
    }

    let mode: Mode
    let stations: RadioStationsModel
    /// Called after a save, so the window can clear its status line.
    var saved: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var form = RadioStationForm()

    private var editing: RadioStation? {
        if case .edit(let station) = mode { return station }
        return nil
    }

    var body: some View {
        let outcome = form.validate(against: stations.stations, editing: editing)
        Form {
            TextField("URL", text: $form.url, prompt: Text("https://"))
                .accessibilityIdentifier(AXID.Radio.Sheet.url)
            TextField("Name", text: $form.name, prompt: Text("Optional"))
                .accessibilityIdentifier(AXID.Radio.Sheet.name)
            TextField("Note", text: $form.note, prompt: Text("Optional"))
                .accessibilityIdentifier(AXID.Radio.Sheet.note)
            if let message = RadioStationForm.message(for: outcome) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier(AXID.Radio.Sheet.error)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add" : "Save") {
                    guard case .valid(let station) = outcome else { return }
                    if editing == nil { stations.add(station) } else { stations.update(station) }
                    saved()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled({ if case .valid = outcome { false } else { true } }())
                .accessibilityIdentifier(AXID.Radio.Sheet.save)
            }
        }
        .padding()
        .frame(width: 400)
        .onAppear { if let editing { form = RadioStationForm(editing) } }
    }
}
