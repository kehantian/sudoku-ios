import Foundation

/// Result of comparing a player's board with the solution.
public enum BoardCheck: Hashable, Sendable {
    case ok
    /// Cells whose digit differs from the solution, ascending (the first is the lowest index).
    case wrong(cells: [Int])
}

/// Step-by-step explanations (PLAN-teach §3, D1, D5, D7).
///
/// Tier 1 runs the grader's own loop and `step` (`ClassicGrader.step` with the full classic set, `KillerGrader.step`
/// with the full killer set) with the recorder on, so its steps are exactly the grader's deductions. The tier-1 grade
/// (level, solved flag, pass counts) is frozen at the first point where `step` makes no progress, or at the end, and
/// equals `ClassicGrader.grade` / `KillerGrader.grade` of the start board.
///
/// When tier 1 is stuck, two explain-only tiers continue (PLAN-teach §3.3, D5; never part of a grade):
/// - Tier 2 `trial` (试数): the candidates of the empty cells, ordered by (candidate count, cell index, digit), are
///   assumed one at a time on a copy of the grid (recorder off) and propagated with the singles only (classic
///   `maxLevel` 2; killer the same plus cage combinations). The first assumption that leaves an empty cell without a
///   candidate, or a house without a place for a digit, is refuted: one `trial` step removes that candidate. If no
///   assumption fails, the scan is repeated once with the full technique set as propagation. An assumption whose
///   propagation fills the grid proves nothing and is skipped.
/// - Tier 3 `reveal` (直接给出): the empty cell with the fewest candidates (lowest index first) gets its solution digit.
/// After either, the loop goes back to tier 1. Every trial removes a candidate and every reveal fills a cell, so the
/// loop ends. A reveal needs an 81-digit solution whose digit is still a candidate; otherwise the trace stops as
/// `.unfinished`.
public enum Explainer {

    /// Cells whose non-zero digit in `values` differs from `puzzle.solution`, ascending.
    /// Only the first min(values.count, solution.count, 81) cells are compared.
    public static func check(_ values: [UInt8], puzzle: Puzzle) -> BoardCheck {
        let solution: [UInt8] = puzzle.solution
        let n: Int = min(values.count, min(solution.count, 81))
        var wrong: [Int] = []
        for i in 0..<n {
            let v: UInt8 = values[i]
            if v != 0 && v != solution[i] {
                wrong.append(i)
            }
        }
        if wrong.isEmpty { return .ok }
        return .wrong(cells: wrong)
    }

    /// Explains `puzzle` from the givens (`values` nil) or from the player's board `values` (81 digits, 0 = empty).
    ///
    /// The start board is the givens plus every player digit in a non-given cell that matches the solution: wrong
    /// digits (see `check`) are treated as empty, so passing them un-zeroed is fine. Notes play no part.
    /// `isCancelled` is checked before the first round, once per round and once per trial assumption; the result is
    /// nil only when cancelled.
    /// `memoize` (teach E4b-fix) turns on the explain-only killer memo (`ExplainMemo`: cage enumeration and subsets);
    /// the trace is identical either way, only the time differs. Classic ignores it. `false` exists for the tests that
    /// prove the identity and time both paths.
    /// `killerExtras` (teach E6): when tier 1 is stuck, try the three explain-only killer techniques (`ruleOf45Pair`,
    /// `cageClash`, `cageLock`, in that order, `KillerExtras.swift`) before tier 2; one found step is recorded, its
    /// eliminations applied, and the loop goes back to tier 1. The app passes `true`; the default `false` keeps every trace pinned
    /// before E6 unchanged. The frozen tier-1 grade is the same either way. Classic ignores it.
    public static func trace(puzzle: Puzzle, from values: [UInt8]? = nil,
                             isCancelled: (() -> Bool)? = nil, memoize: Bool = true,
                             killerExtras: Bool = false) -> SolveTrace? {
        if cancelled(isCancelled) { return nil }
        switch puzzle.mode {
        case .classic:
            return classicTrace(puzzle: puzzle, from: values, isCancelled: isCancelled)
        case .killer:
            return killerTrace(puzzle: puzzle, from: values, isCancelled: isCancelled, memoize: memoize,
                               killerExtras: killerExtras)
        case .minefield:
            return minefieldTrace()
        }
    }

