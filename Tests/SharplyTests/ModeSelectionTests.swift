import SharplyCore
import XCTest

@MainActor
final class ModeSelectionTests: XCTestCase {
    private let modes = FakeDisplaySystem.panelModes
    private let panel = PixelSize(3440, 1440)

    func testUltrawideSizes() {
        XCTAssertEqual(ModeSelection.sizes(for: panel), [
            PixelSize(3440, 1440), PixelSize(3008, 1260), PixelSize(2752, 1152), PixelSize(2580, 1080),
        ])
        XCTAssertEqual(panel.doubled, PixelSize(6880, 2880))
    }

    func testSizesKeepTheShapeOfCommonPanels() {
        for panel in [PixelSize(3440, 1440), PixelSize(2560, 1440), PixelSize(3840, 2160), PixelSize(1920, 1200), PixelSize(5120, 1440)] {
            let shape = Double(panel.width) / Double(panel.height)
            for size in ModeSelection.sizes(for: panel) {
                XCTAssertEqual(Double(size.width) / Double(size.height), shape, accuracy: shape * 0.005, "\(size)")
                XCTAssertLessThanOrEqual(size.width, panel.width)
            }
        }
    }

    func testSliderHasEveryRecommendedSizeInOrder() {
        let sizes = ModeSelection.sliderSizes(for: panel)
        XCTAssertEqual(sizes.first, PixelSize(1720, 720))
        XCTAssertEqual(sizes.last, panel)
        XCTAssertEqual(sizes, sizes.sorted { $0.width < $1.width })
        XCTAssertTrue(Set(ModeSelection.sizes(for: panel)).isSubset(of: sizes))
        for panel in [panel, PixelSize(2560, 1440), PixelSize(3840, 2160), PixelSize(1920, 1080), PixelSize(1280, 800)] {
            let sizes = ModeSelection.sliderSizes(for: panel)
            XCTAssertGreaterThan(sizes.count, 3)
            for size in sizes {
                XCTAssertEqual([size.width % 4, size.height % 4], [0, 0])
                XCTAssertGreaterThanOrEqual(size.height, 600)
            }
        }
    }

    func testStartsModerately() {
        XCTAssertEqual(ModeSelection.startingSize(in: ModeSelection.sliderSizes(for: panel)), PixelSize(2752, 1152))
        XCTAssertEqual(ModeSelection.startingSize(in: ModeSelection.sliderSizes(for: PixelSize(3840, 2160))), PixelSize(3072, 1728))
        XCTAssertNil(ModeSelection.startingSize(in: []))
        XCTAssertEqual(ModeSelection.startingRate(in: [180, 165, 144, 120, 100, 60]), 60)
        XCTAssertEqual(ModeSelection.startingRate(in: [59.94, 50, 30]), 59.94)
        XCTAssertEqual(ModeSelection.startingRate(in: [144, 75]), 75)
    }

    func testHeavySetups() {
        func isHeavy(_ width: Int, _ height: Int, _ rate: Double) -> Bool {
            ModeSelection.isHeavy(HiDPIConfig(PixelSize(width, height), rate))
        }
        XCTAssertFalse(isHeavy(2752, 1152, 60))
        XCTAssertFalse(isHeavy(3008, 1260, 60))
        XCTAssertTrue(isHeavy(2752, 1152, 180))
        XCTAssertTrue(isHeavy(3440, 1440, 60))
        XCTAssertTrue(isHeavy(3440, 1440, 180))
    }

    func testPanelSizePrefersNativeOverLargerModes() {
        let bigger = DisplayMode(id: 99, size: PixelSize(3840, 2160), pixels: PixelSize(3840, 2160), refreshRate: 60)
        XCTAssertEqual(ModeSelection.panelSize(in: modes + [bigger]), panel)
        XCTAssertEqual(ModeSelection.panelSize(in: [bigger]), PixelSize(3840, 2160))
        XCTAssertNil(ModeSelection.panelSize(in: []))
    }

    func testRefreshRatesFastestFirst() {
        XCTAssertEqual(ModeSelection.refreshRates(in: modes, panel: panel), [180, 120, 60])
    }

    func testPanelModeIsNative1x() {
        let mode = ModeSelection.panelMode(in: modes, panel: panel, refreshRate: 180)
        XCTAssertEqual(mode?.id, 10)
        XCTAssertEqual(ModeSelection.panelMode(in: modes, panel: panel, refreshRate: 119.88)?.refreshRate, 120)
    }

    func testHiDPIModeNeverFallsBackTo1x() {
        let size = PixelSize(2580, 1080)
        let plain = DisplayMode(id: 1, size: size, pixels: size, refreshRate: 180)
        let slow = DisplayMode(id: 2, size: size, pixels: size.doubled, refreshRate: 60)
        XCTAssertNil(ModeSelection.hiDPIMode(in: [plain], size: size, refreshRate: 180))
        XCTAssertEqual(ModeSelection.hiDPIMode(in: [plain, slow], size: size, refreshRate: 180), slow)
    }

    func testOriginKeepsTouchingTheMainDisplay() {
        let size = PixelSize(2580, 1080)
        let right = ModeSelection.origin(replacing: CGRect(x: 1512, y: -100, width: 3440, height: 1440), with: size)
        XCTAssertEqual([right.x, right.y], [1512, -100])
        let left = ModeSelection.origin(replacing: CGRect(x: -3440, y: 0, width: 3440, height: 1440), with: size)
        XCTAssertEqual([left.x, left.y], [-2580, 0])
        let above = ModeSelection.origin(replacing: CGRect(x: 0, y: -1440, width: 3440, height: 1440), with: size)
        XCTAssertEqual([above.x, above.y], [0, -1080])
    }

    func testRateLabel() {
        XCTAssertEqual(ModeSelection.rateLabel(180), "180 Hz")
        XCTAssertEqual(ModeSelection.rateLabel(59.94), "59.94 Hz")
        Language.$override.withValue(.vietnamese) { XCTAssertEqual(ModeSelection.rateLabel(0), "không rõ Hz") }
        Language.$override.withValue(.english) { XCTAssertEqual(ModeSelection.rateLabel(0), "unknown Hz") }
    }

    func testRateReadingNamesTheMonitorOnlyWhenItDiffers() {
        XCTAssertEqual(ModeSelection.rateReading(picture: 180, monitor: 180), "180 Hz")
        XCTAssertEqual(ModeSelection.rateReading(picture: 60, monitor: nil), "60 Hz")
        let differing = ModeSelection.rateReading(picture: 60, monitor: 180)
        XCTAssertTrue(differing.hasPrefix("60 Hz (") && differing.contains("180 Hz"), differing)
    }
}
