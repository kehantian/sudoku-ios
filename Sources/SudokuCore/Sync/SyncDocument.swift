import Foundation

// MARK: - The local side of a pass

/// One local document as the app reads it at the start of the exchange step (Y2 redesign §3.6, invariant S3).
public enum SyncLocalDoc<T: Sendable>: Sendable {
    /// The value, read completely. A missing (or quarantined) file is `.value` of the empty value.
    case value(T)
    /// A non-empty file that was not read completely (and could not be quarantined), or the store's last write
    /// failed: sync neither overwrites this document nor uploads from it.
    case unreadable

    /// The value, or nil when `.unreadable`.
    public var readable: T? {
        if case .value(let value) = self { return value }
        return nil
    }
}

extension SyncLocalDoc: Equatable where T: Equatable {}
extension SyncLocalDoc: Hashable where T: Hashable {}

/// The local data of one pass (Y2 redesign §3.6), built from the stores as they are at that moment. Settings are not
/// synced (K5).
public struct SyncLocal: Hashable, Sendable {
    public var progress: SyncLocalDoc<LevelProgress>
    public var infinite: SyncLocalDoc<InfiniteProgress>
    /// Any order, any `seq` (the local log as it is).
    public var history: SyncLocalDoc<[HistoryRecord]>
    /// By slot key (`SaveSlot.key(for:)`): the full saves on disk, each carrying its effective `updatedAt` (a save
    /// written before sync existed gets its file's modification date), or `.unreadable`. An empty slot has no entry.
    public var saves: [String: SyncLocalDoc<SaveGame>]

    public init(progress: SyncLocalDoc<LevelProgress> = .value(LevelProgress()),
                infinite: SyncLocalDoc<InfiniteProgress> = .value(InfiniteProgress()),
                history: SyncLocalDoc<[HistoryRecord]> = .value([]),
                saves: [String: SyncLocalDoc<SaveGame>] = [:]) {
        self.progress = progress
        self.infinite = infinite
        self.history = history
        self.saves = saves
    }
}

// MARK: - Documents

/// What a document key stands for.
public enum SyncDocumentKind: Hashable, Sendable {
    case progress
    case infinite
    case history
    case save(slot: String)
}

/// The decoded value of one document.
public enum SyncContent: Hashable, Sendable {
    case progress(LevelProgress)
    case infinite(InfiniteProgress)
    /// As decoded: unique sync ids, oldest first, `seq` 0, at most `HistoryLog.maxRecords`. `SyncDocuments.encode`
    /// accepts any list and encodes its canonical form.
    case history([HistoryRecord])
    case save(slot: String, SyncedSave)

    public var kind: SyncDocumentKind {
        switch self {
        case .progress:
            return SyncDocumentKind.progress
        case .infinite:
            return SyncDocumentKind.infinite
        case .history:
            return SyncDocumentKind.history
        case .save(let slot, _):
            return SyncDocumentKind.save(slot: slot)
        }
    }

    public var key: String {
        return SyncDocuments.key(of: kind)
    }
}

/// The mapping between local data and synced documents (Y2 redesign §3.2), and the one codec both directions use.
///
/// | Key | Payload (sorted-keys JSON, this build's encoder) |
/// |---|---|
/// | `progress` | `[String: LevelRecord]`, the exact shape of `progress.json` |
/// | `infinite` | `InfiniteProgress` |
/// | `history` | `[HistoryRecord]`: unique sync ids, oldest first, `seq` 0, at most `HistoryLog.maxRecords` |
/// | `save-<slotKey>` | `SyncedSave` (`save: null` = empty slot) |
///
/// Decoding is strict: a payload that this build cannot read completely, or that holds a number outside the ranges
/// of §6, decodes to nil ("unreadable server"), so it is never merged and never overwritten. Encoding refuses
/// (returns nil for) a value outside those ranges or above its byte cap ("invalid local"). Equality between two sides
/// is always between this build's encodings of decoded values, never against server bytes.
public enum SyncDocuments {
    /// Document schema this build writes and the newest it reads. A document with a larger `schema` is skipped (never
    /// merged, never overwritten). Stays 1: no build ever uploaded a document.
    public static let currentSchema: Int = 1

