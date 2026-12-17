import AppKit
import AudioCore
import LibraryBrowser
import LocalPlayback

/// The Radio Stations window's actions (#0284): open it, play a station or add stations to the playlist on This Mac.
extension PlayerModel {
    /// The Radio Stations window (a SwiftUI `Window` scene, id "radio"), when it exists.
    var radioStationsWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("radio") == true }
    }

    func showRadioStations() {
        if intercepted(.radioStations) { return }
        if let window = radioStationsWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?(id: "radio")
        }
        NSApp.activate()
    }

    /// Replaces the queue with the first selected station in list order and plays it; refused while a speaker is
    /// selected.
    func playRadioStations(_ ids: Set<RadioStation.ID>) {
        guard let station = radioStations.stations.first(where: { ids.contains($0.id) }) else { return }
        queueStations([station], replace: true)
    }

    /// Appends every selected station, in list order; refused while a speaker is selected.
    func addRadioStationsToPlaylist(_ ids: Set<RadioStation.ID>) {
        queueStations(radioStations.stations.filter { ids.contains($0.id) }, replace: false)
    }

    /// The stream URL playing on the local queue, nil when stopped or not a stream.
    var playingStationURL: URL? {
        guard player.state != .stopped, case .stream(let url)? = player.queue.current?.source else { return nil }
        return url
    }

    private func queueStations(_ stations: [RadioStation], replace: Bool) {
        guard !stations.isEmpty else { return }
        if let text = LocalPlaybackGate.refusal(forLocalFilesOn: outputSelection) {
            post(StatusNotice(text: text))
            return
        }
        queueLocalTracks(stations.map { Track.stream($0.url, title: $0.name) }, replace: replace, at: nil)
    }
}
