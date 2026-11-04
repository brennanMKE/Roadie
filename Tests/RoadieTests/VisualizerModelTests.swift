import AudioCore
import SkinKit
import XCTest

@testable import Roadie

/// A deterministic test signal: a sine, or white-ish noise when `frequency` is nil; `elapsed` seconds per read, mono
/// at 48 kHz.
@MainActor
private final class TestAudioSource: VisualizerAudioSource {
    let frequency: Double?
    /// Reads zeros while set (#0264's reset test).
    var silent = false
    private var phase = 0.0
    private var noise: UInt32 = 12_345
    private var buffer: [Float] = []

    init(frequency: Double? = 1_000) { self.frequency = frequency }

    func read(elapsed: Double) -> (samples: UnsafeBufferPointer<Float>, channels: Int, sampleRate: Double)? {
        let rate = 48_000.0
        let count = max(Int(elapsed * rate), 1)
        buffer = (0..<count).map { _ in
            if silent { return 0 }
            if let frequency {
                phase += 2 * .pi * frequency / rate
                return Float(0.8 * sin(phase))
            }
            noise = noise &* 1_664_525 &+ 1_013_904_223
            return Float(Double(noise) / Double(UInt32.max) * 1.6 - 0.8)
        }
        // The model feeds it before the next read, so the array's storage outlives the pointer's use.
        return buffer.withUnsafeBufferPointer { ($0, 1, rate) }
    }

    func reset() {}
}

/// #0261: the main window's display through MilkDropMetalKit's `ClassicVisualizer`.
@MainActor
final class VisualizerModelTests: PlayerModelTestCase {
    private var visSuites: [String] = []
    private var tickTime = 0.0

