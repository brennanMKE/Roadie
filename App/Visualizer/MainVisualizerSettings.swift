import Foundation
import MilkMetal

/// The main window's visualizer options (design classic-visualizer.md §7), stored in `PlayerModel`'s defaults as
/// Roadie's own strings and numbers, so a rename in MilkDropMetalKit can't lose a setting. Unknown or out-of-range
/// stored values read as the default. The defaults reproduce Webamp's fixed main-window look.
struct MainVisualizerSettings: Equatable {
    enum AnalyzerStyle: String, CaseIterable {
        case normal, fire, line

        /// Settings' label; the menu adds " Style" (#0263).
        var title: String {
            switch self {
            case .normal: "Normal"
            case .fire: "Fire"
            case .line: "Line"
            }
        }
    }

    enum Bands: String, CaseIterable {
        case thick, thin

        var title: String { self == .thick ? "Thick" : "Thin" }
    }

    enum ScopeStyle: String, CaseIterable {
        case dots, lines, solid

        var title: String {
            switch self {
            case .dots: "Dot"
            case .lines: "Line"
            case .solid: "Solid"
            }
        }
    }

    static let refreshRates = [1, 2, 4, 8]
    static let falloffs = Array(1...5)

    /// 1 … 5: Slowest … Fastest.
    static func falloffTitle(_ value: Int) -> String {
        ["Slowest", "Slow", "Moderate", "Fast", "Fastest"][min(max(value, 1), 5) - 1]
    }

    /// 1, 2, 4, 8: Full, Half, Quarter, Eighth.
    static func refreshRateTitle(_ value: Int) -> String {
        switch value {
        case 2: "Half"
        case 4: "Quarter"
        case 8: "Eighth"
        default: "Full"
        }
    }

    var mode: VisualizerModel.Mode = .spectrum
    var analyzerStyle: AnalyzerStyle = .normal
    var bands: Bands = .thick
    var peaks = true
    /// 1 (slowest) … 5 (fastest).
    var barFalloff = 3
    var peakFalloff = 2
    var scopeStyle: ScopeStyle = .lines
    /// Render on every 1st, 2nd, 4th or 8th tick.
    var refreshRate = 1

    enum Key {
        static let mode = "visualizerMode"
        static let analyzerStyle = "visualizer.analyzerStyle"
        static let bands = "visualizer.bands"
        static let peaks = "visualizer.peaks"
        static let barFalloff = "visualizer.barFalloff"
        static let peakFalloff = "visualizer.peakFalloff"
        static let scopeStyle = "visualizer.scopeStyle"
        static let refreshRate = "visualizer.refreshRate"
    }

    static func load(from defaults: UserDefaults) -> MainVisualizerSettings {
        var s = MainVisualizerSettings()
        func int(_ key: String) -> Int? {
            switch defaults.object(forKey: key) {
            case let n as NSNumber: n.intValue
            case let text as String: Int(text)
            default: nil
            }
        }
        if let m = int(Key.mode).flatMap(VisualizerModel.Mode.init(rawValue:)) { s.mode = m }
        if let v = defaults.string(forKey: Key.analyzerStyle).flatMap(AnalyzerStyle.init(rawValue:)) { s.analyzerStyle = v }
        if let v = defaults.string(forKey: Key.bands).flatMap(Bands.init(rawValue:)) { s.bands = v }
        switch defaults.object(forKey: Key.peaks) {
        case let n as NSNumber: s.peaks = n.boolValue
        case let text as String where ["yes", "true", "1", "no", "false", "0"].contains(text.lowercased()):
            s.peaks = ["yes", "true", "1"].contains(text.lowercased())
        default: break
        }
        if let v = int(Key.barFalloff), (1...5).contains(v) { s.barFalloff = v }
        if let v = int(Key.peakFalloff), (1...5).contains(v) { s.peakFalloff = v }
        if let v = defaults.string(forKey: Key.scopeStyle).flatMap(ScopeStyle.init(rawValue:)) { s.scopeStyle = v }
        if let v = int(Key.refreshRate), refreshRates.contains(v) { s.refreshRate = v }
        return s
    }

    func save(to defaults: UserDefaults) {
        defaults.set(mode.rawValue, forKey: Key.mode)
        defaults.set(analyzerStyle.rawValue, forKey: Key.analyzerStyle)
        defaults.set(bands.rawValue, forKey: Key.bands)
        defaults.set(peaks, forKey: Key.peaks)
        defaults.set(barFalloff, forKey: Key.barFalloff)
        defaults.set(peakFalloff, forKey: Key.peakFalloff)
        defaults.set(scopeStyle.rawValue, forKey: Key.scopeStyle)
        defaults.set(refreshRate, forKey: Key.refreshRate)
    }

    /// Maps each option to the package's property.
    @MainActor
    func apply(to classic: MilkMetal.ClassicVisualizer) {
        classic.mode = switch mode {
        case .spectrum: .analyzer
        case .oscilloscope: .oscilloscope
        case .off: .off
        }
        classic.analyzerStyle = switch analyzerStyle {
        case .normal: .normal
        case .fire: .fire
        case .line: .line
        }
        classic.analyzerBands = bands == .thin ? .thin : .thick
        classic.showsPeaks = peaks
        classic.barFalloff = MilkMetal.ClassicVisualizer.Falloff(rawValue: barFalloff) ?? .moderate
        classic.peakFalloff = MilkMetal.ClassicVisualizer.Falloff(rawValue: peakFalloff) ?? .slow
        classic.scopeStyle = switch scopeStyle {
        case .dots: .dots
        case .lines: .lines
        case .solid: .solid
        }
    }
}
