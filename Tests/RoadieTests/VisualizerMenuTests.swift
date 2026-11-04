import AppKit
import XCTest

@testable import Roadie

/// `VisualizerMenu`: the modes, then Winamp 2's options as five submenus (#0262).
@MainActor
final class VisualizerMenuTests: PlayerModelTestCase {
    private typealias M = VisualizerMenu

    private func submenu(_ title: String, in menu: NSMenu) throws -> NSMenu {
        try XCTUnwrap(menu.item(withTitle: title)?.submenu, "no submenu \(title)")
    }

    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
    }

    private func checked(_ menu: NSMenu) -> [String] {
        menu.items.filter { $0.state == .on }.map(\.title)
    }

    private func choose(_ title: String, in menu: NSMenu) throws {
        let item = try XCTUnwrap(menu.item(withTitle: title), "no item \(title)")
        let action = try XCTUnwrap(item.action)
        NSApp.sendAction(action, to: item.target, from: item)
    }

    func testModeItemsComeFirstWithTheirTitles() throws {
        let menu = VisualizerMenu.make(model: try makeModel())
        XCTAssertEqual(
            titles(menu),
            ["Spectrum Analyzer", "Oscilloscope", "Off", "-"] + M.submenuTitles + ["-", M.startStopTitle, M.settingsTitle])
        XCTAssertEqual(checked(menu), ["Spectrum Analyzer"])
    }

    func testSubmenusHaveWinampsItems() throws {
        let menu = VisualizerMenu.make(model: try makeModel())
        XCTAssertEqual(
            titles(try submenu(M.analyzerOptionsTitle, in: menu)),
            ["Normal Style", "Fire Style", "Line Style", "-", "Peaks", "-", "Thin Bands", "Thick Bands"])
        XCTAssertEqual(titles(try submenu(M.oscilloscopeOptionsTitle, in: menu)), ["Dot Scope", "Line Scope", "Solid Scope"])
        let speeds = ["Slowest", "Slow", "Moderate", "Fast", "Fastest"]
        XCTAssertEqual(titles(try submenu(M.analyzerFalloffTitle, in: menu)), speeds)
        XCTAssertEqual(titles(try submenu(M.peaksFalloffTitle, in: menu)), speeds)
        XCTAssertEqual(titles(try submenu(M.refreshRateTitle, in: menu)), ["Full", "Half", "Quarter", "Eighth"])
        for title in M.submenuTitles { XCTAssertTrue(try XCTUnwrap(menu.item(withTitle: title)).isEnabled, title) }
    }

    func testCheckMarksFollowTheSettings() throws {
        let model = try makeModel()
        let defaults = model.visualizer.settings
        let menu = VisualizerMenu.make(model: model)
        XCTAssertEqual(checked(try submenu(M.analyzerOptionsTitle, in: menu)), ["Normal Style", "Peaks", "Thick Bands"])
        XCTAssertEqual(checked(try submenu(M.oscilloscopeOptionsTitle, in: menu)), ["Line Scope"])
        XCTAssertEqual(checked(try submenu(M.analyzerFalloffTitle, in: menu)), ["Moderate"])
        XCTAssertEqual(checked(try submenu(M.peaksFalloffTitle, in: menu)), ["Slow"])
        XCTAssertEqual(checked(try submenu(M.refreshRateTitle, in: menu)), ["Full"])
        XCTAssertEqual(defaults, MainVisualizerSettings())

        model.visualizer.update {
            $0.analyzerStyle = .fire
            $0.bands = .thin
            $0.peaks = false
            $0.scopeStyle = .solid
            $0.barFalloff = 5
            $0.peakFalloff = 1
            $0.refreshRate = 4
        }
        let changed = VisualizerMenu.make(model: model)
        XCTAssertEqual(checked(try submenu(M.analyzerOptionsTitle, in: changed)), ["Fire Style", "Thin Bands"])
        XCTAssertEqual(checked(try submenu(M.oscilloscopeOptionsTitle, in: changed)), ["Solid Scope"])
        XCTAssertEqual(checked(try submenu(M.analyzerFalloffTitle, in: changed)), ["Fastest"])
        XCTAssertEqual(checked(try submenu(M.peaksFalloffTitle, in: changed)), ["Slowest"])
        XCTAssertEqual(checked(try submenu(M.refreshRateTitle, in: changed)), ["Quarter"])
    }

    func testChoosingAnItemUpdatesTheSettings() throws {
        let model = try makeModel()
        let defaults = model.defaults
        func menu(_ title: String) throws -> NSMenu { try submenu(title, in: VisualizerMenu.make(model: model)) }

        try choose("Fire Style", in: menu(M.analyzerOptionsTitle))
        XCTAssertEqual(model.visualizer.settings.analyzerStyle, .fire)
        XCTAssertEqual(defaults.string(forKey: MainVisualizerSettings.Key.analyzerStyle), "fire")
        try choose("Line Style", in: menu(M.analyzerOptionsTitle))
        XCTAssertEqual(model.visualizer.settings.analyzerStyle, .line)
        try choose("Peaks", in: menu(M.analyzerOptionsTitle))
        XCTAssertFalse(model.visualizer.settings.peaks)
        XCTAssertEqual(defaults.object(forKey: MainVisualizerSettings.Key.peaks) as? Bool, false)
        try choose("Peaks", in: menu(M.analyzerOptionsTitle))
        XCTAssertTrue(model.visualizer.settings.peaks)
        try choose("Thin Bands", in: menu(M.analyzerOptionsTitle))
        XCTAssertEqual(model.visualizer.settings.bands, .thin)
        XCTAssertEqual(defaults.string(forKey: MainVisualizerSettings.Key.bands), "thin")

        try choose("Dot Scope", in: menu(M.oscilloscopeOptionsTitle))
        XCTAssertEqual(model.visualizer.settings.scopeStyle, .dots)
        XCTAssertEqual(defaults.string(forKey: MainVisualizerSettings.Key.scopeStyle), "dots")

        for (index, title) in M.falloffTitles.enumerated() {
            try choose(title, in: menu(M.analyzerFalloffTitle))
            XCTAssertEqual(model.visualizer.settings.barFalloff, index + 1, title)
            XCTAssertEqual(defaults.integer(forKey: MainVisualizerSettings.Key.barFalloff), index + 1, title)
            try choose(title, in: menu(M.peaksFalloffTitle))
            XCTAssertEqual(model.visualizer.settings.peakFalloff, index + 1, title)
            XCTAssertEqual(defaults.integer(forKey: MainVisualizerSettings.Key.peakFalloff), index + 1, title)
        }
        for (rate, title) in zip([1, 2, 4, 8], M.refreshRateTitles).reversed() {
            try choose(title, in: menu(M.refreshRateTitle))
            XCTAssertEqual(model.visualizer.settings.refreshRate, rate, title)
            XCTAssertEqual(defaults.integer(forKey: MainVisualizerSettings.Key.refreshRate), rate, title)
        }
        XCTAssertEqual(model.visualizer.settings.mode, .spectrum, "an option changed the mode")
    }

    func testPeaksFalloffIsDisabledWithoutPeaks() throws {
        let model = try makeModel()
        XCTAssertTrue(try XCTUnwrap(VisualizerMenu.make(model: model).item(withTitle: M.peaksFalloffTitle)).isEnabled)
        model.visualizer.update { $0.peaks = false }
        let menu = VisualizerMenu.make(model: model)
        XCTAssertFalse(try XCTUnwrap(menu.item(withTitle: M.peaksFalloffTitle)).isEnabled)
        XCTAssertTrue(try XCTUnwrap(menu.item(withTitle: M.analyzerFalloffTitle)).isEnabled)
    }
}
