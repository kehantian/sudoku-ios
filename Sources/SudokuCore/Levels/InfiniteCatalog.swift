import Foundation

/// Infinite streams per (mode, difficulty.key) (PLAN-v2 §7.2-7.3).
///
/// Index n of a stream uses the seed of `SeedDerivation.infiniteKey(..., index: n, sub: k)` with the
/// smallest k whose solution fingerprint is neither one of the 1200 fixed levels of the same mode
/// nor one of indices 1...n-1 of the same stream. The sequence is a pure function of the stream,
/// identical on every device.
///
/// `baseSeed` replays the stream prefix the first time an index is reached in a process, so it must
/// only be called off the main thread (it is reached through `PuzzleGenerator.generate`).
public enum InfiniteCatalog {
    private static let cache = SubSeedCache()

    /// Stream key "<mode>/<difficulty.key>" (custom parameters key their own stream).
    public static func streamKey(mode: GameMode, difficulty: Difficulty) -> String {
        return mode.rawValue + "/" + difficulty.key
    }

    /// Base seed of (mode, difficultyKey, index, sub-seed k).
    public static func seed(mode: GameMode, difficultyKey: String, index: Int, sub: Int) -> UInt64 {
        let key = SeedDerivation.infiniteKey(mode: mode.rawValue, difficultyKey: difficultyKey, index: index, sub: sub)
        return SeedDerivation.baseSeed(forKey: key)
    }

    /// Sub-seeds k for indices 1...n of one stream (memoised per stream).
    public static func subSeeds(mode: GameMode, difficulty: Difficulty, through n: Int) -> [Int] {
        if n <= 0 { return [] }
        // Lock order: the exclusion set is computed before the infinite cache's lock is taken.
        let excluded: Set<UInt64> = LevelCatalog.allFingerprints(mode: mode)
        let difficultyKey: String = difficulty.key
        let key: String = streamKey(mode: mode, difficulty: difficulty)
        return cache.subSeeds(key: key, through: n, excluded: excluded) { (index: Int, k: Int) -> UInt64 in
            return InfiniteCatalog.seed(mode: mode, difficultyKey: difficultyKey, index: index, sub: k)
        }
    }

    /// Base seed and sub-seed of stream index `index` (indices below 1 are treated as index 1).
    public static func baseSeed(mode: GameMode, difficulty: Difficulty, index: Int) -> (seed: UInt64, subSeed: Int) {
        let n = max(1, index)
        let ks = subSeeds(mode: mode, difficulty: difficulty, through: n)
        let k = ks[n - 1]
        return (seed(mode: mode, difficultyKey: difficulty.key, index: n, sub: k), k)
    }
}
