import Foundation

/// Decides when a trial is applied, kept or undone. It holds no timers: callers pass in the time,
/// so late or missed ticks can never stretch the countdown.
public struct TrialMachine: Sendable {
    public static let countdown: TimeInterval = 15

    public enum State: Equatable, Sendable {
        case idle
        case applying
        case confirming(deadline: TimeInterval)
        case kept
        case restoring
        /// The previous setup could not be confirmed. The user can retry or quit.
        case stuck
    }

    public enum Event: Equatable, Sendable {
        case start
        case applied
        /// Like `applied`, for a setup the user has kept before: no countdown.
        case appliedTrusted
        case applyFailed(String)
        case tick
        case keep
        case revert
        case displayLost
        case restored
        case restoreFailed(String)
    }

    public enum Effect: Equatable, Sendable {
        case apply
        case restore
    }

    public private(set) var state: State = .idle
    /// Why the last trial ended, or what went wrong.
    public private(set) var message: String?

    public init() {}

    public mutating func handle(_ event: Event, now: TimeInterval) -> Effect? {
        switch (state, event) {
        case (.idle, .start):
            message = nil
            state = .applying
            return .apply

        case (.applying, .applied):
            state = .confirming(deadline: now + Self.countdown)
            return nil
        case (.applying, .appliedTrusted):
            state = .kept
            return nil
        case (.applying, .applyFailed(let reason)):
            return restore(reason)

        case (.confirming(let deadline), .tick) where now >= deadline,
             (.confirming(let deadline), .keep) where now >= deadline:
            return restore(tr(
                "Hết 15 giây chưa bấm Giữ nên đã trả lại như cũ.",
                "Keep was not pressed within 15 seconds, so the display went back."))
        case (.confirming, .keep):
            state = .kept
            return nil

        case (.confirming, .revert), (.kept, .revert), (.stuck, .revert):
            return restore(nil)
        case (.confirming, .displayLost), (.kept, .displayLost):
            return restore(tr(
                "Màn hình bị ngắt hoặc cấu hình bị đổi từ bên ngoài nên đã tắt HiDPI.",
                "The display was disconnected or changed by something else, so HiDPI was turned off."))

        case (.restoring, .restored):
            state = .idle
            return nil
        case (.restoring, .restoreFailed(let reason)):
            state = .stuck
            message = reason
            return nil

        default:
            return nil
        }
    }

    public mutating func clearMessage() { message = nil }

    public func secondsLeft(now: TimeInterval) -> Int? {
        guard case .confirming(let deadline) = state else { return nil }
        return max(0, Int((deadline - now).rounded(.up)))
    }

    private mutating func restore(_ reason: String?) -> Effect {
        message = reason
        state = .restoring
        return .restore
    }
}
