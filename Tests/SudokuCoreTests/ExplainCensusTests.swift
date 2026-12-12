import Foundation
import XCTest
import SudokuCore

/// Explain census (teach E1: classic shipped levels; teach E2: tiers 2-3, killer shipped levels, infinite and custom
/// samples; PLAN-teach §3.3, §6.1).
///
/// Uses the shared `LevelCorpus` (no shipped level is generated again): 2 x 4 x 300 = 2400 levels on the Core job,
/// SwiftPM and Linux, 2 x 4 x 5 = 40 on iOS. Infinite and custom puzzles are generated here, on the Core job only.
/// Every puzzle is asserted: the trace ends `.solved` on `puzzle.solution`; every placement is the solution digit and
/// no elimination removes one; every step passes `StepChecker` (graded steps are re-derived, trial / reveal checked
/// for shape); the tier-1 level, solved flag and pass counts equal the generator's stored grade.
///
/// Printed lines (stable; read from the Core log):
///   [census] <mode> <preset>: levels N, tier1-solved S, stuck K (P%), steps mean M max X, placements mean Q,
///            steps/placement mean A max B, trial mean T max U any V%, reveal mean R max W any Z%,
///            time mean X ms max Y ms
///   [census] <mode> <preset> techniques: <technique>=<steps> ...       (the mode's techniques, then trial, reveal)
///   [census] <mode> <preset> variants: <technique>/<variant>=<steps> ... (only the ones that occur)
///   [gate] <mode> expert reveal-share=P% trial-mean=T trigger=yes|no    (§3.3: > 5 % reveal or > 5 trials)
///   [census] killer first <technique>: killer/<preset>/<level>           (first shipped level using it, §4.5)
///   [perf] explain <mode> shipped: N traces, mean X ms, max Y ms
///   [census] infinite|custom ... (same shape, <mode> <difficulty key>)
///   [perf] explain classic fixtures / inkala / killer fixtures          (testExplainPerf)
final class ExplainCensusTests: XCTestCase {

    private static let classicTechniques: [Technique] = [
        .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing, .trial, .reveal,
    ]
    private static let killerTechniques: [Technique] = [
        .cageCombination, .nakedSingle, .hiddenSingle, .ruleOf45, .cageEnumeration, .lockedCandidates, .pair,
        .ruleOf45Multi, .triple, .trial, .reveal,
    ]

    /// Wall-clock budget of `testCensusInfiniteAndCustom` (Core job timeout 20 min; shipped levels are never thinned).
    private static let sampleBudgetSeconds: Double = 300

    private struct Tally {
        var levels: Int = 0
        var stuck: Int = 0
        var steps: Int = 0
        var maxSteps: Int = 0
        var placements: Int = 0
        var perPlacement: Double = 0
        var maxPerPlacement: Double = 0
        var trials: Int = 0
        var maxTrials: Int = 0
        var withTrial: Int = 0
        var reveals: Int = 0
        var maxReveals: Int = 0
        var withReveal: Int = 0
        var ms: Double = 0
        var maxMs: Double = 0
        var techniques: [Technique: Int] = [:]
        var variants: [String: Int] = [:]

        mutating func add(_ t: SolveTrace, ms time: Double) {
            levels += 1
            if !t.gradedSolved { stuck += 1 }
            steps += t.steps.count
            maxSteps = max(maxSteps, t.steps.count)
            var placed: Int = 0
            var trial: Int = 0
            var reveal: Int = 0
            for s in t.steps {
                if !s.placements.isEmpty { placed += 1 }
                if s.technique == .trial { trial += 1 }
                if s.technique == .reveal { reveal += 1 }
                techniques[s.technique, default: 0] += 1
                variants[s.technique.rawValue + "/" + s.variant.rawValue, default: 0] += 1
            }
            placements += placed
            let ratio: Double = Double(t.steps.count) / Double(max(placed, 1))
            perPlacement += ratio
            maxPerPlacement = max(maxPerPlacement, ratio)
            trials += trial
            maxTrials = max(maxTrials, trial)
            if trial > 0 { withTrial += 1 }
            reveals += reveal
            maxReveals = max(maxReveals, reveal)
            if reveal > 0 { withReveal += 1 }
            ms += time
            maxMs = max(maxMs, time)
        }

