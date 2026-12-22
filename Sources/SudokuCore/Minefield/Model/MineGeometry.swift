import Foundation

/// Static tables for the minefield mode (same style as `Board`; `Board` itself is unchanged).
public enum MineGeometry {
    /// King-move neighbours (up to 8, never the cell itself), crossing box borders; ascending.
    /// Corners have 3, edges 5, interior cells 8.
    public static let neighbors8: [[Int]] = makeNeighbors8()
    /// `neighbors8` as bit sets.
    public static let neighborBits: [MineBits] = neighbors8.map { MineBits(cells: $0) }

    /// 27 units in `Board.units` order: rows 0...8, columns 9...17, boxes 18...26.
    public static let unitBits: [MineBits] = Board.units.map { MineBits(cells: $0) }
    public static let rowBits: [MineBits] = Array(unitBits[0..<9])
    public static let columnBits: [MineBits] = Array(unitBits[9..<18])
    public static let boxBits: [MineBits] = Array(unitBits[18..<27])

    /// The dihedral group D4 of the square (4 rotations, 4 reflections) as cell permutations:
    /// `symmetries[k][i]` is the image of cell `i` under transform `k`. Index 0 is the identity.
    /// D4 maps rows and columns to rows or columns, boxes to boxes, and keeps king-move adjacency, so it is the
    /// symmetry group of minefield puzzles (plan §1.2.3). Order (r, c) -> 0 (r, c), 1 (c, 8-r) rotate 90°,
    /// 2 (8-r, 8-c) rotate 180°, 3 (8-c, r) rotate 270°, 4 (r, 8-c) mirror left-right, 5 (8-r, c) mirror
    /// top-bottom, 6 (c, r) transpose, 7 (8-c, 8-r) anti-transpose.
    public static let symmetries: [[Int]] = makeSymmetries()

    /// Image of `bits` under `symmetries[k]`.
    public static func transform(_ bits: MineBits, by k: Int) -> MineBits {
        let map = symmetries[k]
        var out = MineBits.empty
        for i in bits.cells { out.insert(map[i]) }
        return out
    }

    private static func makeNeighbors8() -> [[Int]] {
        var result: [[Int]] = []
        result.reserveCapacity(81)
        for i in 0..<81 {
            let r = i / 9
            let c = i % 9
            var list: [Int] = []
            for dr in -1...1 {
                for dc in -1...1 {
                    if dr == 0 && dc == 0 { continue }
                    let rr = r + dr
                    let cc = c + dc
                    if rr < 0 || rr > 8 || cc < 0 || cc > 8 { continue }
                    list.append(rr * 9 + cc)
                }
            }
            result.append(list)
        }
        return result
    }

    private static func makeSymmetries() -> [[Int]] {
        var result: [[Int]] = []
        for k in 0..<8 {
            var map: [Int] = []
            map.reserveCapacity(81)
            for i in 0..<81 {
                let r = i / 9
                let c = i % 9
                let nr: Int
                let nc: Int
                switch k {
                case 0: nr = r; nc = c
                case 1: nr = c; nc = 8 - r
                case 2: nr = 8 - r; nc = 8 - c
                case 3: nr = 8 - c; nc = r
                case 4: nr = r; nc = 8 - c
                case 5: nr = 8 - r; nc = c
                case 6: nr = c; nc = r
                default: nr = 8 - c; nc = 8 - r
                }
                map.append(nr * 9 + nc)
            }
            result.append(map)
        }
        return result
    }
}
