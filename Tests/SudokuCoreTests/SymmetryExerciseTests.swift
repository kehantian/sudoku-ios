import Foundation
import XCTest
import SudokuCore

/// `SymmetryExercise` (teach E5c, 换个样子 card 1, COPY-E5-E6-FINAL §4.4): the three keys keep a valid 4 x 4 sudoku
/// after every move, and 「重来」 restores the start.
final class SymmetryExerciseTests: XCTestCase {

    func testStartIsAValidSudoku() {
        let e: SymmetryExercise = SymmetryExercise.sym4
        XCTAssertEqual(e.size, 4)
        XCTAssertEqual(e.cellCount, 16)
        XCTAssertEqual(e.values, LessonMath.swap4)
        XCTAssertEqual(e.start, LessonMath.swap4)
        XCTAssertTrue(e.isValid)
        XCTAssertFalse(e.isChanged)
        XCTAssertNil(e.lastMove)
        XCTAssertEqual(SymmetryExercise.named("sym4"), SymmetryExercise.sym4)
        XCTAssertNil(SymmetryExercise.named("latin4"))
        XCTAssertNil(SymmetryExercise.named(""))
    }

    /// Every move, alone and in every sequence of up to 4 moves, keeps a valid sudoku.
    func testEveryMoveKeepsASudoku() {
        var frontier: [SymmetryExercise] = [SymmetryExercise.sym4]
        for _ in 0..<4 {
            var next: [SymmetryExercise] = []
            for board in frontier {
                for move in SymmetryMove.allCases {
                    var moved: SymmetryExercise = board
                    moved.apply(move)
                    XCTAssertTrue(moved.isValid, "\(move.rawValue) from \(board.values)")
                    XCTAssertEqual(moved.lastMove, move)
                    next.append(moved)
                }
            }
            frontier = next
        }
        XCTAssertEqual(frontier.count, 81)
    }

    /// What the UI test checks: 换行 → r1c1 = 3, 「变了样」; 镜像 → r1c2 = 1; 重来 → the start (r1c1 = 1).
    func testMovesAndReset() {
        var e: SymmetryExercise = SymmetryExercise.sym4
        e.apply(SymmetryMove.swapRows)
        XCTAssertEqual(e.values, [3, 4, 1, 2, 1, 2, 3, 4, 2, 1, 4, 3, 4, 3, 2, 1])
        XCTAssertTrue(e.isChanged)
        e.apply(SymmetryMove.mirror)
        XCTAssertEqual(e.values, [3, 1, 2, 4, 4, 2, 1, 3, 1, 3, 4, 2, 2, 4, 3, 1])
        XCTAssertEqual(e.values[0], 3)
        XCTAssertEqual(e.values[1], 1)
        XCTAssertTrue(e.isValid)
        XCTAssertTrue(e.isChanged)
        e.reset()
        XCTAssertEqual(e.values, LessonMath.swap4)
        XCTAssertFalse(e.isChanged)
        XCTAssertNil(e.lastMove)
        XCTAssertEqual(e.values[0], 1)
    }

    /// Each move undoes itself (a swap twice, a mirror twice): back to the start, and the status says so.
    func testMovesUndoThemselves() {
        for move in SymmetryMove.allCases {
            var e: SymmetryExercise = SymmetryExercise.sym4
            e.apply(move)
            XCTAssertTrue(e.isChanged, move.rawValue)
            e.apply(move)
            XCTAssertEqual(e.values, LessonMath.swap4, move.rawValue)
            XCTAssertFalse(e.isChanged, move.rawValue)
        }
        var c: SymmetryExercise = SymmetryExercise.sym4
        c.apply(SymmetryMove.swapColumns)
        XCTAssertEqual(c.values, [2, 1, 3, 4, 4, 3, 1, 2, 1, 2, 4, 3, 3, 4, 2, 1])
    }

    func testValidityCheck() {
        XCTAssertTrue(SymmetryExercise.isValidSudoku(LessonMath.swap4, size: 4, boxRows: 2, boxColumns: 2))
        // The Latin square of 拉丁方与 36 军官 has valid rows and columns but not boxes.
        XCTAssertFalse(SymmetryExercise.isValidSudoku(LessonMath.latinSquare, size: 4, boxRows: 2, boxColumns: 2))
        // Swapping rows 2 and 3 (two bands) breaks the boxes.
        let broken: [UInt8] = LessonMath.swapRows(LessonMath.swap4, size: 4, 1, 2)
        XCTAssertFalse(SymmetryExercise.isValidSudoku(broken, size: 4, boxRows: 2, boxColumns: 2))
        XCTAssertFalse(SymmetryExercise.isValidSudoku([1, 2, 3], size: 4, boxRows: 2, boxColumns: 2))
        XCTAssertFalse(SymmetryExercise.isValidSudoku(LessonMath.swap4, size: 4, boxRows: 0, boxColumns: 0))
    }
}
