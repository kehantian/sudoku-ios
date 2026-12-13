import Foundation

/// Result of a killer solution count. `capped == true` means unknown (node cap hit).
public struct KillerSolveResult: Sendable {
    public let count: Int
    public let nodes: Int
    public let capped: Bool
    /// The solutions found (at most `limit`), in search order.
    public let solutions: [[UInt8]]
}

/// Validated cage structure in flat arrays.
struct CageLayout {
    let cageOf: [Int]
    let cells: [Int]
    let start: [Int]
    let sums: [Int]

    /// Nil unless the cages partition 0...80, every cage has 1...9 cells and every sum is reachable by that many
    /// distinct digits (M-13 / CORE-13: a sum such as `Int.min` is rejected here, before any remainder arithmetic in
    /// the solver, the graders or the explainer can overflow).
    init?(cages: [Cage]) {
        var owner = [Int](repeating: -1, count: 81)
        var flatCells: [Int] = []
        var starts: [Int] = []
        var cageSums: [Int] = []
        for (k, cage) in cages.enumerated() {
            if cage.cells.isEmpty || cage.cells.count > 9 { return nil }
            if !CageCombinations.isFeasible(count: cage.cells.count, sum: cage.sum) { return nil }
            starts.append(flatCells.count)
            for c in cage.cells {
                if c < 0 || c >= 81 || owner[c] != -1 { return nil }
                owner[c] = k
                flatCells.append(c)
            }
            cageSums.append(cage.sum)
        }
        for i in 0..<81 where owner[i] == -1 { return nil }
        starts.append(flatCells.count)
        cageOf = owner
        cells = flatCells
        start = starts
        sums = cageSums
    }

    /// True if `CageLayout(cages:)` accepts `cages`: a partition with 1...9 cells and a feasible sum per cage.
    /// Shared by `KillerSolver`, `KillerGrader`, the explainer and the killer extras.
    static func isPartition(_ cages: [Cage]) -> Bool {
        return CageLayout(cages: cages) != nil
    }
}

/// Killer-aware backtracking solver (PLAN 2.8.2): row/column/box masks plus per-cage
/// combination masks, MRV over the lowest-index cell with the fewest candidates.
public enum KillerSolver {
    /// Counts solutions up to `limit`. Malformed cages or conflicting givens give `count == 0`.
    public static func solve(cages: [Cage], givens: [UInt8], limit: Int = 2, nodeCap: Int = Int.max) -> KillerSolveResult {
        let none = KillerSolveResult(count: 0, nodes: 0, capped: false, solutions: [])
        guard givens.count == 81, let layout = CageLayout(cages: cages) else { return none }
        var search = KillerSearch(layout: layout, limit: max(1, limit), nodeCap: nodeCap)
        guard search.load(givens) else { return none }
        search.rec()
        return KillerSolveResult(count: search.count, nodes: search.nodes, capped: search.capped, solutions: search.solutions)
    }
}

struct KillerSearch {
    var grid: [UInt8] = [UInt8](repeating: 0, count: 81)
    var rowUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    var colUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    var boxUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    let rowOf: [Int] = Board.rowOf
    let colOf: [Int] = Board.colOf
    let boxOf: [Int] = Board.boxOf
    let cageOf: [Int]
    let cageCells: [Int]
    let cageStart: [Int]
    let cageCount: Int
    var cageUsed: [UInt16]
    var cageRem: [Int]
    var cageEmpty: [Int]
    var allow: [UInt16]
    let comboMasks: [UInt16]
    let comboStart: [Int]
    let limit: Int
    let nodeCap: Int
    var count: Int = 0
    var nodes: Int = 0
    var capped: Bool = false
    var solutions: [[UInt8]] = []

