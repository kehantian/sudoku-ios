import SwiftUI
import SudokuCore

/// A lesson board figure (learn-infinite plan v2 §3.2.3, §4.3): draws one `VisionFigureFrame` on a flat `Canvas`,
/// the visionOS counterpart of iOS `BoardAnimationView` + `ExplainBoardView` (neither compiles here). The frame
/// decides what is shown; this view only draws it: the cell fills of the explain roles, the grid, the digits and
/// candidates, then the overlay marks through the copied `FigureMarks.draw` / `drawPlaces`. With an answer tag
/// (`figure.tag`) the board shrinks as on iOS to leave `VisionFigureTiming.tagHeight` above it.
///
/// `figure` nil (a trace figure whose trace is still loading, or a card without a board figure in the shipped
/// groups) draws the empty grid. One accessibility element (`lesson_figure`) labelled `label`; with `labelled` false
/// (S4) the owner gives the element instead: `VisionFigurePlayer` (a button with the key frame as its value) or
/// `VisionPracticeLayer` (hidden under its 81 cell buttons).
struct VisionFigureBoard: View {
    let figure: VisionFigureFrame?
    let side: CGFloat
    let label: String
    var labelled: Bool = true

    var body: some View {
        if labelled {
            drawing
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityIdentifier("lesson_figure")
        } else {
            drawing
        }
    }

    private var drawing: some View {
        Group {
            if let tag = figure?.tag {
                VStack(spacing: 6) {
                    Text(verbatim: tag)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                        .frame(height: VisionFigureTiming.tagHeight)
                    board(side: max(120, side - VisionFigureTiming.tagHeight - 6))
                }
                .frame(width: side, height: side)
            } else {
                board(side: side)
            }
        }
    }

