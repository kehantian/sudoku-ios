import Foundation

/// Why sync turned itself off (sync plan B4). Only the user turning sync on again (`SyncState.resetForEnable`)
/// clears it.
public enum SyncHalt: String, Codable, Hashable, Sendable {
    /// The iCloud account is not the one this device last synced with.
    case accountChanged
    /// The zone is gone: the user deleted the app's iCloud data.
    case zoneDeleted
}

/// What a device keeps between sync passes (`sync/state.json`, Y2 redesign §3.6). Never uploaded.
///
/// Nothing about the server is stored here: no change token, no tags, no pending keys, no tombstones. Every pass
/// reads the whole zone, so an interrupted pass leaves nothing to repair.
///
/// For the app (Y3): a state file that is unreadable or newer (`decode` returns nil) is not a fresh state — it may
/// hide a halt, so that session does not sync (K20).
public struct SyncState: Codable, Hashable, Sendable {
    public static let currentVersion: Int = 1

    public var schemaVersion: Int
    /// Hash of the account this device syncs with (nil before the first pass, and after `resetForEnable`).
    public var userHash: String?
    /// True once a pass has fetched (and, if needed, created) the zone. A missing zone after that is a halt, not a
    /// first sync.
    public var hasSynced: Bool
    public var halt: SyncHalt?

    public init(userHash: String? = nil, hasSynced: Bool = false, halt: SyncHalt? = nil) {
        self.schemaVersion = SyncState.currentVersion
        self.userHash = userHash
        self.hasSynced = hasSynced
        self.halt = halt
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, userHash, hasSynced, halt
    }

    /// Missing keys default; unknown keys are ignored; a wrong type or an unknown `halt` fails the whole file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? SyncState.currentVersion
        self.userHash = try c.decodeIfPresent(String.self, forKey: .userHash)
        self.hasSynced = try c.decodeIfPresent(Bool.self, forKey: .hasSynced) ?? false
        self.halt = try c.decodeIfPresent(SyncHalt.self, forKey: .halt)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encodeIfPresent(userHash, forKey: .userHash)
        try c.encode(hasSynced, forKey: .hasSynced)
        try c.encodeIfPresent(halt, forKey: .halt)
    }

    /// nil for corrupt data and for a `schemaVersion` newer than `currentVersion`.
    public static func decode(_ data: Data) -> SyncState? {
        guard let state = try? JSONDecoder().decode(SyncState.self, from: data) else { return nil }
        if state.schemaVersion > SyncState.currentVersion { return nil }
        return state
    }

    /// Sorted-keys JSON.
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    /// The user turned sync on (again): forget the account and the zone, and clear a halt. The next pass is a first
    /// sync that merges this device's data into whatever the account holds (creating the zone if needed).
    public mutating func resetForEnable() {
        userHash = nil
        hasSynced = false
        halt = nil
    }
}
