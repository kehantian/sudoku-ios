import Foundation

/// Numbered levels per (mode, preset) with deterministic sub-seed dedupe (PLAN 2.9).
///
/// Classic and killer dedupe on the sudoku solution fingerprint (`SubSeedState.sudokuFingerprint`) without a retry
/// limit, exactly as before minefield existed (`GoldenLevelTests` pins them). Minefield (M5b, plan §3.5, D22)
/// dedupes on the D4-canonical layout fingerprint (`MineGenerator.layoutFingerprint`) with the retry limit
/// `MineTuning.dedupeMaxTries`; see `dedupe(mode:n:)`.
public enum LevelCatalog {
    public static let levelCount: Int = 300

    private static let cache = SubSeedCache()
    private static let fingerprintMemo = FingerprintMemo()

    /// Cache key of one level list: "<mode>/<preset>".
    static func listKey(mode: GameMode, preset: Preset) -> String {
        return mode.rawValue + "/" + preset.rawValue
    }

    /// Base seed of (mode, preset, level, sub-seed k). The mode field is `mode.seedName` (the raw value for classic
    /// and killer, so their seeds are unchanged; "minefield.v1" for minefield, the same as `MineTuning.levelSeed`).
    public static func levelSeed(mode: GameMode, preset: Preset, level: Int, sub: Int) -> UInt64 {
        let key = SeedDerivation.levelKey(mode: mode.seedName, difficultyKey: preset.rawValue, level: level, sub: sub)
        return SeedDerivation.baseSeed(forKey: key)
    }

    /// Dedupe rule of a mode: the fingerprint of a base seed and the retry limit per level / stream index.
    /// - classic, killer: `SubSeedState.sudokuFingerprint` (GridFiller solution, digit-normalised), no limit (nil).
    /// - minefield: `MineGenerator.layoutFingerprint(n:baseSeed:)` (D4-canonical layout of the seed, prefixed with
    ///   `n`), limit `MineTuning.dedupeMaxTries`. `n` is the mines per unit of the list or stream (layouts with a
    ///   different `n` have a different mine count, so they never collide across presets).
    static func dedupe(mode: GameMode, n: Int) -> (fingerprintOf: (UInt64) -> UInt64, maxTries: Int?) {
        switch mode {
        case .classic, .killer:
            return (SubSeedState.sudokuFingerprint, nil)
        case .minefield:
            let mines: Int = n
            let fingerprint: (UInt64) -> UInt64 = { (seed: UInt64) -> UInt64 in
                return MineGenerator.layoutFingerprint(n: mines, baseSeed: seed)
            }
            return (fingerprint, MineTuning.dedupeMaxTries)
        }
    }

    /// `dedupe(mode:n:)` of a level list: minefield uses the mines per unit of the preset's band.
    static func dedupe(mode: GameMode, preset: Preset) -> (fingerprintOf: (UInt64) -> UInt64, maxTries: Int?) {
        let n: Int = mode == .minefield ? MineTuning.band(preset).n : 0
        return dedupe(mode: mode, n: n)
    }

