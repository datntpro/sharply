import AppKit
import Observation
import SharplyCore

/// Decides what happens to the display: trials, favorites, and bringing kept setups back.
@MainActor
@Observable
final class AppModel {
    struct Live: Equatable {
        var content: DisplayMode?
        var panel: DisplayMode?
    }

    /// Waiting times, shortened in tests.
    struct Timing {
        /// macOS rearranges displays for a moment after waking or plugging in.
        var settle: Duration = .seconds(3)
        var retry: Duration = .seconds(5)
        /// An automatic setup that lasts this long counts as working.
        var stable: Duration = .seconds(30)
        /// Shorter than the watchdog's limit for a display that could not be put back.
        var rescue: Duration = .seconds(5)
        /// Between two looks at whether macOS has finished a change.
        var poll: Duration = .milliseconds(100)
        /// How long a slider rests before its value is saved.
        var saving: Duration = .milliseconds(500)
        var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    }

    private enum Origin { case user, automatic, previous }

    private struct Setup {
        let display: DisplayInfo
        let config: HiDPIConfig
    }

    private struct Request {
        let display: DisplayInfo
        let config: HiDPIConfig
        let origin: Origin
        /// Kept before on this display, so no countdown.
        let isTrusted: Bool
        /// What to go back to if this one is not kept, possibly on another display.
        var previous: Setup?
    }

    private struct Options {
        var sizes: [PixelSize] = []
        var rates: [Double] = []
    }

    // MARK: What the menu shows

    private(set) var externals: [DisplayInfo] = []
    private(set) var sizes: [PixelSize] = []
    private(set) var rates: [Double] = []
    private(set) var live = Live()
    private(set) var measuredRate: Double?
    private(set) var conflict: String?
    private(set) var machine = TrialMachine()
    private(set) var secondsLeft: Int?
    /// The setup on screen, or on its way there, and the display it belongs to.
    private(set) var activeConfig: HiDPIConfig?
    private(set) var activeKey: String?
    private(set) var dimLevels: [String: Double] = [:]
    private var ownNotice: String?
    let unavailableReason: String?
    let store: SettingsStore

    var selectedID: DisplayID? { didSet { if selectedID != oldValue { refresh() } } }
    var selectedSize: PixelSize?
    var selectedRate: Double?

    // MARK: Connections

    @ObservationIgnored var onConfirmingChanged: ((Bool) -> Void)?
    /// Called with news the user would otherwise miss because the menu is closed.
    @ObservationIgnored var onNews: ((String) -> Void)?
    /// Called with how much to darken each display that shows a picture.
    @ObservationIgnored var onDimChanged: (([DisplayID: Double]) -> Void)?
    /// Another display app is running while HiDPI is on. Called with nil when the warning no longer applies.
    @ObservationIgnored var onConflictWarning: ((String?) -> Void)?
    @ObservationIgnored var onMenuOpened: (() -> Void)?

    @ObservationIgnored private let system: DisplaySystem
    @ObservationIgnored private let session: MirrorSession
    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private let findConflict: @MainActor () -> String?
    @ObservationIgnored private let watchdog = Watchdog()
    @ObservationIgnored private let meter = FrameRateMeter()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var menuIsOpen = false
    @ObservationIgnored private var dimSaving: Task<Void, Never>?

    @ObservationIgnored private var options: [String: Options] = [:]
    @ObservationIgnored private var optionsKey: String?
    @ObservationIgnored private var current: Request?
    @ObservationIgnored private var next: Request?
    @ObservationIgnored private var hasFailed = false
    @ObservationIgnored private var hasRetriedRestore = false
    @ObservationIgnored private var isQuitting = false
    @ObservationIgnored private var dismissedConflict: String?
    @ObservationIgnored private(set) var conflictWarning: String?

