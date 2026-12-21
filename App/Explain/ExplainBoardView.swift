import SwiftUI
import SudokuCore

/// Read-only board of explain mode (PLAN-teach D10, §3.7): one `Canvas` that reuses `BoardOverlay.drawGrid` /
/// `drawCages`, `NotesLayout` and `CageLabelMetrics`, so `BoardView` / `CellView` stay untouched. Same frame,
/// corner radius and border as `BoardView`. One accessibility element (`explain_board`); no cell buttons.
struct ExplainBoardView: View {
    let scene: ExplainScene
    let cages: [Cage]
    /// Cage index per cell (killer), [] for classic.
    let cageOf: [Int]
    let isKiller: Bool
    /// Side of the whole board.
    let boardSide: CGFloat
    var sweeps: [UnitSweep] = []
    var sweepUniform: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.legibilityWeight) private var legibilityWeight

    var body: some View {
        let side: CGFloat = floor(boardSide / 9 * 2) / 2
        let total: CGFloat = side * 9
        let dark: Bool = colorScheme == ColorScheme.dark
        let bold: Bool = legibilityWeight == LegibilityWeight.bold
        let patch: Color = Theme.solidBoardBackground(dark: dark)
        let drawn: ExplainScene = scene
        let cageList: [Cage] = cages
        let owners: [Int] = cageOf
        let killer: Bool = isKiller && !cages.isEmpty && cageOf.count == 81
        let sumFlags: [Bool] = killer ? CageLabelMetrics.labelFlags(cageList) : []
        ZStack(alignment: .topLeading) {
            Theme.boardBackground
            Canvas { context, _ in
                ExplainBoardView.draw(in: &context, scene: drawn, side: side, killer: killer, cages: cageList,
                                      cageOf: owners, sumFlags: sumFlags, dark: dark, patch: patch, bold: bold)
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

    // MARK: - Drawing (nonisolated, like BoardOverlay / MiniBoardView)

    nonisolated static func draw(in context: inout GraphicsContext, scene: ExplainScene, side: CGFloat, killer: Bool,
                                 cages: [Cage], cageOf: [Int], sumFlags: [Bool], dark: Bool, patch: Color,
                                 bold: Bool) {
        if scene.cells.count < 81 { return }
        drawFills(in: &context, scene: scene, side: side)
        BoardOverlay.drawGrid(in: &context, side: side)
        if killer {
            let fills: [CellFill] = scene.cells.map { (cell: ExplainCell) -> CellFill in
                ExplainBoardView.cellFill(cell.fill)
            }
            BoardOverlay.drawCages(in: &context, cages: cages, cageOf: cageOf, side: side, fills: fills, dark: dark,
                                   patch: patch)
            for k in scene.outlined where k >= 0 && k < cages.count {
                drawOutline(in: &context, cells: cages[k].cells, side: side)
            }
            for k in scene.secondaryOutlined where k >= 0 && k < cages.count {
                drawOutline(in: &context, cells: cages[k].cells, side: side, dashed: true)
            }
            drawOutlinedSums(in: &context, cages: cages, outlined: scene.outlined + scene.secondaryOutlined,
                             side: side, fills: fills, dark: dark, patch: patch)
        }
        for i in 0..<81 {
            let hasSum: Bool = i < sumFlags.count && sumFlags[i]
            drawCell(in: &context, cell: scene.cells[i], index: i, side: side, killer: killer, hasSum: hasSum,
                     dark: dark, bold: bold)
        }
    }

    /// Fill colours shared with the cage-sum patches of `BoardOverlay.drawCages`.
    nonisolated static func cellFill(_ fill: ExplainFill) -> CellFill {
        switch fill {
        case .target:
            return CellFill.selected
        case .pattern:
            return CellFill.sameDigit
        case .house:
            return CellFill.peer
        case .wrong, .none:
            return CellFill.none
        }
    }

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

    private nonisolated static func drawFills(in context: inout GraphicsContext, scene: ExplainScene, side: CGFloat) {
        for i in 0..<81 {
            guard let color = fillColor(scene.cells[i].fill) else { continue }
            let rect = CGRect(x: CGFloat(i % 9) * side, y: CGFloat(i / 9) * side, width: side, height: side)
            context.fill(Path(rect), with: GraphicsContext.Shading.color(color))
        }
    }

    /// Solid accent outline of one cage, on the dashed outline's inset (same segment rules as `drawCages`).
    /// `dashed`: 笼间组合's other cage (FINAL §5.3), the same path in the accent colour dashed 4 / 3 (the lesson
    /// figures' cage dash). Also the region outline of the minefield explain board (`MineExplainBoardView`, M7d).
    nonisolated static func drawOutline(in context: inout GraphicsContext, cells: [Int], side: CGFloat,
                                        dashed: Bool = false) {
        let members: Set<Int> = Set(cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 })
        let e: CGFloat = CageLabelMetrics.dashInset(side)
        var path = Path()
        for i in members {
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
                line(&path, topStart, y0 + e, topEnd, y0 + e)
            }
            if !down {
                line(&path, topStart, y1 - e, topEnd, y1 - e)
            }
            if !left {
                line(&path, x0 + e, leftStart, x0 + e, leftEnd)
            }
            if !right {
                line(&path, x1 - e, leftStart, x1 - e, leftEnd)
            }
            if up && left && !members.contains(i - 10) {
                line(&path, x0, y0 + e, x0 + e, y0 + e)
                line(&path, x0 + e, y0, x0 + e, y0 + e)
            }
            if up && right && !members.contains(i - 8) {
                line(&path, x1 - e, y0 + e, x1, y0 + e)
                line(&path, x1 - e, y0, x1 - e, y0 + e)
            }
            if down && left && !members.contains(i + 8) {
                line(&path, x0, y1 - e, x0 + e, y1 - e)
                line(&path, x0 + e, y1 - e, x0 + e, y1)
            }
            if down && right && !members.contains(i + 10) {
                line(&path, x1 - e, y1 - e, x1, y1 - e)
                line(&path, x1 - e, y1 - e, x1 - e, y1)
            }
        }
        if dashed {
            context.stroke(path, with: GraphicsContext.Shading.color(Color.accentColor),
                           style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            return
        }
        context.stroke(path, with: GraphicsContext.Shading.color(Color.accentColor), lineWidth: 2)
    }

    /// Redraws the sum of every outlined cage above its accent outline (teach E4a, PLAN-e4 §6): the opaque patch, the
    /// cell's highlight, then the sum, with `BoardOverlay.drawCages`' geometry. The patch starts 1 pt higher (never
    /// onto the box line at the cell's top edge) and keeps its bottom, so it also hides the 2-pt stroke's upper half;
    /// the outline then breaks around the sum like the dashed outline does. `BoardOverlay` itself is unchanged.
    private nonisolated static func drawOutlinedSums(in context: inout GraphicsContext, cages: [Cage], outlined: [Int],
                                                     side: CGFloat, fills: [CellFill], dark: Bool, patch: Color) {
        let fontSize: CGFloat = CageLabelMetrics.fontSize(side)
        let baseTop: CGFloat = CageLabelMetrics.patchTop(side)
        let patchTop: CGFloat = max(0.8, baseTop - 1)
        let patchHeight: CGFloat = CageLabelMetrics.patchHeight(side) + (baseTop - patchTop)
        let sumColor: Color = Theme.cageSum(dark: dark)
        for k in outlined where k >= 0 && k < cages.count {
            guard let cell = CageLabelMetrics.labelCell(cages[k]) else { continue }
            let origin: CGPoint = CageLabelMetrics.origin(side, cell: cell)
            let cellY: CGFloat = CGFloat(cell / 9) * side
            let x: CGFloat = CGFloat(cell % 9) * side + origin.x
            let y: CGFloat = cellY + origin.y
            let label: Text = Text(verbatim: String(cages[k].sum))
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(sumColor)
            let resolved: GraphicsContext.ResolvedText = context.resolve(label)
            let measured: CGSize = resolved.measure(in: CGSize(width: side, height: side))
            let patchRect = CGRect(x: x - 1, y: cellY + patchTop, width: measured.width + 2.5, height: patchHeight)
            let patchPath = Path(roundedRect: patchRect, cornerRadius: min(3, fontSize * 0.2))
            context.fill(patchPath, with: GraphicsContext.Shading.color(patch))
            if cell < fills.count, let highlight = Theme.fillColor(fills[cell]) {
                context.fill(patchPath, with: GraphicsContext.Shading.color(highlight))
            }
            context.draw(resolved, at: CGPoint(x: x, y: y), anchor: .topLeading)
        }
    }

    private nonisolated static func line(_ path: inout Path, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat,
                                         _ y1: CGFloat) {
        if abs(x1 - x0) < 0.5 && abs(y1 - y0) < 0.5 { return }
        path.move(to: CGPoint(x: x0, y: y0))
        path.addLine(to: CGPoint(x: x1, y: y1))
    }

    private nonisolated static func drawCell(in context: inout GraphicsContext, cell: ExplainCell, index: Int,
                                             side: CGFloat, killer: Bool, hasSum: Bool, dark: Bool, bold: Bool) {
        let x0: CGFloat = CGFloat(index % 9) * side
        let y0: CGFloat = CGFloat(index / 9) * side
        let dim: Double = cell.dimmed ? Theme.explainDimOpacity : 1
        let size: CGFloat = killer ? side * 0.50 : side * 0.56
        let offsetY: CGFloat = killer ? side * 0.06 : 0
        let center = CGPoint(x: x0 + side / 2, y: y0 + side / 2 + offsetY)
        if cell.value != 0 {
            let weight: Font.Weight = bold ? Font.Weight.bold
                : (cell.isGiven ? Font.Weight.semibold : Font.Weight.medium)
            let color: Color = cell.isGiven ? Color.primary : Color.accentColor
            drawText(in: &context, String(cell.value), size: size, weight: weight, color: color.opacity(dim),
                     at: center)
            return
        }
        if cell.placing != 0 {
            drawText(in: &context, String(cell.placing), size: size, weight: Font.Weight.bold,
                     color: Color.accentColor, at: center)
            return
        }
        if cell.candidates != 0 {
            drawCandidates(in: &context, cell: cell, x0: x0, y0: y0, side: side, killer: killer, hasSum: hasSum,
                           dark: dark, bold: bold, dim: dim)
            return
        }
        if cell.wrongDigit != 0 {
            let weight: Font.Weight = bold ? Font.Weight.bold : Font.Weight.medium
            drawText(in: &context, String(cell.wrongDigit), size: size, weight: weight,
                     color: Color.red.opacity(dim), at: center)
        }
    }

    private nonisolated static func drawCandidates(in context: inout GraphicsContext, cell: ExplainCell, x0: CGFloat,
                                                   y0: CGFloat, side: CGFloat, killer: Bool, hasSum: Bool,
                                                   dark: Bool, bold: Bool, dim: Double) {
        let layout: NotesLayout = NotesLayout.make(side: side, isKiller: killer, hasCageSum: hasSum)
        let noteColor: Color = Theme.noteText(dark: dark)
        for d in 1...9 {
            let bit: UInt16 = UInt16(1) << UInt16(d - 1)
            if cell.candidates & bit == 0 { continue }
            let column: CGFloat = CGFloat((d - 1) % 3 - 1)
            let row: CGFloat = CGFloat((d - 1) / 3 - 1)
            let point = CGPoint(x: x0 + layout.centerX + column * layout.pitchX,
                                y: y0 + layout.centerY + row * layout.pitchY)
            if cell.struck & bit != 0 {
                drawText(in: &context, String(d), size: layout.fontSize, weight: Font.Weight.semibold,
                         color: Color.red.opacity(dim), at: point)
                let half: CGFloat = layout.fontSize * 0.42
                var stroke = Path()
                stroke.move(to: CGPoint(x: point.x - half, y: point.y + half))
                stroke.addLine(to: CGPoint(x: point.x + half, y: point.y - half))
                context.stroke(stroke, with: GraphicsContext.Shading.color(Color.red.opacity(dim)),
                               lineWidth: max(1, layout.fontSize * 0.12))
            } else if cell.kept & bit != 0 {
                drawText(in: &context, String(d), size: layout.fontSize, weight: Font.Weight.bold,
                         color: Color.accentColor.opacity(dim), at: point)
            } else {
                let weight: Font.Weight = bold ? Font.Weight.bold : Font.Weight.medium
                drawText(in: &context, String(d), size: layout.fontSize, weight: weight,
                         color: noteColor.opacity(dim), at: point)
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
