import SharplyCore
import SwiftUI

struct MenuView: View {
    @Bindable var model: AppModel
    var controls: MonitorControls
    var openSettings: () -> Void
    var quit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            notices
            if model.externals.isEmpty {
                NoDisplay()
            } else {
                SizeCard(model: model)
                PictureCard(model: model, controls: controls)
            }
            footer
        }
        .padding(12)
        .frame(width: 330)
        .tint(Style.accent)
        .background(VisibilityReader { model.menuVisibilityChanged($0) })
        .onChange(of: model.selected?.key) { controls.read(model.selected) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                if model.externals.count > 1 {
                    Picker(tr("Màn hình", "Display"), selection: $model.selectedID) {
                        ForEach(model.externals, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(model.isBusy || model.isConfirming)
                } else {
                    Text(model.selected?.name ?? "Sharply").font(.title3.weight(.semibold)).lineLimit(1)
                }
                Text(status).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !model.externals.isEmpty {
                Toggle("HiDPI", isOn: Binding(
                    get: { !model.isIdle && model.state != .restoring },
                    set: { $0 ? model.start() : model.stop() }))
                    .toggleStyle(.switch)
                    .font(.callout.weight(.medium))
                    .disabled(model.isIdle ? !model.canStart : !model.canStop)
            }
        }
        .padding(.horizontal, 4)
    }

    private var status: String {
        switch model.state {
        case .idle: model.externals.isEmpty ? tr("Chưa có màn hình ngoài", "No external display") : tr("HiDPI đang tắt", "HiDPI is off")
        case .applying: tr("Đang bật…", "Turning on…")
        case .confirming: tr("Đang chờ bạn xác nhận", "Waiting for your answer")
        case .kept:
            model.runningConfig != nil ? tr("HiDPI đang bật", "HiDPI is on")
                : tr("HiDPI đang bật ở màn khác", "HiDPI is on for another display")
        case .restoring: tr("Đang trả lại như cũ…", "Going back…")
        case .stuck: tr("Chưa trả lại được", "Not back to normal yet")
        }
    }

    @ViewBuilder private var notices: some View {
        if let reason = model.unavailableReason {
            Notice(text: reason, symbol: "xmark.octagon.fill", color: .red)
        }
        if let app = model.conflict {
            Notice(text: AppModel.conflictMessage(app, isOn: !model.isIdle), symbol: "exclamationmark.triangle.fill", color: .orange)
        }
        if let message = model.notice {
            Notice(text: message, symbol: "info.circle.fill", color: .blue) { model.dismissNotice() }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            if let mode = model.live.content {
                Text(readings(mode))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(tr("Khung hình macOS đang vẽ và số khung mỗi giây macOS cấp cho app",
                             "The frame macOS draws and the frames per second it offers to apps"))
            }
            Spacer(minLength: 0)
            Button(action: openSettings) { Image(systemName: "gearshape") }
                .help(tr("Cài đặt", "Settings"))
                .accessibilityLabel(tr("Cài đặt", "Settings"))
            Button(action: quit) { Image(systemName: "power") }
                .help(tr("Thoát Sharply", "Quit Sharply"))
                .accessibilityLabel(tr("Thoát Sharply", "Quit Sharply"))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
    }

    private func readings(_ mode: DisplayMode) -> String {
        let frame = tr("Khung", "Frame") + " \(mode.pixels.label)"
        let rate = ModeSelection.rateReading(picture: mode.refreshRate, monitor: model.live.panel?.refreshRate)
        let measured = model.measuredRate.map { rate in
            tr("đo được \(Int(rate.rounded())) khung/giây", "measured \(Int(rate.rounded())) fps")
        }
        return [frame, rate, measured].compactMap(\.self).joined(separator: " · ")
    }
}

// MARK: Size

private struct SizeCard: View {
    @Bindable var model: AppModel

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(model.selectedSize?.label ?? "–")
                    .font(.system(size: 27, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Spacer()
                Button { model.toggleFavorite() } label: {
                    Image(systemName: model.isFavorite ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(model.isFavorite ? Style.accent : Color.secondary)
                }
                .buttonStyle(.plain)
                .disabled(model.selectedConfig == nil)
                .help(tr("Lưu hoặc bỏ cỡ yêu thích", "Add or remove favorite"))
                .accessibilityLabel(model.isFavorite ? tr("Bỏ khỏi yêu thích", "Remove favorite") : tr("Lưu yêu thích", "Add favorite"))
            }

            Group {
                sizeSlider
                rates
            }
            .disabled(isLocked)

            if let config = model.selectedConfig, config != model.runningConfig, ModeSelection.isHeavy(config) {
                Label(tr("Mức nặng: máy có thể giật hoặc macOS từ chối.", "Heavy: may stutter, or macOS may refuse it."),
                      systemImage: "gauge.with.dots.needle.67percent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            action

            if !model.favorites.isEmpty { favorites }
        }
    }

    private var isLocked: Bool { !(model.isIdle || model.state == .kept) }

    @ViewBuilder private var sizeSlider: some View {
        if model.sizes.count > 1 {
            VStack(spacing: 3) {
                Slider(
                    value: Binding(
                        get: { Double(model.selectedSize.flatMap(model.sizes.firstIndex) ?? 0) },
                        set: { value in
                            let index = Int(value.rounded())
                            if model.sizes.indices.contains(index) { model.selectedSize = model.sizes[index] }
                        }),
                    in: 0...Double(model.sizes.count - 1), step: 1)
                    .accessibilityLabel(tr("Cỡ hiển thị", "Display size"))
                    .accessibilityValue(model.selectedSize?.label ?? "")
                HStack {
                    Text(tr("Chữ to hơn", "Larger text"))
                    Spacer()
                    Text(tr("Nhiều chỗ hơn", "More space"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var rates: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr("Tần số quét (Hz)", "Refresh rate (Hz)")).font(.caption).foregroundStyle(.secondary)
            if model.rates.count <= 7 {
                HStack(spacing: 5) {
                    ForEach(model.rates, id: \.self) { rate in
                        Pill(text: Self.number(rate), isSelected: rate == model.selectedRate, fills: true) {
                            model.selectedRate = rate
                        }
                    }
                }
            } else {
                Picker(tr("Tần số quét", "Refresh rate"), selection: $model.selectedRate) {
                    ForEach(model.rates, id: \.self) { Text(ModeSelection.rateLabel($0)).tag(Optional($0)) }
                }
                .labelsHidden()
            }
        }
    }

    private static func number(_ rate: Double) -> String {
        ModeSelection.rateLabel(rate).replacingOccurrences(of: " Hz", with: "")
    }

    @ViewBuilder private var action: some View {
        switch model.state {
        case .idle, .kept:
            if model.runningConfig == nil || model.selectedConfig != model.runningConfig {
                Button(model.runningConfig == nil ? tr("Bật cỡ này", "Turn on this size") : tr("Đổi sang cỡ này", "Switch to this size")) {
                    model.start()
                }
                .buttonStyle(MainButtonStyle())
                .disabled(!model.canStart)
            }
        case .applying: Progress(text: tr("Đang bật…", "Turning on…"))
        case .confirming: ConfirmControls(model: model)
        case .restoring: Progress(text: tr("Đang trả lại như cũ…", "Going back…"))
        case .stuck:
            Button(tr("Trả lại lần nữa", "Try going back again")) { model.stop() }.buttonStyle(MainButtonStyle())
        }
    }

    private var favorites: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr("Yêu thích", "Favorites")).font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                ForEach(model.favorites, id: \.self) { favorite in
                    Pill(text: "\(favorite.width)×\(favorite.height) · \(Self.number(favorite.refreshRate))",
                         isSelected: favorite == model.runningConfig, fills: true) { model.use(favorite) }
                        .accessibilityLabel(favorite.label)
                        .contextMenu {
                            Button(tr("Xoá khỏi yêu thích", "Remove favorite")) { model.toggleFavorite(favorite) }
                        }
                        .help(tr("Bấm để dùng, bấm chuột phải để xoá", "Click to use, right-click to remove"))
                }
            }
            .disabled(isLocked || model.conflict != nil || model.unavailableReason != nil)
        }
    }
}

// MARK: Picture and sound

private struct PictureCard: View {
    @Bindable var model: AppModel
    var controls: MonitorControls

    var body: some View {
        Card {
            if let brightness = controls.brightness {
                LevelRow(tr("Độ sáng", "Brightness"), "sun.max.fill", brightness) { controls.setBrightness($0) }
            }
            if let volume = controls.volume {
                LevelRow(tr("Âm lượng", "Volume"), "speaker.wave.2.fill", volume) { controls.setVolume($0) }
            }
            LevelRow(
                tr("Làm tối thêm", "Extra dimming"), "moon.fill", model.dimLevel, maximum: Dimming.strongest
            ) { model.dimLevel = $0 }
            if let input = controls.input { inputRow(input) }
            if let problem = controls.problem {
                Text(problem).font(.callout).foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder private func inputRow(_ current: UInt8) -> some View {
        if let pending = controls.pendingInput {
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Chuyển sang \(MonitorInput.name(pending))?", "Switch to \(MonitorInput.name(pending))?"))
                    .font(.body.weight(.semibold))
                Text(tr(
                    "Hình của máy Mac này có thể biến mất. Muốn quay lại, hãy dùng nút trên màn hình.",
                    "This Mac's picture may disappear. To come back, use the buttons on the monitor."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(tr("Huỷ", "Cancel")) { controls.cancelInput() }.buttonStyle(QuietButtonStyle())
                    Button(tr("Chuyển", "Switch")) { controls.confirmInput() }.buttonStyle(MainButtonStyle())
                }
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "cable.connector").frame(width: 18).foregroundStyle(.secondary)
                Text(tr("Cổng vào", "Input")).font(.callout)
                Spacer()
                Menu(MonitorInput.name(current)) {
                    ForEach(controls.inputs, id: \.self) { code in
                        Button(MonitorInput.name(code)) { controls.askForInput(code) }.disabled(code == current)
                    }
                    if controls.isInputListGuessed {
                        Divider()
                        Text(tr("Màn không cho biết có những cổng nào", "The monitor does not list its inputs"))
                    }
                }
                .fixedSize()
            }
        }
    }
}

private struct LevelRow: View {
    let title: String
    let symbol: String
    let value: Double
    let maximum: Double
    let set: @MainActor (Double) -> Void

    init(_ title: String, _ symbol: String, _ value: Double, maximum: Double = 1, set: @escaping @MainActor (Double) -> Void) {
        self.title = title
        self.symbol = symbol
        self.value = value
        self.maximum = maximum
        self.set = set
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary)
                Text(title)
                Spacer()
                Text("\(Int((value * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.callout)
            Slider(value: Binding(get: { value }, set: set), in: 0...maximum)
                .controlSize(.small)
                .accessibilityLabel(title)
        }
    }
}

// MARK: Countdown

struct ConfirmControls: View {
    var model: AppModel

    var body: some View {
        let left = model.secondsLeft ?? 0
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Tự trả lại sau \(left) giây", "Goes back in \(left) s")).font(.callout).monospacedDigit()
            ProgressView(value: Double(left), total: TrialMachine.countdown).tint(Style.accent)
            HStack {
                Button(tr("Trả lại", "Go back")) { model.cancelTrial() }.buttonStyle(QuietButtonStyle())
                Button(tr("Giữ", "Keep")) { model.keep() }.buttonStyle(MainButtonStyle())
            }
        }
    }
}

struct ConfirmView: View {
    var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Giữ cách hiển thị này?", "Keep this display setup?")).font(.title3.weight(.semibold))
            if let config = model.activeConfig {
                Text(config.label).font(.body.weight(.medium)).monospacedDigit()
            }
            Text(tr(
                "Nếu hình bị lỗi thì không cần làm gì, màn hình sẽ tự về như cũ.",
                "If the picture looks wrong, do nothing. The display goes back by itself."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ConfirmControls(model: model)
        }
        .padding(20)
        .frame(width: 330, alignment: .leading)
    }
}

/// Shown when another display app starts while HiDPI is on. Stays until answered.
struct ConflictView: View {
    var model: AppModel
    let app: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("\(app) cũng điều khiển màn hình", "\(app) also controls displays")).font(.title3.weight(.semibold))
            Text(AppModel.conflictMessage(app, isOn: true))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("Để nguyên", "Leave as is")) { model.dismissConflict() }.buttonStyle(QuietButtonStyle())
                Button(tr("Tắt HiDPI", "Turn HiDPI off")) { model.stop() }.buttonStyle(MainButtonStyle())
            }
        }
        .padding(20)
        .frame(width: 360, alignment: .leading)
    }
}

struct NewsView: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: MenuIcon.on).foregroundStyle(Style.accent)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 360, alignment: .leading)
    }
}

private struct NoDisplay: View {
    var body: some View {
        Card {
            Text(tr("Cắm một màn hình ngoài để bắt đầu.", "Connect an external display to begin.")).font(.body.weight(.medium))
            Text(tr("Sharply không thay đổi màn hình tích hợp.", "Sharply does not change the built-in display."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

private struct Progress: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
    }
}

/// Reports when the menu window is really on screen. `onAppear` is not reliable for that,
/// because SwiftUI may keep the menu's view alive after it closes.
private struct VisibilityReader: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> Reader { Reader(onChange: onChange) }
    func updateNSView(_ view: Reader, context: Context) {}

    final class Reader: NSView {
        private let onChange: @MainActor (Bool) -> Void

        init(onChange: @escaping @MainActor (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let window else { return }
            center.addObserver(
                self, selector: #selector(report),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
            report()
        }

        @objc private func report() {
            let visible = window?.occlusionState.contains(.visible) ?? false
            // Later, not now: this can be called while SwiftUI is updating views.
            DispatchQueue.main.async { [onChange] in onChange(visible) }
        }
    }
}
