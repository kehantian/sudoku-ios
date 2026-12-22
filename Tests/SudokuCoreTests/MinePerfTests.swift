import XCTest
import Foundation
import SudokuCore

/// `[perf]` lines for the minefield generator (plan §2.7, §7.2). Runs by default with a small size (2 seeds per
/// preset on macOS, 1 on iOS; 30 with MINEFIELD_EXPERIMENTS=1). Asserts on deterministic outcomes; the wall-clock
/// assertion is 5× the plan's target and only runs in optimized macOS builds (CI `swift test -c release`).
final class MinePerfTests: XCTestCase {

    static var fullRun: Bool {
        return ProcessInfo.processInfo.environment["MINEFIELD_EXPERIMENTS"] == "1"
    }

    /// Plan §2.7 generation targets in milliseconds (expert: p95).
    static func targetMs(_ preset: Preset) -> Double {
        switch preset {
        case .easy:
            return 100
        case .medium:
            return 300
        case .hard:
            return 1_000
        case .expert:
            return 2_500
        }
    }

    func testGeneratorPerformancePrints() {
        #if os(iOS)
        let seeds = 1
        #else
        let seeds = MinePerfTests.fullRun ? 30 : 2
        #endif
        for preset in Preset.allCases {
            let band = MineTuning.band(preset)
            var millis: [Double] = []
            var works: [Int] = []
            var attempts: [Int] = []
            var inBand = 0
            for k in 0..<seeds {
                // Infinite-stream seeds, so these differ from the level seeds of MineGeneratorTests.
                let seed = MineTuning.infiniteSeed(difficultyKey: MineTuning.difficultyKey(preset), index: k + 1, sub: 0)
                let t0 = DispatchTime.now().uptimeNanoseconds
                let result = MineGenerator.generate(baseSeed: seed, band: band)
                let t1 = DispatchTime.now().uptimeNanoseconds
                guard let r = result else {
                    XCTFail("nil without cancellation")
                    continue
                }
                millis.append(MineGenStats.ms(t1 - t0))
                works.append(r.work)
                attempts.append(r.attempts)
                if r.inBand { inBand += 1 }
                XCTAssertTrue(r.grade.solved)
                XCTAssertTrue((1...band.maxAttempts).contains(r.attempts))
            }
            let p95 = MineGenStats.percentile(millis, 95)
            let workPerMs = Double(works.reduce(0, +)) / max(0.001, millis.reduce(0, +))
            var line = "[perf] minefield generate \(preset.rawValue) n=\(band.n): \(seeds) puzzles, "
            line += "ms median \(MineGenStats.format(MineGenStats.percentile(millis, 50))) "
            line += "p95 \(MineGenStats.format(p95)) max \(MineGenStats.format(millis.max() ?? 0)); "
            line += "work median \(MineGenStats.percentile(works, 50)) max \(works.max() ?? 0); "
            line += "attempts \(attempts); in band \(inBand)/\(seeds); work units per ms "
            line += "\(MineGenStats.format(workPerMs)); target \(Int(MinePerfTests.targetMs(preset))) ms"
            print(line)
            #if !DEBUG && !os(iOS)
            XCTAssertLessThanOrEqual(p95, 5 * MinePerfTests.targetMs(preset),
                                     "\(preset): p95 above 5x the plan target (§7.2)")
            #endif
        }
    }

    /// Per-grade cost while digging: one attempt per n at the L5 ceiling, every dig grade timed.
    func testDigGradePerformancePrints() {
        #if os(iOS)
        let digs = 1
        #else
        let digs = MinePerfTests.fullRun ? 10 : 1
        #endif
        for n in 1...3 {
            let band = MineBand(n: n, minClues: 0, maxClues: 81, digMaxLevel: 5, minLevel: 0, maxLevel: 6,
                                maxAttempts: 1)
            var works: [Int] = []
            var millis: [Double] = []
            var clues: [Int] = []
            for k in 0..<digs {
                let mines = MineGenerator.layout(n: n, baseSeed: UInt64(0x9E4_000 + 100 * n + k))
                let t0 = DispatchTime.now().uptimeNanoseconds
                guard let dug = MineGenerator.dig(mines: mines, attemptSeed: UInt64(k + 1), band: band) else {
                    XCTFail("nil")
                    continue
                }
                let t1 = DispatchTime.now().uptimeNanoseconds
                works.append(dug.work)
                millis.append(MineGenStats.ms(t1 - t0))
                clues.append(dug.open.count)
                XCTAssertTrue(dug.grade.solved)
                XCTAssertGreaterThan(dug.checks, 0)
            }
            print("[perf] minefield dig n=\(n) cap=L5: \(digs) digs, clues \(clues), work \(works), "
                  + "ms \(millis.map { MineGenStats.format($0) })")
        }
    }
}
