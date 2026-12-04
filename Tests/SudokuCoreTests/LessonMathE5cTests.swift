import Foundation
import XCTest
import SudokuCore

/// `LessonMath` (teach E5c): the numbers the 正好一次 / 开关和等式 / 换个样子 / 更大的数独 cards print and their figures
/// draw (COPY-E5-E6-FINAL §3.3, `scratch/e5copy/facts.py` [cover, cover4, n4, n6, grids4, 1296, sym]).
final class LessonMathE5cTests: XCTestCase {

    /// 324 rules, 729 choices, 81 picked, 4 rules per choice; the 4 x 4 figure is 64 x 64.
    func testExactCoverSizes() {
        XCTAssertEqual(LessonMath.coverConditions(9), 324)
        XCTAssertEqual(LessonMath.coverChoices(9), 729)
        XCTAssertEqual(LessonMath.coverTicksPerChoice, 4)
        XCTAssertEqual(LessonMath.coverConditions(4), 64)
        XCTAssertEqual(LessonMath.coverChoices(4), 64)
        XCTAssertEqual(LessonMath.coverFigureSize, 4)
        XCTAssertEqual(LessonMath.coverFigureBox, 2)
        // 9 x 9: every choice ticks 4 distinct conditions inside 0..<324, every condition is ticked by 9 choices.
        var hits9: [Int] = [Int](repeating: 0, count: 324)
        for r in 0..<9 {
            for c in 0..<9 {
                for d in 1...9 {
                    let columns: [Int] = LessonMath.coverColumns(row: r, column: c, digit: d, size: 9, box: 3)
                    XCTAssertEqual(Set(columns).count, 4)
                    for k in columns {
                        hits9[k] += 1
                    }
                }
            }
        }
        XCTAssertEqual(Set(hits9), [9])
    }

    /// The drawn 4 x 4 matrix: 64 rows of 4 ticks, every column ticked 4 times; the 16 choices of `swap4` cover every
    /// column exactly once (card 4: 「挑出 81 种选法，让 324 条规则各满足一次」 at 4 x 4 size).
    func testCoverFigure() {
        let n: Int = LessonMath.coverFigureSize
        let box: Int = LessonMath.coverFigureBox
        var hits: [Int] = [Int](repeating: 0, count: 64)
        var rows: Set<Int> = []
        for r in 0..<n {
            for c in 0..<n {
                for d in 1...n {
                    rows.insert(LessonMath.coverChoice(row: r, column: c, digit: d, size: n))
                    for k in LessonMath.coverColumns(row: r, column: c, digit: d, size: n, box: box) {
                        hits[k] += 1
                    }
                }
            }
        }
        XCTAssertEqual(rows, Set(0..<64))
        XCTAssertEqual(Set(hits), [4])
        let solution: [Int] = LessonMath.coverSolutionRows(LessonMath.swap4, size: n)
        XCTAssertEqual(solution.count, 16)
        var covered: [Int] = [Int](repeating: 0, count: 64)
        for choice in solution {
            let cell: Int = choice / n
            let digit: Int = choice % n + 1
            for k in LessonMath.coverColumns(row: cell / n, column: cell % n, digit: digit, size: n, box: box) {
                covered[k] += 1
            }
        }
        XCTAssertEqual(covered, [Int](repeating: 1, count: 64))
        XCTAssertEqual(LessonMath.coverLitChoice, LessonMath.coverChoice(row: 0, column: 0, digit: 1, size: n))
        XCTAssertEqual(LessonMath.coverColumns(row: 0, column: 0, digit: 1, size: n, box: box), [0, 16, 32, 48])
    }

    /// 开关和等式: 729 switches, 324 equations; the equation figure has 1 switch on; the cage 3 + 7 = 10 is a real
    /// 2-cell combination.
    func testZeroOneModel() {
        XCTAssertEqual(LessonMath.coverChoices(9), 729)
        XCTAssertEqual(LessonMath.coverConditions(9), 324)
        XCTAssertTrue((1...9).contains(LessonMath.ipEquationDigit))
        XCTAssertEqual(LessonMath.ipCageDigits.reduce(0, +), LessonMath.ipCageSum)
        let combos: [[Int]] = LessonMath.combinations(cells: 2, sum: LessonMath.ipCageSum)
            .map { (m: UInt16) -> [Int] in LessonMath.digits(m) }
        XCTAssertTrue(combos.contains(LessonMath.ipCageDigits))
    }

