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

    // MARK: - Hand-built figures of the 数学 group (teach E5)

    /// Stages of a named board figure on its `occurrence`-th card of the lesson (0 = the first card using the name):
    /// the 数学 boards, else `handBuilt(_:)`. A repeated name draws its later state (至少 17 个数: card 1 flicks
    /// between the two answers, cards 2 and 3 are still).
    static func handBuilt(_ name: String, occurrence: Int) -> [ExplainScene] {
        guard let puzzle = LessonPuzzles.puzzle(for: Technique.nakedSingle), puzzle.solution.count == 81 else {
            return []
        }
        switch name {
        case "seventeen.two":
            return BoardFigures.seventeen(flicks: occurrence == 0)
        case "coloring.dots", "coloring.colors":
            return [BoardFigures.empty(banded: [])]
        case "coloring.peers":
            let center: Int = LessonMath.coloringCenter
            var band: [Int] = LessonMath.peers(of: center)
            band.append(center)
            return [BoardFigures.empty(banded: band)]
        case "coloring.row":
            return [BoardFigures.empty(banded: House.row(LessonMath.coloringRow).cells)]
        case "killer.row45":
            return [BoardFigures.row45()]
        case "sum45.houses":
            // 为什么总是 45 card 2 (teach E5b): a row, a column, a box, banded in turn (each 1 to 9 once).
            return [BoardFigures.solved(puzzle, banded: House.row(4).cells),
                    BoardFigures.solved(puzzle, banded: House.column(4).cells),
                    BoardFigures.solved(puzzle, banded: House.box(4).cells)]
        case "sum45.innie":
            return [BoardFigures.sum45Innie(placed: false), BoardFigures.sum45Innie(placed: true)]
        case "pair45.sum":
            return [BoardFigures.pairSum()]
        case "pair45.diff":
            return [BoardFigures.pairDiff(placed: false), BoardFigures.pairDiff(placed: true)]
        case "cageLock.menu":
            return [BoardFigures.lockBox(struck: false)]
        case "cageLock.box":
            return [BoardFigures.lockBox(struck: true)]
        case "cageClash.row":
            return [BoardFigures.clashRow(occurrence)]
        case "gauss.houses":
            let row: [Int] = House.row(4).cells
            let column: [Int] = House.column(4).cells
            let box: [Int] = House.box(4).cells
            let all: [Int] = Array(0..<81)
            return [BoardFigures.solved(puzzle, banded: row), BoardFigures.solved(puzzle, banded: row + column),
                    BoardFigures.solved(puzzle, banded: row + column + box), BoardFigures.solved(puzzle, banded: all)]
        default:
            return BoardFigures.handBuilt(name)
        }
    }

    /// The combination chips of a hand-built board card (COPY-E5-E6-FINAL §3.4, E5–E6 review fix), in digit order
    /// (`CageExplorer.combinations`); `struck` = the chips drawn crossed out. ([], []) for every other card.
    static func chips(_ name: String, occurrence: Int) -> (combos: [UInt16], struck: [UInt16]) {
        switch name {
        case "pair45.sum":
            if occurrence == 0 { return ([], []) }
            return (CageExplorer(cells: 2, sum: LessonMath.pairSumValue).combinations, [])
        case "cageLock.menu", "cageLock.box":
            let cage: Cage = LessonMath.lockCage
            return (CageExplorer(cells: cage.cells.count, sum: cage.sum).combinations, [])
        case "cageClash.row":
            if occurrence == 1 {
                let right: Cage = LessonMath.clashRight
                return (CageExplorer(cells: right.cells.count, sum: right.sum).combinations, [])
            }
            if occurrence >= 2 {
                let left: Cage = LessonMath.clashLeft
                return (CageExplorer(cells: left.cells.count, sum: left.sum).combinations,
                        LessonMath.clashLeftDropped)
            }
            return ([], [])
        default:
            return ([], [])
        }
    }

    /// The two answers of `LessonPuzzles.twoSolutions`: answer 1 is its solution, answer 2 swaps the digits of the
    /// cells in the same column (r2c2 / r3c2, r2c9 / r3c9). The four cells show their digit as the placed digit.
    static func twoSolutionValues(second: Bool) -> [UInt8] {
        let puzzle: Puzzle = LessonPuzzles.twoSolutions
        var values: [UInt8] = puzzle.solution
        guard values.count == 81, second else { return values }
        for c in LessonPuzzles.twoSolutionCells where c + 9 < 81 && LessonPuzzles.twoSolutionCells.contains(c + 9) {
            let upper: UInt8 = values[c]
            values[c] = values[c + 9]
            values[c + 9] = upper
        }
        return values
    }

    /// One answer of the two-solution board: the givens, and the four free cells as placed digits.
    private static func answer(second: Bool) -> ExplainScene {
        let puzzle: Puzzle = LessonPuzzles.twoSolutions
        let givens: [Bool] = BoardFigures.givenFlags(puzzle)
        let values: [UInt8] = BoardFigures.twoSolutionValues(second: second)
        var scene: ExplainScene = ExplainScene.plain(values: puzzle.givens, givens: givens, wrong: [],
                                                     wrongValues: [])
        for c in LessonPuzzles.twoSolutionCells where c >= 0 && c < 81 && c < values.count {
            scene.cells[c].value = 0
            scene.cells[c].placing = values[c]
            scene.cells[c].fill = ExplainFill.target
        }
        scene.spoken = LessonPuzzles.twoSolutionCells
        return scene
    }

    /// Card 1: answer 1, 2, 1, 2, 1 (the player cross-fades between them); later cards: answer 1 alone.
    private static func seventeen(flicks: Bool) -> [ExplainScene] {
        let first: ExplainScene = BoardFigures.answer(second: false)
        guard flicks else { return [first] }
        let second: ExplainScene = BoardFigures.answer(second: true)
        return [first, second, first, second, first]
    }

    /// An empty board (the dots of 给点涂颜色 are drawn by the overlay); `banded` cells tinted.
    private static func empty(banded: [Int]) -> ExplainScene {
        let none: [UInt8] = [UInt8](repeating: 0, count: 81)
        let givens: [Bool] = [Bool](repeating: false, count: 81)
        var scene: ExplainScene = ExplainScene.plain(values: none, givens: givens, wrong: [], wrongValues: [])
        for c in banded where c >= 0 && c < 81 {
            scene.cells[c].fill = ExplainFill.house
        }
        if banded.contains(LessonMath.coloringCenter) {
            scene.cells[LessonMath.coloringCenter].fill = ExplainFill.pattern
        }
        return scene
    }

    /// 为什么总是 45 card 3 (teach E5b): row 5 empty and banded (the overlay draws its cages 14, 9, 15), the loose
    /// cell r5c5 lit; the second stage places 45 − 38 = 7 there.
    private static func sum45Innie(placed: Bool) -> ExplainScene {
        let none: [UInt8] = [UInt8](repeating: 0, count: 81)
        let givens: [Bool] = [Bool](repeating: false, count: 81)
        var scene: ExplainScene = ExplainScene.plain(values: none, givens: givens, wrong: [], wrongValues: [])
        for c in House.row(LessonMath.sum45Row).cells where c >= 0 && c < scene.cells.count {
            scene.cells[c].fill = ExplainFill.house
        }
        let loose: Int = LessonMath.sum45LooseCell
        guard loose >= 0 && loose < scene.cells.count else { return scene }
        scene.cells[loose].fill = placed ? ExplainFill.target : ExplainFill.pattern
        if placed {
            scene.cells[loose].placing = UInt8(LessonMath.sum45LooseDigit)
        }
        scene.spoken = [loose]
        return scene
    }

    // MARK: Teach E6 boards (COPY-E5-E6-FINAL §3.4; numbers from `LessonMath`; the overlay draws the cages)

    /// An empty board with `banded` cells tinted.
    private static func emptyBanded(_ banded: [Int]) -> ExplainScene {
        let none: [UInt8] = [UInt8](repeating: 0, count: 81)
        let givens: [Bool] = [Bool](repeating: false, count: 81)
        var scene: ExplainScene = ExplainScene.plain(values: none, givens: givens, wrong: [], wrongValues: [])
        for c in banded where c >= 0 && c < 81 {
            scene.cells[c].fill = ExplainFill.house
        }
        return scene
    }

    /// Candidate mask of the digits 1...9 in `digits`.
    private static func mask(_ digits: [UInt8]) -> UInt16 {
        var m: UInt16 = 0
        for d in digits where d >= 1 && d <= 9 {
            m |= Board.bit(d)
        }
        return m
    }

    /// 两格的 45 cards 1–2: row 5 banded, the two loose cells lit; card 2's combinations 5+9 and 6+8 are chips under
    /// the figure (`chips(_:occurrence:)`, E5–E6 review fix), not candidates in the cells.
    private static func pairSum() -> ExplainScene {
        var scene: ExplainScene = BoardFigures.emptyBanded(House.row(LessonMath.pairRow).cells)
        for c in LessonMath.pairSumCells where c >= 0 && c < 81 {
            scene.cells[c].fill = ExplainFill.pattern
        }
        scene.spoken = LessonMath.pairSumCells
        return scene
    }

    /// 两格的 45 card 3: row 5 banded, the uncovered cell and the cell sticking out lit; the second stage shows their
    /// digits 1 and 3.
    private static func pairDiff(placed: Bool) -> ExplainScene {
        var scene: ExplainScene = BoardFigures.emptyBanded(House.row(LessonMath.pairRow).cells)
        let cells: [Int] = [LessonMath.pairDiffInnie, LessonMath.pairDiffOutie]
        let digits: [UInt8] = [LessonMath.pairDiffInnieDigit, LessonMath.pairDiffOutieDigit]
        for (k, c) in cells.enumerated() where c >= 0 && c < 81 {
            scene.cells[c].fill = placed ? ExplainFill.target : ExplainFill.pattern
            if placed {
                scene.cells[c].placing = digits[k]
            }
        }
        scene.spoken = cells
        return scene
    }

    /// 每组都有的数: the cage of 8 in box 5 lit (its combinations 1+2+5, 1+3+4 are chips under the figure, E5–E6
    /// review fix); card 2 bands the box and strikes the 1 in its six other cells.
    private static func lockBox(struck: Bool) -> ExplainScene {
        let box: [Int] = House.box(LessonMath.lockBox).cells
        var scene: ExplainScene = BoardFigures.emptyBanded(struck ? box : [])
        let bit: UInt16 = Board.bit(LessonMath.lockDigit)
        for c in LessonMath.lockCage.cells where c >= 0 && c < 81 {
            scene.cells[c].fill = ExplainFill.pattern
        }
        if struck {
            for c in LessonMath.lockOthers where c >= 0 && c < 81 {
                scene.cells[c].candidates = bit
                scene.cells[c].struck = bit
            }
        }
        scene.spoken = LessonMath.lockCage.cells
        return scene
    }

    /// 两个笼子抢数: row 5 banded with the left cage (10) and the right cage (22); the combinations are chips under the
    /// figure (E5–E6 review fix): card 2 the right cage lit (chips 589, 679); card 3 the left cage lit with the
    /// digits it loses, 1 and 9, struck (chips 19 struck, 28, 37, 46).
    private static func clashRow(_ occurrence: Int) -> ExplainScene {
        var scene: ExplainScene = BoardFigures.emptyBanded(House.row(LessonMath.pairRow).cells)
        let right: [Int] = LessonMath.clashRight.cells
        let left: [Int] = LessonMath.clashLeft.cells
        if occurrence == 1 {
            for c in right where c >= 0 && c < 81 {
                scene.cells[c].fill = ExplainFill.pattern
            }
            scene.spoken = right
        } else if occurrence >= 2 {
            var dropped: UInt16 = 0
            for m in LessonMath.clashLeftDropped {
                dropped |= m
            }
            for c in left where c >= 0 && c < 81 {
                scene.cells[c].fill = ExplainFill.pattern
                scene.cells[c].candidates = dropped
                scene.cells[c].struck = dropped
            }
            scene.spoken = left
        } else {
            scene.spoken = left + right
        }
        return scene
    }

    /// 杀手数独里的数 card 4: the digits of row 5 (the rest of the board empty), the row banded, the cage lit.
    private static func row45() -> ExplainScene {
        let row: [Int] = House.row(LessonMath.row45Row).cells
        let digits: [UInt8] = LessonMath.row45Values
        var values: [UInt8] = [UInt8](repeating: 0, count: 81)
        for (k, c) in row.enumerated() where k < digits.count {
            values[c] = digits[k]
        }
        let givens: [Bool] = [Bool](repeating: true, count: 81)
        var scene: ExplainScene = ExplainScene.plain(values: values, givens: givens, wrong: [], wrongValues: [])
        for c in row {
            scene.cells[c].fill = ExplainFill.house
        }
        for c in LessonMath.row45Cage where c >= 0 && c < 81 {
            scene.cells[c].fill = ExplainFill.pattern
        }
        scene.spoken = LessonMath.row45Cage
        return scene
    }
}
