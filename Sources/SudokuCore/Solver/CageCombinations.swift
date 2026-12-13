import Foundation

/// Flattened combination table for hot loops: masks for (n, s) are
/// `masks[start[n * 46 + s] ..< start[n * 46 + s + 1]]`.
struct FlatCombinations {
    let masks: [UInt16]
    let start: [Int]
}

/// `table[n][s]` = 9-bit masks of `n` distinct digits summing to `s` (n 0...9, s 0...45),
/// in ascending mask order.
public enum CageCombinations {
    public static let maxSum: Int = 45

    public static let table: [[[UInt16]]] = buildTable()

    static let flat: FlatCombinations = buildFlat()

    /// Masks for `count` digits summing to `sum`; [] when out of range.
    public static func masks(count: Int, sum: Int) -> [UInt16] {
        guard count >= 0 && count <= 9 && sum >= 0 && sum <= maxSum else { return [] }
        return table[count][sum]
    }

    /// True if `count` (1...9) distinct digits 1...9 can sum to `sum` (M-13 / CORE-13): the range is checked before
    /// any table lookup, so every `Int` (including `Int.min` / `Int.max`) is safe. For `count` digits this is exactly
    /// `count * (count + 1) / 2 ... count * (19 - count) / 2`.
    static func isFeasible(count: Int, sum: Int) -> Bool {
        guard count >= 1 && count <= 9 && sum >= 0 && sum <= maxSum else { return false }
        return !table[count][sum].isEmpty
    }

    /// Sum of the digits in a mask.
    public static func digitSum(_ mask: UInt16) -> Int {
        var s = 0
        for d in 0..<9 where mask & digitMask(d) != 0 {
            s += d + 1
        }
        return s
    }

    private static func buildTable() -> [[[UInt16]]] {
        let row = [[UInt16]](repeating: [], count: maxSum + 1)
        var t = [[[UInt16]]](repeating: row, count: 10)
        for m in 0..<512 {
            let mask = UInt16(m)
            t[mask.nonzeroBitCount][digitSum(mask)].append(mask)
        }
        return t
    }

    private static func buildFlat() -> FlatCombinations {
        var masks: [UInt16] = []
        var start: [Int] = []
        let t = table
        for n in 0...9 {
            for s in 0...maxSum {
                start.append(masks.count)
                masks.append(contentsOf: t[n][s])
            }
        }
        start.append(masks.count)
        return FlatCombinations(masks: masks, start: start)
    }
}
