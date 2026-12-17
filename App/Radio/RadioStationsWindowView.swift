import LocalPlayback
import SwiftUI

/// Window › Radio Stations (#0284): play a station on This Mac, and add, edit, delete, reorder or restore stations.
struct RadioStationsWindowView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(RadioStationsModel.self) private var stations
    @State private var selection: Set<RadioStation.ID> = []
    @State private var sheet: RadioStationSheet.Mode?
    @State private var status: String?

    private var selectedStation: RadioStation? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return stations.list.station(id: id)
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(stations.stations) { station in
                    RadioStationRow(station: station, isPlaying: station.url == player.playingStationURL)
                        .tag(station.id)
                }
                .onMove { offsets, to in
                    stations.move(fromOffsets: offsets, toOffset: to)
                    status = nil
                }
            }
            .accessibilityIdentifier(AXID.Radio.list)
            .contextMenu(forSelectionType: RadioStation.ID.self) { ids in
                if !ids.isEmpty {
                    Button("Play") { player.playRadioStations(ids) }
                    Button("Add to Playlist") { player.addRadioStationsToPlaylist(ids) }
                    Divider()
                    if ids.count == 1, let id = ids.first, let station = stations.list.station(id: id) {
                        Button("Edit\u{2026}") { sheet = .edit(station) }
                    }
                    Button("Delete") { delete(ids) }
                }
            } primaryAction: { ids in
                player.playRadioStations(ids)
            }
            .onDeleteCommand { delete(selection) }
            .overlay {
                if stations.stations.isEmpty {
                    Text("No stations. Add one with +, or restore the starter stations.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                        .accessibilityIdentifier(AXID.Radio.empty)
                }
            }
            if let status {
                Divider()
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .accessibilityIdentifier(AXID.Radio.status)
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button { sheet = .add } label: { Label("Add Station", systemImage: "plus") }
                    .keyboardShortcut("n")
                    .help("Add Station")
                    .accessibilityIdentifier(AXID.Radio.add)
                Button { delete(selection) } label: { Label("Delete", systemImage: "minus") }
                    .disabled(selection.isEmpty)
                    .help("Delete")
                    .accessibilityIdentifier(AXID.Radio.remove)
                Button {
                    if let station = selectedStation { sheet = .edit(station) }
                } label: { Label("Edit\u{2026}", systemImage: "pencil") }
                    .keyboardShortcut("i")
                    .disabled(selectedStation == nil)
                    .help("Edit Station")
                    .accessibilityIdentifier(AXID.Radio.edit)
                Menu {
                    Button("Restore Starter Stations") {
                        status = RadioStationsWindowLogic.restoreMessage(stations.restoreStarter())
                    }
                } label: { Label("More", systemImage: "ellipsis.circle") }
                    .accessibilityIdentifier(AXID.Radio.more)
            }
        }
        .sheet(item: $sheet) { mode in
            RadioStationSheet(mode: mode, stations: stations, saved: { status = nil })
        }
        .navigationTitle("Radio Stations")
    }

    private func delete(_ ids: Set<RadioStation.ID>) {
        guard !ids.isEmpty else { return }
        let next = RadioStationsWindowLogic.selectionAfterDelete(ids, in: stations.stations)
        stations.remove(ids)
        selection = next.map { [$0] } ?? []
        status = nil
    }
}

private struct RadioStationRow: View {
    let station: RadioStation
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.wave.2.fill")
                .foregroundStyle(.tint)
                .opacity(isPlaying ? 1 : 0)
                .accessibilityHidden(!isPlaying)
                .accessibilityIdentifier(isPlaying ? AXID.Radio.playing : "")
            VStack(alignment: .leading, spacing: 2) {
                Text(station.name)
                    .accessibilityIdentifier(AXID.Radio.row(station.name))
                Text(station.note ?? station.url.host ?? station.url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
