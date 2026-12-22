import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Polish P2 (A3): `CageOutline`, the outline path shared by the 讲解 board and the lesson figures. The two lesson
/// cages that used to be drawn as their bounding rectangle: 「每组都有的数」 (`LessonMath.lockCage`, cells 30, 31, 39:
/// an L) and 「两格的 45」 card 3 (the third of `LessonMath.pairDiffCages`, cells 41, 42, 43, 44, 52: a row of four
/// with one cell below). Cells of side 10 and an inset of 1, so every coordinate is a whole number.
final class CageOutlineTests: XCTestCase {

    private typealias Segment = CageOutline.Segment

    private static let side: CGFloat = 10
    private static let inset: CGFloat = 1

    private static func outline(_ cells: [Int]) -> [Segment] {
        return CageOutline.segments(cells: cells, side: side, inset: inset)
    }

    /// The same segment with its lower end first.
    private static func normal(_ s: Segment) -> Segment {
        if s.x0 < s.x1 || (s.x0 == s.x1 && s.y0 <= s.y1) {
            return s
        }
        return Segment(x0: s.x1, y0: s.y1, x1: s.x0, y1: s.y0)
    }

    private static func key(_ s: Segment) -> String {
        let n: Segment = normal(s)
        return "\(Int(n.x0.rounded())),\(Int(n.y0.rounded()))-\(Int(n.x1.rounded())),\(Int(n.y1.rounded()))"
    }

    private static func keys(_ segments: [Segment]) -> [String] {
        return segments.map { (s: Segment) -> String in key(s) }.sorted()
    }

    private static func length(_ segments: [Segment]) -> CGFloat {
        var total: CGFloat = 0
        for s in segments {
            total += s.length
        }
        return total
    }

