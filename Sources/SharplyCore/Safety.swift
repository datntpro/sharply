import Foundation

/// Stops automatic setup from looping. A display gets a few tries; after that only the user can start it.
public struct ReapplyLimit: Sendable {
    public static let maximum = 2
    private var failures: [String: Int] = [:]

    public init() {}

    public func allows(_ key: String) -> Bool { failures[key, default: 0] < Self.maximum }
    public mutating func failed(_ key: String) { failures[key, default: 0] += 1 }
    public mutating func reset(_ key: String) { failures[key] = nil }
}

/// How dark the software dimming may get.
public enum Dimming {
    /// At least 20% of the light always gets through, so the screen stays readable.
    public static let strongest = 0.8

    public static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), strongest) : 0
    }
}
