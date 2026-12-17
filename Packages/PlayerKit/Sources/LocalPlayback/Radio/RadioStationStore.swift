import Foundation
import MusicBackendKit
import os

/// Reads and writes the station list as `radio-stations.json` (#0283). A missing file is the starter list (nothing
/// written until the first change); each station decodes alone, so a bad one is dropped and the rest kept; a file
/// that isn't readable JSON is moved aside to `radio-stations.json.bad`.
public struct RadioStationStore: Sendable {
    public static let currentVersion = 1
    public let fileURL: URL

    private static let logger = Logger(subsystem: "co.sstools.roadie", category: "RadioStationStore")

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultURL(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> URL {
        URL.applicationSupportDirectory
            .appending(path: bundleIdentifier ?? "co.sstools.roadie", directoryHint: .isDirectory)
            .appending(path: "radio-stations.json", directoryHint: .notDirectory)
    }

    public var badFileURL: URL {
        fileURL.deletingLastPathComponent()
            .appending(path: fileURL.lastPathComponent + ".bad", directoryHint: .notDirectory)
    }

    public func load() -> RadioStationList {
        guard let data = try? Data(contentsOf: fileURL) else { return .starterList }
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data) else {
            let fm = FileManager.default
            try? fm.removeItem(at: badFileURL)
            do {
                try fm.moveItem(at: fileURL, to: badFileURL)
            } catch {
                Self.logger.error("couldn't move the unreadable station list aside: \(error.localizedDescription)")
            }
            Self.logger.error("unreadable station list kept as \(badFileURL.lastPathComponent); starter list loaded")
            return .starterList
        }
        var dropped = 0
        var stations: [RadioStation] = []
        for element in stored.stations {
            guard let value = element.value, let id = value.id, let urlText = value.url,
                let station = RadioStation(id: id, urlText: urlText, name: value.name ?? "", note: value.note)
            else {
                dropped += 1
                continue
            }
            stations.append(station)
        }
        let list = RadioStationList(stations: stations)
        dropped += stations.count - list.stations.count
        if dropped > 0 { Self.logger.warning("dropped \(dropped) bad station(s) from the station list") }
        return list
    }

    public func save(_ list: RadioStationList) throws {
        let stored = StoredOut(
            version: Self.currentVersion,
            stations: list.stations.map {
                StoredStation(id: $0.id, name: $0.name, url: $0.url.absoluteString, note: $0.note)
            })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let data = try encoder.encode(stored)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private struct Stored: Decodable {
        var version: Int?
        var stations: [Lenient<StoredStation>]
    }

    private struct StoredOut: Encodable {
        var version: Int
        var stations: [StoredStation]
    }

    private struct StoredStation: Codable {
        var id: UUID?
        var name: String?
        var url: String?
        var note: String?
    }

    private struct Lenient<Value: Decodable>: Decodable {
        var value: Value?
        init(from decoder: Decoder) throws {
            value = try? Value(from: decoder)
        }
    }
}
