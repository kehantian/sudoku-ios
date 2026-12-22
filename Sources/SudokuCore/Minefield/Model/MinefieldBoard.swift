import Foundation

/// A player mark (or a solver fact) on one cell. Raw values match the planned `CellState.value` encoding of the
/// minefield mode (plan D25): 0 undecided, 1 mine, 2 safe.
public enum MineMark: UInt8, Hashable, Sendable {
    case unknown = 0
    case mine = 1
    case safe = 2
}

/// The puzzle as the player sees it, without the answer (plan §1.1): `n` mines per unit, the open cells and their
/// clues. This is what the counter (and later the grader) solves.
public struct MineSpec: Hashable, Sendable {
    /// Mines per row, column and box.
    public let n: Int
    /// Open (clue) cells; always safe.
    public let open: MineBits
    /// 81 entries: the clue (mines among the king-move neighbours) for open cells, -1 for every other cell.
    public let clues: [Int8]

    /// `clues` must have 81 entries; entries of cells outside `open` are replaced by -1. Values of open cells are
    /// kept as given (an out-of-range clue makes the spec unsolvable; `MineRules.isValidSpec` reports it).
    public init(n: Int, open: MineBits, clues: [Int8]) {
        precondition(clues.count == 81, "MineSpec needs 81 clue entries")
        self.n = n
        self.open = open
        var normalized: [Int8] = Array(repeating: -1, count: 81)
        for i in open.cells { normalized[i] = clues[i] }
        self.clues = normalized
    }

    /// The spec of the layout `mines` with the cells `open` opened (clues computed from `mines`).
    public init(n: Int, mines: MineBits, open: MineBits) {
        self.init(n: n, open: open, clues: MineRules.clues(mines))
    }

    /// Open cells, ascending.
    public var openCells: [Int] { open.cells }
}

/// Typed view of a minefield puzzle with its answer (plan §2.1, D25). Built with the memberwise initializer (M2) or
/// from a `Puzzle` of mode `.minefield` with `init?(puzzle:)` (M5a); `puzzle` is the inverse.
public struct MinefieldBoard: Hashable, Sendable {
    /// Mines per row, column and box.
    public let n: Int
    /// The answer.
    public let mines: MineBits
    /// Open (clue) cells.
    public let open: MineBits
    /// 81 entries: the clue of each open cell (0...8), -1 for every other cell.
    public let clues: [Int8]

    /// Clues are computed from `mines`. The initializer does not validate; use `MineRules.isValidBoard` (the
    /// layout must have `n` mines per unit and no open cell may be a mine).
    public init(n: Int, mines: MineBits, open: MineBits) {
        self.n = n
        self.mines = mines
        self.open = open
        self.clues = MineSpec(n: n, mines: mines, open: open).clues
    }

    /// The puzzle without its answer (n, open cells, clues), for the counter and the grader.
    public var spec: MineSpec {
        return MineSpec(n: n, open: open, clues: clues)
    }

    /// Safe cells (the complement of `mines`).
    public var safes: MineBits { mines.complement }

    /// The answer as 81 marks: `.mine` on mines, `.safe` everywhere else (open cells included).
    public var answer: [MineMark] {
        var result: [MineMark] = Array(repeating: .safe, count: 81)
        for i in mines.cells { result[i] = .mine }
        return result
    }
}

// MARK: - Puzzle bridge (M5a, plan D25)

extension MinefieldBoard {
    /// The board of a minefield `puzzle` (encoding in `Puzzle`: givens 0 closed / 2 open, solution 1 mine / 2 safe);
    /// nil unless `MineRules.isValidPuzzle(puzzle)`.
    public init?(puzzle: Puzzle) {
        guard MineRules.isValidPuzzle(puzzle) else { return nil }
        var mines = MineBits.empty
        var open = MineBits.empty
        for i in 0..<81 {
            if puzzle.solution[i] == MineRules.mineValue { mines.insert(i) }
            if puzzle.givens[i] == MineRules.safeValue { open.insert(i) }
        }
        self.init(n: mines.count / 9, mines: mines, open: open)
    }

    /// The `Puzzle` encoding of this board (mode `.minefield`, no cages). `MinefieldBoard(puzzle: board.puzzle)`
    /// equals `board` for every board that passes `MineRules.isValidBoard`.
    public var puzzle: Puzzle {
        var givens: [UInt8] = Array(repeating: 0, count: 81)
        var solution: [UInt8] = Array(repeating: MineRules.safeValue, count: 81)
        for i in open.cells { givens[i] = MineRules.safeValue }
        for i in mines.cells { solution[i] = MineRules.mineValue }
        return Puzzle(mode: .minefield, givens: givens, solution: solution, cages: [])
    }
}
