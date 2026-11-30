import SwiftUI
import SudokuCore

/// Canvas overlay: cell and box lines; killer cages as dashed outlines inside the cells plus cage sums.
struct BoardOverlay: View {
    let cages: [Cage]
    let cageOf: [Int]
    /// Side of one cell.
    let side: CGFloat

    var body: some View {
        Canvas { context, _ in
            BoardOverlay.drawGrid(in: &context, side: side)
            if !cages.isEmpty && cageOf.count == 81 {
                BoardOverlay.drawCages(in: &context, cages: cages, cageOf: cageOf, side: side)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    nonisolated static func drawGrid(in context: inout GraphicsContext, side: CGFloat) {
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
        context.stroke(thin, with: GraphicsContext.Shading.color(Theme.thinLine), lineWidth: 0.5)
        context.stroke(thick, with: GraphicsContext.Shading.color(Theme.boxLine), lineWidth: 1.5)
    }

    private nonisolated static func segment(_ path: inout Path, _ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
        if abs(x1 - x0) < 0.5 && abs(y1 - y0) < 0.5 { return }
        path.move(to: CGPoint(x: x0, y: y0))
        path.addLine(to: CGPoint(x: x1, y: y1))
    }

    nonisolated static func drawCages(in context: inout GraphicsContext, cages: [Cage], cageOf: [Int], side: CGFloat) {
        let e: CGFloat = side * 0.07
        let fontSize: CGFloat = max(6, side * 0.21)
        let labelX: CGFloat = e * 0.7
        let labelY: CGFloat = e * 0.4
        let labelHeight: CGFloat = fontSize * 1.2

        // Label cell (first cell of each cage) -> cage index.
        var labelCage = [Int](repeating: -1, count: 81)
        for (k, cage) in cages.enumerated() {
            if let first = cage.cells.first, first >= 0, first < 81 {
                labelCage[first] = k
            }
        }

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

            var topStart: CGFloat = left ? x0 : x0 + e
            var leftStart: CGFloat = up ? y0 : y0 + e
            let labelIndex: Int = labelCage[i]
            if labelIndex >= 0 {
                let digits: Int = String(cages[labelIndex].sum).count
                let labelWidth: CGFloat = fontSize * 0.62 * CGFloat(digits)
                topStart = x0 + labelX + labelWidth + 2
                leftStart = y0 + labelY + labelHeight + 1
            }
            let topEnd: CGFloat = right ? x1 : x1 - e
            let bottomStart: CGFloat = left ? x0 : x0 + e
            let leftEnd: CGFloat = down ? y1 : y1 - e
            let rightStart: CGFloat = up ? y0 : y0 + e

            if !up && topEnd > topStart {
                segment(&path, topStart, y0 + e, topEnd, y0 + e)
            }
            if !down {
                segment(&path, bottomStart, y1 - e, topEnd, y1 - e)
            }
            if !left && leftEnd > leftStart {
                segment(&path, x0 + e, leftStart, x0 + e, leftEnd)
            }
            if !right {
                segment(&path, x1 - e, rightStart, x1 - e, leftEnd)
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
        let dash = StrokeStyle(lineWidth: 1, dash: [3, 2])
        context.stroke(path, with: GraphicsContext.Shading.color(Theme.cageLine), style: dash)

        for cage in cages {
            guard let first = cage.cells.first, first >= 0, first < 81 else { continue }
            let x: CGFloat = CGFloat(first % 9) * side + labelX
            let y: CGFloat = CGFloat(first / 9) * side + labelY
            let label: Text = Text(verbatim: String(cage.sum))
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.secondary)
            context.draw(label, at: CGPoint(x: x, y: y), anchor: .topLeading)
        }
    }
}
