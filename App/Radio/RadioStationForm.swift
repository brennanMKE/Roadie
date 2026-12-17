import Foundation
import LocalPlayback
import MusicBackendKit

/// The station sheet's fields and rules (#0284): URL required, name defaults to the host, empty note is nil, a URL
/// already listed (by `RadioStation.urlKey`) names the station that has it.
struct RadioStationForm: Equatable {
    var url = ""
    var name = ""
    var note = ""

    init() {}

    init(_ station: RadioStation) {
        url = station.url.absoluteString
        name = station.name
        note = station.note ?? ""
    }

    enum Outcome: Equatable {
        case incomplete
        case duplicate(name: String)
        case valid(RadioStation)
    }

    /// `editing`: the station being edited (keeps its id; its own URL isn't a duplicate).
    func validate(against stations: [RadioStation], editing: RadioStation? = nil) -> Outcome {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let station = RadioStation(
                id: editing?.id ?? UUID(), urlText: url, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                note: trimmedNote.isEmpty ? nil : trimmedNote)
        else { return .incomplete }
        if let other = stations.first(where: { $0.id != editing?.id && $0.urlKey == station.urlKey }) {
            return .duplicate(name: other.name)
        }
        return .valid(station)
    }

    static func message(for outcome: Outcome) -> String? {
        if case .duplicate(let name) = outcome { return "Already in the list as \(name)." }
        return nil
    }
}
