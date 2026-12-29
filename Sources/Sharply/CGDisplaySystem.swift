import AppKit
import CoreGraphics
import SharplyCore
import VirtualDisplayBridge

struct DisplayConfigurationError: LocalizedError {
    let step: String
    let code: CGError
    var errorDescription: String? { "macOS từ chối \(step) (mã lỗi \(code.rawValue))." }
}

/// The real display system. Reading is free of side effects; only `apply` and
/// `createVirtualDisplay` change anything, and both end with the process.
@MainActor
final class CGDisplaySystem: DisplaySystem {
    private var virtualDisplay: SHVirtualDisplay?
    /// System mode objects by value, so a mode that was current can be set again later.
    private var modeObjects: [DisplayMode: CGDisplayMode] = [:]
    /// A mirrored display has no NSScreen, so its name has to be remembered.
    private var names: [DisplayID: String] = [:]

    func displays() -> [DisplayInfo] {
        for screen in NSScreen.screens {
            if let id = screen.displayID { names[id] = screen.localizedName }
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { id in
            let source = CGDisplayMirrorsDisplay(id)
            return DisplayInfo(
                id: id,
                name: names[id] ?? "Màn hình \(id)",
                isBuiltIn: CGDisplayIsBuiltin(id) != 0,
                isInMirrorSet: CGDisplayIsInMirrorSet(id) != 0,
                mirrorSource: source == kCGNullDirectDisplay ? nil : source,
                bounds: CGDisplayBounds(id),
                sizeInMillimeters: CGDisplayScreenSize(id),
                mode: CGDisplayCopyDisplayMode(id).map(remember)
            )
        }
    }

    func modes(of display: DisplayID) -> [DisplayMode] {
        // Without this option macOS hides most 2x modes.
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? []
        return modes.map(remember)
    }

    func createVirtualDisplay(_ spec: VirtualDisplaySpec) throws -> DisplayID {
        virtualDisplay = nil
        let display = try SHVirtualDisplay(
            name: "Sharply HiDPI",
            width: UInt32(spec.size.width),
            height: UInt32(spec.size.height),
            refreshRate: spec.refreshRate,
            sizeInMillimeters: spec.sizeInMillimeters
        )
        virtualDisplay = display
        return display.displayID
    }

    func destroyVirtualDisplay() {
        virtualDisplay = nil
    }

    func apply(_ changes: [DisplayChange]) throws {
        var config: CGDisplayConfigRef?
        try check(CGBeginDisplayConfiguration(&config), "mở cấu hình màn hình")
        guard let config else { throw DisplayConfigurationError(step: "mở cấu hình màn hình", code: .failure) }
        do {
            for change in changes { try add(change, to: config) }
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
        // App-only: macOS drops the change by itself when this process ends, cleanly or not.
        try check(CGCompleteDisplayConfiguration(config, .forAppOnly), "áp dụng cấu hình màn hình")
    }

    private func add(_ change: DisplayChange, to config: CGDisplayConfigRef) throws {
        switch change {
        case .setMode(let id, let mode):
            try refuseBuiltIn(id)
            guard let object = modeObjects[mode] else {
                throw DisplayConfigurationError(step: "chọn chế độ màn hình", code: .illegalArgument)
            }
            try check(CGConfigureDisplayWithDisplayMode(config, id, object, nil), "đổi chế độ màn hình")
        case .mirror(let id, let source):
            try refuseBuiltIn(id)
            try check(CGConfigureDisplayMirrorOfDisplay(config, id, source), "nhân bản màn hình")
        case .stopMirroring(let id):
            try refuseBuiltIn(id)
            try check(CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay), "tắt nhân bản")
        case .move(let id, let x, let y):
            try check(CGConfigureDisplayOrigin(config, id, Int32(x), Int32(y)), "đặt lại vị trí màn hình")
        }
    }

    private func refuseBuiltIn(_ id: DisplayID) throws {
        if CGDisplayIsBuiltin(id) != 0 { throw MirrorError.builtInDisplay }
    }

    private func check(_ code: CGError, _ step: String) throws {
        if code != .success { throw DisplayConfigurationError(step: step, code: code) }
    }

    private func remember(_ mode: CGDisplayMode) -> DisplayMode {
        let nativeFlag: UInt32 = 0x0200_0000 // kDisplayModeNativeFlag in IOKit
        let value = DisplayMode(
            id: mode.ioDisplayModeID,
            size: PixelSize(mode.width, mode.height),
            pixels: PixelSize(mode.pixelWidth, mode.pixelHeight),
            refreshRate: mode.refreshRate,
            isNative: mode.ioFlags & nativeFlag != 0
        )
        modeObjects[value] = mode
        return value
    }
}

extension NSScreen {
    var displayID: DisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? DisplayID
    }
}
