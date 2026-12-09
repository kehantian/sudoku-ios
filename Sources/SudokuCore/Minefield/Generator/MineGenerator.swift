import Foundation

/// One dig of a layout (one attempt): which cells stay open, the grade of the result and the work spent.
public struct MineDigResult: Hashable, Sendable {
    /// Open (clue) cells left after digging.
    public let open: MineBits
    /// Grade of the dug puzzle with every technique (`MineTechniqueLevel.highest`). Always solved, with
    /// `level <= band.digMaxLevel` (or level 1 when nothing could be closed).
    public let grade: Grade
    /// Work units spent (dig grades plus the final grade).
    public let work: Int
    /// Number of cells whose closing was graded.
    public let checks: Int

    public init(open: MineBits, grade: Grade, work: Int, checks: Int) {
        self.open = open
        self.grade = grade
        self.work = work
        self.checks = checks
    }
}

/// A generated minefield puzzle plus the metadata of its generation.
public struct MineGenerationResult: Hashable, Sendable {
    /// Puzzle and answer.
    public let board: MinefieldBoard
    /// Grade of the puzzle (solved, level 1...5).
    public let grade: Grade
    /// Attempts run (1...band.maxAttempts).
    public let attempts: Int
    /// False when no attempt was accepted by the band and the best candidate was used.
    public let inBand: Bool
    /// Total work units spent (deterministic).
    public let work: Int

    public init(board: MinefieldBoard, grade: Grade, attempts: Int, inBand: Bool, work: Int) {
        self.board = board
        self.grade = grade
        self.attempts = attempts
        self.inBand = inBand
        self.work = work
    }

    /// Number of open (clue) cells.
    public var clueCount: Int { board.open.count }
}

/// Minefield generator (plan §3.2, D19, D21). Pure, synchronous and deterministic.
///
/// - The layout comes from `SplitMix64(seed: baseSeed)` through the exact uniform `MineLayoutSampler`; every attempt
///   of a seed digs the same layout (as `ClassicGenerator` keeps one solution per seed).
/// - Attempt `a` shuffles the safe cells with `SplitMix64(seed: SeedDerivation.attemptSeed(base:attempt:))` (the
///   existing formula), starts with every safe cell open and closes the cells in that order; a cell stays closed only
///   if `MineGrader` still solves the puzzle with techniques up to `band.digMaxLevel` within
///   `MineTuning.gradeBudget` work units. Every technique is sound, so every candidate is unique and solvable
///   without guessing; by monotonicity (plan §2.3) one pass is already minimal for the ceiling, except for the cells
///   kept by `band.minClues`.
/// - The first candidate the band accepts is returned; otherwise the best by `band.score` (earliest on ties) with
///   `inBand == false`. The fully open board is a legal candidate, so there is always a result unless cancelled.
/// - Budgets are work units, never time, so the same seed gives the same puzzle on every device.
public enum MineGenerator {
    /// `isCancelled` is polled every this many dug cells (plan §3.4), plus before every attempt.
    public static let cancelCheckInterval: Int = 8

    /// The layout of `baseSeed` for `n` mines per unit.
    public static func layout(n: Int, baseSeed: UInt64) -> MineBits {
        return MineLayoutSampler.sample(n: n, seed: baseSeed)
    }

    /// Dedupe fingerprint of the layout of `baseSeed` (D22): what M5's catalog dedupe hashes per sub-seed.
    public static func layoutFingerprint(n: Int, baseSeed: UInt64) -> UInt64 {
        return MineFingerprint.layout(layout(n: n, baseSeed: baseSeed))
    }

    /// Generates a puzzle for `band` from `baseSeed`. Returns nil only if `isCancelled` returned true; cancelling
    /// never changes the result of a later uncancelled call.
    ///
    /// - `gradeBudget`: work units per dig grade (default `MineTuning.gradeBudget`).
    /// - `levelBudget`: no attempt after the first starts once the work spent reaches it (default
    ///   `MineTuning.levelBudget`).
    public static func generate(baseSeed: UInt64, band: MineBand,
                                gradeBudget: Int = MineTuning.gradeBudget,
                                levelBudget: Int = MineTuning.levelBudget,
                                isCancelled: (() -> Bool)? = nil) -> MineGenerationResult? {
        precondition(MineRules.supportedMinesPerUnit.contains(band.n), "MineGenerator: n out of range")
        if isCancelled?() == true { return nil }
        let mines = layout(n: band.n, baseSeed: baseSeed)
        var work = 0
        var best: MineDigResult? = nil
        var bestScore = Int.max
        var attempts = 0

        for attempt in 0..<max(1, band.maxAttempts) {
            if attempt > 0 && work >= levelBudget { break }
            if isCancelled?() == true { return nil }
            let seed = SeedDerivation.attemptSeed(base: baseSeed, attempt: attempt)
            guard let dug = dig(mines: mines, attemptSeed: seed, band: band, gradeBudget: gradeBudget,
                                isCancelled: isCancelled) else {
                return nil
            }
            attempts = attempt + 1
            work += dug.work
            let clues = dug.open.count
            if band.accepts(level: dug.grade.level, clues: clues) {
                return finish(mines: mines, band: band, dug: dug, attempts: attempts, inBand: true, work: work)
            }
            let score = band.score(level: dug.grade.level, clues: clues)
            if best == nil || score < bestScore {
                best = dug
                bestScore = score
            }
        }
        guard let dug = best else { return nil }
        return finish(mines: mines, band: band, dug: dug, attempts: attempts, inBand: false, work: work)
    }

