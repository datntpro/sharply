import CoreGraphics
import SharplyCore

/// Simulates a laptop screen (1) and an ultrawide (3). Touches no real display.
@MainActor
final class FakeDisplaySystem: DisplaySystem {
    struct Refused: Error {}

    static let laptop: DisplayID = 1
    static let ultrawide: DisplayID = 3
    /// The same monitor after macOS gave it a new number on replugging.
    static let ultrawideReplugged: DisplayID = 4
    static let secondMonitor: DisplayID = 5
    static let virtual: DisplayID = 9

    static let ultrawideKey = "ultrawide"

    static let laptopMode = DisplayMode(id: 1, size: PixelSize(1512, 982), pixels: PixelSize(3024, 1964), refreshRate: 120)
    static let panelModes: [DisplayMode] = [180, 120, 60].enumerated().flatMap { index, rate in
        [
            DisplayMode(id: Int32(10 + index), size: PixelSize(3440, 1440), pixels: PixelSize(3440, 1440), refreshRate: rate, isNative: true),
            DisplayMode(id: Int32(20 + index), size: PixelSize(1720, 720), pixels: PixelSize(3440, 1440), refreshRate: rate),
            DisplayMode(id: Int32(30 + index), size: PixelSize(1920, 1080), pixels: PixelSize(1920, 1080), refreshRate: rate),
        ]
    }

    // Knobs
    var offersHiDPI = true
    var refuseMirror = false
    var refuseEverything = false
    var refuseMoves = false
    var virtualRefuses = false
    var laptopShiftsOnMirror = false
    var virtualNeverLeaves = false

    // Observations
    private(set) var changes: [DisplayChange] = []
    private(set) var spec: VirtualDisplaySpec?
    /// How many times HiDPI was attempted.
    private(set) var attempts = 0

    var connected: Set<DisplayID> = [laptop, ultrawide]
    var origins: [DisplayID: CGPoint] = [laptop: .zero, ultrawide: CGPoint(x: 1512, y: 0)]
    var current: [DisplayID: DisplayMode] = [laptop: laptopMode, ultrawide: panelModes[0]]
    var mirror: [DisplayID: DisplayID] = [:]
    private var modeBeforeMirroring: [DisplayID: DisplayMode] = [:]

    /// Like macOS, always keeps one display at 0,0. A display that is alone can therefore be nowhere else.
    private func settleOrigins() {
        let shown = connected.filter { mirror[$0] == nil }.sorted()
        guard let first = shown.first, !shown.contains(where: { origins[$0] == .zero }) else { return }
        let shift = origins[first] ?? .zero
        for id in shown {
            let old = origins[id] ?? .zero
            origins[id] = CGPoint(x: old.x - shift.x, y: old.y - shift.y)
        }
    }

    func closeLid() { connected.remove(Self.laptop) }

    /// The laptop screen becomes the main one again and pushes what is there to the right.
    func openLid() {
        settleOrigins()
        connected.insert(Self.laptop)
        for id in connected where id != Self.laptop && mirror[id] == nil { origins[id] = CGPoint(x: 1512, y: 0) }
        origins[Self.laptop] = .zero
    }

    func displays() -> [DisplayInfo] {
        settleOrigins()
        return connected.sorted().map { id in
            let mode = current[id]
            let shape = mirror[id].flatMap { current[$0] } ?? mode
            return DisplayInfo(
                id: id, key: Self.key(id), name: id == Self.laptop ? "Laptop" : id == Self.virtual ? "Sharply HiDPI" : "Ultrawide",
                isBuiltIn: id == Self.laptop,
                isInMirrorSet: mirror[id] != nil || mirror.values.contains(id),
                mirrorSource: mirror[id],
                bounds: CGRect(
                    origin: origins[mirror[id] ?? id] ?? .zero,
                    size: CGSize(width: shape?.size.width ?? 0, height: shape?.size.height ?? 0)),
                sizeInMillimeters: CGSize(width: 809, height: 348), mode: mode)
        }
    }

    private static func key(_ id: DisplayID) -> String {
        id == ultrawide || id == ultrawideReplugged ? ultrawideKey : "display-\(id)"
    }

    func unplugUltrawide() {
        for id in [Self.ultrawide, Self.ultrawideReplugged] {
            connected.remove(id)
            current[id] = nil
            mirror[id] = nil
        }
    }

    func plug(_ id: DisplayID) {
        connected.insert(id)
        current[id] = Self.panelModes[0]
        origins[id] = CGPoint(x: 1512, y: 0)
    }

    func modes(of display: DisplayID) -> [DisplayMode] {
        switch display {
        case Self.laptop: return [Self.laptopMode]
        case Self.ultrawide, Self.ultrawideReplugged, Self.secondMonitor:
            return Self.panelModes + (mirror[display] == nil ? [] : mirroredModes)
        default:
            guard let spec else { return [] }
            let plain = DisplayMode(id: 1, size: spec.size, pixels: spec.size, refreshRate: spec.refreshRate)
            let sharp = DisplayMode(id: 2, size: spec.size, pixels: spec.size.doubled, refreshRate: spec.refreshRate)
            return offersHiDPI ? [plain, sharp] : [plain]
        }
    }

    /// Like macOS, a mirroring monitor also offers its source's frame, scaled down to the panel.
    var mirroredModes: [DisplayMode] {
        guard let spec else { return [] }
        return [180, 120, 60].enumerated().map { index, rate in
            DisplayMode(id: Int32(230 + index), size: spec.size, pixels: spec.size.doubled, refreshRate: rate)
        }
    }

    var colors: ColorPrimaries?
    func colors(of display: DisplayID) -> ColorPrimaries? { display == Self.ultrawide ? colors : nil }

    func createVirtualDisplay(_ spec: VirtualDisplaySpec) throws -> DisplayID {
        attempts += 1
        if virtualRefuses { throw Refused() }
        self.spec = spec
        connected.insert(Self.virtual)
        current[Self.virtual] = modes(of: Self.virtual)[0]
        return Self.virtual
    }

    func destroyVirtualDisplay() {
        if virtualNeverLeaves { return }
        for (id, source) in mirror where source == Self.virtual {
            origins[id] = origins[source]
            current[id] = modeBeforeMirroring[id]
        }
        connected.remove(Self.virtual)
        mirror = mirror.filter { $0.value != Self.virtual }
    }

    func apply(_ changes: [DisplayChange]) throws {
        settleOrigins()
        self.changes += changes
        if refuseEverything { throw Refused() }
        if refuseMoves, changes.contains(where: { if case .move = $0 { true } else { false } }) { throw Refused() }
        for change in changes {
            switch change {
            case .setMode(let id, let mode):
                // Like macOS, ignores rate changes on a monitor that is already mirroring.
                if mirror[id] == nil || !mode.isHiDPI { current[id] = mode }
            case .mirror(let id, let source):
                if refuseMirror { throw Refused() }
                mirror[id] = source
                modeBeforeMirroring[id] = current[id]
                current[id] = mirroredModes.first { $0.refreshRate == current[id]?.refreshRate } ?? current[id]
                if laptopShiftsOnMirror { origins[Self.laptop] = CGPoint(x: -900, y: 0) }
            case .stopMirroring(let id):
                // The display reappears where its picture was.
                if let source = mirror[id] { origins[id] = origins[source] }
                if mirror.removeValue(forKey: id) != nil { current[id] = modeBeforeMirroring[id] }
            case .move(let id, let x, let y): origins[id] = CGPoint(x: x, y: y)
            }
        }
    }
}
