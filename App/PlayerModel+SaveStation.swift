import AudioCore
import Foundation
import LocalPlayback

/// Playlist row › Save to Radio Stations (#0285): keeps a stream from the playlist in the station list.
extension PlayerModel {
    /// The selected stream rows, in row order, whose URL the station list doesn't hold yet; deduplicated. Empty on a
    /// Music Assistant queue. Named by the row's own title (never the live song), else the host.
    var streamsToSave: [(name: String, url: URL)] {
        guard playlist.remote == nil else { return [] }
        let selected = playlist.selection.ids
        var keys = Set<String>()
        var result: [(name: String, url: URL)] = []
        for track in playlist.tracks where selected.contains(track.id) {
            guard case .stream(let url) = track.source else { continue }
            let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let station = RadioStation(name: title.isEmpty ? (url.host() ?? url.absoluteString) : title, url: url)
            guard station.hasPlayableURL, !radioStations.list.contains(urlKey: station.urlKey),
                  keys.insert(station.urlKey).inserted else { continue }
            result.append((station.name, url))
        }
        return result
    }

    func saveSelectedStreamsToRadioStations() {
        let streams = streamsToSave
        guard !streams.isEmpty else { return }
        var saved: [String] = []
        for stream in streams where radioStations.add(RadioStation(name: stream.name, url: stream.url)) != nil {
            saved.append(stream.name)
        }
        if saved.count == 1 {
            post(StatusNotice(text: "Saved to Radio Stations", detail: saved[0]))
        } else if saved.count > 1 {
            post(StatusNotice(text: "Saved \(saved.count) stations to Radio Stations"))
        }
    }
}
