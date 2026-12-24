import SwiftUI
import SudokuCore

/// How the minefield tool pad is laid out in the frame of the number pad (plan §5.3).
enum MineToolArrangement: Equatable {
    /// iPhone (3×3 number-pad frame): the box dial (pad-high glass, square grid) on the left, 「雷」 and 「安全」 as two
    /// tall keys on the right.
    case grid
    /// Tall iPad (one number-pad row): dial, 「雷」, 「安全」 in one row, one key high.
    case row
    /// Wide (iPad landscape column): the dial on top, 「雷」 and 「安全」 side by side below it.
    case column

    static func make(_ metrics: GameMetrics) -> MineToolArrangement {
        if metrics.isWide {
            return MineToolArrangement.column
        }
        return metrics.padColumns >= 9 ? MineToolArrangement.row : MineToolArrangement.grid
    }

    /// Height of the tool pad: the number pad's (3 rows and 2 gaps, or one row), so `GameMetrics.controlsHeight` and
    /// the explain panel's frame are the same in every mode.
    static func height(_ metrics: GameMetrics) -> CGFloat {
        let rows: CGFloat = metrics.padColumns >= 9 ? 1 : 3
        return rows * metrics.padButtonHeight + (rows - 1) * metrics.padSpacing
    }

    /// Side of the box dial in a pad of `width` × `height` with keys `keyHeight` high and `spacing` apart.
    static func dialSide(_ arrangement: MineToolArrangement, width: CGFloat, height: CGFloat, keyHeight: CGFloat,
                         spacing: CGFloat) -> CGFloat {
        switch arrangement {
        case .grid:
            // At most half the width (minus the gaps), so each tall key keeps at least a quarter of it.
            return max(0, min(height, (width - 2 * spacing) / 2))
        case .row:
            return max(0, min(height, width / 3))
        case .column:
            return max(0, min(width, height - keyHeight - spacing))
        }
    }
}

/// Minefield tool pad (plan §5.6, K-M15): the box count dial
/// (`mine_box_counter`) and the 「雷」 (`tool_mine`) and 「安全」 (`tool_safe`) keys. The 「雷」 key shows the mines still
/// to mark (9N minus the mine marks). With 连点 on, the current tool's key is selected.
struct MineToolPad: View {
    let model: GameModel
    let arrangement: MineToolArrangement
    let width: CGFloat
    let height: CGFloat
    /// One number-pad key's height (the key row of the `.column` arrangement).
    let keyHeight: CGFloat
    let spacing: CGFloat
    let cornerRadius: CGFloat
    let highlightErrors: Bool
    /// `BoardMotion.isOn`: the dial's beads fill and 「剩 n」 rolls, as the number pad's counts do; false = at once.
    var motion: Bool = false

