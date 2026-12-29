@testable import Sharply
import SharplyCore
import XCTest

/// Remembering setups and bringing them back, on simulated displays.
@MainActor
final class ReapplyTests: XCTestCase {
    private let config = HiDPIConfig(PixelSize(2752, 1152), 180)
    private let other = HiDPIConfig(PixelSize(2580, 1080), 120)
    private let key = FakeDisplaySystem.ultrawideKey
    private var time: TimeInterval = 100
    private var news: [String] = []
    private var conflictingApp: String?

    private func makeModel(
        _ system: FakeDisplaySystem, _ store: SettingsStore, stable: Duration = .seconds(60),
        conflict: @escaping @MainActor () -> String? = { nil }
    ) -> AppModel {
        let timing = AppModel.Timing(
            settle: .milliseconds(10), retry: .milliseconds(10), stable: stable, rescue: .milliseconds(10),
            poll: .milliseconds(1), clock: { self.time })
        let model = AppModel(system: system, unavailableReason: nil, store: store, timing: timing, findConflict: conflict)
        model.onNews = { self.news.append($0) }
        return model
    }

    private func keptStore(_ config: HiDPIConfig? = nil) -> SettingsStore {
        let store = SettingsStore()
        let display = FakeDisplaySystem().displays()[1]
        store.updateProfile(of: display) { $0.keep(config ?? self.config) }
        return store
    }

