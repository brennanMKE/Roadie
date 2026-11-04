import MilkMetal
import SkinKit
import VisualizationKit
import XCTest

@testable import Roadie

/// #0260: MilkDropMetalKit 1.1.0's classic visualizer types are reachable from Roadie. CPU path, no Metal device.
@MainActor
final class MilkMetalClassicTests: XCTestCase {
    func testPackageClassicVisualizerRendersA76By16Frame() {
        let visualizer = MilkMetal.ClassicVisualizer()
        XCTAssertEqual(visualizer.render(time: 0).count, 76 * 16 * 4)
        visualizer.size = .windowshade
        XCTAssertEqual(visualizer.render(time: 0).count, 72 * 16 * 4)
    }

    func testClassicVisPaletteKeeps24ColoursInOrder() {
        let source = VisRenderer.defaultColors.map {
            ClassicVisPalette.Color(red: $0.red, green: $0.green, blue: $0.blue)
        }
        let palette = ClassicVisPalette(colors: source)
        XCTAssertEqual(palette.colors.count, 24)
        XCTAssertEqual(palette.colors[2], source[2])
        XCTAssertEqual(palette.colors[23], source[23])
    }
}
