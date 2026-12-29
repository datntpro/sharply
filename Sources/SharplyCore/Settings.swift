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
    /// Extra software dimming. Nil means none.
    public var dimming: Double?

    public static let favoriteLimit = 8

    public init(name: String) { self.name = name }

    public mutating func keep(_ config: HiDPIConfig) {
        kept = config
        trusted.insert(config)
        isOn = true
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = values.lenient(String.self, .name) ?? tr("Màn hình", "Display")
        kept = values.lenient(HiDPIConfig.self, .kept)
        isOn = values.lenient(Bool.self, .isOn) ?? false
        trusted = Set(values.lenient([Lenient<HiDPIConfig>].self, .trusted)?.compactMap(\.value) ?? [])
        favorites = values.lenient([Lenient<HiDPIConfig>].self, .favorites)?.compactMap(\.value) ?? []
        dimming = values.lenient(Double.self, .dimming).map(Dimming.clamp)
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
    /// The display HiDPI is being used on right now. Still present at launch only if the previous run
    /// ended without putting that display back.
    public var unfinishedDisplay: String?

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        displays = values.lenient([String: Lenient<DisplayProfile>].self, .displays)?.compactMapValues(\.value) ?? [:]
        if let saved = values.lenient([String: Lenient<Shortcut>].self, .shortcuts) {
            // A missing shortcut was removed on purpose; a damaged one goes back to its default.
            shortcuts = saved.reduce(into: [:]) { $0[$1.key] = $1.value.value ?? Shortcut.defaults[$1.key] }
        }
        reappliesAutomatically = values.lenient(Bool.self, .reappliesAutomatically) ?? true
        unfinishedDisplay = values.lenient(String.self, .unfinishedDisplay)
    }

    /// Reads whatever can be read. `isDamaged` tells whether something had to be left out;
    /// parts that are merely absent, as in settings from an older version, do not count.
    static func read(_ data: Data) -> (settings: AppSettings, isDamaged: Bool) {
        let damage = Damage()
        let decoder = JSONDecoder()
        decoder.userInfo[.damage] = damage
        guard let settings = try? decoder.decode(AppSettings.self, from: data) else { return (AppSettings(), true) }
        return (settings, damage.isFound)
    }
}

/// Notes that a value could not be read. Lives only during one synchronous decoding.
private final class Damage: @unchecked Sendable { var isFound = false }

extension CodingUserInfoKey {
    fileprivate static let damage = CodingUserInfoKey(rawValue: "damage")!
}

/// A value that becomes nil instead of making everything around it unreadable.
private struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
        if value == nil { (decoder.userInfo[.damage] as? Damage)?.isFound = true }
    }
}

extension KeyedDecodingContainer {
    fileprivate func lenient<Value: Decodable>(_ type: Value.Type, _ key: Key) -> Value? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        return (try? decode(Lenient<Value>.self, forKey: key))?.value
    }
}

/// Holds the settings and writes every change out at once, so a crash never loses one.
@MainActor
@Observable
public final class SettingsStore {
    public private(set) var settings: AppSettings
    @ObservationIgnored private let save: (Data) -> Void

    /// Without arguments the settings live in memory only, which is what tests want.
    /// `backUp` receives damaged data before anything can overwrite it.
    public init(
        load: () -> Data? = { nil }, save: @escaping (Data) -> Void = { _ in }, backUp: (Data) -> Void = { _ in }
    ) {
        self.save = save
        guard let data = load() else {
            settings = AppSettings()
            return
        }
        let (settings, isDamaged) = AppSettings.read(data)
        self.settings = settings
        if isDamaged { backUp(data) }
    }

    public convenience init(defaults: UserDefaults, key: String = "settings") {
        self.init(load: { defaults.data(forKey: key) }, save: {
            defaults.set($0, forKey: key)
            defaults.synchronize()
        }, backUp: { defaults.set($0, forKey: key + ".damaged") })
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
