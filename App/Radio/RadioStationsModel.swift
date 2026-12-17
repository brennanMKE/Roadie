import Foundation
import LocalPlayback
import Observation
import os

/// The user's radio station list (#0283), loaded at launch and saved after each change that changes it.
@MainActor @Observable
final class RadioStationsModel {
    private(set) var list: RadioStationList
    var stations: [RadioStation] { list.stations }
    /// The last save failure's text, nil after a good save.
    private(set) var saveError: String?
    @ObservationIgnored let store: RadioStationStore

    @ObservationIgnored private let logger = Logger(subsystem: "co.sstools.roadie", category: "RadioStations")

    init(store: RadioStationStore) {
        self.store = store
        self.list = store.load()
    }

    @discardableResult
    func add(_ station: RadioStation) -> RadioStation.ID? {
        change { $0.add(station) }
    }

    @discardableResult
    func add(urlText: String, name: String = "", note: String? = nil) -> RadioStation.ID? {
        guard let station = RadioStation(urlText: urlText, name: name, note: note) else { return nil }
        return add(station)
    }

    @discardableResult
    func update(_ station: RadioStation) -> Bool {
        change { $0.update(station) }
    }

    func remove(_ ids: Set<RadioStation.ID>) {
        change { $0.remove(ids) }
    }

    func move(fromOffsets offsets: IndexSet, toOffset: Int) {
        change { $0.move(fromOffsets: offsets, toOffset: toOffset) }
    }

    @discardableResult
    func restoreStarter() -> Int {
        change { $0.restoreStarter() }
    }

    /// Applies `body` to a copy; saves and publishes only when the list actually changed.
    private func change<Result>(_ body: (inout RadioStationList) -> Result) -> Result {
        var copy = list
        let result = body(&copy)
        guard copy != list else { return result }
        list = copy
        do {
            try store.save(copy)
            saveError = nil
        } catch {
            logger.error("couldn't save the station list: \(error.localizedDescription)")
            saveError = error.localizedDescription
        }
        return result
    }
}
