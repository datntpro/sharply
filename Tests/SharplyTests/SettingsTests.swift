@testable import Sharply
import AppKit
import SharplyCore
import XCTest

@MainActor
final class SettingsTests: XCTestCase {
    private let config = HiDPIConfig(PixelSize(2752, 1152), 180)

    func testSettingsSurviveARestart() {
        var disk: Data?
        let first = SettingsStore(load: { disk }, save: { disk = $0 })
        first.updateProfile(of: FakeDisplaySystem().displays()[1]) {
            $0.keep(self.config)
            _ = $0.toggleFavorite(self.config)
        }
        first.update {
            $0.reappliesAutomatically = false
            try? $0.setShortcut(nil, for: .toggle)
        }
        let second = SettingsStore(load: { disk }, save: { _ in })
        XCTAssertEqual(second.settings, first.settings)
        XCTAssertEqual(second.profile(FakeDisplaySystem.ultrawideKey)?.favorites, [config])
        XCTAssertNil(second.settings.shortcut(for: .toggle))
        XCTAssertNotNil(second.settings.shortcut(for: .nextFavorite))
    }

    func testDamagedOrOlderSettingsStillLoad() {
        XCTAssertEqual(SettingsStore(load: { Data("junk".utf8) }).settings, AppSettings())
        XCTAssertEqual(SettingsStore(load: { Data("{}".utf8) }).settings, AppSettings())
    }

    func testOneDamagedProfileDoesNotTakeTheRestWithIt() throws {
        let json = """
        {"reappliesAutomatically": false,
         "shortcuts": {"toggle": {"keyCode": 2, "modifiers": 256, "key": "D"}, "nextFavorite": 5},
         "displays": {
          "good": {"name": "Good", "isOn": true, "kept": {"width": 2752, "height": 1152, "refreshRate": 180},
                   "trusted": [{"width": 2752, "height": 1152, "refreshRate": 180}], "favorites": []},
          "partial": {"name": "Partial", "favorites": [{"width": 2752, "height": 1152, "refreshRate": 180}, {"width": "x"}]},
          "broken": 7}}
        """
        let store = SettingsStore(load: { Data(json.utf8) })
        XCTAssertFalse(store.settings.reappliesAutomatically)
        XCTAssertEqual(store.settings.shortcut(for: .toggle)?.keyCode, 2)
        XCTAssertEqual(store.settings.shortcut(for: .nextFavorite), Shortcut.defaults["nextFavorite"])
        XCTAssertEqual(store.profile("good")?.kept, config)
        XCTAssertEqual(store.profile("good")?.isOn, true)
        XCTAssertEqual(store.profile("partial")?.favorites, [config])
        XCTAssertEqual(store.profile("partial")?.isOn, false)
        XCTAssertNil(store.profile("broken"))
    }

