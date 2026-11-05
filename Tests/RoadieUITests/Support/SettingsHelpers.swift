import XCTest

/// Helpers for the tests of Settings' tabs.
extension RoadieUITestCase {
    var settingsWindow: XCUIElement {
        roadie.app.windows.matching(identifier: "com_apple_SwiftUI_Settings_window").firstMatch
    }

    /// Scrolls the Settings form until `element` is inside its visible area. Settings is a 450-pt window, so the
    /// Music Assistant tab's editor sits below the fold, and `RoadieUIApp.click`'s coordinate fallback then clicked
    /// outside the window (run 20261024-234816-47563: `ma.name` at y 1156, no keyboard focus). The scroll direction
    /// is checked after the first step and flipped if the element moved the wrong way.
    func reveal(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        guard element.waitForExistence(timeout: 5) else {
            return XCTFail("no \(element) to scroll to", file: file, line: line)
        }
        let scroll = settingsWindow.scrollViews.firstMatch
        guard scroll.exists else { return }
        var sign: CGFloat = 1
        var previous = element.frame.midY
        for _ in 0..<20 {
            let visible = scroll.frame.insetBy(dx: 0, dy: 8)
            let mid = element.frame.midY
            if visible.contains(CGPoint(x: visible.midX, y: mid)) { return }
            // Below the visible area: bring content up; above: bring it down. One step covers the gap (60-pt steps
            // took up to 9 scrolls per element in run 20261025-000315-56017).
            let below = mid > visible.maxY
            let towards: CGFloat = below ? -1 : 1
            let gap = below ? mid - visible.maxY : visible.minY - mid
            scroll.scroll(byDeltaX: 0, deltaY: towards * sign * min(max(gap + visible.height / 2, 60), 600))
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            let moved = element.frame.midY - previous
            // Content should move opposite to the gap (an element below moves up, so its y shrinks).
            if moved != 0, (moved > 0) == (mid > visible.maxY) { sign = -sign }
            previous = element.frame.midY
        }
        XCTFail("couldn't scroll \(element.identifier) into the Settings window: \(roadie.describe(element))",
            file: file, line: line)
    }
}
