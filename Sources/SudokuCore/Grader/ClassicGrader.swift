import Foundation

/// Classic difficulty grader (PLAN 2.6). Repeatedly applies the lowest-level technique
/// that makes progress; the grade is the highest level that was needed, or 7 if stuck.
/// Givens with a repeated digit in a unit or a value above 9 grade as 7, `solved == false` (M-13).
public enum ClassicGrader {
    /// `maxLevel < 6` restricts the technique set: the result is `solved == false`
    /// (level 7) as soon as the techniques up to `maxLevel` are stuck.
    public static func grade(_ givens: [UInt8], maxLevel: Int = 6) -> Grade {
        var counts = [Int](repeating: 0, count: 8)
        let beyond = ClassicTechnique.beyond
        // M-13: duplicate or out-of-range givens are rejected up front (a full board of 1s is not "solved").
        guard givens.count == 81, CandidateGrid.startIsConsistent(givens, cages: []) else {
            return Grade(level: beyond, solved: false, techniqueCounts: counts)
        }
        var grid = CandidateGrid(classicGivens: givens)
        var highest = 0
        while grid.empty > 0 {
            if grid.hasContradiction() {
                return Grade(level: beyond, solved: false, techniqueCounts: counts)
            }
            let used = step(&grid, maxLevel: maxLevel)
            if used == 0 {
                return Grade(level: beyond, solved: false, techniqueCounts: counts)
            }
            counts[used] += 1
            if used > highest { highest = used }
        }
        // Never reached for consistent givens (every technique is sound); kept so "solved" always means a valid grid.
        guard grid.isCompleteAndValid() else {
            return Grade(level: beyond, solved: false, techniqueCounts: counts)
        }
        return Grade(level: highest, solved: true, techniqueCounts: counts)
    }

    /// Applies the lowest technique that makes progress; returns its level, or 0 if stuck.
    /// Internal (not private) since teach E1: `Explainer` runs the same loop with the recorder on.
    static func step(_ grid: inout CandidateGrid, maxLevel: Int) -> Int {
        if grid.nakedSingles() { return ClassicTechnique.nakedSingle }
        if maxLevel >= 2 {
            if grid.hiddenSingles() { return ClassicTechnique.hiddenSingle }
        }
        if maxLevel >= 3 {
            if grid.lockedCandidates() { return ClassicTechnique.lockedCandidates }
        }
        if maxLevel >= 4 {
            if grid.subsets(2) { return ClassicTechnique.pairs }
        }
        if maxLevel >= 5 {
            if grid.subsets(3) { return ClassicTechnique.triples }
        }
        if maxLevel >= 6 {
            if grid.xWing() { return ClassicTechnique.xWing }
        }
        return 0
    }
}