        var revealShare: Double { return Double(withReveal) * 100 / Double(max(levels, 1)) }
        var trialMean: Double { return Double(trials) / Double(max(levels, 1)) }
    }

    private static func fmt(_ x: Double) -> String {
        return String(format: "%.2f", x)
    }

    // MARK: - Shipped levels

    /// Classic half (name kept from teach E1): 4 x 300 shipped classic levels (iOS 4 x 5), now with tiers 2-3.
    func testCensusClassicShippedLevels() {
        censusShipped(mode: .classic)
    }

    /// Killer half of the shipped levels (teach E2): 4 x 300 (iOS 4 x 5). The classic half is
    /// `testCensusClassicShippedLevels`; together they cover all 2400 shipped levels.
    func testCensusShippedLevels() {
        censusShipped(mode: .killer)
    }

    private func censusShipped(mode: GameMode) {
        XCTAssertEqual(LevelCorpus.missing, [], "LevelCorpus has missing levels")
        var times: [Double] = []
        var failures: Int = 0
        var firstUse: [Technique: String] = [:]
        for preset in LevelCorpus.presets {
            guard let list = LevelCorpus.list(mode: mode, preset: preset) else {
                XCTFail("no \(mode.rawValue)/\(preset.rawValue) list")
                continue
            }
            XCTAssertEqual(list.entries.count, LevelCorpus.levelsPerList, list.label)
            var tally = Tally()
            for entry in list.entries {
                let label: String = "\(list.label)/\(entry.level)"
                let t0: Date = Date()
                let traced: SolveTrace? = Explainer.trace(puzzle: entry.puzzle)
                let ms: Double = Date().timeIntervalSince(t0) * 1000
                times.append(ms)
                guard let t = traced else {
                    XCTFail("\(label): trace is nil")
                    failures += 1
                    continue
                }
                failures += checkTrace(t, puzzle: entry.puzzle, grade: entry.grade, label: label, reported: failures)
                tally.add(t, ms: ms)
                for technique in t.counts.keys where firstUse[technique] == nil {
                    firstUse[technique] = label
                }
            }
            printTally(tally, title: "\(mode.rawValue) \(preset.rawValue)", mode: mode)
            if preset == .expert {
                printGate(tally, mode: mode)
            }
        }
        if mode == .killer {
            for technique in [Technique.ruleOf45, .ruleOf45Multi, .cageEnumeration, .trial, .reveal] {
                print("[census] killer first \(technique.rawValue): \(firstUse[technique] ?? "none")")
            }
        }
        XCTAssertEqual(failures, 0, "\(mode.rawValue) census: levels with problems")
        let mean: Double = times.isEmpty ? 0 : times.reduce(0, +) / Double(times.count)
        let maxMs: Double = times.max() ?? 0
        print("[perf] explain \(mode.rawValue) shipped: \(times.count) traces, mean \(ExplainCensusTests.fmt(mean)) ms, max \(ExplainCensusTests.fmt(maxMs)) ms")
        fflush(stdout)
    }

    // MARK: - Infinite and custom samples

