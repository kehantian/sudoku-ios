import Foundation

/// Why sync turned itself off (sync plan B4). Only the user turning sync on again (`SyncState.resetForEnable`)
/// clears it.
public enum SyncHalt: String, Codable, Hashable, Sendable {
    /// The iCloud account is not the one this device last synced with.
    case accountChanged
    /// The zone is gone or was replaced: the user deleted the app's iCloud data.
    case zoneDeleted
}

/// What this device knows about one document on the server.
public struct SyncKnownDocument: Codable, Hashable, Sendable {
    /// The server's change tag of the copy described by `hash`.
    public var tag: Data?
    /// `SyncDocuments.fingerprint` of this build's own encoding of that copy's value.
    public var hash: String
    /// Fingerprint of this month's applied local history when all of it was covered by the server copy.
    var localHistoryHash: String?

    public init(tag: Data?, hash: String) {
        self.tag = tag
        self.hash = hash
    }
}

/// A remote save that won against the game on screen and waits until that screen is left (sync plan B2,
/// "the game on screen wins").
public struct SyncHeldDocument: Codable, Hashable, Sendable {
    public var payload: Data
    public var schema: Int
    public var tag: Data?

    public init(payload: Data, schema: Int, tag: Data?) {
        self.payload = payload
        self.schema = schema
        self.tag = tag
    }
}

/// Backup-eligible journal of displaced, unconfirmed local history (`sync-history-backlog.json`, sync plan B2).
/// Persisted before rewriting `history.json` so restoring a device backup (which excludes `sync/state.json`)
/// preserves rows until they are durable in local history or confirmed in a server month document.
public struct SyncHistoryJournal: Codable, Hashable, Sendable {
    public static let currentVersion: Int = 1
    public static let fileName: String = "sync-history-backlog.json"

    public var schemaVersion: Int
    public var records: [HistoryRecord]

    public init(records: [HistoryRecord] = []) {
        self.schemaVersion = SyncHistoryJournal.currentVersion
        self.records = SyncDocuments.canonicalHistory(records)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, records
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? SyncHistoryJournal.currentVersion
        let decoded = try c.decodeIfPresent([HistoryRecord].self, forKey: .records) ?? []
        self.records = SyncDocuments.canonicalHistory(decoded)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(records, forKey: .records)
    }

    /// nil for corrupt data and for a `schemaVersion` newer than `currentVersion`.
    public static func decode(_ data: Data) -> SyncHistoryJournal? {
        guard let journal = try? JSONDecoder().decode(SyncHistoryJournal.self, from: data) else { return nil }
        if journal.schemaVersion > SyncHistoryJournal.currentVersion { return nil }
        return journal
    }

    /// Sorted-keys JSON.
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    public var isEmpty: Bool {
        return records.isEmpty
    }
}

/// The sync bookkeeping of one device (`sync/state.json`, sync plan B2). Never uploaded.
///
/// For the app (Y3): persist pass bookkeeping with `SyncPassResult.stateForPersistence(current:)`;
/// a state file that is unreadable or newer (`decode` returns nil) is not a fresh state — it may hide a halt, so
/// that session does not sync.
public struct SyncState: Codable, Hashable, Sendable {
    public static let currentVersion: Int = 1

    public var schemaVersion: Int
    /// `SyncDocuments.currentSchema` of the build that last ran a pass. A newer build with blocked documents
    /// fetches everything again.
    public var documentSchema: Int
    /// Server change token of the last fetch; nil = fetch everything.
    public var token: Data?
    /// Identity of the server zone last fetched, independent of the change token.
    public private(set) var zoneIdentity: Data?
    /// Identifies the last local recovery request, even after its full fetch completes.
    private(set) var recoveryRequest: UUID?
    /// Changes on re-enable so a result from the previous session cannot restore its bookkeeping.
    private(set) var sessionID: UUID?
    /// Per-pass revision so a delayed result from an earlier pass cannot overwrite a newer pass's bookkeeping.
    var passRevision: UUID?
    /// By document key.
    public var known: [String: SyncKnownDocument]
    /// Document keys whose local value still has to be uploaded, sorted (informational: every pass recomputes it).
    public var pending: [String]
    /// Documents this build could not read: key → the document's schema. They are neither merged nor uploaded
    /// until the server's copy changes or a newer build runs.
    public var blocked: [String: Int]
    /// Document keys deferred for a structurally valid future timestamp → earliest unix seconds to refetch.
    public var futureRetryAt: [String: Int]
    /// By document key.
    public var held: [String: SyncHeldDocument]
    /// Slot key → unix seconds when the slot was emptied.
    public var tombstones: [String: Int]
    /// Slot keys whose sync was suspended after timestamp exhaustion; gameplay continues saving them locally.
    public private(set) var suspendedSlots: Set<String>
    /// Zone identity where `suspendedSlots` were observed, preserved across re-enable for the same zone.
    private(set) var suspendedZoneIdentity: Data?
    /// Last readable server copy of the `infinite` document, used as the baseline for uploads.
    var serverInfinite: InfiniteProgress?
    /// Local history displaced by the retention cap before the server confirmed it.
    public var historyBacklog: [HistoryRecord]
    /// Hash of the account this device syncs with.
    public var userHash: String?
    public var halt: SyncHalt?
    /// Unix seconds before which no pass runs (a server retry-after).
    public var retryNotBefore: Int?
    /// Survives a cleared token and a zone with no documents.
    private var hasFetchedZone: Bool

