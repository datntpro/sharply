import Foundation

public enum ShortcutAction: String, CaseIterable, Sendable {
    case toggle, nextFavorite, previousFavorite
    // Not set until the user picks keys, so they never clash with another app's.
    case brighter, darker, louder, quieter
}

/// A global keyboard shortcut.
public struct Shortcut: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        // Same bits as Carbon's modifier masks.
        public static let command = Modifiers(rawValue: 0x0100)
        public static let shift = Modifiers(rawValue: 0x0200)
        public static let option = Modifiers(rawValue: 0x0800)
        public static let control = Modifiers(rawValue: 0x1000)
    }

    public let keyCode: UInt32
    public let modifiers: Modifiers
    /// What the key says on the keyboard it was recorded with.
    public let key: String

    public init(keyCode: UInt32, modifiers: Modifiers, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    public var label: String {
        let marks: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return marks.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }

    /// Without one of these the shortcut would swallow ordinary typing in every app.
    public var isAllowed: Bool { !modifiers.isDisjoint(with: [.command, .control, .option]) }

    public func isSameKeys(as other: Shortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    public static let defaults: [String: Shortcut] = {
        let all: Modifiers = [.control, .option, .command]
        return [
            ShortcutAction.toggle.rawValue: Shortcut(keyCode: 4, modifiers: all, key: "H"),
            ShortcutAction.nextFavorite.rawValue: Shortcut(keyCode: 30, modifiers: all, key: "]"),
            ShortcutAction.previousFavorite.rawValue: Shortcut(keyCode: 33, modifiers: all, key: "["),
        ]
    }()
}

public enum ShortcutProblem: Error, Equatable {
    case needsModifier
    case alreadyUsed(ShortcutAction)
}

extension AppSettings {
    public func shortcut(for action: ShortcutAction) -> Shortcut? { shortcuts[action.rawValue] }

    /// Passing nil removes the shortcut.
    public mutating func setShortcut(_ shortcut: Shortcut?, for action: ShortcutAction) throws(ShortcutProblem) {
        if let shortcut {
            guard shortcut.isAllowed else { throw .needsModifier }
            for other in ShortcutAction.allCases where other != action {
                if self.shortcut(for: other)?.isSameKeys(as: shortcut) == true { throw .alreadyUsed(other) }
            }
        }
        shortcuts[action.rawValue] = shortcut
    }
}
