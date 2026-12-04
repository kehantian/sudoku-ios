import Foundation
import XCTest
import SudokuCore

/// `LatinExercise` (teach E4c, PLAN-e4 §9.3, §13.1): the 4 x 4 board of 数独是什么 card 5.
final class LatinExerciseTests: XCTestCase {

    func testRules4IsUnique() {
        let e: LatinExercise = LatinExercise.rules4
        XCTAssertEqual(e.size, 4)
        XCTAssertEqual(e.boxRows, 2)
        XCTAssertEqual(e.boxColumns, 2)
        XCTAssertEqual(e.givens.count, 16)
        XCTAssertEqual(e.givens.filter { (d: UInt8) -> Bool in d != 0 }.count, 6)
        XCTAssertEqual(LatinExercise.solutionCount(e, limit: 2), 1)
        // The one solution, filled in by hand: solved.
        let solution: [UInt8] = [1, 2, 3, 4, 3, 4, 1, 2, 2, 1, 4, 3, 4, 3, 2, 1]
        var filled: LatinExercise = e
        for i in 0..<16 where !e.isGiven(i) {
            XCTAssertTrue(filled.set(solution[i], at: i), "cell \(i)")
        }
        XCTAssertTrue(filled.isSolved)
        XCTAssertEqual(filled.values, solution)
        // The UI test's cell 0 (r1c1): 2 repeats r1c2 in its row, 1 is right (UITestSupport.mini*).
        XCTAssertFalse(e.isGiven(0))
        XCTAssertEqual(e.givens[1], 2)
        XCTAssertEqual(solution[0], 1)
    }

    func testConflictsRowColumnBox() {
        var e: LatinExercise = LatinExercise.rules4
        XCTAssertEqual(e.conflicts, [])
        XCTAssertNil(e.firstConflict)
        // Row: r1c1 = 2 next to the given 2 at r1c2 (also the same box; rows come first).
        e.set(2, at: 0)
        XCTAssertEqual(e.firstConflict, LatinConflict(house: House.row(0), digit: 2))
        XCTAssertEqual(e.conflictHouse, House.row(0))
        XCTAssertEqual(e.conflicts, [0, 1])
        e.set(1, at: 0)
        XCTAssertNil(e.firstConflict)
        XCTAssertEqual(e.conflicts, [])
        // Column: r3c1 = 3 under the given 3 at r2c1 (box 3 holds no 3).
        e.set(3, at: 8)
        XCTAssertEqual(e.firstConflict, LatinConflict(house: House.column(0), digit: 3))
        XCTAssertEqual(e.conflicts, [4, 8])
        e.clear(at: 8)
        XCTAssertNil(e.firstConflict)
        // Box only: 2 at r3c4 and r4c3 share box 3 but no row or column.
        e.set(2, at: 11)
        e.set(2, at: 14)
        XCTAssertEqual(e.firstConflict, LatinConflict(house: House.box(3), digit: 2))
        XCTAssertEqual(e.conflicts, [11, 14])
    }

    func testSolvedDetection() {
        var e: LatinExercise = LatinExercise.rules4
        XCTAssertFalse(e.isSolved)
        // Full but wrong: swap two digits of the solution in row 2 (r2c2, r2c3).
        let wrong: [UInt8] = [1, 2, 3, 4, 3, 1, 4, 2, 2, 4, 4, 3, 4, 3, 2, 1]
        for i in 0..<16 where !e.isGiven(i) {
            e.set(wrong[i], at: i)
        }
        XCTAssertFalse(e.values.contains(0))
        XCTAssertNotNil(e.firstConflict)
        XCTAssertFalse(e.isSolved)
    }

    func testGivensAreFixedAndResetRestores() {
        var e: LatinExercise = LatinExercise.rules4
        XCTAssertFalse(e.set(3, at: 1), "a given cannot change")
        XCTAssertEqual(e.values[1], 2)
        XCTAssertFalse(e.set(5, at: 0), "digit out of range")
        XCTAssertFalse(e.set(0, at: 0), "digit 0")
        XCTAssertFalse(e.set(1, at: 16), "cell out of range")
        XCTAssertFalse(e.set(1, at: -1), "negative cell")
        XCTAssertEqual(e.values, e.givens)
        e.clear(at: 1)
        XCTAssertEqual(e.values[1], 2, "a given cannot be cleared")
        XCTAssertTrue(e.set(1, at: 0))
        XCTAssertTrue(e.set(4, at: 2))
        XCTAssertNotEqual(e.values, e.givens)
        e.reset()
        XCTAssertEqual(e.values, e.givens)
        XCTAssertEqual(e, LatinExercise.rules4)
    }