    var body: some View {
        let dial: CGFloat = MineToolArrangement.dialSide(arrangement, width: width, height: height,
                                                         keyHeight: keyHeight, spacing: spacing)
        let counts: [MineUnitCount] = MineRails.slice(model.mineUnitCounts, 18)
        Group {
            switch arrangement {
            case .grid:
                HStack(spacing: spacing) {
                    // The glass is as high as the tall keys; the grid stays `dial` wide, centred (polish P2, A4).
                    dialView(counts, side: dial, height: height)
                    GlassGroup(spacing: spacing) {
                        HStack(spacing: spacing) {
                            mineKey(vertical: true)
                            safeKey(vertical: true)
                        }
                    }
                    .frame(height: height)
                }
            case .row:
                HStack(spacing: spacing) {
                    dialView(counts, side: dial, height: height)
                    GlassGroup(spacing: spacing) {
                        HStack(spacing: spacing) {
                            mineKey(vertical: false)
                            safeKey(vertical: false)
                        }
                    }
                    .frame(height: height)
                }
            case .column:
                VStack(spacing: spacing) {
                    dialView(counts, side: dial)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(0, height - keyHeight - spacing))
                    GlassGroup(spacing: spacing) {
                        HStack(spacing: spacing) {
                            mineKey(vertical: false)
                            safeKey(vertical: false)
                        }
                    }
                    .frame(height: keyHeight)
                }
            }
        }
        .frame(width: width, height: height)
    }

    private func dialView(_ counts: [MineUnitCount], side: CGFloat, height: CGFloat? = nil) -> some View {
        MineBoxCounter(counts: counts, side: side, height: height, cornerRadius: cornerRadius,
                       highlightErrors: highlightErrors, motion: motion)
    }

    private func mineKey(vertical: Bool) -> some View {
        MineToolKey(kind: MineMark.mine, title: S.mineKeyMine, count: model.minesRemaining,
                    selected: model.mineLatch && model.mineTool == MineMark.mine, vertical: vertical,
                    cornerRadius: cornerRadius, motion: motion) {
            model.mark(MineMark.mine)
        }
        .disabled(!model.canMarkSelection)
        .accessibilityValue(S.mineRemaining(model.minesRemaining))
        .accessibilityIdentifier("tool_mine")
    }

    private func safeKey(vertical: Bool) -> some View {
        MineToolKey(kind: MineMark.safe, title: S.mineKeySafe, count: nil,
                    selected: model.mineLatch && model.mineTool == MineMark.safe, vertical: vertical,
                    cornerRadius: cornerRadius) {
            model.mark(MineMark.safe)
        }
        .disabled(!model.canMarkSelection)
        .accessibilityIdentifier("tool_safe")
    }
}

/// One tool key: its glyph (bead or ring), its title and, for 「雷」, the remaining count. `vertical` stacks them (the
/// tall iPhone keys); otherwise they sit in one line. The key fills the space it is given.
struct MineToolKey: View {
    let kind: MineMark
    let title: String
    /// Remaining mines (「雷」 only); nil = no count.
    let count: Int?
    let selected: Bool
    let vertical: Bool
    let cornerRadius: CGFloat
    /// The count rolls when it changes (`BoardMotion.countTransition`).
    var motion: Bool = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.legibilityWeight) private var legibilityWeight
    /// Glyph size at the default Dynamic Type size; follows it.
    @ScaledMetric(relativeTo: .title2) private var glyphBase: CGFloat = 24

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(BoardMotion.keyAnimation(motion), value: count)
                .contentShape(Rectangle())
                .glassKey(selected: selected, cornerRadius: cornerRadius, enabled: isEnabled)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    @ViewBuilder
    private var label: some View {
        if vertical {
            VStack(spacing: 8) {
                glyph
                titleText
                countText
            }
            .padding(.vertical, 6)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    glyph
                    titleText
                    countText
                }
                .padding(.horizontal, 6)
                // Compact wide windows can have 72 × 44 pt keys. Stack both lines beside a smaller glyph.
                HStack(spacing: 4) {
                    toolGlyph(size: 16)
                    VStack(spacing: 0) {
                        Text(verbatim: title).fontWeight(.semibold)
                        if let n = count {
                            Text(verbatim: S.mineRemainingShort(n)).monospacedDigit()
                                .contentTransition(BoardMotion.countTransition(motion, remaining: n))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private var ink: Color? {
        return selected ? Color.white : nil
    }

    private var glyph: some View {
        toolGlyph(size: glyphBase)
    }

    @ViewBuilder
    private func toolGlyph(size: CGFloat) -> some View {
        switch kind {
        case .mine:
            MineBead(diameter: size, color: ink)
        case .safe:
            MineRing(diameter: size * 0.8, lineWidth: max(2, size * 0.1),
                     color: selected ? Color.white : Color.primary.opacity(0.7))
        case .unknown:
            EmptyView()
        }
    }

    private var titleText: some View {
        let isBold: Bool = legibilityWeight == LegibilityWeight.bold
        return Text(verbatim: title)
            .font(Font.title3.weight(isBold ? Font.Weight.bold : Font.Weight.semibold))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    @ViewBuilder
    private var countText: some View {
        if let n = count {
            Text(verbatim: S.mineRemainingShort(n))
                .font(Font.body.monospacedDigit())
                .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                .contentTransition(BoardMotion.countTransition(motion, remaining: n))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}
