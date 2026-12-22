import SwiftUI
import SudokuCore

/// Killer cage-sum geometry shared by the Canvas overlay (sums) and the notes grid (which stays below the sum).
enum CageLabelMetrics {
    /// Inset of the dashed cage outline from the cell edges.
    static func dashInset(_ side: CGFloat) -> CGFloat {
        return side * 0.07
    }

    static func fontSize(_ side: CGFloat) -> CGFloat {
        return max(7, side * 0.27)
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

/// Canvas overlay: cell and box lines; killer cages as dashed outlines inside the cells plus cage sums.
/// The cage dashes leave room for each sum so the cell fill shows through.
struct BoardOverlay: View {
    let cages: [Cage]
    let cageOf: [Int]
    /// Side of one cell.
    let side: CGFloat
    var dark: Bool = false

    var body: some View {
        Canvas { context, _ in
            BoardOverlay.drawGrid(in: &context, side: side)
            if !cages.isEmpty && cageOf.count == 81 {
                BoardOverlay.drawCages(in: &context, cages: cages, cageOf: cageOf, side: side, dark: dark)
            }
        }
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

    /// Explain mode supplies a patch colour and fills for its painted sum backgrounds.
    nonisolated static func drawCages(in context: inout GraphicsContext, cages: [Cage], cageOf: [Int], side: CGFloat,
                                      fills: [CellFill] = [], dark: Bool, patch: Color? = nil) {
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
        let lineWidth: CGFloat = min(1.5, max(1, side / 60))
        let dash = StrokeStyle(lineWidth: lineWidth, dash: [3 * lineWidth, 2 * lineWidth])

        let fontSize: CGFloat = CageLabelMetrics.fontSize(side)
        let patchTop: CGFloat = CageLabelMetrics.patchTop(side)
        let patchHeight: CGFloat = CageLabelMetrics.patchHeight(side)
        let sumColor: Color = Theme.cageSum(dark: dark)
        let labels: [(cell: Int, text: GraphicsContext.ResolvedText, origin: CGPoint, patch: Path)] = cages.compactMap { cage in
            guard let cell = CageLabelMetrics.labelCell(cage) else { return nil }
            let origin: CGPoint = CageLabelMetrics.origin(side, cell: cell)
            let cellY: CGFloat = CGFloat(cell / 9) * side
            let x: CGFloat = CGFloat(cell % 9) * side + origin.x
            let y: CGFloat = cellY + origin.y
            let label: Text = Text(verbatim: String(cage.sum))
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(sumColor)
            let resolved: GraphicsContext.ResolvedText = context.resolve(label)
            let measured: CGSize = resolved.measure(in: CGSize(width: side, height: side))
            let patchRect = CGRect(x: x - 1, y: cellY + patchTop, width: measured.width + 2.5,
                                   height: patchHeight)
            let patchPath = Path(roundedRect: patchRect, cornerRadius: min(3, fontSize * 0.2))
            return (cell, resolved, CGPoint(x: x, y: y), patchPath)
        }

        var dashContext = context
        if patch == nil && !labels.isEmpty {
            var sumMask = Path()
            for label in labels {
                sumMask.addPath(label.patch)
            }
            dashContext.clip(to: sumMask, options: .inverse)
        }
        dashContext.stroke(path, with: GraphicsContext.Shading.color(Theme.cageLine(dark: dark)), style: dash)

        for label in labels {
            if let patch {
                context.fill(label.patch, with: GraphicsContext.Shading.color(patch))
                if label.cell < fills.count, let highlight = Theme.fillColor(fills[label.cell]) {
                    context.fill(label.patch, with: GraphicsContext.Shading.color(highlight))
                }
            }
            context.draw(label.text, at: label.origin, anchor: .topLeading)
        }
    }
}