    /// 换个样子 card 2: the permutation matrix has one 1 per row and column, and multiplying swaps rows 1 and 2;
    /// the mirror is the transpose.
    func testPermutationMatrix() {
        let m: [Int] = LessonMath.permutationMatrix(size: 4, swapping: 0, 1)
        XCTAssertEqual(m, [0, 1, 0, 0,
                           1, 0, 0, 0,
                           0, 0, 1, 0,
                           0, 0, 0, 1])
        for i in 0..<4 {
            var row: Int = 0
            var column: Int = 0
            for j in 0..<4 {
                row += m[i * 4 + j]
                column += m[j * 4 + i]
            }
            XCTAssertEqual(row, 1)
            XCTAssertEqual(column, 1)
        }
        let product: [Int] = LessonMath.multiply(m, LessonMath.swap4, size: 4)
        let swapped: [Int] = LessonMath.swapRows(LessonMath.swap4, size: 4, 0, 1).map { (d: UInt8) -> Int in Int(d) }
        XCTAssertEqual(product, swapped)
        let mirrored: [UInt8] = SymmetryExercise.transpose(LessonMath.swap4, size: 4)
        for r in 0..<4 {
            for c in 0..<4 {
                XCTAssertEqual(mirrored[r * 4 + c], LessonMath.swap4[c * 4 + r])
            }
        }
    }

    /// Card 3: 1,296 row orders (3!³ × 3!), the same for columns, × 2 = 3,359,232; × 9! = 1,218,998,108,160. The
    /// band-keeping row orders are counted by brute force for the 4 x 4 board (8 of 24).
    func testSymmetryCount() {
        XCTAssertEqual(LessonMath.bandRowOrders(box: 3), 1_296)
        XCTAssertEqual(LessonMath.bandRowOrders(box: 3), LessonMath.rowOrders)
        XCTAssertEqual(LessonMath.bandRowOrders(box: 2), 8)
        XCTAssertEqual(LessonMath.symmetries, 3_359_232)
        XCTAssertEqual(LessonMath.rowOrders * LessonMath.rowOrders * 2, 3_359_232)
        XCTAssertEqual(LessonMath.factorial(9), LessonMath.relabelings)
        XCTAssertEqual(LessonMath.disguises, 1_218_998_108_160)
        XCTAssertEqual(LessonMath.grouped(LessonMath.rowOrders), "1,296")
        XCTAssertEqual(LessonMath.grouped(LessonMath.symmetries), "3,359,232")
        var kept: Int = 0
        var all: Int = 0
        for a in 0..<4 {
            for b in 0..<4 where b != a {
                for c in 0..<4 where c != a && c != b {
                    let d: Int = 6 - a - b - c
                    all += 1
                    if LessonMath.keepsBands([a, b, c, d], box: 2) {
                        kept += 1
                    }
                }
            }
        }
        XCTAssertEqual(all, 24)
        XCTAssertEqual(kept, 8)
    }

    /// 更大的数独: cells n⁴ 16, 81, 256, 625; choices n⁶ 64, 729, 4,096, 15,625; filled 4 x 4 grids 288 (exhaustive
    /// count), 9 x 9 about 6.7 × 10²¹; 16 x 16 and 25 x 25 not known.
    func testGrowth() {
        XCTAssertEqual(LessonMath.growthBoxes.map { (b: Int) -> Int in LessonMath.growthSide(b) }, [4, 9, 16, 25])
        XCTAssertEqual(LessonMath.growthBoxes.map { (b: Int) -> Int in LessonMath.growthCells(b) }, [16, 81, 256, 625])
        XCTAssertEqual(LessonMath.growthBoxes.map { (b: Int) -> Int in LessonMath.growthChoices(b) },
                       [64, 729, 4_096, 15_625])
        XCTAssertEqual(LessonMath.growthBoxes.map { (b: Int) -> String in LessonMath.grouped(LessonMath.growthChoices(b)) },
                       ["64", "729", "4,096", "15,625"])
        let empty: LatinExercise = LatinExercise(size: 4, boxRows: 2, boxColumns: 2, givens: [])
        XCTAssertEqual(LatinExercise.solutionCount(empty, limit: 1_000), 288)
        XCTAssertEqual(LessonMath.filledGrids4, 288)
        XCTAssertEqual(LessonMath.growthGridsLog10(2) ?? 0, log10(288.0), accuracy: 1e-9)
        XCTAssertEqual(LessonMath.growthGridsLog10(3) ?? 0, 21.824, accuracy: 0.001)
        XCTAssertNil(LessonMath.growthGridsLog10(4))
        XCTAssertNil(LessonMath.growthGridsLog10(5))
    }
}
