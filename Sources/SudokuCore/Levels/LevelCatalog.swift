import Foundation

/// Numbered levels per (mode, preset) with deterministic sub-seed dedupe (PLAN 2.9).
public enum LevelCatalog {
    public static let levelCount: Int = 300

    private static let cache = SubSeedCache()
    private static let fingerprintMemo = FingerprintMemo()

    /// Cache key of one level list: "<mode>/<preset>".
    static func listKey(mode: GameMode, preset: Preset) -> String {
        return mode.rawValue + "/" + preset.rawValue
    }

    /// Base seed of (mode, preset, level, sub-seed k).
    public static func levelSeed(mode: GameMode, preset: Preset, level: Int, sub: Int) -> UInt64 {
        let key = SeedDerivation.levelKey(mode: mode.rawValue, difficultyKey: preset.rawValue, level: level, sub: sub)
        return SeedDerivation.baseSeed(forKey: key)
    }

    /// Sub-seeds k for levels 1...n (memoised per mode and preset).
    public static func subSeeds(mode: GameMode, preset: Preset, through n: Int) -> [Int] {
        if n <= 0 { return [] }
        let key = listKey(mode: mode, preset: preset)
        return cache.subSeeds(key: key, through: n, excluded: []) { (level: Int, k: Int) -> UInt64 in
            return LevelCatalog.levelSeed(mode: mode, preset: preset, level: level, sub: k)
        }
    }

    /// Base seed and sub-seed of a level (levels below 1 are treated as level 1).
    public static func baseSeed(mode: GameMode, preset: Preset, level: Int) -> (seed: UInt64, subSeed: Int) {
        let n = max(1, level)
        let ks = subSeeds(mode: mode, preset: preset, through: n)
        let k = ks[n - 1]
        return (levelSeed(mode: mode, preset: preset, level: n, sub: k), k)
    }

    /// Solution fingerprints of levels 1...levelCount of one list (memoised with the sub-seeds).
    public static func fingerprints(mode: GameMode, preset: Preset) -> Set<UInt64> {
        let key = listKey(mode: mode, preset: preset)
        return cache.fingerprints(key: key, through: levelCount) { (level: Int, k: Int) -> UInt64 in
            return LevelCatalog.levelSeed(mode: mode, preset: preset, level: level, sub: k)
        }
    }

    /// Union of `fingerprints(mode:preset:)` over the four presets (memoised).
    public static func allFingerprints(mode: GameMode) -> Set<UInt64> {
        if let known = fingerprintMemo.value(for: mode) {
            return known
        }
        // Computed without holding the memo's lock (the level cache takes its own lock).
        var all = Set<UInt64>()
        for preset in Preset.allCases {
            all.formUnion(fingerprints(mode: mode, preset: preset))
        }
        fingerprintMemo.store(all, for: mode)
        return all
    }

    /// Generic dedupe: for each level the smallest k whose solution fingerprint
    /// differs from all earlier levels.
    public static func resolveSubSeeds(count: Int, seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int] {
        return resolveSubSeeds(count: count, excluded: [], seedFor: seedFor)
    }

    /// Generic dedupe with an exclusion set: for each level the smallest k whose solution
    /// fingerprint is neither in `excluded` nor equal to that of an earlier level.
    public static func resolveSubSeeds(count: Int, excluded: Set<UInt64>,
                                       seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int] {
        var state = SubSeedState()
        state.extend(to: count, excluded: excluded, seedFor: seedFor)
        return state.subSeeds
    }
}

struct SubSeedState {
    var subSeeds: [Int] = []
    /// Accepted fingerprints in level order (`orderedFingerprints[i]` belongs to level i + 1).
    var orderedFingerprints: [UInt64] = []
    var seen: Set<UInt64> = []

    /// A fingerprint in `seen` or in `excluded` advances k. Callers must pass the same
    /// `excluded` set every time they extend one state.
    mutating func extend(to count: Int, excluded: Set<UInt64> = [], seedFor: (_ level: Int, _ k: Int) -> UInt64) {
        while subSeeds.count < count {
            let level = subSeeds.count + 1
            var k = 0
            var found = false
            while !found {
                let grid = GridFiller.fill(SplitMix64(seed: seedFor(level, k)))
                let fp = Fingerprint.solution(grid)
                if seen.contains(fp) || excluded.contains(fp) {
                    k += 1
                } else {
                    seen.insert(fp)
                    orderedFingerprints.append(fp)
                    subSeeds.append(k)
                    found = true
                }
            }
        }
    }
}

/// Thread-safe memo of resolved sub-seed prefixes. The lock is held only here and the
/// seed closure never re-enters the cache.
final class SubSeedCache: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [String: SubSeedState] = [:]

    func subSeeds(key: String, through n: Int, excluded: Set<UInt64> = [],
                  seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        var state = states[key] ?? SubSeedState()
        if state.subSeeds.count < n {
            state.extend(to: n, excluded: excluded, seedFor: seedFor)
            states[key] = state
        }
        return Array(state.subSeeds.prefix(n))
    }

    /// Fingerprints of exactly levels 1...n of `key` (never of levels beyond n, even when
    /// the state was extended further).
    func fingerprints(key: String, through n: Int, excluded: Set<UInt64> = [],
                      seedFor: (_ level: Int, _ k: Int) -> UInt64) -> Set<UInt64> {
        if n <= 0 { return [] }
        lock.lock()
        defer { lock.unlock() }
        var state = states[key] ?? SubSeedState()
        if state.subSeeds.count < n {
            state.extend(to: n, excluded: excluded, seedFor: seedFor)
            states[key] = state
        }
        return Set(state.orderedFingerprints.prefix(n))
    }
}

/// Thread-safe memo of `LevelCatalog.allFingerprints(mode:)`. Never calls out while locked.
final class FingerprintMemo: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [GameMode: Set<UInt64>] = [:]

    func value(for mode: GameMode) -> Set<UInt64>? {
        lock.lock()
        defer { lock.unlock() }
        return values[mode]
    }

    func store(_ value: Set<UInt64>, for mode: GameMode) {
        lock.lock()
        defer { lock.unlock() }
        values[mode] = value
    }
}
