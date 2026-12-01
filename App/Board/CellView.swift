import SwiftUI
import SudokuCore

/// One board cell: highlight fill plus the digit or the 3x3 notes grid.
/// Holds only comparable values and the model reference, so unchanged cells can be skipped.
struct CellView: View {
    let display: CellDisplay
    let side: CGFloat
    let isKiller: Bool
    /// Killer: this cell carries its cage's sum in the top-left corner.
    let hasCageSum: Bool
    let model: GameModel

    @Environment(\.legibilityWeight) private var legibilityWeight

    var body: some View {
        Button {
            model.select(display.index)
        } label: {
            content
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("cell_\(display.row)_\(display.col)")
        .accessibilityAddTraits(display.isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    private var content: some View {
        ZStack {
            Rectangle()
                .fill(fillColor)
            if display.value != 0 {
                digit
            } else if display.notes != 0 {
                NotesView(notes: display.notes, accentDigit: display.accentDigit, side: side,
                          isKiller: isKiller, hasCageSum: hasCageSum,
                          bold: legibilityWeight == LegibilityWeight.bold)
            }
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
    }

    private var digit: some View {
        let size: CGFloat = isKiller ? side * 0.50 : side * 0.56
        let offsetY: CGFloat = isKiller ? side * 0.06 : 0
        let isBold: Bool = legibilityWeight == LegibilityWeight.bold
        let weight: Font.Weight = isBold ? Font.Weight.bold : (display.style == DigitStyle.given ? Font.Weight.semibold : Font.Weight.medium)
        return Text(verbatim: String(display.value))
            .font(.system(size: size, weight: weight, design: .rounded))
            .foregroundStyle(digitColor)
            .offset(y: offsetY)
    }

    private var fillColor: Color {
        switch display.fill {
        case .selected:
            return Theme.selectedFill
        case .sameDigit:
            return Theme.sameDigitFill
        case .peer:
            return Theme.peerFill
        case .none:
            return Color.clear
        }
    }

    private var digitColor: Color {
        if display.isError {
            return Color.red
        }
        switch display.style {
        case .given:
            return Color.primary
        case .user:
            return Color.accentColor
        case .hinted:
            return Color.accentColor.opacity(0.75)
        }
    }

    private var accessibilityText: String {
        return S.cellLabel(row: display.row, col: display.col, value: Int(display.value), notes: display.noteDigits)
    }
}

/// 3x3 pencil marks. Killer: kept inside the dashed outline; in the cell that carries the cage sum
/// the grid starts below the sum (rows squeezed, digits shrunk only as much as needed) so they never overlap.
struct NotesView: View {
    let notes: UInt16
    let accentDigit: UInt8
    let side: CGFloat
    let isKiller: Bool
    let hasCageSum: Bool
    let bold: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let inset: CGFloat = isKiller ? CageLabelMetrics.dashInset(side) + 1.5 : side * 0.06
        let top: CGFloat = (isKiller && hasCageSum) ? max(inset, CageLabelMetrics.bottom(side)) : inset
        let width: CGFloat = max(1, side - 2 * inset)
        let height: CGFloat = max(1, side - top - inset)
        let cellWidth: CGFloat = width / 3
        let cellHeight: CGFloat = height / 3
        let regularRow: CGFloat = max(1, side - 2 * inset) / 3
        let fontSize: CGFloat = min(regularRow * 0.92, cellHeight * 1.15, cellWidth * 1.1)
        let color: Color = Theme.noteText(dark: colorScheme == ColorScheme.dark)
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { c in
                        noteMark(r * 3 + c + 1, fontSize: fontSize, color: color)
                            .frame(width: cellWidth, height: cellHeight)
                    }
                }
            }
        }
        .padding(.top, top)
        .padding(.leading, inset)
        .frame(width: side, height: side, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func noteMark(_ digit: Int, fontSize: CGFloat, color: Color) -> some View {
        let bit: UInt16 = UInt16(1) << UInt16(digit - 1)
        if notes & bit != 0 {
            let accented: Bool = Int(accentDigit) == digit
            let weight: Font.Weight = (accented || bold) ? Font.Weight.bold : Font.Weight.regular
            Text(verbatim: String(digit))
                .font(.system(size: fontSize, weight: weight, design: .rounded))
                .foregroundStyle(accented ? Color.accentColor : color)
                .lineLimit(1)
                .fixedSize()
        } else {
            Color.clear
        }
    }
}
