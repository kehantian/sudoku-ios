import SwiftUI
import SudokuCore

/// Killer cage-sum geometry shared by the Canvas overlay (sums) and the notes grid (which stays below the sum).
enum CageLabelMetrics {
    /// Inset of the dashed cage outline from the cell edges.
    static func dashInset(_ side: CGFloat) -> CGFloat {
        return side * 0.07
    }

    /// Width of the cage dashes.
    static func dashWidth(_ side: CGFloat) -> CGFloat {
        return min(1.5, max(1, side / 60))
    }

    /// Width of the outline of the selected cage (`CageFocusLayer`): wider than the dashes by a quarter of a point on
    /// each side, so that none of them shows beside it.
    static func focusWidth(_ side: CGFloat) -> CGFloat {
        return dashWidth(side) + 0.5
    }

    /// The largest cage sum (polish P9, A13). Only iPad cells are wide enough to reach it.
    static let maxFontSize: CGFloat = 21

    /// Font size of a cage sum in a cell `side` wide: 27 % of the cell (11 to 12 pt on iPhone), at least 7 pt and at most
    /// `maxFontSize`. The patch behind the sum and the notes below it follow this size.
    static func fontSize(_ side: CGFloat) -> CGFloat {
        return min(maxFontSize, max(7, side * 0.27))
    }

    /// Opacity of the sum of a finished cage (polish P9, B9).
    static let finishedOpacity: Double = 0.35

    /// Opacity of a sum that has faded to `level`: 1 at 0, `finishedOpacity` at 1.
    static func sumOpacity(_ level: Double) -> Double {
        return 1 - (1 - finishedOpacity) * level
    }

    /// Digit ink of the sum (SF Rounded semibold), as fractions of the font size below the text's top edge.
    /// Measured on iOS 26 simulator screenshots: tops at 0.27, baselines at 0.98.
    static let inkTopRatio: CGFloat = 0.27
    static let inkBottomRatio: CGFloat = 0.98

    /// Top of the sum's digits: level with the top dash (which the patch hides), and clear of the board border.
    static func inkTop(_ side: CGFloat) -> CGFloat {
        return max(dashInset(side), 2.8)
    }

    /// Top-left of the sum text inside its cell.
    static func origin(_ side: CGFloat) -> CGPoint {
        return CGPoint(x: max(2, side * 0.045), y: inkTop(side) - inkTopRatio * fontSize(side))
    }

    /// Same as `origin(_:)`, but the board's top-left cell moves its sum right, clear of the rounded board corner.
    static func origin(_ side: CGFloat, cell: Int) -> CGPoint {
        let base: CGPoint = origin(side)
        if cell == 0 {
            return CGPoint(x: max(base.x, Theme.boardCornerRadius * 0.8), y: base.y)
        }
        return base
    }

    /// Top edge of the patch behind the sum: above the top dash, below the box lines.
    static func patchTop(_ side: CGFloat) -> CGFloat {
        return max(1, dashInset(side) - 1.25)
    }

    /// Bottom edge of the sum patch (just below the digits' baseline), measured from the cell top.
    static func bottom(_ side: CGFloat) -> CGFloat {
        return origin(side).y + inkBottomRatio * fontSize(side) + 0.6
    }

    /// Height of the patch behind the sum.
    static func patchHeight(_ side: CGFloat) -> CGFloat {
        return max(1, bottom(side) - patchTop(side))
    }

