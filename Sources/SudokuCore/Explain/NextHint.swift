import Foundation

/// What the idle hint names (APP-18, PLAN-idle-hint §3.1): where to look, never the digit's reason. Built only from
/// the existing engine (no solving of its own).
public enum NextHint: Hashable, Sendable {
    /// The board has wrong digits (`Explainer.check`), ascending. The app says 「还有错误」.
    case mistakes([Int])
    /// The first digit the trace places: `step` = `trace.nextPlacement(after: -1)`, which is also chapter 1's target
    /// (APP-19: `chapters(boards:)[0].target`), so the hint, 提示's answer card and 「填入」 name the same cell.
    case placement(step: Int, cell: Int, digit: UInt8)
    /// Nothing to show: no trace, an `.invalid` or `.unfinished` trace, no placement step, or its cell is not empty.
    case none

    /// `values` = the player's 81 digits (0 = empty); `trace` = `Explainer.trace(puzzle:from: values, …)` of the same
    /// values with the app's options (`killerExtras: true`), or nil when it is not computed. Wrong digits win and need
    /// no trace.
    public static func make(puzzle: Puzzle, values: [UInt8], trace: SolveTrace?) -> NextHint {
        switch Explainer.check(values, puzzle: puzzle) {
        case .wrong(let cells):
            return NextHint.mistakes(cells)
        case .ok:
            break
        }
        guard let t = trace, t.outcome == TraceOutcome.solved, let k = t.nextPlacement(after: -1),
              k >= 0, k < t.steps.count, let p = t.steps[k].placements.first else {
            return NextHint.none
        }
        guard p.cell >= 0, p.cell < 81, p.cell < values.count, values[p.cell] == 0 else {
            return NextHint.none
        }
        return NextHint.placement(step: k, cell: p.cell, digit: p.digit)
    }

    /// The cell a placement names; nil otherwise.
    public var cell: Int? {
        switch self {
        case .placement(_, let cell, _):
            return cell
        case .mistakes, .none:
            return nil
        }
    }
}
