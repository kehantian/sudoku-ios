import Foundation

/// A sum that `cells` distinct digits can make, with its number of digit combinations (teach E5, 杀手数独里的数).
public struct LessonSumCount: Hashable, Sendable {
    public let sum: Int
    public let count: Int

    public init(sum: Int, count: Int) {
        self.sum = sum
        self.count = count
    }
}

/// The numbers and small grids the 数学 lessons draw (teach E5, COPY-E5-E6-FINAL §3.1 and §7.1, PLAN-e4 §10.3). Pure
/// values: the app's figures only draw them, and `LessonMathTests` pins every number the card texts print.
public enum LessonMath {

    // MARK: - 杀手数独里的数 (f)

    /// Digit combinations (9-bit masks) of `cells` distinct digits summing to `sum`, from `CageCombinations.table`.
    public static func combinations(cells: Int, sum: Int) -> [UInt16] {
        return CageCombinations.masks(count: cells, sum: sum)
    }

    /// Every sum `cells` distinct digits can make, ascending, with its number of combinations.
    public static func sumCounts(cells: Int) -> [LessonSumCount] {
        var result: [LessonSumCount] = []
        guard cells >= 1 && cells <= 9 else { return result }
        for s in 0...CageCombinations.maxSum {
            let n: Int = CageCombinations.masks(count: cells, sum: s).count
            if n > 0 {
                result.append(LessonSumCount(sum: s, count: n))
            }
        }
        return result
    }

    /// Smallest and largest sum of `cells` distinct digits (2 cells: 3...17, 3 cells: 6...24); nil out of range.
    public static func sumRange(cells: Int) -> ClosedRange<Int>? {
        let counts: [LessonSumCount] = LessonMath.sumCounts(cells: cells)
        guard let first = counts.first, let last = counts.last else { return nil }
        return first.sum...last.sum
    }

    /// Sums with exactly one combination (2 cells: 3, 4, 16, 17; 3 cells: 6, 7, 23, 24).
    public static func uniqueSums(cells: Int) -> [Int] {
        let counts: [LessonSumCount] = LessonMath.sumCounts(cells: cells)
        return counts.filter { (c: LessonSumCount) -> Bool in c.count == 1 }
            .map { (c: LessonSumCount) -> Int in c.sum }
    }

    /// The digits of a mask, ascending.
    public static func digits(_ mask: UInt16) -> [Int] {
        var result: [Int] = []
        for d in 1...9 where mask & (UInt16(1) << UInt16(d - 1)) != 0 {
            result.append(d)
        }
        return result
    }

    /// Every digit d of `mask` replaced by 10 − d (1 ↔ 9, 2 ↔ 8, …; 5 stays).
    public static func mirror(_ mask: UInt16) -> UInt16 {
        var result: UInt16 = 0
        for d in LessonMath.digits(mask) {
            result |= UInt16(1) << UInt16(9 - d)
        }
        return result
    }

    /// The mirrored sum: `cells` digits summing to `sum` become `cells` digits summing to 10 × cells − sum.
    public static func mirrorSum(cells: Int, sum: Int) -> Int {
        return 10 * cells - sum
    }

    /// The rest of a house after a cage of `sum`: 45 − sum (a cage of 6 leaves 39).
    public static func rest(afterCage sum: Int) -> Int {
        return LessonMath.houseSum - sum
    }

    /// The odd digits 1, 3, 5, 7, 9.
    public static let oddDigits: [Int] = [1, 2, 3, 4, 5, 6, 7, 8, 9].filter { (d: Int) -> Bool in d % 2 == 1 }

    /// The row of the 「45 − 6 = 39」 figure (row 5, 0-based 4) in `SamplePuzzles.s1`: 7 9 3 6 8 4 2 1 5.
    public static let row45Row: Int = 4
    /// The lit cage of that row: r5c8 and r5c9, holding 1 and 5 (sum 6).
    public static let row45Cage: [Int] = [43, 44]
    /// The digits of that row in `SamplePuzzles.s1`.
    public static var row45Values: [UInt8] {
        let grid: [UInt8] = SamplePuzzles.grid(SamplePuzzles.s1)
        guard grid.count == 81 else { return [] }
        return House.row(LessonMath.row45Row).cells.map { (c: Int) -> UInt8 in grid[c] }
    }

