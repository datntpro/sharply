import Foundation

/// The app speaks Vietnamese and English and follows the system's language order.
public enum Language: Sendable {
    case vietnamese, english

    /// Lets tests pick a language without touching system settings.
    @TaskLocal public static var override: Language?

    public static var current: Language { override ?? system }

    private static let system = pick(from: Locale.preferredLanguages)

    public static func pick(from preferences: [String]) -> Language {
        Bundle.preferredLocalizations(from: ["en", "vi"], forPreferences: preferences).first == "vi"
            ? .vietnamese : .english
    }
}

/// Both languages sit side by side at the point of use, so neither can go missing.
public func tr(_ vietnamese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    Language.current == .vietnamese ? vietnamese() : english()
}
