import Foundation

/// A house of a `LatinExercise` with a repeated digit (the mini board's status line: 「同一行有两个 3。」).
public struct LatinConflict: Hashable, Sendable {
    /// Row, column or box of the small board (0-based indices, same enum as the 9 x 9 board).
    public let house: House
    public let digit: UInt8

    public init(house: House, digit: UInt8) {
        self.house = house
        self.digit = digit
    }
}

/// A small tappable board (teach E4c, PLAN-e4 §9.3): a `size` x `size` Latin square, with boxes of
/// `boxRows` x `boxColumns` (0 = no boxes, a plain Latin square). Cell `i = row * size + column`. Pure value: the
/// app keeps it in `LessonModel` while the lesson is open and never saves it.
public struct LatinExercise: Hashable, Sendable {
    public let size: Int
    public let boxRows: Int
    public let boxColumns: Int
    /// `size * size` digits, 0 = empty.
    public let givens: [UInt8]
    public private(set) var values: [UInt8]

    /// Box dimensions that do not tile the board (`boxRows * boxColumns != size`, or a dimension that does not
    /// divide `size`, e.g. 4 x 2 boxes on a 4 x 4 board) are normalised to the no-box configuration 0 x 0, so `units`
    /// never names a cell outside the board.
    public init(size: Int, boxRows: Int, boxColumns: Int, givens: [UInt8]) {
        let n: Int = max(size, 1)
        self.size = n
        let tiles: Bool = LatinExercise.boxesTile(size: n, boxRows: boxRows, boxColumns: boxColumns)
        self.boxRows = tiles ? boxRows : 0
        self.boxColumns = tiles ? boxColumns : 0
        var cells: [UInt8] = []
        cells.reserveCapacity(n * n)
        for i in 0..<(n * n) {
            let d: UInt8 = i < givens.count ? givens[i] : 0
            cells.append(Int(d) <= n ? d : 0)
        }
        self.givens = cells
        self.values = cells
    }

    /// 数独是什么, card 5: 4 x 4 with 2 x 2 boxes, 6 givens, exactly one solution
    /// (1 2 3 4 / 3 4 1 2 / 2 1 4 3 / 4 3 2 1; pinned by `LatinExerciseTests.testRules4IsUnique`).
    ///
    ///     . 2 | . 4
    ///     3 . | . .
    ///     ----+----
    ///     . . | 4 .
    ///     4 . | . 1
    public static let rules4: LatinExercise = LatinExercise(size: 4, boxRows: 2, boxColumns: 2,
                                                            givens: [0, 2, 0, 4,
                                                                     3, 0, 0, 0,
                                                                     0, 0, 4, 0,
                                                                     4, 0, 0, 1])

    /// 拉丁方与 36 军官, card 2 (teach E5): 4 x 4 WITHOUT boxes (rows and columns only), 6 givens, exactly one
    /// solution as a Latin square, the cyclic 1 2 3 4 / 2 3 4 1 / 3 4 1 2 / 4 1 2 3, which is not a sudoku with
    /// 2 x 2 boxes (pinned by `LatinExerciseTests.testLatin4IsUniqueWithoutBoxes`).
    ///
    ///     . 2 . .
    ///     . . 4 .
    ///     3 . . 2
    ///     . 1 . 3
    public static let latin4: LatinExercise = LatinExercise(size: 4, boxRows: 0, boxColumns: 0,
                                                            givens: [0, 2, 0, 0,
                                                                     0, 0, 4, 0,
                                                                     3, 0, 0, 2,
                                                                     0, 1, 0, 3])

    /// The exercise of `LessonCardKind.exercise(name)`: "rules4", "latin4"; nil for another name.
    public static func named(_ name: String) -> LatinExercise? {
        switch name {
        case "rules4":
            return LatinExercise.rules4
        case "latin4":
            return LatinExercise.latin4
        default:
            return nil
        }
    }

    /// `boxRows` x `boxColumns` boxes tile a `size` x `size` board into exactly `size` boxes.
    public static func boxesTile(size: Int, boxRows: Int, boxColumns: Int) -> Bool {
        guard size > 0, boxRows > 0, boxColumns > 0 else { return false }
        return boxRows * boxColumns == size && size % boxRows == 0 && size % boxColumns == 0
    }

    public var cellCount: Int {
        return size * size
    }