    /// Sum of the lit cage of the row figure (6).
    public static var row45CageSum: Int {
        let grid: [UInt8] = SamplePuzzles.grid(SamplePuzzles.s1)
        guard grid.count == 81 else { return 0 }
        var total: Int = 0
        for c in LessonMath.row45Cage {
            total += Int(grid[c])
        }
        return total
    }

    // MARK: - 1 加到 9 (g)

    /// 1 + 2 + … + n.
    public static func gauss(_ n: Int) -> Int {
        return n * (n + 1) / 2
    }

    /// 1² + 2² + … + n².
    public static func squares(_ n: Int) -> Int {
        return n * (n + 1) * (2 * n + 1) / 6
    }

    /// One row, column or box: 45.
    public static let houseSum: Int = LessonMath.gauss(9)
    /// The whole grid, 9 rows: 405.
    public static let gridSum: Int = 9 * LessonMath.houseSum
    /// The pairs of the bar figure, each summing to 10; 5 is left in the middle.
    public static let gaussPairs: [[Int]] = [[1, 9], [2, 8], [3, 7], [4, 6]]
    /// The middle digit left over by `gaussPairs`.
    public static let gaussMiddle: Int = 5

    // MARK: - 给点涂颜色 (d)

    /// The cell whose 20 peers the figure joins (r5c5).
    public static let coloringCenter: Int = 40
    /// The row whose 9 dots the figure joins pairwise (row 5, 0-based 4).
    public static let coloringRow: Int = 4
    /// Three sample peers of `coloringCenter` for the first figure: one in its row, one in its column, one more in
    /// its box (r5c2, r2c5, r4c6).
    public static let coloringSamplePeers: [Int] = [37, 13, 32]

    /// The cells that may not share a digit with `cell` (same row, column or box): 20 for every cell.
    public static func peers(of cell: Int) -> [Int] {
        guard cell >= 0 && cell < Board.peers.count else { return [] }
        return Board.peers[cell]
    }

    /// Lines of the whole graph: 81 × 20 / 2 = 810.
    public static var peerLineCount: Int {
        var ends: Int = 0
        for p in Board.peers {
            ends += p.count
        }
        return ends / 2
    }

    // MARK: - 一共有多少种数独 (b)

    /// Filled 9 x 9 grids (VF-4), as printed; too large for `Int`.
    public static let filledGridsText: String = "6,670,903,752,021,072,936,960"
    /// The same, approximately.
    public static let filledGrids: Double = 6.670903752021072936960e21
    /// Essentially different grids (VF-5).
    public static let essentiallyDifferent: Int = 5_472_730_538
    /// Row orders that keep a sudoku: 3!³ inside the bands × 3! band orders = 1,296.
    public static let rowOrders: Int = 6 * 6 * 6 * 6
    /// Row orders × column orders × transpose or not: 3,359,232.
    public static let symmetries: Int = LessonMath.rowOrders * LessonMath.rowOrders * 2
    /// Digit relabellings: 9! = 362,880.
    public static let relabelings: Int = 362_880
    /// Disguises: 9! × 3,359,232 = 1,218,998,108,160 (「约 1.2 万亿」).
    public static let disguises: Int = LessonMath.relabelings * LessonMath.symmetries
    /// Seconds in the age of the universe, 13.8 billion years (VF-12).
    public static let universeSeconds: Double = 13.8e9 * 365.25 * 86_400

    /// Filled grids per person for a world `population` (8.1 or 8.2 billion → about 8 × 10¹¹, 「约 8000 亿」).
    public static func perPerson(population: Double) -> Double {
        guard population > 0 else { return 0 }
        return LessonMath.filledGrids / population
    }

    /// One grid per second: how many ages of the universe (about 15,318, 「约 1.5 万倍」).
    public static var universeAges: Double {
        return LessonMath.filledGrids / LessonMath.universeSeconds
    }

    /// `value` rounded to `digits` significant digits (8.236e11, 1 → 8e11).
    public static func significant(_ value: Double, _ digits: Int) -> Double {
        guard value > 0, digits > 0 else { return 0 }
        let magnitude: Double = floor(log10(value))
        let scale: Double = pow(10, magnitude - Double(digits - 1))
        return (value / scale).rounded() * scale
    }

    /// A whole number with ASCII comma groups ("5,472,730,538"), the same in every language.
    public static func grouped(_ value: Int) -> String {
        let digits: [Character] = Array(String(abs(value)))
        var out: String = value < 0 ? "-" : ""
        for (k, ch) in digits.enumerated() {
            if k > 0 && (digits.count - k) % 3 == 0 {
                out.append(",")
            }
            out.append(ch)
        }
        return out
    }

