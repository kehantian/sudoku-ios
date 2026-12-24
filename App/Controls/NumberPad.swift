import SwiftUI
import SudokuCore

/// Digits 1-9 with the remaining count under each digit (or beside it on wide keys); exhausted digits are dimmed
/// (and disabled unless note mode is on). While 笔记 is on (improvement plan A2-1) the digits are drawn in the pencil
/// style (smaller, `Theme.noteText`), and the digits already noted in the selected cell show the selected tint.
struct NumberPad: View {
    let model: GameModel
    /// 9 = one row (tall iPad, phone `.row`), 3 = 3x3 grid (wide layout, phone grid).
    let columns: Int
    let buttonWidth: CGFloat
    let buttonHeight: CGFloat
    let spacing: CGFloat
    let cornerRadius: CGFloat
    /// Board micro-motion for the keys (`BoardMotion.isOn`); false = counts and dimming change at once, as before.
    var motion: Bool = false

    private var rows: [[Int]] {
        if columns >= 9 {
            return [[1, 2, 3, 4, 5, 6, 7, 8, 9]]
        }
        return [[1, 2, 3], [4, 5, 6], [7, 8, 9]]
    }

    var body: some View {
        GlassGroup(spacing: spacing) {
            VStack(spacing: spacing) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(row, id: \.self) { digit in
                            PadButton(model: model, digit: digit, width: buttonWidth, height: buttonHeight,
                                      cornerRadius: cornerRadius, motion: motion)
                        }
                    }
                }
            }
        }
    }
}

struct PadButton: View {
    let model: GameModel
    let digit: Int
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    /// A1-5: the remaining count rolls and an exhausted key dims over `BoardMotion.keyDuration`.
    var motion: Bool = false

    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.colorScheme) private var colorScheme
    /// Dynamic Type floor for the remaining count (13 pt at the default size).
    @ScaledMetric(relativeTo: .caption2) private var countFloor: CGFloat = 13

    var body: some View {
        let remaining: Int = model.state.remaining(of: UInt8(digit))
        let exhausted: Bool = remaining == 0
        let disabled: Bool = exhausted && !model.noteMode
        let isBold: Bool = legibilityWeight == LegibilityWeight.bold
        let look: PadKeyLook = PadKeyLook.make(noteMode: model.noteMode, noted: model.isNotedInSelection(digit))
        Button {
            model.input(digit: digit)
        } label: {
            keyLabel(remaining: remaining, exhausted: exhausted, isBold: isBold, look: look)
                .lineLimit(1)
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                // A used-up digit dims its content inside the glass; in note mode it can still be tapped.
                .glassKey(selected: look == PadKeyLook.noted, cornerRadius: cornerRadius, dimmed: exhausted,
                          interactive: !disabled)
                .animation(BoardMotion.keyAnimation(motion), value: remaining)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(String(digit))
        .accessibilityValue(String(remaining))
        .accessibilityIdentifier("pad_\(digit)")
        .accessibilityAddTraits(look == PadKeyLook.noted ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    /// Wide keys (only the iPhone 3×3 grid) put the count beside the digit; all other keys stack them.
    private var isWideKey: Bool {
        return width > height * 1.35
    }

    @ViewBuilder
    private func keyLabel(remaining: Int, exhausted: Bool, isBold: Bool, look: PadKeyLook) -> some View {
        let ink: Color = digitColor(look)
        let countColor: Color = look == PadKeyLook.noted ? Color.white.opacity(0.85) : Color.secondary
        let digitWeight: Font.Weight = isBold ? Font.Weight.bold : Font.Weight.medium
        let countWeight: Font.Weight = isBold ? Font.Weight.semibold : Font.Weight.regular
        if isWideKey {
            let fullSize: CGFloat = min(height * 0.5, 36)
            let digitSize: CGFloat = fullSize * look.digitScale
            let countSize: CGFloat = max(countFloor, fullSize * 0.45)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: String(digit))
                    .font(.system(size: digitSize, weight: digitWeight, design: .rounded))
                    .foregroundStyle(ink)
                // Fixed-width slot: an exhausted key keeps an invisible "0", so the digit never shifts.
                Text(verbatim: String(remaining))
                    .font(.system(size: countSize, weight: countWeight, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(countColor)
                    .contentTransition(BoardMotion.countTransition(motion, remaining: remaining))
                    .opacity(exhausted ? 0 : 1)
            }
        } else {
            let sizes: (digit: CGFloat, count: CGFloat) = PadButton.fontSizes(width: width, height: height,
                                                                              countFloor: countFloor)
            VStack(spacing: 0) {
                Text(verbatim: String(digit))
                    .font(.system(size: sizes.digit * look.digitScale, weight: digitWeight, design: .rounded))
                    .foregroundStyle(ink)
                Text(verbatim: exhausted ? " " : String(remaining))
                    .font(.system(size: sizes.count, weight: countWeight, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(countColor)
                    .contentTransition(BoardMotion.countTransition(motion, remaining: remaining))
            }
        }
    }

    /// Digit colour: accent as a digit key; the pencil colour of the board's notes in note mode; white on the tinted
    /// glass of a noted digit (as the selected 笔记 key, `ActionButton`).
    private func digitColor(_ look: PadKeyLook) -> Color {
        switch look {
        case .digit:
            return Color.accentColor
        case .pencil:
            return Theme.noteText(dark: colorScheme == ColorScheme.dark)
        case .noted:
            return Color.white
        }
    }

    /// Digit and remaining-count font sizes. The count is secondary but readable: about two thirds of
    /// the digit, at least the caption floor, at most 0.8 x digit and 22 pt. Both lines (about 1.19 x font size each)
    /// must fit in 94% of the button height; the digit gives way first, then the count.
    static func fontSizes(width: CGFloat, height: CGFloat, countFloor: CGFloat) -> (digit: CGFloat, count: CGFloat) {
        var digit: CGFloat = min(min(width, height) * 0.55, 48)
        var count: CGFloat = min(max(countFloor, digit * 0.68), digit * 0.8, 22)
        let available: CGFloat = max(1, height * 0.94 / 1.19)
        if digit + count > available {
            digit = max(count * 1.4, available - count)
        }
        if digit + count > available {
            // Very large Dynamic Type: share the height 60 / 40.
            digit = available * 0.6
            count = available * 0.4
        }
        return (digit: max(1, digit), count: max(1, count))
    }
}

/// How a number-pad key is drawn (improvement plan A2-1).
enum PadKeyLook: Equatable {
    /// 笔记 off: the accent digit, as before.
    case digit
    /// 笔记 on: the pencil style (smaller, the notes' colour).
    case pencil
    /// 笔记 on and this digit is noted in the selected cell: the pencil size on the selected tint.
    case noted

    static func make(noteMode: Bool, noted: Bool) -> PadKeyLook {
        if !noteMode { return PadKeyLook.digit }
        return noted ? PadKeyLook.noted : PadKeyLook.pencil
    }

    /// Digit font size relative to the digit key's (the remaining count keeps its size).
    var digitScale: CGFloat {
        return self == PadKeyLook.digit ? 1 : 0.76
    }
}
