import Foundation
import XCTest
import SudokuCore

/// Lesson fixtures (teach E2, PLAN-teach §4.5): every technique lesson's real puzzle shows its technique, and the
/// two-solution example really has two solutions.
final class LessonFixtureTests: XCTestCase {

    func testEveryLessonFixtureShowsItsTechnique() {
        var covered: [Technique] = []
        for technique in Technique.allCases {
            guard let p = LessonPuzzles.puzzle(for: technique) else { continue }
            covered.append(technique)
            XCTAssertTrue(p.validate(), "\(technique): fixture is not a valid puzzle")
            // Teach E6: as the app computes it (`killerExtras`); the E4/E5b fixtures never reach the extra techniques.
            guard let t = Explainer.trace(puzzle: p, killerExtras: true) else {
                XCTFail("\(technique): trace is nil")
                continue
            }
            XCTAssertEqual(t.outcome, .solved, "\(technique)")
            guard let k = t.firstIndex(of: technique) else {
                XCTFail("\(technique): the fixture's trace has no such step")
                continue
            }
            if technique.isGraded {
                XCTAssertTrue(t.gradedSolved, "\(technique): a lesson puzzle is solved by the named techniques")
                XCTAssertLessThan(k, t.gradedStepCount, "\(technique)")
            } else {
                // Teach E6: the explain-only fixture is stuck for tier 1 and explained without a trial.
                XCTAssertGreaterThanOrEqual(k, t.gradedStepCount, "\(technique)")
                XCTAssertNil(t.firstIndex(of: .trial), "\(technique)")
                XCTAssertNil(t.firstIndex(of: .reveal), "\(technique)")
            }
            XCTAssertEqual(StepChecker.problems(t, solution: p.solution), [], "\(technique)")
            print("[lesson] \(technique.rawValue): \(p.mode.rawValue) fixture, first step \(k) of \(t.steps.count)")
        }
        XCTAssertEqual(covered, [.nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing,
                                 .cageCombination, .ruleOf45, .cageEnumeration, .ruleOf45Pair, .cageLock, .cageClash])
        XCTAssertNil(LessonPuzzles.puzzle(for: .ruleOf45Multi))
        XCTAssertNil(LessonPuzzles.puzzle(for: .trial))
        XCTAssertNil(LessonPuzzles.puzzle(for: .reveal))
        // The classic fixture of level n is graded exactly n (the lesson promises "this needs <technique>").
        let classic: [Technique] = [.nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing]
        for technique in classic {
            guard let p = LessonPuzzles.puzzle(for: technique), let level = technique.classicLevel else { continue }
            XCTAssertEqual(ClassicGrader.grade(p.givens).level, level, "\(technique)")
        }
    }

    func testTwoSolutionsFixture() {
        let p: Puzzle = LessonPuzzles.twoSolutions
        XCTAssertEqual(p.mode, .classic)
        XCTAssertTrue(p.validate())
        XCTAssertEqual(p.clueCount, 77)
        XCTAssertEqual(LessonPuzzles.twoSolutionCells, [10, 17, 19, 26])
        for c in LessonPuzzles.twoSolutionCells {
            XCTAssertEqual(p.givens[c], 0)
        }
        let r: SolveResult = ClassicSolver.solve(p.givens, limit: 3)
        XCTAssertFalse(r.capped)
        XCTAssertEqual(r.count, 2)
        XCTAssertFalse(ClassicSolver.isUnique(p.givens))
        // The other solution swaps the two digits of the rectangle.
        var other: [UInt8] = p.solution
        let cells: [Int] = LessonPuzzles.twoSolutionCells
        other[cells[0]] = p.solution[cells[1]]
        other[cells[1]] = p.solution[cells[0]]
        other[cells[2]] = p.solution[cells[3]]
        other[cells[3]] = p.solution[cells[2]]
        XCTAssertNotEqual(other, p.solution)
        XCTAssertTrue(Puzzle.isValidSolution(other))
        for i in 0..<81 where p.givens[i] != 0 {
            XCTAssertEqual(other[i], p.givens[i])
        }
    }
}
