import CoreGraphics

public enum MirrorError: Error, Equatable {
    case displayGone
    case builtInDisplay
    case alreadyMirrored
    case noPanelMode
    case frameUnavailable(PixelSize, Double)
    case mirrorNotApplied
    case notRestored

    public var message: String {
        switch self {
        case .displayGone:
            tr("Không còn thấy màn hình đã chọn.", "The selected display is gone.")
        case .builtInDisplay:
            tr("Sharply không thay đổi màn hình tích hợp.", "Sharply does not change the built-in display.")
        case .alreadyMirrored:
            tr("Màn hình này đang nằm trong một nhóm nhân bản khác. Hãy tắt nhân bản trước.",
               "This display is already part of a mirror set. Turn mirroring off first.")
        case .noPanelMode:
            tr("Không đọc được chế độ gốc của màn hình.", "The display's native mode could not be read.")
        case .frameUnavailable(let frame, let rate):
            tr("macOS không cho khung \(frame.label) ở \(ModeSelection.rateLabel(rate)). Hãy thử cỡ nhỏ hơn hoặc tần số thấp hơn.",
               "macOS does not allow a \(frame.label) frame at \(ModeSelection.rateLabel(rate)). Try a smaller size or a lower rate.")
        case .mirrorNotApplied:
            tr("macOS không nhân bản được màn ảo sang màn thật.", "macOS could not mirror the virtual display to the monitor.")
        case .notRestored:
            tr("Chưa xác nhận được màn hình đã về như cũ. Sharply sẽ thử lại, nếu vẫn không được thì tự thoát để macOS trả lại.",
               "Sharply could not confirm that the display is back to normal. It will try again, then quit so macOS puts it back.")
        }
    }
}

/// Turns the HiDPI mirror on and off. Remembers the setup it found so it can put it back.
@MainActor
public final class MirrorSession {
    public private(set) var targetID: DisplayID?
    public private(set) var virtualID: DisplayID?

    private let system: DisplaySystem
    private let pause: () async -> Void
    private let attempts: Int
    private var before: [DisplayInfo] = []

    public init(
        system: DisplaySystem, attempts: Int = 50,
        pause: @escaping () async -> Void = { try? await Task.sleep(for: .milliseconds(100)) }
    ) {
        self.system = system
        self.attempts = attempts
        self.pause = pause
    }

    /// On error the caller must still call `disable()`, which undoes whatever was reached.
    public func enable(target id: DisplayID, size: PixelSize, refreshRate: Double) async throws {
        let found = system.displays()
        guard let target = found.first(where: { $0.id == id }) else { throw MirrorError.displayGone }
        guard !target.isBuiltIn else { throw MirrorError.builtInDisplay }
        guard !target.isInMirrorSet, target.mirrorSource == nil else { throw MirrorError.alreadyMirrored }
        let targetModes = system.modes(of: id)
        guard let targetMode = target.mode,
              let panel = ModeSelection.panelSize(in: targetModes),
              let panelMode = ModeSelection.panelMode(in: targetModes, panel: panel, refreshRate: refreshRate)
        else { throw MirrorError.noPanelMode }

        before = found
        targetID = id
        // Set the rate before mirroring, because macOS ignores scaled-mode requests afterwards. It usually
        // carries this rate over, but was seen going back to 180 Hz from 60. That is harmless: the monitor
        // then only refreshes more often than the picture changes.
        if !targetMode.looksLike(panelMode) {
            try? system.apply([.setMode(id, panelMode)])
            await wait { self.info(id)?.mode?.looksLike(panelMode) == true }
        }
        let virtual = try system.createVirtualDisplay(VirtualDisplaySpec(
            size: size, refreshRate: refreshRate, sizeInMillimeters: target.sizeInMillimeters,
            // Same colors as the monitor, or macOS would convert to the wrong ones.
            colors: system.colors(of: id) ?? .sRGB))
        virtualID = virtual

        var frameMode: DisplayMode?
        await wait {
            guard self.info(virtual) != nil else { return false }
            frameMode = ModeSelection.hiDPIMode(
                in: self.system.modes(of: virtual), size: size, refreshRate: refreshRate)
            return frameMode != nil
        }
        guard let frameMode else { throw MirrorError.frameUnavailable(size.doubled, refreshRate) }

        let origin = ModeSelection.origin(replacing: target.bounds, with: size)
        try system.apply([
            .setMode(virtual, frameMode),
            .mirror(id, of: virtual),
            .move(virtual, x: origin.x, y: origin.y),
        ])
        // macOS now gives the monitor a scaled mode with the same frame as the virtual display. Leave it alone:
        // with the plain 1x mode the picture looks right, but macOS places the pointer in a frame a quarter
        // of the size, so it vanishes outside the top left quarter.
        guard await wait({ self.isMirroring(frame: size) }) else { throw MirrorError.mirrorNotApplied }
    }

