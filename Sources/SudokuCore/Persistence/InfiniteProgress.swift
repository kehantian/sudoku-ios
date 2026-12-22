import Foundation

/// Statistics of one infinite bucket (`<mode>/<preset>` or `<mode>/custom`).
public struct InfiniteStats: Codable, Hashable, Sendable {
    public var completed: Int
    public var currentStreak: Int
    public var bestStreak: Int
    /// 0 = none yet.
    public var bestSeconds: Int
    public var totalSeconds: Int
    /// Unix seconds when `currentStreak` was last set by a stamped `recordCompleted` / `recordSkipped` (sync plan
    /// B2: the streak with the later stamp wins a merge). nil in files written before sync existed and for callers
    /// that pass no `now`; omitted from the JSON when nil.
    public var streakAt: Int?

    private enum CodingKeys: String, CodingKey {
        case completed
        case currentStreak
        case bestStreak
        case bestSeconds
        case totalSeconds
        case streakAt
    }

    public init(completed: Int = 0, currentStreak: Int = 0, bestStreak: Int = 0, bestSeconds: Int = 0,
                totalSeconds: Int = 0, streakAt: Int? = nil) {
        self.completed = completed
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.bestSeconds = bestSeconds
        self.totalSeconds = totalSeconds
        self.streakAt = streakAt
    }

    /// Every field is optional and defaults to 0.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.completed = (try? c.decodeIfPresent(Int.self, forKey: .completed)) ?? 0
        self.currentStreak = (try? c.decodeIfPresent(Int.self, forKey: .currentStreak)) ?? 0
        self.bestStreak = (try? c.decodeIfPresent(Int.self, forKey: .bestStreak)) ?? 0
        self.bestSeconds = (try? c.decodeIfPresent(Int.self, forKey: .bestSeconds)) ?? 0
        self.totalSeconds = (try? c.decodeIfPresent(Int.self, forKey: .totalSeconds)) ?? 0
        // Swift 5 flattens `try?` over the optional result: a missing or unreadable stamp is nil.
        let stamp: Int? = try? c.decodeIfPresent(Int.self, forKey: .streakAt)
        self.streakAt = stamp
    }

    /// The stamp of a streak set at `now`: `now`, or one second after the previous stamp when the clock has not
    /// moved past it (a clock set back must not make this device's newer streak lose to its own older upload),
    /// kept within `0...SyncedSave.maxStamp` (Y2 redesign §6: a written stamp never leaves the range sync accepts;
    /// at the ceiling the merge's tie-break, the lower streak, decides). `now == nil` (an unstamped caller) keeps
    /// the previous stamp.
    static func nextStreakStamp(previous: Int?, now: Int?) -> Int? {
        guard let now = now else { return previous }
        var stamp: Int = now
        if let previous = previous, previous >= now {
            let (next, overflow) = previous.addingReportingOverflow(1)
            stamp = overflow ? previous : next
        }
        return min(SyncedSave.maxStamp, max(0, stamp))
    }
}

/// Progress of the infinite streams (`infinite.json`, PLAN-v2 §7.4).
///
/// Stream key `<mode>/<difficulty.key>` (one cursor per stream); bucket key `<mode>/<preset>` or
/// `<mode>/custom` (all custom parameter sets of a mode share one stats bucket).
public struct InfiniteProgress: Codable, Hashable, Sendable {
    public static let currentVersion: Int = 1

