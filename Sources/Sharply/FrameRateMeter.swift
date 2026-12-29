import AppKit
import QuartzCore

/// Counts the frames macOS actually offers to apps on one screen, once per second.
@MainActor
final class FrameRateMeter: NSObject {
    var onMeasure: ((Double) -> Void)?
    private(set) var displayID: UInt32?
    private var link: CADisplayLink?
    private var windowStart: CFTimeInterval?
    private var frames = 0

    func start(on screen: NSScreen) {
        guard displayID != screen.displayID || link == nil else { return }
        stop()
        displayID = screen.displayID
        let link = screen.displayLink(target: self, selector: #selector(frame(_:)))
        let top = Float(max(screen.maximumFramesPerSecond, 60))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: top, preferred: top)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        displayID = nil
        windowStart = nil
        frames = 0
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard let start = windowStart else {
            windowStart = link.timestamp
            return
        }
        frames += 1
        let elapsed = link.timestamp - start
        guard elapsed >= 1 else { return }
        onMeasure?(Double(frames) / elapsed)
        windowStart = link.timestamp
        frames = 0
    }
}
