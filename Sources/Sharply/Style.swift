import AppKit
import SharplyCore
import SwiftUI

/// Sharply's look: one accent and quiet cards that work in light and dark.
enum Style {
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.27, green: 0.80, blue: 0.70, alpha: 1)
            : NSColor(srgbRed: 0.03, green: 0.47, blue: 0.42, alpha: 1)
    })
    /// Text on top of the accent.
    static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.02, green: 0.15, blue: 0.13, alpha: 1) : .white
    })
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct MainButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? Style.onAccent : Color.secondary)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(
                isEnabled ? AnyShapeStyle(Style.accent) : AnyShapeStyle(Color.primary.opacity(0.08)),
                in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
    }
}

/// A small choice in a row of choices.
struct Pill: View {
    let text: String
    let isSelected: Bool
    var fills = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(isSelected ? Style.onAccent : Color.primary)
                .padding(.horizontal, fills ? 2 : 9)
                .padding(.vertical, 4)
                .frame(maxWidth: fills ? .infinity : nil)
                .background(
                    isSelected ? AnyShapeStyle(Style.accent) : AnyShapeStyle(Color.primary.opacity(0.08)),
                    in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct Notice: View {
    let text: String
    let symbol: String
    let color: Color
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            if let dismiss {
                Spacer(minLength: 0)
                Button(action: dismiss) { Image(systemName: "xmark").font(.caption.bold()) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(tr("Ẩn thông báo", "Dismiss"))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// The menu bar symbol: a screen with a letter, filled while HiDPI is on.
enum MenuIcon {
    @MainActor static let off = make(filled: false)
    @MainActor static let on = make(filled: true)

    @MainActor private static func make(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            // A layer of its own, so cutting out the letter never cuts into what is behind the image.
            let context = NSGraphicsContext.current?.cgContext
            context?.beginTransparencyLayer(auxiliaryInfo: nil)
            defer { context?.endTransparencyLayer() }
            NSColor.black.set()
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.25, y: 3.75, width: 17.5, height: 11), xRadius: 2.5, yRadius: 2.5)
            screen.lineWidth = 1.5
            if filled { screen.fill() }
            screen.stroke()
            NSBezierPath(roundedRect: NSRect(x: 6, y: 0.5, width: 8, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()

            let font = NSFont.systemFont(ofSize: 10, weight: .heavy)
            let letter = NSAttributedString(string: "a", attributes: [.font: font])
            let width = letter.size().width
            // On the filled screen the letter is cut out.
            NSGraphicsContext.current?.compositingOperation = filled ? .destinationOut : .sourceOver
            letter.draw(with: NSRect(x: 10 - width / 2, y: 6.6, width: width + 1, height: 10), options: [])
            return true
        }
        image.isTemplate = true
        return image
    }
}