    public func isGiven(_ cell: Int) -> Bool {
        return cell >= 0 && cell < givens.count && givens[cell] != 0
    }

    /// Puts `digit` (1...size) into an empty, non-given cell; false on a given, an index out of range or a digit out
    /// of range (nothing changes then).
    @discardableResult
    public mutating func set(_ digit: UInt8, at cell: Int) -> Bool {
        guard cell >= 0, cell < values.count, givens[cell] == 0, digit >= 1, Int(digit) <= size else { return false }
        values[cell] = digit
        return true
    }

    /// Empties a non-given cell.
    public mutating func clear(at cell: Int) {
        guard cell >= 0, cell < values.count, givens[cell] == 0 else { return }
        values[cell] = 0
    }

    /// Back to the givens.
    public mutating func reset() {
        values = givens
    }

    /// Rows, then columns, then boxes (if any); each a list of cells in reading order.
    public var units: [(house: House, cells: [Int])] {
        var result: [(house: House, cells: [Int])] = []
        let n: Int = size
        for r in 0..<n {
            var cells: [Int] = []
            for c in 0..<n { cells.append(r * n + c) }
            result.append((house: House.row(r), cells: cells))
        }
        for c in 0..<n {
            var cells: [Int] = []
            for r in 0..<n { cells.append(r * n + c) }
            result.append((house: House.column(c), cells: cells))
        }
        if LatinExercise.boxesTile(size: n, boxRows: boxRows, boxColumns: boxColumns) {
            let perRow: Int = n / boxColumns
            for b in 0..<n {
                let r0: Int = (b / perRow) * boxRows
                let c0: Int = (b % perRow) * boxColumns
                var cells: [Int] = []
                for i in 0..<boxRows {
                    for j in 0..<boxColumns {
                        cells.append((r0 + i) * n + c0 + j)
                    }
                }
                result.append((house: House.box(b), cells: cells))
            }
        }
        return result
    }

    /// Cells that share their digit with another cell of a row, column or box, ascending.
    public var conflicts: [Int] {
        var marked: Set<Int> = []
        for unit in units {
            for a in unit.cells where values[a] != 0 {
                for b in unit.cells where b != a && values[b] == values[a] {
                    marked.insert(a)
                }
            }
        }
        return marked.sorted()
    }

    /// The first house (rows, then columns, then boxes) holding a digit twice, with that digit; nil if none.
    public var firstConflict: LatinConflict? {
        for unit in units {
            var seen: Set<UInt8> = []
            for c in unit.cells {
                let d: UInt8 = values[c]
                if d == 0 { continue }
                if seen.contains(d) {
                    return LatinConflict(house: unit.house, digit: d)
                }
                seen.insert(d)
            }
        }
        return nil
    }

    /// The house of `firstConflict`.
    public var conflictHouse: House? {
        return firstConflict?.house
    }

    /// Every cell filled and no repeat.
    public var isSolved: Bool {
        if values.contains(0) { return false }
        return firstConflict == nil
    }

    /// Number of ways to fill the givens of `exercise` (its current values are ignored), counting up to `limit`.
    /// 0 when the givens already repeat a digit.
    public static func solutionCount(_ exercise: LatinExercise, limit: Int) -> Int {
        var board: LatinExercise = exercise
        board.reset()
        if board.firstConflict != nil { return 0 }
        let n: Int = board.size
        var peers: [[Int]] = [[Int]](repeating: [], count: n * n)
        for unit in board.units {
            for a in unit.cells {
                for b in unit.cells where b != a && !peers[a].contains(b) {
                    peers[a].append(b)
                }
            }
        }
        var values: [UInt8] = board.values
        var found: Int = 0
        LatinExercise.count(&values, peers: peers, size: n, limit: max(limit, 1), found: &found)
        return found
    }

    private static func count(_ values: inout [UInt8], peers: [[Int]], size: Int, limit: Int, found: inout Int) {
        if found >= limit { return }
        guard let cell = values.firstIndex(of: 0) else {
            found += 1
            return
        }
        for raw in 1...size {
            let d: UInt8 = UInt8(raw)
            var free: Bool = true
            for q in peers[cell] where values[q] == d {
                free = false
                break
            }
            if !free { continue }
            values[cell] = d
            LatinExercise.count(&values, peers: peers, size: size, limit: limit, found: &found)
            values[cell] = 0
            if found >= limit { return }
        }
    }
}
