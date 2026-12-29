import AppKit
import SharplyCore
import VirtualDisplayBridge

/// Read-only text report for `Sharply --info`. Leaves out serial numbers on purpose.
@MainActor
enum InfoReport {
    static func text(system: DisplaySystem) -> String {
        var lines = ["Màn ảo: \(SHVirtualDisplay.unavailableReason() ?? "dùng được")"]
        lines.append("App xung đột: \(ConflictDetector.runningApp() ?? "không có")")
        for display in system.displays() {
            lines.append("")
            lines.append("\(display.name)\(display.isBuiltIn ? " (tích hợp, Sharply không đụng tới)" : "")")
            if let mode = display.mode {
                lines.append("  Đang chạy: \(mode.size.label), khung \(mode.pixels.label), \(ModeSelection.rateLabel(mode.refreshRate))")
            }
            if let rate = measureRate(on: display.id) {
                lines.append("  Nhịp đo được: \(Int(rate.rounded())) khung/giây")
            }
            if let source = display.mirrorSource { lines.append("  Đang nhân bản màn số \(source)") }
            guard !display.isBuiltIn else { continue }
            let modes = system.modes(of: display.id)
            guard let panel = ModeSelection.panelSize(in: modes) else { continue }
            let rates = ModeSelection.refreshRates(in: modes, panel: panel).map(ModeSelection.rateLabel)
            lines.append("  Cỡ gốc: \(panel.label), \(rates.joined(separator: ", "))")
            for size in ModeSelection.sizes(for: panel) {
                lines.append("  Cỡ thử: \(size.label), khung \(size.doubled.label)")
            }
        }
        return lines.joined(separator: "\n")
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
