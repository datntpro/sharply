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
        XCTAssertEqual(model.selectedSize, PixelSize(3440, 1440))
        XCTAssertEqual(model.selectedRate, 180)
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

    func testConflictNames() {
        XCTAssertTrue(ConflictDetector.isConflicting(name: "BetterDisplay", bundleID: nil))
        XCTAssertTrue(ConflictDetector.isConflicting(name: nil, bundleID: "example.BetterDummy"))
        XCTAssertFalse(ConflictDetector.isConflicting(name: "Finder", bundleID: "com.apple.finder"))
    }

    /// Builds the private configuration objects only; no display is created.
    func testPrivateClassesArePresent() {
        XCTAssertNil(SHVirtualDisplay.unavailableReason())
    }

    /// Lays the menu out off screen. Set SHARPLY_SNAPSHOTS to a folder to look at the result.
    func testMenuLaysOut() async throws {
        let model = makeModel(FakeDisplaySystem(), conflict: "BetterDisplay")
        try snapshot(MenuView(model: model) {}, "idle-conflict")
        let running = makeModel(FakeDisplaySystem())
        running.start()
        try await wait { running.isConfirming }
        try snapshot(MenuView(model: running) {}, "confirming")
        try snapshot(ConfirmView(model: running), "panel")
        await running.shutDown()
    }

    private func snapshot(_ view: some View, _ name: String) throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.frame.height, 80)
        guard let folder = ProcessInfo.processInfo.environment["SHARPLY_SNAPSHOTS"] else { return }
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}