    /// The 4 x 4 sudoku of the row-swap figure (the solution of `LatinExercise.rules4`), row-major.
    public static let swap4: [UInt8] = [1, 2, 3, 4,
                                        3, 4, 1, 2,
                                        2, 1, 4, 3,
                                        4, 3, 2, 1]
    /// The two rows the figure swaps (rows 1 and 2: one band, so the result is still a sudoku).
    public static let swap4Rows: [Int] = [0, 1]

    /// `grid` (`size` x `size`, row-major) with rows `a` and `b` exchanged.
    public static func swapRows(_ grid: [UInt8], size: Int, _ a: Int, _ b: Int) -> [UInt8] {
        guard size > 0, grid.count == size * size, a >= 0, b >= 0, a < size, b < size else { return grid }
        var out: [UInt8] = grid
        for c in 0..<size {
            out[a * size + c] = grid[b * size + c]
            out[b * size + c] = grid[a * size + c]
        }
        return out
    }

    // MARK: - 拉丁方与 36 军官 (a)

    /// The 4 x 4 Latin square of the first figure: the solution of `LatinExercise.latin4` (no boxes).
    public static let latinSquare: [UInt8] = [1, 2, 3, 4,
                                              2, 3, 4, 1,
                                              3, 4, 1, 2,
                                              4, 1, 2, 3]

    /// The 3 x 3 pair (facts.py [pair3]): colour A = (r + c) mod 3, shape B = (2r + c) mod 3; every colour / shape
    /// pair once.
    public static let pair3Colors: [Int] = LessonMath.square(3) { (r: Int, c: Int) -> Int in (r + c) % 3 }
    public static let pair3Shapes: [Int] = LessonMath.square(3) { (r: Int, c: Int) -> Int in (2 * r + c) % 3 }

    /// An attempt for the 36 officers: ranks (r + c) mod 6 and regiments (r − c) mod 6 are both Latin, but some
    /// rank / regiment pairs repeat (no 6 x 6 pair is possible), so one officer would have to stand twice.
    public static let officerRanks: [Int] = LessonMath.square(6) { (r: Int, c: Int) -> Int in (r + c) % 6 }
    public static let officerRegiments: [Int] = LessonMath.square(6) { (r: Int, c: Int) -> Int in (r + 5 * c) % 6 }

    /// The first two cells (reading order) holding the same rank and the same regiment: r1c1 and r4c4.
    public static var officerClash: [Int] {
        let n: Int = 36
        for a in 0..<n {
            for b in (a + 1)..<n where officerRanks[a] == officerRanks[b] && officerRegiments[a] == officerRegiments[b] {
                return [a, b]
            }
        }
        return []
    }

    /// Each value 0..<size once in every row and column of `values` (`size` x `size`, row-major).
    public static func isLatin(_ values: [Int], size: Int) -> Bool {
        guard size > 0, values.count == size * size else { return false }
        for i in 0..<size {
            var row: Set<Int> = []
            var column: Set<Int> = []
            for j in 0..<size {
                row.insert(values[i * size + j])
                column.insert(values[j * size + i])
            }
            if row.count != size || column.count != size {
                return false
            }
        }
        return true
    }

    /// A `size` x `size` grid, row-major, from `value(row, column)`.
    private static func square(_ size: Int, _ value: (Int, Int) -> Int) -> [Int] {
        var result: [Int] = []
        for r in 0..<size {
            for c in 0..<size {
                result.append(value(r, c))
            }
        }
        return result
    }
}

// MARK: - teach E5c: 正好一次 (e), 开关和等式 (h), 换个样子 (i), 更大的数独 (j)

extension LessonMath {

    // MARK: 正好一次 / 开关和等式

    /// Exact-cover conditions of an `n` x `n` sudoku: each cell, each row-digit, column-digit and box-digit once
    /// (9 x 9: 324; the 4 x 4 figure: 64). Also the equations of the 0/1 model.
    public static func coverConditions(_ n: Int) -> Int {
        return 4 * n * n
    }

    /// Choices 「第几行第几列填几」 of an `n` x `n` sudoku (9 x 9: 729; 4 x 4: 64). Also the switches of the 0/1 model.
    public static func coverChoices(_ n: Int) -> Int {
        return n * n * n
    }

