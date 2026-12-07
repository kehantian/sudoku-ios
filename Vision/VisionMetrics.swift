import SwiftUI
import Observation

/// Every size, depth and duration of the spatial board (PLAN-visionos §4.2, §4.3, §5.2), in points. This is the one
/// metrics file of risk R2: the debug tuning panel edits a copy of it live, and `SpatialBoardView` takes it as input
/// and knows nothing about the scene that hosts it (§4.1).
struct VisionMetrics: Equatable {
    // MARK: Scene and slab (§4.2)

    /// Default side of the board scene.
    var sceneSide: CGFloat = 1020
    /// Side of the visible glass slab. The transparent halo around it is `(sceneSide - slabSide) / 2` = 140.
    var slabSide: CGFloat = 740
    var slabCornerRadius: CGFloat = 44
    /// Side of one cell.
    var cellSide: CGFloat = 76
    /// Gap between two 3 x 3 box plates.
    var boxGutter: CGFloat = 8
    var plateCornerRadius: CGFloat = 14

    // MARK: Ornaments (KT option B, 2026-12-07)

    /// Gap from the slab's edge to the near edge of the top and bottom bars. 80 clears the ring's 76 pt reach past
    /// the slab (a row 0 or row 8 ring), so the bars never need to hide.
    var ornamentGap: CGFloat = 80

    // MARK: Layer depths, toward the viewer (§4.3)

    var zPlates: CGFloat = 6
    var zPeerWash: CGFloat = 7
    var zEntries: CGFloat = 16
    /// Same-digit entries lift this much above `zEntries`; a wrong entry rests half of it higher (§5.5).
    var zEntryLift: CGFloat = 4
    var zSelection: CGFloat = 24
    var zNotices: CGFloat = 36
    var zRing: CGFloat = 52
    var zModal: CGFloat = 84
    /// Multiplies every depth above (tuning panel: "layer gaps").
    var depthScale: CGFloat = 1

    // MARK: Digit ring (§5.2)

    /// Radius of the circle the bead centres lie on.
    var ringRadius: CGFloat = 104
    /// Visible diameter of a bead.
    var beadSize: CGFloat = 56
    /// Side of a bead's hit area (the 60 pt gaze minimum).
    var beadHitSize: CGFloat = 60

    // MARK: Motion (§5.6)

    var ringOpenSeconds: Double = 0.2
    var commitSeconds: Double = 0.22
    /// 「还有错误」 stays this long (§5.5).
    var noticeSeconds: Double = 2.5

    static let standard: VisionMetrics = VisionMetrics()

    /// Transparent margin around the slab where the ring of edge and corner cells extends.
    var halo: CGFloat {
        return (sceneSide - slabSide) / 2
    }

    /// Where the top bar's bottom edge attaches: `ornamentGap` above the slab, in the scene's unit space.
    var topOrnamentAnchor: UnitPoint {
        return UnitPoint(x: 0.5, y: (halo - ornamentGap) / sceneSide)
    }

    /// Where the bottom bar's top edge attaches: `ornamentGap` below the slab, in the scene's unit space.
    var bottomOrnamentAnchor: UnitPoint {
        return UnitPoint(x: 0.5, y: (sceneSide - halo + ornamentGap) / sceneSide)
    }

    /// Side of the 9 x 9 grid: nine cells and two gutters.
    var gridSide: CGFloat {
        return cellSide * 9 + boxGutter * 2
    }

    /// Side of one 3 x 3 box plate.
    var plateSide: CGFloat {
        return cellSide * 3
    }

    /// Distance from the scene's edge to the grid's edge.
    var gridOrigin: CGFloat {
        return (sceneSide - gridSide) / 2
    }

    func depth(_ z: CGFloat) -> CGFloat {
        return z * depthScale
    }
}

/// The metrics in use. Release builds never change them; debug builds edit them from the tuning panel (R2).
@MainActor
@Observable
final class VisionTuning {
    var metrics: VisionMetrics = VisionMetrics.standard
    /// The debug tuning panel is on screen. Always false at launch, so CI screenshots never show it.
    var showsPanel: Bool = false

    func reset() {
        metrics = VisionMetrics.standard
    }
}
