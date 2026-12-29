import SharplyCore
import SwiftUI

struct MenuView: View {
    @Bindable var model: AppModel
    var quit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Sharply", systemImage: "textformat.size").font(.headline)
                Spacer()
                Text("Bản thử").font(.caption).foregroundStyle(.secondary)
            }

            if let reason = model.unavailableReason {
                Notice(text: reason, symbol: "xmark.octagon.fill", color: .red)
            }
            if let app = model.conflict {
                Notice(
                    text: "\(app) đang chạy và cũng điều khiển màn hình. Hãy thoát app đó rồi mới bật thử.",
                    symbol: "exclamationmark.triangle.fill", color: .orange)
            }
            if let message = model.machine.message {
                Notice(text: message, symbol: "info.circle.fill", color: .blue)
            }

            if model.externals.isEmpty {
                Text("Chưa thấy màn hình ngoài nào.").foregroundStyle(.secondary)
            } else {
                choices.disabled(!model.isIdle)
                Divider()
                readings
                Divider()
                actions
            }

            HStack {
                Spacer()
                Button("Thoát Sharply", action: quit).buttonStyle(.link)
            }
        }
        .padding(14)
        .frame(width: 350)
        .background(VisibilityReader { model.menuVisibilityChanged($0) })
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Màn hình", selection: $model.selectedID) {
                ForEach(model.externals, id: \.id) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker("Cỡ hiển thị", selection: $model.selectedSize) {
                ForEach(model.sizes, id: \.self) { size in
                    Text("\(size.label) (khung \(size.doubled.label))").tag(Optional(size))
                }
            }
            Picker("Tần số quét", selection: $model.selectedRate) {
                ForEach(model.rates, id: \.self) { Text(ModeSelection.rateLabel($0)).tag(Optional($0)) }
            }
        }
    }

    private var readings: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Đang chạy").font(.subheadline.bold())
            Reading("Độ phân giải", model.live.content?.size.label)
            Reading("Khung hình", model.live.content.map { "\($0.pixels.label)\($0.isHiDPI ? " · HiDPI" : "")" })
            Reading("Tần số khung", model.live.content.map { ModeSelection.rateLabel($0.refreshRate) })
            Reading("Màn thật", model.live.panel.map {
                "\($0.pixels.label) · \(ModeSelection.rateLabel($0.refreshRate))"
            })
            Reading("Nhịp đo được", model.measuredRate.map { String(format: "%.0f khung/giây", $0) } ?? "đang đo…")
        }
    }

    @ViewBuilder private var actions: some View {
        switch model.state {
        case .idle:
            Button("Bật thử") { model.start() }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canStart)
        case .applying:
            Progress(text: "Đang bật…")
        case .confirming:
            ConfirmControls(model: model)
        case .kept:
            Button("Tắt") { model.stop() }
        case .restoring:
            Progress(text: "Đang trả lại như cũ…")
        case .stuck:
            Button("Trả lại lần nữa") { model.stop() }
        }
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

struct ConfirmControls: View {
    var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tự trả lại sau \(model.secondsLeft ?? 0) giây").monospacedDigit()
            HStack {
                Button("Giữ") { model.keep() }.buttonStyle(.borderedProminent)
                Button("Tắt") { model.stop() }
            }
        }
    }
}

struct ConfirmView: View {
    var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Giữ cách hiển thị này?").font(.headline)
            Text("Nếu hình bị lỗi thì không cần làm gì, màn hình sẽ tự về như cũ.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ConfirmControls(model: model)
        }
        .padding(18)
        .frame(width: 320, alignment: .leading)
    }
}

private struct Reading: View {
    let title: String
    let value: String?

    init(_ title: String, _ value: String?) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value ?? "không đọc được").monospacedDigit()
        }
        .font(.callout)
    }
}

private struct Progress: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text)
        }
    }
}

private struct Notice: View {
    let text: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}
