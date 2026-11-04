import AppKit
import SkinKit

/// The built-in visualizer's menu (Winamp's clutter bar V and right-click on the vis): its three modes, Winamp 2's
/// options as five submenus (#0262, design classic-visualizer.md §6), then Start/Stop Visualization (#0235) and
/// Visualization Settings… (#0241). Built on each open, so the check marks are always current.
@MainActor
enum VisualizerMenu {
    static let startStopTitle = "Start/Stop Visualization"
    static let settingsTitle = "Visualization Settings\u{2026}"

    static let analyzerOptionsTitle = "Analyzer Options"
    static let oscilloscopeOptionsTitle = "Oscilloscope Options"
    static let analyzerFalloffTitle = "Analyzer Falloff"
    static let peaksFalloffTitle = "Peaks Falloff"
    static let refreshRateTitle = "Refresh Rate"
    static let submenuTitles = [
        analyzerOptionsTitle, oscilloscopeOptionsTitle, analyzerFalloffTitle, peaksFalloffTitle, refreshRateTitle,
    ]

    // Built from `MainVisualizerSettings`' labels, which Settings › Visualization › Main Window shows too (#0263).
    static func styleTitle(_ style: MainVisualizerSettings.AnalyzerStyle) -> String { "\(style.title) Style" }
    static func bandsTitle(_ bands: MainVisualizerSettings.Bands) -> String { "\(bands.title) Bands" }
    static func scopeTitle(_ style: MainVisualizerSettings.ScopeStyle) -> String { "\(style.title) Scope" }

    static let normalStyleTitle = styleTitle(.normal)
    static let fireStyleTitle = styleTitle(.fire)
    static let lineStyleTitle = styleTitle(.line)
    static let peaksTitle = "Peaks"
    static let thinBandsTitle = bandsTitle(.thin)
    static let thickBandsTitle = bandsTitle(.thick)
    static let dotScopeTitle = scopeTitle(.dots)
    static let lineScopeTitle = scopeTitle(.lines)
    static let solidScopeTitle = scopeTitle(.solid)
    /// Falloff 1…5.
    static let falloffTitles = MainVisualizerSettings.falloffs.map(MainVisualizerSettings.falloffTitle)
    /// Refresh rate 1, 2, 4, 8 (`MainVisualizerSettings.refreshRates`).
    static let refreshRateTitles = MainVisualizerSettings.refreshRates.map(MainVisualizerSettings.refreshRateTitle)

    static func make(model: PlayerModel) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let visualizer = model.visualizer
        for mode in VisualizerModel.Mode.allCases {
            let item = ActionMenuItem(title: mode.title) { visualizer.setMode(mode) }
            item.state = visualizer.mode == mode ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for item in optionItems(visualizer) { menu.addItem(item) }
        menu.addItem(.separator())
        let visualization = model.visualization
        let toggle = ActionMenuItem(title: startStopTitle) { visualization.toggle() }
        toggle.keyEquivalent = "k"
        toggle.keyEquivalentModifierMask = [.command, .shift]
        toggle.state = visualization.isOpen ? .on : .off
        menu.addItem(toggle)
        let settings = ActionMenuItem(title: settingsTitle) { [weak model] in model?.perform(.visualizationSettings) }
        settings.keyEquivalent = "k"
        settings.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(settings)
        return menu
    }

    /// The five option submenus, always enabled whatever the mode (Winamp let you set them while showing another).
    private static func optionItems(_ visualizer: VisualizerModel) -> [NSMenuItem] {
        let s = visualizer.settings
        func choice(_ title: String, _ on: Bool, _ change: @escaping (inout MainVisualizerSettings) -> Void) -> NSMenuItem {
            let item = ActionMenuItem(title: title) { visualizer.update(change) }
            item.state = on ? .on : .off
            return item
        }
        func submenu(_ title: String, _ items: [NSMenuItem], enabled: Bool = true) -> NSMenuItem {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: title)
            sub.autoenablesItems = false
            for item in items { sub.addItem(item) }
            parent.submenu = sub
            parent.isEnabled = enabled
            return parent
        }
        let styles: [(String, MainVisualizerSettings.AnalyzerStyle)] = [
            (normalStyleTitle, .normal), (fireStyleTitle, .fire), (lineStyleTitle, .line),
        ]
        let analyzer = styles.map { title, style in choice(title, s.analyzerStyle == style) { $0.analyzerStyle = style } }
            + [.separator(), choice(peaksTitle, s.peaks) { $0.peaks.toggle() }, .separator()]
            + [(thinBandsTitle, MainVisualizerSettings.Bands.thin), (thickBandsTitle, .thick)].map { title, bands in
                choice(title, s.bands == bands) { $0.bands = bands }
            }
        let scopes: [(String, MainVisualizerSettings.ScopeStyle)] = [
            (dotScopeTitle, .dots), (lineScopeTitle, .lines), (solidScopeTitle, .solid),
        ]
        let scope = scopes.map { title, style in choice(title, s.scopeStyle == style) { $0.scopeStyle = style } }
        let barFalloff = falloffTitles.enumerated().map { index, title in
            choice(title, s.barFalloff == index + 1) { $0.barFalloff = index + 1 }
        }
        let peakFalloff = falloffTitles.enumerated().map { index, title in
            choice(title, s.peakFalloff == index + 1) { $0.peakFalloff = index + 1 }
        }
        let refresh = zip(refreshRateTitles, MainVisualizerSettings.refreshRates).map { title, rate in
            choice(title, s.refreshRate == rate) { $0.refreshRate = rate }
        }
        return [
            submenu(analyzerOptionsTitle, analyzer),
            submenu(oscilloscopeOptionsTitle, scope),
            submenu(analyzerFalloffTitle, barFalloff),
            submenu(peaksFalloffTitle, peakFalloff, enabled: s.peaks),
            submenu(refreshRateTitle, refresh),
        ]
    }
}
