import SwiftUI

/// The true outline of a set of board cells (a cage, a region), inset from the cell edges: the perimeter of the
/// cells' union, with no line between two neighbouring cells of the set. One segment per cell edge (and two short
/// ones in every concave corner), so an L-shaped cage is drawn as an L, not as its bounding rectangle. Shared by the
/// 讲解 board (`ExplainBoardView.drawOutline`) and the lesson figures (`FigureMarks.drawCage`); same segment rules as
/// `BoardOverlay.drawCages`. Plain geometry: no colours, no theme.
enum CageOutline {
    /// One straight piece of the outline, horizontal or vertical, in board points.
    struct Segment: Equatable {
        let x0: CGFloat
        let y0: CGFloat
        let x1: CGFloat
        let y1: CGFloat

        var isHorizontal: Bool {
            return y0 == y1
        }

        var length: CGFloat {
            return abs(x1 - x0) + abs(y1 - y0)
        }
    }

    /// The outline of `cells` (0...80, others ignored) on a board of cells `side` wide, `inset` inside the cell
    /// edges. Cells in ascending order; per cell: top, bottom, left, right, then the concave corners.
    nonisolated static func segments(cells: [Int], side: CGFloat, inset e: CGFloat) -> [Segment] {
        let members: Set<Int> = Set(cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 })
        var result: [Segment] = []
        for i in members.sorted() {
            let r: Int = i / 9
            let c: Int = i % 9
            let up: Bool = r > 0 && members.contains(i - 9)
            let down: Bool = r < 8 && members.contains(i + 9)
            let left: Bool = c > 0 && members.contains(i - 1)
            let right: Bool = c < 8 && members.contains(i + 1)
            let x0: CGFloat = CGFloat(c) * side
            let y0: CGFloat = CGFloat(r) * side
            let x1: CGFloat = x0 + side
            let y1: CGFloat = y0 + side
            let topStart: CGFloat = left ? x0 : x0 + e
            let topEnd: CGFloat = right ? x1 : x1 - e
            let leftStart: CGFloat = up ? y0 : y0 + e
            let leftEnd: CGFloat = down ? y1 : y1 - e
            if !up {
                add(&result, topStart, y0 + e, topEnd, y0 + e)
            }
            if !down {
                add(&result, topStart, y1 - e, topEnd, y1 - e)
            }
            if !left {
                add(&result, x0 + e, leftStart, x0 + e, leftEnd)
            }
            if !right {
                add(&result, x1 - e, leftStart, x1 - e, leftEnd)
            }
            if up && left && !members.contains(i - 10) {
                add(&result, x0, y0 + e, x0 + e, y0 + e)
                add(&result, x0 + e, y0, x0 + e, y0 + e)
            }
            if up && right && !members.contains(i - 8) {
                add(&result, x1 - e, y0 + e, x1, y0 + e)
                add(&result, x1 - e, y0, x1 - e, y0 + e)
            }
            if down && left && !members.contains(i + 8) {
                add(&result, x0, y1 - e, x0 + e, y1 - e)
                add(&result, x0 + e, y1 - e, x0 + e, y1)
            }
            if down && right && !members.contains(i + 10) {
                add(&result, x1 - e, y1 - e, x1, y1 - e)
                add(&result, x1 - e, y1 - e, x1 - e, y1)
            }
        }
        return result
    }

    /// Pieces shorter than half a point are left out (a concave corner at a tiny inset).
    private nonisolated static func add(_ result: inout [Segment], _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat,
                                        _ y1: CGFloat) {
        if abs(x1 - x0) < 0.5 && abs(y1 - y0) < 0.5 { return }
        result.append(Segment(x0: x0, y0: y0, x1: x1, y1: y1))
    }

    /// The segments as one path (one subpath per segment).
    nonisolated static func path(cells: [Int], side: CGFloat, inset: CGFloat) -> Path {
        var path = Path()
        for s in segments(cells: cells, side: side, inset: inset) {
            path.move(to: CGPoint(x: s.x0, y: s.y0))
            path.addLine(to: CGPoint(x: s.x1, y: s.y1))
        }
        return path
    }
}
