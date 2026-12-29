import CoreGraphics
import SharplyCore
import XCTest

@MainActor
final class ColorTests: XCTestCase {
    private func primaries(_ name: CFString) throws -> ColorPrimaries {
        let data = try XCTUnwrap(CGColorSpace(name: name)?.copyICCData()) as Data
        return try XCTUnwrap(ColorPrimaries(iccProfile: data))
    }

    private func assertClose(_ a: ColorPrimaries, _ b: ColorPrimaries, line: UInt = #line) {
        for (p, q) in [(a.red, b.red), (a.green, b.green), (a.blue, b.blue), (a.white, b.white)] {
            XCTAssertEqual(p.x, q.x, accuracy: 0.004, line: line)
            XCTAssertEqual(p.y, q.y, accuracy: 0.004, line: line)
        }
    }

    func testReadsKnownProfiles() throws {
        assertClose(try primaries(CGColorSpace.sRGB), .sRGB)
        assertClose(try primaries(CGColorSpace.displayP3), ColorPrimaries(
            red: CGPoint(x: 0.680, y: 0.320), green: CGPoint(x: 0.265, y: 0.690),
            blue: CGPoint(x: 0.150, y: 0.060), white: CGPoint(x: 0.3127, y: 0.3290)))
    }

    func testRejectsWhatIsNotAnRGBDisplayProfile() throws {
        XCTAssertNil(ColorPrimaries(iccProfile: Data()))
        XCTAssertNil(ColorPrimaries(iccProfile: Data(repeating: 0xFF, count: 400)))
        let gray = try XCTUnwrap(CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)?.copyICCData()) as Data
        XCTAssertNil(ColorPrimaries(iccProfile: gray))
        let good = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData()) as Data
        for length in stride(from: 0, to: good.count, by: 7) { _ = ColorPrimaries(iccProfile: good.prefix(length)) }
    }

    func testVirtualDisplayTakesTheMonitorsColors() async throws {
        let wide = try primaries(CGColorSpace.displayP3)
        for (colors, expected) in [(wide, wide), (nil, ColorPrimaries.sRGB)] {
            let system = FakeDisplaySystem()
            system.colors = colors
            let session = MirrorSession(system: system, attempts: 2, pause: {})
            try await session.enable(target: FakeDisplaySystem.ultrawide, size: PixelSize(2752, 1152), refreshRate: 180)
            XCTAssertEqual(system.spec?.colors, expected)
        }
    }
}