    /// The safe cells of `mines` in the dig order of one attempt: ascending, shuffled with
    /// `SplitMix64(seed: attemptSeed)`, then (with `zeroFirst`) the cells with clue 0 moved to the front, both groups
    /// keeping their shuffled order.
    public static func digOrder(mines: MineBits, attemptSeed: UInt64, zeroFirst: Bool) -> [Int] {
        var rng = SplitMix64(seed: attemptSeed)
        var order = mines.complement.cells
        rng.shuffle(&order)
        guard zeroFirst else { return order }
        var zeros: [Int] = []
        var others: [Int] = []
        for cell in order {
            if MineRules.clue(at: cell, mines: mines) == 0 {
                zeros.append(cell)
            } else {
                others.append(cell)
            }
        }
        return zeros + others
    }

    /// One attempt: every safe cell open, then the cells of `digOrder` closed one by one while the grader still
    /// solves the puzzle with techniques up to `band.digMaxLevel` (each grade gets `gradeBudget` work units; an
    /// exhausted grade counts as unsolved). Stops at `band.minClues` open cells. `band.minLevel`, `maxLevel`,
    /// `maxClues` and `maxAttempts` are not used here. `isCancelled` is polled before every
    /// `cancelCheckInterval`-th cell; nil only when cancelled.
    public static func dig(mines: MineBits, attemptSeed: UInt64, band: MineBand,
                           gradeBudget: Int = MineTuning.gradeBudget,
                           isCancelled: (() -> Bool)? = nil) -> MineDigResult? {
        precondition(MineRules.isValidLayout(mines, n: band.n), "MineGenerator.dig: invalid layout")
        let n = band.n
        let clues = MineRules.clues(mines)
        let order = digOrder(mines: mines, attemptSeed: attemptSeed, zeroFirst: band.zeroFirst)
        let perGrade = max(0, gradeBudget)
        var open = mines.complement
        var work = 0
        var checks = 0
        for (k, cell) in order.enumerated() {
            if k % cancelCheckInterval == 0, isCancelled?() == true { return nil }
            // The open count only goes down, so once at the floor nothing else can be closed.
            if open.count - 1 < band.minClues { break }
            open.remove(cell)
            var budget = perGrade
            let grade = MineGrader.grade(MineSpec(n: n, open: open, clues: clues), maxLevel: band.digMaxLevel,
                                         budget: &budget)
            work += spent(perGrade, remaining: budget)
            checks += 1
            if !grade.solved {
                open.insert(cell)
            }
        }
        // Same deduction path as the last successful dig grade (lower levels are always tried first), so this is
        // solved with level <= digMaxLevel; graded again with every technique to get the real level.
        var budget = MineGrader.unlimitedBudget
        let grade = MineGrader.grade(MineSpec(n: n, open: open, clues: clues), budget: &budget)
        work += spent(MineGrader.unlimitedBudget, remaining: budget)
        return MineDigResult(open: open, grade: grade, work: work, checks: checks)
    }

    /// Work used from `budget` given what is left (an exhausted run leaves a negative remainder: count the budget).
    private static func spent(_ budget: Int, remaining: Int) -> Int {
        return remaining >= 0 ? budget - remaining : budget
    }

    private static func finish(mines: MineBits, band: MineBand, dug: MineDigResult, attempts: Int, inBand: Bool,
                               work: Int) -> MineGenerationResult {
        let board = MinefieldBoard(n: band.n, mines: mines, open: dug.open)
        #if DEBUG
        let check = MineSolver.count(board.spec, limit: 2, nodeCap: MineTuning.counterNodeCap, prefer: mines)
        assert(check.capped || check.count == 1, "MineGenerator: generated puzzle is not unique")
        #endif
        return MineGenerationResult(board: board, grade: dug.grade, attempts: attempts, inBand: inBand, work: work)
    }
}
