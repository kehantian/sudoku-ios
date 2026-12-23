import SwiftUI
import SudokuCore

/// A technique lesson's practice card (teach E4c, KT Q2): the board of the real step, read-only, drawn by
/// `ExplainBoardView`, under a 9 x 9 grid of transparent cell buttons (`practice_cell_<0…80>`, row-major). The player
/// taps the cells the card asks for; found cells get the selected fill, a wrong tap the wrong fill until the next tap.
/// A tap fades the board to its new fills in 0.22 s, with the layers of 讲解 (polish P11, B12).
/// State lives in `LessonModel` (`LessonPractice`, never saved).
struct PracticeBoardView: View {
    let practice: LessonPractice
    let scene: ExplainScene
    /// Side of the whole board.
    let side: CGFloat
    let tap: (Int) -> Void
    /// The puzzle's cages (teach E5b: killer practice boards draw outlines and sums as the explain board does, read
    /// only); [] for classic.
    var cages: [Cage] = []
    /// `BoardMotion.isOn`; off, a tap shows at once.
    var motion: Bool = false

    var body: some View {
        let cell: CGFloat = floor(side / 9 * 2) / 2
        let total: CGFloat = cell * 9
        ZStack(alignment: .topLeading) {
            ExplainStageView(board: ExplainStageBoard.explain(scene), motion: motion) { (layer: ExplainStage.Layer) in
                if case .explain(let shown) = layer.board {
                    ExplainBoardView(scene: shown, cages: cages, cageOf: BoardAnimationView.cageOwners(cages),
                                     isKiller: !cages.isEmpty, boardSide: side)
                        .stageFade(layer)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(0..<9, id: \.self) { (row: Int) in
                    PracticeRow(practice: practice, row: row, cell: cell, tap: tap)
                }
            }
        }
        .frame(width: total, height: total)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practice_board")
    }

    /// Status line under the board: start, wrong tap, partly found, done (KT's four texts).
    static func status(_ practice: LessonPractice) -> String {
        if practice.isDone {
            return S.practiceDone
        }
        if practice.lastMiss != nil {
            return S.practiceWrong
        }
        if practice.found.isEmpty {
            return S.practiceStart
        }
        return S.practicePartial(practice.remaining)
    }

    /// What the board draws: the board before the step without the answer; 区块 / X翼 / 每组都有的数 show the digit's
    /// candidates in the accent colour, 数对 every empty cell's candidates, 两个笼子抢数 the candidates of its two
    /// outlined cages, 唯余 and the other killer goals digits only. Found cells: selected fill; the last
    /// wrong tap: wrong fill.
    static func scene(_ practice: LessonPractice, puzzle: Puzzle) -> ExplainScene {
        let board: BoardSnapshot = practice.board
        let givens: [Bool] = BoardFigures.givenFlags(puzzle)
        var scene: ExplainScene = ExplainScene.plain(values: board.values, givens: givens, wrong: [], wrongValues: [])
        let bit: UInt16 = Board.bit(practice.digit)
        var clashCells: Set<Int> = []
        for k in practice.outlined where k >= 0 && k < puzzle.cages.count {
            clashCells.formUnion(puzzle.cages[k].cells)
        }
        for i in 0..<min(81, scene.cells.count) where i < board.values.count && board.values[i] == 0 {
            let candidates: UInt16 = i < board.candidates.count ? board.candidates[i] : 0
            switch practice.goal {
            case .nakedSingle:
                break
            case .nakedPairRow:
                scene.cells[i].candidates = candidates
            case .pointingLine, .xWingRows:
                if candidates & bit != 0 {
                    scene.cells[i].candidates = bit
                    scene.cells[i].kept = bit
                }
            case .innieCell, .cageEliminations, .pairCells:
                // Killer (teach E5b, E6; COPY-E5-E6-FINAL §6): values, cage outlines and sums only, no candidates.
                break
            case .cageLockCells:
                // 每组都有的数 (teach E6, §6.4): the digit's candidates in the accent colour, as 区块.
                if candidates & bit != 0 {
                    scene.cells[i].candidates = bit
                    scene.cells[i].kept = bit
                }
            case .cageClashCells:
                // 两个笼子抢数 (teach E6, §6.5): every candidate of the two outlined cages' empty cells.
                if clashCells.contains(i) {
                    scene.cells[i].candidates = candidates
                }
            }
        }
        scene.outlined = practice.outlined
        if practice.goal == LessonPracticeGoal.cageClashCells {
            // The explain board's two styles (FINAL §5.3): the changed cage solid, the other cage dashed.
            scene.splitClashOutlines()
        }
        for c in practice.found where c >= 0 && c < scene.cells.count {
            scene.cells[c].fill = ExplainFill.target
        }
        if let miss = practice.lastMiss, miss >= 0, miss < scene.cells.count {
            scene.cells[miss].fill = ExplainFill.wrong
        }
        scene.spoken = practice.found.sorted()
        return scene
    }
}

/// One row of transparent cell buttons over the practice board.
struct PracticeRow: View {
    let practice: LessonPractice
    let row: Int
    let cell: CGFloat
    let tap: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<9, id: \.self) { (column: Int) in
                cellButton(row * 9 + column)
            }
        }
    }

    private func cellButton(_ index: Int) -> some View {
        let values: [UInt8] = practice.board.values
        let value: UInt8 = index < values.count ? values[index] : 0
        let found: Bool = practice.found.contains(index)
        return Button {
            tap(index)
        } label: {
            Rectangle()
                .fill(Color.primary.opacity(0.001))
                .frame(width: cell, height: cell)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.practiceCellLabel(index, value: value, found: found))
        .accessibilityAddTraits(found ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityIdentifier("practice_cell_\(index)")
    }
}
