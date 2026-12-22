import SwiftUI
import SudokuCore

/// What a minefield cell shows (plan §5.4).
enum MineCellKind: Equatable {
    /// An open cell and its clue 0...8.
    case clue(Int)
    /// A closed cell without a mark.
    case unknown
    /// A mine mark (ink bead).
    case mine
    /// A safe mark (empty ring).
    case safe
}

/// Precomputed, comparable presentation of one minefield cell (the `CellDisplay` of the minefield board): unchanged
/// cells are skipped when the board redraws.
struct MineCellDisplay: Equatable {
    let index: Int
    let kind: MineCellKind
    /// The mark was placed by a hint (accent colour; VoiceOver 「提示」).
    let hinted: Bool
    /// A wrong mark while 错误提示 is on (red, with a slash).
    let isError: Bool
    /// Highlight: selected, peer of an unknown selection or neighbour of a selected clue, or none.
    let fill: CellFill
    let isSelected: Bool

    var row: Int { return index / 9 + 1 }
    var col: Int { return index % 9 + 1 }
}

/// A VoiceOver custom action of a minefield cell (M8c, M8 plan §2.4), so a cell can be marked without leaving the board
/// for the tool keys. It runs `GameModel.markCell`, as the hardware keys M and S do.
enum MineCellAction: Hashable {
    /// 「标为雷」
    case mine
    /// 「标为安全」
    case safe
    /// 「清除标记」
    case clear

    /// What a cell offers: the marks it does not carry, and clearing the one it does. None for an open cell or a
    /// hint's mark, which cannot change. A wrong mark offers the same as a right one, so the list reveals nothing.
    static func available(for display: MineCellDisplay) -> [MineCellAction] {
        if display.hinted { return [] }
        switch display.kind {
        case .clue:
            return []
        case .unknown:
            return [MineCellAction.mine, MineCellAction.safe]
        case .mine:
            return [MineCellAction.safe, MineCellAction.clear]
        case .safe:
            return [MineCellAction.mine, MineCellAction.clear]
        }
    }

    /// The mark `GameModel.markCell` gets (`.unknown` clears).
    var mark: MineMark {
        switch self {
        case .mine:
            return MineMark.mine
        case .safe:
            return MineMark.safe
        case .clear:
            return MineMark.unknown
        }
    }

    var title: String {
        switch self {
        case .mine:
            return S.mineActionMine
        case .safe:
            return S.mineActionSafe
        case .clear:
            return S.mineActionClear
        }
    }
}

/// Colours and proportions of the minefield glyphs (plan §5.1, K-M7):
/// ink beads, empty rings, one colour for every digit, 0 in the secondary colour; no Minesweeper imagery.
enum MineGlyph {
    /// Bead (mine) diameter in cell sides.
    static let beadRatio: CGFloat = 0.52
    /// Highlight dot diameter in cell sides, its centre 30 % of the bead radius up and left of the bead's centre.
    static let highlightRatio: CGFloat = 0.16
    /// Ring (safe) diameter and line width in cell sides.
    static let ringRatio: CGFloat = 0.30
    static let ringLineRatio: CGFloat = 0.055
    /// Clue digit size in cell sides.
    static let digitRatio: CGFloat = 0.50

    /// Ink bead: #1F2430 in light, bead white #E9EDF5 in dark.
    static func ink(dark: Bool) -> Color {
        if dark {
            return Color(red: 0xE9 / 255.0, green: 0xED / 255.0, blue: 0xF5 / 255.0)
        }
        return Color(red: 0x1F / 255.0, green: 0x24 / 255.0, blue: 0x30 / 255.0)
    }

    /// The bead's highlight: white 55 % in light, black 25 % in dark.
    static func highlight(dark: Bool) -> Color {
        return dark ? Color.black.opacity(0.25) : Color.white.opacity(0.55)
    }

    /// Empty bead slot and safe ring colour.
    static let ringColor: Color = Color.secondary