    func testDamagedDataIsBackedUpBeforeItIsOverwritten() {
        let damaged = Data(#"{"displays": {"a": 1}}"#.utf8)
        for (data, isDamaged) in [(damaged, true), (Data("junk".utf8), true), (Data(#"{"displays": {"a": {}}}"#.utf8), false)] {
            var disk = data
            var backup: Data?
            let store = SettingsStore(load: { disk }, save: { disk = $0 }, backUp: { backup = $0 })
            store.update { $0.reappliesAutomatically = false }
            XCTAssertNotEqual(disk, data)
            XCTAssertEqual(backup, isDamaged ? data : nil)
        }
    }

    func testFavoriteOrderAndLimit() {
        var profile = DisplayProfile(name: "x")
        XCTAssertNil(profile.favorite(after: nil, step: 1))
        for width in stride(from: 8, through: 1, by: -1) {
            XCTAssertTrue(profile.toggleFavorite(HiDPIConfig(PixelSize(width * 100, 100), 60)))
        }
        XCTAssertFalse(profile.toggleFavorite(config))
        XCTAssertEqual(profile.favorites.map(\.width), [100, 200, 300, 400, 500, 600, 700, 800])
        XCTAssertEqual(profile.favorite(after: profile.favorites[7], step: 1), profile.favorites[0])
        XCTAssertEqual(profile.favorite(after: profile.favorites[0], step: -1), profile.favorites[7])
        XCTAssertEqual(profile.favorite(after: config, step: 1), profile.favorites[0])
        XCTAssertEqual(profile.favorite(after: nil, step: -1), profile.favorites[7])
    }

    func testDimmingFloor() {
        XCTAssertEqual(Dimming.clamp(1), 0.8)
        XCTAssertEqual(Dimming.clamp(-1), 0)
        XCTAssertEqual(Dimming.clamp(.nan), 0)
        XCTAssertEqual(Dimming.clamp(.infinity), 0)
        XCTAssertEqual(Dimming.clamp(0.5), 0.5)
        // Never shown here: only checks that it cannot get in the way of the mouse.
        let window = DimOverlays.makeWindow()
        XCTAssertTrue(window.ignoresMouseEvents)
        XCTAssertFalse(window.isVisible)
        XCTAssertLessThan(window.level.rawValue, NSWindow.Level.screenSaver.rawValue)
    }

    func testLanguage() {
        XCTAssertEqual(Language.pick(from: ["vi-VN", "en-US"]), .vietnamese)
        XCTAssertEqual(Language.pick(from: ["en-GB", "vi-VN"]), .english)
        XCTAssertEqual(Language.pick(from: ["fr-FR"]), .english)
    }

    // MARK: Shortcuts

    private final class FakeRegistrar: HotKeyRegistering {
        var onPress: ((UInt32) -> Void)?
        var registered: [UInt32: Shortcut] = [:]
        var refusedKeyCode: UInt32?

        func register(_ shortcut: Shortcut, id: UInt32) -> Bool {
            guard shortcut.keyCode != refusedKeyCode else { return false }
            registered[id] = shortcut
            return true
        }

        func unregisterAll() { registered = [:] }
    }

    func testShortcutsRunTheirAction() throws {
        let registrar = FakeRegistrar()
        var performed: [ShortcutAction] = []
        let center = ShortcutCenter(store: SettingsStore(), registrar: registrar) { performed.append($0) }
        center.activate()
        XCTAssertEqual(registrar.registered.count, 3)
        for id in registrar.registered.keys.sorted() { registrar.onPress?(id) }
        registrar.onPress?(99)
        XCTAssertEqual(performed, [.toggle, .nextFavorite, .previousFavorite], "the others start without keys")
        center.pause()
        XCTAssertEqual(registrar.registered, [:])
    }

    func testChangingShortcuts() throws {
        let registrar = FakeRegistrar()
        let store = SettingsStore()
        let center = ShortcutCenter(store: store, registrar: registrar) { _ in }
        let new = Shortcut(keyCode: 2, modifiers: [.command, .shift], key: "D")
        XCTAssertEqual(new.label, "⇧⌘D")
        try center.set(new, for: .toggle)
        XCTAssertEqual(registrar.registered[0], new)

        XCTAssertThrowsError(try center.set(new, for: .nextFavorite)) {
            XCTAssertEqual($0 as? ShortcutProblem, .alreadyUsed(.toggle))
        }
        XCTAssertThrowsError(try center.set(Shortcut(keyCode: 2, modifiers: .shift, key: "D"), for: .toggle)) {
            XCTAssertEqual($0 as? ShortcutProblem, .needsModifier)
        }
        XCTAssertEqual(store.settings.shortcut(for: .toggle), new)
        XCTAssertEqual(registrar.registered.count, 3, "a refused change keeps the old shortcuts working")

        try center.set(nil, for: .toggle)
        XCTAssertNil(registrar.registered[0])
        registrar.refusedKeyCode = 30
        center.activate()
        XCTAssertEqual(center.refused, [.nextFavorite])
    }
}
