import SwiftUI
import SudokuCore

/// 81 cell buttons plus the Canvas overlay (grid lines, killer cages) and the outline of the selected cage.
struct BoardView: View {
    let model: GameModel
    /// Side of the whole board.
    let boardSide: CGFloat
    let highlightErrors: Bool
    /// Cells of the idle hint that flash (APP-18, `HintFlashLayer`); [] builds no layer, so the board renders exactly
    /// as before.
    var flash: [Int] = []
    /// The flash's fill level now (`HintFlashSequence.level`, run by `GameContent` so a rotation never restarts the
    /// pulses, APP-18 re-review 2 F1); unused without `flash`.
    var flashLevel: Double = HintFlashSequence.restLevel
    /// Active unit sweeps (improvement plan A1-2, `UnitSweepLayer`); [] builds no layer.
    var sweeps: [UnitSweep] = []
    /// Reduce Motion: the sweep is one uniform fade.
    var sweepUniform: Bool = false
    /// Board micro-motion for the cells (`BoardMotion.isOn`); false = the board renders and changes exactly as before.
    var motion: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let side: CGFloat = floor(boardSide / 9 * 2) / 2
        let total: CGFloat = side * 9
        let displays: [CellDisplay] = model.displays(highlightErrors: highlightErrors)
        let killer: Bool = model.isKiller
        let dark: Bool = colorScheme == ColorScheme.dark
        let cages: [Cage] = model.state.puzzle.cages
        let sumCells: [Bool] = killer ? CageLabelMetrics.labelFlags(cages) : []
        ZStack(alignment: .topLeading) {
            Theme.boardBackground
            VStack(spacing: 0) {
                ForEach(0..<9, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<9, id: \.self) { c in
                            cellView(displays, index: r * 9 + c, side: side, killer: killer, sumCells: sumCells)
                        }
                    }
                }
            }
            BoardOverlay(cages: cages, cageOf: model.cageOf, side: side, dark: dark, finished: model.finishedCages,
                         motion: motion)
                .frame(width: total, height: total)
            if killer {
                CageFocusLayer(cages: cages, focus: model.selectedCage, side: side, motion: motion)
                    .frame(width: total, height: total)
            }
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
    private func cellView(_ displays: [CellDisplay], index: Int, side: CGFloat, killer: Bool,
                          sumCells: [Bool]) -> some View {
        if index < displays.count {
            let hasSum: Bool = index < sumCells.count && sumCells[index]
            CellView(display: displays[index], side: side, isKiller: killer, hasCageSum: hasSum,
                     cageSum: BoardView.cageSum(of: index, cages: model.state.puzzle.cages, cageOf: model.cageOf),
                     model: model, motion: motion, wave: model.cascade?.delay(of: index))
        } else {
            Color.clear.frame(width: side, height: side)
        }
    }

    /// The sum of the cage that holds `cell`; nil without one (Classic).
    nonisolated static func cageSum(of cell: Int, cages: [Cage], cageOf: [Int]) -> Int? {
        guard cell >= 0, cell < cageOf.count, cages.indices.contains(cageOf[cell]) else { return nil }
        return cages[cageOf[cell]].sum
    }
}

/// Empty board shown while a puzzle is generated (no cell identifiers, so UI tests wait for the real board).
struct BoardPlaceholder: View {
    let boardSide: CGFloat

    var body: some View {
        let side: CGFloat = floor(boardSide / 9 * 2) / 2
        let total: CGFloat = side * 9
        ZStack(alignment: .topLeading) {
            Theme.boardBackground
            BoardOverlay(cages: [], cageOf: [], side: side)
                .frame(width: total, height: total)
        }
        .frame(width: total, height: total)
        .clipShape(RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous)
                .strokeBorder(Theme.boxLine, lineWidth: 2)
        }
        .opacity(0.5)
        .accessibilityHidden(true)
    }
}
