import SwiftUI
import SudokuCore

/// The minefield board (plan §5.4): 81 cell buttons (`cell_<r>_<c>`) over the classic board background, the grid
/// lines of `BoardOverlay` (no cages) and the shared unit-sweep layer. Same frame, corner radius and outline as
/// `BoardView`, so the board reads as the "九珠" sudoku board with numbers, beads and rings in it. Its rails (`MineRails`)
/// are not part of it: `GameContent.boardSlot` draws one pair beside the game board and every card of 讲解.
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
            MineCellView(display: displays[index], side: side, model: model, motion: motion,
                         wave: model.cascade?.delay(of: index))
        } else {
            Color.clear.frame(width: side, height: side)
        }
    }
}
