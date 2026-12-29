import AppKit
import SharplyCore
import SwiftUI

struct SettingsView: View {
    var model: AppModel
    var controls: MonitorControls
    var shortcuts: ShortcutCenter
    var loginItem: LoginItem
    /// Kept here so only one row records at a time.
    @State private var recording: ShortcutAction?

    private var store: SettingsStore { model.store }

    var body: some View {
        Form {
            Section(tr("Chung", "General")) {
                Toggle(tr("Mở Sharply khi đăng nhập", "Open Sharply at login"),
                       isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
                if let problem = loginItem.problem {
                    Text(problem).font(.callout).foregroundStyle(.red)
                }
                Toggle(isOn: Binding(
                    get: { store.settings.reappliesAutomatically },
                    set: { value in store.update { $0.reappliesAutomatically = value } })
                ) {
                    Text(tr("Tự bật lại HiDPI", "Turn HiDPI back on by itself"))
                    Text(tr(
                        "Sau khi mở app, ngủ dậy hoặc cắm lại màn. Chỉ dùng cấu hình bạn đã bấm Giữ. Giữ phím ⌥ Option khi mở app để bỏ qua.",
                        "After launch, sleep or reconnecting. Only uses setups you chose to keep. Hold ⌥ Option while opening Sharply to skip."))
                }
            }

            Section(tr("Phím tắt", "Shortcuts")) {
                ForEach(ShortcutAction.allCases, id: \.self) { action in
                    ShortcutRow(action: action, store: store, shortcuts: shortcuts, recording: $recording)
                }
            }

            Section(tr("Màn hình đã nhớ", "Remembered displays")) {
                let displays = store.settings.displays.sorted { $0.value.name < $1.value.name }
                if displays.isEmpty {
                    Text(tr("Chưa có. Bấm Giữ một cỡ để Sharply nhớ.", "None yet. Keep a size and Sharply remembers it."))
                        .foregroundStyle(.secondary)
                }
                ForEach(displays, id: \.key) { key, profile in
                    LabeledContent {
                        Button(tr("Quên", "Forget")) { model.forget(key) }
                            .disabled(key == model.activeKey)
                            .help(tr("Xoá cỡ đã giữ và cỡ yêu thích của màn này", "Removes this display's kept size and favorites"))
                    } label: {
                        Text(profile.name)
                        Text(summary(profile))
                    }
                }
            }

            if let display = model.selected, controls.status == .unsupported {
                Section(tr("Độ sáng, âm lượng, cổng vào", "Brightness, volume, input")) {
                    Text(tr(
                        "\(display.name) không trả lời lệnh điều khiển, nên các mục này được ẩn. Hãy thử bật DDC/CI trong menu của màn hình.",
                        "\(display.name) does not answer control commands, so these are hidden. Try turning on DDC/CI in the monitor's own menu."))
                }
            }

            Section(tr("Giới thiệu", "About")) {
                LabeledContent("Sharply", value: Self.version)
                Link(tr("Mã nguồn và hướng dẫn", "Source code and help"), destination: URL(string: "https://github.com/datntpro/sharply")!)
            }
        }
        .formStyle(.grouped)
        .tint(Style.accent)
        .frame(width: 500, height: 600)
        .onAppear { loginItem.refresh() }
    }

    private func summary(_ profile: DisplayProfile) -> String {
        let kept = profile.kept.map { tr("Đã giữ \($0.label)", "Kept \($0.label)") }
        let favorites = profile.favorites.isEmpty ? nil
            : tr("\(profile.favorites.count) cỡ yêu thích", "Favorites: \(profile.favorites.count)")
        return [kept, favorites].compactMap(\.self).joined(separator: ", ")
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }
}

private struct ShortcutRow: View {
    let action: ShortcutAction
    var store: SettingsStore
    var shortcuts: ShortcutCenter
    @Binding var recording: ShortcutAction?
    @State private var problem: String?

