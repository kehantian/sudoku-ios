import Foundation
import XCTest
import SudokuCore

/// Explain memo (teach E4b-fix, PLAN-e4b-fix §5.4): `Explainer.trace(…, memoize: true)` (the default, `ExplainMemo`)
/// must give exactly the trace of `memoize: false` (the plain `KillerGrader.step`).
///
/// The tests use only the public API, so the guard against drift between the explain engine's mirror
/// (`ExplainEngine.killerStepMemo`, `exactCageEnumerationMemo`, `subsetsMemo`) and the shared grader code compares
/// whole traces: identical steps (every tier-1 deduction with its eliminations and placements, every trial's
/// assumption, chain and dead cell / house), outcome, frozen grade, pass counts, graded step count and end board.
///
/// Printed lines (Core job; times of one run, so off and on are comparable):
///   [speed] <title>: off mean X ms max Y ms (<label>), on mean X ms max Y ms (<label>), identical N/N
///   [speed] slowest: killer/expert/<n> off X ms on Y ms trials T reveals R   (the 10 slowest shipped, by off)
final class ExplainSpeedTests: XCTestCase {

    private struct Sample {
        let label: String
        let offMs: Double
        let onMs: Double
        let identical: Bool
        let trials: Int
        let reveals: Int
    }

    private static func fmt(_ x: Double) -> String {
        return String(format: "%.2f", x)
    }

    /// Killer fixtures, one player-board trace and the LevelCorpus killer levels (the first 5 of each preset): memo
    /// off and on give identical traces. Core job and iOS.
    func testMemoTraceIdentityFixtures() {
        var cases: [(String, Puzzle, [UInt8]?)] = [
            ("killerFixture", SamplePuzzles.killerFixture, nil),
            ("killer45", ExplainFixtures.killer45, nil),
            ("killerTrial", ExplainFixtures.killerTrial, nil),
        ]
        // A player board: row 1 of the solution, plus one wrong digit (treated as empty by `trace`).
        let trial: Puzzle = ExplainFixtures.killerTrial
        var board: [UInt8] = trial.givens
        for i in 0..<9 where board[i] == 0 {
            board[i] = trial.solution[i]
        }
        board[40] = trial.solution[40] % 9 + 1
        cases.append(("killerTrial player board", trial, board))
        XCTAssertEqual(LevelCorpus.missing, [], "LevelCorpus has missing levels")
        for preset in LevelCorpus.presets {
            guard let list = LevelCorpus.list(mode: .killer, preset: preset) else {
                XCTFail("no killer/\(preset.rawValue) list")
                continue
            }
            for entry in list.entries.prefix(5) {
                cases.append(("\(list.label)/\(entry.level)", entry.puzzle, nil))
            }
        }
        XCTAssertEqual(cases.count, 4 + 4 * 5)
        for (label, puzzle, values) in cases {
            let off: SolveTrace? = Explainer.trace(puzzle: puzzle, from: values, memoize: false)
            let on: SolveTrace? = Explainer.trace(puzzle: puzzle, from: values, memoize: true)
            if let problem = ExplainSpeedTests.difference(off, on) {
                XCTFail("\(label): memo changes the trace: \(problem)")
            }
            XCTAssertEqual(on?.outcome, TraceOutcome.solved, label)
        }
    }

    /// All shipped killer-expert levels and 20 infinite killer-expert puzzles: memo off and on give identical traces;
    /// prints the same-run times. Core job only (300 levels; the simulator runs a debug build).
    func testMemoTraceIdentityKillerExpert() {
        #if os(iOS)
        print("[speed] killer expert memo identity: skipped on iOS (Core job only)")
        #else
        XCTAssertEqual(LevelCorpus.missing, [], "LevelCorpus has missing levels")
        guard let list = LevelCorpus.list(mode: .killer, preset: .expert) else {
            XCTFail("no killer/expert list")
            return
        }
        XCTAssertEqual(list.entries.count, LevelCorpus.levelsPerList, list.label)
        var shipped: [Sample] = []
        for entry in list.entries {
            shipped.append(measure("\(list.label)/\(entry.level)", puzzle: entry.puzzle))
        }
        report("killer expert shipped", shipped)
        var infinite: [Sample] = []
        for n in 1...20 {
            let request = GenerationRequest(mode: .killer, difficulty: .preset(.expert), source: .infinite(n))
            guard let gp = PuzzleGenerator.generate(request) else {
                XCTFail("infinite killer expert #\(n): not generated")
                continue
            }
            infinite.append(measure("infinite killer expert #\(n)", puzzle: gp.puzzle))
        }
        report("infinite killer expert", infinite)
        let slowest: [Sample] = shipped.sorted { (a: Sample, b: Sample) -> Bool in
            if a.offMs != b.offMs { return a.offMs > b.offMs }
            return a.label < b.label
        }
        let f: (Double) -> String = ExplainSpeedTests.fmt
        for s in slowest.prefix(10) {
            print("[speed] slowest: \(s.label) off \(f(s.offMs)) ms on \(f(s.onMs)) ms trials \(s.trials) reveals \(s.reveals)")
        }
        fflush(stdout)
        #endif
    }

