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
        XCTAssertEqual(system.current[FakeDisplaySystem.ultrawide], FakeDisplaySystem.panelModes[0])
        try await session.disable()
        XCTAssertEqual(system.displays(), start)
    }

    func testRaisesThePanelRateIfMacOSLoweredIt() async throws {
        let (system, session) = make()
        system.rateAfterMirroring = 60
        try await session.enable(target: FakeDisplaySystem.ultrawide, size: size, refreshRate: 180)
        XCTAssertEqual(system.current[FakeDisplaySystem.ultrawide]?.refreshRate, 180)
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
}
