import Foundation

/// A killer cage: ascending cell indices and the sum of their solution digits.
public struct Cage: Codable, Hashable, Sendable {
    public let cells: [Int]
    public let sum: Int

    public init(cells: [Int], sum: Int) {
        self.cells = cells
        self.sum = sum
    }
}

/// A puzzle with its unique solution. Killer puzzles carry cages that partition the grid.
///
/// Minefield encoding (plan D25, `mode == .minefield`): `givens` holds 0 for a closed cell and 2 for an open (clue)
/// cell; `solution` holds 1 for a mine and 2 for a safe cell; `cages` is []. The mines per unit `n` is the mine count
/// divided by 9, and the clue numbers are computed from the layout, so neither is stored. Read minefield puzzles only
/// through `MinefieldBoard(puzzle:)` (and build them with `MinefieldBoard.puzzle`); `MineRules.isValidPuzzle` checks
/// the encoding.
public struct Puzzle: Codable, Hashable, Sendable {
    public let mode: GameMode
    /// 81 digits, 0 = empty. Minefield: 0 closed, 2 open.
    public let givens: [UInt8]
    /// 81 digits 1...9. Minefield: 1 mine, 2 safe.
    public let solution: [UInt8]
    /// [] for classic and minefield; killer: partition of 0...80, sorted by `cells[0]`.
    public let cages: [Cage]

    public init(mode: GameMode, givens: [UInt8], solution: [UInt8], cages: [Cage] = []) {
        self.mode = mode
        self.givens = givens
        self.solution = solution
        self.cages = cages
    }

    /// Number of non-empty given cells (minefield: open cells).
    public var clueCount: Int {
        var n = 0
        for v in givens where v != 0 { n += 1 }
        return n
    }

    /// Cage index for every cell (81 entries, -1 if uncovered) for killer; [] for classic.
    public func cageIndexByCell() -> [Int] {
        if cages.isEmpty { return [] }
        var result = [Int](repeating: -1, count: 81)
        for (k, cage) in cages.enumerated() {
            for c in cage.cells where c >= 0 && c < 81 {
                result[c] = k
            }
        }
        return result
    }

    /// Structural validation: lengths, solution validity, givens consistent with the solution,
    /// and for killer: cages form a partition, are 4-connected, have no repeated digit and correct sums.
    /// Minefield puzzles are checked by `MineRules.isValidPuzzle` before (and instead of) the sudoku solution check,
    /// which a minefield solution can never pass.
    public func validate() -> Bool {
        guard givens.count == 81, solution.count == 81 else { return false }
        if mode == .minefield { return MineRules.isValidPuzzle(self) }
        guard Puzzle.isValidSolution(solution) else { return false }
        for i in 0..<81 {
            let g = givens[i]
            if g > 9 { return false }
            if g != 0 && g != solution[i] { return false }
        }
        switch mode {
        case .classic:
            return cages.isEmpty
        case .killer:
            return Puzzle.cagesAreValid(cages, solution: solution)
        case .minefield:
            // Not reached (routed above); kept so the switch stays exhaustive and safe.
            return MineRules.isValidPuzzle(self)
        }
    }

    /// True if `grid` has 81 digits and every row, column and box holds 1...9 exactly once.
    public static func isValidSolution(_ grid: [UInt8]) -> Bool {
        guard grid.count == 81 else { return false }
        for unit in Board.units {
            var seen: UInt16 = 0
            for i in unit {
                let v = grid[i]
                if v < 1 || v > 9 { return false }
                let bit = Board.bit(v)
                if seen & bit != 0 { return false }
                seen |= bit
            }
            if seen != Board.allDigits { return false }
        }
        return true
    }

    /// Cage checks against a full solution: exact partition of 0...80, each cage non-empty,
    /// 4-connected, without repeated digits, and `sum` equal to the solution digits.
    public static func cagesAreValid(_ cages: [Cage], solution: [UInt8]) -> Bool {
        guard solution.count == 81, !cages.isEmpty else { return false }
        var owner = [Int](repeating: -1, count: 81)
        for (k, cage) in cages.enumerated() {
            if cage.cells.isEmpty || cage.cells.count > 9 { return false }
            var digits: UInt16 = 0
            var total = 0
            for c in cage.cells {
                if c < 0 || c >= 81 { return false }
                if owner[c] != -1 { return false }
                owner[c] = k
                let v = solution[c]
                if v < 1 || v > 9 { return false }
                let bit = Board.bit(v)
                if digits & bit != 0 { return false }
                digits |= bit
                total += Int(v)
            }
            if total != cage.sum { return false }
        }
        for i in 0..<81 where owner[i] == -1 { return false }
        for (k, cage) in cages.enumerated() {
            if !isConnected(cage.cells, owner: owner, id: k) { return false }
        }
        return true
    }

    private static func isConnected(_ cells: [Int], owner: [Int], id: Int) -> Bool {
        guard let first = cells.first else { return false }
        var seen = [Bool](repeating: false, count: 81)
        var stack: [Int] = [first]
        seen[first] = true
        var reached = 0
        while let x = stack.popLast() {
            reached += 1
            for nb in Board.neighbors4[x] where owner[nb] == id && !seen[nb] {
                seen[nb] = true
                stack.append(nb)
            }
        }
        return reached == cells.count
    }
}