    // MARK: - Fix-review M2: the memo is really used, and its edge cases keep the trace

    /// Fix-review M2: the identity tests above also pass when the memo is bypassed. Here the memo must answer lookups
    /// (hits > 0) on the killer trial fixture (tier 1 runs up to triples for 84 steps) and the trace must still equal
    /// the memo-off trace. Classic uses no memo.
    func testMemoStatsShowHitsOnKillerFixture() {
        let puzzle: Puzzle = ExplainFixtures.killerTrial
        let off: SolveTrace? = Explainer.trace(puzzle: puzzle, memoize: false)
        let result = Explainer.traceWithMemoStats(puzzle: puzzle)
        if let problem = ExplainSpeedTests.difference(off, result.trace) {
            XCTFail("memo stats run changes the trace: \(problem)")
        }
        XCTAssertEqual(result.trace, Explainer.trace(puzzle: puzzle, memoize: true))
        let stats: ExplainMemoStats = result.stats
        XCTAssertGreaterThan(stats.hits, 0, "the memo never answered a lookup: \(stats)")
        XCTAssertGreaterThan(stats.enumerationMisses + stats.subsetStores, 0, "the memo stored nothing: \(stats)")
        XCTAssertEqual(stats.capacity, 65_536)
        XCTAssertEqual(stats.clears, 0)
        // Deterministic.
        XCTAssertEqual(Explainer.traceWithMemoStats(puzzle: puzzle).stats, stats)

        let classic = Explainer.traceWithMemoStats(puzzle: SamplePuzzles.classicFixture)
        XCTAssertEqual(classic.stats, ExplainMemoStats())
        XCTAssertEqual(classic.trace, Explainer.trace(puzzle: SamplePuzzles.classicFixture))
    }

    /// Fix-review M2: entries learned while the recorder was off (here a whole unrecorded run on the same memo) are
    /// then hit by the recorded trace; it must still record every step exactly as a miss would (same trace as memo
    /// off), from the givens and from a player board.
    func testMemoHitLearnedWithRecorderOffKeepsTrace() {
        let trial: Puzzle = ExplainFixtures.killerTrial
        var board: [UInt8] = trial.givens
        for i in 0..<9 where board[i] == 0 {
            board[i] = trial.solution[i]
        }
        let cases: [(String, Puzzle, [UInt8]?)] = [
            ("killerTrial", trial, nil),
            ("killerTrial player board", trial, board),
            ("killer45", ExplainFixtures.killer45, nil),
        ]
        var learnedHits: Int = 0
        for (label, puzzle, values) in cases {
            let off: SolveTrace? = Explainer.trace(puzzle: puzzle, from: values, memoize: false)
            let result = Explainer.traceWithMemoStats(puzzle: puzzle, from: values, prewarmUnrecorded: true)
            if let problem = ExplainSpeedTests.difference(off, result.trace) {
                XCTFail("\(label): hits learned with the recorder off change the trace: \(problem)")
            }
            XCTAssertEqual(result.trace?.outcome, TraceOutcome.solved, label)
            learnedHits += result.stats.recordedHitsLearnedUnrecorded
        }
        let single = Explainer.traceWithMemoStats(puzzle: trial, prewarmUnrecorded: true).stats
        XCTAssertGreaterThan(single.recordedHitsLearnedUnrecorded, 0,
                             "killerTrial: no recorded hit on an entry learned with the recorder off: \(single)")
        XCTAssertGreaterThan(learnedHits, 0)
    }