    // Bringing kept setups back
    @ObservationIgnored private var knownKeys: Set<String> = []
    @ObservationIgnored private var limit = ReapplyLimit()
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var isWaking = false
    @ObservationIgnored private var wantsReapply = false
    @ObservationIgnored private var isReapplyPaused = true
    /// The wait is over and the attempt comes next, so `refresh` must not start another wait.
    @ObservationIgnored private var isSettled = false
    @ObservationIgnored private var isSkipKeyHeld: () -> Bool = { false }
    /// The mirror ended without Sharply doing it. Who did it is judged after things have settled.
    @ObservationIgnored private var loss: (key: String, time: TimeInterval)?
    /// The last time a display came or went, or the Mac slept: things that can end a mirror by themselves.
    @ObservationIgnored private var lastUpheaval = -TimeInterval.infinity
    @ObservationIgnored private var onlineIDs: Set<DisplayID> = []
    @ObservationIgnored private var ownDisplayID: DisplayID?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var stableTask: Task<Void, Never>?

    init(
        system: DisplaySystem,
        unavailableReason: String?,
        store: SettingsStore = SettingsStore(),
        timing: Timing = Timing(),
        findConflict: @escaping @MainActor () -> String? = ConflictDetector.runningApp
    ) {
        self.system = system
        self.session = MirrorSession(system: system, pause: { try? await Task.sleep(for: timing.poll) })
        self.unavailableReason = unavailableReason
        self.store = store
        self.timing = timing
        self.findConflict = findConflict
        meter.onMeasure = { [weak self] in self?.measuredRate = $0 }
        refresh()
    }

    // MARK: State

    var state: TrialMachine.State { machine.state }
    var isIdle: Bool { state == .idle }

    var isConfirming: Bool {
        if case .confirming = state { return true }
        return false
    }

    var isBusy: Bool { state == .applying || state == .restoring }
    var notice: String? { ownNotice ?? machine.message }

    var selected: DisplayInfo? { externals.first { $0.id == selectedID } }
    var selectedConfig: HiDPIConfig? {
        guard let selectedSize, let selectedRate else { return nil }
        return HiDPIConfig(selectedSize, selectedRate)
    }
    var profile: DisplayProfile? { selected.flatMap { store.profile($0.key) } }
    var favorites: [HiDPIConfig] { profile?.favorites ?? [] }
    var isFavorite: Bool { selectedConfig.map(favorites.contains) ?? false }

    /// The setup running on the selected display.
    var runningConfig: HiDPIConfig? { activeKey != nil && activeKey == selected?.key ? activeConfig : nil }

    var canStart: Bool {
        (isIdle || state == .kept) && conflict == nil && unavailableReason == nil
            && selected != nil && selectedConfig != nil && selectedConfig != runningConfig
    }

    var canStop: Bool { isConfirming || state == .kept || state == .stuck }

    // MARK: User actions

    /// Applies the chosen size and rate.
    func start() {
        refresh()
        guard canStart, let selected, let selectedConfig else { return }
        request(selectedConfig, on: selected)
    }

    func keep() {
        guard isConfirming else { return }
        send(.keep)
        if state == .kept { remember() } else { goBackToPrevious() }
    }

    /// Ends the countdown early and returns to what was there before.
    func cancelTrial() {
        guard isConfirming else { return }
        send(.revert)
        goBackToPrevious()
    }

    /// Turns HiDPI off. It stays off until the user turns it on again.
    func stop() {
        guard canStop else { return }
        next = nil
        wantsReapply = false
        if let current { store.updateProfile(of: current.display) { $0.isOn = false } }
        send(.revert)
    }

    /// Turns HiDPI off, or back on with the last kept setup.
    func toggle() {
        refresh()
        if state == .kept || isConfirming { return stop() }
        guard isIdle else { return explainBusy() }
        guard let selected else { return explainBlocked() }
        if let kept = profile?.kept, optionsAllow(kept, for: selected.key) { select(kept) }
        guard canStart else { return explainBlocked() }
        start()
    }

