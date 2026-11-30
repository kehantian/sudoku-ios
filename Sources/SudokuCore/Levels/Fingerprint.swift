import Foundation

/// Portable fingerprints used for level dedupe and distinctness tests.
public enum Fingerprint {
    /// Relabels digits by first appearance in row-major order (the first row becomes 1...9),
    /// then hashes the 81 bytes with FNV-1a. Invariant under digit permutations.
    public static func solution(_ solution: [UInt8]) -> UInt64 {
        var map = [UInt8](repeating: 0, count: 256)
        var next: UInt8 = 1
        var bytes: [UInt8] = []
        bytes.reserveCapacity(solution.count)
        for v in solution {
            if v == 0 {
                bytes.append(0)
                continue
            }
            let index = Int(v)
            if map[index] == 0 {
                map[index] = next
                next = next &+ 1
            }
            bytes.append(map[index])
        }
        return Hashing.fnv1a64(bytes)
    }

    /// FNV-1a of "<mode>|<81 given digits>|<cells joined by ','>:<sum>;..." (cages in stored order).
    public static func puzzle(_ puzzle: Puzzle) -> UInt64 {
        var s = puzzle.mode.rawValue + "|"
        for v in puzzle.givens {
            s += String(v)
        }
        s += "|"
        for cage in puzzle.cages {
            let cells: [String] = cage.cells.map { String($0) }
            s += cells.joined(separator: ",")
            s += ":"
            s += String(cage.sum)
            s += ";"
        }
        return Hashing.fnv1a64(s)
    }
}
