import XCTest
import CoreGraphics
import SwiftUI
@testable import SudokuVision

/// Ring geometry (PLAN-visionos §4.2, §5.2): the arch-and-clasp layout, and the halo margin that keeps the whole
/// ring of every cell, edges and corners included, inside the scene.
final class VisionRingGeometryTests: XCTestCase {
    private let metrics: VisionMetrics = VisionMetrics.standard

    /// The plan's numbers: scene 1020, slab 740, halo 140, cells 76, gutters 8.
    func testDefaultMetrics() {
        XCTAssertEqual(metrics.sceneSide, 1020)
        XCTAssertEqual(metrics.slabSide, 740)
        XCTAssertEqual(metrics.halo, 140)
        XCTAssertEqual(metrics.cellSide, 76)
        XCTAssertEqual(metrics.gridSide, 700)
        XCTAssertEqual(metrics.gridOrigin, 160)
        XCTAssertEqual(metrics.plateSide, 228)
        XCTAssertGreaterThanOrEqual(metrics.cellSide, 60, "gaze targets are at least 60 pt")
        XCTAssertGreaterThanOrEqual(metrics.beadHitSize, 60)
        // The grid sits inside the slab.
        XCTAssertGreaterThan(metrics.gridOrigin, metrics.halo)
        // The layers come forward in order.
        let depths: [CGFloat] = [0, metrics.zPlates, metrics.zPeerWash, metrics.zEntries, metrics.zSelection,
                                 metrics.zNotices, metrics.zRing, metrics.zModal]
        XCTAssertEqual(depths, depths.sorted())
        XCTAssertEqual(metrics.zRing, 52)
        XCTAssertEqual(metrics.zModal, 84)
    }

    func testCellPositions() {
        XCTAssertEqual(VisionRingGeometry.cellOrigin(0, metrics: metrics), CGPoint(x: 160, y: 160))
        XCTAssertEqual(VisionRingGeometry.cellCenter(0, metrics: metrics), CGPoint(x: 198, y: 198))
        // Column 3 starts after one gutter, column 6 after two.
        XCTAssertEqual(VisionRingGeometry.cellOrigin(3, metrics: metrics).x, 160 + 3 * 76 + 8)
        XCTAssertEqual(VisionRingGeometry.cellOrigin(6, metrics: metrics).x, 160 + 6 * 76 + 16)
        XCTAssertEqual(VisionRingGeometry.cellOrigin(27, metrics: metrics).y, 160 + 3 * 76 + 8)
        XCTAssertEqual(VisionRingGeometry.cellCenter(80, metrics: metrics), CGPoint(x: 822, y: 822))
        // The centre cell is at the scene's centre.
        XCTAssertEqual(VisionRingGeometry.cellCenter(40, metrics: metrics), CGPoint(x: 510, y: 510))
        // Plates start at the first cell of their box.
        XCTAssertEqual(VisionRingGeometry.plateOrigin(0, metrics: metrics), CGPoint(x: 160, y: 160))
        XCTAssertEqual(VisionRingGeometry.plateOrigin(4, metrics: metrics),
                       VisionRingGeometry.cellOrigin(30, metrics: metrics))
        XCTAssertEqual(VisionRingGeometry.plateOrigin(8, metrics: metrics),
                       VisionRingGeometry.cellOrigin(60, metrics: metrics))
        // Every cell lies inside the slab.
        let slab: CGRect = CGRect(x: metrics.halo, y: metrics.halo, width: metrics.slabSide,
                                  height: metrics.slabSide)
        for i in 0..<81 {
            let origin: CGPoint = VisionRingGeometry.cellOrigin(i, metrics: metrics)
            let rect: CGRect = CGRect(x: origin.x, y: origin.y, width: metrics.cellSide, height: metrics.cellSide)
            XCTAssertTrue(slab.contains(rect), "cell \(i)")
        }
    }