    public static let progressKey: String = "progress"
    public static let infiniteKey: String = "infinite"
    public static let historyKey: String = "history"
    public static let savePrefix: String = "save-"

    /// Byte cap of the `progress`, `infinite` and `history` payloads. `MineSyncTests` checks all three modes
    /// (3 600 level records and 1 000 history records). A save is capped by `SyncedSave.maxEncodedBytes`.
    public static let maxPayloadBytes: Int = 700_000

    /// §6: every counter and duration. Leaves headroom for gameplay increments, duration sums and the clock's
    /// `TimeInterval` conversion.
    public static let playValues: ClosedRange<Int> = 0...Int(Int32.max)
    /// §6: cursors and indices (infinite and level numbers), so `index + 1` cannot overflow.
    public static let indices: ClosedRange<Int> = 1...Int(Int32.max)
    /// §6: every stamp (unix seconds through 9999-12-31 UTC).
    public static let stamps: ClosedRange<Int> = 0...SyncedSave.maxStamp

    // MARK: - Keys

    public static func saveKey(slot: String) -> String {
        return savePrefix + slot
    }

    public static func key(of kind: SyncDocumentKind) -> String {
        switch kind {
        case .progress:
            return progressKey
        case .infinite:
            return infiniteKey
        case .history:
            return historyKey
        case .save(let slot):
            return saveKey(slot: slot)
        }
    }

    /// nil for a key this build does not know (a future document type): such a document is left alone. A save key
    /// of a slot this build does not support is a `.save` kind; it fails to decode (unreadable).
    public static func kind(of key: String) -> SyncDocumentKind? {
        if key == progressKey { return SyncDocumentKind.progress }
        if key == infiniteKey { return SyncDocumentKind.infinite }
        if key == historyKey { return SyncDocumentKind.history }
        if key.hasPrefix(savePrefix) {
            return SyncDocumentKind.save(slot: String(key.dropFirst(savePrefix.count)))
        }
        return nil
    }

    /// Byte cap of a payload of `kind`.
    public static func maxBytes(of kind: SyncDocumentKind) -> Int {
        if case .save = kind { return SyncedSave.maxEncodedBytes }
        return maxPayloadBytes
    }

    /// The level slots (`main`, and `mine` for minefield) and one slot per infinite stream: every preset of every mode
    /// plus every custom parameter set of the mode's own custom kind (classic: `ClassicCustom`, killer:
    /// `KillerCustom`, minefield: `MinefieldCustom`, M5b). A custom kind of another mode is never a supported slot.
    public static func isSupportedSlot(_ slot: String) -> Bool {
        return supportedSlots.contains(slot)
    }

    private static let supportedSlots: Set<String> = {
        var slots: Set<String> = [SaveSlot.main, SaveSlot.mine]
        let presets: [Difficulty] = Preset.allCases.map { Difficulty.preset($0) }
        var classic: [Difficulty] = []
        for clues in ClassicCustom.cluesRange {
            for technique in ClassicCustom.techniqueRange {
                classic.append(Difficulty.customClassic(ClassicCustom(clues: clues, maxTechnique: technique)))
            }
        }
        var killer: [Difficulty] = []
        for cageSize in KillerCustom.cageRange {
            for givens in KillerCustom.givensRange {
                killer.append(Difficulty.customKiller(KillerCustom(maxCageSize: cageSize, givens: givens)))
            }
        }
        var minefield: [Difficulty] = []
        for mines in MinefieldCustom.minesRange {
            for clues in MinefieldCustom.cluesRange(mines: mines) {
                for technique in MinefieldCustom.techniqueRange {
                    let custom = MinefieldCustom(mines: mines, clues: clues, maxTechnique: technique)
                    minefield.append(Difficulty.customMinefield(custom))
                }
            }
        }
        for mode in GameMode.allCases {
            // Per-mode switch (plan §6.4): a ternary here once handed minefield the killer custom slots.
            let customs: [Difficulty]
            switch mode {
            case .classic:
                customs = classic
            case .killer:
                customs = killer
            case .minefield:
                customs = minefield
            }
            for difficulty in presets + customs {
                let request = GenerationRequest(mode: mode, difficulty: difficulty, source: .infinite(1))
                slots.insert(SaveSlot.key(for: request))
            }
        }
        return slots
    }()

