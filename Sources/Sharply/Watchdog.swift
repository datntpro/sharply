import Foundation

/// Ends the process if the main thread hangs while the display setup is unconfirmed.
/// Ending is safe: the virtual display and app-only changes disappear with the process.
final class Watchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var deadline: DispatchTime?
    private let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))

    init() {
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.lock.withLock({ self.deadline.map { DispatchTime.now() >= $0 } ?? false }) {
                _exit(EXIT_FAILURE)
            }
        }
        timer.resume()
    }

    deinit { timer.cancel() }

    func arm(seconds: TimeInterval) {
        lock.withLock { deadline = .now() + seconds }
    }

    func disarm() {
        lock.withLock { deadline = nil }
    }
}