    func testNoBoxesVariant() {
        // A plain 4 x 4 Latin square: the box repeat of the 2 x 2 board is allowed here.
        let givens: [UInt8] = [1, 0, 0, 0,
                               0, 1, 0, 0,
                               0, 0, 0, 0,
                               0, 0, 0, 0]
        var plain: LatinExercise = LatinExercise(size: 4, boxRows: 0, boxColumns: 0, givens: givens)
        XCTAssertEqual(plain.units.count, 8)
        XCTAssertNil(plain.firstConflict)
        let boxed: LatinExercise = LatinExercise(size: 4, boxRows: 2, boxColumns: 2, givens: givens)
        XCTAssertEqual(boxed.units.count, 12)
        XCTAssertEqual(boxed.firstConflict, LatinConflict(house: House.box(0), digit: 1))
        XCTAssertEqual(LatinExercise.solutionCount(boxed, limit: 5), 0)
        XCTAssertGreaterThan(LatinExercise.solutionCount(plain, limit: 5), 1)
        plain.set(1, at: 2)
        XCTAssertEqual(plain.firstConflict, LatinConflict(house: House.row(0), digit: 1))
    }

    func testBoxesThatDoNotTileAreDropped() {
        // 4 x 2 boxes on a 4 x 4 board divide the size but give 8 cells per box: normalised to no boxes.
        let givens: [UInt8] = [UInt8](repeating: 0, count: 16)
        let wrong: LatinExercise = LatinExercise(size: 4, boxRows: 4, boxColumns: 2, givens: givens)
        XCTAssertFalse(LatinExercise.boxesTile(size: 4, boxRows: 4, boxColumns: 2))
        XCTAssertTrue(LatinExercise.boxesTile(size: 4, boxRows: 2, boxColumns: 2))
        XCTAssertEqual(wrong.boxRows, 0)
        XCTAssertEqual(wrong.boxColumns, 0)
        XCTAssertEqual(wrong.units.count, 8)
        for unit in wrong.units {
            for c in unit.cells {
                XCTAssertTrue(c >= 0 && c < wrong.cellCount, "cell \(c) outside the board")
            }
        }
        XCTAssertEqual(LatinExercise.rules4.boxRows, 2)
        XCTAssertEqual(LatinExercise.rules4.boxColumns, 2)
        XCTAssertEqual(LatinExercise.rules4.units.count, 12)
    }

    /// 拉丁方与 36 军官 card 2 (teach E5): rows and columns only, one solution (the cyclic Latin square of
    /// `LessonMath.latinSquare`, which is not a 2 x 2-box sudoku), and only row / column conflicts.
    func testLatin4IsUniqueWithoutBoxes() {
        let e: LatinExercise = LatinExercise.latin4
        XCTAssertEqual(e.size, 4)
        XCTAssertEqual(e.boxRows, 0)
        XCTAssertEqual(e.boxColumns, 0)
        XCTAssertEqual(e.units.count, 8)
        XCTAssertEqual(e.givens.filter { (d: UInt8) -> Bool in d != 0 }.count, 6)
        XCTAssertNil(e.firstConflict)
        XCTAssertEqual(LatinExercise.solutionCount(e, limit: 2), 1)
        let solution: [UInt8] = LessonMath.latinSquare
        var filled: LatinExercise = e
        for i in 0..<16 where !e.isGiven(i) {
            XCTAssertTrue(filled.set(solution[i], at: i), "cell \(i)")
        }
        for i in 0..<16 where e.isGiven(i) {
            XCTAssertEqual(e.givens[i], solution[i], "given \(i)")
        }
        XCTAssertTrue(filled.isSolved)
        XCTAssertEqual(filled.values, solution)
        // The same grid is not a sudoku: with 2 x 2 boxes it repeats a digit in a box.
        let boxed: LatinExercise = LatinExercise(size: 4, boxRows: 2, boxColumns: 2, givens: solution)
        XCTAssertFalse(boxed.isSolved)
        // The UI test (test21_MathLessons): cell 0 (r1c1) is empty, 2 repeats the given r1c2 in row 1, 1 is right.
        XCTAssertFalse(e.isGiven(0))
        XCTAssertEqual(e.givens[1], 2)
        XCTAssertEqual(solution[0], 1)
        var row: LatinExercise = e
        row.set(2, at: 0)
        XCTAssertEqual(row.firstConflict, LatinConflict(house: House.row(0), digit: 2))
        XCTAssertEqual(row.conflicts, [0, 1])
        row.set(1, at: 0)
        XCTAssertNil(row.firstConflict)
        var column: LatinExercise = e
        column.set(3, at: 0)
        XCTAssertEqual(column.firstConflict, LatinConflict(house: House.column(0), digit: 3))
        // A repeat inside a 2 x 2 block only (r2c1 = 2 next to r1c2 = 2) is no conflict without boxes.
        var block: LatinExercise = e
        block.set(2, at: 4)
        XCTAssertNil(block.firstConflict)
        XCTAssertEqual(block.conflicts, [])
    }

    func testExercisesByName() {
        XCTAssertEqual(LatinExercise.named("rules4"), LatinExercise.rules4)
        XCTAssertEqual(LatinExercise.named("latin4"), LatinExercise.latin4)
        XCTAssertNil(LatinExercise.named("sym4"))
        XCTAssertNil(LatinExercise.named(""))
    }
}