    /// Arch and clasp (KT decision D5): ten slots at 36 degree steps, 5 at 12 o'clock, 1 at about 7 o'clock, 9 at
    /// about 5 o'clock, the clasp at 6 o'clock; low digits left, high digits right, mirrored pairs sum to ten.
    func testArchAndClaspAngles() {
        XCTAssertEqual(VisionRingSlot.all.count, 10)
        XCTAssertEqual(VisionRingGeometry.angleDegrees(VisionRingSlot.digit(5)), 0)
        XCTAssertEqual(VisionRingGeometry.angleDegrees(VisionRingSlot.digit(1)), -144)
        XCTAssertEqual(VisionRingGeometry.angleDegrees(VisionRingSlot.digit(9)), 144)
        XCTAssertEqual(VisionRingGeometry.angleDegrees(VisionRingSlot.clasp), 180)
        var angles: Set<Int> = []
        for slot in VisionRingSlot.all {
            let degrees: Int = Int(VisionRingGeometry.angleDegrees(slot))
            angles.insert(((degrees % 360) + 360) % 360)
        }
        XCTAssertEqual(angles, Set(stride(from: 0, to: 360, by: 36)), "ten distinct slots, 36 degrees apart")

        let radius: CGFloat = metrics.ringRadius
        let top: CGSize = VisionRingGeometry.offset(VisionRingSlot.digit(5), radius: radius)
        XCTAssertEqual(top.width, 0, accuracy: 0.001)
        XCTAssertEqual(top.height, -radius, accuracy: 0.001, "5 is straight up (y grows downward)")
        let clasp: CGSize = VisionRingGeometry.offset(VisionRingSlot.clasp, radius: radius)
        XCTAssertEqual(clasp.width, 0, accuracy: 0.001)
        XCTAssertEqual(clasp.height, radius, accuracy: 0.001, "the clasp is straight down")
        for d in 1...4 {
            let low: CGSize = VisionRingGeometry.offset(VisionRingSlot.digit(d), radius: radius)
            let high: CGSize = VisionRingGeometry.offset(VisionRingSlot.digit(10 - d), radius: radius)
            XCTAssertLessThan(low.width, 0, "digit \(d) is on the left")
            XCTAssertGreaterThan(high.width, 0, "digit \(10 - d) is on the right")
            XCTAssertEqual(low.width, -high.width, accuracy: 0.001)
            XCTAssertEqual(low.height, high.height, accuracy: 0.001)
        }
        // Digits ascend clockwise over the top: each next digit is higher up until 5, then lower.
        for d in 1...4 {
            let a: CGSize = VisionRingGeometry.offset(VisionRingSlot.digit(d), radius: radius)
            let b: CGSize = VisionRingGeometry.offset(VisionRingSlot.digit(d + 1), radius: radius)
            XCTAssertLessThan(b.height, a.height)
        }
        // 1 and 9 sit below the cell's centre line, beside the clasp.
        XCTAssertGreaterThan(VisionRingGeometry.offset(VisionRingSlot.digit(1), radius: radius).height, 0)
        // The slot offset does not depend on the cell: a digit is always at the same angle.
        let a: CGPoint = VisionRingGeometry.slotCenter(VisionRingSlot.digit(3), cell: 0, metrics: metrics)
        let b: CGPoint = VisionRingGeometry.slotCenter(VisionRingSlot.digit(3), cell: 80, metrics: metrics)
        let ca: CGPoint = VisionRingGeometry.cellCenter(0, metrics: metrics)
        let cb: CGPoint = VisionRingGeometry.cellCenter(80, metrics: metrics)
        XCTAssertEqual(a.x - ca.x, b.x - cb.x, accuracy: 0.001)
        XCTAssertEqual(a.y - ca.y, b.y - cb.y, accuracy: 0.001)
    }

    /// §5.2: the complete ring of any cell, corners included, lies inside the scene's bounds.
    func testEveryRingStaysInsideTheHalo() {
        let scene: CGRect = CGRect(x: 0, y: 0, width: metrics.sceneSide, height: metrics.sceneSide)
        for cell in 0..<81 {
            XCTAssertTrue(VisionRingGeometry.ringFitsScene(cell: cell, metrics: metrics), "cell \(cell)")
            for slot in VisionRingSlot.all {
                let rect: CGRect = VisionRingGeometry.slotHitRect(slot, cell: cell, metrics: metrics)
                XCTAssertTrue(scene.contains(rect), "cell \(cell), slot \(slot): \(rect)")
                XCTAssertEqual(rect.width, 60)
                XCTAssertEqual(rect.height, 60)
            }
        }
        // Edge and corner cells by name: the four corners and the four edge midpoints.
        for cell in [0, 8, 72, 80, 4, 36, 44, 76] {
            XCTAssertTrue(VisionRingGeometry.ringFitsScene(cell: cell, metrics: metrics), "cell \(cell)")
        }
    }

    /// §5.2: the lowest bead of a bottom-row cell ends 64 pt above the scene's bottom edge; by symmetry the same
    /// margin holds at the top.
    func testBottomRowClaspMargin() {
        for cell in 72...80 {
            let rect: CGRect = VisionRingGeometry.slotHitRect(VisionRingSlot.clasp, cell: cell, metrics: metrics)
            XCTAssertEqual(metrics.sceneSide - rect.maxY, 64, accuracy: 0.001, "cell \(cell)")
        }
        for cell in 0...8 {
            let rect: CGRect = VisionRingGeometry.slotHitRect(VisionRingSlot.digit(5), cell: cell, metrics: metrics)
            XCTAssertEqual(rect.minY, 64, accuracy: 0.001, "cell \(cell)")
        }
        // The widest slots (digits 2 and 3 on the left, 7 and 8 on the right) clear the side edges too.
        var minX: CGFloat = CGFloat.greatestFiniteMagnitude
        var maxX: CGFloat = 0
        for slot in VisionRingSlot.all {
            minX = min(minX, VisionRingGeometry.slotHitRect(slot, cell: 0, metrics: metrics).minX)
            maxX = max(maxX, VisionRingGeometry.slotHitRect(slot, cell: 80, metrics: metrics).maxX)
        }
        XCTAssertGreaterThan(minX, 60)
        XCTAssertLessThan(maxX, metrics.sceneSide - 60)
    }

