import Foundation
import XCTest
import SudokuCore

/// Explain census over shipped levels (teach E1: classic half; PLAN-teach §3.3, §6.1).
///
/// Uses the shared `LevelCorpus` (no level is generated again): 4 x 300 = 1200 classic levels on the Core job,
/// SwiftPM and Linux, 4 x 5 = 20 on iOS. E2 adds the killer half, infinite and custom puzzles as further tests.
///
/// Printed lines (stable; read from the Core log):
///   [census] classic <preset>: levels N, tier1-solved S, stuck K (P%), steps mean M max X, placements mean Q
///   [census] classic <preset> techniques: <technique>=<steps> ...      (all classic techniques, steps not passes)
///   [census] classic <preset> variants: <technique>/<variant>=<steps> ... (only the ones that occur)
///   [perf] explain classic shipped: N traces, mean X ms, max Y ms
///   [perf] explain classic fixtures: N traces, mean X ms, max Y ms      (testExplainPerf)
final class ExplainCensusTests: XCTestCase {

    private static let classicTechniques: [Technique] = [
        .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing,
    ]

    private struct PresetTally {
        var levels: Int = 0
        var stuck: Int = 0
        var steps: Int = 0
        var maxSteps: Int = 0
        var placements: Int = 0
        var techniques: [Technique: Int] = [:]
        var variants: [String: Int] = [:]
    }

    private static func fmt(_ x: Double) -> String {
        return String(format: "%.2f", x)
    }

    func testCensusClassicShippedLevels() {
        XCTAssertEqual(LevelCorpus.missing, [], "LevelCorpus has missing levels")
        var times: [Double] = []
        var failures: Int = 0
        for preset in LevelCorpus.presets {
            guard let list = LevelCorpus.list(mode: .classic, preset: preset) else {
                XCTFail("no classic/\(preset.rawValue) list")
                continue
            }
            XCTAssertEqual(list.entries.count, LevelCorpus.levelsPerList, list.label)
            var tally = PresetTally()
            for entry in list.entries {
                let label: String = "\(list.label)/\(entry.level)"
                let t0: Date = Date()
                let traced: SolveTrace? = Explainer.trace(puzzle: entry.puzzle)
                times.append(Date().timeIntervalSince(t0) * 1000)
                guard let t = traced else {
                    XCTFail("\(label): trace is nil")
                    failures += 1
                    continue
                }
                let bad: Int = checkEntry(t, entry: entry, label: label, reported: failures)
                failures += bad
                tallyTrace(t, into: &tally)
            }
            printTally(tally, preset: preset)
        }
        XCTAssertEqual(failures, 0, "classic census: levels with problems")
        let mean: Double = times.isEmpty ? 0 : times.reduce(0, +) / Double(times.count)
        let maxMs: Double = times.max() ?? 0
        print("[perf] explain classic shipped: \(times.count) traces, mean \(ExplainCensusTests.fmt(mean)) ms, max \(ExplainCensusTests.fmt(maxMs)) ms")
        fflush(stdout)
    }

    /// Returns 1 if the entry has a problem (the first 10 are reported in detail), else 0.
    private func checkEntry(_ t: SolveTrace, entry: LevelCorpus.Entry, label: String, reported: Int) -> Int {
        var problems: [String] = []
        if t.gradedLevel != entry.grade.level { problems.append("level \(t.gradedLevel) != grade \(entry.grade.level)") }
        if t.gradedSolved != entry.grade.solved { problems.append("solved \(t.gradedSolved) != grade \(entry.grade.solved)") }
        if t.passCounts != entry.grade.techniqueCounts {
            problems.append("passes \(t.passCounts) != grade \(entry.grade.techniqueCounts)")
        }
        if (t.outcome == .solved) != entry.grade.solved { problems.append("outcome \(t.outcome)") }
        if t.outcome == .invalid { problems.append("a shipped level is invalid") }
        if t.start.values != entry.puzzle.givens { problems.append("start is not the givens") }
        problems.append(contentsOf: StepChecker.problems(t, solution: entry.puzzle.solution))
        if problems.isEmpty { return 0 }
        if reported < 10 {
            let shown: [String] = Array(problems.prefix(5))
            XCTFail("\(label): " + shown.joined(separator: "; "))
        }
        return 1
    }

    private func tallyTrace(_ t: SolveTrace, into tally: inout PresetTally) {
        tally.levels += 1
        if t.outcome != .solved { tally.stuck += 1 }
        tally.steps += t.steps.count
        tally.maxSteps = max(tally.maxSteps, t.steps.count)
        for s in t.steps {
            if !s.placements.isEmpty { tally.placements += 1 }
            tally.techniques[s.technique, default: 0] += 1
            tally.variants[s.technique.rawValue + "/" + s.variant.rawValue, default: 0] += 1
        }
    }

    private func printTally(_ tally: PresetTally, preset: Preset) {
        let n: Double = Double(max(tally.levels, 1))
        let share: Double = Double(tally.stuck) * 100 / n
        var line: String = "[census] classic \(preset.rawValue): levels \(tally.levels)"
        line += ", tier1-solved \(tally.levels - tally.stuck), stuck \(tally.stuck) (\(ExplainCensusTests.fmt(share))%)"
        line += ", steps mean \(ExplainCensusTests.fmt(Double(tally.steps) / n)) max \(tally.maxSteps)"
        line += ", placements mean \(ExplainCensusTests.fmt(Double(tally.placements) / n))"
        print(line)
        let techniques: [String] = ExplainCensusTests.classicTechniques.map { (t: Technique) -> String in
            "\(t.rawValue)=\(tally.techniques[t] ?? 0)"
        }
        print("[census] classic \(preset.rawValue) techniques: " + techniques.joined(separator: " "))
        let variants: [String] = tally.variants.keys.sorted().map { (k: String) -> String in
            "\(k)=\(tally.variants[k] ?? 0)"
        }
        print("[census] classic \(preset.rawValue) variants: " + variants.joined(separator: " "))
        fflush(stdout)
    }

    /// Tier-1 trace time on the classic fixtures (PLAN-teach §3.6). Generous limits: the simulator runs a debug build.
    func testExplainPerf() {
        let fixtures: [Puzzle] = [
            SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g1Puzzle, solution: SamplePuzzles.s1),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g2Puzzle, solution: SamplePuzzles.s1),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g3Puzzle, solution: SamplePuzzles.s1),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g4Puzzle, solution: SamplePuzzles.g4Solution),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g5Puzzle, solution: SamplePuzzles.g5Solution),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g6Puzzle, solution: SamplePuzzles.g6Solution),
            SamplePuzzles.classic(puzzle: SamplePuzzles.inkalaPuzzle, solution: SamplePuzzles.inkalaSolution),
        ]
        var times: [Double] = []
        for _ in 0..<5 {
            for p in fixtures {
                let t0: Date = Date()
                let t: SolveTrace? = Explainer.trace(puzzle: p)
                times.append(Date().timeIntervalSince(t0) * 1000)
                XCTAssertNotNil(t)
            }
        }
        let mean: Double = times.reduce(0, +) / Double(max(times.count, 1))
        let maxMs: Double = times.max() ?? 0
        print("[perf] explain classic fixtures: \(times.count) traces, mean \(ExplainCensusTests.fmt(mean)) ms, max \(ExplainCensusTests.fmt(maxMs)) ms")
        fflush(stdout)
        XCTAssertLessThan(mean, 100, "classic tier-1 trace mean (ms)")
        XCTAssertLessThan(maxMs, 1000, "classic tier-1 trace max (ms)")
    }
}