    /// 20 infinite puzzles per preset and mode, classic custom (22 clues, 不限) x 10, killer custom max cage 5 x 10 and
    /// max cage 2 x 5 (custom through their infinite streams, as the app plays them). Core job only: the simulator
    /// would have to generate them in a debug build. Stops sampling (and says so) past `sampleBudgetSeconds`.
    func testCensusInfiniteAndCustom() {
        #if os(iOS)
        print("[census] infinite and custom: skipped on iOS (Core job only)")
        #else
        let start: Date = Date()
        var failures: Int = 0
        var groups: [(String, [GenerationRequest])] = []
        for mode in LevelCorpus.modes {
            for preset in LevelCorpus.presets {
                let requests: [GenerationRequest] = (1...20).map { (n: Int) -> GenerationRequest in
                    GenerationRequest(mode: mode, difficulty: .preset(preset), source: .infinite(n))
                }
                groups.append(("infinite \(mode.rawValue) \(preset.rawValue)", requests))
            }
        }
        let classicCustom: Difficulty = .customClassic(ClassicCustom(clues: 22, maxTechnique: 7))
        let killer5: Difficulty = .customKiller(KillerCustom(maxCageSize: 5, givens: 0))
        let killer2: Difficulty = .customKiller(KillerCustom(maxCageSize: 2, givens: 0))
        let customs: [(GameMode, Difficulty, Int)] = [(.classic, classicCustom, 10), (.killer, killer5, 10),
                                                      (.killer, killer2, 5)]
        for (mode, difficulty, count) in customs {
            let requests: [GenerationRequest] = (1...count).map { (n: Int) -> GenerationRequest in
                GenerationRequest(mode: mode, difficulty: difficulty, source: .infinite(n))
            }
            groups.append(("custom \(mode.rawValue) \(difficulty.key)", requests))
        }
        var skipped: Int = 0
        for (title, requests) in groups {
            var tally = Tally()
            for request in requests {
                if Date().timeIntervalSince(start) > ExplainCensusTests.sampleBudgetSeconds {
                    skipped += 1
                    continue
                }
                let label: String = "\(title) #\(ExplainCensusTests.sourceIndex(request.source))"
                guard let gp = PuzzleGenerator.generate(request) else {
                    XCTFail("\(label): not generated")
                    failures += 1
                    continue
                }
                let t0: Date = Date()
                let traced: SolveTrace? = Explainer.trace(puzzle: gp.puzzle)
                let ms: Double = Date().timeIntervalSince(t0) * 1000
                guard let t = traced else {
                    XCTFail("\(label): trace is nil")
                    failures += 1
                    continue
                }
                failures += checkTrace(t, puzzle: gp.puzzle, grade: gp.grade, label: label, reported: failures)
                tally.add(t, ms: ms)
            }
            if tally.levels > 0 {
                printTally(tally, title: title, mode: requests[0].mode)
            }
        }
        let seconds: Double = Date().timeIntervalSince(start)
        print("[census] infinite and custom: \(ExplainCensusTests.fmt(seconds)) s, skipped by budget \(skipped)")
        fflush(stdout)
        XCTAssertEqual(failures, 0, "infinite / custom census: puzzles with problems")
        #endif
    }

    private static func sourceIndex(_ source: SeedSource) -> String {
        switch source {
        case .level(let n): return String(n)
        case .infinite(let n): return String(n)
        case .random(let seed): return String(seed, radix: 16)
        }
    }

    // MARK: - Checks and printing

    /// Returns 1 if the puzzle has a problem (the first 10 are reported in detail), else 0.
    private func checkTrace(_ t: SolveTrace, puzzle: Puzzle, grade: Grade, label: String, reported: Int) -> Int {
        var problems: [String] = []
        if t.gradedLevel != grade.level { problems.append("level \(t.gradedLevel) != grade \(grade.level)") }
        if t.gradedSolved != grade.solved { problems.append("solved \(t.gradedSolved) != grade \(grade.solved)") }
        if t.passCounts != grade.techniqueCounts {
            problems.append("passes \(t.passCounts) != grade \(grade.techniqueCounts)")
        }
        if t.outcome != .solved { problems.append("outcome \(t.outcome)") }
        if t.end.values != puzzle.solution { problems.append("does not end on the solution") }
        if t.start.values != puzzle.givens { problems.append("start is not the givens") }
        if t.cages != puzzle.cages { problems.append("cages differ from the puzzle's") }
        problems.append(contentsOf: StepChecker.problems(t, solution: puzzle.solution))
        if problems.isEmpty { return 0 }
        if reported < 10 {
            let shown: [String] = Array(problems.prefix(5))
            XCTFail("\(label): " + shown.joined(separator: "; "))
        }
        return 1
    }

    private func printTally(_ tally: Tally, title: String, mode: GameMode) {
        let f: (Double) -> String = ExplainCensusTests.fmt
        let n: Double = Double(max(tally.levels, 1))
        var line: String = "[census] \(title): levels \(tally.levels)"
        line += ", tier1-solved \(tally.levels - tally.stuck), stuck \(tally.stuck) (\(f(Double(tally.stuck) * 100 / n))%)"
        line += ", steps mean \(f(Double(tally.steps) / n)) max \(tally.maxSteps)"
        line += ", placements mean \(f(Double(tally.placements) / n))"
        line += ", steps/placement mean \(f(tally.perPlacement / n)) max \(f(tally.maxPerPlacement))"
        line += ", trial mean \(f(tally.trialMean)) max \(tally.maxTrials) any \(f(Double(tally.withTrial) * 100 / n))%"
        line += ", reveal mean \(f(Double(tally.reveals) / n)) max \(tally.maxReveals) any \(f(tally.revealShare))%"
        line += ", time mean \(f(tally.ms / n)) ms max \(f(tally.maxMs)) ms"
        print(line)
        let list: [Technique]
        switch mode {
        case .classic: list = ExplainCensusTests.classicTechniques
        case .killer: list = ExplainCensusTests.killerTechniques
        case .minefield: list = []  // The census covers the sudoku modes only (minefield has `MineTechnique`).
        }
        let techniques: [String] = list.map { (t: Technique) -> String in "\(t.rawValue)=\(tally.techniques[t] ?? 0)" }
        print("[census] \(title) techniques: " + techniques.joined(separator: " "))
        let variants: [String] = tally.variants.keys.sorted().map { (k: String) -> String in
            "\(k)=\(tally.variants[k] ?? 0)"
        }
        print("[census] \(title) variants: " + variants.joined(separator: " "))
        fflush(stdout)
    }

