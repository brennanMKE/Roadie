import Foundation
import Testing
@testable import LocalPlayback

private func station(_ url: String, _ name: String = "S", id: UUID = UUID()) -> RadioStation {
    RadioStation(id: id, name: name, url: URL(string: url)!)
}

@Suite struct RadioStationListTests {
    @Test func starterHasTheTwentyTwoRangerRadioStationsInOrder() {
        let starter = RadioStationList.starter
        #expect(starter.count == 22)
        #expect(starter.first?.name == "Groove Salad")
        #expect(starter.last?.name == "dublab")
        #expect(Set(starter.map(\.id)).count == 22)
        #expect(Set(starter.map(\.urlKey)).count == 22)
        for (index, item) in starter.enumerated() {
            #expect(item.id.uuidString == String(format: "52414449-4F00-4000-8000-0000000000%02d", index + 1))
            #expect(item.hasPlayableURL)
            #expect(item.note?.isEmpty == false)
        }
        #expect(starter.first { $0.name == "KCSM Jazz 91.1" }?.url.scheme == "http")
        #expect(starter.first { $0.name == "KPOO 89.5" }?.url.scheme == "http")
        #expect(RadioStationList.starterList.stations == starter)
    }

    @Test func starterIDsAreStable() {
        #expect(RadioStationList.starter.map(\.id) == RadioStationList.starter.map(\.id))
        #expect(RadioStationList.starterList == RadioStationList.starterList)
    }

