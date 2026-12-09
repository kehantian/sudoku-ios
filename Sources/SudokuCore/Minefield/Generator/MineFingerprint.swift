import Foundation

/// Dedupe keys for minefield layouts and puzzles, canonical under the 8 D4 symmetries (plan §3.5, D22).
/// The sudoku group (band / row / stack / column permutations) is deliberately not used: it does not keep king-move
/// adjacency, so it changes the clues (plan §1.2.3).
public enum MineFingerprint {
    /// Layout written as 81 symbols ('1' mine, '0' safe), lexicographically smallest over the 8 D4 transforms.
    public static func canonicalLayout(_ mines: MineBits) -> [UInt8] {
        return canonical { i in mines.contains(i) ? 1 : 0 }
    }

    /// FNV-1a 64 of "<n><81 canonical layout symbols>", n being the mines per unit (`mines.count / 9`).
    public static func layout(_ mines: MineBits) -> UInt64 {
        let n = mines.count / 9
        var bytes = Array(String(n).utf8)
        for v in canonicalLayout(mines) {
            bytes.append(UInt8(ascii: "0") + v)
        }
        return Hashing.fnv1a64(bytes)
    }

    /// Puzzle written as 81 symbols ('0' closed safe cell, '1' mine, '2' open cell), lexicographically smallest over
    /// the 8 D4 transforms. The clues follow from the layout, so they are not part of the key.
    /// `open` must not contain mines.
    public static func canonicalPuzzle(mines: MineBits, open: MineBits) -> [UInt8] {
        precondition(mines.isDisjoint(with: open), "MineFingerprint: open cell on a mine")
        return canonical { i in
            if mines.contains(i) { return 1 }
            return open.contains(i) ? 2 : 0
        }
    }

    /// FNV-1a 64 of the 81 canonical puzzle symbols as ASCII digits.
    public static func puzzle(mines: MineBits, open: MineBits) -> UInt64 {
        let bytes = canonicalPuzzle(mines: mines, open: open).map { UInt8(ascii: "0") + $0 }
        return Hashing.fnv1a64(bytes)
    }

    /// Smallest of the 8 transformed symbol strings. Transform k moves cell i to `symmetries[k][i]`, so position j
    /// of the transformed string holds the symbol of the cell that lands on j.
    private static func canonical(_ symbol: (Int) -> UInt8) -> [UInt8] {
        var source = [UInt8](repeating: 0, count: 81)
        for i in 0..<81 { source[i] = symbol(i) }
        var best: [UInt8] = []
        for map in MineGeometry.symmetries {
            var image = [UInt8](repeating: 0, count: 81)
            for i in 0..<81 { image[map[i]] = source[i] }
            if best.isEmpty || image.lexicographicallyPrecedes(best) {
                best = image
            }
        }
        return best
    }
}
