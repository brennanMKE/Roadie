import Foundation
import Observation
import SkinKit

/// The user's shortcuts (#0278): `ShortcutMap` persisted in the configuration's defaults. Skinned windows, the menu bar
/// and the skinned menus all read `map`, so a change reaches them at once.
@MainActor
@Observable
final class ShortcutsStore {
    static let defaultsKey = "keyboardShortcuts"

    private(set) var map: ShortcutMap
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        map = ShortcutMap(data: defaults.data(forKey: Self.defaultsKey))
    }

    /// False and no change when the binding isn't valid for the row.
    @discardableResult
    func set(_ binding: ShortcutBinding, for action: ShortcutAction) -> Bool {
        guard map.set(binding, for: action) else { return false }
        save()
        return true
    }

    func reset(_ action: ShortcutAction) {
        map.reset(action)
        save()
    }

    func resetAll() {
        map.resetAll()
        save()
    }

    private func save() {
        if let data = map.encoded() {
            defaults.set(data, forKey: Self.defaultsKey)
        } else {
            defaults.removeObject(forKey: Self.defaultsKey)
        }
    }
}
