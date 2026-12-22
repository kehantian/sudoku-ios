import Foundation

/// Step-by-step explanations of the minefield mode (plan §2.3, §2.5, D16, D17).
///
/// Tier 1 runs the grader's own loop (`MineDeducer.step` with L1–L5) with the recorder on, so its steps are exactly
/// the grader's deductions and the frozen grade equals `MineGrader.grade`. When tier 1 is stuck, two explain-only
/// tiers continue (never part of a grade):
/// - `trial` (试探): the undecided cells in ascending order, each assumed a mine and then safe, are propagated on a
///   copy with L1–L3. The first assumption that breaks a constraint (r < 0 or r > |S|) is refuted: one step gives the
///   cell the other value. An assumption that solves the board proves nothing and is skipped. If no assumption
///   fails, the scan is repeated once with L1–L5 as propagation.
/// - `reveal` (直接给出): the lowest undecided cell of the live constraint with the fewest completions C(|S|, r)
///   (lowest constraint index on ties) gets its answer.
/// After either, the loop goes back to tier 1. Every trial or reveal decides a cell, so the loop ends.
public enum MineExplainer {
    /// Highest level used to propagate in the first trial scan.
    static let trialFirstLevel = MineTechniqueLevel.overlap

    /// Cells whose mark in `values` (81 player values, D25 encoding: 0 undecided, 1 mine, 2 safe) contradicts the
    /// answer: a mine mark on a safe cell or a safe mark on a mine, ascending. Open cells and other values are
    /// ignored; only the first min(values.count, 81) cells are compared.
    public static func check(_ values: [UInt8], board: MinefieldBoard) -> BoardCheck {
        var wrong: [Int] = []
        let count = min(values.count, 81)
        for i in 0..<count where !board.open.contains(i) {
            switch values[i] {
            case MineMark.mine.rawValue:
                if !board.mines.contains(i) { wrong.append(i) }
            case MineMark.safe.rawValue:
                if board.mines.contains(i) { wrong.append(i) }
            default:
                break
            }
        }
        if wrong.isEmpty { return .ok }
        return .wrong(cells: wrong)
    }

    /// The start marks of a trace: open cells `.safe`, every player mark in `values` that matches the answer, and
    /// `.unknown` elsewhere (wrong marks, see `check`, are treated as undecided).
    public static func startMarks(_ board: MinefieldBoard, from values: [UInt8]? = nil) -> [MineMark] {
        var marks: [MineMark] = Array(repeating: .unknown, count: 81)
        for i in board.open.cells { marks[i] = .safe }
        if let values = values {
            let count = min(values.count, 81)
            for i in 0..<count where !board.open.contains(i) {
                if values[i] == MineMark.mine.rawValue && board.mines.contains(i) { marks[i] = .mine }
                if values[i] == MineMark.safe.rawValue && !board.mines.contains(i) { marks[i] = .safe }
            }
        }
        return marks
    }

