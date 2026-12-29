import AppKit
import Observation
import SharplyCore

@MainActor
@Observable
final class AppModel {
    struct Live: Equatable {
        var content: DisplayMode?
        var panel: DisplayMode?
    }

    private(set) var externals: [DisplayInfo] = []
    private(set) var sizes: [PixelSize] = []
    private(set) var rates: [Double] = []
    private(set) var live = Live()
    private(set) var measuredRate: Double?
    private(set) var conflict: String?
    private(set) var machine = TrialMachine()
    private(set) var secondsLeft: Int?
    let unavailableReason: String?

    var selectedID: DisplayID? { didSet { if selectedID != oldValue { refresh() } } }
    var selectedSize: PixelSize?
    var selectedRate: Double?

    @ObservationIgnored private let system: DisplaySystem
    @ObservationIgnored private let session: MirrorSession
    @ObservationIgnored private let findConflict: @MainActor () -> String?
    @ObservationIgnored private let watchdog = Watchdog()
    @ObservationIgnored private let meter = FrameRateMeter()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var menuIsOpen = false
    @ObservationIgnored var onConfirmingChanged: ((Bool) -> Void)?

    init(
        system: DisplaySystem,
        unavailableReason: String?,
        findConflict: @escaping @MainActor () -> String? = ConflictDetector.runningApp
    ) {
        self.system = system
        self.session = MirrorSession(system: system)
        self.unavailableReason = unavailableReason
        self.findConflict = findConflict
        meter.onMeasure = { [weak self] in self?.measuredRate = $0 }
        refresh()
    }

    var state: TrialMachine.State { machine.state }
    var isIdle: Bool { state == .idle }

    var isConfirming: Bool {
        if case .confirming = state { return true }
        return false
    }

    var canStart: Bool {
        isIdle && conflict == nil && unavailableReason == nil
            && selectedID != nil && selectedSize != nil && selectedRate != nil
    }

    var canStop: Bool { isConfirming || state == .kept || state == .stuck }

    // MARK: User actions

    func start() {
        refresh()
        guard canStart else { return }
        send(.start)
    }

    func keep() { send(.keep) }
    func stop() { send(.revert) }

    func menuVisibilityChanged(_ visible: Bool) {
        guard visible != menuIsOpen else { return }
        menuIsOpen = visible
        if visible { refresh() } else { updateMeter() }
    }

    /// Finishes running work and puts the display back before the app quits.
    func shutDown() async {
        await finishWork()
        if canStop {
            send(.revert)
            await finishWork()
        }
    }

    // MARK: System events

    /// Reads the current state of the displays. Never changes them.
    func refresh() {
        conflict = findConflict()
        let all = system.displays()

        if session.targetID == nil {
            externals = all.filter { !$0.isBuiltIn }
            if !externals.contains(where: { $0.id == selectedID }) { selectedID = externals.first?.id }
            let modes = selectedID.map(system.modes) ?? []
            let panel = ModeSelection.panelSize(in: modes)
            sizes = panel.map(ModeSelection.sizes) ?? []
            rates = panel.map { ModeSelection.refreshRates(in: modes, panel: $0) } ?? []
            if selectedSize.map(sizes.contains) != true { selectedSize = sizes.first }
            if selectedRate.map(rates.contains) != true { selectedRate = rates.first }
        }

        let target = session.targetID ?? selectedID
        let panel = all.first { $0.id == target }?.mode
        let content = session.virtualID.flatMap { id in all.first { $0.id == id }?.mode }
        live = Live(content: content ?? panel, panel: panel)
        updateMeter()

        if (isConfirming || state == .kept) && !session.isIntact { send(.displayLost) }
    }

    // MARK: Trial

    private func send(_ event: TrialMachine.Event) {
        let wasConfirming = isConfirming
        let effect = machine.handle(event, now: now)
        stateChanged()
        if wasConfirming != isConfirming { onConfirmingChanged?(isConfirming) }
        switch effect {
        case .apply: work = Task { await self.apply() }
        case .restore: work = Task { await self.restore() }
        case nil: break
        }
    }

    private func apply() async {
        guard let selectedID, let selectedSize, let selectedRate else {
            return send(.applyFailed(MirrorError.displayGone.message))
        }
        do {
            try await session.enable(target: selectedID, size: selectedSize, refreshRate: selectedRate)
            send(.applied)
        } catch {
            send(.applyFailed(Self.describe(error)))
        }
        refresh()
    }

    private func restore() async {
        do {
            try await session.disable()
            send(.restored)
        } catch {
            send(.restoreFailed(Self.describe(error)))
        }
        refresh()
    }

    private func stateChanged() {
        secondsLeft = machine.secondsLeft(now: now)
        // Each limit is a little longer than the step can legitimately take.
        switch state {
        case .applying: watchdog.arm(seconds: 40)
        case .confirming: watchdog.arm(seconds: Double(secondsLeft ?? 0) + 5)
        case .restoring: watchdog.arm(seconds: 40)
        // Not confirmed as restored: quit so macOS drops everything, after time to read the message.
        case .stuck: watchdog.arm(seconds: 20)
        case .idle, .kept: watchdog.disarm()
        }

        if isConfirming, ticker == nil {
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.send(.tick) }
            }
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        } else if !isConfirming {
            ticker?.invalidate()
            ticker = nil
        }

        // Keep App Nap away while the app is responsible for a display.
        if isIdle, let held = activity {
            ProcessInfo.processInfo.endActivity(held)
            activity = nil
        } else if !isIdle, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "HiDPI mirror is active")
        }
    }

    private func finishWork() async {
        while let current = work {
            await current.value
            if work == current { work = nil }
        }
    }

    private func updateMeter() {
        let id = session.virtualID ?? selectedID
        guard menuIsOpen, let screen = NSScreen.screens.first(where: { $0.displayID == id }) else {
            meter.stop()
            measuredRate = nil
            return
        }
        if meter.displayID != id { measuredRate = nil }
        meter.start(on: screen)
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func describe(_ error: Error) -> String {
        (error as? MirrorError)?.message ?? error.localizedDescription
    }
}
