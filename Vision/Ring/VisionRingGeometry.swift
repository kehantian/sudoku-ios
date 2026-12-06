import CoreGraphics
import Foundation

/// One of the ten places of the digit ring (PLAN-visionos §5.2, "arch and clasp", KT decision D5).
enum VisionRingSlot: Hashable {
    case digit(Int)
    /// The notes clasp at 6 o'clock.
    case clasp

    /// Digits 1...9 in order, then the clasp.
    static let all: [VisionRingSlot] = (1...9).map { (d: Int) -> VisionRingSlot in VisionRingSlot.digit(d) }
        + [VisionRingSlot.clasp]
}

/// Pure geometry of the board grid and the digit ring, in the scene's coordinate space (origin top left, y down,
/// side `metrics.sceneSide`). No SwiftUI: unit-tested in `VisionRingGeometryTests`.
enum VisionRingGeometry {
    /// Ten slots at 36 degree steps.
    static let stepDegrees: Double = 36

    /// Angle of a slot in degrees, clockwise from 12 o'clock, in -180..<180 for digits and 180 for the clasp.
    /// Digit 5 is at 12 o'clock (0); 1 is at -144 (about 7 o'clock), 9 at +144 (about 5 o'clock). A digit has the
    /// same angle for every cell, and the pairs d and 10 - d mirror each other left and right.
    static func angleDegrees(_ slot: VisionRingSlot) -> Double {
        switch slot {
        case .digit(let d):
            return Double(d - 5) * stepDegrees
        case .clasp:
            return 180
        }
    }

    /// Offset of a slot's centre from the cell's centre (y grows downward).
    static func offset(_ slot: VisionRingSlot, radius: CGFloat) -> CGSize {
        let radians: Double = angleDegrees(slot) * Double.pi / 180
        return CGSize(width: radius * CGFloat(sin(radians)), height: -radius * CGFloat(cos(radians)))
    }

    /// Top left corner of cell `index` (0...80, row-major) in the scene.
    static func cellOrigin(_ index: Int, metrics: VisionMetrics) -> CGPoint {
        let row: Int = index / 9
        let col: Int = index % 9
        let x: CGFloat = metrics.gridOrigin + CGFloat(col) * metrics.cellSide + CGFloat(col / 3) * metrics.boxGutter
        let y: CGFloat = metrics.gridOrigin + CGFloat(row) * metrics.cellSide + CGFloat(row / 3) * metrics.boxGutter
        return CGPoint(x: x, y: y)
    }

    /// Centre of cell `index` in the scene.
    static func cellCenter(_ index: Int, metrics: VisionMetrics) -> CGPoint {
        let origin: CGPoint = cellOrigin(index, metrics: metrics)
        return CGPoint(x: origin.x + metrics.cellSide / 2, y: origin.y + metrics.cellSide / 2)
    }

    /// Top left corner of box plate `box` (0...8, row-major) in the scene.
    static func plateOrigin(_ box: Int, metrics: VisionMetrics) -> CGPoint {
        return cellOrigin((box / 3) * 27 + (box % 3) * 3, metrics: metrics)
    }

    /// Centre of a slot of the ring around cell `index`.
    static func slotCenter(_ slot: VisionRingSlot, cell index: Int, metrics: VisionMetrics) -> CGPoint {
        let center: CGPoint = cellCenter(index, metrics: metrics)
        let shift: CGSize = offset(slot, radius: metrics.ringRadius)
        return CGPoint(x: center.x + shift.width, y: center.y + shift.height)
    }

    /// The hit area of a slot (a square of `beadHitSize`, which also bounds the visible bead).
    static func slotHitRect(_ slot: VisionRingSlot, cell index: Int, metrics: VisionMetrics) -> CGRect {
        let center: CGPoint = slotCenter(slot, cell: index, metrics: metrics)
        let side: CGFloat = max(metrics.beadHitSize, metrics.beadSize)
        return CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    /// True when the whole ring of cell `index` (every slot's hit area) lies inside the scene (§5.2: never clipped).
    static func ringFitsScene(cell index: Int, metrics: VisionMetrics) -> Bool {
        let scene: CGRect = CGRect(x: 0, y: 0, width: metrics.sceneSide, height: metrics.sceneSide)
        for slot in VisionRingSlot.all {
            if !scene.contains(slotHitRect(slot, cell: index, metrics: metrics)) {
                return false
            }
        }
        return true
    }

    /// Smallest gap between the selected cell and a bead's visible edge (§5.2: about 22 pt with the defaults). The
    /// worst case is a bead straight out from a cell corner: radius - half diagonal - half bead.
    static func beadClearance(metrics: VisionMetrics) -> CGFloat {
        let halfDiagonal: CGFloat = metrics.cellSide / 2 * CGFloat(2.0.squareRoot())
        return metrics.ringRadius - halfDiagonal - metrics.beadSize / 2
    }

    /// Distance between the centres of two neighbouring slots (they must not overlap: more than `beadHitSize`).
    static func neighbourSpacing(metrics: VisionMetrics) -> CGFloat {
        return 2 * metrics.ringRadius * CGFloat(sin(stepDegrees / 2 * Double.pi / 180))
    }
}
