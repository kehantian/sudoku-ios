import Foundation

/// The synced copy of one save slot (sync plan B2, document `save-<slotKey>`): `{updatedAt, save}`.
/// `save == nil` is a tombstone: "this slot was emptied at `updatedAt`".
/// JSON with sorted keys; a tombstone is `{"save":null,"updatedAt":…}`.
public struct SyncedSave: Codable, Hashable, Sendable {
    /// The synced copy carries at most this many undo entries (the newest); the local file keeps all of them.
    public static let undoLimit: Int = 100
    /// Cap of the encoded synced copy in bytes. `init(syncing:fallbackUpdatedAt:)` drops further undo entries
    /// (oldest first) until the copy fits, so one document stays far below the 1 MB record limit whatever a single
    /// undo entry holds.
    public static let maxEncodedBytes: Int = 150_000

    /// Unix seconds of the snapshot, or of the moment the slot was emptied.
    public var updatedAt: Int
    public var save: SaveGame?

    /// The values as given (no trimming).
    public init(updatedAt: Int, save: SaveGame?) {
        self.updatedAt = updatedAt
        self.save = save
    }

    /// "The slot was emptied at `updatedAt`."
    public static func tombstone(at updatedAt: Int) -> SyncedSave {
        return SyncedSave(updatedAt: updatedAt, save: nil)
    }

    /// The synced copy of a local save: stamped with `save.updatedAt`, or `fallbackUpdatedAt` for a save written
    /// before sync existed (the caller passes the file's modification date); only the newest `undoLimit` undo
    /// entries, and fewer (halved until it fits, down to none) while the encoded copy exceeds `maxEncodedBytes`.
    /// The board, notes, counters and clock are never trimmed.
    public init(syncing save: SaveGame, fallbackUpdatedAt: Int) {
        let stamp: Int = save.updatedAt ?? fallbackUpdatedAt
        var limit: Int = SyncedSave.undoLimit
        var candidate: SyncedSave = SyncedSave.trimmed(save, stamp: stamp, undo: limit)
        while limit > 0 {
            guard let data = candidate.encoded(), data.count > SyncedSave.maxEncodedBytes else { break }
            limit = limit / 2
            candidate = SyncedSave.trimmed(save, stamp: stamp, undo: limit)
        }
        self = candidate
    }

    private static func trimmed(_ save: SaveGame, stamp: Int, undo limit: Int) -> SyncedSave {
        var copy: SaveGame = save
        copy.updatedAt = stamp
        copy.schemaVersion = SaveCodec.currentVersion
        copy.state = save.state.keepingNewestUndo(limit)
        return SyncedSave(updatedAt: stamp, save: copy)
    }

    public var isTombstone: Bool {
        return save == nil
    }

    /// Maximum representable sync timestamp (1970-01-01 through 9999-12-31 UTC).
    public static let maxStamp: Int = 253_402_300_799
    /// Maximum future clock skew tolerated on incoming remote save/tombstone stamps (1 day).
    public static let maxFutureStampSkew: Int = 86_400

    /// Sync slot stamps are Unix seconds through the end of year 9999.
    static func isValidStamp(_ stamp: Int) -> Bool {
        return (0...maxStamp).contains(stamp)
    }

    static func isPlausibleStamp(_ stamp: Int, now: Int) -> Bool {
        guard isValidStamp(stamp) else { return false }
        let base = max(0, now)
        let limit = base <= maxStamp - maxFutureStampSkew ? base + maxFutureStampSkew : maxStamp
        return stamp <= limit
    }

    static func nextStamp(at now: Int, after previous: Int) -> Int? {
        if now > previous { return isValidStamp(now) ? now : nil }
        let (next, overflow) = previous.addingReportingOverflow(1)
        return !overflow && isValidStamp(next) ? next : nil
    }

    // MARK: - Coding