    /// Beads do not overlap each other and leave the selected cell visible in the middle (§5.2).
    func testBeadsClearEachOtherAndTheCell() {
        XCTAssertGreaterThan(VisionRingGeometry.neighbourSpacing(metrics: metrics), metrics.beadHitSize)
        XCTAssertEqual(VisionRingGeometry.beadClearance(metrics: metrics), 22.26, accuracy: 0.05,
                       "about 22 pt from the cell's corner")
        let cell: CGRect = CGRect(x: 510 - 38, y: 510 - 38, width: 76, height: 76)
        for slot in VisionRingSlot.all {
            let center: CGPoint = VisionRingGeometry.slotCenter(slot, cell: 40, metrics: metrics)
            let bead: CGRect = CGRect(x: center.x - 28, y: center.y - 28, width: 56, height: 56)
            XCTAssertFalse(bead.intersects(cell), "slot \(slot)")
        }
    }

    /// KT option B: the top and bottom bars sit 80 pt from the slab, edge-aligned on anchors derived from the metrics.
    func testOrnamentAnchors() {
        XCTAssertEqual(metrics.ornamentGap, 80)
        let top: UnitPoint = metrics.topOrnamentAnchor
        let bottom: UnitPoint = metrics.bottomOrnamentAnchor
        XCTAssertEqual(top.x, 0.5)
        XCTAssertEqual(bottom.x, 0.5)
        XCTAssertEqual(top.y, (metrics.halo - metrics.ornamentGap) / metrics.sceneSide, accuracy: 0.000001)
        XCTAssertEqual(bottom.y, (metrics.sceneSide - metrics.halo + metrics.ornamentGap) / metrics.sceneSide,
                       accuracy: 0.000001)
        XCTAssertEqual(top.y * 1020, 60, accuracy: 0.001)
        XCTAssertEqual(bottom.y * 1020, 960, accuracy: 0.001)
        // The anchors follow the gap.
        var tuned: VisionMetrics = VisionMetrics.standard
        tuned.ornamentGap = 24
        XCTAssertEqual(tuned.topOrnamentAnchor.y * 1020, 116, accuracy: 0.001)
        XCTAssertEqual(tuned.bottomOrnamentAnchor.y * 1020, 904, accuracy: 0.001)
    }

    /// Option B never hides a bar: every ring, outer rows included, stays between the two bars' near edges.
    func testRingsClearTheOrnaments() {
        let barTop: CGFloat = metrics.halo - metrics.ornamentGap
        let barBottom: CGFloat = metrics.sceneSide - metrics.halo + metrics.ornamentGap
        for cell in 0...8 {
            let rect: CGRect = VisionRingGeometry.slotHitRect(VisionRingSlot.digit(5), cell: cell, metrics: metrics)
            XCTAssertGreaterThanOrEqual(rect.minY, barTop, "cell \(cell)")
        }
        for cell in 72...80 {
            let rect: CGRect = VisionRingGeometry.slotHitRect(VisionRingSlot.clasp, cell: cell, metrics: metrics)
            XCTAssertLessThanOrEqual(rect.maxY, barBottom, "cell \(cell)")
        }
        for cell in 0..<81 {
            for slot in VisionRingSlot.all {
                let rect: CGRect = VisionRingGeometry.slotHitRect(slot, cell: cell, metrics: metrics)
                XCTAssertGreaterThanOrEqual(rect.minY, barTop, "cell \(cell), slot \(slot)")
                XCTAssertLessThanOrEqual(rect.maxY, barBottom, "cell \(cell), slot \(slot)")
            }
        }
    }

    /// The check is real: without the halo a corner ring leaves the scene.
    func testRingWouldLeaveASceneWithoutHalo() {
        var tight: VisionMetrics = VisionMetrics.standard
        tight.sceneSide = tight.slabSide
        XCTAssertFalse(VisionRingGeometry.ringFitsScene(cell: 0, metrics: tight))
        XCTAssertFalse(VisionRingGeometry.ringFitsScene(cell: 80, metrics: tight))
        XCTAssertTrue(VisionRingGeometry.ringFitsScene(cell: 40, metrics: tight))
    }
}
