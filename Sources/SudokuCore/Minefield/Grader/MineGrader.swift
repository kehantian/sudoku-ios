import Foundation

/// Logic grader of the minefield mode (plan §2.4, D15). Reuses `Grade` unchanged: `level` is the highest
/// `MineTechniqueLevel` used (1...5) when solved, `MineTechniqueLevel.beyond` (6) otherwise; `techniqueCounts` has
/// 7 entries (index = level) counting passes, as in the classic and killer graders.
///
/// Every technique is sound, so `solved == true` proves the spec (with `known`) has exactly one solution. Trial and
/// reveal are never used here.
public enum MineGrader {
    /// Budget that never runs out (the explainer uses it too). Preset budgets are set in M4 (`MineTuning`).
    public static let unlimitedBudget: Int = Int.max

    /// Grades `spec` from the open cells plus `known` (81 marks taken as facts, `.unknown` ignored; must be right
    /// for the grade to mean anything: a contradiction gives "beyond").
    ///
    /// - `maxLevel`: highest technique allowed (1...5; higher values act as 5, lower than 1 allows nothing).
    /// - `budget`: work units (see `MineDeducer`), decremented by the work done. When it would go below zero the run
    ///   stops and the result is `Grade(level: beyond, solved: false, …)`; the remaining budget is then negative.
    ///   Work depends only on the input, so the outcome is the same on every device.
    public static func grade(_ spec: MineSpec, known: [MineMark]? = nil, maxLevel: Int = MineTechniqueLevel.highest,
                             budget: inout Int) -> Grade {
        var deducer = MineDeducer(spec: spec, known: known, budget: budget, recording: false)
        let result = deducer.runGrade(maxLevel: maxLevel)
        budget = deducer.budget
        return result
    }

    /// `grade(_:known:maxLevel:budget:)` with `unlimitedBudget`.
    public static func grade(_ spec: MineSpec, known: [MineMark]? = nil,
                             maxLevel: Int = MineTechniqueLevel.highest) -> Grade {
        var budget = unlimitedBudget
        return grade(spec, known: known, maxLevel: maxLevel, budget: &budget)
    }
}
