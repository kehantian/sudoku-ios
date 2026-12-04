import Foundation
import XCTest
import SudokuCore

/// `LessonMath` (teach E5): every number the 数学 card texts print (COPY-E5-E6-FINAL §3.1, recomputed by
/// `scratch/e5copy/facts.py`) comes out of Core here, so a drift fails in the Core job.
final class LessonMathTests: XCTestCase {

    /// 杀手数独里的数 card 1: 2 cells 1+2=3 … 8+9=17, 3 cells 6 … 24 (facts.py [min2max2, range2, range3]).
    func testKillerSumRanges() {
        XCTAssertEqual(LessonMath.sumRange(cells: 2), 3...17)
        XCTAssertEqual(LessonMath.sumRange(cells: 3), 6...24)
        XCTAssertEqual(LessonMath.sumRange(cells: 4), 10...30)
        XCTAssertNil(LessonMath.sumRange(cells: 0))
        XCTAssertEqual(LessonMath.combinations(cells: 2, sum: 3).map { (m: UInt16) -> [Int] in LessonMath.digits(m) },
                       [[1, 2]])
        XCTAssertEqual(LessonMath.combinations(cells: 2, sum: 17).map { (m: UInt16) -> [Int] in LessonMath.digits(m) },
                       [[8, 9]])
        // Every sum in between is reachable.
        let two: [LessonSumCount] = LessonMath.sumCounts(cells: 2)
        XCTAssertEqual(two.map { (c: LessonSumCount) -> Int in c.sum }, Array(3...17))
        XCTAssertEqual(two.map { (c: LessonSumCount) -> Int in c.count },
                       [1, 1, 2, 2, 3, 3, 4, 4, 4, 3, 3, 2, 2, 1, 1])
        XCTAssertEqual(LessonMath.sumCounts(cells: 3).map { (c: LessonSumCount) -> Int in c.sum }, Array(6...24))
    }

    /// Card 2: the edge sums with exactly one combination, asserted from `CageCombinations.table` (PLAN-e4 §10.3).
    func testUniqueEdgeSums() {
        XCTAssertEqual(LessonMath.uniqueSums(cells: 2), [3, 4, 16, 17])
        XCTAssertEqual(LessonMath.uniqueSums(cells: 3), [6, 7, 23, 24])
        for (cells, sums) in [(2, [3, 4, 16, 17]), (3, [6, 7, 23, 24])] {
            for s in 0...CageCombinations.maxSum {
                let n: Int = CageCombinations.table[cells][s].count
                XCTAssertEqual(n == 1, sums.contains(s), "\(cells) cells, sum \(s): \(n) combinations")
            }
        }
        let edges: [[Int]] = [3, 4, 16, 17].map { (s: Int) -> [Int] in
            LessonMath.digits(CageCombinations.table[2][s][0])
        }
        XCTAssertEqual(edges, [[1, 2], [1, 3], [7, 9], [8, 9]])
        let edges3: [[Int]] = [6, 7, 23, 24].map { (s: Int) -> [Int] in
            LessonMath.digits(CageCombinations.table[3][s][0])
        }
        XCTAssertEqual(edges3, [[1, 2, 3], [1, 2, 4], [6, 8, 9], [7, 8, 9]])
    }

    /// Card 3: d → 10 − d; 2 cells 4 = 1+3 only, 16 = 9+7 only (facts.py [mirror]).
    func testMirror() {
        let oneThree: UInt16 = 0b101
        XCTAssertEqual(LessonMath.digits(LessonMath.mirror(oneThree)), [7, 9])
        XCTAssertEqual(LessonMath.mirrorSum(cells: 2, sum: 4), 16)
        XCTAssertEqual(LessonMath.digits(LessonMath.mirror(0b1_0000)), [5])
        for k in 1...9 {
            for s in 0...CageCombinations.maxSum {
                let image: [UInt16] = LessonMath.combinations(cells: k, sum: s)
                    .map { (m: UInt16) -> UInt16 in LessonMath.mirror(m) }.sorted()
                let target: Int = LessonMath.mirrorSum(cells: k, sum: s)
                let expected: [UInt16] = (target >= 0 && target <= CageCombinations.maxSum)
                    ? LessonMath.combinations(cells: k, sum: target).sorted() : []
                XCTAssertEqual(image, expected, "\(k) cells, sum \(s)")
            }
        }
    }

