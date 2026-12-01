import SwiftUI
import SudokuCore

/// Digits 1-9 with the remaining count under each digit; exhausted digits are dimmed
/// (and disabled unless note mode is on).
struct NumberPad: View {
    let model: GameModel
    /// 9 = one row (tall layout), 3 = 3x3 grid (wide layout).
    let columns: Int
    let buttonWidth: CGFloat
    let buttonHeight: CGFloat
    let spacing: CGFloat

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
                            PadButton(model: model, digit: digit, width: buttonWidth, height: buttonHeight)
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

    @Environment(\.legibilityWeight) private var legibilityWeight
    /// Dynamic Type floor for the remaining count (13 pt at the default size).
    @ScaledMetric(relativeTo: .caption2) private var countFloor: CGFloat = 13

    var body: some View {
        let remaining: Int = model.state.remaining(of: UInt8(digit))
        let exhausted: Bool = remaining == 0
        let disabled: Bool = exhausted && !model.noteMode
        let sizes: (digit: CGFloat, count: CGFloat) = PadButton.fontSizes(width: width, height: height, countFloor: countFloor)
        let digitSize: CGFloat = sizes.digit
        let countSize: CGFloat = sizes.count
        let isBold: Bool = legibilityWeight == LegibilityWeight.bold
        Button {
            model.input(digit: digit)
        } label: {
            VStack(spacing: 0) {
                Text(verbatim: String(digit))
                    .font(.system(size: digitSize, weight: isBold ? Font.Weight.bold : Font.Weight.medium, design: .rounded))
                    .foregroundStyle(Color.accentColor)
                Text(verbatim: exhausted ? " " : String(remaining))
                    .font(.system(size: countSize, weight: isBold ? Font.Weight.semibold : Font.Weight.regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
            }
            .lineLimit(1)
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .glassControl(cornerRadius: min(14, width * 0.3))
            .opacity(exhausted ? 0.3 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(String(digit))
        .accessibilityValue(String(remaining))
        .accessibilityIdentifier("pad_\(digit)")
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
