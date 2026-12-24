import XCTest
import SudokuCore

/// M1: `MineBits`, neighbourhoods, unit masks, layout validity, clues, the uniform layout sampler and the D4
/// fingerprint (plan §1.1, §2.1, §3.1, §3.5, §7.1).
final class MineLayoutTests: XCTestCase {

    // MARK: - Independent helpers (do not use MineGeometry / MineRules)

    /// Row, column and box counts recomputed from row/col arithmetic.
    static func independentlyValid(_ mines: MineBits, n: Int) -> Bool {
        var rows = [Int](repeating: 0, count: 9)
        var cols = [Int](repeating: 0, count: 9)
        var boxes = [Int](repeating: 0, count: 9)
        var total = 0
        for i in 0..<81 where mines.contains(i) {
            rows[i / 9] += 1
            cols[i % 9] += 1
            boxes[(i / 27) * 3 + (i % 9) / 3] += 1
            total += 1
        }
        if total != 9 * n { return false }
        for k in 0..<9 where rows[k] != n || cols[k] != n || boxes[k] != n {
            return false
        }
        return true
    }

    static func bruteClue(_ cell: Int, _ mines: MineBits) -> Int {
        let r = cell / 9
        let c = cell % 9
        var count = 0
        for rr in max(0, r - 1)...min(8, r + 1) {
            for cc in max(0, c - 1)...min(8, c + 1) where !(rr == r && cc == c) {
                if mines.contains(rr * 9 + cc) { count += 1 }
            }
        }
        return count
    }

    // MARK: - MineBits

    func testMineBitsBasics() {
        XCTAssertTrue(MineBits.empty.isEmpty)
        XCTAssertEqual(MineBits.empty.count, 0)
        XCTAssertEqual(MineBits.all.count, 81)
        XCTAssertEqual(MineBits.all.cells, Array(0..<81))
        XCTAssertEqual(MineBits.all.complement, MineBits.empty)
        XCTAssertEqual(MineBits.empty.complement, MineBits.all)
        XCTAssertEqual(MineBits(lo: 0, hi: UInt64.max), MineBits(lo: 0, hi: MineBits.hiMask), "bits above 80 are cleared")
        XCTAssertNil(MineBits.empty.first)

        var b = MineBits()
        for i in [0, 1, 63, 64, 80] { b.insert(i) }
        XCTAssertEqual(b.cells, [0, 1, 63, 64, 80])
        XCTAssertEqual(b.count, 5)
        XCTAssertEqual(b.first, 0)
        XCTAssertTrue(b.contains(63))
        XCTAssertTrue(b.contains(64))
        XCTAssertFalse(b.contains(65))
        b.remove(0)
        b.remove(64)
        b.remove(5)
        XCTAssertEqual(b.cells, [1, 63, 80])
        XCTAssertEqual(b.first, 1)
        XCTAssertEqual(MineBits(cells: [80]).first, 80)
        XCTAssertEqual(MineBits(cells: [80, 3, 3]), MineBits(cells: [3, 80]))
    }

    func testMineBitsMatchesSetReference() {
        var rng = SplitMix64(seed: 0x4D49_4E45)
        func randomSet() -> Set<Int> {
            var s = Set<Int>()
            let k = rng.below(82)
            for _ in 0..<k { s.insert(rng.below(81)) }
            return s
        }
        func bits(_ s: Set<Int>) -> MineBits { MineBits(cells: s.sorted()) }
        for _ in 0..<500 {
            let a = randomSet()
            let b = randomSet()
            let x = bits(a)
            let y = bits(b)
            XCTAssertEqual(x.cells, a.sorted())
            XCTAssertEqual(x.count, a.count)
            XCTAssertEqual(x.union(y).cells, a.union(b).sorted())
            XCTAssertEqual(x.intersection(y).cells, a.intersection(b).sorted())
            XCTAssertEqual(x.subtracting(y).cells, a.subtracting(b).sorted())
            XCTAssertEqual(x.symmetricDifference(y).cells, a.symmetricDifference(b).sorted())
            XCTAssertEqual(x.complement.cells, Set(0..<81).subtracting(a).sorted())
            XCTAssertEqual(x.isSubset(of: y), a.isSubset(of: b))
            XCTAssertEqual(x.isDisjoint(with: y), a.isDisjoint(with: b))
            XCTAssertEqual(x.intersectionCount(y), a.intersection(b).count)
            XCTAssertEqual(x.first, a.min())
            XCTAssertTrue(x.isSubset(of: x.union(y)))
            let i = rng.below(81)
            XCTAssertEqual(x.inserting(i).cells, a.union([i]).sorted())
            XCTAssertEqual(x.removing(i).cells, a.subtracting([i]).sorted())
        }
    }

