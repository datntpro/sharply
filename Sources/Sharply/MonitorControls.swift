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
    enum Level {
        case brightness, volume

        /// What to tell the user after a shortcut.
        func report(_ value: Double?) -> String {
            let name = switch self {
            case .brightness: tr("Độ sáng", "Brightness")
            case .volume: tr("Âm lượng", "Volume")
            }
            guard let value else {
                return name + tr(": màn hình này không cho chỉnh từ máy.", ": this monitor cannot be adjusted from the Mac.")
            }
            return "\(name) \(Int((value * 100).rounded()))%"
        }
    }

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
        let inputBefore = self.input
        let brightness = await link.value(of: DDCControl.brightness)
        guard !Task.isCancelled else { return }
        // Shown at once, because the rest takes a while. The user may have moved a slider in the meantime;
        // that value is newer. A control that answered before stays visible through a single missed reply.
        if writing == nil || self.brightness == nil, let value = fraction(brightness, DDCControl.brightness) { self.brightness = value }
        let volume = await link.value(of: DDCControl.volume)
        guard !Task.isCancelled else { return }
        if writing == nil || self.volume == nil, let value = fraction(volume, DDCControl.volume) { self.volume = value }
        let input = await link.value(of: DDCControl.input)
        guard !Task.isCancelled else { return }
        // The list never changes and is slow to read, so once is enough.
        var inputs = knownInputs[key] ?? []
        if input != nil, inputs.isEmpty {
            inputs = await link.inputs()
            guard !Task.isCancelled else { return }
            knownInputs[key] = inputs
        }
        if let input {
            // Unless another input was chosen meanwhile.
            if self.input == inputBefore { self.input = UInt8(input.current & 0xFF) }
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

    /// Moves a level a little, for shortcuts. Returns the new level, or nil if the monitor has no such control.
    func step(_ level: Level, by change: Double, on display: DisplayInfo?) async -> Double? {
        if display == nil || display?.key != key || self[level] == nil {
            // Quick presses share one reading; starting another would cancel the first.
            if display?.key != key || status != .reading { read(display) }
            // The level is known long before the whole reading is done.
            while display?.key == key, status == .reading, self[level] == nil {
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        guard display?.key == key, let current = self[level] else { return nil }
        let new = min(max(current + change, 0), 1)
        switch level {
        case .brightness: setBrightness(new)
        case .volume: setVolume(new)
        }
        return new
    }

    private subscript(_ level: Level) -> Double? {
        switch level {
        case .brightness: brightness
        case .volume: volume
        }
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
