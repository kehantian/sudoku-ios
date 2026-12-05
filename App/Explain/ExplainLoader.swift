import Foundation
import SudokuCore

/// A finished explanation: the trace and the board before every step (`boards[k]` = before `steps[k]`,
/// `boards[steps.count]` = after the last step) and its chapters (APP-19: one per placed digit, with the steps that
/// digit depends on, `SolveTrace.chapters(boards:)`). Computed once per opening, off the main actor.
struct ExplainData: Sendable {
    let trace: SolveTrace
    let boards: [BoardSnapshot]
    let chapters: [ExplainChapter]

    var stepCount: Int {
        return trace.steps.count
    }
}

/// Off-main explanation (PLAN-teach §3.6), the `GameLoader` pattern: killer expert traces take seconds on the CI
/// Mac (E2 census: max 8.6 s), so the trace never runs on the main actor. Cancelling the calling task cancels the
/// trace (`Explainer.trace` checks `isCancelled` once per round and per trial assumption).
enum ExplainLoader {
    /// `values` nil = from the givens; else the player's 81 digits (wrong digits are treated as empty by Core).
    /// nil only when cancelled.
    static func load(puzzle: Puzzle, values: [UInt8]?) async -> ExplainData? {
        let task = Task.detached(priority: .userInitiated) { () -> ExplainData? in
            return ExplainLoader.compute(puzzle: puzzle, values: values)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Runs inside the detached task.
    private static func compute(puzzle: Puzzle, values: [UInt8]?) -> ExplainData? {
        // Teach E6: the app explains killer puzzles with the three explain-only killer techniques (before trials).
        let traced: SolveTrace? = Explainer.trace(puzzle: puzzle, from: values, isCancelled: { Task.isCancelled },
                                                  killerExtras: true)
        guard let trace = traced else { return nil }
        let count: Int = trace.steps.count
        var boards: [BoardSnapshot] = []
        boards.reserveCapacity(count + 1)
        for k in 0...count {
            if k % 16 == 0 && Task.isCancelled {
                return nil
            }
            boards.append(trace.board(before: k))
        }
        if Task.isCancelled {
            return nil
        }
        let chapters: [ExplainChapter] = trace.chapters(boards: boards)
        return ExplainData(trace: trace, boards: boards, chapters: chapters)
    }
}
