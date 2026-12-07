import Foundation

/// The local data one sync pass works on (sync plan B2): level progress, infinite progress, the history records and
/// the synced copy of every save slot. Settings are not synced (K5).
///
/// `saves` is keyed by slot key (`SaveSlot.key(for:)`) and holds live saves and tombstones alike; build it with
/// `SyncSnapshot.saves(live:tombstones:)`.
public struct SyncSnapshot: Hashable, Sendable {
    public var progress: LevelProgress
    public var infinite: InfiniteProgress
    /// Any order, any `seq`; `normalized()` sorts, de-duplicates and renumbers.
    public var history: [HistoryRecord]
    public var saves: [String: SyncedSave]

    public init(progress: LevelProgress = LevelProgress(), infinite: InfiniteProgress = InfiniteProgress(),
                history: [HistoryRecord] = [], saves: [String: SyncedSave] = [:]) {
        self.progress = progress
        self.infinite = infinite
        self.history = history
        self.saves = saves
    }

    /// The same data with the history in its merged form (unique ids, oldest first, newest `HistoryLog.maxRecords`,
    /// `seq` 1…n).
    public func normalized() -> SyncSnapshot {
        var copy: SyncSnapshot = self
        copy.history = SyncMerge.history(history, [])
        return copy
    }

    /// The join of two snapshots under the B3 rules (normalized).
    public func merging(_ other: SyncSnapshot) -> SyncSnapshot {
        var result: SyncSnapshot = self
        result.progress = SyncMerge.levelProgress(progress, other.progress)
        result.infinite = SyncMerge.infinite(infinite, other.infinite)
        result.history = SyncMerge.history(history, other.history)
        for (slot, theirs) in other.saves {
            if let ours = result.saves[slot] {
                result.saves[slot] = SyncMerge.saveSlot(ours, theirs)
            } else {
                result.saves[slot] = theirs
            }
        }
        return result
    }

    /// Slot key → `updatedAt` of every tombstone in `saves`.
    public var tombstones: [String: Int] {
        var result: [String: Int] = [:]
        for (slot, entry) in saves where entry.isTombstone {
            result[slot] = entry.updatedAt
        }
        return result
    }

    /// The `saves` of a snapshot from the saves on disk (`live`) and the remembered tombstones
    /// (`SyncState.tombstones`). A slot with a save on disk is never a tombstone: if the remembered tombstone is
    /// not older than that save (the clock was set back), advance the save past it. At the timestamp limit a live
    /// save wins a tie with a tombstone. If the remembered stamp is invalid, keep the live save as given.
    public static func saves(live: [String: SyncedSave], tombstones: [String: Int]) -> [String: SyncedSave] {
        var result: [String: SyncedSave] = [:]
        for (slot, stamp) in tombstones {
            result[slot] = SyncedSave.tombstone(at: stamp)
        }
        for (slot, entry) in live {
            guard var save = entry.save else {
                // A tombstone passed as live: the later one counts.
                let known: Int = tombstones[slot] ?? entry.updatedAt
                result[slot] = SyncedSave.tombstone(at: max(known, entry.updatedAt))
                continue
            }
            var stamp: Int = entry.updatedAt
            if let emptied = tombstones[slot], emptied >= stamp {
                guard SyncedSave.isValidStamp(emptied) else {
                    result[slot] = entry
                    continue
                }
                stamp = SyncedSave.nextStamp(at: stamp, after: emptied) ?? emptied
            }
            save.updatedAt = stamp
            result[slot] = SyncedSave(updatedAt: stamp, save: save)
        }
        return result
    }

    /// Merges the decoded value of one remote document into this snapshot (B3 rules).
    mutating func absorb(_ content: SyncContent) {
        switch content {
        case .progress(let records):
            progress.records = SyncMerge.levelRecords(progress.records, records)
        case .infinite(let remote):
            infinite = SyncMerge.infinite(infinite, remote)
        case .history(let records):
            history.append(contentsOf: records)
        case .save(let slot, let remote):
            if let ours = saves[slot] {
                saves[slot] = SyncMerge.saveSlot(ours, remote)
            } else {
                saves[slot] = remote
            }
        }
    }
}

/// What a document key stands for.
enum SyncDocumentKind: Hashable, Sendable {
    /// `recordPrefix`: "<mode>/<preset>/", the prefix of the `LevelProgress` keys the document holds.
    case progress(recordPrefix: String)
    case infinite
    case history
    case save(slot: String)
}

