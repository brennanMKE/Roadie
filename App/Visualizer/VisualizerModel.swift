import AppKit
import AudioCore
import MilkMetal
import Observation
import QuartzCore
import SkinKit
import os

/// Where the main-window display's audio comes from: interleaved Float32 played since the last read. The app reads
/// Roadie's tap (`MonoTapSource`); tests inject a sine.
@MainActor
protocol VisualizerAudioSource: AnyObject {
    func read(elapsed: Double) -> (samples: UnsafeBufferPointer<Float>, channels: Int, sampleRate: Double)?
    func reset()
}

/// The always-on mono ring through AudioCore's `MonoFeedReader` (design classic-visualizer.md §3).
@MainActor
final class MonoTapSource: VisualizerAudioSource {
    private let reader: MonoFeedReader

    init(tap: AnalyzerTap) { reader = MonoFeedReader(tap: tap) }

    func read(elapsed: Double) -> (samples: UnsafeBufferPointer<Float>, channels: Int, sampleRate: Double)? {
        reader.read(elapsed: elapsed).map { ($0.samples, 1, $0.sampleRate) }
    }

    func reset() { reader.reset() }
}

/// Owns the main-window visualizer. A display link ticks while audio plays.
///
/// What draws what (#0261):
/// - The main window's 76x16 display (not shaded): MilkDropMetalKit's `MilkMetal.ClassicVisualizer`, fed each tick
///   from `audioSource` (Roadie's mono tap), rendered on every `settings.refreshRate`-th tick at a clock that excludes
///   paused and stopped time, coloured with the skin's `viscolor.txt`, options from `MainVisualizerSettings`.
/// - The shade strip's 76x5 display: Webamp's port, unchanged: `AnalyzerTap.frame(elapsed:)` → `VisBars` (fixed
///   60 Hz falloff steps) → `VisRenderer(layout: .shade)`. Only the mode applies there.
/// - The playlist editor's 72x16 display (#0264): a second `ClassicVisualizer` at `.windowshade` size, with the same
///   mode, options and palette, fed the same samples, drawn into `playlistImage` while `playlistDisplayActive` (set by
///   `PlayerModel`: main window shaded, playlist open, unshaded and wide enough for its visualizer background).
///
/// Only `VisualizerView` reads `image`, so the rest of the window does not re-render 60 times a second.
@MainActor
@Observable
final class VisualizerModel {
    /// Webamp's VISUALIZER_ORDER: bars, oscilloscope, none.
    enum Mode: Int, CaseIterable {
        case spectrum, oscilloscope, off

        /// The clutter bar's V menu labels.
        var title: String {
            switch self {
            case .spectrum: "Spectrum Analyzer"
            case .oscilloscope: "Oscilloscope"
            case .off: "Off"
            }
        }
    }

    private static let signposter = OSSignposter(subsystem: "co.sstools.roadie", category: "Visualizer")
    private static let log = Logger(subsystem: "co.sstools.roadie", category: "Visualizer")

    private(set) var settings: MainVisualizerSettings
    var mode: Mode { settings.mode }
    /// nil draws nothing (stopped, or mode off).
    private(set) var image: CGImage?
    /// Image pixels per skin pixel: 2 for the doubled shade strip's 152x10 image, else 1.
    private(set) var pointScale = 1
    /// Images produced since launch, either engine (the probe's `framesDrawn`).
    @ObservationIgnored private(set) var framesDrawn = 0
    /// The playlist editor's display (#0264); nil while inactive, stopped or off. Only `PlaylistVisualizerView` reads it.
    private(set) var playlistImage: CGImage?
    /// Playlist images produced since launch (the probe's `playlistVisualizer.framesDrawn`).
    @ObservationIgnored private(set) var playlistFramesDrawn = 0
    /// Whether the playlist editor's display runs. Going inactive clears it and resets its analysis.
    var playlistDisplayActive = false {
        didSet {
            guard playlistDisplayActive != oldValue else { return }
            if playlistDisplayActive {
                if player.state == .paused { renderPlaylist() }
            } else {
                playlistImage = nil
                playlistClassic.reset()
            }
        }
    }
    /// `classic` for the package's main-window display, `shade` for the Webamp strip.
    var engineName: String { isShaded ? "shade" : "classic" }