    /// Diagnostics of the explain-only killer memo (fix-review M2): `trace(puzzle:from:)` with a fresh memo whose
    /// tables are cleared at `memoCapacity` entries (default: the production size), plus its counters. The trace is
    /// the same as `trace(…, memoize: true)` and `memoize: false`; only the counters are extra. Classic puzzles use no
    /// memo (all counters 0). Explain only: grading and generation never use the memo.
    /// `prewarmUnrecorded`: first run the same trace once with the recorder off on the same memo (its result is
    /// dropped), so the recorded trace answers lookups from entries learned while recording was off; the counters
    /// then cover both runs.
    public static func traceWithMemoStats(puzzle: Puzzle, from values: [UInt8]? = nil, memoCapacity: Int? = nil,
                                          prewarmUnrecorded: Bool = false) -> (trace: SolveTrace?, stats: ExplainMemoStats) {
        switch puzzle.mode {
        case .classic:
            return (trace: classicTrace(puzzle: puzzle, from: values, isCancelled: nil), stats: ExplainMemoStats())
        case .killer:
            let memo = ExplainMemo(limit: memoCapacity ?? ExplainMemo.capacity, tracksProvenance: true)
            if prewarmUnrecorded {
                _ = killerTrace(puzzle: puzzle, from: values, isCancelled: nil, memoize: true, memo: memo,
                                recording: false)
            }
            let trace: SolveTrace? = killerTrace(puzzle: puzzle, from: values, isCancelled: nil, memoize: true,
                                                 memo: memo)
            let stats = ExplainMemoStats(capacity: memo.limit, enumerationHits: memo.enumerationHits,
                                         enumerationMisses: memo.enumerationMisses, subsetHits: memo.subsetHits,
                                         subsetStores: memo.subsetStores, clears: memo.clears,
                                         recordedHitsLearnedUnrecorded: memo.recordedHitsLearnedUnrecorded)
            return (trace: trace, stats: stats)
        case .minefield:
            return (trace: minefieldTrace(), stats: ExplainMemoStats())
        }
    }

    /// Minefield puzzles are explained by `MineExplainer` (D16), never here: an empty `.invalid` trace (not reached
    /// by the app; a safe answer for a wrong call).
    private static func minefieldTrace() -> SolveTrace {
        let empty: BoardSnapshot = CandidateGrid(classicGivens: []).snapshot
        return invalidTrace(ExplainEngine(mode: .minefield), board: empty)
    }

    // MARK: - Classic and killer entry

    /// Classic: `ClassicGrader.grade`'s loop (full technique set) with the recorder on, then tiers 2 and 3.
    static func classicTrace(puzzle: Puzzle, from values: [UInt8]?, isCancelled: (() -> Bool)?) -> SolveTrace? {
        let engine = ExplainEngine(mode: .classic)
        guard let board = Explainer.startValues(puzzle: puzzle, from: values) else {
            let empty: BoardSnapshot = CandidateGrid(classicGivens: []).snapshot
            return invalidTrace(engine, board: empty)
        }
        let grid = CandidateGrid(classicGivens: board)
        // M-13: the same start check as `ClassicGrader.grade` (repeated or out-of-range digits are invalid).
        guard CandidateGrid.startIsConsistent(board, cages: []) else {
            return invalidTrace(engine, board: grid.snapshot)
        }
        return run(engine, grid: grid, solution: puzzle.solution, cages: [], isCancelled: isCancelled)
    }

