import Foundation

/// Rules of the minefield mode (plan §1.1, §1.6).
/// Layout validity and clue numbers (M1); spec, board, answer and mark checks (M2, see the extension below);
/// the `Puzzle` encoding check, resolved units and auto-safe cells (M5a, last extension).
public enum MineRules {
    /// Mines per unit supported by the layout code (`MineLayoutSampler`). Presets use 1...3 (plan §4).
    public static let supportedMinesPerUnit: ClosedRange<Int> = 1...8

    /// Mine count of each of the 27 units, in `Board.units` order.
    public static func unitCounts(_ mines: MineBits) -> [Int] {
        return MineGeometry.unitBits.map { mines.intersectionCount($0) }
    }

    /// True when every row, column and box holds exactly `n` mines (constraint (U)).
    public static func isValidLayout(_ mines: MineBits, n: Int) -> Bool {
        if n < 0 || n > 9 { return false }
        if mines.count != 9 * n { return false }
        for unit in MineGeometry.unitBits where mines.intersectionCount(unit) != n {
            return false
        }
        return true
    }

    /// The clue a cell would show: mines among its king-move neighbours (never the cell itself), 0...8.
    public static func clue(at cell: Int, mines: MineBits) -> Int {
        return mines.intersectionCount(MineGeometry.neighborBits[cell])
    }

    /// `clue(at:mines:)` for all 81 cells (mine cells included; only safe cells are ever shown).
    public static func clues(_ mines: MineBits) -> [Int8] {
        var result: [Int8] = []
        result.reserveCapacity(81)
        for i in 0..<81 {
            result.append(Int8(clue(at: i, mines: mines)))
        }
        return result
    }

    /// Largest clue any cell can show for `n` mines per unit (plan §1.1): the rows above and below contribute at
    /// most `min(n, 3)` each and the cell's own row at most `min(n, 2)` (a safe cell is not a mine itself).
    public static func maxClue(n: Int) -> Int {
        return 2 * min(n, 3) + min(n, 2)
    }
}

// MARK: - Specs, boards, answers and marks (M2)

extension MineRules {
    /// True when `spec` is well formed: `n` in `supportedMinesPerUnit`, 81 clue entries, -1 exactly on the cells
    /// that are not open, every open clue in 0...(neighbour count), and at most `81 - 9n` open cells. Says nothing
    /// about solvability (that is `MineSolver.count`).
    public static func isValidSpec(_ spec: MineSpec) -> Bool {
        if !supportedMinesPerUnit.contains(spec.n) { return false }
        if spec.clues.count != 81 { return false }
        if spec.open.count > 81 - 9 * spec.n { return false }
        for i in 0..<81 {
            let clue = Int(spec.clues[i])
            if spec.open.contains(i) {
                if clue < 0 || clue > MineGeometry.neighbors8[i].count { return false }
            } else if clue != -1 {
                return false
            }
        }
        return true
    }

    /// True when `board` is consistent: a valid layout for its `n`, no open cell is a mine, and the stored clues
    /// equal the clues computed from the layout (-1 on cells that are not open).
    public static func isValidBoard(_ board: MinefieldBoard) -> Bool {
        if !supportedMinesPerUnit.contains(board.n) { return false }
        if !isValidLayout(board.mines, n: board.n) { return false }
        if !board.open.isDisjoint(with: board.mines) { return false }
        return board.clues == MineSpec(n: board.n, mines: board.mines, open: board.open).clues
    }

    /// True when `mines` satisfies all constraints of `spec`: (U) `n` mines in every unit, (S) no open cell is a
    /// mine, (C) every open cell's clue equals its neighbouring mine count.
    public static func isSolution(_ mines: MineBits, of spec: MineSpec) -> Bool {
        if !isValidLayout(mines, n: spec.n) { return false }
        if !spec.open.isDisjoint(with: mines) { return false }
        for i in spec.open.cells where clue(at: i, mines: mines) != Int(spec.clues[i]) {
            return false
        }
        return true
    }

    /// Cells carrying `mark` in `marks` (81 entries).
    public static func cells(_ marks: [MineMark], marked mark: MineMark) -> MineBits {
        precondition(marks.count == 81, "MineRules: marks need 81 entries")
        var bits = MineBits.empty
        for i in 0..<81 where marks[i] == mark { bits.insert(i) }
        return bits
    }

    /// Mine marks in each of the 27 units (`Board.units` order). Reads only the marks, never the answer.
    public static func unitMarkCounts(_ marks: [MineMark]) -> [Int] {
        return unitCounts(cells(marks, marked: .mine))
    }

    /// Rule check of the marks against the visible puzzle only (no answer; plan §1.7): false when an open cell is
    /// marked a mine, a unit has more than `n` mine marks or more than `9 - n` cells that are open or marked safe,
    /// or an open clue has more mine-marked neighbours than its number or fewer non-safe neighbours than its number.
    /// True does not mean the marks are right, only that no constraint is already broken.
    public static func isConsistent(_ marks: [MineMark], with spec: MineSpec) -> Bool {
        let mineMarks = cells(marks, marked: .mine)
        let safeMarks = cells(marks, marked: .safe).union(spec.open)
        if !mineMarks.isDisjoint(with: spec.open) { return false }
        for unit in MineGeometry.unitBits {
            if mineMarks.intersectionCount(unit) > spec.n { return false }
            if safeMarks.intersectionCount(unit) > 9 - spec.n { return false }
        }
        for i in spec.open.cells {
            let neighbours = MineGeometry.neighborBits[i]
            let clue = Int(spec.clues[i])
            if mineMarks.intersectionCount(neighbours) > clue { return false }
            if neighbours.count - safeMarks.intersectionCount(neighbours) < clue { return false }
        }
        return true
    }

