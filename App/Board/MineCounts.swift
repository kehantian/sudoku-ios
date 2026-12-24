import SwiftUI

/// One unit's count as the rails and the dial draw it.
struct MineUnitCount: Hashable {
    /// Mine marks in the unit.
    let marked: Int
    /// Mines per unit.
    let n: Int

    var over: Int {
        return max(0, marked - n)
    }
}

/// Size rules of the rails.
enum MineRailMetrics {
    /// Rail thickness for the game screen of `size`: 14 pt on iPhone-sized widths, 20 pt on iPad sizes.
    static func thickness(for size: CGSize) -> CGFloat {
        return size.width < 700 ? 14 : 20
    }

    /// Bead diameter for a rail of `thickness` whose unit segment is `length` long with `n` slots (plus room for an
    /// over-count label): about 0.43 of the rail, smaller when the slots would not fit along the segment.
    static func beadDiameter(thickness: CGFloat, length: CGFloat, n: Int) -> CGFloat {
        let slots: CGFloat = CGFloat(max(1, n))
        let preferred: CGFloat = thickness * 0.43
        // n beads, n - 1 gaps of a third of a bead, and about 1.6 beads for the label, inside 90 % of the segment.
        let fit: CGFloat = length * 0.9 / (slots + (slots - 1) / 3 + 1.6)
        return max(2, min(preferred, fit))
    }

    /// At the 7 pt font minimum the over-count can exceed the nominal 1.6 beads. Reserve its measured
    /// length, including a small gap after the last bead, before centring the group in its segment.
    static func segment(length: CGFloat, n: Int, preferred: CGFloat, labelLength: CGFloat)
        -> (bead: CGFloat, used: CGFloat) {
        let slots = 1 + CGFloat(max(1, n) - 1) * 4 / 3
        guard labelLength > 0 else { return (preferred, slots * preferred) }
        let span = slots + 0.15
        let bead = min(preferred, max(0, length * 0.95 - labelLength) / span)
        return (bead, span * bead + labelLength)
    }

    /// The fill of the per-unit accessibility elements over the Canvas: practically invisible, but not `Color.clear`
    /// or opacity 0, so the elements are never dropped from the accessibility tree (UI tests read them).
    static let probeFill: Color = Color.primary.opacity(0.001)

    /// The over-count label: "!" (red) while errors are highlighted, else "+k" (neutral); nil when not over.
    static func overText(_ count: MineUnitCount, highlightErrors: Bool) -> String? {
        guard count.over > 0 else { return nil }
        return highlightErrors ? "!" : "+" + String(count.over)
    }
}

/// Draws one unit's beads along a segment (shared by the rails and the dial).
enum MineCountDrawing {
    static func overLabel(_ count: MineUnitCount, in context: GraphicsContext, bead: CGFloat,
                          errors: Bool) -> GraphicsContext.ResolvedText? {
        guard let text = MineRailMetrics.overText(count, highlightErrors: errors) else { return nil }
        let label: Text = Text(verbatim: text)
            .font(.system(size: max(7, bead * 1.1), weight: .bold, design: .rounded))
            .foregroundStyle(errors ? Color.red : Color.secondary)
        return context.resolve(label)
    }

    /// `first` is the centre of the first bead; beads advance by 4/3 of a bead down (`vertical`) or to the right, and
    /// the over-count label follows the last slot.
    /// While a count changes (polish P8, B6): `slots` is the fill of each slot, 0 (empty ring) to 1 (bead), and
    /// `labelOpacity` how much of the label is there. The defaults draw the count at rest.
    static func draw(_ count: MineUnitCount, in context: inout GraphicsContext, first: CGPoint, vertical: Bool,
                     bead: CGFloat, ink: Color, ring: Color, label: GraphicsContext.ResolvedText?,
                     labelBelow: Bool = false, slots: [Double]? = nil, labelOpacity: Double = 1) {
        let step: CGFloat = bead * 4 / 3
        let line: CGFloat = max(0.75, bead * 0.14)
        for k in 0..<max(0, count.n) {
            let offset: CGFloat = CGFloat(k) * step
            let center: CGPoint = vertical ? CGPoint(x: first.x, y: first.y + offset)
                : CGPoint(x: first.x + offset, y: first.y)
            var fill: Double = k < count.marked ? 1 : 0
            if let levels = slots {
                fill = k < levels.count ? levels[k] : 0
            }
            if fill < 1 {
                MineGlyph.drawRing(in: &context, center: center, diameter: bead, lineWidth: line, color: ring)
            }
            if fill > 0 {
                // On its way a bead grows inside its ring; at 1 it covers the ring, which is then not drawn.
                MineGlyph.drawBead(in: &context, center: center, diameter: bead * CGFloat(min(1, fill)), color: ink,
                                   highlight: nil)
            }
        }
        if let resolved = label, labelOpacity > 0 {
            // Just past the last slot's edge, with the gap included in MineRailMetrics.segment.
            let offset: CGFloat = CGFloat(max(1, count.n) - 1) * step + bead / 2 + bead * 0.15
            let at: CGPoint = vertical ? CGPoint(x: first.x, y: first.y + offset)
                : CGPoint(x: first.x + offset, y: first.y)
            // A copy, so the label's opacity stays its own.
            var text: GraphicsContext = context
            if labelOpacity < 1 {
                text.opacity *= labelOpacity
            }
            if labelBelow {
                let midX = first.x + CGFloat(count.n - 1) * step / 2
                text.draw(resolved, at: CGPoint(x: midX, y: first.y + bead * 0.65), anchor: UnitPoint.top)
            } else {
                text.draw(resolved, at: at, anchor: vertical ? UnitPoint.top : UnitPoint.leading)
            }
        }
    }
}
