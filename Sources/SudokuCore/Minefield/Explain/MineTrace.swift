import Foundation

/// A step-by-step minefield explanation (plan §2.5), the counterpart of `SolveTrace`.
///
/// `gradedLevel`, `gradedSolved` and `passCounts` are frozen at the first point where L1–L5 are stuck (or at the end)
/// and equal `MineGrader.grade(spec, known: start)`. After that point the trace goes on with explain-only `trial` /
/// `reveal` steps and further graded-technique steps, none of which change the frozen grade.
public struct MineTrace: Hashable, Sendable {
    /// 81 marks: open cells and the player's right marks as decided, everything else `.unknown`.
    public let start: [MineMark]
    public let steps: [MineStep]
    public let outcome: TraceOutcome
    public let gradedLevel: Int
    public let gradedSolved: Bool
    /// 7 entries, index = `MineTechniqueLevel`.
    public let passCounts: [Int]
    /// `steps[0..<gradedStepCount]` are the graded steps up to the frozen point (all steps when L1–L5 solve the
    /// board); `steps[gradedStepCount]`, if any, is the first `trial` or `reveal`.
    public let gradedStepCount: Int

    public init(start: [MineMark], steps: [MineStep], outcome: TraceOutcome, gradedLevel: Int, gradedSolved: Bool,
                passCounts: [Int], gradedStepCount: Int) {
        self.start = start
        self.steps = steps
        self.outcome = outcome
        self.gradedLevel = gradedLevel
        self.gradedSolved = gradedSolved
        self.passCounts = passCounts
        self.gradedStepCount = gradedStepCount
    }

    /// Indices of the hint steps, ascending: every step that is not routine (`MineStep.isRoutine`). Hints, the
    /// explanation cards and the idle hint use these (M7, decision 1 = option B); the routine steps between them
    /// only tidy up cells that are safe because a unit or clue already has all its mines. Empty when every
    /// remaining step is routine, e.g. when all mines are already marked.
    public var hintSteps: [Int] {
        var result: [Int] = []
        for k in 0..<steps.count where !steps[k].isRoutine {
            result.append(k)
        }
        return result
    }

    /// The marks before `steps[index]`: `start` with the conclusions of `steps[0..<index]` applied. `index` is
    /// clamped to 0...steps.count; `steps.count` gives the board after the last step.
    public func board(before index: Int) -> [MineMark] {
        var marks = start
        let n = min(max(index, 0), steps.count)
        for k in 0..<n {
            for i in steps[k].mines { marks[i] = .mine }
            for i in steps[k].safes { marks[i] = .safe }
        }
        return marks
    }
}
