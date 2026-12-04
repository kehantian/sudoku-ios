import Foundation
import XCTest
import SudokuCore

/// `CageExplorer` (teach E5b, COPY-E5-E6-FINAL §3.2, §4.3) and the drawn row of 为什么总是 45 card 3. The numbers are the
/// ones the cards print (facts.py [c2s3], [c2s10], [clamp], [fig.sum45]).
final class CageExplorerTests: XCTestCase {

    private func keys(_ e: CageExplorer) -> [String] {
        return e.combinations.map { (m: UInt16) -> String in CageExplorer.key(m) }
    }

    func testRangesAndClamp() {
        XCTAssertEqual(CageExplorer.sumRange(cells: 2), 3...17)
        XCTAssertEqual(CageExplorer.sumRange(cells: 3), 6...24)
        XCTAssertEqual(CageExplorer.sumRange(cells: 4), 10...30)
        // Cell count clamped to 2...4, then the sum to that count's range.
        let low: CageExplorer = CageExplorer(cells: 1, sum: 1)
        XCTAssertEqual(low.cells, 2)
        XCTAssertEqual(low.sum, 3)
        let high: CageExplorer = CageExplorer(cells: 9, sum: 99)
        XCTAssertEqual(high.cells, 4)
        XCTAssertEqual(high.sum, 30)
        // Every sum in range has at least one combination; at most 4 / 8 / 12 chips.
        let most: [Int: Int] = [2: 4, 3: 8, 4: 12]
        for n in 2...4 {
            var best: Int = 0
            for s in CageExplorer.sumRange(cells: n) {
                let count: Int = CageExplorer(cells: n, sum: s).combinations.count
                XCTAssertGreaterThan(count, 0, "\(n) cells, \(s)")
                best = max(best, count)
            }
            XCTAssertEqual(best, most[n], "\(n) cells")
        }
    }

    func testUniqueEdges() {
        for n in 2...4 {
            let range: ClosedRange<Int> = CageExplorer.sumRange(cells: n)
            for s in [range.lowerBound, range.lowerBound + 1, range.upperBound - 1, range.upperBound] {
                XCTAssertEqual(CageExplorer(cells: n, sum: s).combinations.count, 1, "\(n) cells, \(s)")
            }
            XCTAssertGreaterThan(CageExplorer(cells: n, sum: range.lowerBound + 2).combinations.count, 1)
        }
        XCTAssertEqual(keys(CageExplorer(cells: 2, sum: 3)), ["12"])
        XCTAssertEqual(keys(CageExplorer(cells: 2, sum: 17)), ["89"])
        XCTAssertEqual(keys(CageExplorer(cells: 3, sum: 6)), ["123"])
        XCTAssertEqual(keys(CageExplorer(cells: 3, sum: 24)), ["789"])
    }

    /// The counts the cards print: 2 cells / 3 → only 1 and 2 (card 1); 2 cells / 10 → 4 groups, ordered 1+9 … 4+6
    /// (card 3).
    func testPresetsAndCounts() {
        guard let one = CageExplorer.named("combo.2.3"), let three = CageExplorer.named("combo.2.10"),
              let free = CageExplorer.named("combo") else {
            XCTFail("a preset does not resolve")
            return
        }
        XCTAssertEqual(one.cells, 2)
        XCTAssertEqual(one.sum, 3)
        XCTAssertEqual(keys(one), ["12"])
        XCTAssertEqual(three.cells, 2)
        XCTAssertEqual(three.sum, 10)
        XCTAssertEqual(keys(three), ["19", "28", "37", "46"])
        XCTAssertEqual(three.combinations.count, 4)
        XCTAssertEqual(free.cells, 3)
        XCTAssertEqual(free.sum, 15)
        XCTAssertEqual(keys(free), ["159", "168", "249", "258", "267", "348", "357", "456"])
        XCTAssertNil(CageExplorer.named("combo.5.10"))
        XCTAssertNil(CageExplorer.named("combo.2.2"))
        XCTAssertNil(CageExplorer.named("combo.2.18"))
        XCTAssertNil(CageExplorer.named("combo.2"))
        XCTAssertNil(CageExplorer.named("rules4"))
        XCTAssertNil(CageExplorer.named("sym4"))
        XCTAssertNil(LatinExercise.named("combo"))
        XCTAssertNil(SymmetryExercise.named("combo.2.10"))
        let four: [String] = keys(CageExplorer(cells: 4, sum: 20))
        XCTAssertEqual(four, four.sorted())
        XCTAssertEqual(four.count, 12)
    }