    /// The room the lines of a cage leave for its sum on the game board, in points from the top left corner of the cell
    /// that carries it; `textWidth` is the width of the sum. Dashes and outline end square at its right edge, 1.5 pt
    /// after the text, and at its lower edge, `bottom(_:)`; the thicker lines of the iPad stay 1 pt further below.
    ///
    /// Its upper and left edges are those of the cell, so that none runs close along a line: a clip and a stroke are
    /// antialiased one after the other, and where both end inside the same row of pixels something of the line is left.
    /// The top of `patch` lies only 0.25 pt above the iPad's 2 pt outline, which left a faint line through the sum.
    ///
    /// In the board's top left cell the sum stands further right (`origin(_:cell:)`). There the left line runs on next
    /// to it as long as all of it lies left of the room (iPhone); else it makes way as in every other cell.
    static func room(_ side: CGFloat, cell: Int, textWidth: CGFloat) -> CGRect {
        let textX: CGFloat = origin(side, cell: cell).x
        let lineEnd: CGFloat = dashInset(side) + focusWidth(side) / 2
        let left: CGFloat = lineEnd <= textX - 1 ? textX - 1 : 0
        return CGRect(x: left, y: 0, width: textX + textWidth + 1.5 - left,
                      height: bottom(side) + 2 * (dashWidth(side) - 1))
    }

    /// The cell that carries a cage's sum: its top-most, then left-most cell.
    static func labelCell(_ cage: Cage) -> Int? {
        guard let cell = cage.cells.min(), cell >= 0, cell < 81 else { return nil }
        return cell
    }

    /// Per cell: true when the cell carries a cage sum (81 entries; empty input gives all false).
    static func labelFlags(_ cages: [Cage]) -> [Bool] {
        var flags = [Bool](repeating: false, count: 81)
        for cage in cages {
            if let cell = labelCell(cage) {
                flags[cell] = true
            }
        }
        return flags
    }
}

/// A cage's sum, ready to draw (`BoardOverlay.sumLabel`), in board points.
struct CageSumLabel {
    /// The cell that carries it.
    let cell: Int
    let text: GraphicsContext.ResolvedText
    /// Top-left corner of the text.
    let origin: CGPoint
    /// The background 讲解 paints behind it, and the gap in the dashes of the share card.
    let patch: Path
    /// The gap in the lines of the game board (`CageLabelMetrics.room`).
    let room: CGRect
}

/// Canvas overlay: cell and box lines; killer cages as dashed outlines inside the cells plus cage sums.
/// The cage dashes leave room for each sum so the cell fill shows through.
struct BoardOverlay: View {
    let cages: [Cage]
    let cageOf: [Int]
    /// Side of one cell.
    let side: CGFloat
    var dark: Bool = false
    /// Per cage: finished (`GameModel.finishedCages`), so its sum is faded. [] = none.
    var finished: [Bool] = []
    /// `BoardMotion.isOn`: a sum fades along with the digit that finishes its cage; false = at once.
    var motion: Bool = false

