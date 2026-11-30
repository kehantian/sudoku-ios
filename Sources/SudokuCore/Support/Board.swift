import Foundation

/// Static index tables for the 9x9 grid.
/// Cell index `i = row * 9 + col` (0...80); box `b = (row / 3) * 3 + col / 3`.
public enum Board {
    public static let cellCount: Int = 81
    /// 9-bit candidate mask with every digit set (bit `d - 1` = digit `d`).
    public static let allDigits: UInt16 = 0x1FF

    public static let rowOf: [Int] = (0..<81).map { $0 / 9 }
    public static let colOf: [Int] = (0..<81).map { $0 % 9 }
    public static let boxOf: [Int] = (0..<81).map { ($0 / 27) * 3 + ($0 % 9) / 3 }

    /// 27 units: rows 0...8, columns 9...17, boxes 18...26; each sorted ascending.
    public static let units: [[Int]] = makeUnits()
    /// 20 peers per cell (same row, column or box), ascending.
    public static let peers: [[Int]] = makePeers()
    /// Orthogonal neighbours in the fixed order up, left, right, down (only existing ones).
    public static let neighbors4: [[Int]] = makeNeighbors4()

    public static func index(row: Int, col: Int) -> Int {
        return row * 9 + col
    }

    /// Bit for digit `d` (1...9) in a candidate mask; 0 for `d == 0`.
    public static func bit(_ d: UInt8) -> UInt16 {
        if d == 0 { return 0 }
        return UInt16(1) << UInt16(d - 1)
    }

    private static func makeUnits() -> [[Int]] {
        var result: [[Int]] = []
        for r in 0..<9 {
            var unit: [Int] = []
            for c in 0..<9 { unit.append(r * 9 + c) }
            result.append(unit)
        }
        for c in 0..<9 {
            var unit: [Int] = []
            for r in 0..<9 { unit.append(r * 9 + c) }
            result.append(unit)
        }
        for b in 0..<9 {
            let r0 = (b / 3) * 3
            let c0 = (b % 3) * 3
            var unit: [Int] = []
            for r in r0..<(r0 + 3) {
                for c in c0..<(c0 + 3) { unit.append(r * 9 + c) }
            }
            result.append(unit)
        }
        return result
    }

    private static func makePeers() -> [[Int]] {
        var result: [[Int]] = []
        for i in 0..<81 {
            let r = i / 9
            let c = i % 9
            let b = (i / 27) * 3 + (i % 9) / 3
            var list: [Int] = []
            for j in 0..<81 where j != i {
                let rj = j / 9
                let cj = j % 9
                let bj = (j / 27) * 3 + (j % 9) / 3
                if rj == r || cj == c || bj == b { list.append(j) }
            }
            result.append(list)
        }
        return result
    }

    private static func makeNeighbors4() -> [[Int]] {
        var result: [[Int]] = []
        for i in 0..<81 {
            let r = i / 9
            let c = i % 9
            var list: [Int] = []
            if r > 0 { list.append(i - 9) }
            if c > 0 { list.append(i - 1) }
            if c < 8 { list.append(i + 1) }
            if r < 8 { list.append(i + 9) }
            result.append(list)
        }
        return result
    }
}
