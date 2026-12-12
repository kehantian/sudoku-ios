import XCTest
import Foundation
import SudokuCore

/// Minefield generator tests (plan §3.7, §7.1 `MineGeneratorTests`). Everything runs by default with fixed seeds and
/// is deterministic. Sizes: a few seeds per preset on macOS (50 with MINEFIELD_EXPERIMENTS=1), one or two on iOS.
final class MineGeneratorTests: XCTestCase {

    static var fullRun: Bool {
        return ProcessInfo.processInfo.environment["MINEFIELD_EXPERIMENTS"] == "1"
    }

    static func seedCount(_ preset: Preset) -> Int {
        #if os(iOS)
        return (preset == .easy || preset == .medium) ? 2 : 1
        #else
        if fullRun { return 50 }
        switch preset {
        case .easy, .medium:
            return 5
        case .hard:
            return 3
        case .expert:
            return 2
        }
        #endif
    }

    struct Generated: Sendable {
        let preset: Preset
        let level: Int
        let seed: UInt64
        let result: MineGenerationResult
    }

    /// Level seeds 1...k of every preset in the minefield namespace, generated once per test process.
    static let generated: [Generated] = {
        var all: [Generated] = []
        for preset in Preset.allCases {
            let band = MineTuning.band(preset)
            for level in 1...MineGeneratorTests.seedCount(preset) {
                let seed = MineTuning.levelSeed(difficultyKey: MineTuning.difficultyKey(preset), level: level, sub: 0)
                guard let result = MineGenerator.generate(baseSeed: seed, band: band) else {
                    preconditionFailure("MineGenerator returned nil without cancellation")
                }
                all.append(Generated(preset: preset, level: level, seed: seed, result: result))
            }
        }
        return all
    }()

    // MARK: - Tuning, custom, seeds

    /// K-M2, K-M16, K-M20 (KT 2026-12-11/12). Hard's clue range 21–32 and accept range L3–L5 were confirmed by KT on
    /// 2026-12-12 after the E5 supplementary experiment; every value here is decided.
    func testPresetBandsAreTheDecidedValues() {
        let expected: [(Preset, Int, Int, Int, Int, Int, Int, Bool)] = [
            (.easy, 1, 20, 28, 2, 1, 2, true),
            (.medium, 2, 20, 30, 3, 2, 3, false),
            (.hard, 3, 21, 32, 5, 3, 5, false),
            (.expert, 3, 14, 20, 5, 4, 5, false),
        ]
        for (preset, n, minClues, maxClues, dig, minLevel, maxLevel, zeroFirst) in expected {
            let band = MineTuning.band(preset)
            XCTAssertEqual(band.n, n, "\(preset)")
            XCTAssertEqual(band.minClues, minClues, "\(preset)")
            XCTAssertEqual(band.maxClues, maxClues, "\(preset)")
            XCTAssertEqual(band.digMaxLevel, dig, "\(preset)")
            XCTAssertEqual(band.minLevel, minLevel, "\(preset)")
            XCTAssertEqual(band.maxLevel, maxLevel, "\(preset)")
            XCTAssertEqual(band.maxAttempts, MineTuning.presetAttempts, "\(preset)")
            XCTAssertEqual(band.zeroFirst, zeroFirst, "\(preset)")
            XCTAssertLessThanOrEqual(band.minClues, band.maxClues)
            XCTAssertLessThanOrEqual(band.maxLevel, band.digMaxLevel, "every accepted level can be dug")
            XCTAssertLessThanOrEqual(band.digMaxLevel, MineTechniqueLevel.highest)
        }
        // Hard and expert share N and the dig ceiling; hard is distinguished by more clues (K-M16).
        XCTAssertGreaterThan(MineTuning.band(.hard).minClues, MineTuning.band(.expert).maxClues)
        XCTAssertEqual(MineTuning.band(.hard).n, MineTuning.band(.expert).n)
        XCTAssertEqual(MineTuning.band(.hard).digMaxLevel, MineTuning.band(.expert).digMaxLevel)
        XCTAssertEqual(MineTuning.presetAttempts, 24)
        XCTAssertEqual(MineTuning.customAttempts, 8)
        XCTAssertEqual(MineTuning.counterNodeCap, 100_000)
        XCTAssertEqual(MineTuning.dedupeMaxTries, 64)
    }

