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
/// Preset bands: decided by KT on 2026-12-11/12 after the E4 experiment (K-M2, K-M12, K-M16, K-M20); the hard band
/// (clues 21–32, accept L3–L5) was confirmed by KT on 2026-12-12 after the E5 supplementary experiment
/// (`MineExperimentTests.testE5HardExpertSupplementary`). The budgets and attempt counts are still PROVISIONAL.
public enum MineTuning {
    /// Seed namespace of the minefield mode (D23). `GameMode.minefield.seedName` returns it (M5a), so the mode
    /// field of the `SeedDerivation` keys reads "minefield.v1" while classic and killer keep their raw values.
    ///
    /// The preset bands changed on 2026-12-12 (K-M2/K-M16/K-M20) before any minefield level shipped, so no bump was
    /// needed for that change.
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

    /// Sub-seed retries per level / stream index before a repeated layout class is accepted (D22, plan §3.5): the
    /// `maxTries` of the minefield catalog dedupe (`LevelCatalog.dedupe`, M5b).
    public static let dedupeMaxTries: Int = 64

    // MARK: Bands

    /// Preset bands (plan §4.1), decided by KT 2026-12-11/12:
    /// - easy (K-M16): N=1, clues 20–28, dig L2, accept L1–L2, `zeroFirst` on.
    /// - medium (K-M16): N=2, clues 20–30, dig L3, accept L2–L3.
    /// - hard (K-M16, K-M20): N=3, dig L5 (L5 allowed); distinguished from expert by more clues.
    ///   Clues 21–32 and accept L3–L5, confirmed by KT 2026-12-12 after E5. Accept L3–L5 because E4 showed that L4
    ///   almost never is the hardest step in minefield (E4 hard, dig L4: 100/100 puzzles topped out at L3, none used
    ///   L4), so a floor of L4 would in practice demand L5 and make hard an expert with more clues, while a floor of
    ///   L3 is what every E4 hard puzzle already reached (N=3 digs to the bottom at the L5 cap ended at L2 in only
    ///   4/200).
    /// - expert (K-M2, K-M16, K-M20): N=3 (not N=4, not hidden), clues 14–20, dig L5, accept L4–L5.
    public static func band(_ preset: Preset) -> MineBand {
        switch preset {
        case .easy:
            return MineBand(n: 1, minClues: 20, maxClues: 28, digMaxLevel: 2, minLevel: 1, maxLevel: 2,
                            maxAttempts: presetAttempts, zeroFirst: true)
        case .medium:
            return MineBand(n: 2, minClues: 20, maxClues: 30, digMaxLevel: 3, minLevel: 2, maxLevel: 3,
                            maxAttempts: presetAttempts)
        case .hard:
            // Clue range 21–32 and accept range L3–L5 (KT confirmed 2026-12-12 after E5).
            return MineBand(n: 3, minClues: 21, maxClues: 32, digMaxLevel: 5, minLevel: 3, maxLevel: 5,
                            maxAttempts: presetAttempts)
        case .expert:
            return MineBand(n: 3, minClues: 14, maxClues: 20, digMaxLevel: 5, minLevel: 4, maxLevel: 5,
                            maxAttempts: presetAttempts)
        }
    }

    /// Custom (plan §4.3, K-M12 decided by KT 2026-12-11/12): dig down to `clues` with techniques up to
    /// `maxTechnique`, accept any level up to it and at most `clues + 2` clues (the same rule as
    /// `Tuning.classicBand(custom:)`).
    public static func band(custom: MinefieldCustom) -> MineBand {
        let c = custom.clamped
        return MineBand(n: c.mines, minClues: c.clues, maxClues: c.clues + 2, digMaxLevel: c.maxTechnique,
                        minLevel: 0, maxLevel: c.maxTechnique, maxAttempts: customAttempts)
    }

    /// The band of any difficulty in minefield mode: a preset's band, a minefield custom's band, and the default
    /// `MinefieldCustom()` for a classic or killer custom difficulty (the same cross-fallback as
    /// `Tuning.classicBand(for:)` and `Tuning.killerConfig(for:)`).
    public static func band(for difficulty: Difficulty) -> MineBand {
        switch difficulty {
        case .preset(let preset):
            return band(preset)
        case .customMinefield(let custom):
            return band(custom: custom)
        case .customClassic, .customKiller:
            return band(custom: MinefieldCustom())
        }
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