    /// Killer: `KillerGrader.grade`'s loop (full technique set) with the recorder on, then tiers 2 and 3.
    /// Cages that do not partition the grid give an `.invalid` trace with no steps (as `grade` gives level 6).
    /// `memoize`: one fresh `ExplainMemo` for this trace (see `trace`).
    /// `memo` (fix-review M2 diagnostics): use this memo instead of a fresh one (only with `memoize`). `recording`
    /// false (diagnostics only) runs the same loop with the recorder off; the returned trace then has no steps.
    static func killerTrace(puzzle: Puzzle, from values: [UInt8]?, isCancelled: (() -> Bool)?,
                            memoize: Bool = true, memo: ExplainMemo? = nil, recording: Bool = true,
                            killerExtras: Bool = false) -> SolveTrace? {
        let engine = ExplainEngine(mode: .killer, memoize: memoize, memo: memo)
        guard let board = Explainer.startValues(puzzle: puzzle, from: values),
              CageLayout.isPartition(puzzle.cages) else {
            let empty: BoardSnapshot = CandidateGrid(classicGivens: []).snapshot
            return invalidTrace(engine, board: empty)
        }
        let grid = CandidateGrid(cages: puzzle.cages, givens: board)
        // M-13: the same start check as `KillerGrader.grade` (repeated digits, unreachable cage remainders).
        guard CandidateGrid.startIsConsistent(board, cages: puzzle.cages) else {
            return invalidTrace(engine, board: grid.snapshot)
        }
        return run(engine, grid: grid, solution: puzzle.solution, cages: puzzle.cages, isCancelled: isCancelled,
                   recording: recording, killerExtras: killerExtras)
    }

    /// Givens plus the player's correct digits; nil if the givens (or `values`, when given) are not 81 cells.
    /// Without an 81-digit solution, player digits cannot be checked and are taken as they are.
    static func startValues(puzzle: Puzzle, from values: [UInt8]?) -> [UInt8]? {
        let givens: [UInt8] = puzzle.givens
        guard givens.count == 81 else { return nil }
        guard let player = values else { return givens }
        guard player.count == 81 else { return nil }
        let solution: [UInt8] = puzzle.solution
        let canCheck: Bool = solution.count == 81
        var result: [UInt8] = givens
        for i in 0..<81 where result[i] == 0 {
            let v: UInt8 = player[i]
            if v < 1 || v > 9 { continue }
            if canCheck && v != solution[i] { continue }
            result[i] = v
        }
        return result
    }

    private static func invalidTrace(_ engine: ExplainEngine, board: BoardSnapshot) -> SolveTrace {
        let counts = [Int](repeating: 0, count: engine.countSlots)
        return SolveTrace(start: board, steps: [], outcome: .invalid, gradedLevel: engine.beyond, gradedSolved: false,
                          passCounts: counts, gradedStepCount: 0, end: board, cages: [])
    }

    // MARK: - Main loop

    /// Tier-1 grade frozen at the first stuck point.
    private struct FrozenGrade {
        let level: Int
        let solved: Bool
        let counts: [Int]
        let stepCount: Int
    }

    private enum TrialResult {
        case applied
        case notFound
        case cancelled
    }