    func testBandScoring() {
        let band = MineBand(n: 2, minClues: 10, maxClues: 20, digMaxLevel: 4, minLevel: 2, maxLevel: 3,
                            maxAttempts: 4)
        XCTAssertEqual(band.levelDistance(1), 1)
        XCTAssertEqual(band.levelDistance(2), 0)
        XCTAssertEqual(band.levelDistance(3), 0)
        XCTAssertEqual(band.levelDistance(5), 2)
        XCTAssertTrue(band.accepts(level: 3, clues: 20))
        XCTAssertFalse(band.accepts(level: 3, clues: 21))
        XCTAssertFalse(band.accepts(level: 4, clues: 12))
        XCTAssertEqual(band.score(level: 2, clues: 15), 0)
        XCTAssertEqual(band.score(level: 4, clues: 23), 13)
        XCTAssertEqual(band.score(level: 1, clues: 20), 10)
    }

    func testCustomDifficultyClampsAndBand() {
        let wild = MinefieldCustom(mines: 9, clues: 1, maxTechnique: 0)
        XCTAssertEqual(wild.mines, 3)
        XCTAssertEqual(wild.clues, MinefieldCustom.cluesRange(mines: 3).lowerBound)
        XCTAssertEqual(wild.maxTechnique, 1)
        let low = MinefieldCustom(mines: 0, clues: 99, maxTechnique: 9)
        XCTAssertEqual(low.mines, 1)
        XCTAssertEqual(low.clues, MinefieldCustom.cluesRange(mines: 1).upperBound)
        XCTAssertEqual(low.maxTechnique, 5)
        let standard = MinefieldCustom()
        XCTAssertEqual(standard.key, "custom-n2-c24-t3")
        XCTAssertEqual(MinefieldCustom.cluesRange(mines: 1), 12...40)
        XCTAssertEqual(MinefieldCustom.cluesRange(mines: 2), 14...44)
        XCTAssertEqual(MinefieldCustom.cluesRange(mines: 3), 16...44)

        // Decoded values are clamped only through `clamped` (as ClassicCustom).
        let json = Data(#"{"mines":7,"clues":2,"maxTechnique":8}"#.utf8)
        let decoded = try? JSONDecoder().decode(MinefieldCustom.self, from: json)
        XCTAssertEqual(decoded?.mines, 7)
        XCTAssertEqual(decoded?.clamped, MinefieldCustom(mines: 3, clues: 16, maxTechnique: 5))
        XCTAssertEqual(decoded?.key, "custom-n3-c16-t5")
        if let data = try? JSONEncoder().encode(standard) {
            XCTAssertEqual(try? JSONDecoder().decode(MinefieldCustom.self, from: data), standard)
        } else {
            XCTFail("MinefieldCustom does not encode")
        }

        let band = MineTuning.band(custom: MinefieldCustom(mines: 1, clues: 30, maxTechnique: 4))
        XCTAssertEqual(band, MineBand(n: 1, minClues: 30, maxClues: 32, digMaxLevel: 4, minLevel: 0, maxLevel: 4,
                                      maxAttempts: MineTuning.customAttempts))
        XCTAssertEqual(MineTuning.band(custom: wild).n, 3)
    }

    func testSeedNamespace() {
        XCTAssertEqual(MineTuning.seedNamespace, "minefield.v1")
        XCTAssertEqual(MineTuning.levelSeed(difficultyKey: "easy", level: 7, sub: 2),
                       SeedDerivation.baseSeed(forKey: "sudoku-v1|minefield.v1|easy|7|2"))
        XCTAssertEqual(MineTuning.infiniteSeed(difficultyKey: "hard", index: 3, sub: 0),
                       SeedDerivation.baseSeed(forKey: "sudoku-v1|inf|minefield.v1|hard|3|0"))
        XCTAssertEqual(MineTuning.randomSeed(difficultyKey: "custom-n2-c24-t3", randomSeed: 42),
                       SeedDerivation.baseSeed(forKey: "sudoku-v1|minefield.v1|custom-n2-c24-t3|r42|0"))
        // Never the classic or killer seed of the same level.
        let mine = MineTuning.levelSeed(difficultyKey: "easy", level: 1, sub: 0)
        XCTAssertNotEqual(mine, SeedDerivation.baseSeed(forKey: SeedDerivation.levelKey(
            mode: "classic", difficultyKey: "easy", level: 1, sub: 0)))
        XCTAssertNotEqual(mine, SeedDerivation.baseSeed(forKey: SeedDerivation.levelKey(
            mode: "killer", difficultyKey: "easy", level: 1, sub: 0)))
        XCTAssertEqual(SeedDerivation.version, "sudoku-v1", "the minefield namespace must not bump the shared version")
        // The layout fingerprint used for dedupe is the D4 fingerprint of the seed's layout.
        for n in 1...3 {
            let seed = MineTuning.levelSeed(difficultyKey: "x", level: n, sub: 0)
            XCTAssertEqual(MineGenerator.layoutFingerprint(n: n, baseSeed: seed),
                           MineFingerprint.layout(MineLayoutSampler.sample(n: n, seed: seed)))
            XCTAssertEqual(MineGenerator.layout(n: n, baseSeed: seed), MineLayoutSampler.sample(n: n, seed: seed))
        }
    }

    // MARK: - Plan §3.7 items 1–2

    func testGeneratedPuzzlesAreUniqueAndSolvableInBand() {
        for g in MineGeneratorTests.generated {
            let band = MineTuning.band(g.preset)
            let board = g.result.board
            let label = "\(g.preset) level \(g.level)"
            XCTAssertEqual(board.n, band.n, label)
            XCTAssertTrue(MineRules.isValidBoard(board), label)
            XCTAssertEqual(board.mines, MineGenerator.layout(n: band.n, baseSeed: g.seed), label)
            XCTAssertGreaterThanOrEqual(board.open.count, band.minClues, label)
            XCTAssertTrue((1...band.maxAttempts).contains(g.result.attempts), label)
            XCTAssertGreaterThan(g.result.work, 0, label)

            // Solvable with the band's techniques; the stored grade is the real (all-technique) grade.
            let spec = board.spec
            XCTAssertTrue(MineGrader.grade(spec, maxLevel: band.digMaxLevel).solved, label)
            XCTAssertEqual(g.result.grade, MineGrader.grade(spec), label)
            XCTAssertTrue(g.result.grade.solved, label)
            XCTAssertLessThanOrEqual(g.result.grade.level, band.digMaxLevel, label)
            if g.result.inBand {
                XCTAssertTrue(band.accepts(level: g.result.grade.level, clues: board.open.count), label)
            }

            // Unique: the counter, then the independent check.
            let count = MineSolver.count(spec, limit: 2)
            XCTAssertEqual(count.count, 1, label)
            XCTAssertFalse(count.capped, label)
            XCTAssertEqual(count.first, board.mines, label)
            if board.n == 1 {
                XCTAssertEqual(MineN1Layouts.matching(spec).map(MineN1Layouts.mines), [board.mines], label)
            } else {
                #if os(iOS)
                let independent = board.n == 2
                #else
                let independent = true
                #endif
                if independent {
                    let brute = BruteMineCounter(spec: spec).count(limit: 2, nodeCap: 50_000_000)
                    XCTAssertFalse(brute.capped, label)
                    XCTAssertEqual(brute.count, 1, label)
                    if let first = brute.first {
                        XCTAssertEqual(MineBits(cells: (0..<81).filter { first[$0] }), board.mines, label)
                    }
                }
            }
        }
        for preset in Preset.allCases {
            let rows = MineGeneratorTests.generated.filter { $0.preset == preset }
            let inBand = rows.filter { $0.result.inBand }.count
            let clues = rows.map { $0.result.clueCount }
            let levels = rows.map { $0.result.grade.level }
            let attempts = rows.map { $0.result.attempts }
            let work = rows.map { $0.result.work }
            var line = "[minefield-exp] M4 generator \(preset.rawValue): in band \(inBand)/\(rows.count) "
            line += "clues \(clues) levels \(levels) attempts \(attempts) work \(work)"
            print(line)
        }
    }

    /// The explainer walks every generated puzzle to the end with graded steps only (no trial, no reveal).
    func testGeneratedPuzzlesExplainWithoutGuessing() {
        for g in MineGeneratorTests.generated {
            guard let trace = MineExplainer.trace(g.result.board) else {
                XCTFail("trace cancelled")
                continue
            }
            XCTAssertEqual(trace.outcome, .solved, "\(g.preset) level \(g.level)")
            XCTAssertTrue(trace.gradedSolved)
            XCTAssertEqual(trace.gradedLevel, g.result.grade.level)
            XCTAssertEqual(trace.gradedStepCount, trace.steps.count, "no trial or reveal step")
        }
    }

    // MARK: - Plan §3.7 item 3: determinism

    func testSameSeedSameResult() {
        var seen: [UInt64] = []
        for g in MineGeneratorTests.generated where g.level == 1 {
            let again = MineGenerator.generate(baseSeed: g.seed, band: MineTuning.band(g.preset))
            XCTAssertEqual(again, g.result, "\(g.preset)")
        }
        for g in MineGeneratorTests.generated {
            seen.append(MineFingerprint.puzzle(mines: g.result.board.mines, open: g.result.board.open))
        }
        XCTAssertEqual(Set(seen).count, seen.count, "different seeds give different puzzles")

        let band = MineBand(n: 2, minClues: 0, maxClues: 81, digMaxLevel: 3, minLevel: 0, maxLevel: 6,
                            maxAttempts: 1)
        let mines = MineGenerator.layout(n: 2, baseSeed: 99)
        let a = MineGenerator.dig(mines: mines, attemptSeed: 5, band: band)
        let b = MineGenerator.dig(mines: mines, attemptSeed: 5, band: band)
        XCTAssertNotNil(a)
        XCTAssertEqual(a, b, "dig is deterministic, work units included")
    }

    // MARK: - Cancellation

    func testCancellationReturnsNilAndNeverChangesTheResult() {
        let band = MineTuning.band(.easy)
        let seed = MineTuning.levelSeed(difficultyKey: "easy", level: 1, sub: 0)
        guard let baseline = MineGenerator.generate(baseSeed: seed, band: band) else {
            return XCTFail("baseline")
        }
        var polls = 0
        let watched = MineGenerator.generate(baseSeed: seed, band: band, isCancelled: {
            polls += 1
            return false
        })
        XCTAssertEqual(watched, baseline, "polling does not change the result")
        // Entry, attempt start, and once per 8 dug cells: an N=1 dig visits at most 72 cells.
        XCTAssertGreaterThanOrEqual(polls, 3)
        for stopAt in [1, 2, 3, polls] {
            var calls = 0
            let cancelled = MineGenerator.generate(baseSeed: seed, band: band, isCancelled: {
                calls += 1
                return calls >= stopAt
            })
            XCTAssertNil(cancelled, "cancelled at poll \(stopAt)")
            XCTAssertEqual(calls, stopAt, "no poll after cancelling")
        }
        XCTAssertEqual(MineGenerator.generate(baseSeed: seed, band: band), baseline, "a later run is unaffected")

        let mines = MineGenerator.layout(n: 1, baseSeed: seed)
        XCTAssertNil(MineGenerator.dig(mines: mines, attemptSeed: 1, band: band, isCancelled: { true }))
    }

    // MARK: - Fallback, budgets, floor

    /// A band nothing can satisfy: the best candidate comes back, legal and unique (plan §7.1).
    func testFallbackIsAlwaysLegal() {
        for n in 1...2 {
            let impossible = MineBand(n: n, minClues: 0, maxClues: 0, digMaxLevel: 3, minLevel: 6, maxLevel: 6,
                                      maxAttempts: 2)
            guard let r = MineGenerator.generate(baseSeed: UInt64(700 + n), band: impossible) else {
                XCTFail("nil")
                continue
            }
            XCTAssertFalse(r.inBand)
            XCTAssertEqual(r.attempts, 2)
            XCTAssertTrue(r.grade.solved)
            XCTAssertLessThanOrEqual(r.grade.level, 3)
            XCTAssertTrue(MineRules.isValidBoard(r.board))
            let count = MineSolver.count(r.board.spec)
            XCTAssertEqual(count.count, 1)
            XCTAssertFalse(count.capped)

            // Zero attempts still run one attempt.
            let none = MineBand(n: n, minClues: 0, maxClues: 0, digMaxLevel: 2, minLevel: 6, maxLevel: 6,
                                maxAttempts: 0)
            XCTAssertEqual(MineGenerator.generate(baseSeed: 5, band: none)?.attempts, 1)
        }
    }

    func testLevelBudgetStopsNewAttempts() {
        let impossible = MineBand(n: 1, minClues: 0, maxClues: 0, digMaxLevel: 2, minLevel: 6, maxLevel: 6,
                                  maxAttempts: 4)
        let one = MineGenerator.generate(baseSeed: 11, band: impossible, levelBudget: 0)
        XCTAssertEqual(one?.attempts, 1)
        XCTAssertEqual(one?.inBand, false)
        let all = MineGenerator.generate(baseSeed: 11, band: impossible, levelBudget: Int.max)
        XCTAssertEqual(all?.attempts, 4)
        if let one = one, let all = all {
            XCTAssertLessThan(one.work, all.work)
            XCTAssertLessThanOrEqual(all.grade.level, 2)
        }
    }

    /// A tiny grade budget keeps every cell open (every dig grade is exhausted), deterministically.
    func testGradeBudgetExhaustionKeepsCellsOpen() {
        let band = MineBand(n: 2, minClues: 0, maxClues: 81, digMaxLevel: 3, minLevel: 0, maxLevel: 6,
                            maxAttempts: 1)
        let mines = MineGenerator.layout(n: 2, baseSeed: 31)
        guard let dug = MineGenerator.dig(mines: mines, attemptSeed: 3, band: band, gradeBudget: 0) else {
            return XCTFail("nil")
        }
        XCTAssertEqual(dug.open, mines.complement)
        XCTAssertEqual(dug.checks, 63)
        XCTAssertEqual(dug.grade.level, 1)
    }

    func testMinCluesFloorAndMinimality() {
        // Floor above the safe count: nothing is dug.
        let mines = MineGenerator.layout(n: 1, baseSeed: 21)
        let full = MineBand(n: 1, minClues: 81, maxClues: 81, digMaxLevel: 5, minLevel: 0, maxLevel: 6,
                            maxAttempts: 1)
        let untouched = MineGenerator.dig(mines: mines, attemptSeed: 1, band: full)
        XCTAssertEqual(untouched?.open, mines.complement)
        XCTAssertEqual(untouched?.checks, 0)
        XCTAssertEqual(untouched?.grade.level, 1)

        // A floor stops the digging exactly there or above.
        let floor40 = MineBand(n: 1, minClues: 40, maxClues: 81, digMaxLevel: 3, minLevel: 0, maxLevel: 6,
                               maxAttempts: 1)
        if let dug = MineGenerator.dig(mines: mines, attemptSeed: 1, band: floor40) {
            XCTAssertGreaterThanOrEqual(dug.open.count, 40)
        } else {
            XCTFail("nil")
        }

        // Without a floor and with an unlimited grade budget, one pass is minimal (monotonicity, plan §3.2): closing
        // any single remaining clue breaks the technique ceiling.
        for (n, cap, seed) in [(1, 2, UInt64(41)), (2, 3, UInt64(42))] {
            let layout = MineGenerator.layout(n: n, baseSeed: seed)
            let band = MineBand(n: n, minClues: 0, maxClues: 81, digMaxLevel: cap, minLevel: 0, maxLevel: 6,
                                maxAttempts: 1)
            guard let dug = MineGenerator.dig(mines: layout, attemptSeed: seed, band: band,
                                              gradeBudget: MineGrader.unlimitedBudget) else {
                XCTFail("nil")
                continue
            }
            XCTAssertTrue(dug.grade.solved)
            XCTAssertLessThanOrEqual(dug.grade.level, cap)
            for cell in dug.open.cells {
                let weaker = MineSpec(n: n, mines: layout, open: dug.open.removing(cell))
                XCTAssertFalse(MineGrader.grade(weaker, maxLevel: cap).solved, "n=\(n) cell \(cell) could close")
            }
        }
    }

    // MARK: - zeroFirst

    func testZeroFirstOrder() {
        var openZerosPlain = 0
        var openZerosFirst = 0
        for k in 0..<4 {
            let n = 1 + k % 2
            let mines = MineGenerator.layout(n: n, baseSeed: UInt64(900 + k))
            let seed = UInt64(77 + k)
            let plain = MineGenerator.digOrder(mines: mines, attemptSeed: seed, zeroFirst: false)
            let zeroFirst = MineGenerator.digOrder(mines: mines, attemptSeed: seed, zeroFirst: true)
            XCTAssertEqual(plain.sorted(), mines.complement.cells)
            XCTAssertEqual(zeroFirst.sorted(), plain.sorted())
            let isZero = { (cell: Int) -> Bool in MineRules.clue(at: cell, mines: mines) == 0 }
            let zeros = plain.filter(isZero)
            XCTAssertFalse(zeros.isEmpty)
            XCTAssertEqual(zeroFirst, zeros + plain.filter { !isZero($0) }, "stable partition, zeros first")

            let band = MineBand(n: n, minClues: 0, maxClues: 81, digMaxLevel: 3, minLevel: 0, maxLevel: 6,
                                maxAttempts: 1)
            let bandZero = MineBand(n: n, minClues: 0, maxClues: 81, digMaxLevel: 3, minLevel: 0, maxLevel: 6,
                                    maxAttempts: 1, zeroFirst: true)
            if let a = MineGenerator.dig(mines: mines, attemptSeed: seed, band: band),
               let b = MineGenerator.dig(mines: mines, attemptSeed: seed, band: bandZero) {
                openZerosPlain += a.open.cells.filter(isZero).count
                openZerosFirst += b.open.cells.filter(isZero).count
                XCTAssertTrue(b.grade.solved)
                XCTAssertEqual(MineSolver.count(MineSpec(n: n, mines: mines, open: b.open)).count, 1)
            } else {
                XCTFail("nil")
            }
        }
        print("[minefield-exp] M4 zeroFirst: open zero clues over 4 digs plain \(openZerosPlain) "
              + "zeroFirst \(openZerosFirst)")
    }
}

/// Small statistics helpers for the minefield generator tests and experiments.
enum MineGenStats {
    /// Nearest-rank style percentile of an ascending copy: element at `min(count - 1, count * p / 100)`.
    static func percentile(_ values: [Int], _ p: Int) -> Int {
        if values.isEmpty { return 0 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, sorted.count * p / 100)]
    }

    static func percentile(_ values: [Double], _ p: Int) -> Double {
        if values.isEmpty { return 0 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, sorted.count * p / 100)]
    }

    /// "v:count" pairs for the values 0...maxValue that occur.
    static func histogram(_ values: [Int], maxValue: Int) -> String {
        var counts = [Int](repeating: 0, count: maxValue + 1)
        for v in values where v >= 0 && v <= maxValue { counts[v] += 1 }
        var parts: [String] = []
        for (v, c) in counts.enumerated() where c > 0 { parts.append("\(v):\(c)") }
        return parts.joined(separator: " ")
    }

    static func ms(_ nanos: UInt64) -> Double {
        return Double(nanos) / 1_000_000
    }

    static func format(_ value: Double) -> String {
        return String(format: "%.1f", value)
    }
}
