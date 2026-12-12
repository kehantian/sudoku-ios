import Foundation
import SudokuCore

/// Independent brute-force counter for minefield puzzles (tests only, plan §7.1 `BruteMineCounter`).
///
/// Row-major DFS over cells 0...80 with bound checks only: after each cell, every unit and every clue it touches must
/// still satisfy `mines <= target <= mines + undecided`. No propagation queue, no branching heuristic, its own unit
/// and neighbour tables built from row/column arithmetic: it shares no code with `MineSolver` (nor with
/// `MineGeometry`), so one bug cannot hide in both.
struct BruteMineCounter {
    struct Result {
        var count = 0
        var nodes = 0
        var capped = false
        /// First solution found, as 81 flags (true = mine).
        var first: [Bool]?
    }

    let n: Int
    let isOpen: [Bool]
    /// Clue of each open cell (ignored elsewhere).
    let clue: [Int]
    /// Per cell: -1 free, 0 must be safe, 1 must be a mine, -2 impossible (contradictory facts).
    let fixed: [Int]
    /// Per cell: open cells whose clue counts this cell.
    let watchers: [[Int]]
    /// Per cell: its row, column and box unit indices (0...8, 9...17, 18...26).
    let unitsOfCell: [[Int]]
    /// Per cell: number of king-move neighbours.
    let neighbourCount: [Int]

    /// `open`: 81 flags; `clues`: 81 entries (used on open cells); `known`: optional 81 entries with 1 = mine,
    /// 2 = safe, 0 = free.
    init(n: Int, open: [Bool], clues: [Int], known: [Int]? = nil) {
        precondition(open.count == 81 && clues.count == 81)
        self.n = n
        self.isOpen = open
        self.clue = clues
        var fixed: [Int] = Array(repeating: -1, count: 81)
        for i in 0..<81 {
            var f = open[i] ? 0 : -1
            if let known = known {
                let k = known[i] == 1 ? 1 : (known[i] == 2 ? 0 : -1)
                if k >= 0 {
                    if f >= 0 && f != k { f = -2 } else { f = k }
                }
            }
            fixed[i] = f
        }
        self.fixed = fixed
        var watchers: [[Int]] = Array(repeating: [], count: 81)
        var counts: [Int] = Array(repeating: 0, count: 81)
        var units: [[Int]] = []
        for i in 0..<81 {
            let r = i / 9
            let c = i % 9
            units.append([r, 9 + c, 18 + (r / 3) * 3 + c / 3])
            for rr in max(0, r - 1)...min(8, r + 1) {
                for cc in max(0, c - 1)...min(8, c + 1) where rr != r || cc != c {
                    counts[i] += 1
                    let j = rr * 9 + cc
                    if open[j] { watchers[i].append(j) }
                }
            }
        }
        self.watchers = watchers
        self.unitsOfCell = units
        self.neighbourCount = counts
    }

    /// Reads a spec through its public data only (open flags, clues) plus optional known marks.
    init(spec: MineSpec, known: [MineMark]? = nil) {
        var open: [Bool] = []
        var clues: [Int] = []
        for i in 0..<81 {
            open.append(spec.open.contains(i))
            clues.append(Int(spec.clues[i]))
        }
        var knownValues: [Int]?
        if let known = known {
            knownValues = known.map { mark in Int(mark.rawValue) }
        }
        self.init(n: spec.n, open: open, clues: clues, known: knownValues)
    }

    func count(limit: Int, nodeCap: Int = Int.max) -> Result {
        var search = Search(counter: self, limit: limit, nodeCap: nodeCap)
        search.dfs(0)
        return search.result
    }

    private struct Search {
        let counter: BruteMineCounter
        let limit: Int
        let nodeCap: Int
        var unitMines: [Int] = Array(repeating: 0, count: 27)
        var unitFree: [Int] = Array(repeating: 9, count: 27)
        var clueMines: [Int] = Array(repeating: 0, count: 81)
        var clueFree: [Int]
        var values: [Bool] = Array(repeating: false, count: 81)
        var result = Result()

        init(counter: BruteMineCounter, limit: Int, nodeCap: Int) {
            self.counter = counter
            self.limit = limit
            self.nodeCap = nodeCap
            self.clueFree = counter.neighbourCount
        }

        mutating func dfs(_ i: Int) {
            if result.count >= limit || result.capped { return }
            if result.nodes >= nodeCap {
                result.capped = true
                return
            }
            result.nodes += 1
            if i == 81 {
                result.count += 1
                if result.first == nil { result.first = values }
                return
            }
            let f = counter.fixed[i]
            if f == -2 { return }
            for v in 0..<2 {
                if f >= 0 && f != v { continue }
                place(i, v, 1)
                if fits(i) {
                    values[i] = v == 1
                    dfs(i + 1)
                }
                place(i, v, -1)
                if result.count >= limit || result.capped { return }
            }
        }

        mutating func place(_ i: Int, _ v: Int, _ sign: Int) {
            for u in counter.unitsOfCell[i] {
                unitMines[u] += sign * v
                unitFree[u] -= sign
            }
            for j in counter.watchers[i] {
                clueMines[j] += sign * v
                clueFree[j] -= sign
            }
        }

        func fits(_ i: Int) -> Bool {
            let n = counter.n
            for u in counter.unitsOfCell[i] {
                if unitMines[u] > n || unitMines[u] + unitFree[u] < n { return false }
            }
            for j in counter.watchers[i] {
                let c = counter.clue[j]
                if clueMines[j] > c || clueMines[j] + clueFree[j] < c { return false }
            }
            return true
        }
    }
}

