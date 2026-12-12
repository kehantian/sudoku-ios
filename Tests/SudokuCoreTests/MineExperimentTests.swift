import XCTest
import Foundation
import SudokuCore

/// Minefield experiments (plan §7.1 `MineExperimentTests`). Print only, prefixed `[minefield-exp]` / `[perf]`.
/// By default they run with small sample counts so CI stays fast and still prints the data; set
/// MINEFIELD_EXPERIMENTS=1 for the full sizes. E5 always runs its full size (100 + 100 puzzles) outside iOS.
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

    // MARK: - E4 (plan §4.1)

    /// CI cannot pass environment variables (plan §7.1): flip this to true in a one-off `[core-only]` commit to print
    /// the full E4 sizes, then flip it back.
    static let e4ForceFull = false

    static var e4Full: Bool {
        return fullRun || e4ForceFull
    }

    /// E4-a: dig to the bottom (`minClues = 0`, one attempt) for N ∈ {1, 2, 3} and every technique ceiling L1...L5,
    /// plus N=4 at L5 for reference. One `[minefield-exp] E4 dig` line per dig, then a summary per (N, ceiling) with
    /// the clue percentiles and the plan's rule (minClues = p20, maxClues = p80 + 2), the level distribution, the
    /// open zero clues, work units and milliseconds. Data for K-M2, K-M12, K-M16 and K-M20.
    func testE4DigToTheBottom() {
        #if os(iOS)
        print("[minefield-exp] E4 skipped on iOS")
        #else
        let seeds = MineExperimentTests.e4Full ? 200 : 2
        var configs: [(n: Int, cap: Int, seeds: Int)] = []
        for n in 1...3 {
            for cap in 1...5 { configs.append((n: n, cap: cap, seeds: seeds)) }
        }
        configs.append((n: 4, cap: 5, seeds: MineExperimentTests.e4Full ? 50 : 1))
        for config in configs {
            let n = config.n
            let band = MineBand(n: n, minClues: 0, maxClues: 81, digMaxLevel: config.cap, minLevel: 0, maxLevel: 6,
                                maxAttempts: 1)
            var clues: [Int] = []
            var levels: [Int] = []
            var usesCap = 0
            var openZeros: [Int] = []
            var works: [Int] = []
            var millis: [Double] = []
            for k in 0..<config.seeds {
                let seed = MineTuning.levelSeed(difficultyKey: "e4-n\(n)", level: k + 1, sub: 0)
                let mines = MineGenerator.layout(n: n, baseSeed: seed)
                let attemptSeed = SeedDerivation.attemptSeed(base: seed, attempt: 0)
                let t0 = DispatchTime.now().uptimeNanoseconds
                guard let dug = MineGenerator.dig(mines: mines, attemptSeed: attemptSeed, band: band) else {
                    XCTFail("nil without cancellation")
                    continue
                }
                let ms = MineGenStats.ms(DispatchTime.now().uptimeNanoseconds - t0)
                let zeros = dug.open.cells.filter { MineRules.clue(at: $0, mines: mines) == 0 }.count
                XCTAssertTrue(dug.grade.solved)
                XCTAssertLessThanOrEqual(dug.grade.level, config.cap)
                clues.append(dug.open.count)
                levels.append(dug.grade.level)
                if dug.grade.level == config.cap { usesCap += 1 }
                openZeros.append(zeros)
                works.append(dug.work)
                millis.append(ms)
                print("[minefield-exp] E4 dig n=\(n) cap=L\(config.cap) #\(k + 1) clues=\(dug.open.count) "
                      + "level=\(dug.grade.level) passes=\(dug.grade.techniqueCounts) zeros=\(zeros) "
                      + "checks=\(dug.checks) work=\(dug.work) ms=\(MineGenStats.format(ms))")
            }
            let p20 = MineGenStats.percentile(clues, 20)
            let p80 = MineGenStats.percentile(clues, 80)
            let p95ms = MineGenStats.percentile(millis, 95)
            var summary = "[minefield-exp] E4 summary dig n=\(n) cap=L\(config.cap) digs=\(clues.count): "
            summary += "clues min \(clues.min() ?? 0) p20 \(p20) p50 \(MineGenStats.percentile(clues, 50)) p80 \(p80) "
            summary += "max \(clues.max() ?? 0) -> rule minClues \(p20) maxClues \(p80 + 2); "
            summary += "levels {\(MineGenStats.histogram(levels, maxValue: 6))} reaching the cap \(usesCap)/\(clues.count); "
            summary += "open zero clues p50 \(MineGenStats.percentile(openZeros, 50)) max \(openZeros.max() ?? 0); "
            summary += "work p50 \(MineGenStats.percentile(works, 50)) p95 \(MineGenStats.percentile(works, 95)) "
            summary += "max \(works.max() ?? 0); ms p50 \(MineGenStats.format(MineGenStats.percentile(millis, 50))) "
            summary += "p95 \(MineGenStats.format(p95ms)) max \(MineGenStats.format(millis.max() ?? 0)) "
            summary += "(one attempt; p95 x 3 = \(MineGenStats.format(3 * p95ms)) ms)"
            print(summary)
        }
        #endif
    }

    /// E4-b: the full generator (attempts, acceptance, fallback) on the preset bands, two variants the plan names as
    /// fallbacks (easy without `zeroFirst`, the opposite of the decided easy band, and expert with `minLevel` L3) and a
    /// few custom settings (K-M12). One line per puzzle, then a summary per configuration (`generationRun`).
    func testE4PresetGeneration() {
        #if os(iOS)
        print("[minefield-exp] E4 skipped on iOS")
        #else
        let seeds = MineExperimentTests.e4Full ? 100 : 2
        let easy = MineTuning.band(.easy)
        let expert = MineTuning.band(.expert)
        var configs: [(name: String, key: String, band: MineBand)] = []
        for preset in Preset.allCases {
            configs.append((name: preset.rawValue, key: MineTuning.difficultyKey(preset), band: MineTuning.band(preset)))
        }
        // The decided easy band digs zeroFirst (K-M16); the variant keeps the plain order for comparison.
        configs.append((name: easy.zeroFirst ? "easy-zeroFirst" : "easy+zeroFirst", key: "easy",
                        band: MineBand(n: easy.n, minClues: easy.minClues, maxClues: easy.maxClues,
                                       digMaxLevel: easy.digMaxLevel, minLevel: easy.minLevel,
                                       maxLevel: easy.maxLevel, maxAttempts: easy.maxAttempts,
                                       zeroFirst: !easy.zeroFirst)))
        configs.append((name: "expert+minL3", key: "expert",
                        band: MineBand(n: expert.n, minClues: expert.minClues, maxClues: expert.maxClues,
                                       digMaxLevel: expert.digMaxLevel, minLevel: 3, maxLevel: expert.maxLevel,
                                       maxAttempts: expert.maxAttempts)))
        for custom in [MinefieldCustom(), MinefieldCustom(mines: 1, clues: 12, maxTechnique: 5),
                       MinefieldCustom(mines: 2, clues: 14, maxTechnique: 5),
                       MinefieldCustom(mines: 3, clues: 16, maxTechnique: 5)] {
            configs.append((name: custom.key, key: custom.key, band: MineTuning.band(custom: custom)))
        }
        for config in configs {
            _ = MineExperimentTests.generationRun(tag: "E4", name: config.name, key: config.key, band: config.band,
                                                  seeds: seeds)
        }
        #endif
    }

    // MARK: - E5 (K-M16 supplementary, plan §4.1)

    /// E5: 100 fixed level seeds each for the hard band exactly as `MineTuning.band(.hard)` returns it (N=3, dig L5,
    /// PROVISIONAL clues 21–32) and the decided expert band (clues 14–20), through the real generator. Runs in the
    /// default test run (no flag; skipped on iOS like E4) because it supplies the data that settles the hard band.
    /// Measurement only: asserts that nothing is nil and every puzzle is solved, never rates, L5 shares or timing.
    func testE5HardExpertSupplementary() {
        #if os(iOS)
        print("[minefield-exp] E5 skipped on iOS")
        #else
        let seeds = 100
        let hard = MineExperimentTests.generationRun(tag: "E5", name: "hard", key: "e5-hard",
                                                     band: MineTuning.band(.hard), seeds: seeds)
        let expert = MineExperimentTests.generationRun(tag: "E5", name: "expert", key: "e5-expert",
                                                       band: MineTuning.band(.expert), seeds: seeds)
        XCTAssertEqual(hard.puzzles, seeds)
        XCTAssertEqual(expert.puzzles, seeds)
        func describe(_ run: GenerationRun) -> String {
            return "clues p50 \(MineGenStats.percentile(run.clues, 50)), uses L5 \(run.uses[5])/\(run.puzzles) "
                + "(\(run.percent(run.uses[5]))%), top level L5 \(run.topL5)/\(run.puzzles) (\(run.percent(run.topL5))%)"
        }
        print("[minefield-exp] E5 compare hard vs expert: hard \(describe(hard)); expert \(describe(expert))")
        #endif
    }

    // MARK: - Shared generation run (E4-b, E5)

    /// Statistics of one `generationRun`.
    struct GenerationRun {
        var inBand = 0
        var attempts: [Int] = []
        var clues: [Int] = []
        var levels: [Int] = []
        var uses = [Int](repeating: 0, count: MineTechniqueLevel.beyond + 1)
        var steps: [Int] = []
        var openZeros: [Int] = []
        var works: [Int] = []
        var millis: [Double] = []

        /// Generated (non-nil) puzzles.
        var puzzles: Int {
            return clues.count
        }

        /// Puzzles whose hardest step is L5.
        var topL5: Int {
            return levels.filter { $0 == 5 }.count
        }

        /// Integer percentage of the generated puzzles (0 when there are none).
        func percent(_ count: Int) -> Int {
            return 100 * count / max(1, puzzles)
        }
    }

    /// Generates level seeds 1...`seeds` of `key` (`MineTuning.levelSeed`, sub 0) with `band` through
    /// `MineGenerator.generate`, prints one "[minefield-exp] <tag> gen" line per puzzle and one
    /// "[minefield-exp] <tag> summary gen" line: acceptance within the attempts (plan: >= 95%), attempts, clues, level
    /// distribution, share of puzzles using each level, explanation steps (easy sanity check: median 12...60), open
    /// zero clues, work and milliseconds (generation only) with the p95 x 3 <= 2.5 s rule of plan §2.7. Asserts only
    /// that nothing is nil and every puzzle is solved.
    static func generationRun(tag: String, name: String, key: String, band: MineBand, seeds: Int) -> GenerationRun {
        var run = GenerationRun()
        for k in 0..<seeds {
            let seed = MineTuning.levelSeed(difficultyKey: key, level: k + 1, sub: 0)
            let t0 = DispatchTime.now().uptimeNanoseconds
            guard let r = MineGenerator.generate(baseSeed: seed, band: band) else {
                XCTFail("nil without cancellation")
                continue
            }
            let ms = MineGenStats.ms(DispatchTime.now().uptimeNanoseconds - t0)
            let board = r.board
            let stepCount = MineExplainer.trace(board)?.steps.count ?? -1
            let zeros = board.open.cells.filter { board.clues[$0] == 0 }.count
            XCTAssertTrue(r.grade.solved, "\(tag) \(name) #\(k + 1)")
            if r.inBand { run.inBand += 1 }
            run.attempts.append(r.attempts)
            run.clues.append(r.clueCount)
            run.levels.append(r.grade.level)
            for level in 1...MineTechniqueLevel.highest where r.grade.techniqueCounts[level] > 0 {
                run.uses[level] += 1
            }
            run.steps.append(stepCount)
            run.openZeros.append(zeros)
            run.works.append(r.work)
            run.millis.append(ms)
            var line = "[minefield-exp] \(tag) gen \(name) n=\(band.n) #\(k + 1) inBand=\(r.inBand) "
            line += "attempts=\(r.attempts) clues=\(r.clueCount) level=\(r.grade.level) "
            line += "passes=\(r.grade.techniqueCounts) steps=\(stepCount) zeros=\(zeros) work=\(r.work) "
            line += "ms=\(MineGenStats.format(ms))"
            print(line)
        }
        let count = run.puzzles
        let p95ms = MineGenStats.percentile(run.millis, 95)
        let useList = (1...MineTechniqueLevel.highest).map { "L\($0) \(run.uses[$0])/\(count)" }
        var summary = "[minefield-exp] \(tag) summary gen \(name) n=\(band.n) clues \(band.minClues)-\(band.maxClues) "
        summary += "dig L\(band.digMaxLevel) accept L\(band.minLevel)-L\(band.maxLevel) zeroFirst=\(band.zeroFirst): "
        summary += "in band \(run.inBand)/\(count) (\(run.percent(run.inBand))%); "
        summary += "attempts p50 \(MineGenStats.percentile(run.attempts, 50)) "
        summary += "p95 \(MineGenStats.percentile(run.attempts, 95)) "
        summary += "max \(run.attempts.max() ?? 0); clues p20 \(MineGenStats.percentile(run.clues, 20)) "
        summary += "p50 \(MineGenStats.percentile(run.clues, 50)) p80 \(MineGenStats.percentile(run.clues, 80)); "
        summary += "levels {\(MineGenStats.histogram(run.levels, maxValue: 6))}; uses \(useList.joined(separator: ", ")); "
        summary += "steps p50 \(MineGenStats.percentile(run.steps, 50)); "
        summary += "open zero clues p50 \(MineGenStats.percentile(run.openZeros, 50)); "
        summary += "work p50 \(MineGenStats.percentile(run.works, 50)) p95 \(MineGenStats.percentile(run.works, 95)) "
        summary += "max \(run.works.max() ?? 0); ms p50 \(MineGenStats.format(MineGenStats.percentile(run.millis, 50))) "
        summary += "p95 \(MineGenStats.format(p95ms)) max \(MineGenStats.format(run.millis.max() ?? 0)); "
        summary += "p95 x 3 = \(MineGenStats.format(3 * p95ms)) ms (rule <= 2500)"
        print(summary)
        return run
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