    init(layout: CageLayout, limit: Int, nodeCap: Int) {
        let n = layout.sums.count
        cageOf = layout.cageOf
        cageCells = layout.cells
        cageStart = layout.start
        cageCount = n
        cageUsed = [UInt16](repeating: 0, count: n)
        cageRem = layout.sums
        var empties: [Int] = []
        for k in 0..<n { empties.append(layout.start[k + 1] - layout.start[k]) }
        cageEmpty = empties
        allow = [UInt16](repeating: 0, count: n)
        let flat = CageCombinations.flat
        comboMasks = flat.masks
        comboStart = flat.start
        self.limit = limit
        self.nodeCap = nodeCap
    }

    /// Places the givens; false if malformed or conflicting.
    mutating func load(_ givens: [UInt8]) -> Bool {
        for i in 0..<81 {
            let v = givens[i]
            if v == 0 { continue }
            if v > 9 { return false }
            let bit = Board.bit(v)
            let used: UInt16 = rowUsed[rowOf[i]] | colUsed[colOf[i]] | boxUsed[boxOf[i]] | cageUsed[cageOf[i]]
            if used & bit != 0 { return false }
            put(i, Int(v) - 1)
        }
        // A cage completely filled by givens must hit its sum exactly; `rec()` skips full cages.
        for k in 0..<cageCount where cageEmpty[k] == 0 && cageRem[k] != 0 {
            return false
        }
        return true
    }

    mutating func put(_ i: Int, _ d: Int) {
        let bit = digitMask(d)
        grid[i] = UInt8(d + 1)
        rowUsed[rowOf[i]] |= bit
        colUsed[colOf[i]] |= bit
        boxUsed[boxOf[i]] |= bit
        let k = cageOf[i]
        cageUsed[k] |= bit
        cageRem[k] -= d + 1
        cageEmpty[k] -= 1
    }

    mutating func unput(_ i: Int, _ d: Int) {
        let bit = digitMask(d)
        let keep: UInt16 = ~bit
        grid[i] = 0
        rowUsed[rowOf[i]] &= keep
        colUsed[colOf[i]] &= keep
        boxUsed[boxOf[i]] &= keep
        let k = cageOf[i]
        cageUsed[k] &= keep
        cageRem[k] += d + 1
        cageEmpty[k] += 1
    }

    mutating func rec() {
        nodes += 1
        if nodes > nodeCap {
            capped = true
            return
        }
        // Cage combination masks.
        for k in 0..<cageCount {
            let e = cageEmpty[k]
            if e == 0 {
                allow[k] = 0
                continue
            }
            var union: UInt16 = 0
            for t in cageStart[k]..<cageStart[k + 1] {
                let i = cageCells[t]
                if grid[i] == 0 {
                    let used: UInt16 = rowUsed[rowOf[i]] | colUsed[colOf[i]] | boxUsed[boxOf[i]]
                    union |= ~used & Board.allDigits
                }
            }
            union &= ~cageUsed[k]
            let rem = cageRem[k]
            if rem < 0 || rem > 45 { return }
            let key = e * 46 + rem
            var a: UInt16 = 0
            for t in comboStart[key]..<comboStart[key + 1] {
                let c = comboMasks[t]
                if c & ~union == 0 { a |= c }
            }
            if a == 0 { return }
            allow[k] = a
        }
        // MRV cell.
        var best = -1
        var bestCount = 10
        var bestMask: UInt16 = 0
        for i in 0..<81 where grid[i] == 0 {
            let used: UInt16 = rowUsed[rowOf[i]] | colUsed[colOf[i]] | boxUsed[boxOf[i]]
            let m: UInt16 = ~used & allow[cageOf[i]]
            let c = m.nonzeroBitCount
            if c < bestCount {
                best = i
                bestCount = c
                bestMask = m
                if c <= 1 { break }
            }
        }
        if best < 0 {
            count += 1
            solutions.append(grid)
            return
        }
        if bestCount == 0 { return }
        for d in 0..<9 {
            if bestMask & digitMask(d) == 0 { continue }
            put(best, d)
            rec()
            unput(best, d)
            if count >= limit || capped { return }
        }
    }
}