    /// Conditions each choice satisfies: its cell, its row-digit, its column-digit, its box-digit.
    public static let coverTicksPerChoice: Int = 4

    /// Size and box side of the drawn exact-cover matrix (4 x 4 with 2 x 2 boxes: 64 x 64).
    public static let coverFigureSize: Int = 4
    public static let coverFigureBox: Int = 2

    /// Row of the choice "digit `digit` (1...n) in row `row`, column `column`" (0-based) of the exact-cover matrix:
    /// cells in reading order, digits inside a cell.
    public static func coverChoice(row: Int, column: Int, digit: Int, size n: Int) -> Int {
        return (row * n + column) * n + digit - 1
    }

    /// The 4 condition columns (ascending: cell, row-digit, column-digit, box-digit) the choice ticks, for an
    /// `n` x `n` board with `box` x `box` boxes.
    public static func coverColumns(row: Int, column: Int, digit: Int, size n: Int, box: Int) -> [Int] {
        guard n > 0, box > 0, n % box == 0 else { return [] }
        let boxIndex: Int = (row / box) * (n / box) + column / box
        return [row * n + column, n * n + row * n + digit - 1, 2 * n * n + column * n + digit - 1,
                3 * n * n + boxIndex * n + digit - 1]
    }

    /// The matrix rows (choices) of a filled `grid`: one per cell, in reading order (`swap4`: 16 rows).
    public static func coverSolutionRows(_ grid: [UInt8], size n: Int) -> [Int] {
        guard n > 0, grid.count == n * n else { return [] }
        var rows: [Int] = []
        for cell in 0..<(n * n) {
            let d: Int = Int(grid[cell])
            guard d >= 1 && d <= n else { return [] }
            rows.append(LessonMath.coverChoice(row: cell / n, column: cell % n, digit: d, size: n))
        }
        return rows
    }

    /// The choice the figure lights on its second card: digit 1 in row 1, column 1.
    public static let coverLitChoice: Int = 0

    /// The 0/1 model's cage line (开关和等式, card 3): a 2-cell cage of 10 whose switches 3 and 7 are on.
    public static let ipCageSum: Int = 10
    public static let ipCageDigits: [Int] = [3, 7]
    /// The cell of the equation figure (card 2): its switch 4 is on, the other 8 off, so they add up to 1.
    public static let ipEquationDigit: Int = 4

    // MARK: 换个样子

    /// The `size` x `size` matrix (row-major, 0 or 1) that swaps rows `a` and `b` when it multiplies a board from the
    /// left: one 1 in every row and column.
    public static func permutationMatrix(size: Int, swapping a: Int, _ b: Int) -> [Int] {
        guard size > 0 else { return [] }
        var m: [Int] = [Int](repeating: 0, count: size * size)
        for r in 0..<size {
            var source: Int = r
            if r == a {
                source = b
            } else if r == b {
                source = a
            }
            if source >= 0 && source < size {
                m[r * size + source] = 1
            }
        }
        return m
    }

    /// `matrix` (`size` x `size`, row-major) times `grid` (`size` x `size`, row-major).
    public static func multiply(_ matrix: [Int], _ grid: [UInt8], size: Int) -> [Int] {
        guard size > 0, matrix.count == size * size, grid.count == size * size else { return [] }
        var out: [Int] = []
        for r in 0..<size {
            for c in 0..<size {
                var total: Int = 0
                for k in 0..<size {
                    total += matrix[r * size + k] * Int(grid[k * size + c])
                }
                out.append(total)
            }
        }
        return out
    }

    /// n!.
    public static func factorial(_ n: Int) -> Int {
        guard n > 1 else { return 1 }
        var result: Int = 1
        for k in 2...n {
            result *= k
        }
        return result
    }

    /// Row orders that keep every sudoku with `box`-row bands a sudoku: rows inside each band (box!^box) times band
    /// orders (box!): 9 x 9 (box 3) 1,296; 4 x 4 (box 2) 8.
    public static func bandRowOrders(box: Int) -> Int {
        var result: Int = 1
        for _ in 0..<max(box, 0) {
            result *= LessonMath.factorial(box)
        }
        return result * LessonMath.factorial(box)
    }

