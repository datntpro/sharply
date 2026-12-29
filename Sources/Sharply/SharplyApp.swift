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
        MenuBarExtra {
            MenuView(model: delegate.model, controls: delegate.controls, openSettings: delegate.openSettings) {
                NSApp.terminate(nil)
            }
        } label: {
            Image(nsImage: delegate.model.state == .kept ? MenuIcon.on : MenuIcon.off)
                .accessibilityLabel("Sharply")
        }
        .menuBarExtraStyle(.window)
    }
}

enum DisplayEvent {
    /// True if a display was plugged in, false if one was unplugged, nil for any other change.
    /// Turning mirroring on or off also makes a display appear in the arrangement, which is not a cable event.
    static func isArrival(_ flags: CGDisplayChangeSummaryFlags) -> Bool? {
        if flags.contains(.removeFlag) { return false }
        guard flags.contains(.addFlag), flags.isDisjoint(with: [.mirrorFlag, .unMirrorFlag]) else { return nil }
        return true
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    let controls: MonitorControls
    private let shortcuts: ShortcutCenter
    private let loginItem = LoginItem()
    private let confirmPanels = Panels()
    private let newsPanels = Panels()
    private let levelPanels = Panels()
    private let conflictPanels = Panels()
    private let dimOverlays = DimOverlays()
    private let settingsWindow = SettingsWindow()

    override init() {
        let store = SettingsStore(defaults: .standard)
        let model = AppModel(
            system: CGDisplaySystem(), unavailableReason: SHVirtualDisplay.unavailableReason(), store: store)
        self.model = model
        controls = MonitorControls { id in
            AppleSiliconDDC.port(for: id).map { MonitorLink(client: DDCClient(port: $0)) }
        }
        let controls = controls
        let levelPanels = levelPanels
        shortcuts = ShortcutCenter(store: store, registrar: CarbonHotKeys()) { action in
            func step(_ level: MonitorControls.Level, _ direction: Double) {
                Task { @MainActor in
                    let value = await controls.step(level, by: direction / 16, on: model.selected)
                    levelPanels.show(news: level.report(value), for: .seconds(1.5))
                }
            }
            switch action {
            case .toggle: model.toggle()
            case .nextFavorite: model.cycleFavorite(1)
            case .previousFavorite: model.cycleFavorite(-1)
            case .brighter: step(.brightness, 1)
            case .darker: step(.brightness, -1)
            case .louder: step(.volume, 1)
            case .quieter: step(.volume, -1)
            }
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.onConfirmingChanged = { [weak self] confirming in
            guard let self else { return }
            if confirming { confirmPanels.show(for: model) } else { confirmPanels.hide() }
        }
        model.onNews = { [weak self] in self?.newsPanels.show(news: $0) }
        model.onConflictWarning = { [weak self] app in
            guard let self else { return }
            if let app { conflictPanels.show(conflict: app, for: model) } else { conflictPanels.hide() }
        }
        model.onDimChanged = { [weak self] in self?.dimOverlays.show($0) }
        model.onMenuOpened = { [weak self] in
            guard let self else { return }
            newsPanels.hide()
            controls.read(model.selected)
        }
        observeSystem()
        shortcuts.activate()
        model.launch(skip: CommandLine.arguments.contains("--safe")) {
            NSEvent.modifierFlags.contains(.option)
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

    func applicationWillTerminate(_ notification: Notification) { model.saveDimming() }

    func openSettings() {
        settingsWindow.show(SettingsView(
            model: model, controls: controls, shortcuts: shortcuts, loginItem: loginItem))
    }

    private func observeSystem() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let events: [(Notification.Name, Selector)] = [
            (NSWorkspace.didLaunchApplicationNotification, #selector(appsChanged)),
            (NSWorkspace.didTerminateApplicationNotification, #selector(appsChanged)),
            (NSWorkspace.willSleepNotification, #selector(willSleep)),
            (NSWorkspace.screensDidSleepNotification, #selector(willSleep)),
            (NSWorkspace.didWakeNotification, #selector(didWake)),
            (NSWorkspace.screensDidWakeNotification, #selector(didWake)),
        ]
        for (name, selector) in events {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: selector, name: name, object: nil)
        }
        // Lives as long as the app, so the unretained pointer stays valid.
        CGDisplayRegisterReconfigurationCallback({ id, flags, context in
            guard let isArrival = DisplayEvent.isArrival(flags), let context else { return }
            let address = UInt(bitPattern: context)
            DispatchQueue.main.async {
                guard let context = UnsafeRawPointer(bitPattern: address) else { return }
                Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().displayCameOrWent(id, isArrival: isArrival)
            }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    private func displayCameOrWent(_ id: DisplayID, isArrival: Bool) {
        // The lid also counts as a change, but the built-in display never gets HiDPI.
        model.displayCameOrWent(id, isArrival: isArrival && CGDisplayIsBuiltin(id) == 0)
    }

    @objc private func screensChanged() {
        model.refresh()
        if model.isConfirming { confirmPanels.show(for: model) }
        if let app = model.conflictWarning { conflictPanels.show(conflict: app, for: model) }
    }

    @objc private func appsChanged() { model.refresh() }
    @objc private func willSleep() { model.willSleep() }
    @objc private func didWake() { model.didWake() }
}
