import Foundation
import Testing
@testable import SkinKit

struct ShortcutCodecTests {
    private func decoded(_ json: String) -> ShortcutMap {
        ShortcutMap(data: Data(json.utf8))
    }

    @Test func roundTripsOverrides() {
        var map = ShortcutMap()
        let accepted = map.set(ShortcutBinding(key: "a", modifiers: [.shift, .option]), for: .play)
        #expect(accepted)
        let acceptedToo = map.set(ShortcutBinding(key: "f5", modifiers: .command), for: .menuStop)
        #expect(acceptedToo)
        #expect(ShortcutMap(data: map.encoded()) == map)
    }

    @Test func storesOnlyOverrides() throws {
        #expect(ShortcutMap.defaults.encoded() == nil)
        var map = ShortcutMap()
        let accepted = map.set(ShortcutBinding(key: "a"), for: .play)
        #expect(accepted)
        let data = try #require(map.encoded())
        #expect(String(decoding: data, as: UTF8.self) == #"{"bindings":{"play":{"key":"a","modifiers":0}},"version":1}"#)
    }

    @Test func unknownActionKeepsTheRest() {
        let map = decoded(#"{"version":1,"bindings":{"warp":{"key":"a","modifiers":0},"play":{"key":"g","modifiers":0}}}"#)
        #expect(map.binding(for: .play) == ShortcutBinding(key: "g"))
    }

    @Test func malformedEntryKeepsTheRest() {
        let map = decoded(#"{"version":1,"bindings":{"stop":7,"next":{"key":"a"},"pause":null,"play":{"key":"g","modifiers":0}}}"#)
        #expect(map.binding(for: .play) == ShortcutBinding(key: "g"))
        #expect(map.binding(for: .stop) == ShortcutAction.stop.defaultBinding)
        #expect(map.binding(for: .next) == ShortcutAction.next.defaultBinding)
        #expect(map.binding(for: .pause) == ShortcutAction.pause.defaultBinding)
    }

    @Test func unknownKeyNameKeepsTheRest() {
        let map = decoded(#"{"version":1,"bindings":{"stop":{"key":"warp","modifiers":0},"play":{"key":"g","modifiers":0}}}"#)
        #expect(map.binding(for: .play) == ShortcutBinding(key: "g"))
        #expect(map.binding(for: .stop) == ShortcutAction.stop.defaultBinding)
    }

    @Test func bareMenuBindingIsDropped() {
        let map = decoded(#"{"version":1,"bindings":{"menu.play":{"key":"a","modifiers":0}}}"#)
        #expect(map == .defaults)
    }

    @Test func higherVersionKeepsWhatItCanRead() {
        let map = decoded(#"{"version":99,"extra":true,"bindings":{"play":{"key":"g","modifiers":0}}}"#)
        #expect(map.binding(for: .play) == ShortcutBinding(key: "g"))
    }

    @Test func garbageDataIsDefaults() {
        #expect(ShortcutMap(data: nil) == .defaults)
        #expect(ShortcutMap(data: Data([0xFF, 0x00])) == .defaults)
        #expect(decoded(#"{"version":1,"bindings":[1,2]}"#) == .defaults)
    }
}
