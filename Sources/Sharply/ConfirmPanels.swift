import AppKit
import SwiftUI

/// Lets a button react to the first click even though the panel is not the active window.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows the countdown on every screen, so it can be answered even if one of them is unreadable.
@MainActor
final class ConfirmPanels {
    private var panels: [NSPanel] = []

    func show(for model: AppModel) {
        hide()
        for screen in NSScreen.screens {
            let host = FirstClickHostingView(rootView: ConfirmView(model: model))
            let size = host.fittingSize
            let panel = NSPanel(
                contentRect: NSRect(
                    x: screen.visibleFrame.midX - size.width / 2,
                    y: screen.visibleFrame.midY - size.height / 2,
                    width: size.width, height: size.height),
                styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = host
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    func hide() {
        panels.forEach { $0.close() }
        panels = []
    }
}
