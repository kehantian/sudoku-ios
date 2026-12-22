import SwiftUI
import SudokuCore

/// The victory confetti (APP-8, PLAN-app8 §6, D7): one `Canvas` in a display-paced `TimelineView(.animation)`
/// (polish P5, C2: the display's frame clock, up to 120 Hz); every piece is drawn from
/// the closed form `Confetti.state` (no per-frame state, no layout). Plain values only (pieces, colours, start), so
/// nothing observable is read inside the Canvas (R11). The owner removes the layer when the last piece has ended or
/// the scene is not active; it never takes taps and is hidden from accessibility.
struct ConfettiLayer: View {
    let pieces: [ConfettiPiece]
    /// Colour slots 0...4 (`VictoryPalette.confetti`).
    let colors: [Color]
    /// Completion time (t = 0 of the pieces).
    let start: Date

    var body: some View {
        let list: [ConfettiPiece] = pieces
        let palette: [Color] = colors
        let origin: Date = start
        TimelineView(.animation) { context in
            Canvas { gc, size in
                ConfettiLayer.draw(in: &gc, size: size, time: context.date.timeIntervalSince(origin), pieces: list,
                                   colors: palette)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Draws every visible piece (unit space × size; sizes × 1.3 on iPad-wide canvases).
    nonisolated static func draw(in context: inout GraphicsContext, size: CGSize, time: Double,
                                 pieces: [ConfettiPiece], colors: [Color]) {
        guard !colors.isEmpty else { return }
        let scale: CGFloat = size.width >= 700 ? 1.3 : 1.0
        for p in pieces {
            let s: ConfettiState = Confetti.state(p, at: time)
            if s.alpha <= 0 { continue }
            let slot: Int = min(max(p.colorSlot, 0), colors.count - 1)
            var g: GraphicsContext = context
            g.translateBy(x: CGFloat(s.x) * size.width, y: CGFloat(s.y) * size.height)
            g.rotate(by: Angle.radians(s.angle))
            g.scaleBy(x: CGFloat(s.scaleX), y: 1)
            g.opacity = s.alpha
            let path: Path = ConfettiLayer.path(p.shape, size: CGFloat(p.size) * scale)
            g.fill(path, with: GraphicsContext.Shading.color(colors[slot]))
        }
    }

    /// The piece's shape centred on the origin.
    nonisolated static func path(_ shape: ConfettiShape, size: CGFloat) -> Path {
        switch shape {
        case .strip:
            return Path(CGRect(x: -size / 2, y: -size * 0.2, width: size, height: size * 0.4))
        case .disc:
            let d: CGFloat = size * 0.6
            return Path(ellipseIn: CGRect(x: -d / 2, y: -d / 2, width: d, height: d))
        case .star:
            return ConfettiLayer.fourPoint(radius: size / 2, inner: size * 0.14)
        case .spark:
            return ConfettiLayer.fourPoint(radius: size / 2, inner: size * 0.08)
        }
    }

    /// A four-point star (also the static glints).
    nonisolated static func fourPoint(radius: CGFloat, inner: CGFloat) -> Path {
        var path = Path()
        for k in 0..<8 {
            let r: CGFloat = k % 2 == 0 ? radius : inner
            let a: Double = Double(k) * Double.pi / 4 - Double.pi / 2
            let point = CGPoint(x: r * CGFloat(cos(a)), y: r * CGFloat(sin(a)))
            if k == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}