    // MARK: - Geometry

    func testNeighbourhoods() {
        for i in 0..<81 {
            let r = i / 9
            let c = i % 9
            let edgeRow = r == 0 || r == 8
            let edgeCol = c == 0 || c == 8
            let expected = (edgeRow && edgeCol) ? 3 : ((edgeRow || edgeCol) ? 5 : 8)
            let nb = MineGeometry.neighbors8[i]
            XCTAssertEqual(nb.count, expected, "cell \(i)")
            XCTAssertEqual(nb, nb.sorted())
            XCTAssertFalse(nb.contains(i))
            XCTAssertEqual(MineGeometry.neighborBits[i].cells, nb)
            for j in nb {
                XCTAssertLessThanOrEqual(abs(j / 9 - r), 1)
                XCTAssertLessThanOrEqual(abs(j % 9 - c), 1)
                XCTAssertTrue(MineGeometry.neighbors8[j].contains(i), "symmetric \(i)-\(j)")
            }
        }
    }

    func testUnitMasks() {
        XCTAssertEqual(MineGeometry.unitBits.count, 27)
        for u in 0..<27 {
            XCTAssertEqual(MineGeometry.unitBits[u].cells, Board.units[u])
        }
        XCTAssertEqual(MineGeometry.rowBits[4].cells, Array(36..<45))
        XCTAssertEqual(MineGeometry.columnBits[2].cells, [2, 11, 20, 29, 38, 47, 56, 65, 74])
        XCTAssertEqual(MineGeometry.boxBits[8].cells, [60, 61, 62, 69, 70, 71, 78, 79, 80])
        for i in 0..<81 {
            let containing = MineGeometry.unitBits.filter { $0.contains(i) }.count
            XCTAssertEqual(containing, 3)
        }
        for group in [MineGeometry.rowBits, MineGeometry.columnBits, MineGeometry.boxBits] {
            var union = MineBits.empty
            for u in group {
                XCTAssertTrue(union.isDisjoint(with: u))
                union = union.union(u)
            }
            XCTAssertEqual(union, MineBits.all)
        }
    }

    // MARK: - Symmetries

    func testSymmetriesFormD4() {
        let maps = MineGeometry.symmetries
        XCTAssertEqual(maps.count, 8)
        XCTAssertEqual(maps[0], Array(0..<81))
        XCTAssertEqual(Set(maps).count, 8, "8 distinct transforms")
        for m in maps {
            XCTAssertEqual(m.sorted(), Array(0..<81), "permutation")
        }
        // Closed under composition, with inverses.
        let all = Set(maps)
        for a in maps {
            for b in maps {
                let composed = (0..<81).map { b[a[$0]] }
                XCTAssertTrue(all.contains(composed))
            }
            let inverse = (0..<81).map { j in a.firstIndex(of: j)! }
            XCTAssertTrue(all.contains(inverse))
        }
        // Rotation 90° has order 4.
        var r = Array(0..<81)
        for _ in 0..<4 { r = r.map { maps[1][$0] } }
        XCTAssertEqual(r, Array(0..<81))
        XCTAssertEqual(maps[1][0], 8, "(0,0) -> (0,8)")
    }

