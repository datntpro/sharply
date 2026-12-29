@testable import Sharply
import SharplyCore
import SwiftUI
import VirtualDisplayBridge
import XCTest

@MainActor
final class AppTests: XCTestCase {
    private func makeModel(_ system: FakeDisplaySystem, conflict: String? = nil) -> AppModel {
        AppModel(system: system, unavailableReason: nil, findConflict: { conflict })
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition())
    }

    func testDefaultsAndLiveReading() {
        let model = makeModel(FakeDisplaySystem())
        XCTAssertEqual(model.externals.map(\.id), [FakeDisplaySystem.ultrawide])
        XCTAssertEqual(model.selectedSize, PixelSize(2752, 1152), "a moderate start, not the heaviest setup")
        XCTAssertEqual(model.selectedRate, 60)
        XCTAssertEqual(model.live.panel, FakeDisplaySystem.panelModes[0])
        XCTAssertTrue(model.canStart)
    }

    func testConflictBlocksStart() {
        let system = FakeDisplaySystem()
        let model = makeModel(system, conflict: "BetterDisplay")
        model.start()
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(system.spec)
    }

    func testStartKeepAndQuitRestores() async throws {
        let system = FakeDisplaySystem()
        let start = system.displays()
        let model = makeModel(system)
        model.selectedSize = PixelSize(3440, 1440)
        model.start()
        try await wait { model.isConfirming }
        XCTAssertEqual(model.live.content?.pixels, PixelSize(6880, 2880))
        model.keep()
        XCTAssertEqual(model.state, .kept)
        await model.shutDown()
        XCTAssertEqual(model.state, .idle)
        XCTAssertEqual(system.displays(), start)
    }

    func testQuitWhileApplyingRestores() async throws {
        let system = FakeDisplaySystem()
        let start = system.displays()
        let model = makeModel(system)
        model.start()
        await model.shutDown()
        XCTAssertEqual(model.state, .idle)
        XCTAssertEqual(system.displays(), start)
    }

    func testUnpluggingEndsTheTrial() async throws {
        let system = FakeDisplaySystem()
        let model = makeModel(system)
        model.start()
        try await wait { model.isConfirming }
        system.connected.remove(FakeDisplaySystem.ultrawide)
        model.refresh()
        try await wait { model.isIdle }
        XCTAssertEqual(system.connected, [FakeDisplaySystem.laptop])
        XCTAssertNotNil(model.machine.message)
    }

    func testWhichDisplayEventsAreCableEvents() {
        XCTAssertEqual(DisplayEvent.isArrival([.addFlag, .enabledFlag]), true)
        XCTAssertEqual(DisplayEvent.isArrival([.removeFlag, .unMirrorFlag]), false)
        XCTAssertNil(DisplayEvent.isArrival([.addFlag, .unMirrorFlag]))
        XCTAssertNil(DisplayEvent.isArrival([.movedFlag, .setModeFlag]))
    }

    func testConflictNames() {
        XCTAssertTrue(ConflictDetector.isConflicting(name: "BetterDisplay", bundleID: nil))
        XCTAssertTrue(ConflictDetector.isConflicting(name: nil, bundleID: "example.BetterDummy"))
        XCTAssertFalse(ConflictDetector.isConflicting(name: "Finder", bundleID: "com.apple.finder"))
    }

    /// Builds the private configuration objects only; no display is created.
    func testPrivateClassesArePresent() {
        XCTAssertNil(SHVirtualDisplay.unavailableReason())
    }
}
