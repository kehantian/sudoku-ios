import SwiftUI

// Minefield unit counts (plan §5.5, D10, K-M6): a bead rail above the board
// (columns) and one on its left (rows), plus the box count dial in the tool pad. Each unit shows N bead slots; marked
// mines fill them. Over N: a neutral "+k" in paper mode, a red "!" while 错误提示 is on. The counts read only the
// player's marks, never the answer.

/// How the units of a rail or of the dial are drawn at one moment (polish P8, B6). One `LevelVector` holds them all, so a
/// canvas moves from one state to the next in one animation, and only the slots whose level changes move.
struct MineUnitLevels {
    /// Fill of each bead slot: 0 = the empty ring, 1 = the bead.
    let slots: [Double]
    /// Marks over N. Between 0 and 1 the over-count label is on its way in or out.
    let over: Double
    /// 讲解: 1 = full strength, 0 = `Theme.explainDimOpacity`.
    let emphasis: Double

    /// How much of the over-count label is there.
    var labelLevel: Double {
        return min(1, over)
    }

    /// The levels of `counts` at rest. `emphasized`: nine flags in unit order; nil = every unit at full strength.
    static func resting(_ counts: [MineUnitCount], emphasized: [Bool]? = nil) -> LevelVector {
        var values: [Double] = []
        for u in 0..<counts.count {
            let count: MineUnitCount = counts[u]
            for k in 0..<max(0, count.n) {
                values.append(k < count.marked ? 1 : 0)
            }
            values.append(Double(count.over))
            var full: Bool = true
            if let flags = emphasized {
                full = u < flags.count && flags[u]
            }
            values.append(full ? 1 : 0)
        }
        return LevelVector(values)
    }

    /// `levels` as laid out by `resting`, for each of `counts`.
    static func read(_ levels: LevelVector, for counts: [MineUnitCount]) -> [MineUnitLevels] {
        var result: [MineUnitLevels] = []
        var at: Int = 0
        for count in counts {
            let n: Int = max(0, count.n)
            result.append(MineUnitLevels(slots: (0..<n).map { (k: Int) -> Double in levels.level(at + k) },
                                         over: max(0, levels.raw(at + n)), emphasis: levels.level(at + n + 1)))
            at += n + 2
        }
        return result
    }

    /// The count whose over-count label is drawn: `count`, or the one it had while that label is still leaving.
    func labelled(_ count: MineUnitCount) -> MineUnitCount {
        if count.over > 0 || over <= 0 {
            return count
        }
        return MineUnitCount(marked: count.n + Int(over.rounded(.up)), n: count.n)
    }
}

/// The two rails of the minefield board slot: the columns above the 9 × 9 board, the rows on its left, and nothing where
/// the board stands. There is one pair for the game board and every card of 讲解 (polish P8), so a bead fills and a
/// unit dims in place when the board behind it is swapped (`ExplainStage`).
struct MineRails: View {
    /// The 27 unit counts in `Board.units` order.
    let counts: [MineUnitCount]
    /// Side of the board alone (`GameMetrics.boardSide`).
    let boardSide: CGFloat
    let thickness: CGFloat
    let highlightErrors: Bool
    let motion: Bool
    /// 讲解: the rows and columns that are premises of the step; nil (the game board) = all.
    var rowEmphasis: [Bool]? = nil
    var columnEmphasis: [Bool]? = nil

    var body: some View {
        let cell: CGFloat = floor(boardSide / 9 * 2) / 2
        ZStack(alignment: .topLeading) {
            MineRail(rows: false, counts: MineRails.slice(counts, 9), cell: cell, thickness: thickness,
                     highlightErrors: highlightErrors, motion: motion, emphasized: columnEmphasis)
                .padding(.leading, thickness)
            MineRail(rows: true, counts: MineRails.slice(counts, 0), cell: cell, thickness: thickness,
                     highlightErrors: highlightErrors, motion: motion, emphasized: rowEmphasis)
                .padding(.top, thickness)
        }
        .frame(width: cell * 9 + thickness, height: cell * 9 + thickness, alignment: .topLeading)
    }

