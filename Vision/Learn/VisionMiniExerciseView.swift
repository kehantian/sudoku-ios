import SwiftUI
import SudokuCore

/// The small tappable board of 数独是什么 card 5 (`rules4`; 拉丁方 `latin4` uses the same view once 数学 ships, S5),
/// the visionOS counterpart of iOS `MiniExerciseView` (learn-infinite plan v2 §4.3, slice S4), inside the 440 pt
/// figure square: the board, then a row of digit keys 1…n (60 pt high). Cells and keys are buttons (no `Canvas` hit
/// testing): tap a cell, then a key; the same digit again clears the cell. The status line and 「重来」 sit in the
/// 60 pt row under the square (`VisionLessonStatusRow`, owned by `VisionLessonView`). The state lives in the shared
/// `LessonModel` (`LatinExercise`, never saved).
struct VisionMiniExerciseView: View {
    let exercise: LatinExercise
    let selected: Int?
    /// Side of the figure square.
    let side: CGFloat
    let select: (Int) -> Void
    let enter: (Int) -> Void

    static let keyHeight: CGFloat = 60
    static let keySpacing: CGFloat = 12
    static let gap: CGFloat = 16

    /// Side of the small board: the square less the key row and the gap above it.
    static func boardSide(_ side: CGFloat) -> CGFloat {
        return max(120, floor(side - keyHeight - gap))
    }

    /// One cell's side on a board of `board` points with `size` cells a row.
    static func cellSide(_ board: CGFloat, size: Int) -> CGFloat {
        return floor(board / CGFloat(max(size, 1)) * 2) / 2
    }

    /// 「点一个空格，再点数字。」 / 「同一行有两个 3。」 / 「填好了。」 (iOS `MiniExerciseView.status`).
    static func status(_ exercise: LatinExercise) -> String {
        if let conflict = exercise.firstConflict {
            return S.miniConflict(house: conflict.house, digit: conflict.digit)
        }
        if exercise.isSolved {
            return S.miniSolved
        }
        return S.miniStart
    }

    var body: some View {
        let board: CGFloat = VisionMiniExerciseView.boardSide(side)
        VStack(spacing: VisionMiniExerciseView.gap) {
            VisionMiniBoardGrid(exercise: exercise, selected: selected, side: board, select: select)
            keys(width: board)
        }
        .frame(width: side, height: side, alignment: Alignment.top)
    }

    private func keys(width: CGFloat) -> some View {
        let n: Int = max(exercise.size, 1)
        let count: CGFloat = CGFloat(n)
        let keyWidth: CGFloat = max(60, floor((width - VisionMiniExerciseView.keySpacing * (count - 1)) / count))
        return HStack(spacing: VisionMiniExerciseView.keySpacing) {
            ForEach(1...n, id: \.self) { (digit: Int) in
                Button {
                    enter(digit)
                } label: {
                    Text(verbatim: String(digit))
                        .font(.system(size: 28, weight: Font.Weight.medium, design: Font.Design.rounded))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: keyWidth, height: VisionMiniExerciseView.keyHeight)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.10)))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
                .hoverEffect(.highlight)
                .accessibilityLabel(S.miniKeyLabel(digit))
                .accessibilityIdentifier("mini_key_\(digit)")
            }
        }
    }
}

/// The cells of the small board as buttons, over thin cell lines and thick box lines (iOS `MiniBoardGrid`, in the
/// lesson figure palette).
struct VisionMiniBoardGrid: View {
    let exercise: LatinExercise
    let selected: Int?
    let side: CGFloat
    let select: (Int) -> Void

    var body: some View {
        let n: Int = max(exercise.size, 1)
        let cell: CGFloat = VisionMiniExerciseView.cellSide(side, size: n)
        let total: CGFloat = cell * CGFloat(n)
        let conflicts: Set<Int> = Set(exercise.conflicts)
        let solved: Bool = exercise.isSolved
        let rowsPerBox: Int = exercise.boxRows
        let columnsPerBox: Int = exercise.boxColumns
        ZStack(alignment: .topLeading) {
            VisionLearnPalette.board
            VStack(spacing: 0) {
                ForEach(0..<n, id: \.self) { (row: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<n, id: \.self) { (column: Int) in
                            cellButton(row * n + column, size: cell, conflicts: conflicts, solved: solved)
                        }
                    }
                }
            }
            Canvas { context, _ in
                VisionMiniBoardGrid.drawLines(in: &context, size: n, boxRows: rowsPerBox, boxColumns: columnsPerBox,
                                              cell: cell)
            }
            .frame(width: total, height: total)
            .allowsHitTesting(false)
        }
        .frame(width: total, height: total)
        .clipShape(RoundedRectangle(cornerRadius: VisionLearnPalette.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: VisionLearnPalette.cornerRadius, style: .continuous)
                .strokeBorder(VisionLearnPalette.boxLine, lineWidth: 2)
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
        let fill: Color = VisionMiniBoardGrid.fill(repeated: repeated, selected: isSelected)
        // Every repeated digit is red, givens included (they keep their semibold weight).
        let color: Color = repeated ? VisionLearnPalette.wrongDigit
            : ((given && !solved) ? VisionLearnPalette.given : VisionLearnPalette.entered)
        let n: Int = max(exercise.size, 1)
        return Button {
            select(index)
        } label: {
            ZStack {
                Rectangle()
                    .fill(fill)
                if value != 0 {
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
        .contentShape(.hoverEffect, Rectangle())
        .hoverEffect(.highlight)
        .accessibilityLabel(S.miniCellLabel(row: index / n + 1, column: index % n + 1, value: value,
                                             repeated: repeated))
        .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityIdentifier("mini_cell_\(index)")
    }

    /// A cell's explain role: repeated → wrong, selected → target, else none.
    static func fillRole(repeated: Bool, selected: Bool) -> ExplainFill {
        if repeated {
            return ExplainFill.wrong
        }
        if selected {
            return ExplainFill.target
        }
        return ExplainFill.none
    }

    /// The colour of that role (`VisionLearnPalette.fill`), clear for none.
    static func fill(repeated: Bool, selected: Bool) -> Color {
        let role: ExplainFill = VisionMiniBoardGrid.fillRole(repeated: repeated, selected: selected)
        return VisionLearnPalette.fill(role) ?? Color.clear
    }

    /// Thin lines between cells, thick lines between boxes (iOS `MiniGridLines.draw`; the outer border is the
    /// overlay). A board without boxes (`boxRows` / `boxColumns` 0) has thin lines only.
    nonisolated static func drawLines(in context: inout GraphicsContext, size: Int, boxRows: Int, boxColumns: Int,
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
        context.stroke(thin, with: GraphicsContext.Shading.color(VisionLearnPalette.cellLine), lineWidth: 1)
        context.stroke(thick, with: GraphicsContext.Shading.color(VisionLearnPalette.boxLine), lineWidth: 2)
    }
}
