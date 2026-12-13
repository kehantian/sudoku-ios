import Foundation

/// Exact-weight sampler and exact counter for mine layouts with `n` mines in every row, column and box
/// (plan §1.2.1, §3.1 method A, D18).
///
/// Each box (b, s) (band b, stack s) has a row profile R (mines in its three rows) and a column profile C (mines in
/// its three columns). Row constraints only couple the three boxes of a band, column constraints only the three
/// boxes of a stack, so a layout is exactly one choice of
/// - a band triple `t_b` (row profiles of boxes (b, 0), (b, 1), (b, 2), summing to (n, n, n)) for every band,
/// - a stack triple `c_s` (column profiles of boxes (0, s), (1, s), (2, s), summing to (n, n, n)) for every stack,
/// - one 3x3 pattern with profiles (R, C) for every box.
/// Sampling draws these in that order with exact integer weights (the exact layout counts), so with an ideal uniform
/// `below` every layout would have probability exactly 1 / count. In practice the draws come from `SplitMix64.below`,
/// whose multiply-high mapping has no rejection step: an outcome of `below(m)` has floor or ceil(2^64 / m)
/// preimages, a relative bias below m / 2^64 per draw, and a deterministic map from 64-bit seeds cannot spread
/// them exactly evenly over all layouts either (review M-29 / CORE-17). The resulting deviation from 1 / count is
/// negligible for gameplay; it is documented rather than removed, since a rejection-based mapping would change the
/// shared RNG's golden vectors.
/// Integer arithmetic and fixed enumeration orders only; randomness only from `SplitMix64.below` (15 calls).
public enum MineLayoutSampler {
    /// Number of valid layouts (exact). 46,656 for n = 1, 731,659,392 for n = 2, 398,298,015,072 for n = 3.
    public static func count(n: Int) -> Int {
        return tables(n: n).total
    }

    /// Random layout for `n` mines per unit, drawn from `rng` with exact combinatorial weights (uniform up to the
    /// negligible `SplitMix64.below` rounding bias described above).
    public static func sample(n: Int, using rng: inout SplitMix64) -> MineBits {
        let t = tables(n: n)
        let bCount = t.bandTriples.count

        // Band triples t0, t1, t2 (row profiles of all nine boxes), via the precomputed marginals.
        let t0 = pick(count: bCount, total: t.total, rng: &rng) { t.firstMarginal[$0] }
        let m1 = t.firstMarginal[t0]
        let t1 = pick(count: bCount, total: m1, rng: &rng) { t.secondMarginal[t0 * bCount + $0] }
        let m2 = t.secondMarginal[t0 * bCount + t1]
        let t2 = pick(count: bCount, total: m2, rng: &rng) { t.layoutWeight(t0, t1, $0) }
        let bands = [t0, t1, t2]

        var mines = MineBits.empty
        for s in 0..<3 {
            // Row profiles of the boxes (0, s), (1, s), (2, s).
            let p0 = t.bandTriples[t0][s]
            let p1 = t.bandTriples[t1][s]
            let p2 = t.bandTriples[t2][s]
            let h = t.columnWeight[t.columnIndex(p0, p1, p2)]
            // Column profiles of the same boxes.
            let cs = pick(count: bCount, total: h, rng: &rng) { t.stackWeight(p0, p1, p2, stackTriple: $0) }
            for b in 0..<3 {
                let rowProfile = t.bandTriples[bands[b]][s]
                let colProfile = t.bandTriples[cs][b]
                let list = t.patterns[rowProfile * t.profiles.count + colProfile]
                let mask = list[rng.below(list.count)]
                for k in 0..<9 where (mask >> UInt16(k)) & 1 == 1 {
                    let r = 3 * b + k / 3
                    let c = 3 * s + k % 3
                    mines.insert(r * 9 + c)
                }
            }
        }
        return mines
    }

    /// `sample(n:using:)` with a fresh `SplitMix64(seed: seed)`.
    public static func sample(n: Int, seed: UInt64) -> MineBits {
        var rng = SplitMix64(seed: seed)
        return sample(n: n, using: &rng)
    }

    /// Index `i` in `0..<count` chosen with probability `weight(i) / total`; `total` must equal the weight sum.
    private static func pick(count: Int, total: Int, rng: inout SplitMix64, weight: (Int) -> Int) -> Int {
        precondition(total >= 1, "MineLayoutSampler: empty weight table")
        var r = rng.below(total)
        for i in 0..<count {
            let w = weight(i)
            if r < w { return i }
            r -= w
        }
        preconditionFailure("MineLayoutSampler: weights do not sum to the total")
    }

    // MARK: - Tables

    private static let cache = MineLayoutTableCache()

    static func tables(n: Int) -> MineLayoutTables {
        precondition(MineRules.supportedMinesPerUnit.contains(n), "MineLayoutSampler: n out of range")
        return cache.tables(n: n)
    }
}