    /// Explains `board` from the open cells (`values` nil) or from the player's marks `values` (wrong marks ignored).
    /// `isCancelled` is checked before the first round, once per round and once per trial assumption; the result is
    /// nil only when cancelled. A board that fails `MineRules.isValidBoard` gives an empty `.invalid` trace.
    public static func trace(_ board: MinefieldBoard, from values: [UInt8]? = nil,
                             isCancelled: (() -> Bool)? = nil) -> MineTrace? {
        let start = startMarks(board, from: values)
        let zero: [Int] = Array(repeating: 0, count: MineTechniqueLevel.beyond + 1)
        if !MineRules.isValidBoard(board) {
            return MineTrace(start: start, steps: [], outcome: .invalid, gradedLevel: MineTechniqueLevel.beyond,
                             gradedSolved: false, passCounts: zero, gradedStepCount: 0)
        }
        var deducer = MineDeducer(spec: board.spec, known: start, budget: MineGrader.unlimitedBudget,
                                  recording: true)
        if deducer.state.contradiction {
            return MineTrace(start: start, steps: [], outcome: .invalid, gradedLevel: MineTechniqueLevel.beyond,
                             gradedSolved: false, passCounts: zero, gradedStepCount: 0)
        }
        if isCancelled?() == true { return nil }
        var counts = zero
        var highest = 0
        var frozen = false
        var gradedLevel = MineTechniqueLevel.beyond
        var gradedSolved = false
        var gradedCounts = zero
        var gradedStepCount = 0
        var outcome = TraceOutcome.solved
        while !deducer.state.isSolved {
            if deducer.state.contradiction || deducer.exhausted {
                outcome = .unfinished
                break
            }
            if isCancelled?() == true { return nil }
            let used = deducer.step(maxLevel: MineTechniqueLevel.highest)
            if used > 0 {
                if !frozen {
                    counts[used] += 1
                    if used > highest { highest = used }
                }
                continue
            }
            if deducer.state.contradiction || deducer.exhausted {
                outcome = .unfinished
                break
            }
            if !frozen {
                frozen = true
                gradedLevel = MineTechniqueLevel.beyond
                gradedSolved = false
                gradedCounts = counts
                gradedStepCount = deducer.steps.count
            }
            switch trialStep(deducer, isCancelled: isCancelled) {
            case .cancelled:
                return nil
            case .found(let step):
                deducer.apply(step)
            case .none:
                deducer.apply(revealStep(deducer, board: board))
            }
        }
        if !frozen {
            if outcome == .solved {
                gradedLevel = highest
                gradedSolved = true
            }
            gradedCounts = counts
            gradedStepCount = deducer.steps.count
        }
        return MineTrace(start: start, steps: deducer.steps, outcome: outcome, gradedLevel: gradedLevel,
                         gradedSolved: gradedSolved, passCounts: gradedCounts, gradedStepCount: gradedStepCount)
    }

    enum TrialSearch {
        case found(MineStep)
        case none
        case cancelled
    }

    /// The first refuted assumption (see the type comment), as a `trial` step.
    static func trialStep(_ deducer: MineDeducer, isCancelled: (() -> Bool)?) -> TrialSearch {
        let cells = deducer.state.unknown.cells
        for level in [trialFirstLevel, MineTechniqueLevel.highest] {
            for cell in cells {
                for assumeMine in [true, false] {
                    if isCancelled?() == true { return .cancelled }
                    var probe = deducer
                    probe.steps = []
                    probe.recording = true
                    probe.state.assign(cell, mine: assumeMine)
                    probe.payUpdates()
                    while !probe.state.contradiction && !probe.state.isSolved && !probe.exhausted {
                        if probe.step(maxLevel: level) == 0 { break }
                    }
                    if !probe.state.contradiction { continue }
                    guard let k = probe.state.constraints.firstIndex(where: { $0.isBroken }) else { continue }
                    let c = probe.state.constraints[k]
                    let facts = MineTrialFacts(cell: cell, assumedMine: assumeMine, chainSteps: probe.steps.count,
                                               broken: MineDeducer.premise(c), tooMany: c.remaining < 0)
                    return .found(MineStep(technique: .trial, variant: assumeMine ? .allSafe : .allMines,
                                           premises: [], firstGroup: 0,
                                           mines: assumeMine ? [] : [cell], safes: assumeMine ? [cell] : [],
                                           trial: facts))
                }
            }
        }
        return .none
    }

    /// The `reveal` step (see the type comment). Called only when the board is not solved.
    static func revealStep(_ deducer: MineDeducer, board: MinefieldBoard) -> MineStep {
        var best: Int?
        var bestScore = Int.max
        let list = deducer.state.constraints
        for k in 0..<list.count {
            let size = list[k].unknown.count
            if size == 0 { continue }
            let r = min(max(list[k].remaining, 0), size)
            let score = MineConstraintState.binomial[size][r]
            if score < bestScore {
                best = k
                bestScore = score
            }
        }
        let cell: Int
        if let best = best, let first = list[best].unknown.first {
            cell = first
        } else {
            cell = deducer.state.unknown.first ?? 0
        }
        let mine = board.mines.contains(cell)
        return MineStep(technique: .reveal, variant: mine ? .allMines : .allSafe, premises: [], firstGroup: 0,
                        mines: mine ? [cell] : [], safes: mine ? [] : [cell])
    }
}