    /// A row order (`order[r]` = the old row moved to row r) keeps the bands of `box` rows together: the rows of every
    /// new band come from one old band.
    public static func keepsBands(_ order: [Int], box: Int) -> Bool {
        guard box > 0, order.count == box * box else { return false }
        for band in 0..<box {
            let source: Int = order[band * box] / box
            for k in 0..<box where order[band * box + k] / box != source {
                return false
            }
        }
        return Set(order).count == order.count
    }

    // MARK: 更大的数独

    /// Box sides of the four boards: 4 x 4, 9 x 9, 16 x 16, 25 x 25.
    public static let growthBoxes: [Int] = [2, 3, 4, 5]

    /// Side of the board with `box` x `box` boxes (n²): 4, 9, 16, 25.
    public static func growthSide(_ box: Int) -> Int {
        return box * box
    }

    /// Cells n⁴: 16, 81, 256, 625.
    public static func growthCells(_ box: Int) -> Int {
        let side: Int = LessonMath.growthSide(box)
        return side * side
    }

    /// Choices n⁶ (「第几行第几列填几」): 64, 729, 4,096, 15,625.
    public static func growthChoices(_ box: Int) -> Int {
        return LessonMath.coverChoices(LessonMath.growthSide(box))
    }

    /// Filled 4 x 4 grids (VF-6), pinned by an exhaustive count in `LessonMathTests`.
    public static let filledGrids4: Int = 288

    /// log10 of the filled grids of the board with `box` x `box` boxes; nil when not known exactly (16 x 16, 25 x 25).
    public static func growthGridsLog10(_ box: Int) -> Double? {
        switch box {
        case 2:
            return log10(Double(LessonMath.filledGrids4))
        case 3:
            return log10(LessonMath.filledGrids)
        default:
            return nil
        }
    }
}

// MARK: - 为什么总是 45 (teach E5b, COPY-E5-E6-FINAL §3.2, facts.py [fig.sum45])

extension LessonMath {
    /// The drawn killer row of card 3 (row 5, 0-based 4): cages 5+9 (r5c1–r5c2, 14), 1+8 (r5c3–r5c4, 9) and
    /// 2+3+4+6 (r5c6–r5c9, 15) lie wholly inside the row; r5c5 is in none of them and must be 45 − 38 = 7.
    public static let sum45Row: Int = 4
    /// A valid row behind the figure: 5 9 1 8 7 2 3 4 6 (each digit once; the figure shows only the cage sums).
    public static let sum45RowDigits: [UInt8] = [5, 9, 1, 8, 7, 2, 3, 4, 6]
    /// The cages wholly inside the row, left to right.
    public static let sum45Cages: [Cage] = [Cage(cells: [36, 37], sum: 14), Cage(cells: [38, 39], sum: 9),
                                            Cage(cells: [41, 42, 43, 44], sum: 15)]
    /// The row's cell outside every cage: r5c5.
    public static let sum45LooseCell: Int = 40

    /// The cages of the row together: 14 + 9 + 15 = 38.
    public static var sum45CageTotal: Int {
        var total: Int = 0
        for cage in LessonMath.sum45Cages {
            total += cage.sum
        }
        return total
    }

    /// The loose cell's digit: 45 − 38 = 7.
    public static var sum45LooseDigit: Int {
        return LessonMath.houseSum - LessonMath.sum45CageTotal
    }
}

// MARK: - 两格的 45, 每组都有的数, 两个笼子抢数 (teach E6, COPY-E5-E6-FINAL §3.4, facts.py [fig.pair45] [fig.diff]
// [c2s14] [c3s8] [c3s22] [clash10])

extension LessonMath {
    /// The drawn row of 两格的 45 (row 5, 0-based 4) and of 两个笼子抢数.
    public static let pairRow: Int = 4
    /// 两格的 45 cards 1–2: cages 6+8 (r5c1–r5c2, 14), 2+7 (r5c3–r5c4, 9) and 1+3+4 (r5c6–r5c8, 8) lie wholly inside
    /// the row; r5c5 and r5c9 are in none of them and make 45 − 31 = 14 (a valid row: 6 8 2 7 5 1 3 4 9).
    public static let pairSumRowDigits: [UInt8] = [6, 8, 2, 7, 5, 1, 3, 4, 9]
    public static let pairSumCages: [Cage] = [Cage(cells: [36, 37], sum: 14), Cage(cells: [38, 39], sum: 9),
                                              Cage(cells: [41, 42, 43], sum: 8)]
    public static let pairSumCells: [Int] = [40, 44]

