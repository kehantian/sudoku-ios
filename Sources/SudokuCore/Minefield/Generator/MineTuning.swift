import Foundation

/// Acceptance band and search limits of the minefield generator (plan §3.3, D20). Same shape as `ClassicBand`, plus
/// the mines per unit `n` and the `zeroFirst` digging switch.
///
/// The three difficulty knobs: `n` (scale), the clue range (`minClues` stops the digging, `maxClues` rejects puzzles
/// that could not be dug far enough) and the reasoning ceiling (`digMaxLevel` caps the techniques while digging,
/// `minLevel` rejects puzzles that never need a hard enough step).
public struct MineBand: Hashable, Sendable {
    /// Mines per row, column and box.
    public let n: Int
    /// Digging never goes below this clue count.
    public let minClues: Int
    /// Accepted clue count upper bound.
    public let maxClues: Int
    /// Highest `MineTechniqueLevel` allowed while digging (every closed cell is verified with it).
    public let digMaxLevel: Int
    /// Accepted grade levels (the hardest step of the puzzle).
    public let minLevel: Int
    public let maxLevel: Int
    /// Attempts (dig orders) per level; at least one attempt always runs.
    public let maxAttempts: Int
    /// Dig the cells whose clue is 0 first (stable: the shuffled order is kept inside both groups; plan §1.3).
    public let zeroFirst: Bool

    public init(n: Int, minClues: Int, maxClues: Int, digMaxLevel: Int, minLevel: Int, maxLevel: Int,
                maxAttempts: Int, zeroFirst: Bool = false) {
        self.n = n
        self.minClues = minClues
        self.maxClues = maxClues
        self.digMaxLevel = digMaxLevel
        self.minLevel = minLevel
        self.maxLevel = maxLevel
        self.maxAttempts = maxAttempts
        self.zeroFirst = zeroFirst
    }

    /// Distance of a grade level from the accepted level range (0 inside).
    public func levelDistance(_ level: Int) -> Int {
        if level < minLevel { return minLevel - level }
        if level > maxLevel { return level - maxLevel }
        return 0
    }

    public func accepts(level: Int, clues: Int) -> Bool {
        return levelDistance(level) == 0 && clues <= maxClues
    }

    /// Fallback ranking (lower is better), as `ClassicBand.score`: 10 × level distance + clues above `maxClues`.
    public func score(level: Int, clues: Int) -> Int {
        return 10 * levelDistance(level) + max(0, clues - maxClues)
    }
}

/// Every tunable number of the minefield generator (plan §3.4, same role as `Tuning`).
///
/// **Changing anything that alters generated content (bands, budgets, attempts, the dig loop) requires bumping
/// `seedNamespace`** (D23), never `SeedDerivation.version` (that would change every classic and killer level).
///
/// PROVISIONAL (M4): the preset bands are the placeholder values of plan §4.1 and the budgets are first guesses.
/// KT decides K-M2 (expert tier), K-M12 (custom difficulty), K-M16 (clue ranges) and K-M20 (L5 in expert) after
/// the E4 experiment (`MineExperimentTests.testE4…`); the values are replaced then, before any level ships.
public enum MineTuning {
    /// Seed namespace of the minefield mode (D23). M5 makes `GameMode.minefield.seedName` return it, so the mode
    /// field of the `SeedDerivation` keys reads "minefield.v1" while classic and killer keep their raw values.
    public static let seedNamespace: String = "minefield.v1"

    /// Node cap of the uniqueness counter where a bounded check is wanted (debug assertion; plan §3.4).
    public static let counterNodeCap: Int = 100_000

    /// PROVISIONAL: work units of one grade while digging (an exhausted grade counts as "not solved", so the cell
    /// stays open). M3's prototype graded L5 puzzles with up to ~0.75M units.
    public static let gradeBudget: Int = 2_000_000

    /// PROVISIONAL: no new attempt starts once a level has spent this many work units (the first attempt always
    /// runs, so the total can exceed it by one attempt). Rule of plan §2.7: CI p95 × 3 ≤ 2.5 s.
    public static let levelBudget: Int = 150_000_000