    func use(_ favorite: HiDPIConfig) {
        guard isIdle || state == .kept else { return explainBusy() }
        refresh()
        guard let selected else { return explainBlocked() }
        guard optionsAllow(favorite, for: selected.key) else {
            return post(tr("Màn hình này không còn hỗ trợ \(favorite.label).", "This display no longer offers \(favorite.label)."))
        }
        select(favorite)
        guard favorite != runningConfig else { return }
        guard canStart else { return explainBlocked() }
        start()
    }

    func cycleFavorite(_ step: Int) {
        guard isIdle || state == .kept else { return explainBusy() }
        refresh()
        guard let favorite = profile?.favorite(after: runningConfig, step: step) else {
            return post(tr(
                "Chưa có cỡ yêu thích. Bấm ngôi sao cạnh cỡ đang chọn để lưu.",
                "No favorite sizes yet. Press the star next to a size to save it."))
        }
        use(favorite)
    }

    func toggleFavorite() {
        if let selectedConfig { toggleFavorite(selectedConfig) }
    }

    func toggleFavorite(_ config: HiDPIConfig) {
        guard let selected else { return }
        var hasRoom = true
        store.updateProfile(of: selected) { hasRoom = $0.toggleFavorite(config) }
        if !hasRoom {
            post(tr(
                "Chỉ lưu được \(DisplayProfile.favoriteLimit) cỡ yêu thích. Hãy bỏ bớt một cỡ.",
                "You can save up to \(DisplayProfile.favoriteLimit) favorites. Remove one first."))
        }
    }

    func forget(_ key: String) {
        guard key != activeKey else { return }
        dimLevels[key] = nil
        store.update { $0.displays[key] = nil }
        showDimming()
    }

    /// The user has read the warning about another display app and leaves things as they are.
    func dismissConflict() {
        dismissedConflict = conflict
        updateConflictWarning()
    }

    func dismissNotice() {
        ownNotice = nil
        machine.clearMessage()
    }

    var dimLevel: Double {
        get { selected.flatMap { dimLevels[$0.key] } ?? 0 }
        set {
            guard let selected else { return }
            let level = Dimming.clamp(newValue)
            dimLevels[selected.key] = level > 0 ? level : nil
            showDimming()
            // A drag passes many levels; only where it ends is worth writing down.
            dimSaving?.cancel()
            dimSaving = Task { [weak self, timing] in
                try? await Task.sleep(for: timing.saving)
                if !Task.isCancelled { self?.saveDimming() }
            }
        }
    }

    /// Also called when the app quits, in case the last change is still waiting.
    func saveDimming() {
        guard let saving = dimSaving else { return }
        saving.cancel()
        dimSaving = nil
        for display in externals where store.profile(display.key)?.dimming != dimLevels[display.key] {
            store.updateProfile(of: display) { $0.dimming = dimLevels[display.key] }
        }
    }

    func menuVisibilityChanged(_ visible: Bool) {
        guard visible != menuIsOpen else { return }
        menuIsOpen = visible
        if visible {
            refresh()
            onMenuOpened?()
        } else {
            updateMeter()
        }
    }

    // MARK: System events

    /// Call once after launch. Kept setups come back after a short wait, unless the skip key is held,
    /// `skip` is set, or the previous run ended while HiDPI was still on.
    func launch(skip: Bool = false, isSkipKeyHeld: @escaping () -> Bool = { false }) {
        self.isSkipKeyHeld = isSkipKeyHeld
        if let key = store.settings.unfinishedDisplay {
            store.update {
                $0.unfinishedDisplay = nil
                $0.displays[key]?.isOn = false
            }
            post(tr(
                "Lần trước Sharply bị đóng đột ngột khi HiDPI đang bật, nên lần này không tự bật. Bật lại trong menu khi bạn muốn.",
                "Sharply closed unexpectedly last time while HiDPI was on, so it stays off now. Turn it on in the menu when you like."))
        }
        if skip || isSkipKeyHeld() { return pauseReapply() }
        dimLevels = store.settings.displays.compactMapValues(\.dimming)
        showDimming()
        isReapplyPaused = false
        planReapply(after: timing.settle)
    }