    var body: some View {
        let levels: LevelVector = LevelVector(finished.map { (done: Bool) -> Double in done ? 1 : 0 })
        BoardOverlayCanvas(finished: levels, cages: cages, cageOf: cageOf, side: side, dark: dark)
            .animation(BoardMotion.digitAnimation(motion), value: levels)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// `thin` / `thick`: the line colours. The defaults follow the environment's appearance; the share card passes
    /// explicit colours (`ShareCardView`), because its image must not depend on the environment it is rendered in.
    nonisolated static func drawGrid(in context: inout GraphicsContext, side: CGFloat, thin thinColor: Color = Theme.thinLine,
                                     thick thickColor: Color = Theme.boxLine) {
        let total: CGFloat = side * 9
        var thin = Path()
        var thick = Path()
        for k in 1..<9 {
            let p: CGFloat = CGFloat(k) * side
            if k % 3 == 0 {
                thick.move(to: CGPoint(x: p, y: 0))
                thick.addLine(to: CGPoint(x: p, y: total))
                thick.move(to: CGPoint(x: 0, y: p))
                thick.addLine(to: CGPoint(x: total, y: p))
            } else {
                thin.move(to: CGPoint(x: p, y: 0))
                thin.addLine(to: CGPoint(x: p, y: total))
                thin.move(to: CGPoint(x: 0, y: p))
                thin.addLine(to: CGPoint(x: total, y: p))
            }
        }
        context.stroke(thin, with: GraphicsContext.Shading.color(thinColor), lineWidth: 0.5)
        context.stroke(thick, with: GraphicsContext.Shading.color(thickColor), lineWidth: 1.5)
    }

    private nonisolated static func segment(_ path: inout Path, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
        if abs(x1 - x0) < 0.5 && abs(y1 - y0) < 0.5 { return }
        path.move(to: CGPoint(x: x0, y: y0))
        path.addLine(to: CGPoint(x: x1, y: y1))
    }

    /// The sum of `cage` as it is drawn on a board of cells `side` wide; nil for a cage without cells. `color` has no
    /// effect on its place, its patch or its room.
    nonisolated static func sumLabel(_ cage: Cage, in context: GraphicsContext, side: CGFloat,
                                     color: Color = Color.primary) -> CageSumLabel? {
        guard let cell = CageLabelMetrics.labelCell(cage) else { return nil }
        let fontSize: CGFloat = CageLabelMetrics.fontSize(side)
        let origin: CGPoint = CageLabelMetrics.origin(side, cell: cell)
        let cellY: CGFloat = CGFloat(cell / 9) * side
        let x: CGFloat = CGFloat(cell % 9) * side + origin.x
        let y: CGFloat = cellY + origin.y
        let label: Text = Text(verbatim: String(cage.sum))
            .font(.system(size: fontSize, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
        let resolved: GraphicsContext.ResolvedText = context.resolve(label)
        let measured: CGSize = resolved.measure(in: CGSize(width: side, height: side))
        let patchRect = CGRect(x: x - 1, y: cellY + CageLabelMetrics.patchTop(side), width: measured.width + 2.5,
                               height: CageLabelMetrics.patchHeight(side))
        let room: CGRect = CageLabelMetrics.room(side, cell: cell, textWidth: measured.width)
            .offsetBy(dx: CGFloat(cell % 9) * side, dy: cellY)
        return CageSumLabel(cell: cell, text: resolved, origin: CGPoint(x: x, y: y),
                            patch: Path(roundedRect: patchRect, cornerRadius: min(3, fontSize * 0.2)), room: room)
    }

    /// Explain mode supplies a patch colour and fills for its painted sum backgrounds. `finished`: per cage, how far its
    /// sum has faded (0...1); without it, as on the share card and in 讲解, every sum has its full strength. `rooms`: the
    /// dashes leave each sum its `room` instead of its `patch`, exactly as the outline above them does (game board).
    nonisolated static func drawCages(in context: inout GraphicsContext, cages: [Cage], cageOf: [Int], side: CGFloat,
                                      fills: [CellFill] = [], dark: Bool, patch: Color? = nil,
                                      finished: LevelVector = LevelVector(), rooms: Bool = false) {
        let e: CGFloat = CageLabelMetrics.dashInset(side)

        var path = Path()
        for i in 0..<81 {
            let r: Int = i / 9
            let c: Int = i % 9
            let k: Int = cageOf[i]
            let up: Bool = r > 0 && cageOf[i - 9] == k
            let down: Bool = r < 8 && cageOf[i + 9] == k
            let left: Bool = c > 0 && cageOf[i - 1] == k
            let right: Bool = c < 8 && cageOf[i + 1] == k
            let x0: CGFloat = CGFloat(c) * side
            let y0: CGFloat = CGFloat(r) * side
            let x1: CGFloat = x0 + side
            let y1: CGFloat = y0 + side

            let topStart: CGFloat = left ? x0 : x0 + e
            let topEnd: CGFloat = right ? x1 : x1 - e
            let leftStart: CGFloat = up ? y0 : y0 + e
            let leftEnd: CGFloat = down ? y1 : y1 - e

            if !up {
                segment(&path, topStart, y0 + e, topEnd, y0 + e)
            }
            if !down {
                segment(&path, topStart, y1 - e, topEnd, y1 - e)
            }
            if !left {
                segment(&path, x0 + e, leftStart, x0 + e, leftEnd)
            }
            if !right {
                segment(&path, x1 - e, leftStart, x1 - e, leftEnd)
            }

            // Concave corners: both orthogonal neighbours are cage mates, the diagonal one is not.
            if up && left && cageOf[i - 10] != k {
                segment(&path, x0, y0 + e, x0 + e, y0 + e)
                segment(&path, x0 + e, y0, x0 + e, y0 + e)
            }
            if up && right && cageOf[i - 8] != k {
                segment(&path, x1 - e, y0 + e, x1, y0 + e)
                segment(&path, x1 - e, y0, x1 - e, y0 + e)
            }
            if down && left && cageOf[i + 8] != k {
                segment(&path, x0, y1 - e, x0 + e, y1 - e)
                segment(&path, x0 + e, y1 - e, x0 + e, y1)
            }
            if down && right && cageOf[i + 10] != k {
                segment(&path, x1 - e, y1 - e, x1, y1 - e)
                segment(&path, x1 - e, y1 - e, x1 - e, y1)
            }
        }
        let lineWidth: CGFloat = CageLabelMetrics.dashWidth(side)
        let dash = StrokeStyle(lineWidth: lineWidth, dash: [3 * lineWidth, 2 * lineWidth])

        let sumColor: Color = Theme.cageSum(dark: dark)
        var labels: [(sum: CageSumLabel, opacity: Double)] = []
        for k in cages.indices {
            guard let sum = sumLabel(cages[k], in: context, side: side, color: sumColor) else { continue }
            labels.append((sum: sum, opacity: CageLabelMetrics.sumOpacity(finished.level(k))))
        }

        var dashContext = context
        if patch == nil && !labels.isEmpty {
            var sumMask = Path()
            for label in labels {
                if rooms {
                    sumMask.addRect(label.sum.room)
                } else {
                    sumMask.addPath(label.sum.patch)
                }
            }
            dashContext.clip(to: sumMask, options: .inverse)
        }
        dashContext.stroke(path, with: GraphicsContext.Shading.color(Theme.cageLine(dark: dark)), style: dash)

        for (sum, opacity) in labels {
            if let patch {
                context.fill(sum.patch, with: GraphicsContext.Shading.color(patch))
                if sum.cell < fills.count, let highlight = Theme.fillColor(fills[sum.cell]) {
                    context.fill(sum.patch, with: GraphicsContext.Shading.color(highlight))
                }
            }
            // A copy of the context, so only this sum is faded.
            var sumContext: GraphicsContext = context
            if opacity < 1 {
                sumContext.opacity *= opacity
            }
            sumContext.draw(sum.text, at: sum.origin, anchor: .topLeading)
        }
    }
}

/// The overlay's canvas with its sums faded to `finished`, which SwiftUI moves when a cage is finished or opened again
/// (as `MineRailCanvas` does with its beads).
struct BoardOverlayCanvas: View, Animatable {
    var finished: LevelVector
    let cages: [Cage]
    let cageOf: [Int]
    let side: CGFloat
    let dark: Bool

    /// Nonisolated for the reason given at `MeshLayer.animatableData`.
    nonisolated var animatableData: LevelVector {
        get { return finished }
        set { finished = newValue }
    }

    var body: some View {
        let now: LevelVector = finished
        let list: [Cage] = cages
        let owners: [Int] = cageOf
        let cell: CGFloat = side
        let isDark: Bool = dark
        Canvas { (context: inout GraphicsContext, _: CGSize) in
            BoardOverlay.drawGrid(in: &context, side: cell)
            if !list.isEmpty && owners.count == 81 {
                BoardOverlay.drawCages(in: &context, cages: list, cageOf: owners, side: cell, dark: isDark,
                                       finished: now, rooms: true)
            }
        }
    }
}
