import XCTest
import SudokuCore

/// Minefield M6 (plan §7.4): the fixed board behind the UI-test fixtures `mine-progress`, `mine-errors` and
/// `mine-almost` is a valid N = 2 puzzle with exactly one solution, survives the `Puzzle` encoding, and is solved by
/// saturation alone, so the screenshots never depend on the generator.
final class MineSamplePuzzleTests: XCTestCase {

    func testFixtureIsAValidUniqueBoard() throws {
        let board: MinefieldBoard = MineSamplePuzzles.fixture
        XCTAssertEqual(board.n, 2)
        XCTAssertEqual(board.mines.count, 18)
        XCTAssertEqual(board.open.count, 24)
        XCTAssertTrue(MineRules.isValidLayout(board.mines, n: 2))
        XCTAssertTrue(MineRules.isValidBoard(board))
        XCTAssertTrue(board.open.isDisjoint(with: board.mines))

        let counted: MineCountResult = MineSolver.count(board.spec, limit: 2)
        XCTAssertEqual(counted.count, 1)
        XCTAssertFalse(counted.capped)
        XCTAssertEqual(counted.first, board.mines)

        let grade: Grade = MineGrader.grade(board.spec)
        XCTAssertTrue(grade.solved)
        XCTAssertEqual(grade.level, MineTechniqueLevel.saturation)

        let puzzle: Puzzle = MineSamplePuzzles.fixturePuzzle
        XCTAssertEqual(puzzle.mode, GameMode.minefield)
        XCTAssertTrue(MineRules.isValidPuzzle(puzzle))
        let decoded: MinefieldBoard = try XCTUnwrap(MinefieldBoard(puzzle: puzzle))
        XCTAssertEqual(decoded, board)
    }

    /// The clue grid drawn in the `MineSamplePuzzles.fixture` documentation (row-major, -1 = closed).
    func testFixtureCluesMatchTheDocumentedGrid() {
        let expected: [Int8] = [
            1, -1, -1, -1, -1, 1, 1, -1, -1,
            1, 2, -1, -1, 2, -1, -1, 2, -1,
            -1, -1, 2, -1, -1, -1, 2, 2, -1,
            1, -1, 2, 3, 2, -1, -1, -1, 2,
            -1, -1, -1, -1, -1, 3, 3, -1, -1,
            0, -1, 2, -1, -1, -1, -1, -1, 1,
            -1, -1, -1, -1, 3, -1, -1, -1, -1,
            -1, -1, -1, -1, -1, -1, -1, 2, -1,
            -1, -1, -1, -1, 1, -1, -1, -1, 0
        ]
        XCTAssertEqual(MineSamplePuzzles.fixture.clues, expected)
    }
}
