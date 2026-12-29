@testable import Sharply
@testable import SharplyCore
import XCTest

/// A monitor that speaks DDC/CI, with the faults real ones have.
private final class FakeMonitor: DDCPort, @unchecked Sendable {
    private let lock = NSLock()
    private var reply: [UInt8] = []
    private var lastPacket: [UInt8] = []
    private var writes: [(control: UInt8, value: UInt16)] = []

    var values: [UInt8: (current: UInt16, maximum: UInt16)] = [
        0x10: (70, 100), 0x62: (25, 50), 0x60: (0x0F, 3),
    ]
    var text = "(prot(monitor)type(lcd)model(X)cmds(01 02 03)vcp(02 10 14(05 08 60) 60(0F 11 12) 62)mccs_ver(2.2))"
    var isDead = false
    var refusesWrites = false
    var damagedReplies = 0
    /// Answers "nothing to say" unless a request comes twice in a row, like the monitor this was built on.
    var needsRepeat = false

    var sets: [UInt16] { lock.withLock { writes.map(\.value) } }

    func write(_ bytes: [UInt8]) -> Bool {
        lock.withLock {
            guard !isDead else { return false }
            let isRepeat = bytes == lastPacket
            lastPacket = bytes
            if needsRepeat, !isRepeat {
                reply = [0x6E, 0x80, 0xBE]
                return true
            }
            guard bytes.dropLast().reduce(0x6E ^ 0x51, ^) == bytes.last else { return true }
            switch bytes[1] {
            case 0x01:
                let value = values[bytes[2]]
                let (current, maximum) = value ?? (0, 0)
                reply = seal([
                    0x02, value == nil ? 1 : 0, bytes[2], 0, UInt8(maximum >> 8), UInt8(maximum & 0xFF),
                    UInt8(current >> 8), UInt8(current & 0xFF),
                ])
            case 0x03:
                if refusesWrites { return false }
                let value = UInt16(bytes[3]) << 8 | UInt16(bytes[4])
                values[bytes[2]]?.current = value
                writes.append((bytes[2], value))
            case 0xF3:
                let offset = Int(bytes[2]) << 8 | Int(bytes[3])
                reply = seal([0xE3, bytes[2], bytes[3]] + Array(text.utf8.dropFirst(offset).prefix(32)))
            default: break
            }
            return true
        }
    }

    func read(count: Int) -> [UInt8]? {
        lock.withLock {
            guard !isDead else { return nil }
            var bytes = Array((reply + [UInt8](repeating: 0x34, count: count)).prefix(count))
            if damagedReplies > 0 {
                damagedReplies -= 1
                bytes[4] ^= 0xFF
            }
            return bytes
        }
    }

    private func seal(_ payload: [UInt8]) -> [UInt8] {
        let bytes = [0x6E, 0x80 | UInt8(payload.count)] + payload
        return bytes + [bytes.reduce(0x50, ^)]
    }
}

@MainActor
final class DDCTests: XCTestCase {
    private func client(_ monitor: FakeMonitor) -> DDCClient { DDCClient(port: monitor, pause: { _ in }) }

    private func makeControls(_ monitor: FakeMonitor?) -> MonitorControls {
        MonitorControls { _ in monitor.map { MonitorLink(client: self.client($0)) } }
    }

    private let display = FakeDisplaySystem().displays()[1]

    // MARK: Protocol

