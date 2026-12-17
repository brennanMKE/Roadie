import LocalPlayback

/// The Radio Stations window's pure rules (#0284).
enum RadioStationsWindowLogic {
    /// The first station after the last deleted row that survives, else the last surviving one before it, else nil.
    static func selectionAfterDelete(_ ids: Set<RadioStation.ID>, in stations: [RadioStation]) -> RadioStation.ID? {
        guard let last = stations.lastIndex(where: { ids.contains($0.id) }) else { return nil }
        if let after = stations[(last + 1)...].first(where: { !ids.contains($0.id) }) { return after.id }
        return stations[..<last].last(where: { !ids.contains($0.id) })?.id
    }

    static func restoreMessage(_ added: Int) -> String {
        switch added {
        case 0: "All the starter stations are already in the list."
        case 1: "Added 1 station."
        default: "Added \(added) stations."
        }
    }
}