    public static let presetAttempts: Int = 24
    public static let customAttempts: Int = 8

    /// Sub-seed retries per stream index before a repeated layout class is accepted (D22, plan §3.5). Used by the
    /// catalog dedupe in M5.
    public static let dedupeMaxTries: Int = 64

    // MARK: Bands

    /// PROVISIONAL preset bands (plan §4.1 placeholders; K-M2, K-M16, K-M20 pending):
    /// easy N=1 clues 20–28 dig L2 accept L1–L2; medium N=2 20–30 L3 L2–L3; hard N=3 20–32 L4 L3–L4;
    /// expert N=3 14–26 L5 L4–L5.
    public static func band(_ preset: Preset) -> MineBand {
        switch preset {
        case .easy:
            return MineBand(n: 1, minClues: 20, maxClues: 28, digMaxLevel: 2, minLevel: 1, maxLevel: 2,
                            maxAttempts: presetAttempts)
        case .medium:
            return MineBand(n: 2, minClues: 20, maxClues: 30, digMaxLevel: 3, minLevel: 2, maxLevel: 3,
                            maxAttempts: presetAttempts)
        case .hard:
            return MineBand(n: 3, minClues: 20, maxClues: 32, digMaxLevel: 4, minLevel: 3, maxLevel: 4,
                            maxAttempts: presetAttempts)
        case .expert:
            // K-M2: N=3 (alternative N=4); K-M20: L5 allowed.
            return MineBand(n: 3, minClues: 14, maxClues: 26, digMaxLevel: 5, minLevel: 4, maxLevel: 5,
                            maxAttempts: presetAttempts)
        }
    }

    /// Custom (plan §4.3, PROVISIONAL with K-M12): dig down to `clues` with techniques up to `maxTechnique`, accept
    /// any level up to it and at most `clues + 2` clues (the same rule as `Tuning.classicBand(custom:)`).
    public static func band(custom: MinefieldCustom) -> MineBand {
        let c = custom.clamped
        return MineBand(n: c.mines, minClues: c.clues, maxClues: c.clues + 2, digMaxLevel: c.maxTechnique,
                        minLevel: 0, maxLevel: c.maxTechnique, maxAttempts: customAttempts)
    }

    // MARK: Seeds

    /// Difficulty key of a preset in seed strings (same as `Difficulty.key`).
    public static func difficultyKey(_ preset: Preset) -> String {
        return preset.rawValue
    }

    /// Base seed of a minefield level: `SeedDerivation.levelKey` with `seedNamespace` in the mode field
    /// ("sudoku-v1|minefield.v1|<difficultyKey>|<level>|<sub>").
    public static func levelSeed(difficultyKey: String, level: Int, sub: Int) -> UInt64 {
        return SeedDerivation.baseSeed(forKey: SeedDerivation.levelKey(mode: seedNamespace,
                                                                       difficultyKey: difficultyKey,
                                                                       level: level, sub: sub))
    }

    /// Base seed of a legacy random minefield game ("sudoku-v1|minefield.v1|<difficultyKey>|r<seed>|0").
    public static func randomSeed(difficultyKey: String, randomSeed: UInt64) -> UInt64 {
        return SeedDerivation.baseSeed(forKey: SeedDerivation.randomKey(mode: seedNamespace,
                                                                        difficultyKey: difficultyKey,
                                                                        randomSeed: randomSeed))
    }

    /// Base seed of an infinite-stream entry ("sudoku-v1|inf|minefield.v1|<difficultyKey>|<index>|<sub>").
    public static func infiniteSeed(difficultyKey: String, index: Int, sub: Int) -> UInt64 {
        return SeedDerivation.baseSeed(forKey: SeedDerivation.infiniteKey(mode: seedNamespace,
                                                                          difficultyKey: difficultyKey,
                                                                          index: index, sub: sub))
    }
}