    /// Draws a bead of `diameter` centred at `center` (Canvas: rails, box dial, mini board).
    static func drawBead(in context: inout GraphicsContext, center: CGPoint, diameter: CGFloat, color: Color,
                         highlight: Color?) {
        let r: CGFloat = diameter / 2
        let rect = CGRect(x: center.x - r, y: center.y - r, width: diameter, height: diameter)
        context.fill(Path(ellipseIn: rect), with: GraphicsContext.Shading.color(color))
        if let shine = highlight {
            let h: CGFloat = diameter * (MineGlyph.highlightRatio / MineGlyph.beadRatio)
            let c = CGPoint(x: center.x - r * 0.3, y: center.y - r * 0.3)
            let dot = CGRect(x: c.x - h / 2, y: c.y - h / 2, width: h, height: h)
            context.fill(Path(ellipseIn: dot), with: GraphicsContext.Shading.color(shine))
        }
    }

    /// Draws an empty ring of `diameter` (outer edge) centred at `center`.
    static func drawRing(in context: inout GraphicsContext, center: CGPoint, diameter: CGFloat, lineWidth: CGFloat,
                         color: Color) {
        let inset: CGFloat = lineWidth / 2
        let d: CGFloat = max(0, diameter - lineWidth)
        let rect = CGRect(x: center.x - diameter / 2 + inset, y: center.y - diameter / 2 + inset, width: d, height: d)
        context.stroke(Path(ellipseIn: rect), with: GraphicsContext.Shading.color(color), lineWidth: lineWidth)
    }
}

/// An ink bead (mine): a filled circle with a small highlight (plan §5.1).
struct MineBead: View {
    let diameter: CGFloat
    /// nil = the ink colour of the appearance.
    var color: Color? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark: Bool = colorScheme == ColorScheme.dark
        let h: CGFloat = diameter * (MineGlyph.highlightRatio / MineGlyph.beadRatio)
        let shift: CGFloat = diameter / 2 * 0.3
        ZStack {
            Circle()
                .fill(color ?? MineGlyph.ink(dark: dark))
            Circle()
                .fill(MineGlyph.highlight(dark: dark))
                .frame(width: h, height: h)
                .offset(x: -shift, y: -shift)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// An empty ring (safe).
struct MineRing: View {
    let diameter: CGFloat
    let lineWidth: CGFloat
    var color: Color = MineGlyph.ringColor

    var body: some View {
        Circle()
            .strokeBorder(color, lineWidth: lineWidth)
            .frame(width: diameter, height: diameter)
    }
}

/// One minefield cell: highlight fill plus the clue digit, the bead or the ring (plan §5.4). A tap goes through
/// `GameModel.tapMineCell` (select; with 连点 on it also marks an unknown cell). VoiceOver can also mark and clear it
/// with the cell's actions (`MineCellAction`).
struct MineCellView: View {
    let display: MineCellDisplay
    let side: CGFloat
    let model: GameModel
    var motion: Bool = false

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
        ZStack {
            Rectangle()
                .fill(Theme.fillColor(display.fill) ?? Color.clear)
                .animation(BoardMotion.fillAnimation(motion), value: display.fill)
            // A new view per mark, so a placed bead lands (scale + opacity, `digitTransition`) and a cleared mark fades.
            ZStack {
                glyph
                    .id(glyphKey)
                    .transition(motion && display.kind == .safe ? AnyTransition.opacity : BoardMotion.digitTransition(motion))
            }
            .frame(width: side, height: side)
            .animation(BoardMotion.digitAnimation(motion), value: glyphKey)
            if display.isError {
                slash
            }
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
    }

    /// Identity of the drawn glyph (changes when the mark or its colour changes).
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
        if display.isError { key += 20 }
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

    /// The colour-independent error signal: a 2-pt red slash across the cell (plan §5.1).
    private var slash: some View {
        let inset: CGFloat = side * 0.18
        let length: CGFloat = side - 2 * inset
        return Path { (path: inout Path) in
            path.move(to: CGPoint(x: inset + length, y: inset))
            path.addLine(to: CGPoint(x: inset, y: inset + length))
        }
        .stroke(Color.red, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .frame(width: side, height: side)
        .allowsHitTesting(false)
    }
}