    /// Sub-seeds k for levels 1...n (memoised per mode and preset).
    public static func subSeeds(mode: GameMode, preset: Preset, through n: Int) -> [Int] {
        if n <= 0 { return [] }
        let key = listKey(mode: mode, preset: preset)
        let rule = dedupe(mode: mode, preset: preset)
        return cache.subSeeds(key: key, through: n, excluded: [], fingerprintOf: rule.fingerprintOf,
                              maxTries: rule.maxTries) { (level: Int, k: Int) -> UInt64 in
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

    /// Dedupe fingerprints of levels 1...levelCount of one list (memoised with the sub-seeds): solution fingerprints
    /// for classic and killer, layout fingerprints for minefield (`dedupe(mode:n:)`).
    public static func fingerprints(mode: GameMode, preset: Preset) -> Set<UInt64> {
        let key = listKey(mode: mode, preset: preset)
        let rule = dedupe(mode: mode, preset: preset)
        return cache.fingerprints(key: key, through: levelCount, fingerprintOf: rule.fingerprintOf,
                                  maxTries: rule.maxTries) { (level: Int, k: Int) -> UInt64 in
            return LevelCatalog.levelSeed(mode: mode, preset: preset, level: level, sub: k)
        }
    }

    /// `baseSeed(mode:preset:level:)` that stops between two levels of the sub-seed resolution once `isCancelled`
    /// returns true (fix-review H1) and then returns nil. The levels resolved so far stay in the cache (a valid prefix),
    /// so the result of a later call is unchanged. With `isCancelled` nil it is `baseSeed` itself.
    static func cancellableBaseSeed(mode: GameMode, preset: Preset, level: Int,
                                    isCancelled: (() -> Bool)?) -> (seed: UInt64, subSeed: Int)? {
        guard let cancelled = isCancelled else {
            return baseSeed(mode: mode, preset: preset, level: level)
        }
        let n = max(1, level)
        let key = listKey(mode: mode, preset: preset)
        let rule = dedupe(mode: mode, preset: preset)
        let resolved: [Int]? = cache.subSeedsUnlessCancelled(key: key, through: n, excluded: [], isCancelled: cancelled,
                                                             fingerprintOf: rule.fingerprintOf,
                                                             maxTries: rule.maxTries) {
            (lv: Int, k: Int) -> UInt64 in
            return LevelCatalog.levelSeed(mode: mode, preset: preset, level: lv, sub: k)
        }
        guard let ks = resolved else { return nil }
        let k = ks[n - 1]
        return (levelSeed(mode: mode, preset: preset, level: n, sub: k), k)
    }

    /// `allFingerprints(mode:)` that returns nil once `isCancelled` returns true (checked between levels); nothing is
    /// memoised for a cancelled call. With `isCancelled` nil it is `allFingerprints` itself.
    static func cancellableAllFingerprints(mode: GameMode, isCancelled: (() -> Bool)?) -> Set<UInt64>? {
        guard let cancelled = isCancelled else {
            return allFingerprints(mode: mode)
        }
        if let known = fingerprintMemo.value(for: mode) {
            return known
        }
        var all = Set<UInt64>()
        for preset in Preset.allCases {
            let key = listKey(mode: mode, preset: preset)
            let rule = dedupe(mode: mode, preset: preset)
            let part: Set<UInt64>? = cache.fingerprintsUnlessCancelled(key: key, through: levelCount,
                                                                     isCancelled: cancelled,
                                                                     fingerprintOf: rule.fingerprintOf,
                                                                     maxTries: rule.maxTries) {
                (lv: Int, k: Int) -> UInt64 in
                return LevelCatalog.levelSeed(mode: mode, preset: preset, level: lv, sub: k)
            }
            guard let fingerprints = part else { return nil }
            all.formUnion(fingerprints)
        }
        fingerprintMemo.store(all, for: mode)
        return all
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

    /// Generic dedupe with an injected fingerprint and retry limit (M5b, plan §3.5): for each level the smallest k
    /// whose `fingerprintOf(seedFor(level, k))` is neither in `excluded` nor that of an earlier level; when `maxTries`
    /// is set and k = 0..<maxTries all collide, k = maxTries - 1 is accepted (a repeated fingerprint). With
    /// `fingerprintOf: SubSeedState.sudokuFingerprint` and `maxTries: nil` it is `resolveSubSeeds(count:excluded:)`.
    public static func resolveSubSeeds(count: Int, excluded: Set<UInt64>,
                                       fingerprintOf: (_ seed: UInt64) -> UInt64, maxTries: Int?,
                                       seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int] {
        var state = SubSeedState()
        state.extend(to: count, excluded: excluded, fingerprintOf: fingerprintOf, maxTries: maxTries,
                     seedFor: seedFor)
        return state.subSeeds
    }
}

struct SubSeedState {
    var subSeeds: [Int] = []
    /// Accepted fingerprints in level order (`orderedFingerprints[i]` belongs to level i + 1).
    var orderedFingerprints: [UInt64] = []
    var seen: Set<UInt64> = []

    /// The sudoku dedupe fingerprint of a base seed: `Fingerprint.solution` of `GridFiller.fill(SplitMix64(seed:))`.
    /// The default `fingerprintOf` of `extend`, so classic and killer resolve exactly as before M5b.
    static func sudokuFingerprint(_ seed: UInt64) -> UInt64 {
        return Fingerprint.solution(GridFiller.fill(SplitMix64(seed: seed)))
    }

    /// A fingerprint in `seen` or in `excluded` advances k. Callers must pass the same
    /// `excluded` set, `fingerprintOf` and `maxTries` every time they extend one state.
    /// `isCancelled` (fix-review H1) is checked before each level; when it returns true the loop stops with the levels
    /// resolved so far (a valid prefix: extending it later gives the same result) and returns false.
    /// `fingerprintOf` maps a base seed to its dedupe fingerprint (default: the sudoku solution fingerprint).
    /// `maxTries` (minefield, plan §3.5): when k = 0..<maxTries all collide, k = maxTries - 1 is accepted anyway (its
    /// layout class repeats; the open cells differ). nil = no limit (classic and killer, unchanged).
    @discardableResult
    mutating func extend(to count: Int, excluded: Set<UInt64> = [], isCancelled: () -> Bool = { false },
                         fingerprintOf: (_ seed: UInt64) -> UInt64 = SubSeedState.sudokuFingerprint,
                         maxTries: Int? = nil,
                         seedFor: (_ level: Int, _ k: Int) -> UInt64) -> Bool {
        let lastTry: Int = maxTries.map { (tries: Int) -> Int in Swift.max(1, tries) - 1 } ?? Int.max
        while subSeeds.count < count {
            if isCancelled() { return false }
            let level = subSeeds.count + 1
            var k = 0
            var found = false
            while !found {
                let fp = fingerprintOf(seedFor(level, k))
                if (seen.contains(fp) || excluded.contains(fp)) && k < lastTry {
                    k += 1
                } else {
                    seen.insert(fp)
                    orderedFingerprints.append(fp)
                    subSeeds.append(k)
                    found = true
                }
            }
        }
        return true
    }
}

/// Thread-safe memo of resolved sub-seed prefixes. The lock is held only here and the
/// seed closure never re-enters the cache. Every caller passes the dedupe rule of its key (`fingerprintOf`,
/// `maxTries`, `LevelCatalog.dedupe`) explicitly, the same for every call on one key.
final class SubSeedCache: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [String: SubSeedState] = [:]

    func subSeeds(key: String, through n: Int, excluded: Set<UInt64> = [],
                  fingerprintOf: (_ seed: UInt64) -> UInt64,
                  maxTries: Int?,
                  seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        var state = states[key] ?? SubSeedState()
        if state.subSeeds.count < n {
            state.extend(to: n, excluded: excluded, fingerprintOf: fingerprintOf, maxTries: maxTries,
                         seedFor: seedFor)
            states[key] = state
        }
        return Array(state.subSeeds.prefix(n))
    }

    /// `subSeeds` that stops between levels once `isCancelled` returns true (fix-review H1) and then returns nil; the
    /// levels resolved so far are kept (a valid prefix).
    func subSeedsUnlessCancelled(key: String, through n: Int, excluded: Set<UInt64> = [],
                                 isCancelled: () -> Bool,
                                 fingerprintOf: (_ seed: UInt64) -> UInt64,
                                 maxTries: Int?,
                                 seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int]? {
        lock.lock()
        defer { lock.unlock() }
        var state = states[key] ?? SubSeedState()
        var complete = true
        if state.subSeeds.count < n {
            complete = state.extend(to: n, excluded: excluded, isCancelled: isCancelled,
                                    fingerprintOf: fingerprintOf, maxTries: maxTries, seedFor: seedFor)
            states[key] = state
        }
        if !complete || state.subSeeds.count < n { return nil }
        return Array(state.subSeeds.prefix(n))
    }

    /// `fingerprints` that stops between levels once `isCancelled` returns true (fix-review H1) and then returns nil;
    /// the levels resolved so far are kept (a valid prefix).
    func fingerprintsUnlessCancelled(key: String, through n: Int, excluded: Set<UInt64> = [],
                                     isCancelled: () -> Bool,
                                     fingerprintOf: (_ seed: UInt64) -> UInt64,
                                     maxTries: Int?,
                                     seedFor: (_ level: Int, _ k: Int) -> UInt64) -> Set<UInt64>? {
        if n <= 0 { return [] }
        lock.lock()
        defer { lock.unlock() }
        var state = states[key] ?? SubSeedState()
        var complete = true
        if state.subSeeds.count < n {
            complete = state.extend(to: n, excluded: excluded, isCancelled: isCancelled,
                                    fingerprintOf: fingerprintOf, maxTries: maxTries, seedFor: seedFor)
            states[key] = state
        }
        if !complete || state.subSeeds.count < n { return nil }
        return Set(state.orderedFingerprints.prefix(n))
    }

    /// Fingerprints of exactly levels 1...n of `key` (never of levels beyond n, even when
    /// the state was extended further).
    func fingerprints(key: String, through n: Int, excluded: Set<UInt64> = [],
                      fingerprintOf: (_ seed: UInt64) -> UInt64,
                      maxTries: Int?,
                      seedFor: (_ level: Int, _ k: Int) -> UInt64) -> Set<UInt64> {
        if n <= 0 { return [] }
        lock.lock()
        defer { lock.unlock() }
        var state = states[key] ?? SubSeedState()
        if state.subSeeds.count < n {
            state.extend(to: n, excluded: excluded, fingerprintOf: fingerprintOf, maxTries: maxTries,
                         seedFor: seedFor)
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
