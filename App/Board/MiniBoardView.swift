import SwiftUI
import SudokuCore

/// Small read-only board preview (home hero, PLAN-v2 §2.4): opaque background, grid lines and one digit per
/// filled cell. No cages, notes, highlights or red. `values` / `givens` empty → just the grid.
/// `muted`: every digit in a faint secondary colour (decorative preview of the home start card).
struct MiniBoardView: View {
    /// 81 values (0 = empty), or empty.
    let values: [UInt8]
    /// 81 flags (given cells use the primary colour, user digits the accent colour), or empty.
    let givens: [Bool]
    /// Side of the whole board.
    let side: CGFloat
    let muted: Bool

    init(values: [UInt8], givens: [Bool], side: CGFloat, muted: Bool = false) {
        self.values = values
        self.givens = givens
        self.side = side
        self.muted = muted
    }

    private var cornerRadius: CGFloat {
        return max(6, side * 0.06)
    }

    var body: some View {
        let cell: CGFloat = max(1, side / 9)
        let digits: [UInt8] = values
        let flags: [Bool] = givens
        let isMuted: Bool = muted
        ZStack {
            Theme.boardBackground
            Canvas { context, _ in
                BoardOverlay.drawGrid(in: &context, side: cell)
                MiniBoardView.drawDigits(in: &context, values: digits, givens: flags, cell: cell, muted: isMuted)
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
