// Draws Resources/AppIcon.icns. Run from the repository folder: swift scripts/make-icon.swift
// The left half of the letter is coarse, the right half is smooth: what Sharply does to text.
import AppKit

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func bitmap(_ width: Int, _ height: Int, _ draw: () -> Void) -> NSBitmapImageRep {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return image
}

/// The outline of the letter, centered in the 1024-point icon.
let letter: NSBezierPath = {
    let font = NSFont.systemFont(ofSize: 800, weight: .heavy)
    let path = NSBezierPath()
    path.move(to: .zero)
    path.append(withCGGlyph: CGGlyph(font.glyph(withName: "a")), in: font)
    let box = path.bounds
    path.transform(using: AffineTransform(translationByX: 512 - box.midX, byY: 512 - box.midY))
    return path
}()

let cell: CGFloat = 46
let cells = Int(1024 / cell) + 1

func drawIcon() {
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x0A4F4A), ending: color(0x17A08E))!.draw(in: plate, angle: 60)

    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 512, height: 1024)).addClip()
    for row in 0..<cells {
        for column in 0..<cells {
            // Count how much of the cell the letter covers.
            let hits = (0..<16).filter { index in
                letter.contains(NSPoint(
                    x: (CGFloat(column) + (CGFloat(index % 4) + 0.5) / 4) * cell + 512 - CGFloat(Int(512 / cell)) * cell - cell,
                    y: (CGFloat(row) + (CGFloat(index / 4) + 0.5) / 4) * cell))
            }.count
            guard hits > 4 else { continue }
            color(0xBDF3E9).withAlphaComponent(hits > 11 ? 0.95 : 0.55).setFill()
            NSRect(
                x: CGFloat(column) * cell + 512 - CGFloat(Int(512 / cell)) * cell - cell,
                y: CGFloat(row) * cell, width: cell - 5, height: cell - 5).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: NSRect(x: 512, y: 0, width: 512, height: 1024)).addClip()
    NSColor.white.setFill()
    letter.fill()
    NSGraphicsContext.restoreGraphicsState()
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Sharply-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = bitmap(pixels, pixels) {
            NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
            drawIcon()
        }
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", folder.path, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