    public init() {
        self.schemaVersion = SyncState.currentVersion
        self.documentSchema = SyncDocuments.currentSchema
        self.token = nil
        self.zoneIdentity = nil
        self.recoveryRequest = nil
        self.sessionID = nil
        self.passRevision = nil
        self.known = [:]
        self.pending = []
        self.blocked = [:]
        self.futureRetryAt = [:]
        self.held = [:]
        self.tombstones = [:]
        self.suspendedSlots = []
        self.suspendedZoneIdentity = nil
        self.serverInfinite = nil
        self.historyBacklog = []
        self.userHash = nil
        self.halt = nil
        self.retryNotBefore = nil
        self.hasFetchedZone = false
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, documentSchema, token, known, pending, blocked, futureRetryAt, held, tombstones, userHash
        case halt, retryNotBefore, hasFetchedZone, historyBacklog, zoneIdentity, recoveryRequest, sessionID
        case passRevision, suspendedSlots, suspendedZoneIdentity, serverInfinite
    }

    /// Missing keys default; a wrong type or an unknown `halt` fails the whole file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? SyncState.currentVersion
        self.documentSchema = try c.decodeIfPresent(Int.self, forKey: .documentSchema) ?? SyncDocuments.currentSchema
        self.token = try c.decodeIfPresent(Data.self, forKey: .token)
        self.zoneIdentity = try c.decodeIfPresent(Data.self, forKey: .zoneIdentity)
        self.recoveryRequest = try c.decodeIfPresent(UUID.self, forKey: .recoveryRequest)
        self.sessionID = try c.decodeIfPresent(UUID.self, forKey: .sessionID)
        self.passRevision = try c.decodeIfPresent(UUID.self, forKey: .passRevision)
        self.known = try c.decodeIfPresent([String: SyncKnownDocument].self, forKey: .known) ?? [:]
        self.pending = try c.decodeIfPresent([String].self, forKey: .pending) ?? []
        self.blocked = try c.decodeIfPresent([String: Int].self, forKey: .blocked) ?? [:]
        self.futureRetryAt = try c.decodeIfPresent([String: Int].self, forKey: .futureRetryAt) ?? [:]
        self.held = try c.decodeIfPresent([String: SyncHeldDocument].self, forKey: .held) ?? [:]
        self.tombstones = try c.decodeIfPresent([String: Int].self, forKey: .tombstones) ?? [:]
        self.suspendedSlots = Set(try c.decodeIfPresent([String].self, forKey: .suspendedSlots) ?? [])
        self.suspendedZoneIdentity = try c.decodeIfPresent(Data.self, forKey: .suspendedZoneIdentity)
        self.serverInfinite = try c.decodeIfPresent(InfiniteProgress.self, forKey: .serverInfinite)
        self.historyBacklog = try c.decodeIfPresent([HistoryRecord].self, forKey: .historyBacklog) ?? []
        self.userHash = try c.decodeIfPresent(String.self, forKey: .userHash)
        self.halt = try c.decodeIfPresent(SyncHalt.self, forKey: .halt)
        self.retryNotBefore = try c.decodeIfPresent(Int.self, forKey: .retryNotBefore)
        self.hasFetchedZone = try c.decodeIfPresent(Bool.self, forKey: .hasFetchedZone) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(documentSchema, forKey: .documentSchema)
        try c.encodeIfPresent(token, forKey: .token)
        try c.encodeIfPresent(zoneIdentity, forKey: .zoneIdentity)
        try c.encodeIfPresent(recoveryRequest, forKey: .recoveryRequest)
        try c.encodeIfPresent(sessionID, forKey: .sessionID)
        try c.encodeIfPresent(passRevision, forKey: .passRevision)
        try c.encode(known, forKey: .known)
        try c.encode(pending, forKey: .pending)
        try c.encode(blocked, forKey: .blocked)
        if !futureRetryAt.isEmpty {
            try c.encode(futureRetryAt, forKey: .futureRetryAt)
        }
        try c.encode(held, forKey: .held)
        try c.encode(tombstones, forKey: .tombstones)
        if !suspendedSlots.isEmpty {
            try c.encode(suspendedSlots.sorted(), forKey: .suspendedSlots)
        }
        try c.encodeIfPresent(suspendedZoneIdentity, forKey: .suspendedZoneIdentity)
        try c.encodeIfPresent(serverInfinite, forKey: .serverInfinite)
        if !historyBacklog.isEmpty {
            try c.encode(historyBacklog, forKey: .historyBacklog)
        }
        try c.encodeIfPresent(userHash, forKey: .userHash)
        try c.encodeIfPresent(halt, forKey: .halt)
        try c.encodeIfPresent(retryNotBefore, forKey: .retryNotBefore)
        try c.encode(hasFetchedZone, forKey: .hasFetchedZone)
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

