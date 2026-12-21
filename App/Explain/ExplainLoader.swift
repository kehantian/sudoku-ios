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

/// A finished minefield explanation (minefield M7): the trace, the marks before every step (`boards[k]` = before
/// `steps[k]`, `boards[steps.count]` = after the last step; built incrementally, not with `MineTrace.board(before:)`
/// per step) and the hint steps (`MineTrace.hintSteps`: one explanation card each, M7 decision 1 = option B).
/// Computed once per opening, off the main actor.
struct MineExplainData: Sendable {
    let trace: MineTrace
    let boards: [[MineMark]]
    /// Indices into `trace.steps`, ascending: the steps that are not routine (`MineStep.isRoutine`).
    let hintSteps: [Int]

    var stepCount: Int {
        return trace.steps.count
    }

    /// The data of `trace` (pure; `ExplainLoader.loadMine` runs it off the main actor).
    static func make(trace: MineTrace) -> MineExplainData {
        var boards: [[MineMark]] = []
        boards.reserveCapacity(trace.steps.count + 1)
        var marks: [MineMark] = trace.start
        boards.append(marks)
        for step in trace.steps {
            for i in step.mines where i >= 0 && i < marks.count {
                marks[i] = MineMark.mine
            }
            for i in step.safes where i >= 0 && i < marks.count {
                marks[i] = MineMark.safe
            }
            boards.append(marks)
        }
        return MineExplainData(trace: trace, boards: boards, hintSteps: trace.hintSteps)
    }

    /// The marks before `steps[index]` (`index` clamped to 0...steps.count).
    func board(before index: Int) -> [MineMark] {
        guard !boards.isEmpty else { return trace.start }
        return boards[min(max(index, 0), boards.count - 1)]
    }

    /// Cells that routine steps (「雷已找齐，其余安全」) among `steps[0..<index]` decided as safe, ascending. The
    /// explain board draws those the player has not marked as light hollow rings (decision 1 = option B).
    func routineSafes(before index: Int) -> [Int] {
        var result: [Int] = []
        let n: Int = min(max(index, 0), trace.steps.count)
        for k in 0..<n where trace.steps[k].isRoutine {
            result.append(contentsOf: trace.steps[k].safes)
        }
        return result.sorted()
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

    /// The minefield explanation (M7): `values` nil = from the open cells only (「从头讲」); else the player's 81
    /// values (D25: 0 undecided, 1 mine, 2 safe; wrong marks are treated as undecided by Core). nil only when
    /// cancelled. Same pattern as `load`: the trace runs in a detached task that is cancelled with the caller.
    static func loadMine(board: MinefieldBoard, values: [UInt8]?) async -> MineExplainData? {
        let task = Task.detached(priority: .userInitiated) { () -> MineExplainData? in
            let traced: MineTrace? = MineExplainer.trace(board, from: values, isCancelled: { Task.isCancelled })
            guard let trace = traced, !Task.isCancelled else { return nil }
            return MineExplainData.make(trace: trace)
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
