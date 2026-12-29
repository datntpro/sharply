import SharplyCore
import XCTest

final class TrialMachineTests: XCTestCase {
    private func confirming(at now: TimeInterval = 100) -> TrialMachine {
        var machine = TrialMachine()
        XCTAssertEqual(machine.handle(.start, now: now), .apply)
        XCTAssertNil(machine.handle(.applied, now: now))
        return machine
    }

    func testCountdownRestoresAfter15Seconds() {
        var machine = confirming()
        XCTAssertEqual(machine.secondsLeft(now: 100), 15)
        XCTAssertNil(machine.handle(.tick, now: 114.9))
        XCTAssertEqual(machine.secondsLeft(now: 114.9), 1)
        XCTAssertEqual(machine.handle(.tick, now: 115), .restore)
        XCTAssertNil(machine.handle(.tick, now: 116), "restore must run once")
        XCTAssertNil(machine.handle(.restored, now: 117))
        XCTAssertEqual(machine.state, .idle)
        XCTAssertNotNil(machine.message)
    }

    func testKeepStopsTheCountdown() {
        var machine = confirming()
        XCTAssertNil(machine.handle(.keep, now: 110))
        XCTAssertEqual(machine.state, .kept)
        XCTAssertNil(machine.handle(.tick, now: 500))
        XCTAssertEqual(machine.handle(.revert, now: 501), .restore)
    }

    func testKeepPressedTooLateStillRestores() {
        var machine = confirming()
        XCTAssertEqual(machine.handle(.keep, now: 115), .restore)
    }

    func testFailedApplyRestoresAndKeepsTheReason() {
        var machine = TrialMachine()
        _ = machine.handle(.start, now: 0)
        XCTAssertEqual(machine.handle(.applyFailed("lý do"), now: 1), .restore)
        _ = machine.handle(.restored, now: 2)
        XCTAssertEqual(machine.state, .idle)
        XCTAssertEqual(machine.message, "lý do")
    }

    func testLostDisplayRestores() {
        var machine = confirming()
        XCTAssertEqual(machine.handle(.displayLost, now: 101), .restore)
        machine = confirming()
        _ = machine.handle(.keep, now: 101)
        XCTAssertEqual(machine.handle(.displayLost, now: 200), .restore)
    }

    func testFailedRestoreCanBeRetried() {
        var machine = confirming()
        _ = machine.handle(.revert, now: 101)
        _ = machine.handle(.restoreFailed("kẹt"), now: 102)
        XCTAssertEqual(machine.state, .stuck)
        XCTAssertNil(machine.handle(.start, now: 103))
        XCTAssertEqual(machine.handle(.revert, now: 104), .restore)
    }

    func testStartIsIgnoredWhileBusy() {
        var machine = confirming()
        XCTAssertNil(machine.handle(.start, now: 101))
        XCTAssertNotNil(machine.secondsLeft(now: 101))
    }
}
