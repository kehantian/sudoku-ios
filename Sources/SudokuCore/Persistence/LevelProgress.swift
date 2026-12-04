import Foundation

/// Per-level progress record (`progress.json`, key "<mode>/<preset>/<level>").
public struct LevelRecord: Codable, Hashable, Sendable {
    public var completed: Bool
    /// 0 until the first completion.
    public var bestSeconds: Int
    public var hints: Int

    private enum CodingKeys: String, CodingKey {
        case completed
        case bestSeconds
        case hints
    }

    public init(completed: Bool, bestSeconds: Int, hints: Int) {
        self.completed = completed
        self.bestSeconds = bestSeconds
        self.hints = hints
    }

    /// `completed` is required; `bestSeconds` and `hints` default to 0 when missing.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.completed = try c.decode(Bool.self, forKey: .completed)
        self.bestSeconds = try c.decodeIfPresent(Int.self, forKey: .bestSeconds) ?? 0
        self.hints = try c.decodeIfPresent(Int.self, forKey: .hints) ?? 0
    }
}

/// Completed levels, best times and "played" markers of the numbered levels.
/// Persisted as the bare `[String: LevelRecord]` dictionary, exactly the v0.1 shape of `progress.json`.
public struct LevelProgress: Hashable, Sendable {
    public var records: [String: LevelRecord]

    public init(records: [String: LevelRecord] = [:]) {
        self.records = records
    }

    // MARK: - Coding

    /// Decodes the bare dictionary; nil if the data is not one.
    public static func decode(_ data: Data) -> LevelProgress? {
        guard let records = try? JSONDecoder().decode([String: LevelRecord].self, from: data) else { return nil }
        return LevelProgress(records: records)
    }

    /// The bare dictionary with sorted keys.
    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(records)
    }

    // MARK: - Queries

    public static func key(mode: GameMode, preset: Preset, level: Int) -> String {
        return mode.rawValue + "/" + preset.rawValue + "/" + String(level)
    }

    private static func prefix(mode: GameMode, preset: Preset) -> String {
        return mode.rawValue + "/" + preset.rawValue + "/"
    }

    public func record(mode: GameMode, preset: Preset, level: Int) -> LevelRecord? {
        return records[LevelProgress.key(mode: mode, preset: preset, level: level)]
    }

    /// A completed record with a best time exists for the level (APP-8: read before `markCompleted`, so the victory
    /// screen can tell a first clear from a beaten best).
    public func hasBestTime(mode: GameMode, preset: Preset, level: Int) -> Bool {
        guard let r = record(mode: mode, preset: preset, level: level) else { return false }
        return r.completed && r.bestSeconds > 0
    }

    public func completedCount(mode: GameMode, preset: Preset) -> Int {
        let prefix = LevelProgress.prefix(mode: mode, preset: preset)
        var n = 0
        for (key, value) in records where value.completed && key.hasPrefix(prefix) {
            n += 1
        }
        return n
    }

    /// Completed levels over every mode and preset.
    public func totalCompleted() -> Int {
        var n = 0
        for (_, value) in records where value.completed {
            n += 1
        }
        return n
    }

    /// Lowest level that is not completed yet, nil if every level is done.
    public func nextLevel(mode: GameMode, preset: Preset) -> Int? {
        for level in 1...LevelCatalog.levelCount {
            let done = record(mode: mode, preset: preset, level: level)?.completed ?? false
            if !done { return level }
        }
        return nil
    }

    /// Fastest best time among the completed levels of (mode, preset); nil if there is none.
    public func fastestSeconds(mode: GameMode, preset: Preset) -> Int? {
        let prefix = LevelProgress.prefix(mode: mode, preset: preset)
        var best: Int? = nil
        for (key, value) in records where value.completed && value.bestSeconds > 0 && key.hasPrefix(prefix) {
            if let current = best {
                best = min(current, value.bestSeconds)
            } else {
                best = value.bestSeconds
            }
        }
        return best
    }

    /// Sum of the best times of the completed levels of (mode, preset).
    public func sumBestSeconds(mode: GameMode, preset: Preset) -> Int {
        let prefix = LevelProgress.prefix(mode: mode, preset: preset)
        var total = 0
        for (key, value) in records where value.completed && value.bestSeconds > 0 && key.hasPrefix(prefix) {
            total += value.bestSeconds
        }
        return total
    }

    // MARK: - Mutations

    /// A level game was started ("played"). Returns true if a new record was added.
    @discardableResult
    public mutating func markPlayed(mode: GameMode, preset: Preset, level: Int) -> Bool {
        let key = LevelProgress.key(mode: mode, preset: preset, level: level)
        if records[key] != nil { return false }
        records[key] = LevelRecord(completed: false, bestSeconds: 0, hints: 0)
        return true
    }

    /// A level was finished in `seconds` (at least 1) with `hints` hints.
    /// Returns true for the first completion or a new best time (the record then stores this run's hints).
    @discardableResult
    public mutating func markCompleted(mode: GameMode, preset: Preset, level: Int, seconds: Int, hints: Int) -> Bool {
        let key = LevelProgress.key(mode: mode, preset: preset, level: level)
        let time = max(1, seconds)
        var record = records[key] ?? LevelRecord(completed: false, bestSeconds: 0, hints: hints)
        let isNewBest = !record.completed || record.bestSeconds <= 0 || time < record.bestSeconds
        if isNewBest {
            record.bestSeconds = time
            record.hints = hints
        }
        record.completed = true
        records[key] = record
        return isNewBest
    }
}
