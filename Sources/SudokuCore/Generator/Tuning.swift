import Foundation

/// Acceptance band and search limits for the classic generator (PLAN 2.7).
public struct ClassicBand: Hashable, Sendable {
    /// Digging never goes below this clue count.
    public let minClues: Int
    /// Technique ceiling enforced while digging; 7 = no grader guidance.
    public let digMaxLevel: Int
    /// Accepted grade levels.
    public let minLevel: Int
    public let maxLevel: Int
    /// Accepted clue count upper bound.
    public let maxClues: Int
    public let maxAttempts: Int

    public init(minClues: Int, digMaxLevel: Int, minLevel: Int, maxLevel: Int, maxClues: Int, maxAttempts: Int) {
        self.minClues = minClues
        self.digMaxLevel = digMaxLevel
        self.minLevel = minLevel
        self.maxLevel = maxLevel
        self.maxClues = maxClues
        self.maxAttempts = maxAttempts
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

    /// Fallback ranking: lower is better.
    public func score(level: Int, clues: Int) -> Int {
        return 10 * levelDistance(level) + max(0, clues - maxClues)
    }
}

/// How the killer generator repairs a non-unique cage layout (PLAN 2.8.4).
public enum CageRepairMode: String, Hashable, Sendable {
    /// Split the differing cell off as a one-cell cage.
    case split
    /// Move the differing cell into the smallest adjacent cage that can take it; split if none.
    case move
}

/// Killer generator configuration (PLAN 2.8.5).
public struct KillerConfig: Hashable, Sendable {
    /// `weights[s]` = weight of cage size `s` (index 0 unused); max cage size = `weights.count - 1`.
    public let weights: [Int]
    /// Number of revealed digits (placed in 180-degree symmetric pairs).
    public let givens: Int
    public let repair: CageRepairMode
    /// Accepted grade levels (custom: 0...6 = any).
    public let minLevel: Int
    public let maxLevel: Int
    public let maxAttempts: Int

    public init(weights: [Int], givens: Int, repair: CageRepairMode, minLevel: Int, maxLevel: Int, maxAttempts: Int) {
        self.weights = weights
        self.givens = givens
        self.repair = repair
        self.minLevel = minLevel
        self.maxLevel = maxLevel
        self.maxAttempts = maxAttempts
    }

    public var maxCage: Int {
        return max(1, weights.count - 1)
    }

    public func levelDistance(_ level: Int) -> Int {
        if level < minLevel { return minLevel - level }
        if level > maxLevel { return level - maxLevel }
        return 0
    }

    public func accepts(level: Int) -> Bool {
        return levelDistance(level) == 0
    }
}

/// Every tunable number of the generators lives here. Changing anything that alters
/// level content requires bumping `SeedDerivation.version`.
public enum Tuning {
    // MARK: Classic

    /// Node cap of a single uniqueness check while digging (capped = treated as not unique).
    public static let classicNodeCap: Int = 200_000
    public static let classicPresetAttempts: Int = 120
    public static let classicCustomAttempts: Int = 40

    public static func classicBand(_ preset: Preset) -> ClassicBand {
        switch preset {
        case .easy:
            return ClassicBand(minClues: 36, digMaxLevel: 2, minLevel: 1, maxLevel: 2, maxClues: 40, maxAttempts: classicPresetAttempts)
        case .medium:
            return ClassicBand(minClues: 30, digMaxLevel: 3, minLevel: 2, maxLevel: 3, maxClues: 34, maxAttempts: classicPresetAttempts)
        case .hard:
            return ClassicBand(minClues: 24, digMaxLevel: 5, minLevel: 3, maxLevel: 5, maxClues: 31, maxAttempts: classicPresetAttempts)
        case .expert:
            return ClassicBand(minClues: 22, digMaxLevel: 7, minLevel: 5, maxLevel: 7, maxClues: 28, maxAttempts: classicPresetAttempts)
        }
    }

    /// Custom: dig down to `clues` using techniques up to `maxTechnique`; accept level <= M and clues <= T + 2.
    public static func classicBand(custom: ClassicCustom) -> ClassicBand {
        let c = custom.clamped
        return ClassicBand(minClues: c.clues, digMaxLevel: c.maxTechnique, minLevel: 0, maxLevel: c.maxTechnique,
                           maxClues: c.clues + 2, maxAttempts: classicCustomAttempts)
    }

    /// Band for any difficulty in classic mode (a killer or minefield custom difficulty falls back to the default
    /// classic custom).
    public static func classicBand(for difficulty: Difficulty) -> ClassicBand {
        switch difficulty {
        case .preset(let preset):
            return classicBand(preset)
        case .customClassic(let custom):
            return classicBand(custom: custom)
        case .customKiller, .customMinefield:
            return classicBand(custom: ClassicCustom())
        }
    }

    // MARK: Killer

    /// Node cap of a single killer uniqueness check (capped = reject the attempt).
    public static let killerNodeCap: Int = 50_000
    /// Repair rounds per attempt (the attempt makes at most `killerMaxRepairs + 1` checks).
    public static let killerMaxRepairs: Int = 12
    /// No new attempt starts once this many solver nodes were spent on a level.
    public static let killerLevelNodeBudget: Int = 1_500_000
    public static let killerMaxAttempts: Int = 16

    /// Cage-size weights for a maximum cage size 2...5 (index = size).
    public static func killerWeights(maxCage: Int) -> [Int] {
        switch clampInt(maxCage, KillerCustom.cageRange) {
        case 2:
            return [0, 0, 1]
        case 3:
            return [0, 0, 5, 5]
        case 4:
            return [0, 0, 3, 4, 3]
        default:
            return [0, 0, 2, 4, 3, 1]
        }
    }

    public static func killerConfig(_ preset: Preset) -> KillerConfig {
        switch preset {
        case .easy:
            return KillerConfig(weights: [0, 0, 5, 5], givens: 8, repair: .split, minLevel: 1, maxLevel: 2,
                                maxAttempts: killerMaxAttempts)
        case .medium:
            return KillerConfig(weights: [0, 0, 4, 4, 2], givens: 0, repair: .split, minLevel: 3, maxLevel: 3,
                                maxAttempts: killerMaxAttempts)
        case .hard:
            return KillerConfig(weights: [0, 0, 3, 4, 3], givens: 0, repair: .move, minLevel: 4, maxLevel: 5,
                                maxAttempts: killerMaxAttempts)
        case .expert:
            return KillerConfig(weights: [0, 0, 2, 4, 3, 1], givens: 0, repair: .move, minLevel: 5, maxLevel: 6,
                                maxAttempts: killerMaxAttempts)
        }
    }

    /// Custom: accepts the first unique layout (any level).
    public static func killerConfig(custom: KillerCustom) -> KillerConfig {
        let c = custom.clamped
        return KillerConfig(weights: killerWeights(maxCage: c.maxCageSize), givens: c.givens, repair: .move,
                            minLevel: 0, maxLevel: KillerTechnique.beyond, maxAttempts: killerMaxAttempts)
    }

    /// Config for any difficulty in killer mode (a classic or minefield custom difficulty falls back to the default
    /// killer custom).
    public static func killerConfig(for difficulty: Difficulty) -> KillerConfig {
        switch difficulty {
        case .preset(let preset):
            return killerConfig(preset)
        case .customKiller(let custom):
            return killerConfig(custom: custom)
        case .customClassic, .customMinefield:
            return killerConfig(custom: KillerCustom())
        }
    }
}
