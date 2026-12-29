import AppKit

/// Finds running apps that also control displays. Only looks at the public list of running apps.
enum ConflictDetector {
    static func isConflicting(name: String?, bundleID: String?) -> Bool {
        [name, bundleID].compactMap { $0?.lowercased() }
            .contains { $0.contains("betterdisplay") || $0.contains("betterdummy") }
    }

    @MainActor
    static func runningApp() -> String? {
        NSWorkspace.shared.runningApplications
            .first { isConflicting(name: $0.localizedName, bundleID: $0.bundleIdentifier) }
            .map { $0.localizedName ?? "BetterDisplay" }
    }
}