    /// Cells whose mark contradicts the answer (a mine mark on a safe cell or a safe mark on a mine), ascending
    /// (plan D8). Open cells are never wrong.
    public static func wrongMarks(_ marks: [MineMark], board: MinefieldBoard) -> [Int] {
        precondition(marks.count == 81, "MineRules: marks need 81 entries")
        var result: [Int] = []
        for i in 0..<81 where !board.open.contains(i) {
            switch marks[i] {
            case .mine: if !board.mines.contains(i) { result.append(i) }
            case .safe: if board.mines.contains(i) { result.append(i) }
            case .unknown: break
            }
        }
        return result
    }

    /// Completion (plan D7, §1.6): the set of mine marks equals the set of mines. Safe marks are optional; a wrong
    /// safe mark can only sit on a mine, which then lacks its mine mark, so a complete board has no wrong mark.
    public static func isComplete(_ marks: [MineMark], board: MinefieldBoard) -> Bool {
        return cells(marks, marked: .mine) == board.mines
    }
}

// MARK: - Puzzle encoding, resolved units and auto-safe (M5a)

extension MineRules {
    /// Value of an open cell in `Puzzle.givens` and of a safe cell in `Puzzle.solution` / `CellState.value` (D25).
    public static let safeValue: UInt8 = MineMark.safe.rawValue
    /// Value of a mine in `Puzzle.solution` and of a mine mark in `CellState.value` (D25).
    public static let mineValue: UInt8 = MineMark.mine.rawValue

    /// True when `puzzle` is a well-formed minefield puzzle (plan D25): mode `.minefield`, no cages, 81 givens in
    /// {0, 2} and 81 solution values in {1, 2}, the mines (solution 1) form a valid layout with `n` =
    /// mines / 9 in `supportedMinesPerUnit`, and every open cell (given 2) is safe. Says nothing about uniqueness.
    public static func isValidPuzzle(_ puzzle: Puzzle) -> Bool {
        guard puzzle.mode == .minefield, puzzle.cages.isEmpty else { return false }
        guard puzzle.givens.count == 81, puzzle.solution.count == 81 else { return false }
        var mines = MineBits.empty
        for i in 0..<81 {
            let answer = puzzle.solution[i]
            let given = puzzle.givens[i]
            if answer != mineValue && answer != safeValue { return false }
            if given != 0 && given != safeValue { return false }
            if given == safeValue && answer != safeValue { return false }
            if answer == mineValue { mines.insert(i) }
        }
        let count = mines.count
        if count % 9 != 0 { return false }
        let n = count / 9
        if !supportedMinesPerUnit.contains(n) { return false }
        return isValidLayout(mines, n: n)
    }

    /// True when unit `unit` (index into `Board.units`) is resolved (plan D35): exactly `n` mine marks and every
    /// other cell open or marked safe. Reads only the marks (open cells must be `.safe` in `marks`), never the answer.
    public static func isResolvedUnit(_ unit: Int, marks: [MineMark], n: Int) -> Bool {
        precondition(marks.count == 81, "MineRules: marks need 81 entries")
        guard unit >= 0 && unit < Board.units.count else { return false }
        var mineCount = 0
        for i in Board.units[unit] {
            switch marks[i] {
            case .mine: mineCount += 1
            case .safe: break
            case .unknown: return false
            }
        }
        return mineCount == n
    }

    /// The units containing `cell` (row, column, box; indices into `Board.units`, ascending) that are resolved
    /// (`isResolvedUnit`). [] when `cell` is out of range or undecided in `marks`.
    public static func resolvedUnits(containing cell: Int, marks: [MineMark], n: Int) -> [Int] {
        precondition(marks.count == 81, "MineRules: marks need 81 entries")
        guard cell >= 0 && cell < 81, marks[cell] != .unknown else { return [] }
        let own: [Int] = [Board.rowOf[cell], 9 + Board.colOf[cell], 18 + Board.boxOf[cell]]
        return own.filter { isResolvedUnit($0, marks: marks, n: n) }
    }

    /// Cells 「自动标安全」 marks safe (D11, K-M5): every undecided cell of a unit that already has exactly `n` mine
    /// marks, and every undecided neighbour of an open cell whose mine-marked neighbours already equal its clue.
    /// Reads only the marks and the visible puzzle, never the answer (so a wrong mine mark can make it mark a mine
    /// safe, which then counts as a wrong mark). Open cells are never returned.
    public static func autoSafeCells(_ marks: [MineMark], spec: MineSpec) -> MineBits {
        let mineMarks = cells(marks, marked: .mine)
        let undecided = cells(marks, marked: .unknown).subtracting(spec.open)
        var result = MineBits.empty
        for unit in MineGeometry.unitBits where mineMarks.intersectionCount(unit) == spec.n {
            result = result.union(unit.intersection(undecided))
        }
        for i in spec.open.cells {
            let neighbours = MineGeometry.neighborBits[i]
            if mineMarks.intersectionCount(neighbours) == Int(spec.clues[i]) {
                result = result.union(neighbours.intersection(undecided))
            }
        }
        return result
    }
}
