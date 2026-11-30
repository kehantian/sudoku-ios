import Foundation

/// Seeded full-grid fill (PLAN 2.4): MRV over the lowest-index cell with the fewest
/// candidates, candidate digits shuffled with the RNG (no RNG call for a single candidate).
public enum GridFiller {
    /// Returns a valid solved grid (81 digits) determined only by the RNG state.
    public static func fill(_ rng: SplitMix64) -> [UInt8] {
        var filler = FillSearch(rng: rng)
        _ = filler.rec()
        return filler.grid
    }
}

struct FillSearch {
    var rng: SplitMix64
    var grid: [UInt8] = [UInt8](repeating: 0, count: 81)
    var rowUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    var colUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    var boxUsed: [UInt16] = [UInt16](repeating: 0, count: 9)
    let rowOf: [Int] = Board.rowOf
    let colOf: [Int] = Board.colOf
    let boxOf: [Int] = Board.boxOf
    var nodes: Int = 0

    init(rng: SplitMix64) {
        self.rng = rng
    }

    mutating func rec() -> Bool {
        nodes += 1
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
        if best < 0 { return true }
        if bestCount == 0 { return false }
        var digits: [UInt8] = []
        for d in 0..<9 {
            let bit: UInt16 = UInt16(1) << UInt16(d)
            if bestMask & bit != 0 { digits.append(UInt8(d + 1)) }
        }
        rng.shuffle(&digits)
        let r = rowOf[best]
        let c = colOf[best]
        let b = boxOf[best]
        for d in digits {
            let bit = Board.bit(d)
            grid[best] = d
            rowUsed[r] |= bit
            colUsed[c] |= bit
            boxUsed[b] |= bit
            if rec() { return true }
            grid[best] = 0
            rowUsed[r] &= ~bit
            colUsed[c] &= ~bit
            boxUsed[b] &= ~bit
        }
        return false
    }
}