    // MARK: - Decoding

    /// The value of a server document; nil when it is unreadable to this build: unknown key, `schema` outside
    /// `1...currentSchema`, or a payload `decode(_:payload:)` rejects.
    public static func decode(_ document: SyncDocument) -> SyncContent? {
        guard document.schema >= 1, document.schema <= currentSchema,
              let documentKind = kind(of: document.key) else { return nil }
        return decode(documentKind, payload: document.payload)
    }

    /// nil when the payload is not read completely by this build: above its byte cap, not of the strict shape (every
    /// field this build writes is required; one bad record fails the whole document), a number outside §6, an
    /// unsupported slot, a save whose request belongs to another slot, or a history list with a repeated sync id or
    /// more than `HistoryLog.maxRecords` records. Strict on purpose: a document that is only partly readable must not
    /// be merged and written back, which would delete the unread part.
    public static func decode(_ kind: SyncDocumentKind, payload: Data) -> SyncContent? {
        guard payload.count <= maxBytes(of: kind) else { return nil }
        let decoder = JSONDecoder()
        let content: SyncContent
        switch kind {
        case .progress:
            guard let records = try? decoder.decode([String: StrictLevelRecord].self, from: payload) else {
                return nil
            }
            content = SyncContent.progress(LevelProgress(records: records.mapValues { $0.value }))
        case .infinite:
            guard let strict = try? decoder.decode(StrictInfiniteProgress.self, from: payload) else { return nil }
            content = SyncContent.infinite(strict.value)
        case .history:
            guard let records = try? decoder.decode([HistoryRecord].self, from: payload),
                  records.count <= HistoryLog.maxRecords else { return nil }
            let ids: Set<HistorySyncID> = Set(records.map { $0.syncID })
            guard ids.count == records.count else { return nil }
            content = SyncContent.history(canonicalHistory(records))
        case .save(let slot):
            guard let entry = SyncedSave.decode(payload) else { return nil }
            content = SyncContent.save(slot: slot, entry)
        }
        return isValid(content) ? content : nil
    }

    // MARK: - Encoding

    /// This build's payload of a value (sorted keys; a history list in its canonical form); nil when the value is
    /// not `isValid` or the payload exceeds its byte cap ("invalid local": not uploaded).
    /// `decode(kind, payload: encode(x)!)` is `x` (history: its canonical form).
    public static func encode(_ content: SyncContent) -> Data? {
        let value: SyncContent
        if case .history(let records) = content {
            value = SyncContent.history(canonicalHistory(records))
        } else {
            value = content
        }
        guard isValid(value) else { return nil }
        let data: Data?
        switch value {
        case .progress(let progress):
            data = progress.encoded()
        case .infinite(let progress):
            data = progress.encoded()
        case .history(let records):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            data = try? encoder.encode(records)
        case .save(_, let entry):
            data = entry.encoded()
        }
        guard let payload = data, payload.count <= maxBytes(of: value.kind) else { return nil }
        return payload
    }

    /// Unique sync ids, oldest first, the newest `HistoryLog.maxRecords`, `seq` 0 (as `SyncMerge.history` picks).
    public static func canonicalHistory(_ records: [HistoryRecord]) -> [HistoryRecord] {
        var result: [HistoryRecord] = SyncMerge.history(records, [], limit: HistoryLog.maxRecords)
        for i in result.indices {
            result[i].seq = 0
        }
        return result
    }

    // MARK: - Ranges (§6)

