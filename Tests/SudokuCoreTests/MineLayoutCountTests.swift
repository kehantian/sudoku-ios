import XCTest
import SudokuCore

/// Independent exact layout counts (plan §1.2, Appendix A).
///
/// `MineLayoutDP` shares no code with `MineLayoutSampler`: it walks the three bands, each band being three
/// rows of n mines (9-bit masks) with n mines per box, and the state is the mine count of each of the 9 columns
/// (4 bits per column). The sampler counts through box row / column profiles instead.
enum MineLayoutDP {
    /// Column-count vector (4 bits per column) of every valid band, with multiplicity.
    static func bandContributions(n: Int) -> [Int: Int] {
        let rows = (0..<512).filter { $0.nonzeroBitCount == n }
        func boxSums(_ mask: Int) -> [Int] {
            return (0..<3).map { s in ((mask >> (3 * s)) & 7).nonzeroBitCount }
        }
        let sums = rows.map(boxSums)
        var result: [Int: Int] = [:]
        for (ia, a) in rows.enumerated() {
            for (ib, b) in rows.enumerated() {
                var need = [0, 0, 0]
                var ok = true
                for s in 0..<3 {
                    need[s] = n - sums[ia][s] - sums[ib][s]
                    if need[s] < 0 { ok = false }
                }
                if !ok { continue }
                for (ic, c) in rows.enumerated() where sums[ic] == need {
                    var key = 0
                    for j in 0..<9 {
                        let column = ((a >> j) & 1) + ((b >> j) & 1) + ((c >> j) & 1)
                        key += column << (4 * j)
                    }
                    result[key, default: 0] += 1
                }
            }
        }
        return result
    }

    static func fits(_ key: Int, n: Int) -> Bool {
        for j in 0..<9 where (key >> (4 * j)) & 15 > n { return false }
        return true
    }

    /// Exact number of layouts with n mines in every row, column and box.
    static func count(n: Int) -> Int {
        let bands = bandContributions(n: n)
        var target = 0
        for j in 0..<9 { target += n << (4 * j) }
        var states: [Int: Int] = [0: 1]
        for _ in 0..<2 {
            var next: [Int: Int] = [:]
            for (state, ways) in states {
                for (key, mult) in bands {
                    let sum = state + key // no carries: state digits <= n, band digits <= 3
                    if fits(sum, n: n) { next[sum, default: 0] += ways * mult }
                }
            }
            states = next
        }
        // Third band: it must bring every column exactly to n (digit-wise difference, no borrows as state <= n).
        var total = 0
        for (state, ways) in states {
            if let mult = bands[target - state] { total += ways * mult }
        }
        return total
    }
}

final class MineLayoutCountTests: XCTestCase {

    func testDPCountN1() {
        XCTAssertEqual(MineLayoutDP.count(n: 1), 46_656)
    }

    func testDPCountN2() {
        XCTAssertEqual(MineLayoutDP.count(n: 2), 731_659_392)
    }

    /// The plan's hand count (§1.2.1, Appendix A) is 398,298,015,072. The DP, the sampler's profile decomposition and
    /// a separate Python prototype of the DP (run while writing M1) agree on it, so it is pinned.
    func testDPCountN3() {
        let dp = MineLayoutDP.count(n: 3)
        print("[minefield-exp] DP layout count n=3: \(dp)")
        XCTAssertEqual(dp, 398_298_015_072)
    }

    func testSamplerCountMatchesDP() {
        for n in 1...3 {
            XCTAssertEqual(MineLayoutSampler.count(n: n), MineLayoutDP.count(n: n), "n=\(n)")
        }
        XCTAssertEqual(MineLayoutSampler.count(n: 1), 46_656)
        XCTAssertEqual(MineLayoutSampler.count(n: 2), 731_659_392)
        XCTAssertEqual(MineLayoutSampler.count(n: 3), 398_298_015_072)
    }

    /// n = 4 is not a preset (plan §1.2.5); checked so that the sampler's integer weights are known not to overflow.
    /// The pinned value was first computed by a Python prototype of the DP while writing M1; the Swift DP repeats it
    /// (macOS only: it is the slowest count, about 3 million state transitions).
    func testCountN4AndComplementSymmetry() {
        let four = MineLayoutSampler.count(n: 4)
        print("[minefield-exp] sampler layout count n=4: \(four)")
        XCTAssertEqual(four, 8_656_620_965_370)
        #if !os(iOS)
        XCTAssertEqual(MineLayoutDP.count(n: 4), four)
        #endif
        // Complement symmetry of layouts: n mines per unit <-> 9 - n.
        for n in 1...4 {
            XCTAssertEqual(MineLayoutSampler.count(n: n), MineLayoutSampler.count(n: 9 - n), "n=\(n)")
        }
    }

    /// N=1 structure (plan §1.2.1): 6 band triples and 6 stack triples, one pattern per box: 6^3 * 6^3.
    func testN1ClosedForm() {
        XCTAssertEqual(MineLayoutSampler.count(n: 1), 216 * 216)
    }
}
