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
        guard isCancelled != nil else { return seeds(for: request) }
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

    /// Base seed and sub-seed of a request (PLAN 2.3 / 2.9, PLAN-v2 §7.3). The mode field of every seed key is
    /// `request.mode.seedName` (the raw value for classic and killer, unchanged; "minefield.v1" for minefield, D23).
    /// Minefield preset levels and infinite streams go through `LevelCatalog` / `InfiniteCatalog` with the layout
    /// dedupe (M5b, plan §3.5); custom levels and random games use sub-seed 0 as in the sudoku modes.
    public static func seeds(for request: GenerationRequest) -> (baseSeed: UInt64, subSeed: Int) {
        switch request.source {
        case .level(let n):
            let level = max(1, n)
            switch request.difficulty {
            case .preset(let preset):
                let resolved = LevelCatalog.baseSeed(mode: request.mode, preset: preset, level: level)
                return (resolved.seed, resolved.subSeed)
            case .customClassic, .customKiller, .customMinefield:
                let key = SeedDerivation.levelKey(mode: request.mode.seedName, difficultyKey: request.difficulty.key,
                                                  level: level, sub: 0)
                return (SeedDerivation.baseSeed(forKey: key), 0)
            }
        case .random(let value):
            let key = SeedDerivation.randomKey(mode: request.mode.seedName, difficultyKey: request.difficulty.key,
                                               randomSeed: value)
            return (SeedDerivation.baseSeed(forKey: key), 0)
        case .infinite(let n):
            let resolved = InfiniteCatalog.baseSeed(mode: request.mode, difficulty: request.difficulty, index: max(1, n))
            return (resolved.seed, resolved.subSeed)
        }
    }
}
