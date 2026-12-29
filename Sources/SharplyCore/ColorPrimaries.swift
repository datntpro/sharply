import CoreGraphics
import Foundation

/// The exact red, green, blue and white a display shows, as CIE xy coordinates.
public struct ColorPrimaries: Equatable, Sendable {
    public let red: CGPoint
    public let green: CGPoint
    public let blue: CGPoint
    public let white: CGPoint

    public init(red: CGPoint, green: CGPoint, blue: CGPoint, white: CGPoint) {
        self.red = red
        self.green = green
        self.blue = blue
        self.white = white
    }

    public static let sRGB = ColorPrimaries(
        red: CGPoint(x: 0.640, y: 0.330), green: CGPoint(x: 0.300, y: 0.600),
        blue: CGPoint(x: 0.150, y: 0.060), white: CGPoint(x: 0.3127, y: 0.3290))

    /// Reads them from a display's ICC profile. Returns nil for profiles without a plain RGB matrix,
    /// or with values no real display has.
    public init?(iccProfile data: Data) {
        let bytes = [UInt8](data)
        func number(_ offset: Int) -> Int? {
            guard offset >= 0, offset <= bytes.count - 4 else { return nil }
            return bytes[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        func code(_ text: String) -> Int { text.utf8.reduce(0) { $0 << 8 | Int($1) } }
        /// `count` fixed-point numbers of the tag, after its 8 byte header.
        func values(_ tag: String, _ count: Int) -> [Double]? {
            guard let tags = number(128), tags <= 200 else { return nil }
            for index in 0..<tags where number(132 + index * 12) == code(tag) {
                guard let start = number(136 + index * 12) else { return nil }
                let found = (0..<count).compactMap { number(start + 8 + $0 * 4) }
                return found.count == count ? found.map { Double(Int32(truncatingIfNeeded: $0)) / 65536 } : nil
            }
            return nil
        }
        guard let red = values("rXYZ", 3), let green = values("gXYZ", 3), let blue = values("bXYZ", 3) else { return nil }

        // Profiles store colors adapted to a D50 white. `chad` is the matrix that did it, so undo it.
        let adaptation = values("chad", 9) ?? Self.d65ToD50
        guard let undo = Self.inverse(adaptation) else { return nil }
        func point(_ color: [Double]) -> CGPoint? {
            let xyz = (0..<3).map { row in (0..<3).reduce(0) { $0 + undo[row * 3 + $1] * color[$1] } }
            let sum = xyz.reduce(0, +)
            guard sum > 0.0001 else { return nil }
            return CGPoint(x: xyz[0] / sum, y: xyz[1] / sum)
        }
        guard let r = point(red), let g = point(green), let b = point(blue),
              let w = point((0..<3).map { red[$0] + green[$0] + blue[$0] }) else { return nil }
        self.init(red: r, green: g, blue: b, white: w)
        guard isPlausible else { return nil }
    }

    private var isPlausible: Bool {
        let all = [red, green, blue, white]
        guard all.allSatisfy({ $0.x > 0 && $0.y > 0 && $0.x + $0.y < 1.01 }) else { return false }
        guard abs(white.x - 0.3127) < 0.06, abs(white.y - 0.329) < 0.06 else { return false }
        let area = abs((green.x - red.x) * (blue.y - red.y) - (blue.x - red.x) * (green.y - red.y)) / 2
        return area > 0.05 // sRGB is about 0.11.
    }

    /// Bradford adaptation, used by profiles that do not say.
    private static let d65ToD50 = [
        1.0479, 0.0229, -0.0502,
        0.0296, 0.9904, -0.0171,
        -0.0092, 0.0151, 0.7519,
    ]

    private static func inverse(_ m: [Double]) -> [Double]? {
        let a = m[4] * m[8] - m[5] * m[7], b = m[5] * m[6] - m[3] * m[8], c = m[3] * m[7] - m[4] * m[6]
        let determinant = m[0] * a + m[1] * b + m[2] * c
        guard abs(determinant) > 0.0001 else { return nil }
        return [
            a, m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
            b, m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
            c, m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3],
        ].map { $0 / determinant }
    }
}