    func testSymmetriesKeepUnitsAndAdjacency() {
        let unitSet = Set(MineGeometry.unitBits)
        let boxSet = Set(MineGeometry.boxBits)
        for k in 0..<8 {
            for u in MineGeometry.unitBits {
                XCTAssertTrue(unitSet.contains(MineGeometry.transform(u, by: k)), "transform \(k)")
            }
            for b in MineGeometry.boxBits {
                XCTAssertTrue(boxSet.contains(MineGeometry.transform(b, by: k)))
            }
            let map = MineGeometry.symmetries[k]
            for i in 0..<81 {
                let image = MineGeometry.neighbors8[i].map { map[$0] }.sorted()
                XCTAssertEqual(image, MineGeometry.neighbors8[map[i]], "adjacency kept by \(k) at \(i)")
            }
        }
    }

    // MARK: - Rules

    func testValidityAndClues() {
        // Hand-made N=1 layout: row r has its mine in column (3r + r/3) % 9 (a sudoku-like transversal).
        var mines = MineBits()
        for r in 0..<9 { mines.insert(r * 9 + (3 * r + r / 3) % 9) }
        XCTAssertTrue(MineLayoutTests.independentlyValid(mines, n: 1))
        XCTAssertTrue(MineRules.isValidLayout(mines, n: 1))
        XCTAssertFalse(MineRules.isValidLayout(mines, n: 2))
        XCTAssertEqual(MineRules.unitCounts(mines), [Int](repeating: 1, count: 27))

        // Moving one mine within its row breaks a column (and box).
        let first = mines.cells[0]
        let moved = mines.removing(first).inserting(first + 1)
        XCTAssertFalse(MineRules.isValidLayout(moved, n: 1))
        XCTAssertFalse(MineRules.isValidLayout(mines.removing(first), n: 1))
        XCTAssertFalse(MineRules.isValidLayout(MineBits.empty, n: 1))
        XCTAssertTrue(MineRules.isValidLayout(MineBits.empty, n: 0))
        XCTAssertTrue(MineRules.isValidLayout(MineBits.all, n: 9))

        let clues = MineRules.clues(mines)
        XCTAssertEqual(clues.count, 81)
        for i in 0..<81 {
            XCTAssertEqual(Int(clues[i]), MineLayoutTests.bruteClue(i, mines))
            XCTAssertEqual(MineRules.clue(at: i, mines: mines), MineLayoutTests.bruteClue(i, mines))
        }
        XCTAssertEqual(MineRules.clues(MineBits.all)[40], 8)
        XCTAssertEqual(MineRules.clues(MineBits.all)[0], 3)
        XCTAssertEqual(MineRules.maxClue(n: 1), 3)
        XCTAssertEqual(MineRules.maxClue(n: 2), 6)
        XCTAssertEqual(MineRules.maxClue(n: 3), 8)
    }

    // MARK: - Sampler

    private static var validitySamples: Int {
        #if os(iOS)
        return 1_000
        #else
        return 10_000
        #endif
    }

    func testSamplesAreValidAndCluesBounded() {
        for n in 1...3 {
            var rng = SplitMix64(seed: 0x4D46_0000 + UInt64(n))
            var maxClue = 0
            for _ in 0..<MineLayoutTests.validitySamples {
                let mines = MineLayoutSampler.sample(n: n, using: &rng)
                XCTAssertTrue(MineLayoutTests.independentlyValid(mines, n: n), "n=\(n) \(mines.cells)")
                XCTAssertTrue(MineRules.isValidLayout(mines, n: n))
                for i in 0..<81 where !mines.contains(i) {
                    maxClue = max(maxClue, MineRules.clue(at: i, mines: mines))
                }
            }
            XCTAssertLessThanOrEqual(maxClue, [0, 3, 6, 8][n], "n=\(n)")
        }
        // n = 4 (experiments only, plan §1.2.5) and the complement side are valid too.
        for n in [4, 5, 8] {
            for seed in UInt64(0)..<50 {
                let mines = MineLayoutSampler.sample(n: n, seed: seed)
                XCTAssertTrue(MineLayoutTests.independentlyValid(mines, n: n), "n=\(n) seed \(seed)")
            }
        }
    }