    /// Fix-review M2: a tiny capacity forces the tables to be cleared again and again (clears > 0); the trace must be
    /// identical to the memo-off trace in every field (steps with their evidence, outcome, grade, boards, cages).
    func testMemoForcedEvictionKeepsTrace() throws {
        let cases: [(String, Puzzle)] = [
            ("killerTrial", ExplainFixtures.killerTrial),
            ("killer45", ExplainFixtures.killer45),
            ("killerFixture", SamplePuzzles.killerFixture),
        ]
        for capacity in [1, 8] {
            for (label, puzzle) in cases {
                let off: SolveTrace = try XCTUnwrap(Explainer.trace(puzzle: puzzle, memoize: false), label)
                let result = Explainer.traceWithMemoStats(puzzle: puzzle, memoCapacity: capacity)
                let evicted: SolveTrace = try XCTUnwrap(result.trace, label)
                if let problem = ExplainSpeedTests.difference(off, evicted) {
                    XCTFail("\(label) capacity \(capacity): eviction changes the trace: \(problem)")
                }
                XCTAssertEqual(evicted, off, "\(label) capacity \(capacity): not identical in every field")
                XCTAssertEqual(result.stats.capacity, capacity)
                if label == "killerTrial" {
                    XCTAssertGreaterThan(result.stats.clears, 0, "capacity \(capacity): no table was cleared")
                }
            }
        }
    }

    // MARK: - Helpers

    /// Traces `puzzle` with the memo off, then on; fails the test if they differ.
    private func measure(_ label: String, puzzle: Puzzle) -> Sample {
        let t0: Date = Date()
        let off: SolveTrace? = Explainer.trace(puzzle: puzzle, memoize: false)
        let offMs: Double = Date().timeIntervalSince(t0) * 1000
        let t1: Date = Date()
        let on: SolveTrace? = Explainer.trace(puzzle: puzzle, memoize: true)
        let onMs: Double = Date().timeIntervalSince(t1) * 1000
        let problem: String? = ExplainSpeedTests.difference(off, on)
        if let p = problem {
            XCTFail("\(label): memo changes the trace: \(p)")
        }
        XCTAssertEqual(on?.outcome, TraceOutcome.solved, label)
        var trials: Int = 0
        var reveals: Int = 0
        for s in on?.steps ?? [] {
            if s.technique == .trial { trials += 1 }
            if s.technique == .reveal { reveals += 1 }
        }
        return Sample(label: label, offMs: offMs, onMs: onMs, identical: problem == nil, trials: trials,
                      reveals: reveals)
    }

    private func report(_ title: String, _ samples: [Sample]) {
        let f: (Double) -> String = ExplainSpeedTests.fmt
        let n: Double = Double(max(samples.count, 1))
        let offMean: Double = samples.reduce(0) { (sum: Double, s: Sample) -> Double in sum + s.offMs } / n
        let onMean: Double = samples.reduce(0) { (sum: Double, s: Sample) -> Double in sum + s.onMs } / n
        var offMax: Sample? = nil
        var onMax: Sample? = nil
        for s in samples {
            if offMax == nil || s.offMs > (offMax?.offMs ?? 0) { offMax = s }
            if onMax == nil || s.onMs > (onMax?.onMs ?? 0) { onMax = s }
        }
        let identical: Int = samples.filter { (s: Sample) -> Bool in s.identical }.count
        var line: String = "[speed] \(title): off mean \(f(offMean)) ms max \(f(offMax?.offMs ?? 0)) ms"
        line += " (\(offMax?.label ?? "none")), on mean \(f(onMean)) ms max \(f(onMax?.onMs ?? 0)) ms"
        line += " (\(onMax?.label ?? "none")), identical \(identical)/\(samples.count)"
        print(line)
        fflush(stdout)
        XCTAssertEqual(identical, samples.count, "\(title): traces changed by the memo")
    }

    /// nil if both traces exist and are equal; otherwise the first difference found.
    private static func difference(_ a: SolveTrace?, _ b: SolveTrace?) -> String? {
        guard let x = a, let y = b else {
            return "nil trace (off \(a == nil), on \(b == nil))"
        }
        if x == y { return nil }
        let n: Int = min(x.steps.count, y.steps.count)
        for k in 0..<n where x.steps[k] != y.steps[k] {
            return "step \(k) differs (\(x.steps[k].technique.rawValue) vs \(y.steps[k].technique.rawValue))"
        }
        if x.steps.count != y.steps.count { return "step count \(x.steps.count) vs \(y.steps.count)" }
        if x.outcome != y.outcome { return "outcome \(x.outcome) vs \(y.outcome)" }
        if x.gradedLevel != y.gradedLevel { return "graded level \(x.gradedLevel) vs \(y.gradedLevel)" }
        if x.gradedSolved != y.gradedSolved { return "graded solved \(x.gradedSolved) vs \(y.gradedSolved)" }
        if x.passCounts != y.passCounts { return "pass counts \(x.passCounts) vs \(y.passCounts)" }
        if x.gradedStepCount != y.gradedStepCount {
            return "graded step count \(x.gradedStepCount) vs \(y.gradedStepCount)"
        }
        if x.start != y.start { return "start board" }
        if x.end != y.end { return "end board" }
        if x.cages != y.cages { return "cages" }
        return "traces differ"
    }
}
