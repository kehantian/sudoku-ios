import Foundation

/// How a game in the history ended (PLAN-tabbar §5.1, D8).
public enum HistoryOutcome: String, Codable, Hashable, Sendable {
    case completed
    case skipped
    case abandoned
}

/// One ended game in `history.json`.
public struct HistoryRecord: Codable, Hashable, Sendable {
    /// Assigned by `HistoryLog.append`: last seq + 1 (list identity).
    public var seq: Int
    public var outcome: HistoryOutcome
    public var request: GenerationRequest
    /// 16 upper-case hex digits, like `SaveGame.baseSeedHex`.
    public var baseSeedHex: String
    /// Unix seconds; nil for games begun before history existed.
    public var startedAt: Int?
    /// Unix seconds.
    public var endedAt: Int
    /// Play time (game clock).
    public var seconds: Int
    public var mistakes: Int
    public var hints: Int
    public var assisted: Bool
    /// 错误提示 setting when the game ended.
    public var errorHints: Bool
    public var newBest: Bool
    /// Infinite games: streak after this puzzle; nil otherwise.
    public var streak: Int?

    public init(seq: Int = 0, outcome: HistoryOutcome, request: GenerationRequest, baseSeedHex: String,
                startedAt: Int?, endedAt: Int, seconds: Int, mistakes: Int, hints: Int, assisted: Bool,
                errorHints: Bool, newBest: Bool, streak: Int?) {
        self.seq = seq
        self.outcome = outcome
        self.request = request
        self.baseSeedHex = baseSeedHex
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.seconds = seconds
        self.mistakes = mistakes
        self.hints = hints
        self.assisted = assisted
        self.errorHints = errorHints
        self.newBest = newBest
        self.streak = streak
    }
}

/// Sync identity of a history record (sync plan B2): the same ended game has the same id on every device. Not
/// stored; derived from the record. Ordered by `endedAt`, then `hash`.
public struct HistorySyncID: Hashable, Comparable, Sendable {
    public let endedAt: Int
    /// `Hashing.fnv1a64` of `HistoryRecord.syncCanonical`.
    public let hash: UInt64

    public init(endedAt: Int, hash: UInt64) {
        self.endedAt = endedAt
        self.hash = hash
    }

    /// "<endedAt>-<16 upper-case hex digits>".
    public var text: String {
        return String(endedAt) + "-" + SaveGame.hex(hash)
    }

    public static func < (a: HistorySyncID, b: HistorySyncID) -> Bool {
        if a.endedAt != b.endedAt { return a.endedAt < b.endedAt }
        return a.hash < b.hash
    }
}

extension HistoryRecord {
    /// "outcome|mode|difficulty key|source|baseSeedHex|startedAt|seconds", e.g.
    /// "completed|classic|easy|level:3|0123456789ABCDEF|1700000000|312". The source is "level:<n>",
    /// "random:<16 hex digits>" or "infinite:<n>"; a missing `startedAt` is "-". `seq` (a per-device list identity)
    /// and the counters are not part of it. Never change this format: it is the identity of uploaded records.
    public var syncCanonical: String {
        let source: String
        switch request.source {
        case .level(let n):
            source = "level:" + String(n)
        case .random(let seed):
            source = "random:" + SaveGame.hex(seed)
        case .infinite(let n):
            source = "infinite:" + String(n)
        }
        var started: String = "-"
        if let s = startedAt {
            started = String(s)
        }
        let parts: [String] = [outcome.rawValue, request.mode.rawValue, request.difficulty.key, source, baseSeedHex,
                               started, String(seconds)]
        return parts.joined(separator: "|")
    }

    /// `endedAt` plus the portable FNV-1a hash of `syncCanonical` (never Swift's per-process `Hasher`).
    public var syncID: HistorySyncID {
        return HistorySyncID(endedAt: endedAt, hash: Hashing.fnv1a64(syncCanonical))
    }
}

/// The records of one local day (`HistoryLog.days`).
public struct HistoryDay: Hashable, Sendable {
    /// `calendar.startOfDay` of the records' `endedAt`.
    public let dayStart: Date
    /// Newest first.
    public let records: [HistoryRecord]

    public init(dayStart: Date, records: [HistoryRecord]) {
        self.dayStart = dayStart
        self.records = records
    }
}

/// The history of ended games (`history.json`, own `schemaVersion` 1; PLAN-tabbar §5.1, §5.2).
/// JSON: `{"records":[…],"schemaVersion":1}` with sorted keys; records oldest first.
public struct HistoryLog: Hashable, Sendable {
    public static let currentVersion: Int = 1
    /// Retention: the newest `maxRecords` records are kept.
    public static let maxRecords: Int = 1000
    /// An unfinished game replaced by a new one is history only from this play time on.
    public static let abandonMinimumSeconds: Int = 60

    /// Oldest first.
    public private(set) var records: [HistoryRecord]
    /// Elements of the decoded file that could not be read (skipped).
    public private(set) var droppedOnDecode: Int

    public init() {
        self.records = []
        self.droppedOnDecode = 0
    }

    /// Records as given (oldest first); no seq assignment, no trimming.
    public init(records: [HistoryRecord], droppedOnDecode: Int = 0) {
        self.records = records
        self.droppedOnDecode = droppedOnDecode
    }

    // MARK: - Coding

