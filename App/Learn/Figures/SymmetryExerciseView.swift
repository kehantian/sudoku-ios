import SwiftUI
import SudokuCore

/// The 4 x 4 board of 换个样子 card 1 (teach E5c, COPY-E5-E6-FINAL §4.4), inside the figure square: the board (the
/// mini board's size), a key row 「换行」 「换列」 「镜像」 「重来」 and a one-line status. The cells are not tappable;
/// each key moves the whole board, which stays a sudoku. The rows, columns or diagonal of the last move are tinted.
/// State lives in `LessonModel` (never saved).
struct SymmetryExerciseView: View {
    let exercise: SymmetryExercise
    /// Side of the figure square.
    let side: CGFloat
    /// `BoardMotion.isOn`: digits land and tints glide, as on the game board (polish P11, B12).
    var motion: Bool = false
    let apply: (SymmetryMove) -> Void
    let reset: () -> Void

    var body: some View {
        let board: CGFloat = MiniExerciseView.boardSide(side)
        let status: String = SymmetryExerciseView.status(exercise)
        VStack(spacing: MiniExerciseView.gap) {
            SymmetryBoardGrid(exercise: exercise, side: board, motion: motion)
            keys(width: min(side - 16, board * 1.25))
            Text(verbatim: status)
                .font(.subheadline)
                .foregroundStyle(exercise.isChanged ? Color.accentColor : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .accessibilityLabel(status)
                .accessibilityIdentifier("sym_status")
                .onChange(of: status) { (_: String, now: String) in
                    MiniExerciseView.announce(now)
                }
        }
        .frame(width: side, height: side)
    }

    /// 「点一个键，看看棋盘怎么变。」 / 「变了样，还是一个数独。」
    static func status(_ exercise: SymmetryExercise) -> String {
        return exercise.isChanged ? S.symmetryChanged : S.symmetryStart
    }

    /// `sym_key_swap_rows`, `sym_key_swap_columns`, `sym_key_mirror`.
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

    private func keys(width: CGFloat) -> some View {
        let moves: [SymmetryMove] = SymmetryMove.allCases
        let count: CGFloat = CGFloat(moves.count + 1)
        let keyWidth: CGFloat = max(44, floor((width - MiniExerciseView.keySpacing * (count - 1)) / count))
        return GlassGroup(spacing: MiniExerciseView.keySpacing) {
            HStack(spacing: MiniExerciseView.keySpacing) {
                ForEach(moves, id: \.self) { (move: SymmetryMove) in
                    MiniKey(title: S.symmetryKey(move), label: S.symmetryKeyLabel(move),
                            identifier: SymmetryExerciseView.identifier(move), width: keyWidth, accent: false) {
                        apply(move)
                    }
                }
                MiniKey(title: S.miniReset, label: S.miniReset, identifier: "sym_reset", width: keyWidth,
                        accent: false) {
                    reset()
                }
            }
        }
    }
}

/// The 4 x 4 cells (read-only), the grid lines with 2 x 2 boxes, and the tint of the last move.
struct SymmetryBoardGrid: View {
    let exercise: SymmetryExercise
    let side: CGFloat
    var motion: Bool = false

    var body: some View {
        let n: Int = max(exercise.size, 1)
        let cell: CGFloat = floor(side / CGFloat(n) * 2) / 2
        let total: CGFloat = cell * CGFloat(n)
        ZStack(alignment: .topLeading) {
            Theme.boardBackground
            VStack(spacing: 0) {
                ForEach(0..<n, id: \.self) { (row: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<n, id: \.self) { (column: Int) in
                            cellView(row * n + column, size: cell)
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
        .accessibilityIdentifier("sym_board")
    }

    /// The cell was touched by the last move: a swapped row or column, or (mirror) the diagonal it turned around.
    private func isMoved(_ index: Int) -> Bool {
        let n: Int = max(exercise.size, 1)
        let row: Int = index / n
        let column: Int = index % n
        let lines: [Int] = SymmetryExercise.swappedLines
        guard let move = exercise.lastMove else { return false }
        switch move {
        case .swapRows:
            return lines.contains(row)
        case .swapColumns:
            return lines.contains(column)
        case .mirror:
            return row == column
        }
    }

    private func cellView(_ index: Int, size: CGFloat) -> some View {
        let value: UInt8 = index < exercise.values.count ? exercise.values[index] : 0
        let moved: Bool = isMoved(index)
        let n: Int = max(exercise.size, 1)
        return ZStack {
            Rectangle()
                .fill(moved ? Theme.selectedFill : Color.clear)
                .animation(BoardMotion.fillAnimation(motion), value: moved)
            MiniDigit(value: value, side: size, motion: motion) {
                Text(verbatim: String(value))
                    .font(Font.system(size: size * 0.5, weight: Font.Weight.medium, design: Font.Design.rounded))
                    .foregroundStyle(moved ? Color.accentColor : Color.primary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.miniCellLabel(row: index / n + 1, column: index % n + 1, value: value,
                                             repeated: false))
        .accessibilityIdentifier("sym_cell_\(index)")
    }
}