    override func tearDown() async throws {
        for name in visSuites { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        visSuites = []
        try await super.tearDown()
    }

    /// Colour i is (10 i, 100, 200), so a pixel's red channel names its palette index.
    private static let indexColours = (0..<24).map { SkinKit.RGBColor(red: UInt8($0 * 10), green: 100, blue: 200) }

    private func makeVisualizer(_ source: TestAudioSource = TestAudioSource()) throws -> VisualizerModel {
        let model = try makeModel()
        let name = "co.sstools.roadie.tests.vis.\(UUID())"
        visSuites.append(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let vis = VisualizerModel(player: model.player, colors: Self.indexColours, defaults: defaults, audioSource: source)
        vis.setLayout(shaded: false, scale: 1)
        vis.apply(state: .playing)
        return vis
    }

    private func ticks(_ vis: VisualizerModel, _ count: Int) {
        for _ in 0..<count {
            tickTime += 1.0 / 60
            vis.tick(now: tickTime, nominal: 1.0 / 60)
        }
    }

    private func bytes(_ image: CGImage?) throws -> (bytes: [UInt8], width: Int, height: Int, stride: Int) {
        let image = try XCTUnwrap(image)
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        return ([UInt8](data), image.width, image.height, image.bytesPerRow)
    }

    /// Palette index per pixel, rows from the top (red / 10).
    private func indices(_ image: CGImage?) throws -> [[Int]] {
        let b = try bytes(image)
        return (0..<b.height).map { y in (0..<b.width).map { x in Int(b.bytes[y * b.stride + 4 * x]) / 10 } }
    }

    private func columnHasAnalyzer(_ grid: [[Int]], _ x: Int) -> Bool {
        grid.contains { (2...17).contains($0[x]) }
    }

    func testPlayingDrawsA76By16ImageFromThePackage() throws {
        let vis = try makeVisualizer()
        ticks(vis, 30)
        let image = try XCTUnwrap(vis.image)
        XCTAssertEqual(vis.engineName, "classic")
        XCTAssertEqual(image.width, 76)
        XCTAssertEqual(image.height, 16)
        XCTAssertEqual(vis.pointScale, 1)
        let drawn = vis.framesDrawn
        ticks(vis, 10)
        XCTAssertEqual(vis.framesDrawn, drawn + 10)
    }

    func testA1kHzSineLightsTheMiddleBars() throws {
        let vis = try makeVisualizer()
        ticks(vis, 60)
        let grid = try indices(vis.image)
        XCTAssertTrue((20..<56).contains { columnHasAnalyzer(grid, $0) }, "no lit middle bars: \(grid)")
        for x in [0, 1, 2, 73, 74, 75] {
            XCTAssertFalse(columnHasAnalyzer(grid, x), "column \(x) lit: \(grid)")
        }
    }

    func testSkinColoursReachThePalette() throws {
        let vis = try makeVisualizer()
        var colours = Self.indexColours
        colours[0] = SkinKit.RGBColor(red: 12, green: 34, blue: 56)
        vis.setColors(colours)
        ticks(vis, 30)
        let b = try bytes(vis.image)
        XCTAssertEqual(Array(b.bytes[0..<4]), [12, 34, 56, 255])
    }

    func testOptionsReachTheVisualizer() throws {
        let vis = try makeVisualizer(TestAudioSource(frequency: nil))
        ticks(vis, 60)
        var grid = try indices(vis.image)
        XCTAssertTrue((0..<76).contains { columnHasAnalyzer(grid, $0) }, "noise lit nothing: \(grid)")
        // Thick: every fourth column is a gap.
        for x in stride(from: 3, to: 76, by: 4) { XCTAssertFalse(columnHasAnalyzer(grid, x), "gap \(x) lit: \(grid)") }

        vis.update { $0.bands = .thin }
        ticks(vis, 30)
        grid = try indices(vis.image)
        let lit = (0..<76).map { columnHasAnalyzer(grid, $0) }
        XCTAssertTrue((0..<72).contains { x in (x..<x + 4).allSatisfy { lit[$0] } }, "thin bands left gaps: \(grid)")

        let scope = try makeVisualizer(TestAudioSource(frequency: 1_000))
        scope.update {
            $0.mode = .oscilloscope
            $0.scopeStyle = .solid
        }
        ticks(scope, 30)
        grid = try indices(scope.image)
        for x in 0..<76 {
            XCTAssertTrue((18...22).contains(grid[8][x]), "column \(x) doesn't fill from the centre row: \(grid)")
        }
    }

    func testRefreshRateSkipsFrames() throws {
        let vis = try makeVisualizer()
        vis.update { $0.refreshRate = 4 }
        ticks(vis, 8)
        let drawn = vis.framesDrawn
        ticks(vis, 40)
        XCTAssertEqual(vis.framesDrawn, drawn + 10)
    }

    func testPauseFreezesAndStopClears() throws {
        let vis = try makeVisualizer()
        ticks(vis, 30)
        let frozen = try XCTUnwrap(vis.image)
        let drawn = vis.framesDrawn
        vis.apply(state: .paused)
        ticks(vis, 10)
        XCTAssertTrue(vis.image === frozen)
        XCTAssertEqual(vis.framesDrawn, drawn)
        vis.apply(state: .stopped)
        XCTAssertNil(vis.image)
        ticks(vis, 10)
        XCTAssertNil(vis.image)
    }

    func testOffDrawsNothing() throws {
        let vis = try makeVisualizer()
        ticks(vis, 10)
        vis.setMode(.off)
        XCTAssertNil(vis.image)
        let drawn = vis.framesDrawn
        ticks(vis, 20)
        XCTAssertNil(vis.image)
        XCTAssertEqual(vis.framesDrawn, drawn)
    }

    func testShadedLayoutStillUsesTheWebampStrip() throws {
        let vis = try makeVisualizer()
        vis.setLayout(shaded: true, scale: 1)
        ticks(vis, 10)
        XCTAssertEqual(vis.engineName, "shade")
        let image = try XCTUnwrap(vis.image)
        XCTAssertEqual(image.width, 76)
        XCTAssertEqual(image.height, 5)
        XCTAssertEqual(vis.pointScale, 1)
    }

    // MARK: The playlist editor's display (#0264)

    func testPlaylistDisplayDrawsOnlyWhenActive() throws {
        let vis = try makeVisualizer()
        ticks(vis, 30)
        XCTAssertNil(vis.playlistImage)
        XCTAssertEqual(vis.playlistFramesDrawn, 0)
        vis.setLayout(shaded: true, scale: 1)
        vis.playlistDisplayActive = true
        ticks(vis, 30)
        let image = try XCTUnwrap(vis.playlistImage)
        XCTAssertEqual(image.width, 72)
        XCTAssertEqual(image.height, 16)
        let drawn = vis.playlistFramesDrawn
        ticks(vis, 10)
        XCTAssertEqual(vis.playlistFramesDrawn, drawn + 10)
        let grid = try indices(vis.playlistImage)
        XCTAssertTrue((0..<72).contains { columnHasAnalyzer(grid, $0) }, "nothing lit: \(grid)")
        // The shade strip still draws alongside it.
        XCTAssertEqual(vis.engineName, "shade")
        XCTAssertEqual(vis.image?.height, 5)
    }

    func testPlaylistDisplayFollowsModeAndOptions() throws {
        let vis = try makeVisualizer()
        vis.setLayout(shaded: true, scale: 1)
        vis.playlistDisplayActive = true
        vis.update {
            $0.mode = .oscilloscope
            $0.scopeStyle = .solid
        }
        ticks(vis, 30)
        let grid = try indices(vis.playlistImage)
        for x in 0..<72 {
            XCTAssertTrue((18...22).contains(grid[8][x]), "column \(x) doesn't fill from the centre row: \(grid)")
        }
        vis.setMode(.off)
        XCTAssertNil(vis.playlistImage)
        ticks(vis, 10)
        XCTAssertNil(vis.playlistImage)
    }

    func testPlaylistDisplayUsesTheSkinPalette() throws {
        let vis = try makeVisualizer()
        var colours = Self.indexColours
        colours[0] = SkinKit.RGBColor(red: 12, green: 34, blue: 56)
        vis.setColors(colours)
        vis.setLayout(shaded: true, scale: 1)
        vis.playlistDisplayActive = true
        ticks(vis, 30)
        let b = try bytes(vis.playlistImage)
        XCTAssertEqual(Array(b.bytes[0..<4]), [12, 34, 56, 255])
    }

    func testPlaylistDisplayResetsWhenItGoesInactive() throws {
        let source = TestAudioSource()
        let vis = try makeVisualizer(source)
        vis.setLayout(shaded: true, scale: 1)
        vis.playlistDisplayActive = true
        ticks(vis, 60)
        let lit = try indices(vis.playlistImage)
        XCTAssertTrue((0..<72).contains { columnHasAnalyzer(lit, $0) }, "nothing lit: \(lit)")
        vis.playlistDisplayActive = false
        XCTAssertNil(vis.playlistImage)
        ticks(vis, 5)
        XCTAssertNil(vis.playlistImage)
        // Back on silence: a reset display has no bars or peaks left to fall.
        source.silent = true
        vis.playlistDisplayActive = true
        ticks(vis, 1)
        let grid = try indices(vis.playlistImage)
        XCTAssertFalse((0..<72).contains { columnHasAnalyzer(grid, $0) }, "old bars survived: \(grid)")
        // Pause freezes, stop clears.
        ticks(vis, 5)
        let frozen = try XCTUnwrap(vis.playlistImage)
        vis.apply(state: .paused)
        ticks(vis, 5)
        XCTAssertTrue(vis.playlistImage === frozen)
        vis.apply(state: .stopped)
        XCTAssertNil(vis.playlistImage)
    }

    func testActiveOnlyWhenMainShadedAndPlaylistOpenUnshadedAndWide() {
        for mainShaded in [false, true] {
            for playlistOpen in [false, true] {
                for playlistShaded in [false, true] {
                    for width in [0, 2, 3] {
                        let layout = PlaylistLayout(steps: .init(width: width, height: 0))
                        let active = PlayerModel.playlistVisualizerActive(
                            mainShaded: mainShaded, playlistOpen: playlistOpen, playlistShaded: playlistShaded,
                            layout: layout)
                        XCTAssertEqual(
                            active, mainShaded && playlistOpen && !playlistShaded && width == 3,
                            "main shaded \(mainShaded), open \(playlistOpen), shaded \(playlistShaded), width \(width)")
                    }
                }
            }
        }
    }
}
