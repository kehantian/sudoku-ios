import XCTest
import SudokuCore

final class ClassicGraderTests: XCTestCase {

    private func grade(_ s: String, maxLevel: Int = 6) -> Grade {
        return ClassicGrader.grade(SamplePuzzles.grid(s), maxLevel: maxLevel)
    }

    func testWikiIsLevel1() {
        let g = grade(SamplePuzzles.wikiPuzzle)
        XCTAssertEqual(g.level, 1)
        XCTAssertTrue(g.solved)
        XCTAssertEqual(g.techniqueCounts.count, 8)
    }

    func testG1IsLevel1() {
        let g = grade(SamplePuzzles.g1Puzzle)
        XCTAssertEqual(g.level, 1)
        XCTAssertTrue(g.solved)
    }

    func testG2IsLevel2() {
        let g = grade(SamplePuzzles.g2Puzzle)
        XCTAssertEqual(g.level, 2)
        XCTAssertTrue(g.solved)
    }

    func testG3IsLevel3() {
        let g = grade(SamplePuzzles.g3Puzzle)
        XCTAssertEqual(g.level, 3)
        XCTAssertTrue(g.solved)
    }

    func testG4IsLevel4() {
        let g = grade(SamplePuzzles.g4Puzzle)
        XCTAssertEqual(g.level, 4)
        XCTAssertTrue(g.solved)
    }

    func testG5IsLevel5() {
        let g = grade(SamplePuzzles.g5Puzzle)
        XCTAssertEqual(g.level, 5)
        XCTAssertTrue(g.solved)
    }

    func testG6IsLevel6() {
        let g = grade(SamplePuzzles.g6Puzzle)
        XCTAssertEqual(g.level, 6)
        XCTAssertTrue(g.solved)
        XCTAssertGreaterThan(g.techniqueCounts[6], 0)
    }

    func testInkalaIsBeyond() {
        let g = grade(SamplePuzzles.inkalaPuzzle)
        XCTAssertEqual(g.level, 7)
        XCTAssertFalse(g.solved)
    }

    func testRestrictedTechniqueSet() {
        XCTAssertFalse(grade(SamplePuzzles.g3Puzzle, maxLevel: 2).solved)
        XCTAssertEqual(grade(SamplePuzzles.g3Puzzle, maxLevel: 2).level, 7)
        XCTAssertTrue(grade(SamplePuzzles.g3Puzzle, maxLevel: 3).solved)
        XCTAssertTrue(grade(SamplePuzzles.g2Puzzle, maxLevel: 2).solved)
        XCTAssertFalse(grade(SamplePuzzles.g6Puzzle, maxLevel: 5).solved)
    }

    func testFixtureSolutionsAreConsistent() {
        let pairs: [(String, String)] = [
            (SamplePuzzles.g1Puzzle, SamplePuzzles.s1),
            (SamplePuzzles.g2Puzzle, SamplePuzzles.s1),
            (SamplePuzzles.g3Puzzle, SamplePuzzles.s1),
            (SamplePuzzles.g4Puzzle, SamplePuzzles.g4Solution),
            (SamplePuzzles.g5Puzzle, SamplePuzzles.g5Solution),
            (SamplePuzzles.g6Puzzle, SamplePuzzles.g6Solution),
        ]
        for (p, s) in pairs {
            let puzzle = SamplePuzzles.classic(puzzle: p, solution: s)
            XCTAssertTrue(puzzle.validate())
            let r = ClassicSolver.solve(puzzle.givens, limit: 2)
            XCTAssertEqual(r.count, 1)
            XCTAssertEqual(r.firstSolution ?? [], puzzle.solution)
        }
    }

    func testSolvedGridIsLevel0() {
        let g = grade(SamplePuzzles.wikiSolution)
        XCTAssertTrue(g.solved)
        XCTAssertEqual(g.level, 0)
    }

    func testContradictionIsBeyond() {
        let g = grade(SamplePuzzles.nonePuzzle)
        XCTAssertFalse(g.solved)
        XCTAssertEqual(g.level, 7)
    }
}