    private var isRecording: Bool { recording == action }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                let shortcut = store.settings.shortcut(for: action)
                Button(isRecording ? tr("Bấm phím…", "Press keys…") : shortcut?.label ?? tr("Chưa đặt", "Not set")) {
                    setRecording(!isRecording)
                }
                .background(KeyRecorder(isRecording: isRecording, onKeys: record) { setRecording(false) })
                if shortcut != nil {
                    Button { problem = nil; try? shortcuts.set(nil, for: action) } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(tr("Xoá phím tắt", "Remove shortcut"))
                }
            }
        } label: {
            Text(Self.name(action))
            if let problem {
                Text(problem).foregroundStyle(.red)
            } else if shortcuts.refused.contains(action) {
                Text(tr("macOS không nhận phím tắt này.", "macOS refused this shortcut.")).foregroundStyle(.red)
            }
        }
    }

    private func setRecording(_ value: Bool) {
        guard value != isRecording else { return }
        recording = value ? action : nil
        if value {
            problem = nil
            shortcuts.pause()
        } else {
            shortcuts.activate()
        }
    }

    private func record(_ shortcut: Shortcut) {
        do throws(ShortcutProblem) {
            try shortcuts.set(shortcut, for: action)
            problem = nil
        } catch {
            problem = switch error {
            case .needsModifier: tr("Cần có ⌘, ⌃ hoặc ⌥.", "Include ⌘, ⌃ or ⌥.")
            case .alreadyUsed(let other): tr("Đã dùng cho “\(Self.name(other))”.", "Already used for “\(Self.name(other))”.")
            }
        }
        setRecording(false)
    }

    static func name(_ action: ShortcutAction) -> String {
        switch action {
        case .toggle: tr("Bật hoặc tắt HiDPI", "Turn HiDPI on or off")
        case .nextFavorite: tr("Cỡ yêu thích kế tiếp", "Next favorite size")
        case .previousFavorite: tr("Cỡ yêu thích trước đó", "Previous favorite size")
        case .brighter: tr("Tăng độ sáng màn ngoài", "Monitor brightness up")
        case .darker: tr("Giảm độ sáng màn ngoài", "Monitor brightness down")
        case .louder: tr("Tăng âm lượng màn ngoài", "Monitor volume up")
        case .quieter: tr("Giảm âm lượng màn ngoài", "Monitor volume down")
        }
    }
}

/// Catches the next key press in its window while recording. Escape, a click elsewhere or
/// leaving the window cancels.
private struct KeyRecorder: NSViewRepresentable {
    let isRecording: Bool
    let onKeys: (Shortcut) -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> Recorder { Recorder() }

    func updateNSView(_ view: Recorder, context: Context) {
        view.onKeys = onKeys
        view.onCancel = onCancel
        view.isRecording = isRecording
    }

    static func dismantleNSView(_ view: Recorder, coordinator: ()) {
        let wasRecording = view.isRecording
        view.isRecording = false
        if wasRecording { view.onCancel?() }
    }

    final class Recorder: NSView {
        var onKeys: ((Shortcut) -> Void)?
        var onCancel: (() -> Void)?
        private var monitor: Any?

        var isRecording = false {
            didSet {
                guard isRecording != oldValue else { return }
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
                NotificationCenter.default.removeObserver(self)
                guard isRecording, let window else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self, event.window === self.window else { return event }
                    let isPlain = event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
                    if event.keyCode == 53, isPlain { onCancel?() } else { onKeys?(Shortcut(event: event)) }
                    return nil
                }
                NotificationCenter.default.addObserver(
                    self, selector: #selector(windowLeft), name: NSWindow.didResignKeyNotification, object: window)
            }
        }

        @objc private func windowLeft() { onCancel?() }
    }
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    func show(_ view: SettingsView) {
        view.loginItem.refresh()
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = tr("Cài đặt Sharply", "Sharply Settings")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
