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

    /// Band for any difficulty in classic mode (a killer custom difficulty falls back to the default classic custom).
    public static func classicBand(for difficulty: Difficulty) -> ClassicBand {
        switch difficulty {
        case .preset(let preset):
            return classicBand(preset)
        case .customClassic(let custom):
            return classicBand(custom: custom)
        case .customKiller:
            return classicBand(custom: ClassicCustom())
        }
    }
}