    private func board(side boardSide: CGFloat) -> some View {
        let cell: CGFloat = floor(boardSide / 9 * 2) / 2
        let total: CGFloat = cell * 9
        let drawn: VisionFigureFrame? = figure
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: VisionLearnPalette.cornerRadius, style: .continuous)
                .fill(VisionLearnPalette.board)
            Canvas { context, _ in
                if let shown = drawn {
                    if shown.revealing != nil {
                        VisionFigureBoard.drawScene(in: &context, scene: shown.shownScene, side: cell)
                    } else {
                        VisionFigureBoard.drawScene(in: &context, scene: shown.base, side: cell)
                        if let next = shown.next, shown.opacity > 0 {
                            var layer: GraphicsContext = context
                            layer.opacity = shown.opacity
                            VisionFigureBoard.drawScene(in: &layer, scene: next, side: cell)
                        }
                    }
                }
                VisionFigureBoard.drawGrid(in: &context, side: cell)
                if let shown = drawn, shown.drawsOverlay {
                    FigureMarks.draw(in: &context, marks: shown.marks, progress: shown.progress,
                                     revealFrom: shown.revealFrom, side: cell)
                    FigureMarks.drawPlaces(in: &context, groups: shown.marks.places, scene: shown.last,
                                           progress: shown.progress, revealFrom: shown.revealFrom, side: cell)
                }
            }
            .frame(width: total, height: total)
        }
        .frame(width: total, height: total)
        .clipShape(RoundedRectangle(cornerRadius: VisionLearnPalette.cornerRadius, style: .continuous))
    }

    // MARK: - Drawing

    /// The fills, then the digits and candidates of every cell (iOS `ExplainBoardView.draw` without cages: the
    /// shipped groups have none).
    nonisolated static func drawScene(in context: inout GraphicsContext, scene: ExplainScene, side: CGFloat) {
        guard scene.cells.count >= 81 else { return }
        for i in 0..<81 {
            guard let color = VisionLearnPalette.fill(scene.cells[i].fill) else { continue }
            let rect = CGRect(x: CGFloat(i % 9) * side, y: CGFloat(i / 9) * side, width: side, height: side)
            context.fill(Path(rect), with: GraphicsContext.Shading.color(color))
        }
        for i in 0..<81 {
            drawCell(in: &context, cell: scene.cells[i], index: i, side: side)
        }
    }

    /// Thin lines between cells, thick lines between boxes (the outer edge is the rounded square's).
    nonisolated static func drawGrid(in context: inout GraphicsContext, side: CGFloat) {
        let total: CGFloat = side * 9
        var thin = Path()
        var thick = Path()
        for k in 1..<9 {
            let at: CGFloat = CGFloat(k) * side
            if k % 3 == 0 {
                thick.move(to: CGPoint(x: at, y: 0))
                thick.addLine(to: CGPoint(x: at, y: total))
                thick.move(to: CGPoint(x: 0, y: at))
                thick.addLine(to: CGPoint(x: total, y: at))
            } else {
                thin.move(to: CGPoint(x: at, y: 0))
                thin.addLine(to: CGPoint(x: at, y: total))
                thin.move(to: CGPoint(x: 0, y: at))
                thin.addLine(to: CGPoint(x: total, y: at))
            }
        }
        context.stroke(thin, with: GraphicsContext.Shading.color(VisionLearnPalette.cellLine), lineWidth: 1)
        context.stroke(thick, with: GraphicsContext.Shading.color(VisionLearnPalette.boxLine), lineWidth: 2)
    }

    /// One cell, in iOS `ExplainBoardView.drawCell` order: a digit on the board, else the digit the step places,
    /// else the candidates, else a wrong digit.
    private nonisolated static func drawCell(in context: inout GraphicsContext, cell: ExplainCell, index: Int,
                                             side: CGFloat) {
        let x0: CGFloat = CGFloat(index % 9) * side
        let y0: CGFloat = CGFloat(index / 9) * side
        let dim: Double = cell.dimmed ? VisionLearnPalette.dimOpacity : 1
        let size: CGFloat = side * 0.56
        let center = CGPoint(x: x0 + side / 2, y: y0 + side / 2)
        if cell.value != 0 {
            let weight: Font.Weight = cell.isGiven ? Font.Weight.semibold : Font.Weight.medium
            let color: Color = cell.isGiven ? VisionLearnPalette.given : VisionLearnPalette.entered
            drawText(in: &context, String(cell.value), size: size, weight: weight, color: color.opacity(dim),
                     at: center)
            return
        }
        if cell.placing != 0 {
            drawText(in: &context, String(cell.placing), size: size, weight: Font.Weight.bold,
                     color: VisionLearnPalette.placing, at: center)
            return
        }
        if cell.candidates != 0 {
            drawCandidates(in: &context, cell: cell, x0: x0, y0: y0, side: side, dim: dim)
            return
        }
        if cell.wrongDigit != 0 {
            drawText(in: &context, String(cell.wrongDigit), size: size, weight: Font.Weight.medium,
                     color: VisionLearnPalette.wrongDigit.opacity(dim), at: center)
        }
    }

    /// The candidates of a cell on a 3 × 3 grid: struck ones red with a stroke, kept ones in the accent colour.
    private nonisolated static func drawCandidates(in context: inout GraphicsContext, cell: ExplainCell, x0: CGFloat,
                                                   y0: CGFloat, side: CGFloat, dim: Double) {
        let pitch: CGFloat = side * 0.29
        let fontSize: CGFloat = side * 0.24
        let cx: CGFloat = x0 + side / 2
        let cy: CGFloat = y0 + side / 2
        for d in 1...9 {
            let bit: UInt16 = UInt16(1) << UInt16(d - 1)
            if cell.candidates & bit == 0 { continue }
            let column: CGFloat = CGFloat((d - 1) % 3 - 1)
            let row: CGFloat = CGFloat((d - 1) / 3 - 1)
            let point = CGPoint(x: cx + column * pitch, y: cy + row * pitch)
            if cell.struck & bit != 0 {
                drawText(in: &context, String(d), size: fontSize, weight: Font.Weight.semibold,
                         color: VisionLearnPalette.struck.opacity(dim), at: point)
                let half: CGFloat = fontSize * 0.42
                var stroke = Path()
                stroke.move(to: CGPoint(x: point.x - half, y: point.y + half))
                stroke.addLine(to: CGPoint(x: point.x + half, y: point.y - half))
                context.stroke(stroke, with: GraphicsContext.Shading.color(VisionLearnPalette.struck.opacity(dim)),
                               lineWidth: max(1, fontSize * 0.12))
            } else if cell.kept & bit != 0 {
                drawText(in: &context, String(d), size: fontSize, weight: Font.Weight.bold,
                         color: VisionLearnPalette.kept.opacity(dim), at: point)
            } else {
                drawText(in: &context, String(d), size: fontSize, weight: Font.Weight.medium,
                         color: VisionLearnPalette.note.opacity(dim), at: point)
            }
        }
    }

    private nonisolated static func drawText(in context: inout GraphicsContext, _ text: String, size: CGFloat,
                                             weight: Font.Weight, color: Color, at point: CGPoint) {
        let label: Text = Text(verbatim: text)
            .font(.system(size: max(1, size), weight: weight, design: .rounded))
            .foregroundStyle(color)
        let resolved: GraphicsContext.ResolvedText = context.resolve(label)
        context.draw(resolved, at: point, anchor: UnitPoint.center)
    }
}