    public var schemaVersion: Int
    /// By bucket key.
    public var stats: [String: InfiniteStats]
    /// By stream key: index of the next puzzle to issue (missing = 1).
    public var cursors: [String: Int]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case stats
        case cursors
    }

    public init() {
        self.schemaVersion = InfiniteProgress.currentVersion
        self.stats = [:]
        self.cursors = [:]
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? InfiniteProgress.currentVersion
        self.stats = (try? c.decodeIfPresent([String: InfiniteStats].self, forKey: .stats)) ?? [:]
        self.cursors = (try? c.decodeIfPresent([String: Int].self, forKey: .cursors)) ?? [:]
    }

    // MARK: - Coding

    /// nil for corrupt data and for a schema newer than `currentVersion`.
    public static func decode(_ data: Data) -> InfiniteProgress? {
        guard let progress = try? JSONDecoder().decode(InfiniteProgress.self, from: data) else { return nil }
        if progress.schemaVersion > InfiniteProgress.currentVersion { return nil }
        return progress
    }

    /// Sorted-keys JSON.
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    // MARK: - Keys

    /// "<mode>/<preset>" or "<mode>/custom".
    public static func bucketKey(mode: GameMode, difficulty: Difficulty) -> String {
        if let preset = difficulty.preset {
            return mode.rawValue + "/" + preset.rawValue
        }
        return mode.rawValue + "/custom"
    }

    /// "<mode>/<difficulty.key>" (the same key as `InfiniteCatalog.streamKey`).
    public static func streamKey(mode: GameMode, difficulty: Difficulty) -> String {
        return InfiniteCatalog.streamKey(mode: mode, difficulty: difficulty)
    }

    // MARK: - Queries

    /// Index of the puzzle to issue next in the stream (always >= 1).
    public func cursor(mode: GameMode, difficulty: Difficulty) -> Int {
        let value = cursors[InfiniteProgress.streamKey(mode: mode, difficulty: difficulty)] ?? 1
        return max(1, value)
    }

    public func stats(mode: GameMode, difficulty: Difficulty) -> InfiniteStats {
        return stats[InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)] ?? InfiniteStats()
    }

    /// Stats buckets of one mode (key prefix "<mode>/").
    public func buckets(mode: GameMode) -> [InfiniteStats] {
        let prefix = mode.rawValue + "/"
        var result: [InfiniteStats] = []
        for (key, value) in stats where key.hasPrefix(prefix) {
            result.append(value)
        }
        return result
    }

    /// The bucket of (mode, difficulty) has a stored best time (APP-8: read before `recordCompleted`).
    public func hasBestTime(mode: GameMode, difficulty: Difficulty) -> Bool {
        let bucket: String = InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)
        return (stats[bucket]?.bestSeconds ?? 0) > 0
    }

    /// True when puzzle `index` of the stream already has its outcome committed (fix-review H2): it lies below the
    /// stream's cursor, so it was completed or skipped (the cursor only moves past an index through
    /// `recordCompleted` / `recordSkipped`). A save of such an index is stale and must not be resumed, and recording it
    /// again is a no-op. Works for files written before this rule existed (no new field).
    public func isRetired(mode: GameMode, difficulty: Difficulty, index: Int) -> Bool {
        return max(1, index) < cursor(mode: mode, difficulty: difficulty)
    }

    /// True for an infinite request whose index `isRetired`; false for level and random requests.
    public func isStale(_ request: GenerationRequest) -> Bool {
        guard case .infinite(let n) = request.source else { return false }
        return isRetired(mode: request.mode, difficulty: request.difficulty, index: n)
    }

    // MARK: - Mutations

    /// Finished puzzle `index`: completed += 1, times, streak rule (an assisted puzzle resets the
    /// streak to 0), cursor = max(cursor, index + 1).
    /// Returns (streakAfter, isNewBestStreak, isNewBestTime).
    /// Idempotent (fix-review H2): for an index that `isRetired` (already completed or skipped, e.g. a replayed
    /// completion after an interrupted write) nothing changes and the result is (current streak, false, false).
    /// `now` (unix seconds) stamps the bucket's `streakAt`; nil leaves the stamp as it was.
    @discardableResult
    public mutating func recordCompleted(mode: GameMode, difficulty: Difficulty, index: Int,
                                         seconds: Int, assisted: Bool,
                                         now: Int? = nil) -> (streak: Int, newBestStreak: Bool, newBestTime: Bool) {
        let bucket = InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)
        if isRetired(mode: mode, difficulty: difficulty, index: index) {
            let current: Int = (stats[bucket] ?? InfiniteStats()).currentStreak
            return (streak: current, newBestStreak: false, newBestTime: false)
        }
        var s: InfiniteStats = stats[bucket] ?? InfiniteStats()
        let time = max(1, seconds)
        s.completed += 1
        s.totalSeconds += time
        let newBestTime: Bool = s.bestSeconds <= 0 || time < s.bestSeconds
        if newBestTime {
            s.bestSeconds = time
        }
        var newBestStreak = false
        if assisted {
            s.currentStreak = 0
        } else {
            s.currentStreak += 1
            if s.currentStreak > s.bestStreak {
                s.bestStreak = s.currentStreak
                newBestStreak = true
            }
        }
        s.streakAt = InfiniteStats.nextStreakStamp(previous: s.streakAt, now: now)
        stats[bucket] = s
        advanceCursor(mode: mode, difficulty: difficulty, past: index)
        return (streak: s.currentStreak, newBestStreak: newBestStreak, newBestTime: newBestTime)
    }

    /// Skipped puzzle `index`: streak = 0, cursor = max(cursor, index + 1). Not counted as completed.
    /// A no-op for an index that `isRetired` (fix-review H2: a replayed skip must not break a later streak).
    /// `now` (unix seconds) stamps the bucket's `streakAt`; nil leaves the stamp as it was.
    public mutating func recordSkipped(mode: GameMode, difficulty: Difficulty, index: Int, now: Int? = nil) {
        if isRetired(mode: mode, difficulty: difficulty, index: index) { return }
        let bucket = InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)
        var s: InfiniteStats = stats[bucket] ?? InfiniteStats()
        s.currentStreak = 0
        s.streakAt = InfiniteStats.nextStreakStamp(previous: s.streakAt, now: now)
        stats[bucket] = s
        advanceCursor(mode: mode, difficulty: difficulty, past: index)
    }

    private mutating func advanceCursor(mode: GameMode, difficulty: Difficulty, past index: Int) {
        let key = InfiniteProgress.streamKey(mode: mode, difficulty: difficulty)
        let current = max(1, cursors[key] ?? 1)
        let (next, overflow) = max(1, index).addingReportingOverflow(1)
        cursors[key] = overflow ? max(current, Int.max) : max(current, next)
    }
}