    /// Every number within §6, and for a save: a supported slot, the request's own slot, and the envelope form that
    /// `SyncedSave(syncing:fallbackUpdatedAt:)` produces (the save carries the envelope's stamp and the current save
    /// schema). Says nothing about the byte cap (see `encode`).
    public static func isValid(_ content: SyncContent) -> Bool {
        switch content {
        case .progress(let progress):
            return progress.records.values.allSatisfy { record in
                playValues.contains(record.bestSeconds) && playValues.contains(record.hints)
            }
        case .infinite(let progress):
            return progress.schemaVersion == InfiniteProgress.currentVersion
                && progress.cursors.values.allSatisfy { indices.contains($0) }
                && progress.stats.values.allSatisfy { isValidStats($0) }
        case .history(let records):
            return records.allSatisfy { isValidRecord($0) }
        case .save(let slot, let entry):
            return isValidSave(entry, slot: slot)
        }
    }

    private static func isValidSource(_ source: SeedSource) -> Bool {
        switch source {
        case .level(let n):
            return indices.contains(n)
        case .infinite(let n):
            return indices.contains(n)
        case .random:
            return true
        }
    }

    private static func isValidStats(_ stats: InfiniteStats) -> Bool {
        let counters: [Int] = [stats.completed, stats.currentStreak, stats.bestStreak, stats.bestSeconds,
                               stats.totalSeconds]
        return counters.allSatisfy { playValues.contains($0) }
            && (stats.streakAt.map { stamps.contains($0) } ?? true)
    }

    private static func isValidRecord(_ record: HistoryRecord) -> Bool {
        let counters: [Int] = [record.seconds, record.mistakes, record.hints, record.streak ?? 0]
        return stamps.contains(record.endedAt)
            && (record.startedAt.map { stamps.contains($0) } ?? true)
            && counters.allSatisfy { playValues.contains($0) }
            && isValidSource(record.request.source)
    }

    private static func isValidSave(_ entry: SyncedSave, slot: String) -> Bool {
        guard supportedSlots.contains(slot), stamps.contains(entry.updatedAt) else { return false }
        guard let save = entry.save else { return true }
        guard save.updatedAt == entry.updatedAt, save.schemaVersion == SaveCodec.currentVersion,
              SaveCodec.isValid(save), SaveSlot.key(for: save.request) == slot,
              isValidSource(save.request.source) else { return false }
        let counters: [Int] = [save.elapsedSeconds, save.state.mistakes, save.state.hintsUsed]
        return (save.startedAt.map { stamps.contains($0) } ?? true)
            && counters.allSatisfy { playValues.contains($0) }
    }
}

// MARK: - Local strict check (invariant S3)

extension InfiniteProgress {
    /// True when `data` is read completely by the strict shape sync uses (every field this build writes present and of
    /// its type) and its schema is not newer than `currentVersion` (Y2 redesign §4 S3, §10). The tolerant file reader
    /// (`decode`) silently empties a malformed map or zeroes a malformed counter; a local `infinite.json` for which
    /// this is false is not synced (`SyncLocalDoc.unreadable`) until the app has rewritten the file. Says nothing
    /// about the §6 ranges or the byte cap (those make a document "invalid local", not unreadable).
    public static func isFullyDecodable(_ data: Data) -> Bool {
        guard let strict = try? JSONDecoder().decode(StrictInfiniteProgress.self, from: data) else { return false }
        return strict.schemaVersion <= InfiniteProgress.currentVersion
    }
}

// MARK: - Strict payload shapes

/// A level record as synced: every field required (the local `LevelRecord` decoder defaults missing ones).
private struct StrictLevelRecord: Decodable {
    var completed: Bool
    var bestSeconds: Int
    var hints: Int

    var value: LevelRecord {
        return LevelRecord(completed: completed, bestSeconds: bestSeconds, hints: hints)
    }
}

/// `InfiniteProgress` as synced: every field the current encoder writes is required, and the schema must be the
/// current one. The local file reader (`InfiniteProgress.init(from:)`) stays tolerant of old and partial files.
private struct StrictInfiniteProgress: Decodable {
    var schemaVersion: Int
    var stats: [String: Stats]
    var cursors: [String: Int]

    var value: InfiniteProgress {
        var progress = InfiniteProgress()
        progress.schemaVersion = schemaVersion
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
