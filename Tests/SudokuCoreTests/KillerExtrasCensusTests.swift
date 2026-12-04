import Foundation
import XCTest
import SudokuCore

/// Teach E6 re-census: every shipped killer level (`LevelCorpus`: 4 x 300 on the Core job, 4 x 5 on iOS) explained
/// with `killerExtras` (as the app does) next to the pinned default trace. Asserted per level: the default trace is
/// unchanged when it uses no trial or reveal, and otherwise identical up to the first explain-only step; the frozen
/// tier-1 grade is the stored grade; the trace solves; every step passes `StepChecker` (the E6 steps are re-derived
/// independently) and keeps the solution digits.
/// Printed (orch scratch/e6/census.py made the same table from the Python port):
///   [e6] killer <preset>: levels N, with E6 L, E6 steps S (ruleOf45Pair/innie a, …/outie b, cageClash c, cageLock d),
///        trials before T after U, reveals before R after Q, max chain before X after Y
final class KillerExtrasCensusTests: XCTestCase {

    private struct Tally {
        var levels: Int = 0
        var withExtras: Int = 0
        var extras: [String: Int] = [:]
        var trialsBefore: Int = 0
        var trialsAfter: Int = 0
        var revealsBefore: Int = 0
        var revealsAfter: Int = 0
        var chainBefore: Int = 0
        var chainAfter: Int = 0
    }

    private static let extraTechniques: [Technique] = [.ruleOf45Pair, .cageClash, .cageLock]

    private static func maxChain(_ t: SolveTrace) -> Int {
        var best: Int = 0
        for s in t.steps {
            if let facts = s.trial {
                best = max(best, facts.chain)
            }
        }
        return best
    }

    func testCensusShippedKillerExtras() {
        XCTAssertEqual(LevelCorpus.missing, [], "LevelCorpus has missing levels")
        var failures: Int = 0
        for preset in LevelCorpus.presets {
            guard let list = LevelCorpus.list(mode: .killer, preset: preset) else {
                XCTFail("no killer/\(preset.rawValue) list")
                continue
            }
            var tally = Tally()
            for entry in list.entries {
                let label: String = "\(list.label)/\(entry.level)"
                let p: Puzzle = entry.puzzle
                guard let plain = Explainer.trace(puzzle: p), let extra = Explainer.trace(puzzle: p, killerExtras: true)
                else {
                    XCTFail("\(label): trace is nil")
                    failures += 1
                    continue
                }
                var problems: [String] = []
                let fallback: Bool = plain.firstIndex(of: .trial) != nil || plain.firstIndex(of: .reveal) != nil
                let firstExtra: Int? = extra.steps.firstIndex { (s: SolveStep) -> Bool in
                    KillerExtrasCensusTests.extraTechniques.contains(s.technique)
                }
                if !fallback && extra != plain { problems.append("trace changed without a fallback") }
                if let k = firstExtra {
                    if k < extra.gradedStepCount { problems.append("explain-only step \(k) before the freeze") }
                    if Array(extra.steps.prefix(k)) != Array(plain.steps.prefix(k)) {
                        problems.append("prefix before the first explain-only step differs")
                    }
                }
                if extra.gradedLevel != entry.grade.level || extra.gradedSolved != entry.grade.solved
                    || extra.passCounts != entry.grade.techniqueCounts || extra.gradedStepCount != plain.gradedStepCount {
                    problems.append("frozen grade differs")
                }
                if extra.outcome != .solved || extra.end.values != p.solution { problems.append("not solved") }
                problems.append(contentsOf: StepChecker.problems(extra, solution: p.solution))
                if !problems.isEmpty {
                    failures += 1
                    if failures <= 10 {
                        XCTFail("\(label): " + problems.prefix(5).joined(separator: "; "))
                    }
                }
                tally.levels += 1
                if firstExtra != nil { tally.withExtras += 1 }
                for s in extra.steps where KillerExtrasCensusTests.extraTechniques.contains(s.technique) {
                    tally.extras[s.technique.rawValue + "/" + s.variant.rawValue, default: 0] += 1
                }
                tally.trialsBefore += plain.counts[.trial] ?? 0
                tally.trialsAfter += extra.counts[.trial] ?? 0
                tally.revealsBefore += plain.counts[.reveal] ?? 0
                tally.revealsAfter += extra.counts[.reveal] ?? 0
                tally.chainBefore = max(tally.chainBefore, KillerExtrasCensusTests.maxChain(plain))
                tally.chainAfter = max(tally.chainAfter, KillerExtrasCensusTests.maxChain(extra))
            }
            let steps: Int = tally.extras.values.reduce(0, +)
            let parts: [String] = tally.extras.keys.sorted().map { (k: String) -> String in
                "\(k)=\(tally.extras[k] ?? 0)"
            }
            print("[e6] killer \(preset.rawValue): levels \(tally.levels), with E6 \(tally.withExtras), E6 steps \(steps) "
                  + "(\(parts.joined(separator: " "))), trials before \(tally.trialsBefore) after \(tally.trialsAfter), "
                  + "reveals before \(tally.revealsBefore) after \(tally.revealsAfter), "
                  + "max chain before \(tally.chainBefore) after \(tally.chainAfter)")
        }
        fflush(stdout)
        XCTAssertEqual(failures, 0, "killer extras census: levels with problems")
    }
}
