import SwiftUI
import SudokuCore

/// Killer: the thin accent outline around the cage of the selected cell (polish P9, B9). It lies exactly on that cage's
/// dashes, so it keeps their distance from the grid lines and from the digits and notes, and it leaves the same gap for
/// the sum. With another cage the old outline fades out while the new one fades in, in step with the cell highlights.
/// Only the game board has this layer; 讲解 outlines its own cages (`ExplainBoardView`) and the share card none.
struct CageFocusLayer: View {
    let cages: [Cage]
    /// The outlined cage, an index into `cages` (`GameModel.selectedCage`); nil = none.
    let focus: Int?
    /// Side of one cell.
    let side: CGFloat
    /// `BoardMotion.isOn`; false = the outline moves at once.
    let motion: Bool

    var body: some View {
        let levels: LevelVector = CageFocusLayer.levels(focus: focus, count: cages.count)
        CageFocusCanvas(levels: levels, cages: cages, side: side)
            .animation(BoardMotion.fillAnimation(motion), value: levels)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Per cage: 1 for the outlined one, 0 for the others.
    nonisolated static func levels(focus: Int?, count: Int) -> LevelVector {
        return LevelVector((0..<count).map { (k: Int) -> Double in k == focus ? 1 : 0 })
    }

    /// Wider than the dashes by a quarter of a point on each side, so none of them shows beside the outline.
    nonisolated static func lineWidth(_ side: CGFloat) -> CGFloat {
        return CageLabelMetrics.dashWidth(side) + 0.5
    }

    /// The outline of `cells`: the perimeter the dashes follow (`CageOutline`), with one difference. In the corner cells
    /// of the board the dashes run on under the board's round border; there the outline turns early, in an arc parallel
    /// to that border.
    nonisolated static func outline(cells: [Int], side: CGFloat) -> Path {
        let inset: CGFloat = CageLabelMetrics.dashInset(side)
        let far: CGFloat = side * 9 - inset
        let radius: CGFloat = max(0, Theme.boardCornerRadius - inset)
        var path = Path()

        // The board corners in `cells`: where the perimeter turns, and the directions into the board.
        var corners: [(point: CGPoint, dx: CGFloat, dy: CGFloat)] = []
        if radius > 0 {
            for cell in [0, 8, 72, 80] where cells.contains(cell) {
                let isLeft: Bool = cell % 9 == 0
                let isTop: Bool = cell < 9
                corners.append((point: CGPoint(x: isLeft ? inset : far, y: isTop ? inset : far),
                                dx: isLeft ? 1 : -1, dy: isTop ? 1 : -1))
            }
        }
        for corner in corners {
            let below = CGPoint(x: corner.point.x, y: corner.point.y + corner.dy * radius)
            let beside = CGPoint(x: corner.point.x + corner.dx * radius, y: corner.point.y)
            path.move(to: below)
            path.addArc(tangent1End: corner.point, tangent2End: beside, radius: radius)
        }

        /// The end `p` of a segment, moved along it to where the arc begins if it is one of those corners.
        func end(_ p: CGPoint, horizontal: Bool) -> CGPoint {
            for corner in corners where abs(p.x - corner.point.x) < 0.01 && abs(p.y - corner.point.y) < 0.01 {
                return horizontal ? CGPoint(x: p.x + corner.dx * radius, y: p.y)
                    : CGPoint(x: p.x, y: p.y + corner.dy * radius)
            }
            return p
        }
        for s in CageOutline.segments(cells: cells, side: side, inset: inset) {
            path.move(to: end(CGPoint(x: s.x0, y: s.y0), horizontal: s.isHorizontal))
            path.addLine(to: end(CGPoint(x: s.x1, y: s.y1), horizontal: s.isHorizontal))
        }
        return path
    }

    /// Every outline at its level, with a gap for the sum of its cage. Round caps close the corners between the segments.
    nonisolated static func draw(in context: inout GraphicsContext, cages: [Cage], levels: LevelVector,
                                 side: CGFloat) {
        let style = StrokeStyle(lineWidth: lineWidth(side), lineCap: .round)
        for k in cages.indices {
            let level: Double = levels.level(k)
            if level <= 0 { continue }
            var layer: GraphicsContext = context
            layer.opacity *= level
            if let sum = BoardOverlay.sumLabel(cages[k], in: context, side: side) {
                layer.clip(to: sum.patch, options: .inverse)
            }
            layer.stroke(outline(cells: cages[k].cells, side: side),
                         with: GraphicsContext.Shading.color(Color.accentColor), style: style)
        }
    }
}

/// The layer's canvas at `levels`, which SwiftUI moves from one cage to the next (`BoardOverlayCanvas`).
struct CageFocusCanvas: View, Animatable {
    var levels: LevelVector
    let cages: [Cage]
    let side: CGFloat

    /// Nonisolated for the reason given at `MeshLayer.animatableData`.
    nonisolated var animatableData: LevelVector {
        get { return levels }
        set { levels = newValue }
    }

    var body: some View {
        let now: LevelVector = levels
        let list: [Cage] = cages
        let cell: CGFloat = side
        Canvas { (context: inout GraphicsContext, _: CGSize) in
            CageFocusLayer.draw(in: &context, cages: list, levels: now, side: cell)
        }
    }
}
