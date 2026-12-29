import AppKit
import SharplyCore
import VirtualDisplayBridge

/// Read-only text report for `Sharply --info`. Leaves out serial numbers on purpose.
@MainActor
enum InfoReport {
    static func text(system: DisplaySystem) -> String {
        var lines = [
            tr("Màn ảo", "Virtual display") + ": "
                + (SHVirtualDisplay.unavailableReason() ?? tr("dùng được", "available")),
            tr("App xung đột", "Conflicting app") + ": " + (ConflictDetector.runningApp() ?? tr("không có", "none")),
        ]
        for display in system.displays() {
            lines.append("")
            lines.append(display.name + (display.isBuiltIn
                ? tr(" (tích hợp, Sharply không đụng tới)", " (built-in, never changed by Sharply)") : ""))
            if let mode = display.mode {
                lines.append("  " + tr("Đang chạy", "Now") + ": \(describe(mode))")
            }
            lines.append("  " + tr("Vị trí", "Position") + ": \(Int(display.bounds.minX)), \(Int(display.bounds.minY))")
            if let rate = measureRate(on: display.id) {
                lines.append("  " + tr("Nhịp đo được", "Measured") + ": "
                    + tr("\(Int(rate.rounded())) khung/giây", "\(Int(rate.rounded())) frames/s"))
            }
            if let source = display.mirrorSource {
                lines.append("  " + tr("Đang nhân bản màn số \(source)", "Mirrors display \(source)"))
            }
            guard !display.isBuiltIn else { continue }
            lines += controls(of: display.id)
            let modes = system.modes(of: display.id)
            guard let panel = ModeSelection.panelSize(in: modes) else { continue }
            let rates = ModeSelection.refreshRates(in: modes, panel: panel).map(ModeSelection.rateLabel)
            lines.append("  " + tr("Cỡ gốc", "Native") + ": \(panel.label), \(rates.joined(separator: ", "))")
            let sizes = ModeSelection.sliderSizes(for: panel).map(\.label)
            lines.append("  " + tr("Các nấc", "Size steps") + ": \(sizes.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    private static func describe(_ mode: DisplayMode) -> String {
        "\(mode.size.label), " + tr("khung", "frame") + " \(mode.pixels.label), \(ModeSelection.rateLabel(mode.refreshRate))"
    }

    /// Asks the monitor for its current values. Sends no command that changes anything.
    private static func controls(of id: DisplayID) -> [String] {
        guard let port = AppleSiliconDDC.port(for: id) else {
            return ["  DDC: " + tr("không có", "not available")]
        }
        let client = DDCClient(port: port)
        func text(_ control: UInt8) -> String {
            (try? client.value(of: control)).map { "\($0.current)/\($0.maximum)" } ?? tr("không hỗ trợ", "not supported")
        }
        var lines = [
            "  DDC " + tr("độ sáng", "brightness") + ": " + text(DDCControl.brightness),
            "  DDC " + tr("âm lượng", "volume") + ": " + text(DDCControl.volume),
        ]
        if let input = try? client.value(of: DDCControl.input) {
            lines.append("  DDC " + tr("cổng vào", "input") + ": " + MonitorInput.name(UInt8(input.current & 0xFF)))
        }
        let inputs = MonitorInput.list(inCapabilities: (try? client.capabilities()) ?? "").map(MonitorInput.name)
        if !inputs.isEmpty {
            lines.append("  DDC " + tr("các cổng", "inputs") + ": " + inputs.joined(separator: ", "))
        }
        return lines
    }

    private static func measureRate(on id: DisplayID) -> Double? {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == id }) else { return nil }
        let meter = FrameRateMeter()
        var result: Double?
        meter.onMeasure = { result = $0 }
        meter.start(on: screen)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 2.5))
        meter.stop()
        return result
    }
}
