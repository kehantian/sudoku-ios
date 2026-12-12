import Foundation

/// A generated puzzle plus the metadata of its generation.
public struct GeneratedPuzzle: Codable, Hashable, Sendable {
    public let request: GenerationRequest
    public let puzzle: Puzzle
    public let grade: Grade
    public let baseSeed: UInt64
    /// Dedupe sub-seed k (levels and infinite streams; 0 for random games and custom levels).
    public let subSeed: Int
    /// Attempts consumed.
    public let attempts: Int
    /// False when the deterministic fallback candidate was used.
    public let inBand: Bool
    /// Total solver nodes spent.
    public let workNodes: Int

    public init(request: GenerationRequest, puzzle: Puzzle, grade: Grade, baseSeed: UInt64,
                subSeed: Int, attempts: Int, inBand: Bool, workNodes: Int) {
        self.request = request
        self.puzzle = puzzle
        self.grade = grade
        self.baseSeed = baseSeed
        self.subSeed = subSeed
        self.attempts = attempts
        self.inBand = inBand
        self.workNodes = workNodes
    }
}

/// Facade: GenerationRequest -> GeneratedPuzzle. Pure, synchronous and deterministic.
public enum PuzzleGenerator {
    /// Returns nil only if `isCancelled` returned true. `isCancelled` is also polled during the seed resolution of
    /// levels and infinite streams (between levels / indices, fix-review H1); that never changes a result.
    public static func generate(_ request: GenerationRequest, isCancelled: (() -> Bool)? = nil) -> GeneratedPuzzle? {
        if let cancelled = isCancelled, cancelled() { return nil }
        guard let seed = cancellableSeeds(for: request, isCancelled: isCancelled) else { return nil }
        if let cancelled = isCancelled, cancelled() { return nil }
        switch request.mode {
        case .classic:
            let band = Tuning.classicBand(for: request.difficulty)
            guard let r = ClassicGenerator.generate(baseSeed: seed.baseSeed, band: band, isCancelled: isCancelled) else {
                return nil
            }
            let puzzle = Puzzle(mode: .classic, givens: r.givens, solution: r.solution, cages: [])
            return GeneratedPuzzle(request: request, puzzle: puzzle, grade: r.grade, baseSeed: seed.baseSeed,
                                   subSeed: seed.subSeed, attempts: r.attempts, inBand: r.inBand, workNodes: r.nodes)
        case .killer:
            let config = Tuning.killerConfig(for: request.difficulty)
            guard let r = KillerGenerator.generate(baseSeed: seed.baseSeed, config: config, isCancelled: isCancelled) else {
                return nil
            }
            let puzzle = Puzzle(mode: .killer, givens: r.givens, solution: r.solution, cages: r.cages)
            return GeneratedPuzzle(request: request, puzzle: puzzle, grade: r.grade, baseSeed: seed.baseSeed,
                                   subSeed: seed.subSeed, attempts: r.attempts, inBand: r.inBand, workNodes: r.nodes)
        case .minefield:
            let band = MineTuning.band(for: request.difficulty)
            guard let r = MineGenerator.generate(baseSeed: seed.baseSeed, band: band, isCancelled: isCancelled) else {
                return nil
            }
            // `workNodes` carries the generator's work units (deterministic, like the sudoku solver nodes).
            return GeneratedPuzzle(request: request, puzzle: r.board.puzzle, grade: r.grade, baseSeed: seed.baseSeed,
                                   subSeed: seed.subSeed, attempts: r.attempts, inBand: r.inBand, workNodes: r.work)
        }
    }

    /// `seeds(for:)` that returns nil once `isCancelled` returns true during a level or infinite seed resolution
    /// (fix-review H1). With `isCancelled` nil, or for sources without a resolution, it is `seeds(for:)` itself.
    static func cancellableSeeds(for request: GenerationRequest,
                                 isCancelled: (() -> Bool)?) -> (baseSeed: UInt64, subSeed: Int)? {
        guard isCancelled != nil, request.mode != .minefield else { return seeds(for: request) }
        switch request.source {
        case .level(let n):
            if case .preset(let preset) = request.difficulty {
                guard let resolved = LevelCatalog.cancellableBaseSeed(mode: request.mode, preset: preset,
                                                                      level: max(1, n), isCancelled: isCancelled) else {
                    return nil
                }
                return (resolved.seed, resolved.subSeed)
            }
            return seeds(for: request)
        case .random:
            return seeds(for: request)
        case .infinite(let n):
            guard let resolved = InfiniteCatalog.cancellableBaseSeed(mode: request.mode, difficulty: request.difficulty,
                                                                     index: max(1, n), isCancelled: isCancelled) else {
                return nil
            }
            return (resolved.seed, resolved.subSeed)
        }
    }

    /// Base seed and sub-seed of a request (PLAN 2.3 / 2.9, PLAN-v2 §7.3). Minefield: `minefieldSeeds(for:)`.
    public static func seeds(for request: GenerationRequest) -> (baseSeed: UInt64, subSeed: Int) {
        if request.mode == .minefield { return minefieldSeeds(for: request) }
        switch request.source {
        case .level(let n):
            let level = max(1, n)
            switch request.difficulty {
            case .preset(let preset):
                let resolved = LevelCatalog.baseSeed(mode: request.mode, preset: preset, level: level)
                return (resolved.seed, resolved.subSeed)
            case .customClassic, .customKiller, .customMinefield:
                let key = SeedDerivation.levelKey(mode: request.mode.rawValue, difficultyKey: request.difficulty.key,
                                                  level: level, sub: 0)
                return (SeedDerivation.baseSeed(forKey: key), 0)
            }
        case .random(let value):
            let key = SeedDerivation.randomKey(mode: request.mode.rawValue, difficultyKey: request.difficulty.key,
                                               randomSeed: value)
            return (SeedDerivation.baseSeed(forKey: key), 0)
        case .infinite(let n):
            let resolved = InfiniteCatalog.baseSeed(mode: request.mode, difficulty: request.difficulty, index: max(1, n))
            return (resolved.seed, resolved.subSeed)
        }
    }

    /// Minefield seeds (M5a): the `MineTuning` seed helpers ("minefield.v1" in the mode field, `GameMode.seedName`)
    /// with sub-seed 0 for every source. There is no catalog dedupe yet: the `LevelCatalog` / `InfiniteCatalog` hooks
    /// (`fingerprintOf:`, `maxTries:`) arrive in M5b and may then pick a sub-seed above 0 for some levels. Nothing
    /// shipped with these seeds; classic and killer never come here.
    static func minefieldSeeds(for request: GenerationRequest) -> (baseSeed: UInt64, subSeed: Int) {
        let key: String = request.difficulty.key
        switch request.source {
        case .level(let n):
            return (MineTuning.levelSeed(difficultyKey: key, level: max(1, n), sub: 0), 0)
        case .random(let value):
            return (MineTuning.randomSeed(difficultyKey: key, randomSeed: value), 0)
        case .infinite(let n):
            return (MineTuning.infiniteSeed(difficultyKey: key, index: max(1, n), sub: 0), 0)
        }
    }
}