    /// The cages of the row together: 14 + 9 + 8 = 31.
    public static var pairSumCageTotal: Int {
        var total: Int = 0
        for cage in LessonMath.pairSumCages {
            total += cage.sum
        }
        return total
    }

    /// What the two loose cells make: 45 − 31 = 14.
    public static var pairSumValue: Int {
        return LessonMath.houseSum - LessonMath.pairSumCageTotal
    }

    /// 两格的 45 card 3: cages 5+9 (r5c1–r5c2, 14), 3+6 (r5c3–r5c4, 9) and 2+4+7+8 in r5c6–r5c9 plus 3 in r6c8
    /// (24) cover 8 cells of row 5 and stick out one cell; 14 + 9 + 24 = 47 = 45 + 2, so r6c8 (3) is 2 more than the
    /// uncovered r5c5 (1). The row's 3 (r5c3) is outside r6c8's box and column. Row: 5 9 3 6 1 2 4 7 8.
    public static let pairDiffRowDigits: [UInt8] = [5, 9, 3, 6, 1, 2, 4, 7, 8]
    public static let pairDiffCages: [Cage] = [Cage(cells: [36, 37], sum: 14), Cage(cells: [38, 39], sum: 9),
                                               Cage(cells: [41, 42, 43, 44, 52], sum: 24)]
    public static let pairDiffInnie: Int = 40
    public static let pairDiffOutie: Int = 52
    public static let pairDiffInnieDigit: UInt8 = 1
    public static let pairDiffOutieDigit: UInt8 = 3

    /// 每组都有的数 cards 1–2: a 3-cell cage of 8 in box 5 (r4c4, r4c5, r5c4); its combinations 1+2+5 and 1+3+4 both
    /// hold 1, so the box's six other cells cannot be 1.
    public static let lockCage: Cage = Cage(cells: [30, 31, 39], sum: 8)
    public static let lockBox: Int = 4
    public static let lockDigit: UInt8 = 1

    /// The cage's combinations (1+2+5, 1+3+4; ascending masks).
    public static var lockCombos: [UInt16] {
        return CageCombinations.masks(count: LessonMath.lockCage.cells.count, sum: LessonMath.lockCage.sum)
    }

    /// The cells of box 5 outside the cage (they lose the 1), ascending.
    public static var lockOthers: [Int] {
        let cage: [Int] = LessonMath.lockCage.cells
        return House.box(LessonMath.lockBox).cells.filter { (c: Int) -> Bool in !cage.contains(c) }
    }

    /// 两个笼子抢数: in row 5, the left cage r5c2–r5c3 makes 10 and the right cage r5c6–r5c8 makes 22. 22 in 3 cells is
    /// only 5+8+9 or 6+7+9, both with 9, so the left cage cannot be 1+9 and keeps 2+8, 3+7, 4+6.
    public static let clashLeft: Cage = Cage(cells: [37, 38], sum: 10)
    public static let clashRight: Cage = Cage(cells: [41, 42, 43], sum: 22)

    /// Combinations of the right cage (5+8+9, 6+7+9).
    public static var clashRightCombos: [UInt16] {
        return CageCombinations.masks(count: LessonMath.clashRight.cells.count, sum: LessonMath.clashRight.sum)
    }

    /// The digit every combination of the right cage holds (9).
    public static var clashShared: UInt8 {
        var mask: UInt16 = Board.allDigits
        for m in LessonMath.clashRightCombos {
            mask &= m
        }
        return mask == 0 ? 0 : UInt8(mask.trailingZeroBitCount + 1)
    }

    /// Combinations of the left cage that keep the shared digit out (2+8, 3+7, 4+6) and the one dropped (1+9).
    public static var clashLeftKept: [UInt16] {
        let bit: UInt16 = Board.bit(LessonMath.clashShared)
        return CageCombinations.masks(count: LessonMath.clashLeft.cells.count, sum: LessonMath.clashLeft.sum).filter {
            (m: UInt16) -> Bool in m & bit == 0
        }
    }

    public static var clashLeftDropped: [UInt16] {
        let bit: UInt16 = Board.bit(LessonMath.clashShared)
        return CageCombinations.masks(count: LessonMath.clashLeft.cells.count, sum: LessonMath.clashLeft.sum).filter {
            (m: UInt16) -> Bool in m & bit != 0
        }
    }
}