    private static func run(_ engine: ExplainEngine, grid start: CandidateGrid, solution: [UInt8], cages: [Cage],
                            isCancelled: (() -> Bool)?, recording: Bool = true,
                            killerExtras: Bool = false) -> SolveTrace? {
        var grid: CandidateGrid = start
        let startBoard: BoardSnapshot = grid.snapshot
        grid.trace = recording ? [] : nil
        var counts = [Int](repeating: 0, count: engine.countSlots)
        var highest = 0
        var frozen: FrozenGrade? = nil
        var outcome: TraceOutcome = .solved
        rounds: while grid.empty > 0 {
            if cancelled(isCancelled) { return nil }
            if grid.hasContradiction() {
                outcome = .invalid
                break rounds
            }
            let used: Int = engine.step(&grid, maxLevel: engine.fullLevel)
            if used > 0 {
                if frozen == nil {
                    counts[used] += 1
                    if used > highest { highest = used }
                }
                continue rounds
            }
            if frozen == nil {
                frozen = FrozenGrade(level: engine.beyond, solved: false, counts: counts,
                                     stepCount: grid.trace?.count ?? 0)
            }
            if killerExtras && engine.mode == GameMode.killer, let extra = grid.killerExtraStep() {
                grid.trace?.append(extra)
                grid.applyEliminations(extra)
                continue rounds
            }
            let tier2: TrialResult = applyTrial(&grid, engine: engine, isCancelled: isCancelled)
            switch tier2 {
            case .applied:
                continue rounds
            case .cancelled:
                return nil
            case .notFound:
                if applyReveal(&grid, solution: solution) { continue rounds }
                outcome = .unfinished
                break rounds
            }
        }
        // M-13: "solved" only for a valid full grid (all units and cage sums), as in the graders.
        if outcome == .solved && !grid.isCompleteAndValid() {
            outcome = .invalid
        }
        let steps: [SolveStep] = grid.trace ?? []
        let solved: Bool = outcome == .solved
        let grade: FrozenGrade = frozen ?? FrozenGrade(level: solved ? highest : engine.beyond, solved: solved,
                                                       counts: counts, stepCount: steps.count)
        grid.trace = nil
        return SolveTrace(start: startBoard, steps: steps, outcome: outcome, gradedLevel: grade.level,
                          gradedSolved: grade.solved, passCounts: grade.counts, gradedStepCount: grade.stepCount,
                          end: grid.snapshot, cages: cages)
    }

    // MARK: - Tier 2: trial

    /// Refutes one candidate by an assumption (singles propagation first, then once with the full set) and records
    /// one `trial` step; `.notFound` if no assumption leads to a contradiction.
    private static func applyTrial(_ grid: inout CandidateGrid, engine: ExplainEngine,
                                   isCancelled: (() -> Bool)?) -> TrialResult {
        let order: [Int] = trialOrder(grid)
        let levels: [Int] = [engine.singlesLevel, engine.fullLevel]
        for level in levels {
            for i in order {
                let mask: UInt16 = grid.cand[i]
                for d in 0..<9 where mask & digitMask(d) != 0 {
                    if cancelled(isCancelled) { return .cancelled }
                    guard let facts = refute(cell: i, digit: d, in: grid, engine: engine, maxLevel: level) else {
                        continue
                    }
                    let houses: [House] = facts.deadHouse.map { (h: House) -> [House] in [h] } ?? []
                    let step = SolveStep(technique: .trial, variant: .plain, placements: [],
                                         eliminations: [facts.assumption], cells: [i], digits: digitMask(d),
                                         houses: houses, trial: facts)
                    grid.trace?.append(step)
                    grid.cand[i] &= ~digitMask(d)
                    return .applied
                }
            }
        }
        return .notFound
    }

    /// Empty cells ordered by (candidate count, cell index).
    private static func trialOrder(_ grid: CandidateGrid) -> [Int] {
        var cells: [Int] = []
        for i in 0..<81 where grid.values[i] == 0 {
            cells.append(i)
        }
        cells.sort { (a: Int, b: Int) -> Bool in
            let na: Int = grid.cand[a].nonzeroBitCount
            let nb: Int = grid.cand[b].nonzeroBitCount
            if na != nb { return na < nb }
            return a < b
        }
        return cells
    }

    /// Assumes 0-based digit `d` in cell `i` on a copy of `grid` (recorder off) and propagates with
    /// `engine.step(maxLevel:)`. Returns the contradiction's facts, or nil if propagation gets stuck or fills the grid.
    /// `chain` counts the propagation passes before the contradiction showed.
    private static func refute(cell i: Int, digit d: Int, in grid: CandidateGrid, engine: ExplainEngine,
                               maxLevel: Int) -> TrialFacts? {
        var copy: CandidateGrid = grid
        copy.trace = nil
        copy.place(i, d)
        let assumption = CellDigit(cell: i, digit: UInt8(d + 1))
        var chain = 0
        while true {
            if let dead = copy.firstDeadCell() {
                return TrialFacts(assumption: assumption, chain: chain, deadCell: dead, deadHouse: nil)
            }
            if let unit = copy.unitContradiction() {
                return TrialFacts(assumption: assumption, chain: chain, deadCell: nil, deadHouse: House.unit(unit))
            }
            if copy.empty == 0 { return nil }
            if engine.step(&copy, maxLevel: maxLevel) == 0 { return nil }
            chain += 1
        }
    }