    func willSleep() {
        isAsleep = true
        isWaking = false
        lastUpheaval = now
        settleTask?.cancel()
        settleTask = nil
    }

    func didWake() {
        isWaking = true
        lastUpheaval = now
        planReapply(after: timing.settle)
    }

    /// A display was plugged in or unplugged, possibly so quickly that the list never showed it.
    func displayCameOrWent(_ id: DisplayID, isArrival: Bool) {
        guard id != session.virtualID, id != ownDisplayID else { return }
        lastUpheaval = now
        guard isArrival, !isBusy, !isAsleep else { return }
        planReapply(after: timing.settle)
    }

    /// Finishes running work and puts the display back before the app quits.
    /// HiDPI stays marked as on, so it returns with the next launch.
    func shutDown() async {
        isQuitting = true
        next = nil
        settleTask?.cancel()
        judgeLoss()
        await finishWork()
        if canStop {
            send(.revert)
            await finishWork()
        }
    }

    /// Reads the current state of the displays and follows up on what changed.
    func refresh() {
        conflict = findConflict()
        updateConflictWarning()
        // Displays come and go while the Mac sleeps. What counts is what is there after waking.
        guard !isAsleep else { return }
        let all = system.displays()
        if let id = session.virtualID { ownDisplayID = id }
        let online = Set(all.map(\.id)).subtracting([ownDisplayID].compactMap(\.self))
        if online != onlineIDs {
            onlineIDs = online
            lastUpheaval = now
        }

        externals = all.filter { !$0.isBuiltIn && $0.id != session.virtualID }
        let keys = Set(externals.map(\.key))
        let hasArrival = !keys.isSubset(of: knownKeys)
        knownKeys = keys
        if !externals.contains(where: { $0.id == selectedID }) {
            selectedID = externals.first { $0.key == optionsKey }?.id ?? externals.first?.id
        }
        loadOptions()

        let target = runningConfig == nil ? selectedID : session.targetID
        let panel = all.first { $0.id == target }?.mode
        let content = runningConfig == nil ? nil : session.virtualID.flatMap { id in all.first { $0.id == id }?.mode }
        live = Live(content: content ?? panel, panel: panel)
        updateMeter()
        showDimming()

        if (isConfirming || state == .kept) && !session.isIntact { lost() }
        if hasArrival {
            planReapply(after: timing.settle)
        } else if wantsReapply && conflict == nil || loss != nil, !isSettled, settleTask == nil, isIdle {
            planReapply(after: timing.settle)
        }
    }

    // MARK: Choices

    private func loadOptions() {
        guard let selected else {
            sizes = []
            rates = []
            selectedSize = nil
            selectedRate = nil
            optionsKey = nil
            return
        }
        // While a display copies the virtual one, its own list may be incomplete.
        if selected.id != session.targetID || options[selected.key] == nil {
            let modes = system.modes(of: selected.id)
            options[selected.key] = ModeSelection.panelSize(in: modes).map {
                Options(sizes: ModeSelection.sliderSizes(for: $0), rates: ModeSelection.refreshRates(in: modes, panel: $0))
            }
        }
        let found = options[selected.key] ?? Options()
        if sizes != found.sizes { sizes = found.sizes }
        if rates != found.rates { rates = found.rates }
        if optionsKey != selected.key {
            optionsKey = selected.key
            selectedSize = nil
            selectedRate = nil
            if let config = runningConfig ?? profile?.kept, optionsAllow(config, for: selected.key) { select(config) }
        }
        if selectedSize.map(sizes.contains) != true { selectedSize = ModeSelection.startingSize(in: sizes) }
        if selectedRate.map(rates.contains) != true { selectedRate = ModeSelection.startingRate(in: rates) }
    }

