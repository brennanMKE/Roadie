import SkinKit
import XCTest

@testable import Roadie

/// `ShortcutsStore` persists the map in the configuration's defaults (#0278).
@MainActor
final class ShortcutsStoreTests: PlayerModelTestCase {
    private let binding = ShortcutBinding(key: "a")

    func testSetPersistsToTheConfigurationDefaults() throws {
        let defaults = try testConfiguration().defaults
        let store = ShortcutsStore(defaults: defaults)
        XCTAssertNil(defaults.data(forKey: ShortcutsStore.defaultsKey))
        XCTAssertTrue(store.set(binding, for: .play))
        XCTAssertEqual(store.map.binding(for: .play), binding)
        XCTAssertEqual(ShortcutMap(data: defaults.data(forKey: ShortcutsStore.defaultsKey)).binding(for: .play), binding)
    }

    func testANewStoreReadsWhatWasSaved() throws {
        let defaults = try testConfiguration().defaults
        ShortcutsStore(defaults: defaults).set(binding, for: .play)
        XCTAssertEqual(ShortcutsStore(defaults: defaults).map.binding(for: .play), binding)
    }

    func testResetAllRemovesTheKey() throws {
        let defaults = try testConfiguration().defaults
        let store = ShortcutsStore(defaults: defaults)
        store.set(binding, for: .play)
        store.set(binding, for: .stop)
        store.reset(.play)
        XCTAssertEqual(store.map.binding(for: .play), ShortcutAction.play.defaultBinding)
        XCTAssertNotNil(defaults.data(forKey: ShortcutsStore.defaultsKey))
        store.resetAll()
        XCTAssertEqual(store.map, .defaults)
        XCTAssertNil(defaults.data(forKey: ShortcutsStore.defaultsKey))
    }

    func testRefusesABareMenuBinding() throws {
        let defaults = try testConfiguration().defaults
        let store = ShortcutsStore(defaults: defaults)
        XCTAssertFalse(store.set(binding, for: .menuPlay))
        XCTAssertEqual(store.map.binding(for: .menuPlay), ShortcutAction.menuPlay.defaultBinding)
        XCTAssertNil(defaults.data(forKey: ShortcutsStore.defaultsKey))
    }

    func testModelUsesTheConfigurationDefaults() throws {
        let configuration = try testConfiguration()
        XCTAssertFalse(configuration.defaults === UserDefaults.standard)
        let standardBefore = UserDefaults.standard.data(forKey: ShortcutsStore.defaultsKey)
        let model = makeModel(configuration)
        model.shortcuts.set(binding, for: .play)
        XCTAssertEqual(
            ShortcutMap(data: configuration.defaults.data(forKey: ShortcutsStore.defaultsKey)).binding(for: .play), binding)
        XCTAssertEqual(UserDefaults.standard.data(forKey: ShortcutsStore.defaultsKey), standardBefore)
    }
}
