import AppKit
import SwiftUI

/// Lets a button react to the first click even though the panel is not the active window.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Small floating windows shown on every screen, so they can be read even if one screen is broken.
@MainActor
final class Panels {
    private var panels: [NSPanel] = []
    private var hiding: Task<Void, Never>?

    /// The countdown. Stays until `hide()`.
    func show(for model: AppModel) {
        present(atTop: false) { ConfirmView(model: model) }
    }

    /// The warning about another display app. Stays until `hide()`.
    func show(conflict app: String, for model: AppModel) {
        present(atTop: true) { ConflictView(model: model, app: app) }
    }

    /// A short message that goes away by itself.
    func show(news: String, for duration: Duration = .seconds(6)) {
        present(atTop: true) { NewsView(text: news) }
        hiding = Task { [weak self] in
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { self?.hide() }
        }
    }

    func hide() {
        hiding?.cancel()
        hiding = nil
        panels.forEach { $0.close() }
        panels = []
    }

    private func present<Content: View>(atTop: Bool, @ViewBuilder content: () -> Content) {
        hide()
        for screen in NSScreen.screens {
            let host = FirstClickHostingView(rootView: content())
            let size = host.fittingSize
            let area = screen.visibleFrame
            let panel = NSPanel(
                contentRect: NSRect(
                    x: area.midX - size.width / 2,
                    y: atTop ? area.maxY - size.height - 12 : area.midY - size.height / 2,
                    width: size.width, height: size.height),
                styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.level = .screenSaver // Above the dimming.
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                panel.standardWindowButton(button)?.isHidden = true
            }
            panel.contentView = host
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }
}