    private func optionsAllow(_ config: HiDPIConfig, for key: String) -> Bool {
        guard let options = options[key] else { return false }
        return options.sizes.contains(config.size) && options.rates.contains(config.refreshRate)
    }

    private func select(_ config: HiDPIConfig) {
        selectedSize = config.size
        selectedRate = config.refreshRate
    }

    // MARK: Requests

    private func request(_ config: HiDPIConfig, on display: DisplayInfo) {
        ownNotice = nil
        loss = nil
        isReapplyPaused = false
        wantsReapply = false
        limit.reset(display.key)
        var request = Request(
            display: display, config: config, origin: .user,
            isTrusted: store.profile(display.key)?.trusted.contains(config) ?? false)
        guard state == .kept else { return begin(request) }
        // Only one setup can run at a time, so the old one is taken down first.
        request.previous = current.map { Setup(display: $0.display, config: $0.config) }
        next = request
        send(.revert)
    }

    private func begin(_ request: Request) {
        guard isIdle, !isQuitting else { return }
        current = request
        activeKey = request.display.key
        activeConfig = request.config
        if request.display.id == selectedID { select(request.config) }
        // Stays until the display is back to normal, however long that takes.
        store.update { $0.unfinishedDisplay = request.display.key }
        send(.start)
    }

    /// Saves the setup that was just kept, so it can come back by itself.
    private func remember() {
        guard let current else { return }
        // Only one display can use HiDPI at a time.
        store.update { settings in
            for key in settings.displays.keys where key != current.display.key { settings.displays[key]?.isOn = false }
        }
        store.updateProfile(of: current.display) { $0.keep(current.config) }
    }

    private func goBackToPrevious() {
        guard state == .restoring, let previous = current?.previous else { return }
        next = Request(display: previous.display, config: previous.config, origin: .previous, isTrusted: true)
    }

    private func lost() {
        if current?.origin == .automatic, stableTask != nil, let key = current?.display.key { limit.failed(key) }
        loss = current.map { ($0.display.key, now) }
        send(.displayLost)
        // It may already be back, for example after a quick replug.
        wantsReapply = true
    }

    /// If nothing was plugged, unplugged or asleep around the time the mirror ended, somebody turned it
    /// off on purpose, for example in System Settings. Then it stays off until the user turns it on.
    private func judgeLoss() {
        guard let loss, !isAsleep else { return }
        self.loss = nil
        guard lastUpheaval < loss.time - 10 else { return }
        wantsReapply = false
        store.update { $0.displays[loss.key]?.isOn = false }
        post(tr(
            "Nhân bản màn hình đã bị tắt từ bên ngoài, nên Sharply để HiDPI tắt. Bật lại trong menu khi bạn muốn.",
            "Mirroring was turned off outside Sharply, so HiDPI stays off. Turn it on in the menu when you like."))
    }

    /// The display is back to normal: report, clean up, and start what was waiting for this moment.
    private func finished(failed: Bool) {
        let ended = current
        current = nil
        activeKey = nil
        activeConfig = nil
        hasRetriedRestore = false
        stableTask?.cancel()
        stableTask = nil
        store.update { $0.unfinishedDisplay = nil }
        if failed, ended?.origin == .automatic, let key = ended?.display.key { retryLater(key, reason: machine.message) }
        guard !isQuitting, let next else { return }
        self.next = nil
        // Applying clears the message about why the last one ended; keep it readable.
        if next.origin == .previous { ownNotice = machine.message }
        guard findConflict() == nil,
              let display = system.displays().first(where: { $0.key == next.display.key }) else { return }
        begin(Request(
            display: display, config: next.config, origin: next.origin,
            isTrusted: next.isTrusted, previous: next.previous))
    }

    // MARK: Bringing kept setups back

