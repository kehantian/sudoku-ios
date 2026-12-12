import Foundation

/// Appearance chosen in the settings sheet.
public enum AppearanceSetting: String, Codable, Sendable, CaseIterable {
    case system
    case light
    case dark
}

/// Persisted settings (`settings.json`).
///
/// v0.1 wrote four keys (`highlightErrors`, `lastMode`, `classicCustom`, `killerCustom`). Decoding is
/// per field: a missing or unreadable field takes its default and never discards the others. `idleHint` (APP-18,
/// 自动提示) is additive: files without it decode as on, so the schema version stays 2. `iCloudSync` (sync plan B2,
/// B5, K4: the per-device sync switch, itself never synced, K5) is additive the same way: files without it decode
/// as on. `minefieldCustom` and `minefieldIntroSeen` (minefield M5b, plan §6.3) are additive the same way: files
/// without them decode as `MinefieldCustom()` and false, and `lastMode` may be "minefield" (an older build reads that
/// as classic and drops the two new keys when it rewrites the file, plan §6.5).
public struct SettingsData: Codable, Hashable, Sendable {
    public static let currentVersion: Int = 2

    public var schemaVersion: Int
    public var highlightErrors: Bool
    public var lastMode: GameMode
    public var classicCustom: ClassicCustom
    public var killerCustom: KillerCustom
    public var showTimer: Bool
    public var haptics: Bool
    public var appearance: AppearanceSetting
    public var idleHint: Bool
    /// 「iCloud 同步」: this device syncs its games and progress. Sync turns it off itself when the account changes or
    /// the app's iCloud data is deleted (B4).
    public var iCloudSync: Bool
    /// The last custom minefield difficulty of the custom panel (as `classicCustom` / `killerCustom`).
    public var minefieldCustom: MinefieldCustom
    /// The one-time minefield introduction has been shown (plan §5, M8).
    public var minefieldIntroSeen: Bool

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case highlightErrors
        case lastMode
        case classicCustom
        case killerCustom
        case showTimer
        case haptics
        case appearance
        case idleHint
        case iCloudSync
        case minefieldCustom
        case minefieldIntroSeen
    }

    public init(schemaVersion: Int = SettingsData.currentVersion,
                highlightErrors: Bool = true,
                lastMode: GameMode = GameMode.classic,
                classicCustom: ClassicCustom = ClassicCustom(),
                killerCustom: KillerCustom = KillerCustom(),
                showTimer: Bool = true,
                haptics: Bool = true,
                appearance: AppearanceSetting = AppearanceSetting.system,
                idleHint: Bool = true,
                iCloudSync: Bool = true,
                minefieldCustom: MinefieldCustom = MinefieldCustom(),
                minefieldIntroSeen: Bool = false) {
        self.schemaVersion = schemaVersion
        self.highlightErrors = highlightErrors
        self.lastMode = lastMode
        self.classicCustom = classicCustom
        self.killerCustom = killerCustom
        self.showTimer = showTimer
        self.haptics = haptics
        self.appearance = appearance
        self.idleHint = idleHint
        self.iCloudSync = iCloudSync
        self.minefieldCustom = minefieldCustom
        self.minefieldIntroSeen = minefieldIntroSeen
    }

    public static let defaults: SettingsData = SettingsData()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SettingsData.defaults
        // A file without the key was written by v0.1.
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        self.highlightErrors = (try? c.decodeIfPresent(Bool.self, forKey: .highlightErrors)) ?? d.highlightErrors
        self.lastMode = (try? c.decodeIfPresent(GameMode.self, forKey: .lastMode)) ?? d.lastMode
        self.classicCustom = (try? c.decodeIfPresent(ClassicCustom.self, forKey: .classicCustom)) ?? d.classicCustom
        self.killerCustom = (try? c.decodeIfPresent(KillerCustom.self, forKey: .killerCustom)) ?? d.killerCustom
        self.showTimer = (try? c.decodeIfPresent(Bool.self, forKey: .showTimer)) ?? d.showTimer
        self.haptics = (try? c.decodeIfPresent(Bool.self, forKey: .haptics)) ?? d.haptics
        self.appearance = (try? c.decodeIfPresent(AppearanceSetting.self, forKey: .appearance)) ?? d.appearance
        self.idleHint = (try? c.decodeIfPresent(Bool.self, forKey: .idleHint)) ?? d.idleHint
        self.iCloudSync = (try? c.decodeIfPresent(Bool.self, forKey: .iCloudSync)) ?? d.iCloudSync
        self.minefieldCustom = (try? c.decodeIfPresent(MinefieldCustom.self, forKey: .minefieldCustom))
            ?? d.minefieldCustom
        self.minefieldIntroSeen = (try? c.decodeIfPresent(Bool.self, forKey: .minefieldIntroSeen))
            ?? d.minefieldIntroSeen
    }

    /// nil if the data is not a JSON object.
    public static func decode(_ data: Data) -> SettingsData? {
        return try? JSONDecoder().decode(SettingsData.self, from: data)
    }

    /// Sorted-keys JSON.
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }
}
