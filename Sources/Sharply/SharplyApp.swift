import AppKit
import SharplyCore
import SwiftUI
import VirtualDisplayBridge

@main
enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--info") {
            print(InfoReport.text(system: CGDisplaySystem()))
        } else {
            SharplyApp.main()
        }
    }
}

struct SharplyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Sharply", systemImage: "textformat.size") {
            MenuView(model: delegate.model) { NSApp.terminate(nil) }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel(system: CGDisplaySystem(), unavailableReason: SHVirtualDisplay.unavailableReason())
    private let panels = ConfirmPanels()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.onConfirmingChanged = { [weak self] confirming in
            guard let self else { return }
            if confirming { panels.show(for: model) } else { panels.hide() }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(appsChanged), name: name, object: nil)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.isIdle { return .terminateNow }
        Task {
            await model.shutDown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func screensChanged() {
        model.refresh()
        if model.isConfirming { panels.show(for: model) }
    }

    @objc private func appsChanged() {
        model.refresh()
    }
}
