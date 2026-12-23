import SwiftUI
import UIKit
import SudokuCore

/// The 4 x 4 board of 数独是什么 card 5 (teach E4c, PLAN-e4 §9.3), inside the figure square: the board (about 72 % of
/// the side), a key row 1–4 + 「重来」, and a one-line status. Cells are buttons (no Canvas hit-testing): tap a cell,
/// then a key; the same digit again clears the cell. State lives in `LessonModel` (never saved).
struct MiniExerciseView: View {
    let exercise: LatinExercise
    let selected: Int?
    /// Side of the figure square.
    let side: CGFloat
    /// `BoardMotion.isOn`: digits land and fills glide, as on the game board (polish P11, B12).
    var motion: Bool = false
    let select: (Int) -> Void
    let enter: (Int) -> Void
    let reset: () -> Void

    static let keyHeight: CGFloat = 48
    static let keySpacing: CGFloat = 8
    static let gap: CGFloat = 10

    /// Side of the small board: 72 % of the square, leaving room for the keys and the status.
    static func boardSide(_ side: CGFloat) -> CGFloat {
        let room: CGFloat = side - keyHeight - 2 * gap - 34
        return GameMetrics.snap(max(120, min(side * 0.72, room)))
    }

    var body: some View {
        let board: CGFloat = MiniExerciseView.boardSide(side)
        let status: String = MiniExerciseView.status(exercise)
        VStack(spacing: MiniExerciseView.gap) {
            MiniBoardGrid(exercise: exercise, selected: selected, side: board, motion: motion, select: select)
            keys(width: board)
            Text(verbatim: status)
                .font(.subheadline)
                .foregroundStyle(exercise.isSolved ? Color.accentColor : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .accessibilityLabel(status)
                .accessibilityIdentifier("mini_status")
                .onChange(of: status) { (_: String, now: String) in
                    MiniExerciseView.announce(now)
                }
        }
        .frame(width: side, height: side)
    }

    /// 「点一个空格，再点数字。」 / 「同一行有两个 3。」 / 「填好了。」
    static func status(_ exercise: LatinExercise) -> String {
        if let conflict = exercise.firstConflict {
            return S.miniConflict(house: conflict.house, digit: conflict.digit)
        }
        if exercise.isSolved {
            return S.miniSolved
        }
        return S.miniStart
    }

    static func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: UIAccessibility.Notification.announcement, argument: text)
    }

    private func keys(width: CGFloat) -> some View {
        let count: CGFloat = CGFloat(exercise.size + 1)
        let keyWidth: CGFloat = max(36, floor((width - MiniExerciseView.keySpacing * (count - 1)) / count))
        return GlassGroup(spacing: MiniExerciseView.keySpacing) {
            HStack(spacing: MiniExerciseView.keySpacing) {
                ForEach(1...max(exercise.size, 1), id: \.self) { (digit: Int) in
                    MiniKey(title: String(digit), label: S.miniKeyLabel(digit), identifier: "mini_key_\(digit)",
                            width: keyWidth, accent: true) {
                        enter(digit)
                    }
                }
                MiniKey(title: S.miniReset, label: S.miniReset, identifier: "mini_reset", width: keyWidth,
                        accent: false) {
                    reset()
                }
            }
        }
    }
}

/// One key of the mini board (the number pad's glass key, a text label).
struct MiniKey: View {
    let title: String
    let label: String
    let identifier: String
    let width: CGFloat
    let accent: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(accent ? Font.system(size: 24, weight: Font.Weight.medium, design: Font.Design.rounded)
                      : Font.subheadline.weight(Font.Weight.semibold))
                .foregroundStyle(accent ? Color.accentColor : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: width, height: MiniExerciseView.keyHeight)
                .contentShape(Rectangle())
                .glassKey(cornerRadius: 14, enabled: isEnabled)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// The 4 x 4 cells as buttons, with thin lines between cells and box lines between the 2 x 2 boxes.
struct MiniBoardGrid: View {
    let exercise: LatinExercise
    let selected: Int?
    let side: CGFloat
    var motion: Bool = false
    let select: (Int) -> Void