    func testKnownPackets() {
        XCTAssertEqual(DDCClient.packet([0x01, 0x10]), [0x82, 0x01, 0x10, 0xAC])
        XCTAssertEqual(DDCClient.packet([0x03, 0x10, 0x00, 0x32]), [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
    }

    func testReplyRecordedFromARealMonitor() throws {
        let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x62, 0x01, 0x00, 0x64, 0x00, 0x32, 0x81]
        XCTAssertEqual(try DDCClient.parseValue(reply, control: 0x62), DDCValue(current: 50, maximum: 100))
        XCTAssertNil(try DDCClient.parseValue(reply, control: 0x10), "an answer to another question")
        XCTAssertNil(try DDCClient.parseValue([0x6E, 0x80, 0xBE], control: 0x62))
        XCTAssertNil(try DDCClient.parseValue([], control: 0x62))
        XCTAssertNil(DDCClient.parseCapabilities([0x6E, 0xFF, 0xE3, 0, 0], offset: 0))
    }

    func testReadsAndWritesValues() throws {
        for needsRepeat in [false, true] {
            let monitor = FakeMonitor()
            monitor.needsRepeat = needsRepeat
            XCTAssertEqual(try client(monitor).value(of: 0x10), DDCValue(current: 70, maximum: 100))
            try client(monitor).set(0x10, to: 300)
            XCTAssertEqual(monitor.values[0x10]?.current, 300)
            XCTAssertEqual(try client(monitor).capabilities(), monitor.text)
        }
    }

    func testDamagedReplyIsAskedAgain() throws {
        let monitor = FakeMonitor()
        monitor.damagedReplies = 1
        XCTAssertEqual(try client(monitor).value(of: 0x10).current, 70)
        monitor.damagedReplies = 100
        XCTAssertThrowsError(try client(monitor).value(of: 0x10)) { XCTAssertEqual($0 as? DDCError, .noAnswer) }
    }

    func testMissingControl() {
        XCTAssertThrowsError(try client(FakeMonitor()).value(of: 0x99)) {
            XCTAssertEqual($0 as? DDCError, .unsupported)
        }
    }

    func testInputList() {
        XCTAssertEqual(MonitorInput.list(inCapabilities: FakeMonitor().text), [0x0F, 0x11, 0x12])
        XCTAssertEqual(MonitorInput.list(inCapabilities: "(vcp(10 60(0F1112)))"), [0x0F, 0x11, 0x12])
        XCTAssertEqual(MonitorInput.list(inCapabilities: "(vcp(10 60(0F 11"), [0x0F, 0x11].prefix(1) + [0x11])
        XCTAssertEqual(MonitorInput.list(inCapabilities: "(vcp(10 62))"), [])
        XCTAssertEqual(MonitorInput.list(inCapabilities: "nonsense )))((("), [])
    }

    // MARK: Controls

    func testShowsOnlyWhatTheMonitorHas() async {
        let monitor = FakeMonitor()
        monitor.values[0x62] = nil
        let controls = makeControls(monitor)
        controls.read(display)
        await controls.reading?.value
        XCTAssertEqual(controls.status, .ready)
        XCTAssertEqual(controls.brightness, 0.7)
        XCTAssertNil(controls.volume)
        XCTAssertEqual(controls.inputs, [0x0F, 0x11, 0x12])
        XCTAssertFalse(controls.isInputListGuessed)
        controls.setVolume(1)
        XCTAssertNil(controls.writing)
        XCTAssertEqual(monitor.sets, [], "reading must not change anything")
    }

    func testMonitorWithoutDDC() async {
        let dead = FakeMonitor()
        dead.isDead = true
        for monitor in [nil, dead] {
            let controls = makeControls(monitor)
            controls.read(display)
            await controls.reading?.value
            XCTAssertEqual(controls.status, .unsupported)
            XCTAssertNil(controls.brightness)
            XCTAssertNil(controls.input)
        }
    }

    func testDraggingEndsOnTheLastValue() async {
        let monitor = FakeMonitor()
        let controls = makeControls(monitor)
        controls.read(display)
        await controls.reading?.value
        for step in 0...50 { controls.setVolume(Double(step) / 50) }
        await controls.writing?.value
        XCTAssertEqual(monitor.values[0x62]?.current, 50, "scaled to the monitor's own maximum")
        XCTAssertLessThan(Set(monitor.sets).count, 10)
        XCTAssertNil(controls.problem)
    }

    func testFailedWriteIsReported() async {
        let monitor = FakeMonitor()
        monitor.refusesWrites = true
        let controls = makeControls(monitor)
        controls.read(display)
        await controls.reading?.value
        controls.setBrightness(0.2)
        await controls.writing?.value
        XCTAssertNotNil(controls.problem)
    }

    func testInputNeedsConfirmation() async {
        let monitor = FakeMonitor()
        let controls = makeControls(monitor)
        controls.read(display)
        await controls.reading?.value
        controls.askForInput(0x0F)
        XCTAssertNil(controls.pendingInput, "already on this input")
        controls.askForInput(0x11)
        XCTAssertEqual(controls.pendingInput, 0x11)
        XCTAssertEqual(monitor.sets, [])
        controls.cancelInput()
        controls.confirmInput()
        XCTAssertNil(controls.writing)
        XCTAssertEqual(monitor.sets, [])
        controls.askForInput(0x11)
        controls.confirmInput()
        await controls.writing?.value
        XCTAssertEqual(monitor.values[0x60]?.current, 0x11)
    }

    func testChangingDisplayForgetsTheOldOne() async {
        let controls = makeControls(FakeMonitor())
        controls.read(display)
        await controls.reading?.value
        controls.askForInput(0x11)
        controls.read(nil)
        XCTAssertNil(controls.brightness)
        XCTAssertNil(controls.pendingInput)
        XCTAssertEqual(controls.status, .unknown)
    }

    func testSteppingWithoutOpeningTheMenu() async {
        let monitor = FakeMonitor()
        let controls = makeControls(monitor)
        let display = display
        let presses = (0..<2).map { _ in Task { @MainActor in await controls.step(.brightness, by: 0.1, on: display) } }
        var results: [Double] = []
        for press in presses { if let value = await press.value { results.append(value) } }
        XCTAssertEqual(results.count, 2, "quick presses share one reading")
        XCTAssertEqual(results.max() ?? 0, 0.9, accuracy: 0.001)
        await controls.writing?.value
        XCTAssertEqual(monitor.values[0x10]?.current, 90)
        let top = await controls.step(.brightness, by: 0.5, on: display)
        XCTAssertEqual(top, 1)
        await controls.writing?.value
    }

    func testSteppingWhatTheMonitorLacks() async {
        let monitor = FakeMonitor()
        monitor.values[0x62] = nil
        let volume = await makeControls(monitor).step(.volume, by: 0.1, on: display)
        XCTAssertNil(volume)
        let silent = await makeControls(nil).step(.brightness, by: 0.1, on: display)
        XCTAssertNil(silent)
        let nothing = await makeControls(monitor).step(.brightness, by: 0.1, on: nil)
        XCTAssertNil(nothing)
    }
}