    /// nil if the data is not a JSON object of the expected shape, or its `schemaVersion` is newer than
    /// `currentVersion`. One undecodable record is skipped and counted in `droppedOnDecode`.
    public static func decode(_ data: Data) -> HistoryLog? {
        guard let file = try? JSONDecoder().decode(HistoryFileIn.self, from: data) else { return nil }
        if file.schemaVersion > HistoryLog.currentVersion { return nil }
        var kept: [HistoryRecord] = []
        var dropped = 0
        kept.reserveCapacity(file.records.count)
        for element in file.records {
            if let record = element.record {
                kept.append(record)
            } else {
                dropped += 1
            }
        }
        return HistoryLog(records: kept, droppedOnDecode: dropped)
    }

    /// `{"records":[…],"schemaVersion":1}`, sorted keys.
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let file = HistoryFileOut(records: records, schemaVersion: HistoryLog.currentVersion)
        return try? encoder.encode(file)
    }

    // MARK: - Mutations

    /// Appends `record` with seq = highest seq + 1 (1 for the first), then drops the oldest records beyond
    /// `maxRecords`.
    public mutating func append(_ record: HistoryRecord) {
        var highest = 0
        for existing in records where existing.seq > highest {
            highest = existing.seq
        }
        var added: HistoryRecord = record
        added.seq = highest + 1
        records.append(added)
        let excess: Int = records.count - HistoryLog.maxRecords
        if excess > 0 {
            records.removeFirst(excess)
        }
    }

    // MARK: - Queries

    /// True when an infinite puzzle (stream and index: the whole `request`) already has a `completed` or `skipped`
    /// record (fix-review H2: the app writes the history record before the progress, so a completion replayed after
    /// an interrupted write must not append a second record). `outcome`: only records of that outcome count (nil =
    /// completed or skipped). Always false for level and random requests, which may legitimately be played more than
    /// once.
    public func containsEnded(_ request: GenerationRequest, outcome: HistoryOutcome? = nil) -> Bool {
        guard case .infinite = request.source else { return false }
        for record in records.reversed() where record.request == request {
            if let wanted = outcome {
                if record.outcome == wanted { return true }
            } else if record.outcome == HistoryOutcome.completed || record.outcome == HistoryOutcome.skipped {
                return true
            }
        }
        return false
    }

    /// Records grouped by the local day of `endedAt`: newest day first, newest record first
    /// (`endedAt` descending, ties by `seq` descending).
    public func days(calendar: Calendar) -> [HistoryDay] {
        let sorted: [HistoryRecord] = records.sorted { (a: HistoryRecord, b: HistoryRecord) -> Bool in
            if a.endedAt != b.endedAt {
                return a.endedAt > b.endedAt
            }
            return a.seq > b.seq
        }
        var result: [HistoryDay] = []
        var openStart: Date? = nil
        var bucket: [HistoryRecord] = []
        for record in sorted {
            let ended = Date(timeIntervalSince1970: TimeInterval(record.endedAt))
            let start: Date = calendar.startOfDay(for: ended)
            if let open = openStart, open != start {
                result.append(HistoryDay(dayStart: open, records: bucket))
                bucket = []
            }
            openStart = start
            bucket.append(record)
        }
        if let open = openStart {
            result.append(HistoryDay(dayStart: open, records: bucket))
        }
        return result
    }

    // MARK: - Records from saves

    /// The `abandoned` record of an unfinished save replaced by a new game; nil below
    /// `abandonMinimumSeconds` of play time (opening a game and leaving is not history).
    public static func abandoned(from save: SaveGame, endedAt: Int, errorHints: Bool) -> HistoryRecord? {
        if save.elapsedSeconds < HistoryLog.abandonMinimumSeconds { return nil }
        return HistoryLog.record(HistoryOutcome.abandoned, from: save, endedAt: endedAt, errorHints: errorHints,
                                 streak: nil)
    }

    /// The `skipped` record of an infinite puzzle (the snapshot taken when 跳过 was chosen); the streak after a
    /// skip is 0.
    public static func skipped(from save: SaveGame, endedAt: Int, errorHints: Bool) -> HistoryRecord {
        var streak: Int? = nil
        if case .infinite = save.request.source {
            streak = 0
        }
        return HistoryLog.record(HistoryOutcome.skipped, from: save, endedAt: endedAt, errorHints: errorHints,
                                 streak: streak)
    }

    private static func record(_ outcome: HistoryOutcome, from save: SaveGame, endedAt: Int, errorHints: Bool,
                               streak: Int?) -> HistoryRecord {
        return HistoryRecord(seq: 0, outcome: outcome, request: save.request, baseSeedHex: save.baseSeedHex,
                             startedAt: save.startedAt, endedAt: endedAt, seconds: save.elapsedSeconds,
                             mistakes: save.state.mistakes, hints: save.state.hintsUsed,
                             assisted: save.isAssisted, errorHints: errorHints, newBest: false, streak: streak)
    }
}

// MARK: - File shapes

/// One array element; never throws, so an unreadable element is consumed and reported as nil.
private struct LossyHistoryRecord: Decodable {
    let record: HistoryRecord?

    init(from decoder: Decoder) throws {
        self.record = try? HistoryRecord(from: decoder)
    }
}

/// `history.json` as read. Missing keys default (schema 1, no records); a wrong type fails the whole file.
private struct HistoryFileIn: Decodable {
    let schemaVersion: Int
    let records: [LossyHistoryRecord]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case records
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? HistoryLog.currentVersion
        self.records = try c.decodeIfPresent([LossyHistoryRecord].self, forKey: .records) ?? []
    }
}

/// `history.json` as written.
private struct HistoryFileOut: Encodable {
    let records: [HistoryRecord]
    let schemaVersion: Int
}