    /// Card 4: a row is 45; the lit cage of the figure makes 6 (1 + 5), so the rest is 39 (facts.py [rest39]).
    func testRowRest() {
        XCTAssertEqual(LessonMath.houseSum, 45)
        XCTAssertEqual(LessonMath.rest(afterCage: 6), 39)
        XCTAssertEqual(LessonMath.row45Values, [7, 9, 3, 6, 8, 4, 2, 1, 5])
        XCTAssertEqual(LessonMath.row45CageSum, 6)
        XCTAssertEqual(LessonMath.row45Cage.map { (c: Int) -> Int in c / 9 }, [4, 4])
        let all: Int = LessonMath.row45Values.reduce(0) { (a: Int, d: UInt8) -> Int in a + Int(d) }
        XCTAssertEqual(all - LessonMath.row45CageSum, 39)
    }

    /// Card 5: five odd digits; their sum is odd, so 45 is odd (facts.py [odd]).
    func testOddDigits() {
        XCTAssertEqual(LessonMath.oddDigits, [1, 3, 5, 7, 9])
        XCTAssertEqual(LessonMath.oddDigits.count, 5)
        XCTAssertEqual(LessonMath.oddDigits.reduce(0, +) % 2, 1)
        XCTAssertEqual(LessonMath.houseSum % 2, 1)
    }

    /// 1 加到 9: 45 = 4 × 10 + 5; 1 … 100 = 5,050; 9 rows = 405; squares 285 (facts.py [gauss45, gauss100, grid405,
    /// sq285]).
    func testGaussNumbers() {
        XCTAssertEqual(LessonMath.gauss(9), 45)
        XCTAssertEqual(LessonMath.gauss(100), 5_050)
        XCTAssertEqual(100 * 101 / 2, LessonMath.gauss(100))
        XCTAssertEqual(LessonMath.gridSum, 405)
        XCTAssertEqual(LessonMath.squares(9), 285)
        var squares: Int = 0
        for d in 1...9 {
            squares += d * d
        }
        XCTAssertEqual(squares, 285)
        var covered: [Int] = [LessonMath.gaussMiddle]
        for pair in LessonMath.gaussPairs {
            XCTAssertEqual(pair.reduce(0, +), 10)
            covered += pair
        }
        XCTAssertEqual(covered.sorted(), Array(1...9))
        XCTAssertEqual(LessonMath.gaussPairs.count * 10 + LessonMath.gaussMiddle, 45)
        XCTAssertEqual(LessonMath.grouped(LessonMath.gauss(100)), "5,050")
    }

    /// 给点涂颜色: 20 peers = 8 + 8 + 4, 810 lines, a row is a 9-clique (facts.py [peers, row9clique]).
    func testPeers() {
        for cell in 0..<81 {
            XCTAssertEqual(LessonMath.peers(of: cell).count, 20, "cell \(cell)")
        }
        XCTAssertEqual(LessonMath.peerLineCount, 810)
        let center: Int = LessonMath.coloringCenter
        let peers: Set<Int> = Set(LessonMath.peers(of: center))
        let row: Set<Int> = Set(House.row(center / 9).cells).subtracting([center])
        let column: Set<Int> = Set(House.column(center % 9).cells).subtracting([center])
        let box: Set<Int> = Set(House.box((center / 27) * 3 + (center % 9) / 3).cells).subtracting([center])
        XCTAssertEqual(row.count, 8)
        XCTAssertEqual(column.count, 8)
        XCTAssertEqual(box.subtracting(row).subtracting(column).count, 4)
        XCTAssertEqual(peers, row.union(column).union(box))
        for sample in LessonMath.coloringSamplePeers {
            XCTAssertTrue(peers.contains(sample), "sample \(sample)")
        }
        let rowCells: [Int] = House.row(LessonMath.coloringRow).cells
        for a in rowCells {
            for b in rowCells where b != a {
                XCTAssertTrue(LessonMath.peers(of: a).contains(b))
            }
        }
    }

