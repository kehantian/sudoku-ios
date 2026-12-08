import SwiftUI
import SudokuCore

/// The 4 x 4 board of 换个样子 card 0 (`sym4`), the visionOS counterpart of iOS `SymmetryExerciseView`
/// (learn-infinite plan v2 §4.3, slice S5), inside the 440 pt figure square: the board (the mini board's size, read
/// only) and one row of move keys 「换行」 「换列」 「镜像」 (60 pt high). Each key moves the whole board, which stays a
/// sudoku; the rows, columns or diagonal of the last move are tinted. As on the mini exercise (S4), the status line
/// and 「重来」 sit in the 60 pt row under the square (`VisionLessonStatusRow`, `sym_status` / `sym_reset`, owned by
/// `VisionLessonView`). The state lives in the shared `LessonModel` (`SymmetryExercise`, never saved).
struct VisionSymmetryExerciseView: View {
    let exercise: SymmetryExercise
    /// Side of the figure square.
    let side: CGFloat
    let apply: (SymmetryMove) -> Void

    /// 「点一个键，看看棋盘怎么变。」 / 「变了样，还是一个数独。」 (iOS `SymmetryExerciseView.status`).
    static func status(_ exercise: SymmetryExercise) -> String {
        return exercise.isChanged ? S.symmetryChanged : S.symmetryStart
    }

    /// `sym_key_swap_rows`, `sym_key_swap_columns`, `sym_key_mirror` (the iOS identifiers).
    static func identifier(_ move: SymmetryMove) -> String {
        switch move {
        case .swapRows:
            return "sym_key_swap_rows"
        case .swapColumns:
            return "sym_key_swap_columns"
        case .mirror:
            return "sym_key_mirror"
        }
    }

    /// The cell `index` of a `size` x `size` board was touched by `move`: a swapped row or column, or (mirror) the
    /// diagonal the board turned around (iOS `SymmetryBoardGrid.isMoved`).
    static func isMoved(_ index: Int, size: Int, move: SymmetryMove?) -> Bool {
        let n: Int = max(size, 1)
        let row: Int = index / n
        let column: Int = index % n
        let lines: [Int] = SymmetryExercise.swappedLines
        guard let shown = move else { return false }
        switch shown {
        case .swapRows:
            return lines.contains(row)
        case .swapColumns:
            return lines.contains(column)
        case .mirror:
            return row == column
        }
    }

    var body: some View {
        let board: CGFloat = VisionMiniExerciseView.boardSide(side)
        VStack(spacing: VisionMiniExerciseView.gap) {
            VisionSymmetryBoardGrid(exercise: exercise, side: board)
            keys(width: board)
        }
        .frame(width: side, height: side, alignment: Alignment.top)
    }

    private func keys(width: CGFloat) -> some View {
        let moves: [SymmetryMove] = SymmetryMove.allCases
        let count: CGFloat = CGFloat(max(moves.count, 1))
        let keyWidth: CGFloat = max(60, floor((width - VisionMiniExerciseView.keySpacing * (count - 1)) / count))
        return HStack(spacing: VisionMiniExerciseView.keySpacing) {
            ForEach(moves, id: \.self) { (move: SymmetryMove) in
                Button {
                    apply(move)
                } label: {
                    Text(verbatim: S.symmetryKey(move))
                        .font(.headline)
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                        .frame(width: keyWidth, height: VisionMiniExerciseView.keyHeight)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.10)))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
                .hoverEffect(.highlight)
                .accessibilityLabel(S.symmetryKeyLabel(move))
                .accessibilityIdentifier(VisionSymmetryExerciseView.identifier(move))
            }
        }
    }
}

/// The 4 x 4 cells (read only), the grid lines with 2 x 2 boxes (`VisionMiniBoardGrid.drawLines`) and the tint of
/// the last move, in the lesson figure palette (iOS `SymmetryBoardGrid`).
struct VisionSymmetryBoardGrid: View {
    let exercise: SymmetryExercise
    let side: CGFloat

    var body: some View {
        let n: Int = max(exercise.size, 1)
        let cell: CGFloat = VisionMiniExerciseView.cellSide(side, size: n)
        let total: CGFloat = cell * CGFloat(n)
        let rowsPerBox: Int = exercise.boxRows
        let columnsPerBox: Int = exercise.boxColumns
        ZStack(alignment: .topLeading) {
            VisionLearnPalette.board
            VStack(spacing: 0) {
                ForEach(0..<n, id: \.self) { (row: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<n, id: \.self) { (column: Int) in
                            cellView(row * n + column, size: cell)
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
        .accessibilityIdentifier("sym_board")
    }

    private func cellView(_ index: Int, size: CGFloat) -> some View {
        let value: UInt8 = index < exercise.values.count ? exercise.values[index] : 0
        let n: Int = max(exercise.size, 1)
        let moved: Bool = VisionSymmetryExerciseView.isMoved(index, size: n, move: exercise.lastMove)
        let tint: Color = moved ? (VisionLearnPalette.fill(ExplainFill.target) ?? Color.clear) : Color.clear
        return ZStack {
            Rectangle()
                .fill(tint)
            if value != 0 {
                Text(verbatim: String(value))
                    .font(Font.system(size: size * 0.5, weight: Font.Weight.medium, design: Font.Design.rounded))
                    .foregroundStyle(moved ? VisionLearnPalette.entered : VisionLearnPalette.given)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.miniCellLabel(row: index / n + 1, column: index % n + 1, value: value,
                                             repeated: false))
        .accessibilityIdentifier("sym_cell_\(index)")
    }
}
