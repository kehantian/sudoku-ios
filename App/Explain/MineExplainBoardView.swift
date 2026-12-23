import SwiftUI
import SudokuCore

/// Read-only board of the minefield explain mode (minefield M7d, plan §2.2, §3.2): one `Canvas` drawing a
/// `MineExplainScene`. Same frame, corner radius and border as `MineBoardView`, so the board does not move when the
/// mode opens. One accessibility element (`explain_board`); no cell buttons.
///
/// What a cell shows (the trace board before the card's step):
/// - a clue digit, or a mark of the player's board (ink bead / ring; accent when a hint wrote it, as on the game
///   board);
/// - a mark the explanation concluded that is not on the player's board: a light accent bead or ring
///   (`MineExplainOrigin.hint`);
/// - a safe cell of a routine 「其余安全」 step (KT decision 1 = option B): a lighter, thinner hollow ring
///   (`MineExplainOrigin.routine`);
/// - this step's conclusion: the target fill and a translucent accent bead or ring;
/// - the player's wrong mark: red with a slash;
/// - cells the step does not use are dimmed (`Theme.explainDimOpacity`); `scene.outline` gets the dashed outline.
struct MineExplainBoardView: View {
    let scene: MineExplainScene
    /// 81 flags: the cell's mark was written by a hint (drawn in the accent colour like `MineCellView`); [] = none.
    var hinted: [Bool] = []
    /// Side of the board alone (`GameMetrics.boardSide`).
    let boardSide: CGFloat
    var sweeps: [UnitSweep] = []
    var sweepUniform: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.legibilityWeight) private var legibilityWeight

    /// Opacity of the marks the explanation concluded and of the conclusion previews.
    nonisolated static let lightOpacity: Double = 0.55
    /// Opacity of the routine steps' rings.
    nonisolated static let routineOpacity: Double = 0.40
    /// Dimming of those light marks in an unrelated cell: gentler than `Theme.explainDimOpacity`, which would make
    /// them invisible on top of their own opacity.
    nonisolated static let lightDimFactor: Double = 0.6

    var body: some View {
        let side: CGFloat = floor(boardSide / 9 * 2) / 2
        let total: CGFloat = side * 9
        let dark: Bool = colorScheme == ColorScheme.dark
        let bold: Bool = legibilityWeight == LegibilityWeight.bold
        let drawn: MineExplainScene = scene
        let flags: [Bool] = hinted
        ZStack(alignment: .topLeading) {
            Theme.boardBackground
            Canvas { (context: inout GraphicsContext, _: CGSize) in
                MineExplainBoardView.draw(in: &context, scene: drawn, hinted: flags, side: side, dark: dark,
                                          bold: bold)
            }
            .frame(width: total, height: total)
            if !sweeps.isEmpty {
                UnitSweepLayer(sweeps: sweeps, uniform: sweepUniform)
                    .frame(width: total, height: total)
            }
        }
        .frame(width: total, height: total)
        .clipShape(RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous)
                .strokeBorder(Theme.boxLine, lineWidth: 2)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.explainBoardLabel(scene.spoken))
        .accessibilityIdentifier("explain_board")
    }

    // MARK: - Drawing (nonisolated, like ExplainBoardView)

    nonisolated static func draw(in context: inout GraphicsContext, scene: MineExplainScene, hinted: [Bool],
                                 side: CGFloat, dark: Bool, bold: Bool) {
        if scene.cells.count < 81 { return }
        for i in 0..<81 {
            guard let color = fillColor(scene.cells[i].fill) else { continue }
            let rect = CGRect(x: CGFloat(i % 9) * side, y: CGFloat(i / 9) * side, width: side, height: side)
            context.fill(Path(rect), with: GraphicsContext.Shading.color(color))
        }
        BoardOverlay.drawGrid(in: &context, side: side)
        if !scene.outline.isEmpty {
            ExplainBoardView.drawOutline(in: &context, cells: scene.outline, side: side, dashed: true)
        }
        for i in 0..<81 {
            let isHinted: Bool = i < hinted.count && hinted[i]
            drawCell(in: &context, cell: scene.cells[i], index: i, hinted: isHinted, side: side, dark: dark,
                     bold: bold)
        }
    }

    /// The four fills of the sudoku explain board (`ExplainBoardView`).
    private nonisolated static func fillColor(_ fill: ExplainFill) -> Color? {
        switch fill {
        case .wrong:
            return Theme.explainWrongFill
        case .target:
            return Theme.selectedFill
        case .pattern:
            return Theme.sameDigitFill
        case .house:
            return Theme.peerFill
        case .none:
            return nil
        }
    }

    private nonisolated static func drawCell(in context: inout GraphicsContext, cell: MineExplainCell, index: Int,
                                             hinted: Bool, side: CGFloat, dark: Bool, bold: Bool) {
        let center = CGPoint(x: CGFloat(index % 9) * side + side / 2, y: CGFloat(index / 9) * side + side / 2)
        let dim: Double = cell.dimmed ? Theme.explainDimOpacity : 1
        let lightDim: Double = cell.dimmed ? lightDimFactor : 1
        let beadSize: CGFloat = side * MineGlyph.beadRatio
        let ringSize: CGFloat = side * MineGlyph.ringRatio
        let ringLine: CGFloat = max(1, side * MineGlyph.ringLineRatio)
        switch cell.kind {
        case .clue(let n):
            let color: Color = n == 0 ? Color.secondary : Color.primary
            let label: Text = Text(verbatim: String(n))
                .font(.system(size: max(1, side * MineGlyph.digitRatio), weight: bold ? .bold : .semibold,
                              design: .rounded))
                .foregroundStyle(color.opacity(dim))
            context.draw(context.resolve(label), at: center, anchor: UnitPoint.center)
        case .mine:
            switch cell.origin {
            case .board:
                let color: Color = hinted ? Color.accentColor : MineGlyph.ink(dark: dark)
                MineGlyph.drawBead(in: &context, center: center, diameter: beadSize, color: color.opacity(dim),
                                   highlight: MineGlyph.highlight(dark: dark).opacity(dim))
            case .hint, .routine:
                MineGlyph.drawBead(in: &context, center: center, diameter: beadSize,
                                   color: Color.accentColor.opacity(lightOpacity * lightDim), highlight: nil)
            }
        case .safe:
            switch cell.origin {
            case .board:
                let color: Color = hinted ? Color.accentColor : MineGlyph.ringColor
                MineGlyph.drawRing(in: &context, center: center, diameter: ringSize, lineWidth: ringLine,
                                   color: color.opacity(dim))
            case .hint:
                MineGlyph.drawRing(in: &context, center: center, diameter: ringSize, lineWidth: ringLine,
                                   color: Color.accentColor.opacity(lightOpacity * lightDim))
            case .routine:
                MineGlyph.drawRing(in: &context, center: center, diameter: ringSize,
                                   lineWidth: max(1, ringLine * 0.75),
                                   color: Color.accentColor.opacity(routineOpacity * lightDim))
            }
        case .unknown:
            if cell.preview != MineMark.unknown {
                // This step's conclusion: never dimmed (a conclusion cell is always part of the step).
                drawMark(in: &context, mark: cell.preview, center: center, beadSize: beadSize, ringSize: ringSize,
                         ringLine: ringLine, color: Color.accentColor.opacity(lightOpacity))
            } else if cell.wrongMark != MineMark.unknown {
                let red: Color = Color.red.opacity(dim)
                drawMark(in: &context, mark: cell.wrongMark, center: center, beadSize: beadSize, ringSize: ringSize,
                         ringLine: ringLine, color: red)
                // The colour-independent error signal of `MineCellView`: a 2-pt slash across the cell.
                let inset: CGFloat = side * 0.18
                let x0: CGFloat = center.x - side / 2
                let y0: CGFloat = center.y - side / 2
                var slash = Path()
                slash.move(to: CGPoint(x: x0 + side - inset, y: y0 + inset))
                slash.addLine(to: CGPoint(x: x0 + inset, y: y0 + side - inset))
                context.stroke(slash, with: GraphicsContext.Shading.color(red),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
    }

    private nonisolated static func drawMark(in context: inout GraphicsContext, mark: MineMark, center: CGPoint,
                                             beadSize: CGFloat, ringSize: CGFloat, ringLine: CGFloat,
                                             color: Color) {
        switch mark {
        case .mine:
            MineGlyph.drawBead(in: &context, center: center, diameter: beadSize, color: color, highlight: nil)
        case .safe:
            MineGlyph.drawRing(in: &context, center: center, diameter: ringSize, lineWidth: ringLine, color: color)
        case .unknown:
            break
        }
    }
}

/// The board block of the minefield explain mode: `MineBoardBlock`'s layout and outer frame (`cell * 9 + rails`) with
/// the read-only explain board. The rails show the counts of the scene's trace board (never the player's wrong
/// marks, so they agree with the sentence) and dim the rows and columns that are not premises of the step.
struct MineExplainBoardBlock: View {
    let scene: MineExplainScene
    /// Mines per unit (`MinefieldBoard.n`).
    let n: Int
    var hinted: [Bool] = []
    let boardSide: CGFloat
    let rails: CGFloat
    var sweeps: [UnitSweep] = []
    var sweepUniform: Bool = false
    /// On an `ExplainStage`: the opacity of the 9 × 9 board while it fades in.
    var gridOpacity: Double = 1
    /// On an `ExplainStage`: false in a layer on its way out (`stageRail`).
    var showsRails: Bool = true

    var body: some View {
        let cell: CGFloat = floor(boardSide / 9 * 2) / 2
        let perUnit: Int = n
        let counts: [MineUnitCount] = scene.unitCounts.map { (marked: Int) -> MineUnitCount in
            MineUnitCount(marked: marked, n: perUnit)
        }
        let rowCounts: [MineUnitCount] = MineBoardBlock.slice(counts, 0)
        let columnCounts: [MineUnitCount] = MineBoardBlock.slice(counts, 9)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: rails, height: rails)
                MineRail(rows: false, counts: columnCounts, cell: cell, thickness: rails, highlightErrors: false,
                         motion: false, emphasized: scene.columnEmphasis)
                    .stageRail(shown: showsRails)
            }
            HStack(alignment: .top, spacing: 0) {
                MineRail(rows: true, counts: rowCounts, cell: cell, thickness: rails, highlightErrors: false,
                         motion: false, emphasized: scene.rowEmphasis)
                    .stageRail(shown: showsRails)
                MineExplainBoardView(scene: scene, hinted: hinted, boardSide: boardSide, sweeps: sweeps,
                                     sweepUniform: sweepUniform)
                    .opacity(gridOpacity)
            }
        }
        .frame(width: cell * 9 + rails, height: cell * 9 + rails, alignment: .topLeading)
    }
}