    public func disable() async throws {
        guard let id = targetID, let old = before.first(where: { $0.id == id }), let oldMode = old.mode else {
            return forget()
        }
        if info(id) != nil {
            // A failure here is not final: removing the virtual display also ends the mirror.
            try? system.apply([.stopMirroring(id), .setMode(id, oldMode)])
        }
        system.destroyVirtualDisplay()
        if let virtualID {
            guard await wait({ self.info(virtualID) == nil }) else { throw MirrorError.notRestored }
        }
        // Unplugged: nothing left to put back on it.
        guard info(id) != nil else { return forget() }

        if !(await wait { self.isRestored(old) && self.isArranged }) {
            // Separate steps, so a refused position cannot hold back what matters.
            let fixes = repairs(for: old, mode: oldMode)
            if !fixes.isEmpty { try? system.apply(fixes) }
            let moves = self.moves
            if !moves.isEmpty { try? system.apply(moves) }
            await wait { self.isRestored(old) && self.isArranged }
        }
        // A display in another place is a nuisance, not a broken picture, so it never counts as failure.
        guard isRestored(old) else { throw MirrorError.notRestored }
        forget()
    }

    /// False when the display was unplugged or something else changed the mirror.
    public var isIntact: Bool {
        guard let targetID, let virtualID else { return false }
        return info(targetID)?.mirrorSource == virtualID && info(virtualID) != nil
    }

    private func info(_ id: DisplayID) -> DisplayInfo? {
        system.displays().first { $0.id == id }
    }

    private func isMirroring(frame size: PixelSize) -> Bool {
        guard isIntact, let virtualID, let mode = info(virtualID)?.mode else { return false }
        return mode.size == size && mode.pixels == size.doubled
    }

    /// The picture is back: no mirror, and the mode the user had.
    private func isRestored(_ old: DisplayInfo) -> Bool {
        guard let now = info(old.id), let mode = now.mode, let oldMode = old.mode else { return false }
        return now.mirrorSource == nil && mode.looksLike(oldMode)
    }

    private var isArranged: Bool { moves.isEmpty }

    private func repairs(for old: DisplayInfo, mode: DisplayMode) -> [DisplayChange] {
        guard let now = info(old.id) else { return [] }
        var changes: [DisplayChange] = []
        if now.mirrorSource != nil { changes.append(.stopMirroring(old.id)) }
        if now.mode?.looksLike(mode) != true { changes.append(.setMode(old.id, mode)) }
        return changes
    }

    /// What it takes to put every display back in its old place. If a display came or went in the meantime,
    /// for example because the lid was closed, the old places no longer apply and macOS's own stay.
    private var moves: [DisplayChange] {
        let now = system.displays().filter { $0.id != virtualID }
        guard Set(now.map(\.id)) == Set(before.map(\.id)) else { return [] }
        return before.compactMap { was in
            guard now.first(where: { $0.id == was.id })?.bounds.origin != was.bounds.origin else { return nil }
            return .move(was.id, x: Int(was.bounds.minX), y: Int(was.bounds.minY))
        }
    }

    private func forget() {
        targetID = nil
        virtualID = nil
        before = []
    }

    @discardableResult
    private func wait(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<attempts {
            if condition() { return true }
            await pause()
        }
        return condition()
    }
}
