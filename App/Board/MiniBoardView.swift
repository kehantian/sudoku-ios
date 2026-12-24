import SwiftUI
import SudokuCore

/// Small read-only board preview (home hero, PLAN-v2 §2.4): opaque background, grid lines and one digit per
/// filled cell. No cage sums, notes, highlights or red. `values` / `givens` empty → just the grid.
/// `muted`: every digit in a faint secondary colour (decorative preview of the home start card).
/// Killer (polish P4, A7): with `cages`, their faint dashed outlines, so a board without givens still reads as killer.
/// Minefield (M6): with 81 `clues`, open cells show their clue, `values` 1 a bead and 2 a ring (plan §5.2).
struct MiniBoardView: View {
    /// 81 values (0 = empty), or empty.
    let values: [UInt8]
    /// 81 flags (given cells use the primary colour, user digits the accent colour), or empty.
    let givens: [Bool]
    /// Side of the whole board.
    let side: CGFloat
    let muted: Bool
    /// Minefield: 81 clues (-1 on closed cells); [] = a sudoku board.
    let clues: [Int8]
    /// Killer: the cells of every cage; [] = no cages.
    let cages: [[Int]]

    @Environment(\.colorScheme) private var colorScheme

    init(values: [UInt8], givens: [Bool], side: CGFloat, muted: Bool = false, clues: [Int8] = [],
         cages: [[Int]] = []) {
        self.values = values
        self.givens = givens
        self.side = side
        self.muted = muted
        self.clues = clues
        self.cages = cages
    }

    private var cornerRadius: CGFloat {
        return max(6, side * 0.06)
    }

    var body: some View {
        let cell: CGFloat = max(1, side / 9)
        let digits: [UInt8] = values
        let flags: [Bool] = givens
        let isMuted: Bool = muted
        let numbers: [Int8] = clues
        let outlines: [[Int]] = cages
        let dark: Bool = colorScheme == ColorScheme.dark
        let ink: Color = MineGlyph.ink(dark: dark)
        let cageLine: Color = Theme.cageLine(dark: dark).opacity(MiniBoardView.cageOpacity)
        ZStack {
            Theme.boardBackground
            Canvas { context, _ in
                BoardOverlay.drawGrid(in: &context, side: cell)
                MiniBoardView.drawCages(in: &context, cages: outlines, cell: cell, color: cageLine)
                if numbers.count == 81 {
                    MiniBoardView.drawMinefield(in: &context, values: digits, clues: numbers, cell: cell,
                                                muted: isMuted, ink: ink)
                } else {
                    MiniBoardView.drawDigits(in: &context, values: digits, givens: flags, cell: cell, muted: isMuted)
                }
            }
            .frame(width: cell * 9, height: cell * 9)
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.boxLine, lineWidth: 1.5)
        }
        .accessibilityHidden(true)
    }

    /// Cage lines are this share of the game board's (`Theme.cageLine`): fainter than any digit.
    static let cageOpacity: Double = 0.6

    /// The outline of every cage, dashed as on the game board but thinner and without sums. Same inset and dash rules
    /// at every size, from the 82 pt preview of a phone to the iPad's hero.
    nonisolated static func drawCages(in context: inout GraphicsContext, cages: [[Int]], cell: CGFloat, color: Color) {
        if cages.isEmpty { return }
        let inset: CGFloat = max(1.2, cell * 0.10)
        let lineWidth: CGFloat = min(1.25, max(0.6, cell / 20))
        var path = Path()
        for cells in cages {
            path.addPath(CageOutline.path(cells: cells, side: cell, inset: inset))
        }
        context.stroke(path, with: GraphicsContext.Shading.color(color),
                       style: StrokeStyle(lineWidth: lineWidth, dash: [3 * lineWidth, 2 * lineWidth]))
    }

    /// Minefield cells: the clue of each open cell (0 in the secondary colour), a bead on a mine mark, a ring on a
    /// safe mark. `muted`: everything faint (the decorative preview). The defaults are this preview's look; the share
    /// card (M8a) passes the game board's digit size, a bead highlight and its own explicit colours.
    nonisolated static func drawMinefield(in context: inout GraphicsContext, values: [UInt8], clues: [Int8],
                                          cell: CGFloat, muted: Bool, ink: Color, digitRatio: CGFloat = 0.56,
                                          digit: Color = Color.primary, zero: Color = Color.secondary,
                                          highlight: Color? = nil) {
        if clues.count < 81 { return }
        let fontSize: CGFloat = max(4, cell * digitRatio)
        let faint: Double = muted ? 0.45 : 1.0
        for i in 0..<81 {
            let center = CGPoint(x: (CGFloat(i % 9) + 0.5) * cell, y: (CGFloat(i / 9) + 0.5) * cell)
            let clue: Int8 = clues[i]
            if clue >= 0 {
                let color: Color = clue == 0 ? zero.opacity(faint) : digit.opacity(faint)
                let label: Text = Text(verbatim: String(clue))
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(color)
                let resolved: GraphicsContext.ResolvedText = context.resolve(label)
                context.draw(resolved, at: center, anchor: UnitPoint.center)
                continue
            }
            let value: UInt8 = i < values.count ? values[i] : 0
            if value == MineRules.mineValue {
                MineGlyph.drawBead(in: &context, center: center, diameter: cell * MineGlyph.beadRatio,
                                   color: ink.opacity(faint), highlight: highlight?.opacity(faint))
            } else if value == MineRules.safeValue {
                MineGlyph.drawRing(in: &context, center: center, diameter: cell * MineGlyph.ringRatio,
                                   lineWidth: max(0.75, cell * MineGlyph.ringLineRatio),
                                   color: Color.secondary.opacity(faint))
            }
        }
    }

    nonisolated static func drawDigits(in context: inout GraphicsContext, values: [UInt8], givens: [Bool],
                                       cell: CGFloat, muted: Bool) {
        if values.count < 81 { return }
        let fontSize: CGFloat = max(4, cell * 0.62)
        for i in 0..<81 {
            let value: UInt8 = values[i]
            if value == 0 { continue }
            let isGiven: Bool = i < givens.count ? givens[i] : true
            let color: Color
            if muted {
                color = Color.primary.opacity(0.45)
            } else {
                color = isGiven ? Color.primary : Color.accentColor
            }
            let label: Text = Text(verbatim: String(value))
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
            let resolved: GraphicsContext.ResolvedText = context.resolve(label)
            let x: CGFloat = (CGFloat(i % 9) + 0.5) * cell
            let y: CGFloat = (CGFloat(i / 9) + 0.5) * cell
            context.draw(resolved, at: CGPoint(x: x, y: y), anchor: UnitPoint.center)
        }
    }
}
