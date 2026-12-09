import XCTest
import Foundation
import SudokuCore

/// Minefield experiments (plan §7.1 `MineExperimentTests`). Print only, prefixed `[minefield-exp]` / `[perf]`.
/// By default they run with small sample counts so CI stays fast and still prints the data; set
/// MINEFIELD_EXPERIMENTS=1 for the full sizes.
final class MineExperimentTests: XCTestCase {

    static var fullRun: Bool {
        return ProcessInfo.processInfo.environment["MINEFIELD_EXPERIMENTS"] == "1"
    }

    // MARK: - E1

    /// E1-a: exact layout counts and D4 class lower bounds (count / 8) for n = 1...4.
    func testE1LayoutCounts() {
        for n in 1...4 {
            let count = MineLayoutSampler.count(n: n)
            let bits = log2(Double(count))
            print("[minefield-exp] E1 n=\(n) layouts \(count) log2 \(String(format: "%.2f", bits)) D4 classes >= \(count / 8)")
        }
        if MineExperimentTests.fullRun {
            for n in 1...4 {
                print("[minefield-exp] E1 n=\(n) independent DP \(MineLayoutDP.count(n: n))")
            }
        }
    }

    /// E1-b: share of uniform layouts that split into n disjoint one-per-row/column/box layouts (the only layouts a
    /// sudoku-derived sampler, method C of plan §3.1, could produce). Also measures sampler speed.
    func testE1DecomposableShare() {
        #if os(iOS)
        let samples = 20
        #else
        let samples = MineExperimentTests.fullRun ? 10_000 : 200
        #endif
        for n in 1...3 {
            var rng = SplitMix64(seed: 0xE1_0000 + UInt64(n))
            var decomposable = 0
            let start = Date()
            var layouts: [MineBits] = []
            layouts.reserveCapacity(samples)
            for _ in 0..<samples { layouts.append(MineLayoutSampler.sample(n: n, using: &rng)) }
            let sampleMs = Date().timeIntervalSince(start) * 1000
            for mines in layouts where MineExperimentTests.decomposes(mines, n: n) {
                decomposable += 1
            }
            if n == 1 { XCTAssertEqual(decomposable, samples, "every N=1 layout is its own transversal") }
            let share = Double(decomposable) / Double(samples)
            print("[minefield-exp] E1 n=\(n) decomposable \(decomposable)/\(samples) = \(String(format: "%.4f", share))")
            print("[perf] minefield layout sampler n=\(n): \(samples) samples in \(String(format: "%.1f", sampleMs)) ms")
        }
    }

    /// True when `mines` (n per unit) is a disjoint union of n layouts with one mine per row, column and box.
    static func decomposes(_ mines: MineBits, n: Int) -> Bool {
        if n == 0 { return mines.isEmpty }
        var rowCells: [[Int]] = Array(repeating: [], count: 9)
        for i in mines.cells { rowCells[i / 9].append(i) }
        var usedColumns = 0
        var usedBoxes = 0
        var chosen = MineBits.empty
        func search(_ row: Int) -> Bool {
            if row == 9 { return decomposes(mines.subtracting(chosen), n: n - 1) }
            for cell in rowCells[row] {
                let column = 1 << (cell % 9)
                let box = 1 << ((cell / 27) * 3 + (cell % 9) / 3)
                if usedColumns & column != 0 || usedBoxes & box != 0 { continue }
                usedColumns |= column
                usedBoxes |= box
                chosen.insert(cell)
                if search(row + 1) { return true }
                chosen.remove(cell)
                usedColumns &= ~column
                usedBoxes &= ~box
            }
            return false
        }
        return search(0)
    }
}
