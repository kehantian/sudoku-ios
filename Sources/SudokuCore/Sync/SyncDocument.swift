import Foundation

/// The local data one sync pass works on (sync plan B2): level progress, infinite progress, the history records and
/// the synced copy of every save slot. Settings are not synced (K5).
///
/// `saves` is keyed by slot key (`SaveSlot.key(for:)`) and holds live saves and tombstones alike. Supply the
/// original disk saves to the apply checkpoint so it can back up files that lost to tombstones.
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

    /// Reconcile the saves on disk with durable local tombstones. A tombstone at least as recent as the file
    /// means the clear may have been interrupted. Stamp new files with `SyncState.stampLiveSave` before writing.
    public static func saves(live: [String: SyncedSave], tombstones: [String: Int]) -> [String: SyncedSave] {
        var result = live
        for (slot, stamp) in tombstones where SyncedSave.isValidStamp(stamp) {
            if let entry = live[slot], entry.updatedAt > stamp { continue }
            result[slot] = SyncedSave.tombstone(at: stamp)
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

/// Outcome of decoding a remote document at a given pass clock.
enum SyncDecodeResult: Hashable, Sendable {
    case decoded(SyncContent)
    /// Structurally valid document whose future timestamps exceed `now + maxFutureStampSkew`;
    /// refetch once `now >= retryAt`.
    case deferred(retryAt: Int)
    case invalid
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

    /// Supported infinite stream index budget for cold-cache prefix generation.
    public static let maxInfiniteIndex: Int = 10_000
    // Leave headroom for gameplay increments, duration sums and the clock's TimeInterval conversion.
    private static let playValues = 0...Int(Int32.max)
    // Generating an infinite puzzle also replays its stream prefix.
    private static let infiniteIndices = 1...maxInfiniteIndex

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
        return encodedPayloads(of: snapshot).payloads
    }

    /// Encodes all valid documents and reports any document keys whose local values are out of range.
    /// Out-of-range infinite entries are omitted or replaced with their last readable server value so other
    /// streams and buckets continue syncing.
    static func encodedPayloads(of snapshot: SyncSnapshot,
                                preservingInfinite serverInfinite: InfiniteProgress? = nil,
                                now: Int? = nil)
        -> (payloads: [String: Data], invalidKeys: Set<String>, infinite: InfiniteProgress?) {
        var result: [String: Data] = [:]
        var invalidKeys: Set<String> = []
        var sanitizedInfinite: InfiniteProgress? = nil

        for mode in GameMode.allCases {
            for preset in Preset.allCases {
                let prefix: String = mode.rawValue + "/" + preset.rawValue + "/"
                let records = snapshot.progress.records.filter { $0.key.hasPrefix(prefix) }
                if records.isEmpty { continue }
                let key = progressKey(mode: mode, preset: preset)
                if records.values.allSatisfy(isValid) {
                    result[key] = encode(.progress(records))
                } else {
                    invalidKeys.insert(key)
                }
            }
        }

        if !snapshot.infinite.stats.isEmpty || !snapshot.infinite.cursors.isEmpty {
            let filtered = syncableInfinite(snapshot.infinite, preserving: serverInfinite, now: now)
            if filtered.hasInvalid {
                invalidKeys.insert(infiniteKey)
            }
            if !filtered.value.stats.isEmpty || !filtered.value.cursors.isEmpty {
                result[infiniteKey] = encode(.infinite(filtered.value))
                sanitizedInfinite = filtered.value
            }
        }

        for (key, records) in retainedHistoryMonths(snapshot.history) {
            if records.allSatisfy({ isValid($0, now: now) }) {
                result[key] = encodeHistory(records)
            } else {
                invalidKeys.insert(key)
            }
        }

        for (slot, save) in snapshot.saves {
            let key = saveKey(slot: slot)
            if isValid(save, slot: slot) {
                result[key] = encode(.save(slot: slot, save))
            } else {
                invalidKeys.insert(key)
            }
        }
        return (payloads: result, invalidKeys: invalidKeys, infinite: sanitizedInfinite)
    }

    /// Each month keeps its newest records as ordered by `SyncMerge.history`. The local view caps all months together.
    static func retainedHistoryMonths(_ history: [HistoryRecord]) -> [String: [HistoryRecord]] {
        var months: [String: [HistoryRecord]] = [:]
        for record in history {
            months[historyKey(endedAt: record.endedAt), default: []].append(record)
        }
        return months.mapValues { canonicalHistory($0, limit: HistoryLog.maxRecords) }
    }

    static func historyPayloads(_ history: [HistoryRecord], now: Int? = nil) -> [String: Data] {
        return retainedHistoryMonths(history).compactMapValues { records in
            records.allSatisfy({ isValid($0, now: now) }) ? encodeHistory(records) : nil
        }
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
    static func decode(_ kind: SyncDocumentKind, key: String, payload: Data, now: Int? = nil) -> SyncContent? {
        if case .decoded(let content) = decodeResult(kind, key: key, payload: payload, now: now) {
            return content
        }
        return nil
    }

    static func decodeResult(_ kind: SyncDocumentKind, key: String, payload: Data,
                             now: Int? = nil) -> SyncDecodeResult {
        switch kind {
        case .progress(let recordPrefix):
            guard let records = try? JSONDecoder().decode([String: LevelRecord].self, from: payload) else {
                return .invalid
            }
            for (name, record) in records where !name.hasPrefix(recordPrefix) || !isValid(record) {
                return .invalid
            }
            return .decoded(.progress(records))
        case .infinite:
            guard let progress = try? JSONDecoder().decode(InfinitePayload.self, from: payload),
                  progress.schemaVersion == InfiniteProgress.currentVersion else { return .invalid }
            let value = progress.value
            guard isValid(value, now: nil) else { return .invalid }
            if let now, !isValid(value, now: now) {
                let futureStamps = value.stats.values.compactMap(\.streakAt).filter {
                    !SyncedSave.isPlausibleStamp($0, now: now)
                }
                if let maxFuture = futureStamps.max() {
                    return .deferred(retryAt: retryAt(forFutureStamp: maxFuture))
                }
                return .invalid
            }
            return .decoded(.infinite(value))
        case .history:
            guard let records = try? JSONDecoder().decode([HistoryRecord].self, from: payload) else {
                return .invalid
            }
            for record in records where historyKey(endedAt: record.endedAt) != key || !isValid(record, now: nil) {
                return .invalid
            }
            if let now {
                var futureStamps: [Int] = []
                for record in records {
                    if !SyncedSave.isPlausibleStamp(record.endedAt, now: now) {
                        futureStamps.append(record.endedAt)
                    }
                    if let startedAt = record.startedAt, !SyncedSave.isPlausibleStamp(startedAt, now: now) {
                        futureStamps.append(startedAt)
                    }
                }
                if let maxFuture = futureStamps.max() {
                    return .deferred(retryAt: retryAt(forFutureStamp: maxFuture))
                }
            }
            return .decoded(.history(canonicalHistory(records)))
        case .save(let slot):
            guard let save = SyncedSave.decode(payload), isValid(save, slot: slot, now: nil) else { return .invalid }
            if let now, !isValid(save, slot: slot, now: now) {
                return .deferred(retryAt: retryAt(forFutureStamp: save.updatedAt))
            }
            return .decoded(.save(slot: slot, save))
        }
    }

    private static func retryAt(forFutureStamp stamp: Int) -> Int {
        return max(0, stamp - SyncedSave.maxFutureStampSkew)
    }

    private static func isValidStamp(_ stamp: Int, now: Int?) -> Bool {
        if let now {
            return SyncedSave.isPlausibleStamp(stamp, now: now)
        }
        return SyncedSave.isValidStamp(stamp)
    }

    private static func isValid(_ record: LevelRecord) -> Bool {
        return playValues.contains(record.bestSeconds) && playValues.contains(record.hints)
    }

    private static func isValid(_ stats: InfiniteStats, now: Int? = nil) -> Bool {
        return [stats.completed, stats.currentStreak, stats.bestStreak, stats.bestSeconds, stats.totalSeconds]
            .allSatisfy { playValues.contains($0) }
            && (stats.streakAt.map { isValidStamp($0, now: now) } ?? true)
    }

    private static func isValid(_ progress: InfiniteProgress, now: Int? = nil) -> Bool {
        return progress.cursors.values.allSatisfy { infiniteIndices.contains($0) }
            && progress.stats.values.allSatisfy { isValid($0, now: now) }
    }

    private static func syncableInfinite(_ local: InfiniteProgress,
                                         preserving server: InfiniteProgress?,
                                         now: Int? = nil)
        -> (value: InfiniteProgress, hasInvalid: Bool) {
        var result = InfiniteProgress()
        var hasInvalid = local.schemaVersion != InfiniteProgress.currentVersion
        for (stream, cursor) in local.cursors {
            if infiniteIndices.contains(cursor) {
                result.cursors[stream] = cursor
            } else {
                hasInvalid = true
                if let preserved = server?.cursors[stream], infiniteIndices.contains(preserved) {
                    result.cursors[stream] = preserved
                }
            }
        }
        for (bucket, stats) in local.stats {
            let projected = projectStats(stats, preserving: server?.stats[bucket], now: now)
            if projected.hasInvalid {
                hasInvalid = true
            }
            if let value = projected.stats {
                result.stats[bucket] = value
            }
        }
        return (value: result, hasInvalid: hasInvalid)
    }

    private static func projectStats(_ local: InfiniteStats,
                                     preserving server: InfiniteStats?,
                                     now: Int?) -> (stats: InfiniteStats?, hasInvalid: Bool) {
        if isValid(local, now: now) {
            return (local, false)
        }
        var hasInvalid = false
        let validServerStreak: (Int, Int?)?
        if let server,
           playValues.contains(server.currentStreak),
           server.streakAt.map({ isValidStamp($0, now: now) }) ?? true {
            validServerStreak = (server.currentStreak, server.streakAt)
        } else {
            validServerStreak = nil
        }

        func validCounter(_ value: Int, fallback: Int?) -> Int {
            if playValues.contains(value) { return value }
            hasInvalid = true
            if let fallback, playValues.contains(fallback) { return fallback }
            return 0
        }

        let completed = validCounter(local.completed, fallback: server?.completed)
        let bestStreak = validCounter(local.bestStreak, fallback: server?.bestStreak)
        let bestSeconds = validCounter(local.bestSeconds, fallback: server?.bestSeconds)
        let totalSeconds = validCounter(local.totalSeconds, fallback: server?.totalSeconds)

        let currentStreak: Int
        let streakAt: Int?
        if playValues.contains(local.currentStreak),
           local.streakAt.map({ isValidStamp($0, now: now) }) ?? true {
            currentStreak = local.currentStreak
            streakAt = local.streakAt
        } else {
            hasInvalid = true
            currentStreak = validServerStreak?.0 ?? 0
            streakAt = validServerStreak?.1
        }

        let projected = InfiniteStats(completed: completed, currentStreak: currentStreak, bestStreak: bestStreak,
                                      bestSeconds: bestSeconds, totalSeconds: totalSeconds, streakAt: streakAt)
        if server == nil && projected == InfiniteStats() {
            return (nil, hasInvalid)
        }
        return (projected, hasInvalid)
    }

    private static func isValid(_ record: HistoryRecord, now: Int? = nil) -> Bool {
        return isValidStamp(record.endedAt, now: now)
            && (record.startedAt.map { isValidStamp($0, now: now) } ?? true)
            && playValues.contains(record.seconds) && playValues.contains(record.mistakes)
            && playValues.contains(record.hints) && playValues.contains(record.streak ?? 0)
    }

    private static func isValid(_ entry: SyncedSave, slot: String, now: Int? = nil) -> Bool {
        guard supportedSlots.contains(slot) else { return false }
        if let now {
            guard SyncedSave.isPlausibleStamp(entry.updatedAt, now: now) else { return false }
        } else {
            guard SyncedSave.isValidStamp(entry.updatedAt) else { return false }
        }
        guard let save = entry.save else { return true }
        if case .infinite(let index) = save.request.source, !infiniteIndices.contains(index) { return false }
        return SaveSlot.key(for: save.request) == slot
            && (save.startedAt.map(SyncedSave.isValidStamp) ?? true)
            && playValues.contains(save.elapsedSeconds)
            && playValues.contains(save.state.mistakes) && playValues.contains(save.state.hintsUsed)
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