    /// The UI test's taps on card 1 (UITestSupport.cageExplorer…): + cell → 3 cells, 6 (123); sum + → 7 (124);
    /// sum − → 6 (123); sum − at the bottom does nothing.
    func testStepsReclampAndLimits() {
        guard var e = CageExplorer.named("combo.2.3") else {
            XCTFail("combo.2.3")
            return
        }
        XCTAssertFalse(e.canRemoveCell)
        XCTAssertFalse(e.canLowerSum)
        XCTAssertTrue(e.addCell())
        XCTAssertEqual(e.cells, 3)
        XCTAssertEqual(e.sum, 6)
        XCTAssertEqual(keys(e), ["123"])
        XCTAssertTrue(e.raiseSum())
        XCTAssertEqual(e.sum, 7)
        XCTAssertEqual(keys(e), ["124"])
        XCTAssertTrue(e.lowerSum())
        XCTAssertEqual(keys(e), ["123"])
        XCTAssertFalse(e.lowerSum())
        XCTAssertEqual(e.sum, 6)
        XCTAssertTrue(e.addCell())
        XCTAssertEqual(e.sum, 10)
        XCTAssertFalse(e.addCell())
        XCTAssertEqual(e.cells, 4)
        var top: CageExplorer = CageExplorer(cells: 4, sum: 30)
        XCTAssertFalse(top.raiseSum())
        XCTAssertTrue(top.removeCell())
        XCTAssertEqual(top.sum, 24)
        XCTAssertTrue(top.removeCell())
        XCTAssertEqual(top.sum, 17)
        XCTAssertFalse(top.removeCell())
        XCTAssertEqual(top.cells, 2)
    }

    /// 为什么总是 45 card 3: cages 14, 9, 15 (38) wholly inside row 5, the loose cell r5c5 = 45 − 38 = 7.
    func testSum45Figure() {
        XCTAssertEqual(LessonMath.sum45Cages.map { (c: Cage) -> Int in c.sum }, [14, 9, 15])
        XCTAssertEqual(LessonMath.sum45CageTotal, 38)
        XCTAssertEqual(LessonMath.sum45LooseDigit, 7)
        XCTAssertEqual(LessonMath.sum45LooseCell, 40)
        let row: [Int] = House.row(LessonMath.sum45Row).cells
        XCTAssertEqual(LessonMath.sum45RowDigits.sorted(), [1, 2, 3, 4, 5, 6, 7, 8, 9])
        var covered: Set<Int> = []
        for cage in LessonMath.sum45Cages {
            var total: Int = 0
            var seen: Set<UInt8> = []
            for c in cage.cells {
                XCTAssertTrue(row.contains(c), "cage cell \(c) outside the row")
                let k: Int = c - row[0]
                total += Int(LessonMath.sum45RowDigits[k])
                seen.insert(LessonMath.sum45RowDigits[k])
                covered.insert(c)
            }
            XCTAssertEqual(total, cage.sum)
            XCTAssertEqual(seen.count, cage.cells.count)
        }
        XCTAssertEqual(Set(row).subtracting(covered), [LessonMath.sum45LooseCell])
        XCTAssertEqual(Int(LessonMath.sum45RowDigits[LessonMath.sum45LooseCell - row[0]]), LessonMath.sum45LooseDigit)
    }
}
