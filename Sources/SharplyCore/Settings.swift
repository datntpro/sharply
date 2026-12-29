import Foundation
import Observation

/// One HiDPI setup: how much fits on the desktop, and how fast it refreshes.
public struct HiDPIConfig: Codable, Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let refreshRate: Double

    public init(_ size: PixelSize, _ refreshRate: Double) {
        width = size.width
        height = size.height
        self.refreshRate = refreshRate
    }

    public var size: PixelSize { PixelSize(width, height) }
    public var label: String { "\(size.label) · \(ModeSelection.rateLabel(refreshRate))" }
}

/// What Sharply remembers about one physical display.
public struct DisplayProfile: Codable, Equatable, Sendable {
    public var name: String
    /// The last setup the user kept. Nothing else is ever applied without a countdown.
    public var kept: HiDPIConfig?
    /// Whether HiDPI should come back by itself.
    public var isOn = false
    /// Every setup the user has kept on this display.
    public var trusted: Set<HiDPIConfig> = []
    public var favorites: [HiDPIConfig] = []

    public static let favoriteLimit = 8

    public init(name: String) { self.name = name }

    public mutating func keep(_ config: HiDPIConfig) {
        kept = config
        trusted.insert(config)
        isOn = true
    }

    /// Returns false when the list is full.
    public mutating func toggleFavorite(_ config: HiDPIConfig) -> Bool {
        if let index = favorites.firstIndex(of: config) {
            favorites.remove(at: index)
            return true
        }
        guard favorites.count < Self.favoriteLimit else { return false }
        favorites.append(config)
        favorites.sort { ($0.width, $0.refreshRate) < ($1.width, $1.refreshRate) }
        return true
    }

    /// The favorite after (or before) `current`, wrapping around. Starts at the first one.
    public func favorite(after current: HiDPIConfig?, step: Int) -> HiDPIConfig? {
        guard !favorites.isEmpty else { return nil }
        guard let current, let index = favorites.firstIndex(of: current) else {
            return step > 0 ? favorites.first : favorites.last
        }
        return favorites[(index + step + favorites.count) % favorites.count]
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var displays: [String: DisplayProfile] = [:]
    public var shortcuts = Shortcut.defaults
    /// Bring kept setups back after launch, sleep and replugging.
    public var reappliesAutomatically = true
    /// The display being set up automatically right now. Still present at launch only if the
    /// previous run ended badly while doing that.
    public var unfinishedDisplay: String?

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        displays = try values.decodeIfPresent([String: DisplayProfile].self, forKey: .displays) ?? [:]
        shortcuts = try values.decodeIfPresent([String: Shortcut].self, forKey: .shortcuts) ?? Shortcut.defaults
        reappliesAutomatically = try values.decodeIfPresent(Bool.self, forKey: .reappliesAutomatically) ?? true
        unfinishedDisplay = try values.decodeIfPresent(String.self, forKey: .unfinishedDisplay)
    }
}

/// Holds the settings and writes every change out at once, so a crash never loses one.
@MainActor
@Observable
public final class SettingsStore {
    public private(set) var settings: AppSettings
    @ObservationIgnored private let save: (Data) -> Void

    /// Without arguments the settings live in memory only, which is what tests want.
    public init(load: () -> Data? = { nil }, save: @escaping (Data) -> Void = { _ in }) {
        settings = load().flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
        self.save = save
    }

    public convenience init(defaults: UserDefaults, key: String = "settings") {
        self.init(load: { defaults.data(forKey: key) }, save: {
            defaults.set($0, forKey: key)
            defaults.synchronize()
        })
    }

    public func update(_ change: (inout AppSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        settings = next
        if let data = try? JSONEncoder().encode(next) { save(data) }
    }

    public func profile(_ key: String) -> DisplayProfile? { settings.displays[key] }

    public func updateProfile(of display: DisplayInfo, _ change: (inout DisplayProfile) -> Void) {
        update { settings in
            var profile = settings.displays[display.key] ?? DisplayProfile(name: display.name)
            profile.name = display.name
            change(&profile)
            settings.displays[display.key] = profile
        }
    }
}