/// The decoded value of one document.
enum SyncContent: Hashable, Sendable {
    case progress([String: LevelRecord])
    case infinite(InfiniteProgress)
    /// Unique ids, oldest first, `seq` 0.
    case history([HistoryRecord])
    case save(slot: String, SyncedSave)
}

/// The mapping between local data and synced documents (sync plan B2).
///
/// | Key | Payload (sorted-keys JSON) |
/// |---|---|
/// | `progress-<mode>-<preset>` | `[String: LevelRecord]` of the keys "<mode>/<preset>/…" |
/// | `infinite` | `InfiniteProgress` |
/// | `history-<YYYYMM>` (UTC month of `endedAt`) | `[HistoryRecord]` of that month, by sync id, `seq` 0 |
/// | `save-<slotKey>` | `SyncedSave` |
public enum SyncDocuments {
    /// Document schema this build writes and the newest it reads. A remote document with a larger `schema` is
    /// ignored (never merged, never overwritten).
    public static let currentSchema: Int = 1

    public static let infiniteKey: String = "infinite"
    static let progressPrefix: String = "progress-"
    static let historyPrefix: String = "history-"
    static let savePrefix: String = "save-"

    // MARK: - Keys

    public static func progressKey(mode: GameMode, preset: Preset) -> String {
        return progressPrefix + mode.rawValue + "-" + preset.rawValue
    }

    /// "history-YYYYMM" for the UTC month of `endedAt` (unix seconds). Years outside 0…9999 are clamped.
    public static func historyKey(endedAt: Int) -> String {
        let (year, month) = utcYearMonth(endedAt)
        let y: String = String(min(max(year, 0), 9999))
        let m: String = String(month)
        return historyPrefix + String(repeating: "0", count: max(0, 4 - y.count)) + y
            + String(repeating: "0", count: max(0, 2 - m.count)) + m
    }

    public static func saveKey(slot: String) -> String {
        return savePrefix + slot
    }

    private static let supportedSlots: Set<String> = {
        var slots: Set<String> = [SaveSlot.main]
        let presets = Preset.allCases.map(Difficulty.preset)
        let classic = ClassicCustom.cluesRange.flatMap { clues in
            ClassicCustom.techniqueRange.map { Difficulty.customClassic(ClassicCustom(clues: clues, maxTechnique: $0)) }
        }
        let killer = KillerCustom.cageRange.flatMap { cageSize in
            KillerCustom.givensRange.map { Difficulty.customKiller(KillerCustom(maxCageSize: cageSize, givens: $0)) }
        }
        for mode in GameMode.allCases {
            for difficulty in presets + (mode == .classic ? classic : killer) {
                slots.insert(SaveSlot.key(for: GenerationRequest(mode: mode, difficulty: difficulty,
                                                               source: .infinite(1))))
            }
        }
        return slots
    }()