/// Precomputed profile tables for one `n`. Immutable after construction.
struct MineLayoutTables: Sendable {
    let n: Int
    /// Profiles (a, b, c), 0 <= each <= 3, a + b + c = n, lexicographic order.
    let profiles: [[Int]]
    /// 3x3 patterns with exactly n mines (bit `3 * row + col`), ascending, grouped by
    /// `rowProfile * profiles.count + colProfile`. The group size is m(R, C).
    let patterns: [[UInt16]]
    /// Ordered profile triples (indices into `profiles`) summing to (n, n, n), lexicographic order.
    let bandTriples: [[Int]]
    /// h(p0, p1, p2) = Σ_{c ∈ bandTriples} Π_b m(p_b, c_b): number of ways to fill one stack whose boxes have row
    /// profiles p0, p1, p2. Indexed by `columnIndex`.
    let columnWeight: [Int]
    /// M1[t0] = Σ_{t1, t2} W(t0, t1, t2).
    let firstMarginal: [Int]
    /// M2[t0 * B + t1] = Σ_{t2} W(t0, t1, t2).
    let secondMarginal: [Int]
    /// Σ W: the number of valid layouts.
    let total: Int

    init(n: Int) {
        self.n = n
        var profiles: [[Int]] = []
        for a in 0...3 {
            for b in 0...3 {
                for c in 0...3 where a + b + c == n {
                    profiles.append([a, b, c])
                }
            }
        }
        let pCount = profiles.count
        func profileIndex(_ p: [Int]) -> Int {
            for (i, q) in profiles.enumerated() where q == p { return i }
            preconditionFailure("MineLayoutTables: unknown profile")
        }

        var patterns = [[UInt16]](repeating: [], count: pCount * pCount)
        for mask in 0..<512 where mask.nonzeroBitCount == n {
            var rows = [0, 0, 0]
            var cols = [0, 0, 0]
            for k in 0..<9 where (mask >> k) & 1 == 1 {
                rows[k / 3] += 1
                cols[k % 3] += 1
            }
            patterns[profileIndex(rows) * pCount + profileIndex(cols)].append(UInt16(mask))
        }

        var triples: [[Int]] = []
        for x in 0..<pCount {
            for y in 0..<pCount {
                for z in 0..<pCount {
                    var ok = true
                    for k in 0..<3 where profiles[x][k] + profiles[y][k] + profiles[z][k] != n {
                        ok = false
                    }
                    if ok { triples.append([x, y, z]) }
                }
            }
        }

        var columnWeight = [Int](repeating: 0, count: pCount * pCount * pCount)
        for p0 in 0..<pCount {
            for p1 in 0..<pCount {
                for p2 in 0..<pCount {
                    var sum = 0
                    for c in triples {
                        sum += patterns[p0 * pCount + c[0]].count
                            * patterns[p1 * pCount + c[1]].count
                            * patterns[p2 * pCount + c[2]].count
                    }
                    columnWeight[(p0 * pCount + p1) * pCount + p2] = sum
                }
            }
        }

        let bCount = triples.count
        var second = [Int](repeating: 0, count: bCount * bCount)
        var first = [Int](repeating: 0, count: bCount)
        var total = 0
        for t0 in 0..<bCount {
            var row = 0
            for t1 in 0..<bCount {
                var cell = 0
                for t2 in 0..<bCount {
                    var w = 1
                    for s in 0..<3 {
                        let h = columnWeight[(triples[t0][s] * pCount + triples[t1][s]) * pCount + triples[t2][s]]
                        if h == 0 {
                            w = 0
                            break
                        }
                        w *= h
                    }
                    cell += w
                }
                second[t0 * bCount + t1] = cell
                row += cell
            }
            first[t0] = row
            total += row
        }

        self.profiles = profiles
        self.patterns = patterns
        self.bandTriples = triples
        self.columnWeight = columnWeight
        self.firstMarginal = first
        self.secondMarginal = second
        self.total = total
    }

    func columnIndex(_ p0: Int, _ p1: Int, _ p2: Int) -> Int {
        let pCount = profiles.count
        return (p0 * pCount + p1) * pCount + p2
    }

    /// m(R, C): number of 3x3 patterns with row profile R and column profile C.
    func patternCount(row: Int, column: Int) -> Int {
        return patterns[row * profiles.count + column].count
    }

    /// W(t0, t1, t2) = Π_s h(t0[s], t1[s], t2[s]).
    func layoutWeight(_ t0: Int, _ t1: Int, _ t2: Int) -> Int {
        var w = 1
        for s in 0..<3 {
            let h = columnWeight[columnIndex(bandTriples[t0][s], bandTriples[t1][s], bandTriples[t2][s])]
            if h == 0 { return 0 }
            w *= h
        }
        return w
    }

    /// Π_b m(p_b, c_b) for the stack triple `c = bandTriples[stackTriple]`.
    func stackWeight(_ p0: Int, _ p1: Int, _ p2: Int, stackTriple: Int) -> Int {
        let c = bandTriples[stackTriple]
        return patternCount(row: p0, column: c[0])
            * patternCount(row: p1, column: c[1])
            * patternCount(row: p2, column: c[2])
    }
}

/// Lazily built tables per `n`, behind a lock (same pattern as `SubSeedCache`). Building never re-enters the cache.
final class MineLayoutTableCache: @unchecked Sendable {
    private let lock = NSLock()
    private var built: [Int: MineLayoutTables] = [:]

    func tables(n: Int) -> MineLayoutTables {
        lock.lock()
        defer { lock.unlock() }
        if let t = built[n] { return t }
        let t = MineLayoutTables(n: n)
        built[n] = t
        return t
    }
}