    /// True once this device has fetched the zone. Older states may only have token or document evidence.
    public var hasSynced: Bool {
        return hasFetchedZone || zoneIdentity != nil || token != nil || !known.isEmpty
            || !blocked.isEmpty || !held.isEmpty
    }

    mutating func recordZoneFetch(identity: Data) {
        hasFetchedZone = true
        zoneIdentity = identity
    }

    /// The user turned sync on (again): forget the account, the token and everything known about the server, and
    /// clear a halt. The next pass is a first sync that merges this device's data into whatever the account holds.
    /// The slot tombstones and history backlog are local data and stay.
    public mutating func resetForEnable() {
        sessionID = UUID()
        passRevision = nil
        hasFetchedZone = false
        token = nil
        suspendedZoneIdentity = suspendedSlots.isEmpty ? nil : (suspendedZoneIdentity ?? zoneIdentity)
        zoneIdentity = nil
        known = [:]
        pending = []
        blocked = [:]
        futureRetryAt = [:]
        held = [:]
        serverInfinite = nil
        userHash = nil
        halt = nil
        retryNotBefore = nil
        documentSchema = SyncDocuments.currentSchema
    }

    /// Local data was lost or reset (a store file was quarantined as unreadable, or restored empty): the next pass
    /// fetches everything, so the join restores that data from the server before anything is uploaded. Without
    /// this the fetch would return nothing new and the thinner local value would be uploaded over the server's
    /// copy. The app (Y3) calls it whenever a synced file was quarantined or could not be loaded, including
    /// partial reads of `infinite.json`. Detect partial reads and back up the original before any rewrite, then
    /// fetch the full zone before applying recovered data.
    public mutating func requireFullFetch() {
        hasFetchedZone = hasSynced
        recoveryRequest = UUID()
        token = nil
    }

    mutating func preserveRecoveryRequest(from current: SyncState) {
        hasFetchedZone = hasSynced || current.hasSynced
        zoneIdentity = current.zoneIdentity ?? zoneIdentity
        recoveryRequest = current.recoveryRequest
        token = nil
    }

    mutating func setSuspendedSlots(_ slots: Set<String>, zoneIdentity: Data?) {
        suspendedSlots = slots
        suspendedZoneIdentity = slots.isEmpty ? nil : zoneIdentity
    }

    mutating func suspendSync(forSlot slot: String) {
        suspendedSlots.insert(slot)
        if let zoneIdentity {
            suspendedZoneIdentity = zoneIdentity
        }
        tombstones[slot] = nil
        let key = SyncDocuments.saveKey(slot: slot)
        held[key] = nil
        known[key] = nil
        blocked[key] = nil
        futureRetryAt[key] = nil
        pending.removeAll { $0 == key }
    }

    /// Stamp a new live snapshot before writing it. If the slot's timestamp range is exhausted (or sync for the
    /// slot is already suspended), suspend sync for that slot and return an unstamped local save so gameplay can
    /// still save locally. Pass the previous file's effective stamp to preserve ordering across clock changes.
    public mutating func stampLiveSave(_ save: SaveGame, at now: Int, lastSaveStamp: Int? = nil) -> SaveGame {
        let slot = SaveSlot.key(for: save.request)
        if suspendedSlots.contains(slot) {
            tombstones[slot] = nil
            var local = save
            local.updatedAt = nil
            return local
        }
        let previous = max(lastSaveStamp ?? Int.min, tombstones[slot] ?? Int.min)
        guard let stamp = SyncedSave.nextStamp(at: now, after: previous) else {
            suspendSync(forSlot: slot)
            var local = save
            local.updatedAt = nil
            return local
        }
        var stamped = save
        stamped.updatedAt = stamp
        return stamped
    }

    /// Record and persist the tombstone before emptying a slot. Pass the local save's effective stamp (including
    /// the fallback for legacy saves). Suspends sync for the affected slot if stamps are exhausted.
    @discardableResult
    public mutating func recordSlotEmptied(_ slot: String, at now: Int, lastSaveStamp: Int? = nil) -> Bool {
        if suspendedSlots.contains(slot) {
            tombstones[slot] = nil
            return true
        }
        let previous = max(lastSaveStamp ?? Int.min, tombstones[slot] ?? Int.min)
        guard let stamp = SyncedSave.nextStamp(at: now, after: previous) else {
            suspendSync(forSlot: slot)
            return true
        }
        tombstones[slot] = stamp
        return true
    }
}
