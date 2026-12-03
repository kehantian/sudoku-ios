import Foundation
import SudokuCore

/// Stages of the lesson figures (teach E4b, PLAN-e4 §7.3, §9.1, D10): every figure is a list of `ExplainScene`s drawn
/// by `ExplainBoardView`, so lessons reuse the explain board and E4c can interpolate the same key frames.
/// - Trace figures come from the real step: stage 0 = where (houses and pattern cells, only the pattern digits),
///   stage 1 = why (all candidates, nothing struck or placed yet), stage 2 = result (the full explain scene).
/// - Hand-built figures (`rules.*`) are drawn from the g1 puzzle and its solution.
enum BoardFigures {
    /// Number of stages of a trace figure (where, why, result).
    static let traceStageCount: Int = 3

    /// The full explain scene of `step` on `board` (classic; no wrong digits).
    static func scene(step: SolveStep, board: BoardSnapshot, puzzle: Puzzle, evidence: StepEvidence) -> ExplainScene {
        let givens: [Bool] = BoardFigures.givenFlags(puzzle)
        return ExplainScene.make(step: step, board: board, givens: givens, wrong: [], wrongValues: [],
                                 cages: puzzle.cages, evidence: evidence)
    }

    /// Stages `first...last` (clamped to 0...2) of the step's figure.
    static func patternStages(step: SolveStep, board: BoardSnapshot, puzzle: Puzzle, evidence: StepEvidence,
                              first: Int, last: Int) -> [ExplainScene] {
        let full: ExplainScene = BoardFigures.scene(step: step, board: board, puzzle: puzzle, evidence: evidence)
        let low: Int = min(max(first, 0), traceStageCount - 1)
        let high: Int = min(max(last, low), traceStageCount - 1)
        var result: [ExplainScene] = []
        for k in low...high {
            result.append(BoardFigures.stage(k, of: full, board: board))
        }
        return result
    }

    /// One stage of a full scene: 2 = the scene itself; 1 = no strikes and no placed digit (a placement's cell shows
    /// its candidates, the placed digit kept); 0 = additionally only the kept (pattern) digits as candidates.
    static func stage(_ k: Int, of full: ExplainScene, board: BoardSnapshot) -> ExplainScene {
        if k >= traceStageCount - 1 {
            return full
        }
        var result: ExplainScene = full
        for i in 0..<result.cells.count {
            var cell: ExplainCell = result.cells[i]
            if cell.placing != 0 {
                let digit: UInt8 = cell.placing
                cell.placing = 0
                if k == 1 && i < board.candidates.count {
                    cell.candidates = board.candidates[i]
                    cell.kept = Board.bit(digit) & board.candidates[i]
                }
            }
            cell.struck = 0
            if k == 0 {
                cell.candidates = cell.kept
            }
            result.cells[i] = cell
        }
        return result
    }

    /// The board as it is at the start of a trace (givens only), for a demo whose step was not found.
    static func plainStart(_ puzzle: Puzzle) -> ExplainScene {
        let givens: [Bool] = BoardFigures.givenFlags(puzzle)
        return ExplainScene.plain(values: puzzle.givens, givens: givens, wrong: [], wrongValues: [])
    }

    static func givenFlags(_ puzzle: Puzzle) -> [Bool] {
        var flags: [Bool] = []
        flags.reserveCapacity(81)
        for i in 0..<81 {
            flags.append(i < puzzle.givens.count && puzzle.givens[i] != 0)
        }
        return flags
    }

    // MARK: - Hand-built figures (数独是什么)

    /// Stages of a named board figure (`LessonCardKind.board`); [] for an unknown name.
    static func handBuilt(_ name: String) -> [ExplainScene] {
        guard let puzzle = LessonPuzzles.puzzle(for: Technique.nakedSingle), puzzle.solution.count == 81 else {
            return []
        }
        switch name {
        case "rules.grid":
            return BoardFigures.rulesGrid(puzzle)
        case "rules.lines":
            let row: [Int] = House.row(4).cells
            let column: [Int] = House.column(4).cells
            return [BoardFigures.solved(puzzle, banded: row), BoardFigures.solved(puzzle, banded: row + column)]
        case "rules.box":
            return [BoardFigures.solved(puzzle, banded: House.box(4).cells)]
        case "rules.clash":
            return [BoardFigures.rulesClash(puzzle)]
        default:
            return []
        }
    }

    /// Card 1: the givens, then the solved grid with the filled digits in the accent colour.
    private static func rulesGrid(_ puzzle: Puzzle) -> [ExplainScene] {
        let givens: [Bool] = BoardFigures.givenFlags(puzzle)
        let start: ExplainScene = ExplainScene.plain(values: puzzle.givens, givens: givens, wrong: [],
                                                     wrongValues: [])
        let end: ExplainScene = ExplainScene.plain(values: puzzle.solution, givens: givens, wrong: [],
                                                   wrongValues: [])
        return [start, end]
    }

    /// The solved grid in one colour; `banded` cells tinted, every other digit dimmed.
    private static func solved(_ puzzle: Puzzle, banded: [Int]) -> ExplainScene {
        let all: [Bool] = [Bool](repeating: true, count: 81)
        var scene: ExplainScene = ExplainScene.plain(values: puzzle.solution, givens: all, wrong: [],
                                                     wrongValues: [])
        let band: Set<Int> = Set(banded)
        for i in 0..<scene.cells.count {
            if band.contains(i) {
                scene.cells[i].fill = ExplainFill.house
            } else {
                scene.cells[i].dimmed = true
            }
        }
        return scene
    }

    /// Card 4: row 5 banded; r5c5 holds r5c2's digit, both drawn red.
    private static func rulesClash(_ puzzle: Puzzle) -> ExplainScene {
        let left: Int = 4 * 9 + 1
        let middle: Int = 4 * 9 + 4
        var scene: ExplainScene = BoardFigures.solved(puzzle, banded: House.row(4).cells)
        let digit: UInt8 = puzzle.solution[left]
        for c in [left, middle] {
            scene.cells[c].value = 0
            scene.cells[c].wrongDigit = digit
            scene.cells[c].fill = ExplainFill.wrong
            scene.cells[c].dimmed = false
        }
        scene.spoken = [left, middle]
        return scene
    }
}
