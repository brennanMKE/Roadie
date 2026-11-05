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

    @Test func defaultsAreTodaysKeys() {
        let expected: [ShortcutAction: String] = [
            .previous: "Z", .play: "X", .pause: "C", .stop: "V", .next: "B", .playPause: "Space",
            .seekBack: "←", .seekForward: "→", .volumeUp: "↑", .volumeDown: "↓",
            .toggleShuffle: "S", .toggleRepeat: "R", .openFile: "L", .jumpToFile: "J",
            .menuPrevious: "⌃⌘Z", .menuPlay: "⌃⌘X", .menuPause: "⌃⌘C", .menuStop: "⌃⌘V", .menuNext: "⌃⌘B",
            .menuSeekBack: "⌃⌘←", .menuSeekForward: "⌃⌘→", .menuVolumeUp: "⌃⌘↑", .menuVolumeDown: "⌃⌘↓",
            .menuToggleShuffle: "⌃⌘S", .menuToggleRepeat: "⌃⌘R", .menuOpenFile: "⌘O", .menuJumpToFile: "⌘J",
        ]
        #expect(expected.count == ShortcutAction.allCases.count)
        for action in ShortcutAction.allCases { #expect(action.defaultBinding.displayString == expected[action]) }
    }

    @Test func repeatFollowsTheAction() {
        #expect(ShortcutAction.allCases.filter(\.repeats) == [.seekBack, .seekForward, .volumeUp, .volumeDown])
    }
}
