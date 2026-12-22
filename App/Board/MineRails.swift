import SwiftUI

// Minefield unit counts (plan §5.5, D10, K-M6): a bead rail above the board
// (columns) and one on its left (rows), plus the box count dial in the tool pad. Each unit shows N bead slots; marked
// mines fill them. Over N: a neutral "+k" in paper mode, a red "!" while 错误提示 is on. The counts read only the
// player's marks, never the answer.

/// A rail of the nine rows (left of the board, `vertical`) or the nine columns (above it). Drawn in one Canvas; each
/// unit is also an accessibility element (`mine_row_<r>` / `mine_col_<c>`) inside the rail's container
/// (`mine_row_rail` / `mine_col_rail`).
struct MineRail: View {
    /// true: the row rail (segments stacked downwards); false: the column rail.
    let rows: Bool
    /// Nine counts in unit order.
    let counts: [MineUnitCount]
    /// Side of one board cell (the segment length).
    let cell: CGFloat
    let thickness: CGFloat
    let highlightErrors: Bool
    let motion: Bool
    /// Explain mode (M7 plan §3.2): nine flags in unit order; a segment whose flag is false is drawn at
    /// `Theme.explainDimOpacity`. nil (the game board) draws every segment as before.
    var emphasized: [Bool]? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let length: CGFloat = cell * 9
        let width: CGFloat = rows ? thickness : length
        let height: CGFloat = rows ? length : thickness
        let list: [MineUnitCount] = counts
        let side: CGFloat = cell
        let rail: CGFloat = thickness
        let vertical: Bool = rows
        let errors: Bool = highlightErrors
        let ink: Color = MineGlyph.ink(dark: colorScheme == ColorScheme.dark)
        let kept: [Bool]? = emphasized
        ZStack(alignment: .topLeading) {
            Canvas { (context: inout GraphicsContext, _: CGSize) in
                MineRail.drawAll(list, in: &context, cell: side, thickness: rail, vertical: vertical, errors: errors,
                                 ink: ink, emphasized: kept)
            }
            .frame(width: width, height: height)
            .id(list)
            .transition(motion ? AnyTransition.opacity : AnyTransition.identity)
            .accessibilityHidden(true)
            elements
        }
        .animation(BoardMotion.fillAnimation(motion), value: list)
        .frame(width: width, height: height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(rows ? "mine_row_rail" : "mine_col_rail")
    }

    nonisolated static func drawAll(_ list: [MineUnitCount], in context: inout GraphicsContext, cell: CGFloat,
                                    thickness: CGFloat, vertical: Bool, errors: Bool, ink: Color,
                                    emphasized: [Bool]? = nil) {
        for u in 0..<min(9, list.count) {
            let count: MineUnitCount = list[u]
            let preferred = MineRailMetrics.beadDiameter(thickness: thickness, length: cell, n: count.n)
            let label = MineCountDrawing.overLabel(count, in: context, bead: preferred, errors: errors)
            let size = label?.measure(in: CGSize(width: cell, height: cell)) ?? CGSize.zero
            let (bead, used) = MineRailMetrics.segment(length: cell, n: count.n, preferred: preferred,
                                                       labelLength: vertical ? size.height : size.width)
            let start: CGFloat = CGFloat(u) * cell + (cell - used) / 2 + bead / 2
            let first: CGPoint = vertical ? CGPoint(x: thickness / 2, y: start) : CGPoint(x: start, y: thickness / 2)
            var dimmed: Bool = false
            if let flags = emphasized {
                dimmed = !(u < flags.count && flags[u])
            }
            if dimmed {
                // Explain mode: a unit that is not a premise of the step. A copy of the context, so the other
                // segments keep the full opacity.
                var faded: GraphicsContext = context
                faded.opacity = Theme.explainDimOpacity
                MineCountDrawing.draw(count, in: &faded, first: first, vertical: vertical, bead: bead, ink: ink,
                                      ring: MineGlyph.ringColor, label: label)
            } else {
                MineCountDrawing.draw(count, in: &context, first: first, vertical: vertical, bead: bead, ink: ink,
                                      ring: MineGlyph.ringColor, label: label)
            }
        }
    }

    @ViewBuilder
    private var elements: some View {
        if rows {
            VStack(spacing: 0) {
                ForEach(0..<9, id: \.self) { (u: Int) in
                    element(u)
                        .frame(width: thickness, height: cell)
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(0..<9, id: \.self) { (u: Int) in
                    element(u)
                        .frame(width: cell, height: thickness)
                }
            }
        }
    }

    private func element(_ u: Int) -> some View {
        let count: MineUnitCount = u < counts.count ? counts[u] : MineUnitCount(marked: 0, n: 0)
        let over: Bool = count.over > 0 && highlightErrors
        let label: String = rows ? S.mineRowLabel(u + 1, marked: count.marked, n: count.n, over: over)
            : S.mineColumnLabel(u + 1, marked: count.marked, n: count.n, over: over)
        return MineRailMetrics.probeFill
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier(rows ? "mine_row_\(u + 1)" : "mine_col_\(u + 1)")
    }
}

/// The box count dial (plan §5.5): a 3×3 glass square whose cells stand for the nine boxes in board order, each with
/// N bead slots and the same over-count rule as the rails. Not interactive. `mine_box_counter`; boxes `mine_box_<b>`.
struct MineBoxCounter: View {
    /// Nine counts in box order.
    let counts: [MineUnitCount]
    let side: CGFloat
    /// Height of the glass when it is taller than the grid (the iPhone pad: as high as the tall tool keys); the 3×3
    /// grid stays `side` wide and sits in the centre. nil = a square.
    var height: CGFloat? = nil
    let cornerRadius: CGFloat
    let highlightErrors: Bool