    func testSamplerIsDeterministic() {
        for n in 1...4 {
            for seed: UInt64 in [0, 1, 42, 0xDEAD_BEEF, UInt64.max] {
                let a = MineLayoutSampler.sample(n: n, seed: seed)
                let b = MineLayoutSampler.sample(n: n, seed: seed)
                XCTAssertEqual(a, b)
                var rng = SplitMix64(seed: seed)
                XCTAssertEqual(MineLayoutSampler.sample(n: n, using: &rng), a)
            }
            // One sample consumes exactly 15 draws (3 band triples, 3 stack triples, 9 box patterns).
            var rng = SplitMix64(seed: 7)
            let first = MineLayoutSampler.sample(n: n, using: &rng)
            var reference = SplitMix64(seed: 7)
            for _ in 0..<15 { _ = reference.next() }
            XCTAssertEqual(rng.state, reference.state, "n=\(n)")
            // The second draw from the stream equals a sample from the advanced generator.
            let second = MineLayoutSampler.sample(n: n, using: &rng)
            XCTAssertEqual(MineLayoutSampler.sample(n: n, using: &reference), second)
            XCTAssertTrue(MineRules.isValidLayout(first, n: n) && MineRules.isValidLayout(second, n: n))
        }
        // Different seeds give many different layouts.
        var seen = Set<MineBits>()
        for seed in UInt64(0)..<200 { seen.insert(MineLayoutSampler.sample(n: 2, seed: seed)) }
        XCTAssertGreaterThan(seen.count, 195)
    }

    private static var uniformitySamples: Int {
        #if os(iOS)
        return 10_000
        #else
        return 50_000
        #endif
    }

    /// Coarse uniformity: every cell is a mine with frequency n/9 within ±0.01 (±0.02 with the smaller iOS count).
    func testCellFrequenciesAreUniform() {
        let samples = MineLayoutTests.uniformitySamples
        #if os(iOS)
        let tolerance = 0.02
        #else
        let tolerance = 0.01
        #endif
        for n in 1...3 {
            var rng = SplitMix64(seed: 0x5546_0000 + UInt64(n))
            var hits = [Int](repeating: 0, count: 81)
            for _ in 0..<samples {
                for i in MineLayoutSampler.sample(n: n, using: &rng).cells { hits[i] += 1 }
            }
            let expected = Double(n) / 9.0
            var worst = 0.0
            for i in 0..<81 {
                let f = Double(hits[i]) / Double(samples)
                worst = max(worst, abs(f - expected))
                XCTAssertEqual(f, expected, accuracy: tolerance, "n=\(n) cell \(i)")
            }
            print("[minefield-exp] cell frequency n=\(n): \(samples) samples, max |f - n/9| = \(worst)")
        }
    }

    /// N=1: in each band the map row -> stack of its mine is one of the 3! permutations, all equally likely
    /// (chi-square with 5 degrees of freedom, loose threshold 30; p ≈ 1.5e-5 under uniformity).
    func testBandAssignmentChiSquareN1() {
        let samples = MineLayoutTests.uniformitySamples
        var rng = SplitMix64(seed: 0xC41)
        var counts = [[Int]](repeating: [Int](repeating: 0, count: 6), count: 3)
        let perms = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        for _ in 0..<samples {
            let mines = MineLayoutSampler.sample(n: 1, using: &rng)
            for band in 0..<3 {
                var stacks: [Int] = []
                for r in (3 * band)..<(3 * band + 3) {
                    let cell = MineGeometry.rowBits[r].intersection(mines).first!
                    stacks.append((cell % 9) / 3)
                }
                let index = perms.firstIndex(of: stacks)
                XCTAssertNotNil(index)
                if let index { counts[band][index] += 1 }
            }
        }
        let expected = Double(samples) / 6.0
        for band in 0..<3 {
            var chi = 0.0
            for k in 0..<6 {
                let d = Double(counts[band][k]) - expected
                chi += d * d / expected
            }
            print("[minefield-exp] N=1 band \(band) row->stack chi-square \(chi) (df 5), counts \(counts[band])")
            XCTAssertLessThan(chi, 30.0, "band \(band)")
        }
    }