/// All 46,656 layouts with one mine per row, column and box, enumerated independently of `MineLayoutSampler`:
/// row by row, the mine's column, with distinct columns and one mine per box. `columns[r]` is the mine column of
/// row r.
enum MineN1Layouts {
    static let all: [[Int]] = {
        var result: [[Int]] = []
        result.reserveCapacity(46_656)
        var columns: [Int] = Array(repeating: 0, count: 9)
        var usedColumn: [Bool] = Array(repeating: false, count: 9)
        var usedBox: [Bool] = Array(repeating: false, count: 9)
        func place(_ r: Int) {
            if r == 9 {
                result.append(columns)
                return
            }
            for c in 0..<9 {
                let b = (r / 3) * 3 + c / 3
                if usedColumn[c] || usedBox[b] { continue }
                usedColumn[c] = true
                usedBox[b] = true
                columns[r] = c
                place(r + 1)
                usedColumn[c] = false
                usedBox[b] = false
            }
        }
        place(0)
        return result
    }()

    static func mines(_ columns: [Int]) -> MineBits {
        return MineBits(cells: (0..<9).map { $0 * 9 + columns[$0] })
    }

    /// Layouts matching `spec` (n == 1) and the optional known marks, by direct filtering of all 46,656 layouts.
    /// Clues are recomputed from the column list; no solver or geometry table is used.
    static func matching(_ spec: MineSpec, known: [MineMark]? = nil) -> [[Int]] {
        precondition(spec.n == 1)
        var safeCells: [Bool] = Array(repeating: false, count: 81)
        var knownMines: [Int] = []
        var openCells: [(r: Int, c: Int, clue: Int)] = []
        for i in 0..<81 {
            if spec.open.contains(i) {
                safeCells[i] = true
                openCells.append((r: i / 9, c: i % 9, clue: Int(spec.clues[i])))
            }
            if let known = known {
                if known[i] == .safe { safeCells[i] = true }
                if known[i] == .mine { knownMines.append(i) }
            }
        }
        var result: [[Int]] = []
        layouts: for columns in all {
            for r in 0..<9 where safeCells[r * 9 + columns[r]] { continue layouts }
            for k in knownMines where columns[k / 9] != k % 9 { continue layouts }
            for cell in openCells {
                var mines = 0
                for rr in max(0, cell.r - 1)...min(8, cell.r + 1) {
                    let d = columns[rr] - cell.c
                    if d >= -1 && d <= 1 && !(rr == cell.r && d == 0) { mines += 1 }
                }
                if mines != cell.clue { continue layouts }
            }
            result.append(columns)
        }
        return result
    }
}

/// Seeded test instances shared by the minefield solver tests.
enum MineTestInstances {
    struct Instance {
        let mines: MineBits
        let spec: MineSpec
        let known: [MineMark]
    }

    /// A uniform layout from `seed`, each safe cell opened with probability `openPercent`%, then each cell that is
    /// not open given as a known (correct) mark with probability `knownPercent`%. Cells in ascending order.
    static func random(n: Int, seed: UInt64, openPercent: Int, knownPercent: Int) -> Instance {
        var rng = SplitMix64(seed: seed)
        let mines = MineLayoutSampler.sample(n: n, using: &rng)
        var open = MineBits.empty
        for i in 0..<81 where !mines.contains(i) {
            if rng.below(100) < openPercent { open.insert(i) }
        }
        var known: [MineMark] = Array(repeating: .unknown, count: 81)
        for i in 0..<81 where !open.contains(i) {
            if rng.below(100) < knownPercent { known[i] = mines.contains(i) ? .mine : .safe }
        }
        return Instance(mines: mines, spec: MineSpec(n: n, mines: mines, open: open), known: known)
    }

    /// N=1 instance for the exhaustive cross-check: `k` (0...72) open cells drawn uniformly among the safe cells;
    /// every third instance also gets ~10% known marks.
    static func n1(seed: UInt64, index: Int) -> Instance {
        var rng = SplitMix64(seed: seed)
        let mines = MineLayoutSampler.sample(n: 1, using: &rng)
        let k = rng.below(73)
        var safes = (0..<81).filter { !mines.contains($0) }
        rng.shuffle(&safes)
        let open = MineBits(cells: safes.prefix(k))
        var known: [MineMark] = Array(repeating: .unknown, count: 81)
        if index % 3 == 2 {
            for i in 0..<81 where !open.contains(i) {
                if rng.below(100) < 10 { known[i] = mines.contains(i) ? .mine : .safe }
            }
        }
        return Instance(mines: mines, spec: MineSpec(n: 1, mines: mines, open: open), known: known)
    }

    /// Puzzle from an 81-character picture: a digit is an open cell (its clue), `*` a closed mine, `.` a closed safe
    /// cell. Whitespace is ignored. Clues are recomputed from the mines; the test checks they match the picture.
    static func board(_ picture: String, n: Int) -> (board: MinefieldBoard, picturedClues: [Int8]) {
        let symbols = picture.filter { !$0.isWhitespace }
        precondition(symbols.count == 81, "picture needs 81 cells")
        var mines = MineBits.empty
        var open = MineBits.empty
        var clues: [Int8] = Array(repeating: -1, count: 81)
        for (i, ch) in symbols.enumerated() {
            if ch == "*" {
                mines.insert(i)
            } else if let d = ch.wholeNumberValue {
                open.insert(i)
                clues[i] = Int8(d)
            }
        }
        return (MinefieldBoard(n: n, mines: mines, open: open), clues)
    }
}
