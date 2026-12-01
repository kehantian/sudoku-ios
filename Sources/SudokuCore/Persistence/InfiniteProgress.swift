import Foundation

/// Statistics of one infinite bucket (`<mode>/<preset>` or `<mode>/custom`).
public struct InfiniteStats: Codable, Hashable, Sendable {
    public var completed: Int
    public var currentStreak: Int
    public var bestStreak: Int
    /// 0 = none yet.
    public var bestSeconds: Int
    public var totalSeconds: Int

    private enum CodingKeys: String, CodingKey {
        case completed
        case currentStreak
        case bestStreak
        case bestSeconds
        case totalSeconds
    }

    public init(completed: Int = 0, currentStreak: Int = 0, bestStreak: Int = 0, bestSeconds: Int = 0,
                totalSeconds: Int = 0) {
        self.completed = completed
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.bestSeconds = bestSeconds
        self.totalSeconds = totalSeconds
    }

    /// Every field is optional and defaults to 0.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.completed = (try? c.decodeIfPresent(Int.self, forKey: .completed)) ?? 0
        self.currentStreak = (try? c.decodeIfPresent(Int.self, forKey: .currentStreak)) ?? 0
        self.bestStreak = (try? c.decodeIfPresent(Int.self, forKey: .bestStreak)) ?? 0
        self.bestSeconds = (try? c.decodeIfPresent(Int.self, forKey: .bestSeconds)) ?? 0
        self.totalSeconds = (try? c.decodeIfPresent(Int.self, forKey: .totalSeconds)) ?? 0
    }
}

/// Result of finishing an infinite puzzle.
public struct InfiniteCompletion: Hashable, Sendable {
    public var streak: Int
    public var newBestStreak: Bool
    public var newBestTime: Bool

    public init(streak: Int, newBestStreak: Bool, newBestTime: Bool) {
        self.streak = streak
        self.newBestStreak = newBestStreak
        self.newBestTime = newBestTime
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

    // MARK: - Mutations

    /// Finished puzzle `index`: completed += 1, times, streak rule (an assisted puzzle resets the
    /// streak to 0), cursor = max(cursor, index + 1).
    @discardableResult
    public mutating func recordCompleted(mode: GameMode, difficulty: Difficulty, index: Int,
                                         seconds: Int, assisted: Bool) -> InfiniteCompletion {
        let bucket = InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)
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
        stats[bucket] = s
        advanceCursor(mode: mode, difficulty: difficulty, past: index)
        return InfiniteCompletion(streak: s.currentStreak, newBestStreak: newBestStreak, newBestTime: newBestTime)
    }

    /// Skipped puzzle `index`: streak = 0, cursor = max(cursor, index + 1). Not counted as completed.
    public mutating func recordSkipped(mode: GameMode, difficulty: Difficulty, index: Int) {
        let bucket = InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)
        var s: InfiniteStats = stats[bucket] ?? InfiniteStats()
        s.currentStreak = 0
        stats[bucket] = s
        advanceCursor(mode: mode, difficulty: difficulty, past: index)
    }

    private mutating func advanceCursor(mode: GameMode, difficulty: Difficulty, past index: Int) {
        let key = InfiniteProgress.streamKey(mode: mode, difficulty: difficulty)
        let current = max(1, cursors[key] ?? 1)
        cursors[key] = max(current, max(1, index) + 1)
    }
}
