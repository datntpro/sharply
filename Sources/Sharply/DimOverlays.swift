import AppKit
import SharplyCore

/// Darkens screens with a see-through black window. The windows belong to this process, so the dimming
/// ends with it, even after a crash. Gamma tables are not touched.
@MainActor
final class DimOverlays {
    /// Above menus and the Dock, below the countdown panel.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)
    private var windows: [DisplayID: NSWindow] = [:]

    func show(_ levels: [DisplayID: Double]) {
        for (id, window) in windows where levels[id] == nil || Self.screen(id) == nil {
            window.close()
            windows[id] = nil
        }
        for (id, level) in levels {
            guard let screen = Self.screen(id) else { continue }
            let window = windows[id] ?? Self.makeWindow()
            windows[id] = window
            if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
            window.alphaValue = Dimming.clamp(level)
            window.orderFrontRegardless()
        }
    }

    private static func screen(_ id: DisplayID) -> NSScreen? { NSScreen.screens.first { $0.displayID == id } }

    static func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = level
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // Keeps screenshots at their normal brightness where macOS honors it.
        window.sharingType = .none
        window.animationBehavior = .none
        return window
    }
}
