import XCTest

@testable import Roadie

final class MainVisualizerSettingsTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "co.sstools.roadie.tests.mainvis.\(UUID())"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDefaultsMatchTodaysLook() {
        let s = MainVisualizerSettings.load(from: defaults)
        XCTAssertEqual(s.mode, .spectrum)
        XCTAssertEqual(s.analyzerStyle, .normal)
        XCTAssertEqual(s.bands, .thick)
        XCTAssertTrue(s.peaks)
        XCTAssertEqual(s.barFalloff, 3)
        XCTAssertEqual(s.peakFalloff, 2)
        XCTAssertEqual(s.scopeStyle, .lines)
        XCTAssertEqual(s.refreshRate, 1)
    }

    func testRoundTrip() {
        var s = MainVisualizerSettings()
        s.mode = .off
        s.analyzerStyle = .fire
        s.bands = .thin
        s.peaks = false
        s.barFalloff = 5
        s.peakFalloff = 1
        s.scopeStyle = .solid
        s.refreshRate = 8
        s.save(to: defaults)
        XCTAssertEqual(MainVisualizerSettings.load(from: defaults), s)
    }

    func testJunkValuesReadAsDefaults() {
        defaults.set(7, forKey: "visualizerMode")
        defaults.set("plasma", forKey: "visualizer.analyzerStyle")
        defaults.set("medium", forKey: "visualizer.bands")
        defaults.set("maybe", forKey: "visualizer.peaks")
        defaults.set(0, forKey: "visualizer.barFalloff")
        defaults.set(9, forKey: "visualizer.peakFalloff")
        defaults.set("wavy", forKey: "visualizer.scopeStyle")
        defaults.set(3, forKey: "visualizer.refreshRate")
        XCTAssertEqual(MainVisualizerSettings.load(from: defaults), MainVisualizerSettings())
    }

    func testExistingModeKeyIsKept() {
        defaults.set(1, forKey: "visualizerMode")
        XCTAssertEqual(MainVisualizerSettings.load(from: defaults).mode, .oscilloscope)
    }
}