    @ObservationIgnored private let player: Player
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let classic = MilkMetal.ClassicVisualizer()
    @ObservationIgnored private let playlistClassic: MilkMetal.ClassicVisualizer = {
        let classic = MilkMetal.ClassicVisualizer()
        classic.size = .windowshade
        return classic
    }()
    @ObservationIgnored private let audioSource: VisualizerAudioSource
    /// Seconds of playing time: rises by each tick's elapsed time, never by paused or stopped time.
    @ObservationIgnored private var visClock: TimeInterval = 0
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private var isTicking = false
    @ObservationIgnored private var renderer: VisRenderer
    @ObservationIgnored private var bars = VisBars()
    @ObservationIgnored private var colors: [SkinKit.RGBColor]
    @ObservationIgnored private var isShaded = false
    @ObservationIgnored private var scale: CGFloat = 2
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var fallbackTimer: Timer?
    @ObservationIgnored private var target: DisplayLinkTarget?
    @ObservationIgnored private var accumulator = 0.0
    @ObservationIgnored private var lastSampleCount = -1
    @ObservationIgnored private var lastScope: [Float] = []
    @ObservationIgnored private var running = false
    /// Time of the previous tick, so the read cursor advances by real elapsed time (dropped frames included).
    @ObservationIgnored private var lastTickTime: CFTimeInterval?

    private static let silence = [Float](repeating: 0, count: VisBars.columnCount)

    init(
        player: Player, colors: [SkinKit.RGBColor], defaults: UserDefaults = .standard,
        audioSource: VisualizerAudioSource? = nil
    ) {
        self.player = player
        self.defaults = defaults
        self.colors = colors
        self.audioSource = audioSource ?? MonoTapSource(tap: player.analyzer)
        renderer = VisRenderer(colors: colors)
        settings = MainVisualizerSettings.load(from: defaults)
        settings.apply(to: classic)
        settings.apply(to: playlistClassic)
        classic.palette = Self.palette(colors)
        playlistClassic.palette = classic.palette
    }

    /// SkinKit's parser stays the source of the colours (design §4).
    private static func palette(_ colors: [SkinKit.RGBColor]) -> ClassicVisPalette {
        ClassicVisPalette(colors: colors.map { .init(red: $0.red, green: $0.green, blue: $0.blue) })
    }

    /// Spectrum, then oscilloscope, then off, then spectrum again.
    func cycleMode() {
        setMode(Mode(rawValue: (mode.rawValue + 1) % Mode.allCases.count) ?? .spectrum)
    }

    func setMode(_ mode: Mode) {
        update { $0.mode = mode }
    }

    /// Changes the options: saves them, hands them to the package's visualizer and repaints a paused display.
    func update(_ change: (inout MainVisualizerSettings) -> Void) {
        let old = settings
        var new = settings
        change(&new)
        settings = new
        new.save(to: defaults)
        new.apply(to: classic)
        new.apply(to: playlistClassic)
        if new.mode != old.mode {
            // Off skips the analysis, so the cursors stood still; re-lag them rather than replay old audio.
            if new.mode == .spectrum { player.analyzer.resetCursor() }
            audioSource.reset()
        }
        // Paused and stopped players do not tick, so repaint the frozen state.
        if player.state == .paused {
            render()
            renderPlaylist()
        } else if new.mode == .off {
            image = nil
            playlistImage = nil
        }
    }

    func setColors(_ colors: [SkinKit.RGBColor]) {
        self.colors = colors
        classic.palette = Self.palette(colors)
        playlistClassic.palette = classic.palette
        if player.state == .paused { renderPlaylist() }
        applyLayout()
    }