    @Environment(\.colorScheme) private var colorScheme

    /// Width of the grid's outer line.
    nonisolated static var frameLineWidth: CGFloat {
        return 1
    }

    /// Padding between the glass edge and the 3×3 grid of a dial `side` wide.
    nonisolated static func gridInset(_ side: CGFloat) -> CGFloat {
        return max(6, side * 0.07)
    }

    /// Side of the 3×3 grid (the canvas `drawAll` draws into) of a dial `side` wide.
    nonisolated static func gridSide(_ side: CGFloat) -> CGFloat {
        return max(1, side - 2 * gridInset(side))
    }

    var body: some View {
        let inset: CGFloat = MineBoxCounter.gridInset(side)
        let inner: CGFloat = MineBoxCounter.gridSide(side)
        let box: CGFloat = inner / 3
        let list: [MineUnitCount] = counts
        let errors: Bool = highlightErrors
        let ink: Color = MineGlyph.ink(dark: colorScheme == ColorScheme.dark)
        let lines: Color = Theme.thinLine
        let frameLine: Color = Theme.boxLine.opacity(0.5)
        ZStack(alignment: .topLeading) {
            Canvas { (context: inout GraphicsContext, _: CGSize) in
                MineBoxCounter.drawAll(list, in: &context, box: box, errors: errors, ink: ink, lines: lines,
                                       frame: frameLine)
            }
            .frame(width: inner, height: inner)
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { (r: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { (c: Int) in
                            element(r * 3 + c)
                                .frame(width: box, height: box)
                        }
                    }
                }
            }
        }
        .frame(width: inner, height: inner)
        .padding(inset)
        .frame(width: side, height: max(side, height ?? side))
        .glassSurface(cornerRadius: cornerRadius)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(S.mineBoxCounter)
        .accessibilityIdentifier("mine_box_counter")
    }

    nonisolated static func drawAll(_ list: [MineUnitCount], in context: inout GraphicsContext, box: CGFloat,
                                    errors: Bool, ink: Color, lines: Color, frame: Color) {
        var grid = Path()
        for k in 1..<3 {
            let p: CGFloat = CGFloat(k) * box
            grid.move(to: CGPoint(x: p, y: 0))
            grid.addLine(to: CGPoint(x: p, y: box * 3))
            grid.move(to: CGPoint(x: 0, y: p))
            grid.addLine(to: CGPoint(x: box * 3, y: p))
        }
        context.stroke(grid, with: GraphicsContext.Shading.color(lines), lineWidth: 1)
        // Half the line width inside the canvas, so the whole 1-pt line is drawn on all four sides (on the canvas
        // edge its outer half was clipped, and the right and bottom sides could vanish; polish P2, A4).
        let frameWidth: CGFloat = MineBoxCounter.frameLineWidth
        let frameRect: CGRect = CGRect(x: 0, y: 0, width: box * 3, height: box * 3)
            .insetBy(dx: frameWidth / 2, dy: frameWidth / 2)
        let outline = Path(roundedRect: frameRect, cornerRadius: 4)
        context.stroke(outline, with: GraphicsContext.Shading.color(frame), lineWidth: frameWidth)
        for b in 0..<min(9, list.count) {
            let count: MineUnitCount = list[b]
            let bead: CGFloat = max(3, min(box * 0.2, box * 0.8 / (CGFloat(max(1, count.n)) * 4 / 3 + 1.6)))
            let step: CGFloat = bead * 4 / 3
            // A compact dial can have 3 pt beads. The 7 pt minimum font needs more than 1.6 beads for "+k".
            let below = count.over > 0 && !errors && box < 32
            let extra: CGFloat = count.over > 0 && !below ? bead * 1.6 : 0
            let used: CGFloat = CGFloat(max(1, count.n) - 1) * step + bead + extra
            let x0: CGFloat = CGFloat(b % 3) * box + (box - used) / 2 + bead / 2
            let y0: CGFloat = CGFloat(b / 3) * box + box / 2 - (below ? 5 : 0)
            let label = MineCountDrawing.overLabel(count, in: context, bead: bead, errors: errors)
            MineCountDrawing.draw(count, in: &context, first: CGPoint(x: x0, y: y0), vertical: false, bead: bead,
                                  ink: ink, ring: MineGlyph.ringColor, label: label, labelBelow: below)
        }
    }

    private func element(_ b: Int) -> some View {
        let count: MineUnitCount = b < counts.count ? counts[b] : MineUnitCount(marked: 0, n: 0)
        let over: Bool = count.over > 0 && highlightErrors
        return MineRailMetrics.probeFill
            .accessibilityElement()
            .accessibilityLabel(S.mineBoxLabel(b + 1, marked: count.marked, n: count.n, over: over))
            .accessibilityIdentifier("mine_box_\(b + 1)")
    }
}
