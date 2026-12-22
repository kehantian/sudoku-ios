import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Minefield M6 (plan §5.3, §7.3): `GameMetrics(size:rails:)`. With `rails: 0` (classic, killer) every number is the
/// one of the layout before M6 (pinned below from a port of the old formulas; 877.5 and 270 are also pinned by
/// `IdleHintTests`); with the minefield rails the board block (board + rails) and the controls fit every CI size.
final class MineLayoutMetricsTests: XCTestCase {

    /// (width, height, boardSide, controlsWidth, actionHeight, padButtonHeight, topInset, controlsGap) of the old
    /// `GameMetrics(size:)`, from a line-by-line port of its formulas (orch scratch, M6).
    private static let oldValues: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (402, 724, 378.0, 378.0, 54.81, 66.15, 8.0, 38.37),
        (390, 709, 364.5, 364.5, 52.8525, 63.7875, 8.0, 42.1425),
        (440, 805, 414.0, 414.0, 60, 72, 8.0, 49.5),
        (440, 806, 414.0, 414.0, 60, 72, 8.0, 50.0),
        (320, 558, 292.5, 292.5, 44, 49.833333, 8.0, 28.0),
        (390, 609, 364.5, 364.5, 52.5, 44, 8, 16.0),
        (1032, 1282, 981.0, 981.0, 73.575, 85.094444, 0, 0),
        (1032, 1219, 981.0, 981.0, 73.575, 85.094444, 0, 0),
        (1376, 938, 877.5, 408, 76.8, 128, 0, 0),
        (1376, 878, 828.0, 408, 76.8, 128, 0, 0),
        (1133, 590, 540.0, 356.4, 66.48, 110.8, 0, 0),
        (500, 320, 270.0, 156, 48, 44, 0, 0)
    ]

    /// Game-screen sizes of the CI devices and windows (plan §7.3): iPhones, iPad 13" portrait and landscape, a short
    /// landscape window and a compact wide window.
    private static let ciSizes: [CGSize] = [
        CGSize(width: 402, height: 724), CGSize(width: 390, height: 709), CGSize(width: 440, height: 805),
        CGSize(width: 440, height: 806),
        CGSize(width: 390, height: 609), CGSize(width: 320, height: 558), CGSize(width: 1032, height: 1282),
        CGSize(width: 1032, height: 1219), CGSize(width: 1376, height: 938), CGSize(width: 1376, height: 878),
        CGSize(width: 1133, height: 590), CGSize(width: 500, height: 320)
    ]

    func testZeroRailsIsTheOldLayout() {
        for v in MineLayoutMetricsTests.oldValues {
            let size = CGSize(width: v.0, height: v.1)
            let tag: String = "\(v.0) x \(v.1)"
            let plain: GameMetrics = GameMetrics(size: size)
            let zero: GameMetrics = GameMetrics(size: size, rails: 0)
            XCTAssertEqual(plain, zero, tag)
            XCTAssertEqual(zero.rails, 0, tag)
            XCTAssertEqual(zero.boardBlock, zero.boardSide, tag)
            XCTAssertEqual(zero.boardSide, v.2, accuracy: 0.001, tag)
            XCTAssertEqual(zero.controlsWidth, v.3, accuracy: 0.001, tag)
            XCTAssertEqual(zero.actionHeight, v.4, accuracy: 0.001, tag)
            XCTAssertEqual(zero.padButtonHeight, v.5, accuracy: 0.001, tag)
            XCTAssertEqual(zero.topInset, v.6, accuracy: 0.001, tag)
            XCTAssertEqual(zero.controlsGap, v.7, accuracy: 0.001, tag)
            XCTAssertEqual(zero.controlsHostHeight, max(zero.boardSide, zero.controlsHeight), accuracy: 0.001, tag)
        }
    }

    func testRailThickness() {
        XCTAssertEqual(MineRailMetrics.thickness(for: CGSize(width: 402, height: 724)), 14)
        XCTAssertEqual(MineRailMetrics.thickness(for: CGSize(width: 500, height: 320)), 14)
        XCTAssertEqual(MineRailMetrics.thickness(for: CGSize(width: 1032, height: 1282)), 20)
        XCTAssertEqual(MineRailMetrics.thickness(for: CGSize(width: 1376, height: 938)), 20)
    }

    /// The board block and the controls (action row + tool pad in the number pad's frame) stay inside the size.
    func testMinefieldBlockAndControlsFitEveryCISize() {
        for size in MineLayoutMetricsTests.ciSizes {
            let tag: String = "\(size.width) x \(size.height)"
            let rails: CGFloat = MineRailMetrics.thickness(for: size)
            let m: GameMetrics = GameMetrics(size: size, rails: rails)
            let plain: GameMetrics = GameMetrics(size: size)
            XCTAssertEqual(m.rails, rails, tag)
            XCTAssertEqual(m.boardBlock, m.boardSide + rails, accuracy: 0.001, tag)
            XCTAssertEqual(m.isWide, plain.isWide, tag)
            XCTAssertLessThan(m.boardSide, plain.boardSide, tag)
            XCTAssertGreaterThanOrEqual(m.boardSide, 120, tag)
            // One cell is a multiple of half a point, as in the sudoku board.
            let cell: CGFloat = m.boardSide / 9
            XCTAssertEqual(cell * 2, (cell * 2).rounded(), accuracy: 0.0001, tag)

            // The tool pad takes the number pad's frame, so controlsHeight is the same block.
            let actionRows: CGFloat = m.isWide ? 2 : 1
            let controls: CGFloat = actionRows * m.actionHeight + (actionRows - 1) * m.actionSpacing + m.groupGap
                + MineToolArrangement.height(m)
            XCTAssertEqual(controls, m.controlsHeight, accuracy: 0.001, tag)

            if m.isWide {
                XCTAssertLessThanOrEqual(m.controlsHostHeight, size.height + 0.001, tag)
                XCTAssertLessThanOrEqual(m.boardBlock + m.columnGap + m.controlsWidth, size.width + 0.001, tag)
            } else if m.topAligned {
                XCTAssertLessThanOrEqual(m.topInset + m.boardBlock + m.controlsGap + m.controlsHeight,
                                         size.height + 0.001, tag)
                XCTAssertEqual(m.controlsWidth, m.boardBlock, accuracy: 0.001, tag)
                XCTAssertLessThanOrEqual(m.boardBlock, size.width, tag)
            } else {
                XCTAssertLessThanOrEqual(m.boardBlock + m.stackSpacing + m.controlsHeight, size.height + 0.001, tag)
                XCTAssertEqual(m.controlsWidth, m.boardBlock, accuracy: 0.001, tag)
                XCTAssertLessThanOrEqual(m.boardBlock, size.width, tag)
            }

            // The dial and both tool keys get room in every arrangement.
            let arrangement: MineToolArrangement = MineToolArrangement.make(m)
            let height: CGFloat = MineToolArrangement.height(m)
            let dial: CGFloat = MineToolArrangement.dialSide(arrangement, width: m.controlsWidth, height: height,
                                                             keyHeight: m.padButtonHeight, spacing: m.padSpacing)
            XCTAssertGreaterThanOrEqual(dial, 44, tag)
            XCTAssertLessThanOrEqual(dial, height + 0.001, tag)
            switch arrangement {
            case .grid, .row:
                let keyWidth: CGFloat = (m.controlsWidth - dial - 2 * m.padSpacing) / 2
                XCTAssertGreaterThanOrEqual(keyWidth, 44, tag)
            case .column:
                XCTAssertLessThanOrEqual(dial, m.controlsWidth + 0.001, tag)
                XCTAssertGreaterThanOrEqual((m.controlsWidth - m.padSpacing) / 2, 44, tag)
            }
        }
    }

    func testArrangementPerLayout() {
        XCTAssertEqual(MineToolArrangement.make(GameMetrics(size: CGSize(width: 402, height: 724), rails: 14)),
                       MineToolArrangement.grid)
        XCTAssertEqual(MineToolArrangement.make(GameMetrics(size: CGSize(width: 1032, height: 1282), rails: 20)),
                       MineToolArrangement.row)
        XCTAssertEqual(MineToolArrangement.make(GameMetrics(size: CGSize(width: 1376, height: 938), rails: 20)),
                       MineToolArrangement.column)
    }

    /// Bead slots fit their segment: N beads with gaps and the over-count label stay inside one cell.
    func testRailBeadsFitTheirSegment() {
        for size in MineLayoutMetricsTests.ciSizes {
            let rails: CGFloat = MineRailMetrics.thickness(for: size)
            let m: GameMetrics = GameMetrics(size: size, rails: rails)
            let cell: CGFloat = m.boardSide / 9
            for n in 1...3 {
                let bead: CGFloat = MineRailMetrics.beadDiameter(thickness: rails, length: cell, n: n)
                let used: CGFloat = CGFloat(n - 1) * bead * 4 / 3 + bead + bead * 1.6
                XCTAssertLessThanOrEqual(used, cell, "\(size) n=\(n)")
                XCTAssertLessThanOrEqual(bead, rails, "\(size) n=\(n)")
                // Exercise both axes with a 12 × 10 pt label, including the 500 × 320 window.
                for length in [CGFloat(12), CGFloat(10)] {
                    let segment = MineRailMetrics.segment(length: cell, n: n, preferred: bead, labelLength: length)
                    let slots: CGFloat = CGFloat(n - 1) * segment.bead * 4 / 3 + segment.bead
                    XCTAssertGreaterThanOrEqual(segment.bead, 2)
                    XCTAssertEqual(segment.used, slots + 0.15 * segment.bead + length, accuracy: 0.001)
                    XCTAssertLessThanOrEqual(segment.used, cell, "\(size) n=\(n)")
                }
            }
        }
        XCTAssertNil(MineRailMetrics.overText(MineUnitCount(marked: 2, n: 2), highlightErrors: true))
        XCTAssertEqual(MineRailMetrics.overText(MineUnitCount(marked: 3, n: 2), highlightErrors: false), "+1")
        XCTAssertEqual(MineRailMetrics.overText(MineUnitCount(marked: 5, n: 2), highlightErrors: false), "+3")
        XCTAssertEqual(MineRailMetrics.overText(MineUnitCount(marked: 3, n: 2), highlightErrors: true), "!")
    }
}