    /// Winamp draws the shade strip at device resolution when doubled.
    func setScale(_ scale: CGFloat) {
        setLayout(shaded: isShaded, scale: scale)
    }

    /// The main window's 76x16 visualizer, or the shade strip's 76x5 one (at device resolution when `scale` is 2 or
    /// more, as Webamp draws it). Survives a skin switch: `setColors` re-runs it.
    func setLayout(shaded: Bool, scale: CGFloat) {
        isShaded = shaded
        self.scale = scale
        applyLayout()
    }

    private func applyLayout() {
        if isShaded {
            let layout = VisLayout.shade(pixelDensity: scale >= 2 ? 2 : 1)
            renderer = VisRenderer(colors: colors, layout: layout)
            pointScale = layout.pointScale
            bars.maxHeight = layout.maxHeight
            bars.smallVis = true
            bars.pushDown = 0
        } else {
            pointScale = 1
        }
        if player.state == .paused { render() } else { image = nil }
    }

    // MARK: Lifecycle

    func start() {
        guard !running else { return }
        running = true
        makeLink()
        observeState()
        applyState()
    }

    func stop() {
        running = false
        link?.invalidate(); link = nil
        fallbackTimer?.invalidate(); fallbackTimer = nil
        target = nil
        lastTickTime = nil
    }

    private func makeLink() {
        let target = DisplayLinkTarget(model: self)
        self.target = target
        if let screen = NSScreen.main {
            let link = screen.displayLink(target: target, selector: #selector(DisplayLinkTarget.tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            link.isPaused = true
            link.add(to: .main, forMode: .common)
            self.link = link
        } else {
            Self.log.error("no main screen; the visualizer falls back to a 60 Hz timer")
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak target] _ in
                MainActor.assumeIsolated { target?.fire() }
            }
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
    }