    private func pauseReapply() {
        isReapplyPaused = true
        wantsReapply = false
        post(tr(
            "Đã bỏ qua việc tự bật HiDPI. Bật lại trong menu khi bạn muốn.",
            "Skipped turning HiDPI on by itself. Turn it on in the menu when you like."))
    }

    private func planReapply(after delay: Duration) {
        guard !isQuitting else { return }
        wantsReapply = !isReapplyPaused
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            settleTask = nil
            if isWaking {
                isWaking = false
                isAsleep = false
            }
            isSettled = true
            refresh()
            isSettled = false
            // Reading the displays may have found another arrival, which starts a new wait.
            guard settleTask == nil else { return }
            judgeLoss()
            reapply()
        }
    }

    private func reapply() {
        guard wantsReapply, !isReapplyPaused, !isAsleep, !isQuitting else { return }
        if state == .kept { wantsReapply = false }
        // Otherwise `refresh` plans it again as soon as nothing is in the way.
        guard isIdle, conflict == nil else { return }
        wantsReapply = false
        guard unavailableReason == nil, store.settings.reappliesAutomatically else { return }
        if isSkipKeyHeld() { return pauseReapply() }
        // The key only matters right after launch.
        isSkipKeyHeld = { false }

        guard let display = externals.first(where: { store.profile($0.key)?.isOn == true }),
              let profile = store.profile(display.key),
              let config = profile.kept, profile.trusted.contains(config)
        else { return }
        guard limit.allows(display.key) else { return post(Self.gaveUp) }
        if selectedID != display.id { selectedID = display.id }
        guard optionsAllow(config, for: display.key) else {
            return retryLater(display.key, reason: tr(
                "Không tự bật lại được: màn hình không còn hỗ trợ \(config.label).",
                "Could not turn HiDPI back on: the display no longer offers \(config.label)."))
        }
        begin(Request(display: display, config: config, origin: .automatic, isTrusted: true))
    }

    private func retryLater(_ key: String, reason: String?) {
        limit.failed(key)
        if limit.allows(key) {
            planReapply(after: timing.retry)
        } else {
            wantsReapply = false
            post([reason, Self.gaveUp].compactMap(\.self).joined(separator: " "))
        }
    }

    private static var gaveUp: String {
        tr("Đã tự thử \(ReapplyLimit.maximum) lần không được nên dừng lại. Bạn có thể bật lại trong menu.",
           "Stopped after \(ReapplyLimit.maximum) failed tries. You can turn HiDPI on in the menu.")
    }

    private func watchStability() {
        guard let current, current.origin == .automatic else { return }
        stableTask = Task { [weak self, timing] in
            try? await Task.sleep(for: timing.stable)
            guard !Task.isCancelled, let self else { return }
            stableTask = nil
            limit.reset(current.display.key)
        }
    }

    // MARK: Trial

    private func send(_ event: TrialMachine.Event) {
        let wasConfirming = isConfirming
        let effect = machine.handle(event, now: now)
        stateChanged()
        if event == .tick, effect == .restore { goBackToPrevious() }
        if wasConfirming != isConfirming { onConfirmingChanged?(isConfirming) }
        switch effect {
        case .apply: work = Task { await self.apply() }
        case .restore: work = Task { await self.restore(isTimeout: event == .tick) }
        case nil: break
        }
    }

    private func apply() async {
        guard let current else { return send(.applyFailed(MirrorError.displayGone.message)) }
        do {
            try await session.enable(
                target: current.display.id, size: current.config.size, refreshRate: current.config.refreshRate)
            send(current.isTrusted ? .appliedTrusted : .applied)
            if state == .kept {
                if current.origin != .automatic { remember() }
                watchStability()
            }
        } catch {
            hasFailed = true
            send(.applyFailed(Self.describe(error)))
            goBackToPrevious()
        }
        refresh()
    }

    private func restore(isTimeout: Bool) async {
        do {
            try await session.disable()
            send(.restored)
            let failed = hasFailed
            hasFailed = false
            // An automatic try reports only when it gives up.
            if failed && current?.origin != .automatic || isTimeout, let message = machine.message { tell(message) }
            finished(failed: failed)
        } catch {
            send(.restoreFailed(Self.describe(error)))
            if let message = machine.message { tell(message) }
            retryRestore()
        }
        refresh()
    }

    /// One more try by itself. If that fails too, the watchdog ends the app and macOS cleans up.
    private func retryRestore() {
        guard !hasRetriedRestore, !isQuitting else { return }
        hasRetriedRestore = true
        Task { [weak self, timing] in
            try? await Task.sleep(for: timing.rescue)
            guard let self, state == .stuck, !isQuitting else { return }
            send(.revert)
        }
    }

    private func updateConflictWarning() {
        if conflict == nil { dismissedConflict = nil }
        let isOn = isConfirming || state == .kept
        let warning = isOn && conflict != dismissedConflict ? conflict : nil
        guard warning != conflictWarning else { return }
        conflictWarning = warning
        onConflictWarning?(warning)
    }

    private func stateChanged() {
        updateConflictWarning()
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

    // MARK: Messages

    private func post(_ message: String) {
        ownNotice = message
        tell(message)
    }

    private func tell(_ message: String) {
        if !menuIsOpen { onNews?(message) }
    }

    /// The menu already shows these states, so this only speaks up while it is closed.
    private func explainBusy() {
        if isConfirming {
            tell(tr("Hãy chọn Giữ hoặc Trả lại trước khi đổi cỡ khác.", "Choose Keep or Go back before switching sizes."))
        } else if state == .stuck {
            tell(tr("Màn hình chưa trở về như cũ nên chưa đổi được. Sharply đang thử lại.",
                    "The display is not back to normal yet, so nothing was changed. Sharply is trying again."))
        } else {
            tell(tr("Sharply đang đổi màn hình. Hãy đợi vài giây rồi bấm lại.",
                    "Sharply is changing the display. Wait a few seconds, then press again."))
        }
    }

    private func explainBlocked() {
        if let unavailableReason {
            post(unavailableReason)
        } else if let conflict {
            tell(Self.conflictMessage(conflict, isOn: false))
        } else if selected == nil {
            post(tr("Chưa thấy màn hình ngoài nào.", "No external display found."))
        }
    }

    static func conflictMessage(_ app: String, isOn: Bool) -> String {
        isOn ? tr(
            "Hai app có thể tranh nhau điều khiển màn hình. Hãy tắt HiDPI hoặc tự thoát \(app).",
            "Both apps may fight over the display. Turn HiDPI off, or quit \(app) yourself.")
        : tr("\(app) đang chạy và cũng điều khiển màn hình. Hãy thoát app đó rồi mới bật HiDPI.",
           "\(app) is running and also controls displays. Quit it before turning HiDPI on.")
    }

    // MARK: Picture

    private func showDimming() {
        guard let onDimChanged else { return }
        var levels: [DisplayID: Double] = [:]
        for display in externals {
            guard let level = dimLevels[display.key] else { continue }
            // While HiDPI is on, the picture lives on the virtual display.
            levels[display.id == session.targetID ? session.virtualID ?? display.id : display.id] = level
        }
        onDimChanged(levels)
    }

    private func updateMeter() {
        let id = runningConfig == nil ? selectedID : session.virtualID
        guard menuIsOpen, let screen = NSScreen.screens.first(where: { $0.displayID == id }) else {
            meter.stop()
            measuredRate = nil
            return
        }
        if meter.displayID != id { measuredRate = nil }
        meter.start(on: screen)
    }

    private var now: TimeInterval { timing.clock() }

    private static func describe(_ error: Error) -> String {
        (error as? MirrorError)?.message ?? error.localizedDescription
    }
}
