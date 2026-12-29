import AppKit
import Carbon.HIToolbox
import Observation
import SharplyCore

/// Registers global shortcuts with the system. Tests use a stand-in.
@MainActor
protocol HotKeyRegistering: AnyObject {
    var onPress: ((UInt32) -> Void)? { get set }
    func register(_ shortcut: Shortcut, id: UInt32) -> Bool
    func unregisterAll()
}

/// Keeps the registered shortcuts equal to the saved ones and runs their actions.
@MainActor
@Observable
final class ShortcutCenter {
    /// Shortcuts macOS refused.
    private(set) var refused: Set<ShortcutAction> = []
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let registrar: HotKeyRegistering

    init(store: SettingsStore, registrar: HotKeyRegistering, perform: @escaping (ShortcutAction) -> Void) {
        self.store = store
        self.registrar = registrar
        registrar.onPress = { id in
            let actions = ShortcutAction.allCases
            if actions.indices.contains(Int(id)) { perform(actions[Int(id)]) }
        }
    }

    func activate() {
        registrar.unregisterAll()
        refused = Set(ShortcutAction.allCases.enumerated().compactMap { index, action in
            guard let shortcut = store.settings.shortcut(for: action) else { return nil }
            return registrar.register(shortcut, id: UInt32(index)) ? nil : action
        })
    }

    /// While recording, the old shortcuts must reach the recorder instead of firing.
    func pause() { registrar.unregisterAll() }

    func set(_ shortcut: Shortcut?, for action: ShortcutAction) throws(ShortcutProblem) {
        var problem: ShortcutProblem?
        store.update { settings in
            do throws(ShortcutProblem) { try settings.setShortcut(shortcut, for: action) } catch { problem = error }
        }
        activate()
        if let problem { throw problem }
    }
}

/// Carbon's hot keys: old, but still the only way that needs no accessibility permission.
@MainActor
final class CarbonHotKeys: HotKeyRegistering {
    var onPress: ((UInt32) -> Void)?
    private var keys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x5348_5250 // "SHRP"

    func register(_ shortcut: Shortcut, id: UInt32) -> Bool {
        installHandler()
        var key: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.modifiers.rawValue, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &key)
        guard status == noErr, let key else { return false }
        keys.append(key)
        return true
    }

    func unregisterAll() {
        keys.forEach { UnregisterEventHotKey($0) }
        keys = []
    }

    private func installHandler() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // This object lives as long as the app, so the unretained pointer stays valid.
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            guard let context, GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr
            else { return OSStatus(eventNotHandledErr) }
            let number = id.id
            let owner = Unmanaged<CarbonHotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { owner.onPress?(number) }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}

extension Shortcut {
    init(event: NSEvent) {
        var modifiers: Modifiers = []
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers, key: Self.name(of: event))
    }

    private static func name(of event: NSEvent) -> String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        return special[Int(event.keyCode)]
            ?? event.characters(byApplyingModifiers: [])?.uppercased()
            ?? "#\(event.keyCode)"
    }
}