    /// 一共有多少种数独: the counts and every rounding the cards print (VF-4, VF-5, VF-12, VF-13; facts.py
    /// [grids.round, perperson.*, universe, disguise, disguise.round, ess.round, fewer.*, 1296, sym]).
    func testCountNumbers() {
        XCTAssertEqual(LessonMath.filledGridsText.filter { (c: Character) -> Bool in c != "," },
                       "6670903752021072936960")
        XCTAssertEqual(LessonMath.filledGrids, 6.670903752021073e21, accuracy: 1e7)
        XCTAssertEqual(LessonMath.rowOrders, 1_296)
        XCTAssertEqual(LessonMath.rowOrders, 6 * 6 * 6 * 6)
        XCTAssertEqual(LessonMath.symmetries, 3_359_232)
        XCTAssertEqual(LessonMath.relabelings, (1...9).reduce(1, *))
        XCTAssertEqual(LessonMath.disguises, 1_218_998_108_160)
        XCTAssertEqual(LessonMath.grouped(LessonMath.essentiallyDifferent), "5,472,730,538")
        XCTAssertEqual(LessonMath.grouped(LessonMath.symmetries), "3,359,232")
        XCTAssertEqual(LessonMath.grouped(7), "7")
        XCTAssertEqual(LessonMath.grouped(1_000), "1,000")
        // 「约 67 万亿亿」 (万亿亿 = 10^20), 「约 1.2 万亿」 (10^12), 「约 55 亿」 (10^8).
        XCTAssertEqual(LessonMath.significant(LessonMath.filledGrids / 1e20, 2), 67, accuracy: 1e-9)
        XCTAssertEqual(LessonMath.significant(Double(LessonMath.disguises) / 1e12, 2), 1.2, accuracy: 1e-9)
        XCTAssertEqual(LessonMath.significant(Double(LessonMath.essentiallyDifferent) / 1e8, 2), 55, accuracy: 1e-9)
        // 「每人约分 8000 亿种」 for 8.1 and 8.2 billion people; 「宇宙年龄的约 1.5 万倍」.
        XCTAssertEqual(LessonMath.significant(LessonMath.perPerson(population: 8.1e9), 1), 8e11, accuracy: 1)
        XCTAssertEqual(LessonMath.significant(LessonMath.perPerson(population: 8.2e9), 1), 8e11, accuracy: 1)
        XCTAssertEqual(LessonMath.significant(LessonMath.universeAges, 2), 15_000, accuracy: 1e-6)
        XCTAssertGreaterThan(LessonMath.universeAges, 15_000)
        XCTAssertLessThan(LessonMath.universeAges, 15_500)
        // 「比地球上的人还少」.
        XCTAssertLessThan(LessonMath.essentiallyDifferent, 8_100_000_000)
    }

    /// The 4 x 4 row-swap figure: a sudoku before and after swapping rows 1 and 2 (one band).
    func testSwap4() {
        let before: LatinExercise = LatinExercise(size: 4, boxRows: 2, boxColumns: 2, givens: LessonMath.swap4)
        XCTAssertTrue(before.isSolved)
        let rows: [Int] = LessonMath.swap4Rows
        XCTAssertEqual(rows.count, 2)
        let swapped: [UInt8] = LessonMath.swapRows(LessonMath.swap4, size: 4, rows[0], rows[1])
        XCTAssertNotEqual(swapped, LessonMath.swap4)
        let after: LatinExercise = LatinExercise(size: 4, boxRows: 2, boxColumns: 2, givens: swapped)
        XCTAssertTrue(after.isSolved)
        XCTAssertEqual(Array(swapped[0..<4]), Array(LessonMath.swap4[4..<8]))
    }

    /// 拉丁方与 36 军官: the drawn squares (facts.py [pair3, officers]).
    func testLatinFigures() {
        let square: [Int] = LessonMath.latinSquare.map { (d: UInt8) -> Int in Int(d) }
        XCTAssertTrue(LessonMath.isLatin(square, size: 4))
        XCTAssertTrue(LessonMath.isLatin(LessonMath.pair3Colors, size: 3))
        XCTAssertTrue(LessonMath.isLatin(LessonMath.pair3Shapes, size: 3))
        var pairs: Set<Int> = []
        for i in 0..<9 {
            pairs.insert(LessonMath.pair3Colors[i] * 3 + LessonMath.pair3Shapes[i])
        }
        XCTAssertEqual(pairs.count, 9, "every colour / shape pair once")
        XCTAssertTrue(LessonMath.isLatin(LessonMath.officerRanks, size: 6))
        XCTAssertTrue(LessonMath.isLatin(LessonMath.officerRegiments, size: 6))
        var officers: Set<Int> = []
        for i in 0..<36 {
            officers.insert(LessonMath.officerRanks[i] * 6 + LessonMath.officerRegiments[i])
        }
        XCTAssertLessThan(officers.count, 36, "the attempt repeats an officer")
        let clash: [Int] = LessonMath.officerClash
        XCTAssertEqual(clash, [0, 21])
        if clash.count == 2 {
            XCTAssertEqual(LessonMath.officerRanks[clash[0]], LessonMath.officerRanks[clash[1]])
            XCTAssertEqual(LessonMath.officerRegiments[clash[0]], LessonMath.officerRegiments[clash[1]])
        }
        XCTAssertEqual(6 * 6, 36)
    }
}
