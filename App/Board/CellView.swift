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
    /// Killer: the sum of this cell's cage, for VoiceOver (every cell of the cage says it); nil in Classic.
    let cageSum: Int?
    let model: GameModel
    /// Board micro-motion (`BoardMotion.isOn`); false = every change shows at once, as before.
    var motion: Bool = false
    /// 「自动笔记」 changed this cell with the last move: seconds it waits (`BoardCascade.delay`); nil = it did not.
    var wave: Double? = nil

    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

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
            // A1-3: the highlight cross-fades instead of snapping.
            Rectangle()
                .fill(fillColor)
                .animation(BoardMotion.fillAnimation(motion), value: display.fill)
            // A1-1: the digit is a new view per value, so a placed digit lands (scale + opacity) and an erased or
            // undone one fades.
            ZStack {
                if display.value != 0 {
                    digit
                        .id(display.value)
                        .transition(BoardMotion.digitTransition(motion))
                }
            }
            .frame(width: side, height: side)
            .animation(BoardMotion.digitAnimation(motion), value: display.value)
            // Notes have their own container and animation, both keyed by the digit: notes that come back where a
            // digit leaves (erase, undo) fade in after the digit's fade, so the glyphs never overlap (follow-up
            // F1). A note toggle does not change the digit, so it carries no animation and shows at once; notes
            // leave at once. Motion off: no animation, identity transition, as before.
            // The notes of 「自动笔记」 fade in when the wave reaches the cell. The next move ends the wave (`wave` is
            // nil again), so its undo and the notes the player adds by hand show at once.
            ZStack {
                if display.value == 0 && display.notes != 0 {
                    NotesView(notes: display.notes, accentDigit: display.accentDigit, side: side,
                              isKiller: isKiller, hasCageSum: hasCageSum,
                              bold: legibilityWeight == LegibilityWeight.bold)
                        .transition(BoardMotion.notesTransition(motion))
                }
            }
            .frame(width: side, height: side)
            .animation(BoardMotion.waveNotesAnimation(motion, delay: wave), value: wave)
            .animation(BoardMotion.notesAnimation(motion), value: display.value)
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
            .underline(CellView.underlines(display, differentiate: differentiateWithoutColor))
            .foregroundStyle(digitColor)
            .offset(y: offsetY)
    }

    /// 「不以颜色区分」 in the system settings (`differentiate`): a wrong digit is underlined as well as red (polish
    /// P10, A14). It follows the red, so 错误提示 switches both off.
    nonisolated static func underlines(_ display: CellDisplay, differentiate: Bool) -> Bool {
        return differentiate && display.isError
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
        if let sum = cageSum {
            return S.killerCellLabel(row: display.row, col: display.col, value: Int(display.value),
                                     notes: display.noteDigits, isError: display.isError, cageSum: sum)
        }
        return S.cellLabel(row: display.row, col: display.col, value: Int(display.value), notes: display.noteDigits,
                           isError: display.isError)
    }
}

/// 3x3 pencil marks. Classic: about 0.30 of the cell side. Killer: kept inside the dashed outline.
/// In the cell that carries the cage sum, the columns stay where they are in other cells and the
/// rows (with a slightly smaller font) move below the sum, so no note can overlap it.
struct NotesView: View {
    let notes: UInt16
    let accentDigit: UInt8
    let side: CGFloat
    let isKiller: Bool
    let hasCageSum: Bool
    let bold: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let layout: NotesLayout = NotesLayout.make(side: side, isKiller: isKiller, hasCageSum: hasCageSum)
        let color: Color = Theme.noteText(dark: colorScheme == ColorScheme.dark)
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { c in
                        noteMark(r * 3 + c + 1, fontSize: layout.fontSize, color: color)
                            .frame(width: layout.pitchX, height: layout.pitchY)
                    }
                }
            }
        }
        .frame(width: 3 * layout.pitchX, height: 3 * layout.pitchY)
        .position(x: layout.centerX, y: layout.centerY)
        .frame(width: side, height: side)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func noteMark(_ digit: Int, fontSize: CGFloat, color: Color) -> some View {
        let bit: UInt16 = UInt16(1) << UInt16(digit - 1)
        if notes & bit != 0 {
            let accented: Bool = Int(accentDigit) == digit
            let weight: Font.Weight = (accented || bold) ? Font.Weight.bold : Font.Weight.medium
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

/// Geometry of the notes grid inside one cell (all values in points, relative to the cell's top-left).
struct NotesLayout {
    /// Horizontal and vertical distance between neighbouring note centres.
    let pitchX: CGFloat
    let pitchY: CGFloat
    let fontSize: CGFloat
    /// Centre of the middle note (digit 5).
    let centerX: CGFloat
    let centerY: CGFloat

    static func make(side: CGFloat, isKiller: Bool, hasCageSum: Bool) -> NotesLayout {
        let s: CGFloat = max(side, 1)
        if !isKiller {
            let inset: CGFloat = s * 0.04
            let pitch: CGFloat = max(1, (s - 2 * inset) / 3)
            return NotesLayout(pitchX: pitch, pitchY: pitch, fontSize: s * 0.30,
                               centerX: s / 2, centerY: s / 2)
        }
        // Killer: same grid in every cell, just inside the dashes.
        let inset: CGFloat = CageLabelMetrics.dashInset(s) + 1.5
        let pitch: CGFloat = max(1, (s - 2 * inset) / 3)
        let font: CGFloat = pitch * 0.96
        if !hasCageSum {
            return NotesLayout(pitchX: pitch, pitchY: pitch, fontSize: font,
                               centerX: s / 2, centerY: s / 2)
        }
        // Cage-sum cell: the columns keep the normal pitch, so they line up with the neighbouring cells;
        // the three rows are squeezed between the sum patch and the inner edge of the bottom dash.
        // Note digits (measured) reach 0.39 x font above and 0.35 x font below their row centre, so
        // 2 x pitchY + 0.74 x font must fit; the font shrinks only as far as needed to keep
        // pitchY >= about 0.93 x font (1.86 + 0.74 = 2.6).
        let top: CGFloat = CageLabelMetrics.bottom(s) + 0.4
        let bottom: CGFloat = s - inset
        let available: CGFloat = max(1, bottom - top)
        let smallFont: CGFloat = min(font, available / 2.6)
        let pitchY: CGFloat = max(1, min(pitch, (available - 0.74 * smallFont) / 2))
        return NotesLayout(pitchX: pitch, pitchY: pitchY, fontSize: smallFont,
                           centerX: s / 2, centerY: (top + bottom + 0.04 * smallFont) / 2)
    }
}