    // MARK: - Tier 3: reveal

    /// Places the solution digit in the empty cell with the fewest candidates (lowest index first) and records one
    /// `reveal` step. False if there is no 81-digit solution or its digit is not a candidate there.
    private static func applyReveal(_ grid: inout CandidateGrid, solution: [UInt8]) -> Bool {
        guard solution.count == 81 else { return false }
        var best: Int = -1
        var bestCount: Int = 10
        for i in 0..<81 where grid.values[i] == 0 {
            let n: Int = grid.cand[i].nonzeroBitCount
            if n < bestCount {
                best = i
                bestCount = n
            }
        }
        if best < 0 { return false }
        let v: UInt8 = solution[best]
        guard v >= 1 && v <= 9, grid.cand[best] & Board.bit(v) != 0 else { return false }
        let step = SolveStep(technique: .reveal, variant: .plain, placements: [CellDigit(cell: best, digit: v)],
                             eliminations: [], cells: [best], digits: Board.bit(v), houses: [])
        grid.trace?.append(step)
        grid.place(best, Int(v) - 1)
        return true
    }

    // MARK: - Helpers

    private static func cancelled(_ isCancelled: (() -> Bool)?) -> Bool {
        guard let check = isCancelled else { return false }
        return check()
    }
}

/// The grader a trace follows: its `step`, its full and singles-only technique levels and its grade shape.
struct ExplainEngine {
    let mode: GameMode
    /// `Region45.all` for killer (unused for classic).
    let regions: [Region45]
    /// Killer only (teach E4b-fix): the explain-only memo, shared by tier 1 and every trial copy of this trace's grid;
    /// nil runs `KillerGrader.step` itself.
    let memo: ExplainMemo?

    /// `memo`: the memo to use when `memoize` (killer); nil = a fresh `ExplainMemo()`.
    init(mode: GameMode, memoize: Bool = false, memo: ExplainMemo? = nil) {
        self.mode = mode
        switch mode {
        case .classic:
            self.regions = []
            self.memo = nil
        case .killer:
            self.regions = Region45.all
            self.memo = memoize ? (memo ?? ExplainMemo()) : nil
        case .minefield:
            // Never used to run a trace (`Explainer.minefieldTrace`); shaped like classic.
            self.regions = []
            self.memo = nil
        }
    }

    /// The full technique set of `grade`'s default.
    var fullLevel: Int {
        switch mode {
        case .classic, .minefield: return ClassicTechnique.xWing
        case .killer: return KillerTechnique.triples
        }
    }

    /// Singles only (killer: with cage combinations, which share level 1 with naked singles).
    var singlesLevel: Int {
        switch mode {
        case .classic, .minefield: return ClassicTechnique.hiddenSingle
        case .killer: return KillerTechnique.hiddenSingle
        }
    }

    var beyond: Int {
        switch mode {
        case .classic, .minefield: return ClassicTechnique.beyond
        case .killer: return KillerTechnique.beyond
        }
    }

    /// Length of `Grade.techniqueCounts`.
    var countSlots: Int {
        return beyond + 1
    }

    func step(_ grid: inout CandidateGrid, maxLevel: Int) -> Int {
        switch mode {
        case .classic:
            return ClassicGrader.step(&grid, maxLevel: maxLevel)
        case .killer:
            if let memo = memo {
                return ExplainEngine.killerStepMemo(&grid, maxLevel: maxLevel, regions: regions, memo: memo)
            }
            return KillerGrader.step(&grid, maxLevel: maxLevel, regions: regions)
        case .minefield:
            return 0
        }
    }