    @Test func addAppendsAndReturnsTheID() {
        var list = RadioStationList()
        let a = station("https://a.example/stream")
        do { let r = list.add(a); #expect(r == a.id) }
        let b = station("https://b.example/stream")
        do { let r = list.add(b); #expect(r == b.id) }
        #expect(list.stations.map(\.id) == [a.id, b.id])
        // A taken id gets a fresh one.
        let c = station("https://c.example/stream", id: a.id)
        let cid = list.add(c)
        #expect(cid != nil && cid != a.id)
        #expect(list.stations.count == 3)
    }

    @Test func addRefusesAURLAlreadyListed() {
        var list = RadioStationList(stations: [station("https://a.example/stream")])
        do { let r = list.add(station("https://a.example/stream")); #expect(r == nil) }
        do { let r = list.add(station("HTTPS://A.Example/stream")); #expect(r == nil) }
        var root = RadioStationList(stations: [station("https://b.example")])
        do { let r = root.add(station("https://b.example/")); #expect(r == nil) }
        #expect(list.stations.count == 1)
        #expect(root.stations.count == 1)
    }

    @Test func addRefusesANonHTTPURL() {
        var list = RadioStationList()
        do { let r = list.add(station("ftp://a.example/stream")); #expect(r == nil) }
        do { let r = list.add(station("file:///tmp/a.mp3")); #expect(r == nil) }
        do { let r = list.add(station("http:stream")); #expect(r == nil) }
        #expect(list.stations.isEmpty)
        #expect(RadioStation(urlText: "ftp://a.example/x") == nil)
        #expect(RadioStation(urlText: "not a url") == nil)
    }

    @Test func addFromTextDefaultsTheNameToTheHost() throws {
        let made = try #require(RadioStation(urlText: "  https://radio.example.com/live  ", note: "  "))
        #expect(made.name == "radio.example.com")
        #expect(made.url.absoluteString == "https://radio.example.com/live")
        #expect(made.note == nil)
        var list = RadioStationList()
        do { let r = list.add(made); #expect(r == made.id) }
        #expect(list.stations.first?.name == "radio.example.com")
    }

    @Test func updateChangesNameURLAndNote() throws {
        let a = station("https://a.example/stream", "A")
        var list = RadioStationList(stations: [a, station("https://b.example/stream")])
        var changed = a
        changed.name = "New"
        changed.url = URL(string: "https://c.example/live")!
        changed.note = "Note"
        do { let r = list.update(changed); #expect(r) }
        #expect(list.stations[0] == changed)
        changed.name = "  "
        changed.note = ""
        do { let r = list.update(changed); #expect(r) }
        #expect(list.stations[0].name == "c.example")
        #expect(list.stations[0].note == nil)
    }

    @Test func updateRefusesAURLAnotherStationHasOrAnUnknownID() {
        let a = station("https://a.example/stream")
        let b = station("https://b.example/stream")
        var list = RadioStationList(stations: [a, b])
        var clash = a
        clash.url = URL(string: "https://B.example/stream")!
        do { let r = list.update(clash); #expect(!r) }
        do { let r = list.update(station("https://z.example/stream")); #expect(!r) }
        var bad = a
        bad.url = URL(string: "ftp://a.example/x")!
        do { let r = list.update(bad); #expect(!r) }
        #expect(list.stations == [a, b])
    }

    @Test func removeDropsTheGivenIDs() {
        let a = station("https://a.example/1"), b = station("https://a.example/2"), c = station("https://a.example/3")
        var list = RadioStationList(stations: [a, b, c])
        list.remove([a.id, c.id, UUID()])
        #expect(list.stations == [b])
    }

    @Test(arguments: [
        ([1], 0), ([0], 2), ([0], 4), ([0, 2], 4), ([1, 3], 0), ([3], 1), ([0, 1], 3), ([9], 0), ([2], 99),
    ])
    func moveMatchesArrayMoveSemantics(offsets: [Int], to destination: Int) {
        let items = (0..<4).map { station("https://a.example/\($0)") }
        var list = RadioStationList(stations: items)
        list.move(fromOffsets: IndexSet(offsets), toOffset: destination)
        // Reference: SwiftUI's Array.move(fromOffsets:toOffset:).
        let valid = offsets.filter { $0 < items.count }.sorted()
        var expected = items
        if !valid.isEmpty {
            let dest = min(destination, items.count)
            let moving = valid.map { items[$0] }
            for i in valid.reversed() { expected.remove(at: i) }
            expected.insert(contentsOf: moving, at: dest - valid.filter { $0 < dest }.count)
        }
        #expect(list.stations == expected)
        if offsets == [1] && destination == 0 { #expect(list.stations.map(\.url.lastPathComponent) == ["1", "0", "2", "3"]) }
        if offsets == [0] && destination == 2 { #expect(list.stations.map(\.url.lastPathComponent) == ["1", "0", "2", "3"]) }
        if offsets == [0, 2] && destination == 4 { #expect(list.stations.map(\.url.lastPathComponent) == ["1", "3", "0", "2"]) }
    }

    @Test func restoreStarterReaddsOnlyMissingStationsAtTheEnd() {
        var list = RadioStationList.starterList
        let removed = [RadioStationList.starter[0], RadioStationList.starter[5], RadioStationList.starter[21]]
        list.remove(Set(removed.map(\.id)))
        let custom = station("https://custom.example/live")
        list.add(custom)
        do { let r = list.restoreStarter(); #expect(r == 3) }
        #expect(list.stations.count == 23)
        #expect(Array(list.stations.suffix(4)) == [custom] + removed)
    }

    @Test func restoreStarterOnAFullStarterListAddsNothing() {
        var list = RadioStationList.starterList
        do { let r = list.restoreStarter(); #expect(r == 0) }
        #expect(list == RadioStationList.starterList)
    }

    @Test func initDropsDuplicateIDsAndURLs() {
        let a = station("https://a.example/1")
        let list = RadioStationList(stations: [
            a, station("https://a.example/2", id: a.id), station("HTTPS://A.EXAMPLE/1"), station("ftp://x.example/"),
            station("https://b.example/1"),
        ])
        #expect(list.stations.map(\.url.absoluteString) == ["https://a.example/1", "https://b.example/1"])
    }
}
