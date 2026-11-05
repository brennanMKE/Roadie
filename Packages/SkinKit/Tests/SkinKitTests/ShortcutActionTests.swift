import Testing
@testable import SkinKit

struct ShortcutActionTests {
    @Test func rawValuesArePinned() {
        let window = [
            "previous", "play", "pause", "stop", "next", "playPause", "seekBack", "seekForward", "volumeUp", "volumeDown",
            "toggleShuffle", "toggleRepeat", "openFile", "jumpToFile",
        ]
        let menu = [
            "previous", "play", "pause", "stop", "next", "seekBack", "seekForward", "volumeUp", "volumeDown",
            "toggleShuffle", "toggleRepeat", "openFile", "jumpToFile",
        ].map { "menu.\($0)" }
        #expect(ShortcutAction.allCases.map(\.rawValue) == window + menu)
    }

    @Test func catalogHasEveryWinampHotkey() {
        #expect(ShortcutAction.allCases.count == 27)
        let windowRows = ShortcutAction.allCases.filter { $0.scope == .skinnedWindow }
        #expect(windowRows.count == WinampHotkey.allCases.count)
        for hotkey in WinampHotkey.allCases { #expect(windowRows.contains { $0.hotkey == hotkey }) }
    }

    @Test func menuRowsAllIncludeCommand() {
        let menuRows = ShortcutAction.allCases.filter { $0.scope == .menuBar }
        #expect(menuRows.count == 13)
        for action in menuRows {
            #expect(action.defaultBinding.modifiers.contains(.command))
            #expect(action.defaultBinding.isValid(in: .menuBar))
        }
    }

    @Test func repeatFollowsTheAction() {
        #expect(ShortcutAction.allCases.filter(\.repeats) == [.seekBack, .seekForward, .volumeUp, .volumeDown])
    }
}