    /// `KillerGrader.step` with the two memoised techniques (`ExplainMemo.swift`).
    ///
    /// MIRROR of `KillerGrader.step`: same techniques, same order, same levels and same return values, line for line;
    /// only `exactCageEnumeration()` -> `exactCageEnumerationMemo(memo)` and `subsets(k)` -> `subsetsMemo(k, memo)`
    /// differ. A change to `KillerGrader.step` (or to the techniques it calls) must be made here too;
    /// `ExplainSpeedTests` compares whole traces with the memo off (`KillerGrader.step`) and on (this).
    /// Order: mask(1), naked(1), hidden(2), 45-single(3), exact(3), locked(4), pairs(4), 45-multi(4), triples(5).
    static func killerStepMemo(_ grid: inout CandidateGrid, maxLevel: Int, regions: [Region45],
                               memo: ExplainMemo) -> Int {
        if grid.cageCombinationMasks() { return KillerTechnique.cageCombination }
        if grid.nakedSingles() { return KillerTechnique.nakedSingle }
        if maxLevel >= 2 {
            if grid.hiddenSingles() { return KillerTechnique.hiddenSingle }
        }
        if maxLevel >= 3 {
            if grid.ruleOf45(regions, maxUnits: 1) { return KillerTechnique.ruleOf45 }
            if grid.exactCageEnumerationMemo(memo) { return KillerTechnique.cageEnumeration }
        }
        if maxLevel >= 4 {
            if grid.lockedCandidates() { return KillerTechnique.lockedCandidates }
            if grid.subsetsMemo(2, memo) { return KillerTechnique.pairs }
            if grid.ruleOf45(regions, maxUnits: 4) { return KillerTechnique.ruleOf45Multi }
        }
        if maxLevel >= 5 {
            if grid.subsetsMemo(3, memo) { return KillerTechnique.triples }
        }
        return 0
    }
}

extension CandidateGrid {
    /// The lowest empty cell without a candidate, if any (the cell form of `hasContradiction`).
    func firstDeadCell() -> Int? {
        for i in 0..<81 where values[i] == 0 && cand[i] == 0 {
            return i
        }
        return nil
    }

    /// PLAN-teach §3.3's `hasUnitContradiction()`, used only by tier 2: the first unit (index into `Board.units`) in
    /// which some digit is neither placed nor a candidate of any cell; nil if there is none.
    func unitContradiction() -> Int? {
        let units: [[Int]] = Board.units
        for u in 0..<27 {
            var seen: UInt16 = 0
            for i in units[u] {
                if values[i] != 0 {
                    seen |= Board.bit(values[i])
                } else {
                    seen |= cand[i]
                }
            }
            if seen & Board.allDigits != Board.allDigits { return u }
        }
        return nil
    }
}

/// Counters of one explain-only killer memo (fix-review M2, `Explainer.traceWithMemoStats`). Deterministic for a given
/// puzzle, board and capacity.
public struct ExplainMemoStats: Hashable, Sendable {
    /// Table size at which a table is cleared (0 for classic, which uses no memo).
    public let capacity: Int
    /// Cage enumerations answered from the memo / computed and stored.
    public let enumerationHits: Int
    public let enumerationMisses: Int
    /// Subset units skipped because the memo knew they have no subset / units stored as having none.
    public let subsetHits: Int
    public let subsetStores: Int
    /// Times a table was cleared because it reached `capacity`.
    public let clears: Int
    /// Hits made with the recorder on, on an entry stored with the recorder off (during a trial).
    public let recordedHitsLearnedUnrecorded: Int

    public init(capacity: Int = 0, enumerationHits: Int = 0, enumerationMisses: Int = 0, subsetHits: Int = 0,
                subsetStores: Int = 0, clears: Int = 0, recordedHitsLearnedUnrecorded: Int = 0) {
        self.capacity = capacity
        self.enumerationHits = enumerationHits
        self.enumerationMisses = enumerationMisses
        self.subsetHits = subsetHits
        self.subsetStores = subsetStores
        self.clears = clears
        self.recordedHitsLearnedUnrecorded = recordedHitsLearnedUnrecorded
    }

    /// Enumeration plus subset hits.
    public var hits: Int {
        return enumerationHits + subsetHits
    }
}