    /// Nine counts starting at `start` (0 rows, 9 columns, 18 boxes); zeros when the list is short.
    static func slice(_ counts: [MineUnitCount], _ start: Int) -> [MineUnitCount] {
        var out: [MineUnitCount] = []
        for k in start..<(start + 9) {
            out.append(k < counts.count ? counts[k] : MineUnitCount(marked: 0, n: 0))
        }
        return out
    }
}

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
    /// `BoardMotion.isOn`: the beads fill and empty; false = every change shows at once.
    let motion: Bool
    /// Explain mode (M7 plan §3.2): nine flags in unit order; a segment whose flag is false is drawn at
    /// `Theme.explainDimOpacity`. nil (the game board) draws every segment as before.
    var emphasized: [Bool]? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let length: CGFloat = cell * 9
        let width: CGFloat = rows ? thickness : length
        let height: CGFloat = rows ? length : thickness
        let levels: LevelVector = MineUnitLevels.resting(counts, emphasized: emphasized)
        ZStack(alignment: .topLeading) {
            MineRailCanvas(levels: levels, counts: counts, cell: cell, thickness: thickness, vertical: rows,
                           errors: highlightErrors, ink: MineGlyph.ink(dark: colorScheme == ColorScheme.dark))
                .frame(width: width, height: height)
                .animation(BoardMotion.keyAnimation(motion), value: levels)
                .accessibilityHidden(true)
            elements
        }
        .frame(width: width, height: height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(rows ? "mine_row_rail" : "mine_col_rail")
    }

    /// `levels`: nil = `list` at rest.
    nonisolated static func drawAll(_ list: [MineUnitCount], in context: inout GraphicsContext, cell: CGFloat,
                                    thickness: CGFloat, vertical: Bool, errors: Bool, ink: Color,
                                    levels: LevelVector? = nil) {
        let units: [MineUnitLevels] = MineUnitLevels.read(levels ?? MineUnitLevels.resting(list), for: list)
        for u in 0..<min(9, list.count) {
            let count: MineUnitCount = list[u]
            let unit: MineUnitLevels = units[u]
            let preferred = MineRailMetrics.beadDiameter(thickness: thickness, length: cell, n: count.n)
            let label = MineCountDrawing.overLabel(unit.labelled(count), in: context, bead: preferred, errors: errors)
            let size = label?.measure(in: CGSize(width: cell, height: cell)) ?? CGSize.zero
            // The beads make room for the label as it comes.
            let alone = MineRailMetrics.segment(length: cell, n: count.n, preferred: preferred, labelLength: 0)
            let beside = MineRailMetrics.segment(length: cell, n: count.n, preferred: preferred,
                                                 labelLength: vertical ? size.height : size.width)
            let bead: CGFloat = between(alone.bead, beside.bead, unit.labelLevel)
            let used: CGFloat = between(alone.used, beside.used, unit.labelLevel)
            let start: CGFloat = CGFloat(u) * cell + (cell - used) / 2 + bead / 2
            let first: CGPoint = vertical ? CGPoint(x: thickness / 2, y: start) : CGPoint(x: start, y: thickness / 2)
            // Explain mode: a unit that is not a premise of the step is faded. A copy of the context, so the other
            // segments keep the full opacity.
            var faded: GraphicsContext = context
            if unit.emphasis < 1 {
                faded.opacity = Theme.explainDimOpacity + (1 - Theme.explainDimOpacity) * unit.emphasis
            }
            MineCountDrawing.draw(count, in: &faded, first: first, vertical: vertical, bead: bead, ink: ink,
                                  ring: MineGlyph.ringColor, label: label, slots: unit.slots,
                                  labelOpacity: unit.labelLevel)
        }
    }

    /// From `a` to `b`; exactly `a` at 0 and exactly `b` at 1, so nothing at rest is off by a rounding.
    private nonisolated static func between(_ a: CGFloat, _ b: CGFloat, _ level: Double) -> CGFloat {
        if level <= 0 { return a }
        if level >= 1 { return b }
        return a + (b - a) * CGFloat(level)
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

/// The rail's canvas at `levels`, which SwiftUI moves to the new counts (as `MeshLayer` does with its weights).
struct MineRailCanvas: View, Animatable {
    var levels: LevelVector
    let counts: [MineUnitCount]
    let cell: CGFloat
    let thickness: CGFloat
    let vertical: Bool
    let errors: Bool
    let ink: Color

    /// Nonisolated for the reason given at `MeshLayer.animatableData`.
    nonisolated var animatableData: LevelVector {
        get { return levels }
        set { levels = newValue }
    }

    var body: some View {
        let now: LevelVector = levels
        let list: [MineUnitCount] = counts
        let side: CGFloat = cell
        let rail: CGFloat = thickness
        let stacked: Bool = vertical
        let wrong: Bool = errors
        let color: Color = ink
        Canvas { (context: inout GraphicsContext, _: CGSize) in
            MineRail.drawAll(list, in: &context, cell: side, thickness: rail, vertical: stacked, errors: wrong,
                             ink: color, levels: now)
        }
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
    /// `BoardMotion.isOn`: the beads fill and empty, in step with the rails'.
    var motion: Bool = false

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
        let levels: LevelVector = MineUnitLevels.resting(counts)
        ZStack(alignment: .topLeading) {
            MineBoxCanvas(levels: levels, counts: counts, box: box, errors: highlightErrors,
                          ink: MineGlyph.ink(dark: colorScheme == ColorScheme.dark), lines: Theme.thinLine,
                          frameLine: Theme.boxLine.opacity(0.5))
                .frame(width: inner, height: inner)
                .animation(BoardMotion.keyAnimation(motion), value: levels)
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

    /// `levels`: nil = `list` at rest.
    nonisolated static func drawAll(_ list: [MineUnitCount], in context: inout GraphicsContext, box: CGFloat,
                                    errors: Bool, ink: Color, lines: Color, frame: Color,
                                    levels: LevelVector? = nil) {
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
        let units: [MineUnitLevels] = MineUnitLevels.read(levels ?? MineUnitLevels.resting(list), for: list)
        for b in 0..<min(9, list.count) {
            let count: MineUnitCount = list[b]
            let unit: MineUnitLevels = units[b]
            let named: MineUnitCount = unit.labelled(count)
            // The beads make room for the label as it comes.
            let room: CGFloat = CGFloat(unit.labelLevel)
            let bead: CGFloat = max(3, min(box * 0.2, box * 0.8 / (CGFloat(max(1, count.n)) * 4 / 3 + 1.6)))
            let step: CGFloat = bead * 4 / 3
            // A compact dial can have 3 pt beads. The 7 pt minimum font needs more than 1.6 beads for "+k".
            let below = named.over > 0 && !errors && box < 32
            let extra: CGFloat = named.over > 0 && !below ? bead * 1.6 * room : 0
            let used: CGFloat = CGFloat(max(1, count.n) - 1) * step + bead + extra
            let x0: CGFloat = CGFloat(b % 3) * box + (box - used) / 2 + bead / 2
            let y0: CGFloat = CGFloat(b / 3) * box + box / 2 - (below ? 5 * room : 0)
            let label = MineCountDrawing.overLabel(named, in: context, bead: bead, errors: errors)
            MineCountDrawing.draw(count, in: &context, first: CGPoint(x: x0, y: y0), vertical: false, bead: bead,
                                  ink: ink, ring: MineGlyph.ringColor, label: label, labelBelow: below,
                                  slots: unit.slots, labelOpacity: unit.labelLevel)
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

/// The dial's canvas at `levels` (`MineRailCanvas`).
struct MineBoxCanvas: View, Animatable {
    var levels: LevelVector
    let counts: [MineUnitCount]
    let box: CGFloat
    let errors: Bool
    let ink: Color
    let lines: Color
    let frameLine: Color

    /// Nonisolated for the reason given at `MeshLayer.animatableData`.
    nonisolated var animatableData: LevelVector {
        get { return levels }
        set { levels = newValue }
    }

    var body: some View {
        let now: LevelVector = levels
        let list: [MineUnitCount] = counts
        let side: CGFloat = box
        let wrong: Bool = errors
        let color: Color = ink
        let grid: Color = lines
        let outline: Color = frameLine
        Canvas { (context: inout GraphicsContext, _: CGSize) in
            MineBoxCounter.drawAll(list, in: &context, box: side, errors: wrong, ink: color, lines: grid,
                                   frame: outline, levels: now)
        }
    }
}
