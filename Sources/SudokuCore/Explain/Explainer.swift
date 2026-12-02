import Foundation

/// Result of comparing a player's board with the solution.
public enum BoardCheck: Hashable, Sendable {
    case ok
    /// Cells whose digit differs from the solution, ascending (the first is the lowest index).
    case wrong(cells: [Int])
}

/// Step-by-step explanations (PLAN-teach §3, D1, D5, D7).
///
/// Teach E1: classic tier 1 only. The trace runs `ClassicGrader`'s own loop and `step` with the recorder on, so its
/// steps are exactly the grader's deductions. When the tier-1 techniques are stuck the trace stops with
/// `.unfinished` (tiers 2 "trial" and 3 "reveal" come in E2). Killer puzzles get an empty `.unfinished` placeholder
/// trace until E2.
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
    /// `isCancelled` is checked before the first round and once per round; the result is nil only when cancelled.
    public static func trace(puzzle: Puzzle, from values: [UInt8]? = nil,
                             isCancelled: (() -> Bool)? = nil) -> SolveTrace? {
        if cancelled(isCancelled) { return nil }
        switch puzzle.mode {
        case .classic:
            return classicTrace(puzzle: puzzle, from: values, isCancelled: isCancelled)
        case .killer:
            return killerPlaceholder(puzzle: puzzle)
        }
    }

    // MARK: - Classic

    /// Same loop as `ClassicGrader.grade` (full technique set) with the recorder on.
    static func classicTrace(puzzle: Puzzle, from values: [UInt8]?,
                             isCancelled: (() -> Bool)?) -> SolveTrace? {
        let beyond: Int = ClassicTechnique.beyond
        var counts = [Int](repeating: 0, count: 8)
        guard let startValues = classicStartValues(puzzle: puzzle, from: values) else {
            let empty: BoardSnapshot = CandidateGrid(classicGivens: []).snapshot
            return SolveTrace(start: empty, steps: [], outcome: .invalid, gradedLevel: beyond, gradedSolved: false,
                              passCounts: counts, gradedStepCount: 0, end: empty, cages: [])
        }
        var grid = CandidateGrid(classicGivens: startValues)
        let start: BoardSnapshot = grid.snapshot
        grid.trace = []
        var highest = 0
        var outcome: TraceOutcome = .solved
        while grid.empty > 0 {
            if cancelled(isCancelled) { return nil }
            if grid.hasContradiction() {
                outcome = .invalid
                break
            }
            let used: Int = ClassicGrader.step(&grid, maxLevel: ClassicTechnique.xWing)
            if used == 0 {
                outcome = .unfinished
                break
            }
            counts[used] += 1
            if used > highest { highest = used }
        }
        let solved: Bool = outcome == .solved
        let steps: [SolveStep] = grid.trace ?? []
        return SolveTrace(start: start, steps: steps, outcome: outcome, gradedLevel: solved ? highest : beyond,
                          gradedSolved: solved, passCounts: counts, gradedStepCount: steps.count,
                          end: grid.snapshot, cages: [])
    }

    /// Givens plus the player's correct digits; nil if the givens (or `values`, when given) are not 81 cells.
    /// Without an 81-digit solution, player digits cannot be checked and are taken as they are.
    static func classicStartValues(puzzle: Puzzle, from values: [UInt8]?) -> [UInt8]? {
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

    // MARK: - Killer (E2)

    /// Teach E1 placeholder: no steps, `.unfinished`, the killer "beyond" level. E2 replaces it with the real trace.
    static func killerPlaceholder(puzzle: Puzzle) -> SolveTrace {
        let board: BoardSnapshot = CandidateGrid(classicGivens: puzzle.givens).snapshot
        let counts = [Int](repeating: 0, count: 7)
        return SolveTrace(start: board, steps: [], outcome: .unfinished, gradedLevel: KillerTechnique.beyond,
                          gradedSolved: false, passCounts: counts, gradedStepCount: 0, end: board, cages: [])
    }

    // MARK: - Helpers

    private static func cancelled(_ isCancelled: (() -> Bool)?) -> Bool {
        guard let check = isCancelled else { return false }
        return check()
    }
}
