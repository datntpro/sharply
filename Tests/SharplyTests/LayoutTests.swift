@testable import Sharply
import SharplyCore
import SwiftUI
import XCTest

/// Lays every view out off screen, in both languages and both appearances.
/// Set SHARPLY_SNAPSHOTS to a folder to look at the results.
@MainActor
final class LayoutTests: XCTestCase {
    private final class SilentRegistrar: HotKeyRegistering {
        var onPress: ((UInt32) -> Void)?
        func register(_ shortcut: Shortcut, id: UInt32) -> Bool { true }
        func unregisterAll() {}
    }


    func testViewsLayOut() async throws {
        for language in [Language.vietnamese, .english] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                try await Language.$override.withValue(language) {
                    try await layOut("\(language)-\(appearance == .aqua ? "light" : "dark")", appearance)
                }
            }
        }
    }

    private func layOut(_ suffix: String, _ appearance: NSAppearance.Name) async throws {
        func snapshot(_ view: some View, _ name: String) throws {
            try self.snapshot(view, "\(name)-\(suffix)", appearance)
        }
        let monitor = MonitorControls { _ in MonitorLink(client: DDCClient(port: Monitor(), pause: { _ in })) }
        monitor.read(FakeDisplaySystem().displays()[1])
        await monitor.reading?.value
        XCTAssertNotNil(monitor.brightness)
        let silent = MonitorControls { _ in nil }

        let blocked = AppModel(system: FakeDisplaySystem(), unavailableReason: nil, findConflict: { "BetterDisplay" })
        try snapshot(MenuView(model: blocked, controls: silent, openSettings: {}, quit: {}), "menu-conflict")

        let empty = FakeDisplaySystem()
        empty.unplugUltrawide()
        let none = AppModel(system: empty, unavailableReason: nil, findConflict: { nil })
        try snapshot(MenuView(model: none, controls: silent, openSettings: {}, quit: {}), "menu-empty")

        let model = AppModel(system: FakeDisplaySystem(), unavailableReason: nil, findConflict: { nil })
        for size in [PixelSize(2580, 1080), PixelSize(2752, 1152), PixelSize(3440, 1440)] {
            model.toggleFavorite(HiDPIConfig(size, 180))
        }
        model.selectedSize = PixelSize(2752, 1152)
        model.selectedRate = 180
        try snapshot(MenuView(model: model, controls: silent, openSettings: {}, quit: {}), "menu-heavy")
        model.start()
        for _ in 0..<200 where !model.isConfirming { try await Task.sleep(for: .milliseconds(10)) }
        try snapshot(MenuView(model: model, controls: silent, openSettings: {}, quit: {}), "menu-confirming")
        try snapshot(ConflictView(model: model, app: "BetterDisplay"), "panel-conflict")
        try snapshot(ConfirmView(model: model), "panel-confirm")
        model.keep()
        try snapshot(MenuView(model: model, controls: monitor, openSettings: {}, quit: {}), "menu-on")
        monitor.askForInput(0x11)
        try snapshot(MenuView(model: model, controls: monitor, openSettings: {}, quit: {}), "menu-input")

        try snapshot(
            HStack { Image(nsImage: MenuIcon.off); Image(nsImage: MenuIcon.on) }.scaleEffect(4).frame(width: 220, height: 80),
            "menu-icon")
        try snapshot(NewsView(text: MirrorError.frameUnavailable(PixelSize(6880, 2880), 180).message), "panel-news")
        let shortcuts = ShortcutCenter(store: model.store, registrar: SilentRegistrar()) { _ in }
        try snapshot(
            SettingsView(model: model, controls: monitor, shortcuts: shortcuts, loginItem: LoginItem()), "settings")
        await model.shutDown()
    }

    /// Answers every question with "half of 100".
    private final class Monitor: DDCPort, @unchecked Sendable {
        private var control: UInt8 = 0
        func write(_ bytes: [UInt8]) -> Bool {
            control = bytes[1] == 0x01 ? bytes[2] : 0
            return true
        }

        func read(count: Int) -> [UInt8]? {
            guard control != 0 else { return nil }
            let bytes: [UInt8] = [0x6E, 0x88, 0x02, 0, control, 0, 0, 100, 0, control == 0x60 ? 0x0F : 50]
            return bytes + [bytes.reduce(0x50, ^)]
        }
    }

    private func snapshot(_ view: some View, _ name: String, _ appearance: NSAppearance.Name) throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = NSAppearance(named: appearance)
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.frame.height, 40, name)
        guard let folder = ProcessInfo.processInfo.environment["SHARPLY_SNAPSHOTS"] else { return }
        // Never ordered on screen; some controls only draw inside a window.
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}
