import Foundation

// MARK: - Minefield idle hint (M5b, plan §5.8, §6.7)

extension NextHint {
    /// The idle hint of a minefield board, with the same cases as `make(puzzle:values:trace:)`:
    /// - `.mistakes(cells)`: the player's wrong marks (`MineExplainer.check`), ascending. Wrong marks win and need no
    ///   trace.
    /// - `.placement(step: k, cell:, digit:)`: `k` is the first hint step of `trace` (`MineTrace.hintSteps.first`:
    ///   routine "the rest is safe" saturation steps are skipped, M7 decision 1 = option B; `k` stays an index into
    ///   `trace.steps`), `cell` the lowest cell it decides (mines and safes together) and `digit` its mark value
    ///   (`MineMark.mine.rawValue` = 1 or `MineMark.safe.rawValue` = 2, the D25 encoding). The capsule text stays
    ///   「试试第 r 行第 c 列」.
    /// - `.none`: no trace, a trace that is not `.solved`, no hint step (no step at all, or only routine ones), a
    ///   hint step that decides nothing, or the named cell is open or already marked in `values`.
    ///
    /// `values` = the player's 81 values (D25: 0 undecided, 1 mine, 2 safe; open cells hold 2); `trace` =
    /// `MineExplainer.trace(board, from: values)` of the same values, or nil when it is not computed.
    public static func makeMine(board: MinefieldBoard, values: [UInt8], trace: MineTrace?) -> NextHint {
        switch MineExplainer.check(values, board: board) {
        case .wrong(let cells):
            return NextHint.mistakes(cells)
        case .ok:
            break
        }
        guard let t = trace, t.outcome == TraceOutcome.solved else {
            return NextHint.none
        }
        guard let k = t.hintSteps.first else {
            return NextHint.none
        }
        let step: MineStep = t.steps[k]
        let decided: [Int] = step.mines + step.safes
        guard let cell = decided.min() else {
            return NextHint.none
        }
        guard cell >= 0, cell < 81, cell < values.count, values[cell] == 0, !board.open.contains(cell) else {
            return NextHint.none
        }
        let digit: UInt8 = step.mines.contains(cell) ? MineMark.mine.rawValue : MineMark.safe.rawValue
        return NextHint.placement(step: k, cell: cell, digit: digit)
    }
}