    private enum CodingKeys: String, CodingKey {
        case updatedAt, save
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        updatedAt = try container.decode(Int.self, forKey: .updatedAt)
        guard SyncedSave.isValidStamp(updatedAt) else {
            throw DecodingError.dataCorruptedError(forKey: .updatedAt, in: container,
                                                   debugDescription: "Invalid sync slot timestamp")
        }
        // `decodeNil` throws for an absent key, so only an explicit null represents an empty slot.
        if try container.decodeNil(forKey: .save) {
            save = nil
        } else {
            var snapshot = try container.decode(SaveGame.self, forKey: .save)
            guard SaveCodec.isValid(snapshot) else {
                throw DecodingError.dataCorruptedError(forKey: .save, in: container,
                                                       debugDescription: "Invalid synced save")
            }
            snapshot.schemaVersion = SaveCodec.currentVersion
            snapshot.updatedAt = updatedAt
            save = snapshot
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(save, forKey: .save)
    }

    /// Sorted-keys JSON.
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    /// Returns nil for a malformed envelope or an invalid save. A decoded save carries the envelope's timestamp
    /// and reports `SaveCodec.currentVersion`.
    public static func decode(_ data: Data) -> SyncedSave? {
        return try? JSONDecoder().decode(SyncedSave.self, from: data)
    }
}

/// The merge rules of sync plan B3 as pure functions. Settings are not synced (K5), so there is no rule for them.
///
/// Every rule is the maximum (or minimum) under one total order, applied per field or per key, with a missing key
/// as the identity. Each is therefore idempotent, commutative and associative: any order of syncs between any
/// number of devices converges on the same value.
public enum SyncMerge {

    // MARK: - Level progress

    /// `completed` = or. Best run = the smaller positive `bestSeconds` with that run's `hints` (tie: fewer hints).
    /// A played-only marker (not completed, no time) survives until a real run exists.
    public static func levelRecord(_ a: LevelRecord, _ b: LevelRecord) -> LevelRecord {
        let pick: LevelRecord = runPrecedes(b, a) ? b : a
        return LevelRecord(completed: a.completed || b.completed, bestSeconds: pick.bestSeconds, hints: pick.hints)
    }

    /// Total order on (`bestSeconds`, `hints`): runs with a positive time first (faster first, then fewer hints),
    /// then the ones without a time (larger `bestSeconds` first, then fewer hints).
    private static func runPrecedes(_ a: LevelRecord, _ b: LevelRecord) -> Bool {
        let aTimed: Bool = a.bestSeconds > 0
        let bTimed: Bool = b.bestSeconds > 0
        if aTimed != bTimed { return aTimed }
        if a.bestSeconds != b.bestSeconds {
            return aTimed ? a.bestSeconds < b.bestSeconds : a.bestSeconds > b.bestSeconds
        }
        return a.hints < b.hints
    }

    /// Per key `levelRecord`; a key on one side only is kept as it is.
    public static func levelRecords(_ a: [String: LevelRecord], _ b: [String: LevelRecord]) -> [String: LevelRecord] {
        var result: [String: LevelRecord] = a
        for (key, theirs) in b {
            if let ours = result[key] {
                result[key] = levelRecord(ours, theirs)
            } else {
                result[key] = theirs
            }
        }
        return result
    }

    public static func levelProgress(_ a: LevelProgress, _ b: LevelProgress) -> LevelProgress {
        return LevelProgress(records: levelRecords(a.records, b.records))
    }

    // MARK: - Infinite progress

    /// `completed`, `totalSeconds`, `bestStreak`: max. `bestSeconds`: the smaller positive one.
    /// `currentStreak` with its `streakAt`: the pair with the later stamp (no stamp is older than any stamp);
    /// equal stamps: the lower streak.
    public static func infiniteStats(_ a: InfiniteStats, _ b: InfiniteStats) -> InfiniteStats {
        let streak: InfiniteStats = streakWins(b, over: a) ? b : a
        return InfiniteStats(completed: max(a.completed, b.completed),
                             currentStreak: streak.currentStreak,
                             bestStreak: max(a.bestStreak, b.bestStreak),
                             bestSeconds: betterSeconds(a.bestSeconds, b.bestSeconds),
                             totalSeconds: max(a.totalSeconds, b.totalSeconds),
                             streakAt: streak.streakAt)
    }

    /// The smaller positive value; the positive one; or, with none positive, the larger.
    private static func betterSeconds(_ a: Int, _ b: Int) -> Int {
        if a > 0 && b > 0 { return min(a, b) }
        return max(a, b)
    }

