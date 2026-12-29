import Foundation
import Observation
import SharplyCore

/// Runs the blocking monitor commands of one display in order, away from the main thread.
final class MonitorLink: Sendable {
    private let client: DDCClient
    private let queue = DispatchQueue(label: "sharply.ddc", qos: .userInitiated)

    init(client: DDCClient) { self.client = client }

    func value(of control: UInt8) async -> DDCValue? {
        await run { try? $0.value(of: control) }
    }

    func set(_ control: UInt8, to value: UInt16) async -> Bool {
        await run { (try? $0.set(control, to: value)) != nil }
    }

    func inputs() async -> [UInt8] {
        await run { MonitorInput.list(inCapabilities: (try? $0.capabilities()) ?? "") }
    }

    private func run<Result: Sendable>(_ body: @escaping @Sendable (DDCClient) -> Result) async -> Result {
        await withCheckedContinuation { continuation in
            queue.async { [client] in continuation.resume(returning: body(client)) }
        }
    }
}

/// Brightness, volume and input of the selected monitor. A control the monitor does not answer for is nil.
@MainActor
@Observable
final class MonitorControls {
    enum Status: Equatable { case unknown, reading, ready, unsupported }

    private(set) var status = Status.unknown
    /// 0 to 1.
    private(set) var brightness: Double?
    private(set) var volume: Double?
    private(set) var input: UInt8?
    private(set) var inputs: [UInt8] = []
    /// True if the monitor did not say which inputs it has, so `inputs` is a guess.
    private(set) var isInputListGuessed = false
    /// Waiting for the user to confirm, because the picture may disappear.
    private(set) var pendingInput: UInt8?
    private(set) var problem: String?

    @ObservationIgnored private let findLink: @MainActor (DisplayID) -> MonitorLink?
    @ObservationIgnored private var link: MonitorLink?
    @ObservationIgnored private var key: String?
    @ObservationIgnored private var maximums: [UInt8: UInt16] = [:]
    @ObservationIgnored private var knownInputs: [String: [UInt8]] = [:]
    @ObservationIgnored private var wanted: [UInt8: UInt16] = [:]
    @ObservationIgnored private(set) var reading: Task<Void, Never>?
    @ObservationIgnored private(set) var writing: Task<Void, Never>?

    init(findLink: @escaping @MainActor (DisplayID) -> MonitorLink?) { self.findLink = findLink }

    /// Reads the monitor's current values, for example each time the menu opens.
    func read(_ display: DisplayInfo?) {
        if display?.key != key {
            clear()
            key = display?.key
        }
        reading?.cancel()
        // A write in progress must not be overtaken by an older value.
        guard writing == nil else { return }
        guard let display, let link = findLink(display.id) else {
            clear()
            key = display?.key
            status = display == nil ? .unknown : .unsupported
            return
        }
        self.link = link
        if status != .ready { status = .reading }
        reading = Task { await read(link, key: display.key) }
    }

    private func read(_ link: MonitorLink, key: String) async {
        let brightness = await link.value(of: DDCControl.brightness)
        guard !Task.isCancelled else { return }
        let volume = await link.value(of: DDCControl.volume)
        guard !Task.isCancelled else { return }
        let input = await link.value(of: DDCControl.input)
        guard !Task.isCancelled else { return }
        // The list never changes and is slow to read, so once is enough.
        var inputs = knownInputs[key] ?? []
        if input != nil, inputs.isEmpty {
            inputs = await link.inputs()
            guard !Task.isCancelled else { return }
            knownInputs[key] = inputs
        }
        // The user may have moved a slider in the meantime; that value is newer.
        guard writing == nil else {
            if status == .reading { status = .ready }
            return
        }

        // A control that answered before stays visible through a single missed reply.
        if let value = fraction(brightness, DDCControl.brightness) { self.brightness = value }
        if let value = fraction(volume, DDCControl.volume) { self.volume = value }
        if let input {
            self.input = UInt8(input.current & 0xFF)
            isInputListGuessed = inputs.isEmpty
            self.inputs = inputs.isEmpty ? MonitorInput.common : inputs
        }
        let hasAny = self.brightness != nil || self.volume != nil || self.input != nil
        status = hasAny ? .ready : .unsupported
    }

    private func fraction(_ value: DDCValue?, _ control: UInt8) -> Double? {
        guard let value, value.maximum > 0 else { return nil }
        maximums[control] = value.maximum
        return min(1, Double(value.current) / Double(value.maximum))
    }

    func setBrightness(_ value: Double) {
        guard brightness != nil else { return }
        brightness = value
        write(value, to: DDCControl.brightness)
    }

    func setVolume(_ value: Double) {
        guard volume != nil else { return }
        volume = value
        write(value, to: DDCControl.volume)
    }

    func askForInput(_ code: UInt8) {
        guard inputs.contains(code), code != input else { return }
        pendingInput = code
    }

    func cancelInput() { pendingInput = nil }

    func confirmInput() {
        guard let code = pendingInput else { return }
        pendingInput = nil
        input = code
        send(UInt16(code), to: DDCControl.input)
    }

    private func write(_ value: Double, to control: UInt8) {
        guard let maximum = maximums[control], value.isFinite else { return }
        send(UInt16((min(max(value, 0), 1) * Double(maximum)).rounded()), to: control)
    }

    /// Dragging a slider asks for many values; only the latest one is worth sending.
    private func send(_ value: UInt16, to control: UInt8) {
        wanted[control] = value
        problem = nil
        guard writing == nil, let link else { return }
        writing = Task {
            var isFine = true
            while let (control, value) = wanted.first {
                wanted[control] = nil
                isFine = await link.set(control, to: value)
                // Another display was selected meanwhile. What is wanted now belongs to that one.
                guard self.link === link else { return }
            }
            writing = nil
            if !isFine {
                problem = tr("Màn hình không nhận lệnh. Hãy thử lại.", "The monitor did not accept the command. Try again.")
            }
        }
    }

    private func clear() {
        reading?.cancel()
        link = nil
        writing = nil
        wanted = [:]
        maximums = [:]
        brightness = nil
        volume = nil
        input = nil
        inputs = []
        isInputListGuessed = false
        pendingInput = nil
        problem = nil
        status = .unknown
    }
}
