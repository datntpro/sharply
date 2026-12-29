import SharplyCore
import XCTest

@MainActor
final class MirrorSessionTests: XCTestCase {
    private let size = PixelSize(2752, 1152)

    private func make() -> (FakeDisplaySystem, MirrorSession) {
        let system = FakeDisplaySystem()
        return (system, MirrorSession(system: system, attempts: 2, pause: {}))
    }

    private func assertFails(_ expected: MirrorError, _ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("expected \(expected)")
        } catch {
            XCTAssertEqual(error as? MirrorError, expected)
        }
    }

    func testEnableThenDisableReturnsToTheStart() async throws {
        let (system, session) = make()
        let start = system.displays()
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        XCTAssertTrue(session.isIntact)
        XCTAssertEqual(system.current[FakeDisplaySystem.virtual]?.pixels, size.doubled)
        XCTAssertEqual(system.current[FakeDisplaySystem.ultrawide]?.refreshRate, 180)
        XCTAssertEqual(system.origins[FakeDisplaySystem.virtual], CGPoint(x: 1512, y: 0))

        try await session.disable()
        XCTAssertEqual(system.displays(), start)
        XCTAssertNil(session.targetID)
    }

    func testRestoresTheModeTheUserHad() async throws {
        let (system, session) = make()
        system.current[FakeDisplaySystem.ultrawide] = FakeDisplaySystem.panelModes[4] // 1720x720 HiDPI, 120 Hz
        let start = system.displays()
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        try await session.disable()
        XCTAssertEqual(system.displays(), start)
    }

    /// With any other frame the pointer only shows in part of the picture.
    func testMonitorKeepsTheSameFrameAsTheVirtualDisplay() async throws {
        for rate in [180.0, 60] {
            for size in ModeSelection.sliderSizes(for: PixelSize(3440, 1440)) {
                let (system, session) = make()
                let start = system.displays()
                try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: rate)
                let monitor = try XCTUnwrap(system.current[FakeDisplaySystem.ultrawide])
                XCTAssertEqual(monitor.pixels, system.current[FakeDisplaySystem.virtual]?.pixels)
                XCTAssertEqual(monitor.size, size)
                XCTAssertEqual(monitor.refreshRate, rate)
                try await session.disable()
                XCTAssertEqual(system.displays(), start)
            }
        }
    }

    func testRefusesBuiltInMissingAndMirroredDisplays() async {
        let (system, session) = make()
        await assertFails(.builtInDisplay) {
            try await session.enable(target: FakeDisplaySystem.laptop, size: self.size, refreshRate: 60)
        }
        await assertFails(.displayGone) {
            try await session.enable(target: 77, size: self.size, refreshRate: 60)
        }
        system.mirror[FakeDisplaySystem.ultrawide] = FakeDisplaySystem.laptop
        await assertFails(.alreadyMirrored) {
            try await session.enable(target: FakeDisplaySystem.ultrawide, size: self.size, refreshRate: 60)
        }
        XCTAssertNil(system.spec)
        XCTAssertEqual(system.changes, [])
    }

    func testFailuresLeaveNothingBehind() async throws {
        let knobs: [(FakeDisplaySystem) -> Void] = [
            { $0.offersHiDPI = false }, { $0.refuseMirror = true },
            { $0.virtualRefuses = true }, { $0.refuseEverything = true },
        ]
        for knob in knobs {
            let (system, session) = make()
            let start = system.displays()
            knob(system)
            do {
                try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
                XCTFail("enable should fail")
            } catch {}
            try await session.disable()
            XCTAssertEqual(system.displays(), start)
        }
    }

    func testNeverSetsModeOrMirrorOnTheLaptopScreen() async throws {
        let (system, session) = make()
        system.laptopShiftsOnMirror = true
        let start = system.displays()
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        try await session.disable()
        // Its position was knocked off by the mirror, so that alone is put back.
        XCTAssertEqual(system.displays(), start)
        for change in system.changes {
            switch change {
            case .setMode(let id, _), .mirror(let id, _), .stopMirroring(let id):
                XCTAssertNotEqual(id, FakeDisplaySystem.laptop)
            case .move: break
            }
        }
    }

    func testUnpluggedDisplay() async throws {
        let (system, session) = make()
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        system.connected.remove(FakeDisplaySystem.ultrawide)
        XCTAssertFalse(session.isIntact)
        try await session.disable()
        XCTAssertEqual(system.connected, [FakeDisplaySystem.laptop])
    }

    func testReportsWhenRestoreCannotBeConfirmed() async throws {
        let (system, session) = make()
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        system.virtualNeverLeaves = true
        await assertFails(.notRestored) { try await session.disable() }
        system.virtualNeverLeaves = false
        try await session.disable()
        XCTAssertNil(session.targetID)
    }

    // MARK: Displays that come and go while HiDPI is on

    private func moves(_ system: FakeDisplaySystem, after count: Int) -> [DisplayChange] {
        system.changes.dropFirst(count).filter { if case .move = $0 { true } else { false } }
    }

    func testLidClosedWhileOn() async throws {
        let (system, session) = make()
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        let count = system.changes.count
        system.closeLid()
        try await session.disable()
        XCTAssertNil(session.targetID)
        XCTAssertEqual(system.displays().map(\.bounds.origin), [.zero])
        XCTAssertEqual(system.current[FakeDisplaySystem.ultrawide], FakeDisplaySystem.panelModes[0])
        XCTAssertEqual(moves(system, after: count), [])
    }

    func testTurnedOnWithLidClosedThenOpened() async throws {
        let (system, session) = make()
        system.closeLid()
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        let count = system.changes.count
        system.openLid()
        try await session.disable()
        XCTAssertNil(session.targetID)
        XCTAssertEqual(moves(system, after: count), [], "the new arrangement belongs to the user")
        XCTAssertEqual(system.displays().map(\.bounds.origin), [.zero, CGPoint(x: 1512, y: 0)])
    }

    func testAnotherMonitorAddedOrRemovedWhileOn() async throws {
        for wasThere in [false, true] {
            let (system, session) = make()
            if wasThere { system.plug(FakeDisplaySystem.secondMonitor) }
            try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
            let count = system.changes.count
            if wasThere {
                system.connected.remove(FakeDisplaySystem.secondMonitor)
            } else {
                system.plug(FakeDisplaySystem.secondMonitor)
            }
            system.origins[FakeDisplaySystem.virtual] = CGPoint(x: -2752, y: 0)
            try await session.disable()
            XCTAssertNil(session.targetID)
            XCTAssertEqual(moves(system, after: count), [])
        }
    }

    func testPositionThatCannotBePutBackIsNotAFailure() async throws {
        let (system, session) = make()
        system.laptopShiftsOnMirror = true
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        system.refuseMoves = true
        try await session.disable()
        XCTAssertNil(session.targetID)
        XCTAssertNil(system.mirror[FakeDisplaySystem.ultrawide])
    }
}