    /// Proleptic Gregorian (year, month 1…12) of a unix time in UTC; integer arithmetic only.
    static func utcYearMonth(_ unix: Int) -> (Int, Int) {
        var days: Int = unix / 86_400
        if unix % 86_400 < 0 { days -= 1 }
        let z: Int = days + 719_468
        let era: Int = (z >= 0 ? z : z - 146_096) / 146_097
        let doe: Int = z - era * 146_097
        let yoe: Int = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy: Int = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp: Int = (5 * doy + 2) / 153
        let month: Int = mp < 10 ? mp + 3 : mp - 9
        let year: Int = yoe + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month)
    }

    /// nil for a key this build does not know (a future document type): such a document is left alone.
    static func kind(of key: String) -> SyncDocumentKind? {
        if key == infiniteKey { return .infinite }
        for mode in GameMode.allCases {
            for preset in Preset.allCases where key == progressKey(mode: mode, preset: preset) {
                return .progress(recordPrefix: mode.rawValue + "/" + preset.rawValue + "/")
            }
        }
        if key.hasPrefix(historyPrefix) {
            let rest = key.dropFirst(historyPrefix.count)
            if rest.count == 6 && rest.allSatisfy({ $0.isASCII && $0.isNumber }) { return .history }
            return nil
        }
        if key.hasPrefix(savePrefix) {
            return .save(slot: String(key.dropFirst(savePrefix.count)))
        }
        return nil
    }

    // MARK: - Payloads

    /// The documents this snapshot stands for, by key. Empty data makes no document.
    public static func payloads(of snapshot: SyncSnapshot) -> [String: Data] {
        var result: [String: Data] = [:]

        for mode in GameMode.allCases {
            for preset in Preset.allCases {
                let prefix: String = mode.rawValue + "/" + preset.rawValue + "/"
                let records = snapshot.progress.records.filter { $0.key.hasPrefix(prefix) }
                if records.isEmpty { continue }
                result[progressKey(mode: mode, preset: preset)] = encode(.progress(records))
            }
        }

        if !snapshot.infinite.stats.isEmpty || !snapshot.infinite.cursors.isEmpty {
            result[infiniteKey] = encode(.infinite(snapshot.infinite))
        }

        result.merge(historyPayloads(snapshot.history)) { _, history in history }

        for (slot, save) in snapshot.saves where supportedSlots.contains(slot) && SyncedSave.isValidStamp(save.updatedAt) {
            result[saveKey(slot: slot)] = encode(.save(slot: slot, save))
        }
        return result
    }

    /// Each month keeps its newest records as ordered by `SyncMerge.history`. The local view caps all months together.
    static func retainedHistoryMonths(_ history: [HistoryRecord]) -> [String: [HistoryRecord]] {
        var months: [String: [HistoryRecord]] = [:]
        for record in history {
            months[historyKey(endedAt: record.endedAt), default: []].append(record)
        }
        return months.mapValues { canonicalHistory($0, limit: HistoryLog.maxRecords) }
    }

    static func historyPayloads(_ history: [HistoryRecord]) -> [String: Data] {
        return retainedHistoryMonths(history).mapValues(encodeHistory)
    }

    /// Fingerprint of a payload this build encoded (16 hex digits of FNV-1a 64). The engine only ever compares
    /// fingerprints of its own encodings, never of server bytes.
    public static func fingerprint(_ payload: Data) -> String {
        return SaveGame.hex(Hashing.fnv1a64([UInt8](payload)))
    }

    /// Unique ids, oldest first, `seq` 0.
    static func canonicalHistory(_ records: [HistoryRecord], limit: Int = Int.max) -> [HistoryRecord] {
        var result: [HistoryRecord] = SyncMerge.history(records, [], limit: limit)
        for i in result.indices {
            result[i].seq = 0
        }
        return result
    }

    /// nil when the payload cannot be read completely by this build. Strict on purpose: a document that is only
    /// partly readable must not be merged and written back, which would delete the unread part.
    static func decode(_ kind: SyncDocumentKind, key: String, payload: Data) -> SyncContent? {
        switch kind {
        case .progress(let recordPrefix):
            guard let records = try? JSONDecoder().decode([String: LevelRecord].self, from: payload) else { return nil }
            for name in records.keys where !name.hasPrefix(recordPrefix) {
                return nil
            }
            return .progress(records)
        case .infinite:
            guard let progress = try? JSONDecoder().decode(InfinitePayload.self, from: payload),
                  progress.schemaVersion == InfiniteProgress.currentVersion else { return nil }
            return .infinite(progress.value)
        case .history:
            guard let records = try? JSONDecoder().decode([HistoryRecord].self, from: payload) else { return nil }
            for record in records where historyKey(endedAt: record.endedAt) != key {
                return nil
            }
            return .history(canonicalHistory(records))
        case .save(let slot):
            guard supportedSlots.contains(slot), let save = SyncedSave.decode(payload) else { return nil }
            if let request = save.save?.request, SaveSlot.key(for: request) != slot { return nil }
            return .save(slot: slot, save)
        }
    }

    /// This build's encoding of a value (sorted keys).
    static func encode(_ content: SyncContent) -> Data {
        switch content {
        case .progress(let records):
            return LevelProgress(records: records).encoded() ?? Data()
        case .infinite(let progress):
            return progress.encoded() ?? Data()
        case .history(let records):
            return encodeHistory(canonicalHistory(records))
        case .save(_, let save):
            return save.encoded() ?? Data()
        }
    }

    private static func encodeHistory(_ records: [HistoryRecord]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(records)) ?? Data()
    }
}

/// Sync requires all fields written by the current encoder. The local file readers remain tolerant of old files.
private struct InfinitePayload: Decodable {
    var schemaVersion: Int
    var stats: [String: Stats]
    var cursors: [String: Int]

    var value: InfiniteProgress {
        var progress = InfiniteProgress()
        progress.stats = stats.mapValues { $0.value }
        progress.cursors = cursors
        return progress
    }

    struct Stats: Decodable {
        var completed: Int
        var currentStreak: Int
        var bestStreak: Int
        var bestSeconds: Int
        var totalSeconds: Int
        var streakAt: Int?

        var value: InfiniteStats {
            return InfiniteStats(completed: completed, currentStreak: currentStreak, bestStreak: bestStreak,
                                 bestSeconds: bestSeconds, totalSeconds: totalSeconds, streakAt: streakAt)
        }
    }
}
