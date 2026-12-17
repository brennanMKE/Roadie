import Foundation

/// The user's ordered list of radio stations (#0283): no two share an id or a stream (`urlKey`).
public struct RadioStationList: Equatable, Sendable {
    public private(set) var stations: [RadioStation]

    /// Keeps them in order, dropping a station whose URL isn't playable or whose id or `urlKey` repeats an earlier one.
    public init(stations: [RadioStation] = []) {
        var ids = Set<UUID>()
        var keys = Set<String>()
        var kept: [RadioStation] = []
        for station in stations where station.hasPlayableURL {
            guard !ids.contains(station.id), !keys.contains(station.urlKey) else { continue }
            ids.insert(station.id)
            keys.insert(station.urlKey)
            kept.append(station)
        }
        self.stations = kept
    }

    public static var starterList: RadioStationList { RadioStationList(stations: starter) }

    public func station(id: RadioStation.ID) -> RadioStation? { stations.first { $0.id == id } }

    public func contains(urlKey: String) -> Bool { stations.contains { $0.urlKey == urlKey } }

    /// Appended; nil (no change) when the URL isn't playable or already listed. A taken id gets a fresh UUID.
    @discardableResult
    public mutating func add(_ station: RadioStation) -> RadioStation.ID? {
        guard station.hasPlayableURL, !contains(urlKey: station.urlKey) else { return nil }
        var added = station.normalized()
        if self.station(id: added.id) != nil { added.id = UUID() }
        stations.append(added)
        return added.id
    }

    /// Replaces the station with the same id; false (no change) when the id is unknown, the URL isn't playable or
    /// another station has the same `urlKey`.
    @discardableResult
    public mutating func update(_ station: RadioStation) -> Bool {
        guard let index = stations.firstIndex(where: { $0.id == station.id }), station.hasPlayableURL,
            !stations.contains(where: { $0.id != station.id && $0.urlKey == station.urlKey })
        else { return false }
        stations[index] = station.normalized()
        return true
    }

    public mutating func remove(_ ids: Set<RadioStation.ID>) {
        stations.removeAll { ids.contains($0.id) }
    }

    /// Same result as SwiftUI's `Array.move(fromOffsets:toOffset:)`.
    public mutating func move(fromOffsets offsets: IndexSet, toOffset: Int) {
        let valid = offsets.filter { $0 >= 0 && $0 < stations.count }
        guard !valid.isEmpty else { return }
        let destination = min(max(toOffset, 0), stations.count)
        let moving = valid.map { stations[$0] }
        let below = valid.filter { $0 < destination }.count
        for index in valid.reversed() { stations.remove(at: index) }
        stations.insert(contentsOf: moving, at: destination - below)
    }

    /// Appends, in starter order, every starter station whose stream isn't listed; returns how many.
    @discardableResult
    public mutating func restoreStarter() -> Int {
        var count = 0
        for station in Self.starter where add(station) != nil { count += 1 }
        return count
    }
}
