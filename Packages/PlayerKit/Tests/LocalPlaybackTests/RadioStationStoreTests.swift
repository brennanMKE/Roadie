import Foundation
import Testing
@testable import LocalPlayback

private func tempStore() -> (dir: URL, store: RadioStationStore) {
    let dir = FileManager.default.temporaryDirectory.appending(path: "radio-\(UUID().uuidString)", directoryHint: .isDirectory)
    return (dir, RadioStationStore(fileURL: dir.appending(path: "radio-stations.json")))
}

private func write(_ text: String, to store: RadioStationStore) throws {
    try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: store.fileURL)
}

@Suite struct RadioStationStoreTests {
    @Test func missingFileLoadsTheStarterListAndWritesNothing() {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(store.load() == RadioStationList.starterList)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test func saveThenLoadRoundTrips() throws {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let list = RadioStationList(stations: [
            RadioStation(name: "With", url: URL(string: "https://a.example/1")!, note: "A note"),
            RadioStation(name: "Without", url: URL(string: "http://b.example:8000/live")!),
        ])
        try store.save(list)
        #expect(store.load() == list)
    }

    @Test func savedFileHasVersionOneAndSortedKeys() throws {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try store.save(RadioStationList(stations: [
            RadioStation(name: "A", url: URL(string: "https://a.example/1")!, note: "n"),
            RadioStation(name: "B", url: URL(string: "https://b.example/1")!),
        ]))
        let data = try Data(contentsOf: store.fileURL)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["stations", "version"])
        #expect(object["version"] as? Int == 1)
        let stations = try #require(object["stations"] as? [[String: Any]])
        #expect(Set(stations[0].keys) == ["id", "name", "note", "url"])
        #expect(Set(stations[1].keys) == ["id", "name", "url"])
        let text = String(decoding: data, as: UTF8.self)
        let order = ["\"id\"", "\"name\"", "\"note\"", "\"url\""].compactMap { text.range(of: $0)?.lowerBound }
        #expect(order == order.sorted())
        #expect(text.range(of: "\"stations\"")!.lowerBound < text.range(of: "\"version\"")!.lowerBound)
    }

    @Test func emptyStationsArrayStaysEmpty() throws {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(#"{"version":1,"stations":[]}"#, to: store)
        #expect(store.load().stations.isEmpty)
        try store.save(RadioStationList())
        #expect(store.load().stations.isEmpty)
    }

    @Test func badStationsAreDroppedAndTheRestKept() throws {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let good = "52414449-4F00-4000-8000-000000000099"
        try write(
            """
            {"version":1,"stations":[
              {"id":"\(good)","name":"Good","url":"https://good.example/live","note":"kept"},
              {"id":"\(UUID())","name":"Bad URL","url":"not a url"},
              {"id":"\(UUID())","name":"FTP","url":"ftp://x.example/a"},
              {"id":"\(good)","name":"Dup id","url":"https://other.example/live"},
              {"id":"\(UUID())","name":"Dup URL","url":"https://GOOD.example/live"},
              {"id":"\(UUID())","name":42,"url":"https://number.example/live"},
              {"name":"No id","url":"https://noid.example/live"},
              {"id":"\(UUID())","name":"Second","url":"https://second.example/live"}
            ]}
            """, to: store)
        let list = store.load()
        #expect(list.stations.map(\.name) == ["Good", "Second"])
        #expect(list.stations[0].id.uuidString == good)
        #expect(list.stations[0].note == "kept")
    }

    @Test func missingNameFallsBackToTheHost() throws {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(#"{"version":1,"stations":[{"id":"\#(UUID())","url":"https://host.example/live"}]}"#, to: store)
        #expect(store.load().stations.map(\.name) == ["host.example"])
    }

    @Test func unreadableJSONIsKeptAsideAsBad() throws {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write("not json", to: store)
        #expect(store.load() == RadioStationList.starterList)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(try Data(contentsOf: store.badFileURL) == Data("not json".utf8))
        #expect(store.badFileURL.lastPathComponent == "radio-stations.json.bad")
        try write(#"{"version":1}"#, to: store)
        #expect(store.load() == RadioStationList.starterList)
        #expect(try Data(contentsOf: store.badFileURL) == Data(#"{"version":1}"#.utf8))
    }

    @Test func higherVersionReadsWhatItCan() throws {
        let (dir, store) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(
            #"{"version":2,"future":true,"stations":[{"id":"\#(UUID())","name":"N","url":"https://a.example/1","extra":[1,2]}]}"#,
            to: store)
        #expect(store.load().stations.map(\.name) == ["N"])
    }

    @Test func defaultURLIsInApplicationSupport() {
        let fallback = RadioStationStore.defaultURL(bundleIdentifier: nil)
        #expect(fallback.path.hasSuffix("co.sstools.roadie/radio-stations.json"))
        #expect(fallback.path.hasPrefix(URL.applicationSupportDirectory.path))
        let given = RadioStationStore.defaultURL(bundleIdentifier: "co.sstools.roadie")
        #expect(given.path.hasSuffix("co.sstools.roadie/radio-stations.json"))
    }
}
