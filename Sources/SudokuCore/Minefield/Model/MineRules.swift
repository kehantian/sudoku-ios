import Foundation

/// Rules of the minefield mode that depend only on the mine layout (plan §1.1).
/// M1 scope: layout validity and clue numbers. Puzzle-encoding checks, completion and error marking come later.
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
