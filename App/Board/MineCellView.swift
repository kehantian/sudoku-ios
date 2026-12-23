import SwiftUI

/// One minefield cell: highlight fill plus the clue digit, the bead or the ring (plan §5.4). A tap goes through
/// `GameModel.tapMineCell` (select; with 连点 on it also marks an unknown cell). VoiceOver can also mark and clear it
/// with the cell's actions (`MineCellAction`).
struct MineCellView: View {
    let display: MineCellDisplay
    let side: CGFloat
    let model: GameModel
    var motion: Bool = false
    /// 「自动标安全」 marked this cell with the last move: seconds it waits (`BoardCascade.delay`); nil = it did not.
    var wave: Double? = nil

    @Environment(\.legibilityWeight) private var legibilityWeight

    var body: some View {
        Button {
            model.tapMineCell(display.index)
        } label: {
            content
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.mineCellLabel(row: display.row, col: display.col, kind: display.kind,
                                            hinted: display.hinted, isError: display.isError))
        .accessibilityIdentifier("cell_\(display.row)_\(display.col)")
        .accessibilityAddTraits(display.isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityActions {
            ForEach(MineCellAction.available(for: display), id: \.self) { (action: MineCellAction) in
                Button(action.title) {
                    model.markCell(action.mark, at: display.index)
                }
            }
        }
    }

    private var content: some View {
        let delay: Double = wave ?? 0
        return ZStack {
            Rectangle()
                .fill(Theme.fillColor(display.fill) ?? Color.clear)
                .animation(BoardMotion.fillAnimation(motion), value: display.fill)
            // A new view per mark, so a placed bead lands (scale + opacity, `digitTransition`) and a cleared mark fades.
            // Whether it is wrong is no part of its identity: with 错误提示 its colour changes in place (B8).
            ZStack {
                glyph
                    .animation(BoardMotion.errorAnimation(motion, delay: delay), value: display.isError)
                    .id(glyphKey)
                    .transition(motion && display.kind == .safe ? AnyTransition.opacity : BoardMotion.digitTransition(motion))
            }
            .frame(width: side, height: side)
            .animation(BoardMotion.digitAnimation(motion, delay: delay), value: glyphKey)
            // The colour-independent error signal: a 2-pt red slash across the cell (plan §5.1). In every cell, so that
            // it can draw and withdraw; without an error its path is empty.
            MineSlash(progress: display.isError ? 1 : 0)
                .stroke(Color.red, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: side, height: side)
                .allowsHitTesting(false)
                .animation(BoardMotion.errorAnimation(motion, delay: delay), value: display.isError)
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
    }

    /// Identity of the drawn glyph: the mark, and whether a hint placed it.
    private var glyphKey: Int {
        var key: Int
        switch display.kind {
        case .clue(let n):
            key = 100 + n
        case .unknown:
            key = 0
        case .mine:
            key = 1
        case .safe:
            key = 2
        }
        if display.hinted { key += 10 }
        return key
    }

    @ViewBuilder
    private var glyph: some View {
        switch display.kind {
        case .clue(let n):
            let isBold: Bool = legibilityWeight == LegibilityWeight.bold
            Text(verbatim: String(n))
                .font(.system(size: side * MineGlyph.digitRatio, weight: isBold ? .bold : .semibold,
                              design: .rounded))
                .foregroundStyle(n == 0 ? Color.secondary : Color.primary)
        case .unknown:
            Color.clear
                .frame(width: 1, height: 1)
        case .mine:
            MineBead(diameter: side * MineGlyph.beadRatio, color: markColor)
        case .safe:
            MineRing(diameter: side * MineGlyph.ringRatio, lineWidth: max(1, side * MineGlyph.ringLineRatio),
                     color: markColor ?? MineGlyph.ringColor)
        }
    }

    /// nil = the normal colour of the glyph; red for a shown error, the accent colour for a hint's mark.
    private var markColor: Color? {
        if display.isError {
            return Color.red
        }
        if display.hinted {
            return Color.accentColor
        }
        return nil
    }
}

/// The line of the error slash across a square cell, drawn from the top right corner to `progress` (0...1) of its way.
struct MineSlash: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { return progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Nothing at all at 0: the round cap would leave a dot.
        guard progress > 0 else { return path }
        let inset: CGFloat = rect.width * 0.18
        let length: CGFloat = rect.width - 2 * inset
        let left: CGFloat = length * (1 - min(1, progress))
        path.move(to: CGPoint(x: inset + length, y: inset))
        path.addLine(to: CGPoint(x: inset + left, y: inset + (length - left)))
        return path
    }
}
