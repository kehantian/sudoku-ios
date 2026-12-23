import SwiftUI
import SudokuCore

/// The minefield board (plan §5.4): 81 cell buttons (`cell_<r>_<c>`) over the classic board background, the grid
/// lines of `BoardOverlay` (no cages) and the shared unit-sweep layer. Same frame, corner radius and outline as
/// `BoardView`, so the board reads as the "九珠" sudoku board with numbers, beads and rings in it.
struct MineBoardView: View {
    let model: GameModel
    /// Side of the board alone (`GameMetrics.boardSide`).
    let boardSide: CGFloat
    let highlightErrors: Bool
    /// Cells flashed by the idle hint (`HintFlashLayer`, as in `BoardView`); [] builds no layer.
    var flash: [Int] = []
    /// The flash fill's opacity (`HintFlashSequence.level`).
    var flashLevel: Double = HintFlashSequence.restLevel
    /// Active unit sweeps (D35); [] builds no layer.
    var sweeps: [UnitSweep] = []
    var sweepUniform: Bool = false
    var motion: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let side: CGFloat = floor(boardSide / 9 * 2) / 2
        let total: CGFloat = side * 9
        let displays: [MineCellDisplay] = model.mineDisplays(highlightErrors: highlightErrors)
        let dark: Bool = colorScheme == ColorScheme.dark
        ZStack(alignment: .topLeading) {
            Theme.boardBackground
            VStack(spacing: 0) {
                ForEach(0..<9, id: \.self) { (r: Int) in
                    HStack(spacing: 0) {
                        ForEach(0..<9, id: \.self) { (c: Int) in
                            cellView(displays, index: r * 9 + c, side: side)
                        }
                    }
                }
            }
            BoardOverlay(cages: [], cageOf: [], side: side, dark: dark)
                .frame(width: total, height: total)
            if !sweeps.isEmpty {
                UnitSweepLayer(sweeps: sweeps, uniform: sweepUniform)
                    .frame(width: total, height: total)
            }
            if !flash.isEmpty {
                HintFlashLayer(cells: flash, side: side, level: flashLevel)
                    .frame(width: total, height: total)
            }
        }
        .frame(width: total, height: total)
        .clipShape(RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous)
                .strokeBorder(Theme.boxLine, lineWidth: 2)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("board")
    }

    @ViewBuilder
    private func cellView(_ displays: [MineCellDisplay], index: Int, side: CGFloat) -> some View {
        if index < displays.count {
            MineCellView(display: displays[index], side: side, model: model, motion: motion)
        } else {
            Color.clear.frame(width: side, height: side)
        }
    }
}

/// The board block of the minefield game (plan §5.3, §5.5): the column rail above the board, the row rail on its left
/// and the board. Its side is `GameMetrics.boardBlock` (board + rails); a clear corner fills the top-left.
struct MineBoardBlock: View {
    let model: GameModel
    let boardSide: CGFloat
    let rails: CGFloat
    let highlightErrors: Bool
    /// The idle hint's flash, passed on to the board (cell indices, so the rails do not shift it).
    var flash: [Int] = []
    var flashLevel: Double = HintFlashSequence.restLevel
    var sweeps: [UnitSweep] = []
    var sweepUniform: Bool = false
    var motion: Bool = false
    /// On an `ExplainStage`: the opacity of the 9 × 9 board while it fades in as 讲解 closes.
    var gridOpacity: Double = 1
    /// On an `ExplainStage`: false once 讲解 has taken over (`stageRail`).
    var showsRails: Bool = true

    var body: some View {
        let cell: CGFloat = floor(boardSide / 9 * 2) / 2
        let counts: [MineUnitCount] = model.mineUnitCounts
        let rowCounts: [MineUnitCount] = MineBoardBlock.slice(counts, 0)
        let columnCounts: [MineUnitCount] = MineBoardBlock.slice(counts, 9)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: rails, height: rails)
                MineRail(rows: false, counts: columnCounts, cell: cell, thickness: rails,
                         highlightErrors: highlightErrors, motion: motion)
                    .stageRail(shown: showsRails)
            }
            HStack(alignment: .top, spacing: 0) {
                MineRail(rows: true, counts: rowCounts, cell: cell, thickness: rails,
                         highlightErrors: highlightErrors, motion: motion)
                    .stageRail(shown: showsRails)
                MineBoardView(model: model, boardSide: boardSide, highlightErrors: highlightErrors, flash: flash,
                              flashLevel: flashLevel, sweeps: sweeps, sweepUniform: sweepUniform, motion: motion)
                    .opacity(gridOpacity)
            }
        }
        .frame(width: cell * 9 + rails, height: cell * 9 + rails, alignment: .topLeading)
    }

    /// Nine counts starting at `start` (0 rows, 9 columns, 18 boxes); zeros when the list is short.
    static func slice(_ counts: [MineUnitCount], _ start: Int) -> [MineUnitCount] {
        var out: [MineUnitCount] = []
        for k in start..<(start + 9) {
            out.append(k < counts.count ? counts[k] : MineUnitCount(marked: 0, n: 0))
        }
        return out
    }
}
