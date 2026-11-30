import Foundation

/// Result of a solution count. `capped == true` means the count is unknown (node cap hit).
public struct SolveResult: Sendable {
    public let count: Int
    public let nodes: Int
    public let capped: Bool
    public let firstSolution: [UInt8]?
}

/// Bitmask MRV backtracking solver that counts solutions up to a limit (PLAN 2.5).
public enum ClassicSolver {
    /// Counts solutions of `givens` (81 digits, 0 = empty) up to `limit`.
    /// A node is one recursive entry; when `nodes > nodeCap` the search stops with `capped == true`.
    /// Conflicting or malformed givens return `count == 0` immediately.
    public static func solve(_ givens: [UInt8], limit: Int = 2, nodeCap: Int = .max) -> SolveResult {
        var search = ClassicSearch(limit: max(1, limit), nodeCap: nodeCap)
        guard search.load(givens) else {
            return SolveResult(count: 0, nodes: 0, capped: false, firstSolution: nil)
        }
        search.rec()
        return SolveResult(count: search.count, nodes: search.nodes, capped: search.capped, firstSolution: search.first)
    }

    /// True iff the puzzle has exactly one solution.
    public static func isUnique(_ givens: [UInt8]) -> Bool {
        let r = solve(givens, limit: 2)
        return !r.capped && r.count == 1
    }
}

struct ClassicSearch {
    var grid: [UInt8] = [UInt8](repeating: 0, count: 81)
    var rowUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    var colUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    var boxUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    let rowOf: [Int] = Board.rowOf
    let colOf: [Int] = Board.colOf
    let boxOf: [Int] = Board.boxOf
    let limit: Int
    let nodeCap: Int
    var count: Int = 0
    var nodes: Int = 0
    var capped: Bool = false
    var first: [UInt8]? = nil

    init(limit: Int, nodeCap: Int) {
        self.limit = limit
        self.nodeCap = nodeCap
    }

    /// Places the givens; false if malformed or conflicting.
    mutating func load(_ givens: [UInt8]) -> Bool {
        guard givens.count == 81 else { return false }
        for i in 0..<81 {
            let v = givens[i]
            if v == 0 { continue }
            if v > 9 { return false }
            let bit = Board.bit(v)
            let r = rowOf[i]
            let c = colOf[i]
            let b = boxOf[i]
            if (rowUsed[r] | colUsed[c] | boxUsed[b]) & bit != 0 { return false }
            grid[i] = v
            rowUsed[r] |= bit
            colUsed[c] |= bit
            boxUsed[b] |= bit
        }
        return true
    }

    mutating func rec() {
        nodes += 1
        if nodes > nodeCap {
            capped = true
            return
        }
        var best = -1
        var bestCount = 10
        var bestMask: UInt16 = 0
        for i in 0..<81 where grid[i] == 0 {
            let used: UInt16 = rowUsed[rowOf[i]] | colUsed[colOf[i]] | boxUsed[boxOf[i]]
            let m: UInt16 = ~used & Board.allDigits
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
            if first == nil { first = grid }
            return
        }
        if bestCount == 0 { return }
        let r = rowOf[best]
        let c = colOf[best]
        let b = boxOf[best]
        for d in 0..<9 {
            let bit: UInt16 = UInt16(1) << UInt16(d)
            if bestMask & bit == 0 { continue }
            grid[best] = UInt8(d + 1)
            rowUsed[r] |= bit
            colUsed[c] |= bit
            boxUsed[b] |= bit
            rec()
            grid[best] = 0
            rowUsed[r] &= ~bit
            colUsed[c] &= ~bit
            boxUsed[b] &= ~bit
            if count >= limit || capped { return }
        }
    }
}