    private func wait(_ what: String = "", _ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), what)
    }

    /// Long enough for anything that is going to happen by itself.
    private func quiet() async throws { try await Task.sleep(for: .milliseconds(150)) }

    // MARK: Remembering

    func testOnlyAKeptSetupIsRemembered() async throws {
        let store = SettingsStore()
        let model = makeModel(FakeDisplaySystem(), store)
        model.selectedSize = config.size
        model.selectedRate = config.refreshRate
        model.start()
        try await wait { model.isConfirming }
        XCTAssertNil(store.profile(key)?.kept)
        model.keep()
        XCTAssertEqual(store.profile(key)?.kept, config)
        XCTAssertEqual(store.profile(key)?.isOn, true)
        model.stop()
        try await wait { model.isIdle }
        XCTAssertEqual(store.profile(key)?.isOn, false)
        XCTAssertEqual(store.profile(key)?.kept, config)
    }

    func testTimeoutIsNotRemembered() async throws {
        let system = FakeDisplaySystem()
        let start = system.displays()
        let store = SettingsStore()
        let model = makeModel(system, store)
        model.start()
        try await wait { model.isConfirming }
        time += 15
        try await wait { model.isIdle }
        XCTAssertNil(store.profile(key)?.kept)
        XCTAssertEqual(system.displays(), start)
        XCTAssertEqual(news.count, 1)
    }

    func testNewSizeThatIsNotKeptGoesBackToTheKeptOne() async throws {
        let system = FakeDisplaySystem()
        let store = keptStore()
        let model = makeModel(system, store)
        model.launch()
        try await wait { model.state == .kept }
        model.selectedSize = other.size
        model.selectedRate = other.refreshRate
        model.start()
        try await wait { model.isConfirming }
        XCTAssertEqual(model.activeConfig, other)
        time += 15
        try await wait { model.state == .kept }
        XCTAssertEqual(model.activeConfig, config)
        XCTAssertEqual(system.spec?.size, config.size)
        XCTAssertEqual(store.profile(key)?.kept, config)
        XCTAssertNotNil(model.notice, "the reason must stay readable")
    }

    func testCancelledTrialGoesBackAndTurningOffDoesNot() async throws {
        let model = makeModel(FakeDisplaySystem(), keptStore())
        model.launch()
        try await wait { model.state == .kept }
        model.selectedSize = other.size
        model.start()
        try await wait { model.isConfirming }
        model.cancelTrial()
        try await wait { model.state == .kept }
        XCTAssertEqual(model.activeConfig, config)
        model.selectedSize = other.size
        model.start()
        try await wait { model.isConfirming }
        model.stop()
        try await wait { model.isIdle }
        try await quiet()
        XCTAssertTrue(model.isIdle)
    }

    // MARK: Launch

    func testLaunchBringsTheKeptSetupBackWithoutCountdown() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore())
        var asked = false
        model.onConfirmingChanged = { _ in asked = true }
        XCTAssertNil(system.spec, "nothing may happen before launch() decides")
        model.launch()
        try await wait { model.state == .kept }
        XCTAssertEqual(system.spec?.size, config.size)
        XCTAssertFalse(asked)
        XCTAssertEqual(model.selectedConfig, config)
    }

    func testLaunchLeavesDisplaysAloneWhenItShould() async throws {
        let off = keptStore()
        off.update { $0.displays[self.key]?.isOn = false }
        let disabled = keptStore()
        disabled.update { $0.reappliesAutomatically = false }
        let unconfirmed = keptStore()
        unconfirmed.update { $0.displays[self.key]?.trusted = [] }
        let cases: [(String, SettingsStore, (AppModel) -> Void)] = [
            ("nothing saved", SettingsStore(), { $0.launch() }),
            ("turned off", off, { $0.launch() }),
            ("feature disabled", disabled, { $0.launch() }),
            ("never kept", unconfirmed, { $0.launch() }),
            ("--safe", keptStore(), { $0.launch(skip: true) }),
            ("key held", keptStore(), { $0.launch(isSkipKeyHeld: { true }) }),
        ]
        for (name, store, launch) in cases {
            let system = FakeDisplaySystem()
            let model = makeModel(system, store)
            launch(model)
            try await quiet()
            model.refresh()
            try await quiet()
            XCTAssertTrue(model.isIdle, name)
            XCTAssertEqual(system.attempts, 0, name)
            XCTAssertEqual(system.changes, [], name)
        }
    }

    func testSkipKeyPressedDuringTheWaitCounts() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore())
        var isHeld = false
        model.launch(isSkipKeyHeld: { isHeld })
        isHeld = true
        try await quiet()
        XCTAssertEqual(system.attempts, 0)
        // Skipping also holds for later events, until the user turns HiDPI on.
        isHeld = false
        model.willSleep()
        model.didWake()
        try await quiet()
        XCTAssertEqual(system.attempts, 0)
        model.toggle()
        try await wait { model.state == .kept }
    }

    func testCrashDuringAutomaticSetupIsNotRepeated() async throws {
        let store = keptStore()
        let crashing = makeModel(FakeDisplaySystem(), store)
        crashing.launch()
        try await wait { crashing.state == .kept }
        XCTAssertEqual(store.settings.unfinishedDisplay, key, "marks the risky period")

        // The next process finds the mark.
        let system = FakeDisplaySystem()
        let model = makeModel(system, store)
        model.launch()
        try await quiet()
        XCTAssertEqual(system.attempts, 0)
        XCTAssertNotNil(model.notice)
        XCTAssertEqual(store.profile(key)?.isOn, false)
        XCTAssertNil(store.settings.unfinishedDisplay)
        await crashing.shutDown()
    }

    func testMarkStaysWhileOnAndGoesWithANormalEnd() async throws {
        // Automatic, chosen again after being kept before, and new.
        let starts: [(SettingsStore, (AppModel) -> Void)] = [
            (keptStore(), { $0.launch() }), (keptStore(), { $0.toggle() }), (SettingsStore(), { $0.start() }),
        ]
        for (index, (store, start)) in starts.enumerated() {
            let model = makeModel(FakeDisplaySystem(), store, stable: .milliseconds(1))
            start(model)
            try await wait { model.state == .kept || model.isConfirming }
            XCTAssertEqual(store.settings.unfinishedDisplay, key, "start \(index)")
            model.keep()
            try await quiet()
            XCTAssertEqual(store.settings.unfinishedDisplay, key, "still on, start \(index)")
            if index == 0 {
                await model.shutDown()
                XCTAssertEqual(store.profile(key)?.isOn, true, "quitting is not turning off")
            } else {
                model.stop()
                try await wait { model.isIdle }
            }
            XCTAssertNil(store.settings.unfinishedDisplay)
        }
    }

    func testCrashLongAfterKeepIsNotRepeated() async throws {
        let store = SettingsStore()
        let crashing = makeModel(FakeDisplaySystem(), store)
        crashing.start()
        try await wait { crashing.isConfirming }
        crashing.keep()
        let system = FakeDisplaySystem()
        let model = makeModel(system, store)
        model.launch()
        try await quiet()
        XCTAssertEqual(system.attempts, 0)
        XCTAssertNotNil(model.notice)
        await crashing.shutDown()
    }

    func testWaitsForAConflictingAppToQuit() async throws {
        let system = FakeDisplaySystem()
        conflictingApp = "BetterDisplay"
        let model = makeModel(system, keptStore(), conflict: { self.conflictingApp })
        model.launch()
        try await quiet()
        XCTAssertEqual(system.attempts, 0)
        conflictingApp = nil
        model.refresh()
        try await wait { model.state == .kept }
    }

    // MARK: Turned off from outside

    func testMirroringTurnedOffElsewhereStaysOff() async throws {
        let system = FakeDisplaySystem()
        let store = keptStore()
        let model = makeModel(system, store, stable: .milliseconds(1))
        model.launch()
        try await wait { model.state == .kept }
        time += 60
        system.mirror[FakeDisplaySystem.ultrawide] = nil
        model.refresh()
        try await wait { model.isIdle }
        try await quiet()
        XCTAssertEqual(system.attempts, 1)
        XCTAssertEqual(store.profile(key)?.isOn, false)
        XCTAssertNotNil(model.notice)

        // Not after sleeping or replugging either.
        model.willSleep()
        model.didWake()
        try await quiet()
        system.unplugUltrawide()
        model.refresh()
        system.plug(FakeDisplaySystem.ultrawide)
        model.refresh()
        try await quiet()
        XCTAssertEqual(system.attempts, 1)
        model.toggle()
        try await wait { model.state == .kept }
    }

    func testMirrorDroppedByOpeningTheLidOrSleepingComesBack() async throws {
        for byLid in [true, false] {
            let system = FakeDisplaySystem()
            if byLid { system.closeLid() }
            let model = makeModel(system, keptStore(), stable: .milliseconds(1))
            model.launch()
            try await wait { model.state == .kept }
            time += 60
            if byLid { system.openLid() } else { model.willSleep() }
            system.mirror[FakeDisplaySystem.ultrawide] = nil
            if byLid { model.refresh() } else { model.didWake() }
            try await wait("lid: \(byLid)") { system.attempts == 2 && model.state == .kept }
        }
    }

    func testReplugSeenOnlyAsAnEventComesBack() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore(), stable: .milliseconds(1))
        model.launch()
        try await wait { model.state == .kept }
        time += 60
        system.mirror[FakeDisplaySystem.ultrawide] = nil
        model.refresh()
        // The event arrives after the loss was noticed. Events of the virtual display say nothing.
        model.displayCameOrWent(FakeDisplaySystem.virtual, isArrival: false)
        model.displayCameOrWent(FakeDisplaySystem.ultrawide, isArrival: false)
        try await wait { system.attempts == 2 && model.state == .kept }
    }

    // MARK: Another display app starting later

    func testConflictWhileOnWarnsOutsideTheMenu() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore(), conflict: { self.conflictingApp })
        var warnings: [String?] = []
        model.onConflictWarning = { warnings.append($0) }
        model.launch()
        try await wait { model.state == .kept }
        XCTAssertEqual(warnings, [])
        conflictingApp = "BetterDisplay"
        model.refresh()
        model.refresh()
        XCTAssertEqual(warnings, ["BetterDisplay"], "once, not on every refresh")
        XCTAssertEqual(model.state, .kept, "Sharply only warns")
        model.dismissConflict()
        model.refresh()
        XCTAssertEqual(warnings, ["BetterDisplay", nil])

        // Starting again warns again, and turning HiDPI off ends the warning.
        conflictingApp = nil
        model.refresh()
        conflictingApp = "BetterDisplay"
        model.refresh()
        model.stop()
        try await wait { model.isIdle }
        XCTAssertEqual(warnings, ["BetterDisplay", nil, "BetterDisplay", nil])
    }

    // MARK: Shortcuts at a bad moment

    func testShortcutsExplainWhyNothingHappens() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore())
        model.toggleFavorite(other)
        model.start()
        XCTAssertTrue(model.isBusy)
        model.toggle()
        model.cycleFavorite(1)
        XCTAssertEqual(news.count, 2)
        try await wait { model.state == .kept }
        news = []
        system.virtualNeverLeaves = true
        model.stop()
        try await wait { model.state == .stuck }
        news = []
        model.toggle()
        model.cycleFavorite(1)
        XCTAssertEqual(news.count, 2)
        system.virtualNeverLeaves = false
        try await wait { model.isIdle }
    }

    // MARK: Failure

    func testAutomaticFailureRestoresReportsAndStops() async throws {
        let system = FakeDisplaySystem()
        let start = system.displays()
        system.refuseMirror = true
        let model = makeModel(system, keptStore())
        model.launch()
        try await wait { !self.news.isEmpty }
        try await quiet()
        XCTAssertEqual(system.attempts, ReapplyLimit.maximum)
        XCTAssertTrue(model.isIdle)
        XCTAssertEqual(system.displays(), start)
        XCTAssertNotNil(model.notice)

        // Later events do not start it again.
        for _ in 0..<3 {
            model.willSleep()
            model.didWake()
            try await quiet()
        }
        XCTAssertEqual(system.attempts, ReapplyLimit.maximum)

        // The user still can.
        system.refuseMirror = false
        model.toggle()
        try await wait { model.state == .kept }
    }

    func testDisplayThatDropsOutEachTimeDoesNotLoop() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore())
        model.launch()
        for _ in 0..<5 {
            for _ in 0..<60 where model.state != .kept { try await Task.sleep(for: .milliseconds(5)) }
            guard model.state == .kept else { break }
            system.unplugUltrawide()
            model.refresh()
            try await wait { model.isIdle }
            system.plug(FakeDisplaySystem.ultrawide)
            model.refresh()
        }
        XCTAssertTrue(model.isIdle)
        XCTAssertEqual(system.attempts, ReapplyLimit.maximum)
    }

    func testRestoreIsRetriedOnce() async throws {
        let system = FakeDisplaySystem()
        let start = system.displays()
        let model = makeModel(system, SettingsStore())
        model.start()
        try await wait { model.isConfirming }
        system.virtualNeverLeaves = true
        model.stop()
        try await wait { model.state == .stuck }
        system.virtualNeverLeaves = false
        try await wait { model.isIdle }
        XCTAssertEqual(system.displays(), start)
    }

    // MARK: Sleep and cables

    func testComesBackAfterSleepWithANewDisplayNumber() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore(), stable: .milliseconds(1))
        model.launch()
        try await wait { model.state == .kept }
        model.willSleep()
        system.unplugUltrawide()
        model.refresh()
        XCTAssertEqual(model.state, .kept, "displays that vanish during sleep mean nothing")
        system.plug(FakeDisplaySystem.ultrawideReplugged)
        model.didWake()
        try await wait { system.attempts == 2 && model.state == .kept }
        XCTAssertEqual(system.mirror[FakeDisplaySystem.ultrawideReplugged], FakeDisplaySystem.virtual)
    }

    func testSleepThatChangedNothingIsLeftAlone() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore())
        model.launch()
        try await wait { model.state == .kept }
        model.willSleep()
        model.didWake()
        try await quiet()
        XCTAssertEqual(model.state, .kept)
        XCTAssertEqual(system.attempts, 1)
    }

    func testMonitorThatWakesSlowlyIsPickedUpLater() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore(), stable: .milliseconds(1))
        model.launch()
        try await wait { model.state == .kept }
        model.willSleep()
        system.unplugUltrawide()
        model.didWake()
        try await wait { model.isIdle }
        system.plug(FakeDisplaySystem.ultrawide)
        model.refresh()
        try await wait { model.state == .kept }
        XCTAssertEqual(system.attempts, 2)
    }

    func testReplugging() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore(), stable: .milliseconds(1))
        model.launch()
        try await wait { model.state == .kept }
        system.unplugUltrawide()
        model.refresh()
        try await wait { model.isIdle }
        try await quiet()
        XCTAssertEqual(system.connected, [FakeDisplaySystem.laptop])
        XCTAssertEqual(system.attempts, 1)
        system.plug(FakeDisplaySystem.ultrawideReplugged)
        model.refresh()
        try await wait { model.state == .kept }
        XCTAssertEqual(system.spec?.size, config.size)
    }

    func testQuickReplugThatWasNeverSeenAsGone() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore(), stable: .milliseconds(1))
        model.launch()
        try await wait { model.state == .kept }
        system.unplugUltrawide()
        system.plug(FakeDisplaySystem.ultrawide)
        model.refresh()
        try await wait { system.attempts == 2 && model.state == .kept }
    }

    func testAnotherMonitorDoesNotGetTheSetup() async throws {
        let system = FakeDisplaySystem()
        system.unplugUltrawide()
        let model = makeModel(system, keptStore())
        model.launch()
        system.plug(FakeDisplaySystem.secondMonitor)
        model.refresh()
        try await quiet()
        XCTAssertEqual(system.attempts, 0)
        XCTAssertNil(model.profile)
    }

    func testOnlyOneDisplayStaysMarkedAsOn() async throws {
        let system = FakeDisplaySystem()
        let store = keptStore()
        let model = makeModel(system, store)
        model.launch()
        try await wait { model.state == .kept }
        system.plug(FakeDisplaySystem.secondMonitor)
        model.refresh()
        model.selectedID = FakeDisplaySystem.secondMonitor
        XCTAssertNil(model.runningConfig)
        model.start()
        try await wait { model.isConfirming }
        XCTAssertNil(system.mirror[FakeDisplaySystem.ultrawide])
        model.keep()
        XCTAssertEqual(store.profile(key)?.isOn, false)
        XCTAssertEqual(store.profile("display-5")?.isOn, true)
        XCTAssertEqual(store.profile("display-5")?.name, "Ultrawide")
    }

    // MARK: Favorites

    func testFavoritesAreSavedAndCycled() async throws {
        let system = FakeDisplaySystem()
        let store = keptStore()
        store.update { $0.displays[self.key]?.trusted.insert(self.other) }
        let model = makeModel(system, store)
        model.cycleFavorite(1)
        XCTAssertNotNil(model.notice, "says how to add one")
        XCTAssertEqual(system.attempts, 0)

        XCTAssertEqual(model.selectedConfig, config)
        model.toggleFavorite()
        XCTAssertTrue(model.isFavorite)
        model.toggleFavorite(other)
        XCTAssertEqual(model.favorites, [other, config])

        model.cycleFavorite(1)
        try await wait { model.state == .kept }
        XCTAssertEqual(model.activeConfig, other)
        model.cycleFavorite(1)
        try await wait { model.state == .kept && model.activeConfig == self.config }
        XCTAssertEqual(store.profile(key)?.kept, config)
        model.cycleFavorite(-1)
        try await wait { model.state == .kept && model.activeConfig == self.other }

        model.toggleFavorite(other)
        XCTAssertEqual(model.favorites, [config])
    }

    func testFavoriteNeverKeptBeforeStillCountsDown() async throws {
        let store = keptStore()
        let model = makeModel(FakeDisplaySystem(), store)
        model.toggleFavorite(other)
        model.use(other)
        try await wait { model.isConfirming }
        await model.shutDown()
        XCTAssertEqual(store.profile(key)?.kept, config)
    }

    func testFavoriteTheDisplayNoLongerOffers() {
        let system = FakeDisplaySystem()
        let model = makeModel(system, SettingsStore())
        model.use(HiDPIConfig(PixelSize(999, 555), 240))
        XCTAssertNotNil(model.notice)
        XCTAssertEqual(system.attempts, 0)
    }

    func testToggleTurnsOffAndBackOn() async throws {
        let model = makeModel(FakeDisplaySystem(), keptStore())
        model.toggle()
        try await wait { model.state == .kept }
        XCTAssertEqual(model.activeConfig, config)
        model.toggle()
        try await wait { model.isIdle }
        model.toggle()
        try await wait { model.state == .kept }
        await model.shutDown()
    }

    // MARK: Dimming

    func testDimmingFollowsThePictureAndHasAFloor() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system, keptStore())
        var shown: [DisplayID: Double] = [:]
        model.onDimChanged = { shown = $0 }
        model.dimLevel = 5
        XCTAssertEqual(model.dimLevel, Dimming.strongest)
        XCTAssertEqual(shown, [FakeDisplaySystem.ultrawide: Dimming.strongest])
        model.toggle()
        try await wait { model.state == .kept && shown[FakeDisplaySystem.virtual] != nil }
        XCTAssertEqual(shown.count, 1)
        await model.shutDown()
        XCTAssertEqual(Array(shown.keys), [FakeDisplaySystem.ultrawide])
        model.dimLevel = 0
        XCTAssertEqual(shown, [:])
    }

    func testDimmingIsRemembered() async throws {
        let store = keptStore()
        let first = makeModel(FakeDisplaySystem(), store)
        first.dimLevel = 0.3
        XCTAssertNil(store.profile(key)?.dimming, "waits for the slider to rest")
        first.dimLevel = 0.4
        first.saveDimming()
        XCTAssertEqual(store.profile(key)?.dimming, 0.4)
        XCTAssertEqual(store.profile(key)?.kept, config)

        let second = makeModel(FakeDisplaySystem(), store)
        var shown: [DisplayID: Double] = [:]
        second.onDimChanged = { shown = $0 }
        second.launch()
        XCTAssertEqual(second.dimLevel, 0.4)
        XCTAssertEqual(shown, [FakeDisplaySystem.ultrawide: 0.4])
        second.dimLevel = 0
        second.saveDimming()
        XCTAssertNil(store.profile(key)?.dimming)

        store.update { $0.displays[self.key]?.dimming = 0.5 }
        let safe = makeModel(FakeDisplaySystem(), store)
        safe.launch(skip: true)
        XCTAssertEqual(safe.dimLevel, 0)
    }

    // MARK: Two displays

    func testUnkeptTrialOnAnotherDisplayBringsTheFirstBack() async throws {
        let endings: [(AppModel) -> Void] = [{ $0.cancelTrial() }, { _ in self.time += 20 }]
        for end in endings {
            let system = FakeDisplaySystem()
            let store = keptStore()
            let model = makeModel(system, store)
            model.launch()
            try await wait { model.state == .kept }
            system.plug(FakeDisplaySystem.secondMonitor)
            model.refresh()
            model.selectedID = FakeDisplaySystem.secondMonitor
            model.start()
            try await wait { model.isConfirming }
            end(model)
            try await wait { model.state == .kept }
            XCTAssertEqual(model.activeKey, key)
            XCTAssertEqual(model.activeConfig, config)
            XCTAssertEqual(system.mirror, [FakeDisplaySystem.ultrawide: FakeDisplaySystem.virtual])
            XCTAssertEqual(store.profile(key)?.isOn, true)
            XCTAssertNil(store.profile("display-5")?.kept)
        }
    }
}
