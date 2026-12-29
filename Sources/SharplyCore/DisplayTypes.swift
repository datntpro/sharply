import CoreGraphics

public typealias DisplayID = UInt32

public struct PixelSize: Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
    }

    public var doubled: PixelSize { PixelSize(width * 2, height * 2) }
    public var label: String { "\(width) × \(height)" }
}

public struct DisplayMode: Hashable, Sendable {
    public let id: Int32
    /// Size in points, what apps lay out against.
    public let size: PixelSize
    /// Size of the frame buffer.
    public let pixels: PixelSize
    public let refreshRate: Double
    public let isNative: Bool

    public init(id: Int32, size: PixelSize, pixels: PixelSize, refreshRate: Double, isNative: Bool = false) {
        self.id = id
        self.size = size
        self.pixels = pixels
        self.refreshRate = refreshRate
        self.isNative = isNative
    }

    public var isHiDPI: Bool { pixels.width > size.width }

    /// Same picture on screen, even if the system handed out another mode number.
    public func looksLike(_ other: DisplayMode) -> Bool {
        size == other.size && pixels == other.pixels && abs(refreshRate - other.refreshRate) < 0.5
    }
}

public struct DisplayInfo: Equatable, Sendable {
    public let id: DisplayID
    /// Names the physical display. Unlike `id`, it stays the same after sleep or replugging.
    public let key: String
    public let name: String
    public let isBuiltIn: Bool
    public let isInMirrorSet: Bool
    /// The display this one copies, if any.
    public let mirrorSource: DisplayID?
    public let bounds: CGRect
    public let sizeInMillimeters: CGSize
    public let mode: DisplayMode?

    public init(
        id: DisplayID, key: String, name: String, isBuiltIn: Bool, isInMirrorSet: Bool, mirrorSource: DisplayID?,
        bounds: CGRect, sizeInMillimeters: CGSize, mode: DisplayMode?
    ) {
        self.id = id
        self.key = key
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.isInMirrorSet = isInMirrorSet
        self.mirrorSource = mirrorSource
        self.bounds = bounds
        self.sizeInMillimeters = sizeInMillimeters
        self.mode = mode
    }
}

public struct VirtualDisplaySpec: Equatable, Sendable {
    public let size: PixelSize
    public let refreshRate: Double
    public let sizeInMillimeters: CGSize
    public let colors: ColorPrimaries
}

public enum DisplayChange: Equatable, Sendable {
    case setMode(DisplayID, DisplayMode)
    case mirror(DisplayID, of: DisplayID)
    case stopMirroring(DisplayID)
    case move(DisplayID, x: Int, y: Int)
}

/// Everything the app needs from the system. The real one calls CoreGraphics, tests use a fake.
@MainActor
public protocol DisplaySystem: AnyObject {
    func displays() -> [DisplayInfo]
    func modes(of display: DisplayID) -> [DisplayMode]
    /// Nil if the display does not say.
    func colors(of display: DisplayID) -> ColorPrimaries?
    func createVirtualDisplay(_ spec: VirtualDisplaySpec) throws -> DisplayID
    func destroyVirtualDisplay()
    /// Applies all changes in one transaction that lasts only as long as the app does.
    func apply(_ changes: [DisplayChange]) throws
}