    private static func bounds(_ segments: [Segment]) -> CGRect {
        var minX: CGFloat = CGFloat.greatestFiniteMagnitude
        var minY: CGFloat = CGFloat.greatestFiniteMagnitude
        var maxX: CGFloat = -CGFloat.greatestFiniteMagnitude
        var maxY: CGFloat = -CGFloat.greatestFiniteMagnitude
        for s in segments {
            minX = min(minX, s.x0, s.x1)
            minY = min(minY, s.y0, s.y1)
            maxX = max(maxX, s.x0, s.x1)
            maxY = max(maxY, s.y0, s.y1)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// `point` lies on one of the segments.
    private static func covers(_ segments: [Segment], _ x: CGFloat, _ y: CGFloat) -> Bool {
        for s in segments {
            let n: Segment = normal(s)
            if x >= n.x0 - 0.001 && x <= n.x1 + 0.001 && y >= n.y0 - 0.001 && y <= n.y1 + 0.001 {
                return true
            }
        }
        return false
    }

    /// No segment runs along the border two neighbouring cells of the cage share: none crosses the strip of
    /// ± inset / 2 around that border (the outline of a concave corner stays a full inset away from it).
    private func checkNoInteriorLine(_ cells: [Int], _ segments: [Segment], _ tag: String) {
        let side: CGFloat = CageOutlineTests.side
        let half: CGFloat = CageOutlineTests.inset / 2
        let members: Set<Int> = Set(cells)
        var pairs: Int = 0
        for i in cells {
            let r: Int = i / 9
            let c: Int = i % 9
            if c < 8 && members.contains(i + 1) {
                pairs += 1
                let x: CGFloat = CGFloat(c + 1) * side
                let y0: CGFloat = CGFloat(r) * side
                for s in segments where !s.isHorizontal {
                    let n: Segment = CageOutlineTests.normal(s)
                    let overlaps: Bool = n.y1 > y0 + 0.001 && n.y0 < y0 + side - 0.001
                    XCTAssertFalse(abs(n.x0 - x) < half && overlaps,
                                   "\(tag): a line between cells \(i) and \(i + 1): \(CageOutlineTests.key(s))")
                }
            }
            if r < 8 && members.contains(i + 9) {
                pairs += 1
                let y: CGFloat = CGFloat(r + 1) * side
                let x0: CGFloat = CGFloat(c) * side
                for s in segments where s.isHorizontal {
                    let n: Segment = CageOutlineTests.normal(s)
                    let overlaps: Bool = n.x1 > x0 + 0.001 && n.x0 < x0 + side - 0.001
                    XCTAssertFalse(abs(n.y0 - y) < half && overlaps,
                                   "\(tag): a line between cells \(i) and \(i + 9): \(CageOutlineTests.key(s))")
                }
            }
        }
        XCTAssertEqual(pairs, cells.count - 1, "\(tag): neighbouring pairs")
    }

    func testLessonCagesAreTheOnesUnderTest() {
        XCTAssertEqual(LessonMath.lockCage.cells, [30, 31, 39])
        XCTAssertEqual(LessonMath.pairDiffCages.last?.cells, [41, 42, 43, 44, 52])
    }

    /// 「每组都有的数」: r4c4, r4c5, r5c4. Six sides (five convex corners and one concave), r4c5 inside.
    func testLockCageIsAnL() {
        let cells: [Int] = [30, 31, 39]
        let segments: [Segment] = CageOutlineTests.outline(cells)
        let expected: [String] = [
            // r4c4 (x 30...40, y 30...40): top, left, and the concave corner towards r5c5.
            "31,31-40,31", "31,31-31,40", "39,39-40,39", "39,39-39,40",
            // r4c5 (x 40...50): top, bottom, right.
            "40,31-49,31", "40,39-49,39", "49,31-49,39",
            // r5c4 (y 40...50): bottom, left, right.
            "31,49-39,49", "31,40-31,49", "39,40-39,49"
        ]
        XCTAssertEqual(CageOutlineTests.keys(segments), expected.sorted())
        // An L of three cells: perimeter 80, minus 2 × inset per convex corner (5), plus 2 × inset per concave (1).
        XCTAssertEqual(CageOutlineTests.length(segments), 72, accuracy: 0.001)
        XCTAssertEqual(CageOutlineTests.bounds(segments), CGRect(x: 31, y: 31, width: 18, height: 18))
        checkNoInteriorLine(cells, segments, "lock")
        // r4c5 is inside: its top and right edges are drawn (the bounding rectangle of 30...39 ended at x = 40).
        XCTAssertTrue(CageOutlineTests.covers(segments, 45, 31))
        XCTAssertTrue(CageOutlineTests.covers(segments, 49, 35))
        // r5c5 is outside: nothing on its right or bottom edge.
        XCTAssertFalse(CageOutlineTests.covers(segments, 49, 45))
        XCTAssertFalse(CageOutlineTests.covers(segments, 45, 49))
    }

    /// 「两格的 45」 card 3: r5c6–r5c9 and r6c8. Eight sides (six convex corners, two concave); r5c9 inside, r6c6 and
    /// r6c7 outside (the bounding rectangle of 41...52 had it the other way round).
    func testPairDiffCageIsARowWithOneCellBelow() {
        let cells: [Int] = [41, 42, 43, 44, 52]
        let segments: [Segment] = CageOutlineTests.outline(cells)
        let expected: [String] = [
            // r5c6 (x 50...60, y 40...50): top, bottom, left.
            "51,41-60,41", "51,49-60,49", "51,41-51,49",
            // r5c7 (x 60...70): top, bottom.
            "60,41-70,41", "60,49-70,49",
            // r5c8 (x 70...80): top, and both concave corners above r6c8.
            "70,41-80,41", "70,49-71,49", "71,49-71,50", "79,49-80,49", "79,49-79,50",
            // r5c9 (x 80...90): top, bottom, right.
            "80,41-89,41", "80,49-89,49", "89,41-89,49",
            // r6c8 (x 70...80, y 50...60): bottom, left, right.
            "71,59-79,59", "71,50-71,59", "79,50-79,59"
        ]
        XCTAssertEqual(CageOutlineTests.keys(segments), expected.sorted())
        XCTAssertEqual(CageOutlineTests.length(segments), 112, accuracy: 0.001)
        XCTAssertEqual(CageOutlineTests.bounds(segments), CGRect(x: 51, y: 41, width: 38, height: 18))
        checkNoInteriorLine(cells, segments, "pairDiff")
        // r5c9's right edge is drawn.
        XCTAssertTrue(CageOutlineTests.covers(segments, 89, 45))
        // r6c6 and r6c7 are outside: the row's bottom edge runs above them, and nothing is drawn below them.
        XCTAssertTrue(CageOutlineTests.covers(segments, 55, 49))
        XCTAssertTrue(CageOutlineTests.covers(segments, 65, 49))
        XCTAssertFalse(CageOutlineTests.covers(segments, 55, 59))
        XCTAssertFalse(CageOutlineTests.covers(segments, 65, 59))
        XCTAssertFalse(CageOutlineTests.covers(segments, 51, 55))
    }

    /// A rectangular cage (r5c1, r5c2) is its inset rectangle: four sides (one per cell edge), nothing else.
    func testRectangularCageIsItsInsetRectangle() {
        let cells: [Int] = [36, 37]
        let segments: [Segment] = CageOutlineTests.outline(cells)
        let expected: [String] = ["1,41-10,41", "10,41-19,41", "1,49-10,49", "10,49-19,49", "1,41-1,49",
                                  "19,41-19,49"]
        XCTAssertEqual(CageOutlineTests.keys(segments), expected.sorted())
        XCTAssertEqual(CageOutlineTests.bounds(segments), CGRect(x: 1, y: 41, width: 18, height: 8))
        XCTAssertEqual(CageOutlineTests.length(segments), 52, accuracy: 0.001)
        checkNoInteriorLine(cells, segments, "rectangle")
        // The path has the same bounds, and a one-cell cage is the cell's inset square.
        let path: Path = CageOutline.path(cells: cells, side: CageOutlineTests.side, inset: CageOutlineTests.inset)
        XCTAssertEqual(path.boundingRect, CGRect(x: 1, y: 41, width: 18, height: 8))
        let one: [Segment] = CageOutlineTests.outline([40])
        XCTAssertEqual(CageOutlineTests.keys(one), ["41,41-41,49", "41,41-49,41", "41,49-49,49", "49,41-49,49"])
    }

    /// A lesson cage keeps the inset of the rectangle it was drawn as (3 pt): a rectangular cage's outline has the
    /// bounds of that rectangle at every lesson board size, well inside the 1.5 pt the plan allows.
    func testLessonFigureInsetKeepsRectangularCagesInPlace() {
        XCTAssertEqual(FigureMarks.cageInset, 3)
        for side in [28.0, 37.5, 40.5, 62.0] as [CGFloat] {
            for cage in LessonMath.sum45Cages + [LessonMath.clashLeft, LessonMath.clashRight] {
                guard let first = cage.cells.min(), let last = cage.cells.max() else { continue }
                let old = CGRect(x: CGFloat(first % 9) * side + 3, y: CGFloat(first / 9) * side + 3,
                                 width: CGFloat(last % 9 - first % 9 + 1) * side - 6,
                                 height: CGFloat(last / 9 - first / 9 + 1) * side - 6)
                let now: CGRect = CageOutline.path(cells: cage.cells, side: side,
                                                   inset: FigureMarks.cageInset).boundingRect
                XCTAssertEqual(now.minX, old.minX, accuracy: 0.001)
                XCTAssertEqual(now.minY, old.minY, accuracy: 0.001)
                XCTAssertEqual(now.maxX, old.maxX, accuracy: 0.001)
                XCTAssertEqual(now.maxY, old.maxY, accuracy: 0.001)
            }
        }
    }

    /// Out-of-range cells are ignored, and the order of the cells does not matter.
    func testInvalidCellsAndOrder() {
        let a: [Segment] = CageOutlineTests.outline([39, -1, 31, 81, 30])
        XCTAssertEqual(a, CageOutlineTests.outline([30, 31, 39]))
        XCTAssertTrue(CageOutlineTests.outline([]).isEmpty)
    }

    /// The lesson sheet keeps the cage marks of a hand-drawn card and drops the moving emphasis.
    func testCagesOnlyKeepsCagesAndDropsEmphasis() {
        var marks: FigureMarks = FigureMarks.none
        marks.sweeps = [[36, 37, 38]]
        marks.pulses = [40]
        marks.strikes = [41]
        marks.places = [[42]]
        marks.cages = [LessonMath.lockCage]
        marks.cageOutline = LessonMath.row45Cage
        marks.cageSum = 6
        marks.firstCageSolid = true
        let kept: FigureMarks = marks.cagesOnly
        XCTAssertEqual(kept.cages, [LessonMath.lockCage])
        XCTAssertEqual(kept.cageOutline, LessonMath.row45Cage)
        XCTAssertEqual(kept.cageSum, 6)
        XCTAssertTrue(kept.firstCageSolid)
        XCTAssertTrue(kept.sweeps.isEmpty && kept.pulses.isEmpty && kept.strikes.isEmpty && kept.places.isEmpty)
        XCTAssertTrue(kept.hasOverlay)
        XCTAssertFalse(kept.reveals)
        XCTAssertEqual(FigureMarks.none.cagesOnly, FigureMarks.none)
    }
}
