import Foundation

/// Product fixtures of the 「教学」 lessons (PLAN-teach §4.5): the real puzzle shown on a technique lesson's last card,
/// and the two-solution example of the `seventeen` lesson. Pure data built from `SamplePuzzles`; nothing is generated.
public enum LessonPuzzles {

    /// The demo puzzle whose explanation (`Explainer.trace`) contains a step of `technique`:
    /// classic g1...g6 for the six classic techniques (already graded 1...6 by `ClassicGraderTests`), and
    /// `SamplePuzzles.killerFixture` for cage combination, the one-unit rule of 45 and cage enumeration.
    /// `SamplePuzzles.killerE6` for the three explain-only killer techniques of teach E6 (their steps appear only in a
    /// trace with `killerExtras`, as the app computes it);
    /// nil for `ruleOf45Multi` (the killer fixture has none; the shape is explained in steps, not taught as a lesson)
    /// and for the explain-only `trial` and `reveal`.
    public static func puzzle(for technique: Technique) -> Puzzle? {
        switch technique {
        case .nakedSingle:
            return SamplePuzzles.classic(puzzle: SamplePuzzles.g1Puzzle, solution: SamplePuzzles.s1)
        case .hiddenSingle:
            return SamplePuzzles.classic(puzzle: SamplePuzzles.g2Puzzle, solution: SamplePuzzles.s1)
        case .lockedCandidates:
            return SamplePuzzles.classic(puzzle: SamplePuzzles.g3Puzzle, solution: SamplePuzzles.s1)
        case .pair:
            return SamplePuzzles.classic(puzzle: SamplePuzzles.g4Puzzle, solution: SamplePuzzles.g4Solution)
        case .triple:
            return SamplePuzzles.classic(puzzle: SamplePuzzles.g5Puzzle, solution: SamplePuzzles.g5Solution)
        case .xWing:
            return SamplePuzzles.classic(puzzle: SamplePuzzles.g6Puzzle, solution: SamplePuzzles.g6Solution)
        case .cageCombination, .ruleOf45, .cageEnumeration:
            return SamplePuzzles.killerFixture
        case .ruleOf45Pair, .cageLock, .cageClash:
            return SamplePuzzles.killerE6
        case .ruleOf45Multi:
            return nil
        case .trial, .reveal:
            return nil
        }
    }

    /// The four cells of `twoSolutions` that can swap: rows 2 and 3, columns 2 and 9 (1-based); the two left cells
    /// share box 1 and the two right cells box 3, so swapping the 7s and 6s keeps every row, column and box valid.
    public static let twoSolutionCells: [Int] = [10, 17, 19, 26]

    /// `SamplePuzzles.s1` with `twoSolutionCells` emptied (77 clues): exactly two solutions, s1 and s1 with the
    /// 7 and 6 of those cells swapped.
    public static var twoSolutions: Puzzle {
        let solution: [UInt8] = SamplePuzzles.grid(SamplePuzzles.s1)
        var givens: [UInt8] = solution
        for c in twoSolutionCells {
            givens[c] = 0
        }
        return Puzzle(mode: .classic, givens: givens, solution: solution, cages: [])
    }
}