    var body: some View {
        let n: Int = max(exercise.size, 1)
        let cell: CGFloat = floor(side / CGFloat(n) * 2) / 2
        let total: CGFloat = cell * CGFloat(n)
        let conflicts: Set<Int> = Set(exercise.conflicts)
        let solved: Bool = exercise.isSolved
        ZStack(alignment: .topLeading) {
            Theme.boardBackground
            VStack(spacing: 0) {
                ForEach(0..<n, id: \.self) { (row: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<n, id: \.self) { (column: Int) in
                            cellButton(row * n + column, size: cell, conflicts: conflicts, solved: solved)
                        }
                    }
                }
            }
            MiniGridLines(size: n, boxRows: exercise.boxRows, boxColumns: exercise.boxColumns, cell: cell)
                .frame(width: total, height: total)
                .allowsHitTesting(false)
        }
        .frame(width: total, height: total)
        .clipShape(RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous)
                .strokeBorder(Theme.boxLine, lineWidth: 2)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mini_board")
    }

    private func cellButton(_ index: Int, size: CGFloat, conflicts: Set<Int>, solved: Bool) -> some View {
        let value: UInt8 = index < exercise.values.count ? exercise.values[index] : 0
        let given: Bool = exercise.isGiven(index)
        let repeated: Bool = conflicts.contains(index)
        let isSelected: Bool = selected == index
        let fill: Color = repeated ? Theme.explainWrongFill : (isSelected ? Theme.selectedFill : Color.clear)
        // Every repeated digit is red, givens included (they keep their semibold weight).
        let color: Color = repeated ? Color.red : ((given && !solved) ? Color.primary : Color.accentColor)
        let n: Int = max(exercise.size, 1)
        return Button {
            select(index)
        } label: {
            ZStack {
                Rectangle()
                    .fill(fill)
                    .animation(BoardMotion.fillAnimation(motion), value: repeated ? 2 : (isSelected ? 1 : 0))
                MiniDigit(value: value, side: size, motion: motion) {
                    Text(verbatim: String(value))
                        .font(Font.system(size: size * 0.5, weight: given ? Font.Weight.semibold : Font.Weight.medium,
                                          design: Font.Design.rounded))
                        .foregroundStyle(color)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.miniCellLabel(row: index / n + 1, column: index % n + 1, value: value,
                                             repeated: repeated))
        .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityIdentifier("mini_cell_\(index)")
    }
}

/// The digit of a cell of a small board. It lands and leaves as on the game board (`CellView`): a new view per value.
struct MiniDigit<Digit: View>: View {
    let value: UInt8
    let side: CGFloat
    let motion: Bool
    private let digit: Digit

    init(value: UInt8, side: CGFloat, motion: Bool, @ViewBuilder digit: () -> Digit) {
        self.value = value
        self.side = side
        self.motion = motion
        self.digit = digit()
    }

    var body: some View {
        ZStack {
            if value != 0 {
                digit
                    .id(value)
                    .transition(BoardMotion.digitTransition(motion))
            }
        }
        .frame(width: side, height: side)
        .animation(BoardMotion.digitAnimation(motion), value: value)
    }
}

/// Grid lines of the small board: thin between cells, thick between boxes (the outer border is the overlay).
struct MiniGridLines: View {
    let size: Int
    let boxRows: Int
    let boxColumns: Int
    let cell: CGFloat

    var body: some View {
        let n: Int = size
        let rowsPerBox: Int = boxRows
        let columnsPerBox: Int = boxColumns
        let step: CGFloat = cell
        Canvas { context, _ in
            MiniGridLines.draw(in: &context, size: n, boxRows: rowsPerBox, boxColumns: columnsPerBox, cell: step)
        }
    }

    nonisolated static func draw(in context: inout GraphicsContext, size: Int, boxRows: Int, boxColumns: Int,
                                 cell: CGFloat) {
        guard size > 1 else { return }
        let total: CGFloat = cell * CGFloat(size)
        var thin = Path()
        var thick = Path()
        for k in 1..<size {
            let at: CGFloat = CGFloat(k) * cell
            var vertical = Path()
            vertical.move(to: CGPoint(x: at, y: 0))
            vertical.addLine(to: CGPoint(x: at, y: total))
            var horizontal = Path()
            horizontal.move(to: CGPoint(x: 0, y: at))
            horizontal.addLine(to: CGPoint(x: total, y: at))
            if boxColumns > 0 && k % boxColumns == 0 {
                thick.addPath(vertical)
            } else {
                thin.addPath(vertical)
            }
            if boxRows > 0 && k % boxRows == 0 {
                thick.addPath(horizontal)
            } else {
                thin.addPath(horizontal)
            }
        }
        context.stroke(thin, with: GraphicsContext.Shading.color(Theme.thinLine), lineWidth: 1)
        context.stroke(thick, with: GraphicsContext.Shading.color(Theme.boxLine), lineWidth: 2)
    }
}
