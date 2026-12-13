import Foundation

/// Digits and engine candidates of all 81 cells (candidates are 0 for filled cells).
public struct BoardSnapshot: Hashable, Sendable {
    public let values: [UInt8]
    public let candidates: [UInt16]

    public init(values: [UInt8], candidates: [UInt16]) {
        self.values = values
        self.candidates = candidates
    }
}

/// How a trace ended.
public enum TraceOutcome: Hashable, Sendable {
    /// Every cell is filled and all units and killer cages are valid.
    case solved
    /// Tiers 1 and 2 are stuck and tier 3 cannot reveal: there is no 81-digit solution, or its digit is not a
    /// candidate (the board contradicts the attached solution). Since teach E2 a puzzle with its solution never ends here.
    case unfinished
    /// Malformed input, a contradiction during solving, or a completed grid that violates a constraint.
    case invalid
}

/// A step-by-step explanation (PLAN-teach §3.1, §2.5).
///
/// `gradedLevel`, `gradedSolved` and `passCounts` are frozen at the first point where the tier-1 techniques are stuck
/// (or at the end) and equal `ClassicGrader.grade` / `KillerGrader.grade` of the start board: `passCounts[level]`
/// counts passes, not steps. After that point the trace goes on with `trial` / `reveal` steps and further tier-1 steps
/// (teach E2), none of which change the frozen grade.
public struct SolveTrace: Hashable, Sendable {
    public let start: BoardSnapshot
    public let steps: [SolveStep]
    public let outcome: TraceOutcome
    public let gradedLevel: Int
    public let gradedSolved: Bool
    public let passCounts: [Int]
    /// `steps[0..<gradedStepCount]` are the tier-1 steps up to the frozen point (all steps when tier 1 solves the
    /// puzzle); `steps[gradedStepCount]`, if any, is the first `trial` or `reveal`.
    public let gradedStepCount: Int
    /// The engine's own board when the trace stopped (replaying every step from `start` gives the same board).
    public let end: BoardSnapshot
    /// `Puzzle.cages` for killer (E2); [] for classic.
    public let cages: [Cage]

    public init(start: BoardSnapshot, steps: [SolveStep], outcome: TraceOutcome, gradedLevel: Int,
                gradedSolved: Bool, passCounts: [Int], gradedStepCount: Int, end: BoardSnapshot,
                cages: [Cage] = []) {
        self.start = start
        self.steps = steps
        self.outcome = outcome
        self.gradedLevel = gradedLevel
        self.gradedSolved = gradedSolved
        self.passCounts = passCounts
        self.gradedStepCount = gradedStepCount
        self.end = end
        self.cages = cages
    }

    /// The board before `steps[index]`, replayed from `start` with the engine's placement logic.
    /// `index` is clamped to 0...steps.count; `steps.count` gives the board after the last step.
    public func board(before index: Int) -> BoardSnapshot {
        var grid: CandidateGrid = replayGrid()
        let n: Int = min(max(index, 0), steps.count)
        for k in 0..<n {
            grid.applyRecorded(steps[k])
        }
        return grid.snapshot
    }

    /// Index of the first step after `index` that places a digit (pass -1 to search from the first step).
    public func nextPlacement(after index: Int) -> Int? {
        if index >= steps.count - 1 { return nil }
        var j: Int = index < 0 ? 0 : index + 1
        while j < steps.count {
            if !steps[j].placements.isEmpty { return j }
            j += 1
        }
        return nil
    }

    /// Index of the first step that uses `technique`.
    public func firstIndex(of technique: Technique) -> Int? {
        return steps.firstIndex { (s: SolveStep) -> Bool in s.technique == technique }
    }

    /// Number of steps per technique (steps, not passes); techniques without steps are absent.
    public var counts: [Technique: Int] {
        var result: [Technique: Int] = [:]
        for s in steps {
            result[s.technique, default: 0] += 1
        }
        return result
    }

    /// A grid with `start`'s digits and candidates.
    private func replayGrid() -> CandidateGrid {
        var grid: CandidateGrid
        if !cages.isEmpty && SolveTrace.cagesFit(cages) {
            grid = CandidateGrid(cages: cages, givens: start.values)
        } else {
            grid = CandidateGrid(classicGivens: start.values)
        }
        if start.candidates.count == 81 {
            grid.cand = start.candidates
        }
        return grid
    }

    /// Replay indexes the grid by cage cells and subtracts placed digits from the sums.
    private static func cagesFit(_ cages: [Cage]) -> Bool {
        for cage in cages {
            guard CageCombinations.isFeasible(count: cage.cells.count, sum: cage.sum) else { return false }
            for c in cage.cells where c < 0 || c >= 81 {
                return false
            }
        }
        return true
    }
}

extension CandidateGrid {
    /// Applies a recorded step: placements through `place`, then eliminations. Out-of-range facts are skipped.
    mutating func applyRecorded(_ step: SolveStep) {
        for p in step.placements where p.cell >= 0 && p.cell < 81 && p.digit >= 1 && p.digit <= 9 {
            if values[p.cell] == 0 {
                place(p.cell, Int(p.digit) - 1)
            }
        }
        for e in step.eliminations where e.cell >= 0 && e.cell < 81 && e.digit >= 1 && e.digit <= 9 {
            cand[e.cell] &= ~Board.bit(e.digit)
        }
    }
}
