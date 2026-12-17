import Foundation
import LocalPlayback
import XCTest

@testable import Roadie

/// The station sheet's rules (#0284).
final class RadioStationFormTests: XCTestCase {
    private let starter = RadioStationList.starter

    func testIncompleteUntilTheURLParses() {
        var form = RadioStationForm()
        XCTAssertEqual(form.validate(against: starter), .incomplete)
        form.url = "not a url"
        XCTAssertEqual(form.validate(against: starter), .incomplete)
        form.url = "https://radio.example.com/live"
        guard case .valid = form.validate(against: starter) else { return XCTFail("not valid") }
    }

    func testNameDefaultsToTheHost() {
        var form = RadioStationForm()
        form.url = "https://radio.example.com/live"
        form.name = "  "
        guard case .valid(let station) = form.validate(against: []) else { return XCTFail("not valid") }
        XCTAssertEqual(station.name, "radio.example.com")
    }

    func testEmptyNoteIsNil() {
        var form = RadioStationForm()
        form.url = "https://radio.example.com/live"
        form.note = "   "
        guard case .valid(let station) = form.validate(against: []) else { return XCTFail("not valid") }
        XCTAssertNil(station.note)
    }

    func testDuplicateURLNamesTheStationAlreadyListed() {
        var form = RadioStationForm()
        form.url = "https://STREAM.kalx.berkeley.edu:8443/kalx-128.mp3"
        let outcome = form.validate(against: starter)
        XCTAssertEqual(outcome, .duplicate(name: "KALX 90.7"))
        XCTAssertEqual(RadioStationForm.message(for: outcome), "Already in the list as KALX 90.7.")
    }

    func testEditingKeepsItsIDAndItsOwnURLIsNotADuplicate() {
        let groove = starter[0]
        var form = RadioStationForm(groove)
        form.name = "Groovy"
        guard case .valid(let station) = form.validate(against: starter, editing: groove) else {
            return XCTFail("its own URL counted as a duplicate")
        }
        XCTAssertEqual(station.id, groove.id)
        XCTAssertEqual(station.name, "Groovy")
        form.url = starter[1].url.absoluteString
        XCTAssertEqual(form.validate(against: starter, editing: groove), .duplicate(name: starter[1].name))
    }
}

/// The Radio Stations window's selection and status rules (#0284).
final class RadioStationsWindowLogicTests: XCTestCase {
    private let stations = Array(RadioStationList.starter.prefix(5))

    func testSelectionAfterDeleteMovesToTheNextRow() {
        let next = RadioStationsWindowLogic.selectionAfterDelete([stations[1].id, stations[2].id], in: stations)
        XCTAssertEqual(next, stations[3].id)
    }

    func testSelectionAfterDeletingTheLastRowsMovesUp() {
        let next = RadioStationsWindowLogic.selectionAfterDelete([stations[3].id, stations[4].id], in: stations)
        XCTAssertEqual(next, stations[2].id)
    }

    func testSelectionAfterDeletingEverythingIsNil() {
        XCTAssertNil(RadioStationsWindowLogic.selectionAfterDelete(Set(stations.map(\.id)), in: stations))
        XCTAssertNil(RadioStationsWindowLogic.selectionAfterDelete([], in: stations))
    }

    func testRestoreMessage() {
        XCTAssertEqual(RadioStationsWindowLogic.restoreMessage(0), "All the starter stations are already in the list.")
        XCTAssertEqual(RadioStationsWindowLogic.restoreMessage(1), "Added 1 station.")
        XCTAssertEqual(RadioStationsWindowLogic.restoreMessage(3), "Added 3 stations.")
    }
}