    // MARK: - Fingerprint

    func testLayoutFingerprintInvariantUnderD4() {
        for n in 1...3 {
            for seed in UInt64(0)..<100 {
                let mines = MineLayoutSampler.sample(n: n, seed: seed)
                let fp = MineFingerprint.layout(mines)
                let canonical = MineFingerprint.canonicalLayout(mines)
                XCTAssertEqual(canonical.count, 81)
                XCTAssertEqual(canonical.filter { $0 == 1 }.count, 9 * n)
                for k in 0..<8 {
                    let image = MineGeometry.transform(mines, by: k)
                    XCTAssertTrue(MineRules.isValidLayout(image, n: n), "D4 keeps validity")
                    XCTAssertEqual(MineFingerprint.layout(image), fp, "n=\(n) seed \(seed) transform \(k)")
                    XCTAssertEqual(MineFingerprint.canonicalLayout(image), canonical)
                }
            }
        }
    }

    func testCanonicalLayoutIsMinimalImage() {
        let mines = MineLayoutSampler.sample(n: 2, seed: 99)
        let images: [[UInt8]] = (0..<8).map { k in
            let t = MineGeometry.transform(mines, by: k)
            return (0..<81).map { t.contains($0) ? UInt8(1) : UInt8(0) }
        }
        let minimal = images.min { $0.lexicographicallyPrecedes($1) }!
        XCTAssertEqual(MineFingerprint.canonicalLayout(mines), minimal)
    }

    /// Fingerprints agree exactly when the layouts are D4-equivalent (sampled).
    func testLayoutFingerprintSeparatesClasses() {
        for n in 1...3 {
            var byFingerprint: [UInt64: [UInt8]] = [:]
            var classes = Set<[UInt8]>()
            for seed in UInt64(1_000)..<UInt64(1_600) {
                let mines = MineLayoutSampler.sample(n: n, seed: seed)
                let canonical = MineFingerprint.canonicalLayout(mines)
                let fp = MineFingerprint.layout(mines)
                if let previous = byFingerprint[fp] {
                    XCTAssertEqual(previous, canonical, "fingerprint collision between different classes")
                } else {
                    byFingerprint[fp] = canonical
                }
                classes.insert(canonical)
            }
            XCTAssertEqual(byFingerprint.count, classes.count)
            if n >= 2 { XCTAssertEqual(classes.count, 600, "n=\(n): 600 random layouts are 600 classes") }
        }
        // Same canonical string, different n: impossible (different mine counts), but the prefix also separates n.
        XCTAssertNotEqual(MineFingerprint.layout(MineBits.empty), MineFingerprint.layout(MineBits.all))
    }

    func testPuzzleFingerprintInvariantUnderD4() {
        var rng = SplitMix64(seed: 0xF1F1)
        for n in 1...3 {
            for _ in 0..<50 {
                let mines = MineLayoutSampler.sample(n: n, using: &rng)
                var open = MineBits()
                for i in mines.complement.cells where rng.below(2) == 0 { open.insert(i) }
                let fp = MineFingerprint.puzzle(mines: mines, open: open)
                let canonical = MineFingerprint.canonicalPuzzle(mines: mines, open: open)
                XCTAssertEqual(canonical.filter { $0 == 2 }.count, open.count)
                for k in 0..<8 {
                    let m = MineGeometry.transform(mines, by: k)
                    let o = MineGeometry.transform(open, by: k)
                    XCTAssertEqual(MineFingerprint.puzzle(mines: m, open: o), fp)
                }
                // Opening one more safe cell changes the puzzle key.
                if let extra = mines.complement.subtracting(open).first {
                    XCTAssertNotEqual(MineFingerprint.puzzle(mines: mines, open: open.inserting(extra)), fp)
                }
            }
        }
    }
}
