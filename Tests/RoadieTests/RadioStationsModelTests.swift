import Foundation
import LocalPlayback
import XCTest

@testable import Roadie

/// `RadioStationsModel` (#0283): loaded at launch, saved after each change.
@MainActor
final class RadioStationsModelTests: PlayerModelTestCase {
    private func fileURL(_ configuration: RoadieConfiguration) -> URL { configuration.radioStationsFileURL }

    func testFreshDataDirectoryHasTheStarterListAndNoFile() throws {
        let configuration = try testConfiguration()
        let model = makeModel(configuration)
        XCTAssertEqual(model.radioStations.stations.count, 22)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL(configuration).path))
    }

    func testAddSavesTheFile() throws {
        let configuration = try testConfiguration()
        let model = makeModel(configuration)
        let id = try XCTUnwrap(model.radioStations.add(urlText: "https://custom.example/live", name: "Custom"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL(configuration).path))
        let loaded = RadioStationStore(fileURL: fileURL(configuration)).load()
        XCTAssertEqual(loaded.stations.count, 23)
        XCTAssertEqual(loaded.stations.last?.id, id)
        XCTAssertEqual(loaded.stations.last?.name, "Custom")
        XCTAssertNil(model.radioStations.saveError)
    }

    func testRefusedAddWritesNothing() throws {
        let configuration = try testConfiguration()
        let model = makeModel(configuration)
        XCTAssertNil(model.radioStations.add(urlText: RadioStationList.starter[0].url.absoluteString))
        model.radioStations.remove([])
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL(configuration).path))
    }

    func testRemoveUpdateMoveAndRestoreSave() throws {
        let configuration = try testConfiguration()
        let model = makeModel(configuration)
        let store = RadioStationStore(fileURL: fileURL(configuration))
        let first = RadioStationList.starter[0]

        model.radioStations.remove([first.id])
        XCTAssertEqual(store.load().stations.count, 21)
        XCTAssertNil(store.load().station(id: first.id))

        var second = RadioStationList.starter[1]
        second.name = "Renamed"
        XCTAssertTrue(model.radioStations.update(second))
        XCTAssertEqual(store.load().station(id: second.id)?.name, "Renamed")

        model.radioStations.move(fromOffsets: [0], toOffset: 3)
        XCTAssertEqual(store.load().stations.map(\.id), model.radioStations.stations.map(\.id))
        XCTAssertEqual(store.load().stations[2].id, second.id)

        XCTAssertEqual(model.radioStations.restoreStarter(), 1)
        XCTAssertEqual(store.load().stations.last?.id, first.id)
        XCTAssertEqual(store.load().stations.count, 22)
    }

    func testDeletingEveryStationStaysEmptyForTheNextModel() throws {
        let configuration = try testConfiguration()
        let model = makeModel(configuration)
        model.radioStations.remove(Set(model.radioStations.stations.map(\.id)))
        XCTAssertTrue(model.radioStations.stations.isEmpty)
        let next = makeModel(
            try testConfiguration(dataDirectory: configuration.dataDirectory, defaults: configuration.defaults))
        XCTAssertTrue(next.radioStations.stations.isEmpty)
    }

    func testRadioStationsFileLivesInTheDataDirectory() throws {
        let configuration = try testConfiguration()
        let data = try XCTUnwrap(configuration.dataDirectory)
        XCTAssertEqual(
            configuration.radioStationsFileURL.standardizedFileURL,
            data.appending(path: "radio-stations.json").standardizedFileURL)
    }
}
