import CoreGraphics
import Foundation

public enum ModeSelection {
    static let sizeSteps: [Double] = [1, 7.0 / 8, 4.0 / 5, 3.0 / 4]

    /// The panel's own pixel grid. Prefers what the display marks as native, otherwise the largest frame.
    public static func panelSize(in modes: [DisplayMode]) -> PixelSize? {
        let plain = modes.filter { !$0.isHiDPI }
        let native = plain.filter(\.isNative)
        return (native.isEmpty ? plain : native)
            .max { $0.pixels.width * $0.pixels.height < $1.pixels.width * $1.pixels.height }?
            .pixels
    }

    /// Sizes that keep the panel's shape. Sides are rounded down to a multiple of 4,
    /// which keeps the 2x frame friendly to the display pipeline.
    public static func sizes(for panel: PixelSize) -> [PixelSize] {
        sizeSteps.map { step in
            func side(_ value: Int) -> Int { Int((Double(value) * step).rounded(.down)) / 4 * 4 }
            return PixelSize(side(panel.width), side(panel.height))
        }
    }

    /// Every stop of the size slider, smallest first: the sizes above plus 5% steps down to half the panel.
    /// Very small desktops are left out because windows no longer fit on them.
    public static func sliderSizes(for panel: PixelSize) -> [PixelSize] {
        let steps = (10...20).map { step in
            PixelSize(panel.width * step / 20 / 4 * 4, panel.height * step / 20 / 4 * 4)
        }
        let shortest = min(720, panel.height * 3 / 4)
        return Set(steps + sizes(for: panel))
            .filter { $0.height >= shortest }
            .sorted { $0.width < $1.width }
    }

    /// A gentle first choice: about 80% of the panel, where text is clearly smoother.
    public static func startingSize(in sizes: [PixelSize]) -> PixelSize? {
        guard let largest = sizes.map(\.width).max() else { return nil }
        let wanted = Double(largest) * 0.8
        return sizes.min { abs(Double($0.width) - wanted) < abs(Double($1.width) - wanted) }
    }

    /// The fastest rate up to 60 Hz, or the slowest one if all are faster.
    public static func startingRate(in rates: [Double]) -> Double? {
        rates.filter { $0 <= 60.01 }.max() ?? rates.min()
    }

    /// More pixels per second than a 6K display at 60 Hz, or a frame wider than one.
    public static func isHeavy(_ config: HiDPIConfig) -> Bool {
        let frame = config.size.doubled
        return frame.width > 6016 || Double(frame.width * frame.height) * config.refreshRate > 6016 * 3384 * 60.5
    }

    /// Refresh rates the panel offers at its native size, fastest first.
    public static func refreshRates(in modes: [DisplayMode], panel: PixelSize) -> [Double] {
        let rates = modes
            .filter { !$0.isHiDPI && $0.pixels == panel && $0.refreshRate > 0 }
            .map { ($0.refreshRate * 100).rounded() / 100 }
        return Set(rates).sorted(by: >)
    }

    /// The panel's native 1x mode closest to the wanted refresh rate.
    public static func panelMode(in modes: [DisplayMode], panel: PixelSize, refreshRate: Double) -> DisplayMode? {
        closest(to: refreshRate, in: modes.filter { !$0.isHiDPI && $0.pixels == panel })
    }

    /// The exact 2x mode for `size`. A 1x mode of the same size is never accepted: it would not be sharper.
    public static func hiDPIMode(in modes: [DisplayMode], size: PixelSize, refreshRate: Double) -> DisplayMode? {
        closest(to: refreshRate, in: modes.filter { $0.size == size && $0.pixels == size.doubled })
    }

    /// Where the virtual display goes so it takes the place of the real one. A display left of or above
    /// the main one is anchored on its far edge, so a smaller size still touches its neighbour.
    public static func origin(replacing old: CGRect, with size: PixelSize) -> (x: Int, y: Int) {
        let x = old.maxX <= 0 ? old.maxX - CGFloat(size.width) : old.minX
        let y = old.maxY <= 0 ? old.maxY - CGFloat(size.height) : old.minY
        return (Int(x), Int(y))
    }

    public static func rateLabel(_ rate: Double) -> String {
        guard rate > 0 else { return tr("không rõ Hz", "unknown Hz") }
        return abs(rate - rate.rounded()) < 0.005 ? "\(Int(rate.rounded())) Hz" : String(format: "%.2f Hz", rate)
    }

    /// The rate of the picture, plus the monitor's own rate when macOS runs it at a different one.
    public static func rateReading(picture: Double, monitor: Double?) -> String {
        guard let monitor, abs(monitor - picture) >= 0.5 else { return rateLabel(picture) }
        return rateLabel(picture) + tr(" (màn quét \(rateLabel(monitor)))", " (monitor at \(rateLabel(monitor)))")
    }

    private static func closest(to rate: Double, in modes: [DisplayMode]) -> DisplayMode? {
        modes.min { abs($0.refreshRate - rate) < abs($1.refreshRate - rate) }
    }
}