    /// PLAN-teach §3.3 decision gate: more than 5 % of expert puzzles need a reveal, or trials average more than 5.
    private func printGate(_ tally: Tally, mode: GameMode) {
        let trigger: Bool = tally.revealShare > 5 || tally.trialMean > 5
        print("[gate] \(mode.rawValue) expert reveal-share=\(ExplainCensusTests.fmt(tally.revealShare))% trial-mean=\(ExplainCensusTests.fmt(tally.trialMean)) trigger=\(trigger ? "yes" : "no") (levels \(tally.levels))")
        fflush(stdout)
    }

    // MARK: - Perf

    /// Trace times (PLAN-teach §3.6). Generous limits: the simulator runs a debug build. Classic tier-1 fixtures as in
    /// teach E1; inkala (tiers 2-3) and the killer fixtures are timed separately since E2.
    func testExplainPerf() {
        let fixtures: [Puzzle] = [
            SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g1Puzzle, solution: SamplePuzzles.s1),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g2Puzzle, solution: SamplePuzzles.s1),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g3Puzzle, solution: SamplePuzzles.s1),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g4Puzzle, solution: SamplePuzzles.g4Solution),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g5Puzzle, solution: SamplePuzzles.g5Solution),
            SamplePuzzles.classic(puzzle: SamplePuzzles.g6Puzzle, solution: SamplePuzzles.g6Solution),
        ]
        let classic: (mean: Double, max: Double) = timeTraces(fixtures, repeats: 5)
        print("[perf] explain classic fixtures: \(fixtures.count * 5) traces, mean \(ExplainCensusTests.fmt(classic.mean)) ms, max \(ExplainCensusTests.fmt(classic.max)) ms")
        XCTAssertLessThan(classic.mean, 100, "classic tier-1 trace mean (ms)")
        XCTAssertLessThan(classic.max, 1000, "classic tier-1 trace max (ms)")
        let inkala: (mean: Double, max: Double) = timeTraces([ExplainFixtures.inkala], repeats: 1)
        print("[perf] explain classic inkala (tiers 2-3): \(ExplainCensusTests.fmt(inkala.max)) ms")
        XCTAssertLessThan(inkala.max, 60_000, "inkala trace (ms)")
        let killers: [Puzzle] = [SamplePuzzles.killerFixture, ExplainFixtures.killer45, ExplainFixtures.killerTrial]
        let killer: (mean: Double, max: Double) = timeTraces(killers, repeats: 3)
        print("[perf] explain killer fixtures: \(killers.count * 3) traces, mean \(ExplainCensusTests.fmt(killer.mean)) ms, max \(ExplainCensusTests.fmt(killer.max)) ms")
        XCTAssertLessThan(killer.mean, 2000, "killer trace mean (ms)")
        XCTAssertLessThan(killer.max, 10_000, "killer trace max (ms)")
        fflush(stdout)
    }

    private func timeTraces(_ puzzles: [Puzzle], repeats: Int) -> (mean: Double, max: Double) {
        var times: [Double] = []
        for _ in 0..<repeats {
            for p in puzzles {
                let t0: Date = Date()
                let t: SolveTrace? = Explainer.trace(puzzle: p)
                times.append(Date().timeIntervalSince(t0) * 1000)
                XCTAssertNotNil(t)
            }
        }
        let mean: Double = times.reduce(0, +) / Double(max(times.count, 1))
        return (mean, times.max() ?? 0)
    }
}