    /// Strict: `a`'s (stamp, streak) pair ranks above `b`'s.
    private static func streakWins(_ a: InfiniteStats, over b: InfiniteStats) -> Bool {
        if let x = a.streakAt {
            if let y = b.streakAt {
                if x != y { return x > y }
            } else {
                return true
            }
        } else if b.streakAt != nil {
            return false
        }
        return a.currentStreak < b.currentStreak
    }

    /// Cursors: max per stream. Stats: `infiniteStats` per bucket. A stream or bucket on one side only is kept as
    /// it is (never merged against an empty `InfiniteStats`, which would zero an unstamped streak).
    /// `schemaVersion`: the larger one.
    public static func infinite(_ a: InfiniteProgress, _ b: InfiniteProgress) -> InfiniteProgress {
        var result: InfiniteProgress = a
        result.schemaVersion = max(a.schemaVersion, b.schemaVersion)
        for (key, theirs) in b.cursors {
            if let ours = result.cursors[key] {
                result.cursors[key] = max(ours, theirs)
            } else {
                result.cursors[key] = theirs
            }
        }
        for (key, theirs) in b.stats {
            if let ours = result.stats[key] {
                result.stats[key] = infiniteStats(ours, theirs)
            } else {
                result.stats[key] = theirs
            }
        }
        return result
    }

    // MARK: - History

    /// Union by `HistoryRecord.syncID`, then the newest `limit` records by (`endedAt`, id), oldest first, with
    /// `seq` renumbered 1, 2, … (`seq` is a per-device list identity, not synced meaning).
    /// Two records with one id that differ elsewhere (fields outside the id): the one whose sorted-keys JSON
    /// (with `seq` 0) is the larger byte string is kept, whichever side it came from.
    /// Raw inputs are not normalised, so idempotence reads `history(a, a) == history(a, [])`.
    /// When applying the result to a local log, preserve its `droppedOnDecode` count until the original is backed up.
    public static func history(_ a: [HistoryRecord], _ b: [HistoryRecord],
                               limit: Int = HistoryLog.maxRecords) -> [HistoryRecord] {
        var byID: [HistorySyncID: HistoryRecord] = [:]
        byID.reserveCapacity(a.count + b.count)
        for list in [a, b] {
            for record in list {
                var candidate: HistoryRecord = record
                candidate.seq = 0
                let id: HistorySyncID = candidate.syncID
                if let existing = byID[id] {
                    if existing != candidate && bytesPrecede(historyBytes(existing), historyBytes(candidate)) {
                        byID[id] = candidate
                    }
                } else {
                    byID[id] = candidate
                }
            }
        }
        let keep: Int = max(0, limit)
        let ids: [HistorySyncID] = Array(byID.keys.sorted().suffix(keep))
        var result: [HistoryRecord] = []
        result.reserveCapacity(ids.count)
        var seq = 0
        for id in ids {
            guard var record = byID[id] else { continue }
            seq += 1
            record.seq = seq
            result.append(record)
        }
        return result
    }

    private static func historyBytes(_ record: HistoryRecord) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(record)) ?? Data()
    }

    private static func bytesPrecede(_ a: Data, _ b: Data) -> Bool {
        return a.lexicographicallyPrecedes(b)
    }

    // MARK: - Save slot

    /// The later `updatedAt` wins as a whole. Equal stamps: a save beats a tombstone (nothing is deleted on a
    /// tie), then the larger `elapsedSeconds`, then the larger encoded byte string.
    public static func saveSlot(_ a: SyncedSave, _ b: SyncedSave) -> SyncedSave {
        return saveWins(b, over: a) ? b : a
    }

    /// Strict.
    private static func saveWins(_ a: SyncedSave, over b: SyncedSave) -> Bool {
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
        if a.isTombstone != b.isTombstone { return b.isTombstone }
        let aElapsed: Int = a.save?.elapsedSeconds ?? 0
        let bElapsed: Int = b.save?.elapsedSeconds ?? 0
        if aElapsed != bElapsed { return aElapsed > bElapsed }
        if a == b { return false }
        return bytesPrecede(b.encoded() ?? Data(), a.encoded() ?? Data())
    }
}
