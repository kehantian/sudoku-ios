import Foundation

/// Infinite streams per (mode, difficulty.key) (PLAN-v2 §7.2-7.3).
///
/// Index n of a stream uses the seed of `SeedDerivation.infiniteKey(..., index: n, sub: k)` with the
/// smallest k whose solution fingerprint is neither one of the 1200 fixed levels of the same mode
/// nor one of indices 1...n-1 of the same stream. The sequence is a pure function of the stream,
/// identical on every device.
///
/// "Solution fingerprint" is the dedupe fingerprint of the mode (`LevelCatalog.dedupe`): classic and killer use the
/// sudoku solution fingerprint without a retry limit (unchanged); minefield (M5b, plan §3.5) uses the D4-canonical
/// layout fingerprint with `n` taken from `MineTuning.band(for:)` of the stream's difficulty. If all
/// `MineTuning.dedupeMaxTries` attempts collide, the final attempt is accepted even though its layout repeats.
///
/// `baseSeed` replays the stream prefix the first time an index is reached in a process, so it must
/// only be called off the main thread (it is reached through `PuzzleGenerator.generate`).
public enum InfiniteCatalog {
    private static let cache = SubSeedCache()

    /// Stream key "<mode>/<difficulty.key>" (custom parameters key their own stream).
    public static func streamKey(mode: GameMode, difficulty: Difficulty) -> String {
        return mode.rawValue + "/" + difficulty.key
    }

    /// Base seed of (mode, difficultyKey, index, sub-seed k). The mode field is `mode.seedName` (unchanged for classic
    /// and killer; "minefield.v1" for minefield, the same as `MineTuning.infiniteSeed`).
    public static func seed(mode: GameMode, difficultyKey: String, index: Int, sub: Int) -> UInt64 {
        let key = SeedDerivation.infiniteKey(mode: mode.seedName, difficultyKey: difficultyKey, index: index, sub: sub)
        return SeedDerivation.baseSeed(forKey: key)
    }

    /// The dedupe rule of a stream (`LevelCatalog.dedupe(mode:n:)`); minefield uses the mines per unit of the
    /// stream's band.
    static func dedupe(mode: GameMode, difficulty: Difficulty) -> (fingerprintOf: (UInt64) -> UInt64, maxTries: Int?) {
        let n: Int = mode == .minefield ? MineTuning.band(for: difficulty).n : 0
        return LevelCatalog.dedupe(mode: mode, n: n)
    }

    /// Sub-seeds k for indices 1...n of one stream (memoised per stream).
    public static func subSeeds(mode: GameMode, difficulty: Difficulty, through n: Int) -> [Int] {
        if n <= 0 { return [] }
        // Lock order: the exclusion set is computed before the infinite cache's lock is taken.
        let excluded: Set<UInt64> = LevelCatalog.allFingerprints(mode: mode)
        let difficultyKey: String = difficulty.key
        let key: String = streamKey(mode: mode, difficulty: difficulty)
        let rule = dedupe(mode: mode, difficulty: difficulty)
        return cache.subSeeds(key: key, through: n, excluded: excluded, fingerprintOf: rule.fingerprintOf,
                              maxTries: rule.maxTries) { (index: Int, k: Int) -> UInt64 in
            return InfiniteCatalog.seed(mode: mode, difficultyKey: difficultyKey, index: index, sub: k)
        }
    }

    /// `baseSeed(mode:difficulty:index:)` that returns nil once `isCancelled` returns true, checked between levels of
    /// the exclusion set and between indices of the stream (fix-review H1). Work done so far stays cached as a valid
    /// prefix, so later results are unchanged. With `isCancelled` nil it is `baseSeed` itself.
    static func cancellableBaseSeed(mode: GameMode, difficulty: Difficulty, index: Int,
                                    isCancelled: (() -> Bool)?) -> (seed: UInt64, subSeed: Int)? {
        guard let cancelled = isCancelled else {
            return baseSeed(mode: mode, difficulty: difficulty, index: index)
        }
        let n = max(1, index)
        guard let excluded = LevelCatalog.cancellableAllFingerprints(mode: mode, isCancelled: cancelled) else {
            return nil
        }
        let difficultyKey: String = difficulty.key
        let key: String = streamKey(mode: mode, difficulty: difficulty)
        let rule = dedupe(mode: mode, difficulty: difficulty)
        let resolved: [Int]? = cache.subSeedsUnlessCancelled(key: key, through: n, excluded: excluded,
                                                             isCancelled: cancelled,
                                                             fingerprintOf: rule.fingerprintOf,
                                                             maxTries: rule.maxTries) {
            (i: Int, k: Int) -> UInt64 in
            return InfiniteCatalog.seed(mode: mode, difficultyKey: difficultyKey, index: i, sub: k)
        }
        guard let ks = resolved else { return nil }
        let k = ks[n - 1]
        return (seed(mode: mode, difficultyKey: difficultyKey, index: n, sub: k), k)
    }

    /// Base seed and sub-seed of stream index `index` (indices below 1 are treated as index 1).
    public static func baseSeed(mode: GameMode, difficulty: Difficulty, index: Int) -> (seed: UInt64, subSeed: Int) {
        let n = max(1, index)
        let ks = subSeeds(mode: mode, difficulty: difficulty, through: n)
        let k = ks[n - 1]
        return (seed(mode: mode, difficultyKey: difficulty.key, index: n, sub: k), k)
    }
}
