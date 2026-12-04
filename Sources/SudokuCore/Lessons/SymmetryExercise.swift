import Foundation

/// A move of the 换个样子 board (teach E5c, COPY-E5-E6-FINAL §4.4): swap rows 1 and 2 (one band), swap columns 1 and 2
/// (one stack), or mirror on the main diagonal (rows and columns trade places). Each keeps a valid sudoku.
public enum SymmetryMove: String, Hashable, Sendable, CaseIterable {
    case swapRows
    case swapColumns
    case mirror
}

/// The tappable 4 x 4 board of 换个样子 (teach E5c, `LessonCardKind.exercise("sym4")`): a filled 4 x 4 sudoku with
/// 2 x 2 boxes and three keys. Pure value: the app keeps it in `LessonModel` while the lesson is open and never saves
/// it. Cell `i = row * size + column`.
public struct SymmetryExercise: Hashable, Sendable {
    public let size: Int
    public let boxRows: Int
    public let boxColumns: Int
    /// The board the exercise starts from (and returns to on reset), row-major.
    public let start: [UInt8]
    public private(set) var values: [UInt8]
    /// The last move made; nil at the start and after `reset()`.
    public private(set) var lastMove: SymmetryMove?

    public init(size: Int, boxRows: Int, boxColumns: Int, start: [UInt8]) {
        let n: Int = max(size, 1)
        self.size = n
        self.boxRows = boxRows
        self.boxColumns = boxColumns
        var cells: [UInt8] = []
        cells.reserveCapacity(n * n)
        for i in 0..<(n * n) {
            cells.append(i < start.count ? start[i] : 0)
        }
        self.start = cells
        self.values = cells
        self.lastMove = nil
    }

    /// 换个样子, card 1: the 4 x 4 sudoku of the row-swap figure (`LessonMath.swap4`, the solution of
    /// `LatinExercise.rules4`): 1 2 3 4 / 3 4 1 2 / 2 1 4 3 / 4 3 2 1.
    public static let sym4: SymmetryExercise = SymmetryExercise(size: 4, boxRows: 2, boxColumns: 2,
                                                                start: LessonMath.swap4)

    /// The exercise of `LessonCardKind.exercise(name)`: "sym4"; nil for another name.
    public static func named(_ name: String) -> SymmetryExercise? {
        switch name {
        case "sym4":
            return SymmetryExercise.sym4
        default:
            return nil
        }
    }

    public var cellCount: Int {
        return size * size
    }

    /// The board differs from its start (the status line: 「变了样，还是一个数独。」).
    public var isChanged: Bool {
        return values != start
    }

    /// The board is still a sudoku (every row, column and box holds 1...size once).
    public var isValid: Bool {
        return SymmetryExercise.isValidSudoku(values, size: size, boxRows: boxRows, boxColumns: boxColumns)
    }

    /// The two rows (`swapRows`) or columns (`swapColumns`) a move exchanges: the first two, one band / one stack.
    public static let swappedLines: [Int] = [0, 1]

    /// Applies `move` to the board.
    public mutating func apply(_ move: SymmetryMove) {
        values = SymmetryExercise.applying(move, to: values, size: size)
        lastMove = move
    }

    /// Back to the start.
    public mutating func reset() {
        values = start
        lastMove = nil
    }

    /// `grid` (`size` x `size`, row-major) after `move`.
    public static func applying(_ move: SymmetryMove, to grid: [UInt8], size: Int) -> [UInt8] {
        let a: Int = SymmetryExercise.swappedLines[0]
        let b: Int = SymmetryExercise.swappedLines[1]
        switch move {
        case .swapRows:
            return LessonMath.swapRows(grid, size: size, a, b)
        case .swapColumns:
            return SymmetryExercise.swapColumns(grid, size: size, a, b)
        case .mirror:
            return SymmetryExercise.transpose(grid, size: size)
        }
    }

    /// `grid` with columns `a` and `b` exchanged (unchanged when the shape or an index is out of range).
    public static func swapColumns(_ grid: [UInt8], size: Int, _ a: Int, _ b: Int) -> [UInt8] {
        guard size > 0, grid.count == size * size, a >= 0, b >= 0, a < size, b < size else { return grid }
        var out: [UInt8] = grid
        for r in 0..<size {
            out[r * size + a] = grid[r * size + b]
            out[r * size + b] = grid[r * size + a]
        }
        return out
    }

    /// `grid` mirrored on the main diagonal: cell (r, c) takes the digit of (c, r).
    public static func transpose(_ grid: [UInt8], size: Int) -> [UInt8] {
        guard size > 0, grid.count == size * size else { return grid }
        var out: [UInt8] = grid
        for r in 0..<size {
            for c in 0..<size {
                out[r * size + c] = grid[c * size + r]
            }
        }
        return out
    }

    /// Every row, column and box (`boxRows` x `boxColumns`) of `grid` holds 1...size exactly once.
    public static func isValidSudoku(_ grid: [UInt8], size: Int, boxRows: Int, boxColumns: Int) -> Bool {
        guard size > 0, grid.count == size * size,
              LatinExercise.boxesTile(size: size, boxRows: boxRows, boxColumns: boxColumns) else { return false }
        var units: [[Int]] = []
        for i in 0..<size {
            var row: [Int] = []
            var column: [Int] = []
            for j in 0..<size {
                row.append(i * size + j)
                column.append(j * size + i)
            }
            units.append(row)
            units.append(column)
        }
        let perRow: Int = size / boxColumns
        for box in 0..<size {
            let r0: Int = (box / perRow) * boxRows
            let c0: Int = (box % perRow) * boxColumns
            var cells: [Int] = []
            for i in 0..<boxRows {
                for j in 0..<boxColumns {
                    cells.append((r0 + i) * size + c0 + j)
                }
            }
            units.append(cells)
        }
        for unit in units {
            var seen: Set<UInt8> = []
            for cell in unit {
                let d: UInt8 = grid[cell]
                if d < 1 || Int(d) > size || seen.contains(d) {
                    return false
                }
                seen.insert(d)
            }
        }
        return true
    }
}