    /// Follows `player.state`; `withObservationTracking` fires once per change, so it is re-armed each time.
    private func observeState() {
        guard running else { return }
        withObservationTracking {
            _ = player.state
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.applyState()
                self?.observeState()
            }
        }
    }

    private func setTicking(_ ticking: Bool) {
        if ticking, !isTicking {
            // Resuming: re-lag the cursors, never replay what played before the pause.
            player.analyzer.resetCursor()
            audioSource.reset()
        }
        isTicking = ticking
        link?.isPaused = !ticking
        lastTickTime = nil
        fallbackTimer?.fireDate = ticking ? .now : .distantFuture
    }

    private func applyState() { apply(state: player.state) }

    /// Follows a playback state; internal so tests drive it without a playing engine.
    func apply(state: PlaybackState) {
        switch state {
        case .stopped:
            setTicking(false)
            let (pushDown, maxHeight, smallVis) = (bars.pushDown, bars.maxHeight, bars.smallVis)
            bars = VisBars()
            bars.pushDown = pushDown
            bars.maxHeight = maxHeight
            bars.smallVis = smallVis
            lastSampleCount = -1
            accumulator = 0
            classic.reset()
            playlistClassic.reset()
            audioSource.reset()
            image = nil
            playlistImage = nil
        case .paused:
            setTicking(false)   // the last image stays up, frozen
        case .playing, .loading:
            setTicking(true)
        }
    }

    // MARK: Ticking

    /// `now` is the frame's timestamp; `nominal` the frame duration, used for the first tick after a resume.
    /// `targetTimestamp - timestamp` alone would ignore dropped frames, and the cursor would fall a frame
    /// further behind the audio with each one. Internal so tests drive the clock.
    func tick(now: CFTimeInterval, nominal: Double) {
        guard isTicking else { return }
        let dt = max(lastTickTime.map { now - $0 } ?? nominal, 0)
        lastTickTime = now
        guard mode != .off else { return }   // images are already nil; no analysis while off
        tickClassic(dt: dt)
        if isShaded { tickShade(dt: dt) }
    }

    /// The package's displays (main window unless shaded, playlist editor while active): read once, feed each,
    /// advance the clock, render every Nth tick. The clock advances on every tick, so the refresh rate doesn't change
    /// the falloff speeds.
    private func tickClassic(dt: Double) {
        let feedsMain = !isShaded
        guard feedsMain || playlistDisplayActive else { return }
        let state = Self.signposter.beginInterval("tick")
        defer { Self.signposter.endInterval("tick", state) }
        if let audio = audioSource.read(elapsed: dt) {
            if feedsMain { classic.feed(samples: audio.samples, channels: audio.channels, sampleRate: audio.sampleRate) }
            if playlistDisplayActive {
                playlistClassic.feed(samples: audio.samples, channels: audio.channels, sampleRate: audio.sampleRate)
            }
        }
        visClock += dt
        tickCount += 1
        guard tickCount % max(settings.refreshRate, 1) == 0 else { return }
        if feedsMain { render() }
        renderPlaylist()
    }

    private func renderPlaylist() {
        guard playlistDisplayActive, mode != .off else { playlistImage = nil; return }
        playlistImage = Self.makeImage(
            playlistClassic.render(time: visClock), width: playlistClassic.width, height: playlistClassic.height)
        if playlistImage != nil { playlistFramesDrawn += 1 }
    }

    /// `dt` is real elapsed time: unclamped for the read cursor (it re-lags after long gaps), capped for the bars.
    private func tickShade(dt: Double) {
        let state = Self.signposter.beginInterval("tick")
        defer { Self.signposter.endInterval("tick", state) }

        let frame = player.analyzer.frame(elapsed: dt)
        let fresh = frame.map { $0.sampleCount != lastSampleCount } ?? false
        if let frame {
            lastSampleCount = frame.sampleCount
            lastScope = frame.scope
        }
        accumulator += min(dt, 0.1)
        let steps = min(Int(accumulator * 60), 4)
        accumulator -= Double(steps) / 60
        if accumulator > 1.0 / 60 { accumulator = 0 }   // a long stall does not fast-forward the bars
        var spectrum = fresh ? (frame?.spectrum ?? Self.silence) : Self.silence
        if renderer.layout.columnCount == 37 {
            // The 1x shade strip has half the columns: average adjacent pairs of the 75 bands.
            spectrum = (0..<37).map { ((spectrum[safe: 2 * $0] ?? 0) + (spectrum[safe: 2 * $0 + 1] ?? 0)) / 2 }
        }
        for _ in 0..<steps { bars.step(spectrum) }
        render()
    }

    private func render() {
        guard mode != .off else { image = nil; return }
        if isShaded {
            renderer.clear()
            switch mode {
            case .spectrum:
                renderer.drawBars(heights: bars.heights, peaks: bars.peaks, pushDown: bars.pushDown)
            case .oscilloscope:
                renderer.drawOscilloscope(lastScope, pushDown: bars.pushDown)
            case .off:
                break
            }
            image = renderer.makeImage()
        } else {
            image = Self.makeImage(classic.render(time: visClock), width: classic.width, height: classic.height)
        }
        if image != nil { framesDrawn += 1 }
    }

    /// RGBA bytes as an sRGB image; every drawn pixel is opaque, so premultiplied equals straight.
    private static func makeImage(_ rgba: [UInt8], width: Int, height: Int) -> CGImage? {
        guard rgba.count == width * height * 4, let provider = CGDataProvider(data: Data(rgba) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// `CADisplayLink` retains its target, so this trampoline holds the model weakly.
@MainActor
private final class DisplayLinkTarget: NSObject {
    weak var model: VisualizerModel?

    init(model: VisualizerModel) { self.model = model }

    @objc func tick(_ link: CADisplayLink) {
        model?.tick(now: link.timestamp, nominal: link.targetTimestamp - link.timestamp)
    }

    func fire() { model?.tick(now: CACurrentMediaTime(), nominal: 1.0 / 60) }
}
