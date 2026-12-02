import Foundation
import XCTest
import SudokuCore

/// Killer tier-1 explanations (teach E2, PLAN-teach §2.5, §3.2, §6.1).
///
/// Exact values below come from a line-by-line Python port of the engine and the E2 hooks (orch scratch/e2/port2.py,
/// dump.py). If the port mis-mirrors Swift, these asserts fail first while `StepChecker` still decides soundness.
/// `SamplePuzzles.killerFixture` has one-unit innies and outies but no multi-row 45; `ExplainFixtures.killer45`
/// covers that shape.
final class ExplainKillerTests: XCTestCase {

    private typealias F = ExplainFixtures

    private func trace(_ puzzle: Puzzle, _ name: String, file: StaticString = #filePath,
                       line: UInt = #line) -> SolveTrace? {
        let t: SolveTrace? = Explainer.trace(puzzle: puzzle)
        if t == nil { XCTFail("\(name): trace is nil without cancellation", file: file, line: line) }
        return t
    }

    private func variants(_ t: SolveTrace, _ technique: Technique, _ variant: StepVariant) -> [SolveStep] {
        return t.steps.filter { (s: SolveStep) -> Bool in s.technique == technique && s.variant == variant }
    }

    /// Number of steps per technique, as "<technique>=<n>" in `Technique.allCases` order (absent ones skipped).
    private func countLine(_ t: SolveTrace) -> String {
        let c: [Technique: Int] = t.counts
        let parts: [String] = Technique.allCases.compactMap { (k: Technique) -> String? in
            guard let n = c[k] else { return nil }
            return "\(k.rawValue)=\(n)"
        }
        return parts.joined(separator: " ")
    }

    // MARK: - Tests

    func testKillerFixtureTraceSolves() {
        let cases: [(String, Puzzle)] = [("fixture", SamplePuzzles.killerFixture), ("killer45", F.killer45),
                                         ("killerTrial", F.killerTrial)]
        for (name, p) in cases {
            guard let t = trace(p, name) else { continue }
            XCTAssertEqual(t.outcome, .solved, name)
            XCTAssertEqual(t.start.values, p.givens, name)
            XCTAssertEqual(t.end.values, p.solution, name)
            XCTAssertEqual(t.board(before: t.steps.count), t.end, name)
            XCTAssertEqual(F.placementCount(t), 81, name)
            XCTAssertEqual(t.cages, p.cages, name)
            XCTAssertEqual(StepChecker.problems(t, solution: p.solution), [], name)
            let mine: [BoardSnapshot] = StepChecker.replay(t)
            for i in stride(from: 0, through: t.steps.count, by: 7) where i < mine.count {
                XCTAssertEqual(t.board(before: i), mine[i], "\(name) board before \(i)")
            }
            print("[explain] killer \(name): \(t.steps.count) steps (graded \(t.gradedStepCount)), level \(t.gradedLevel), passes \(t.passCounts), \(countLine(t))")
        }
        // Shapes of the shipped fixture (port).
        guard let fx = trace(SamplePuzzles.killerFixture, "fixture") else { return }
        XCTAssertEqual(fx.steps.count, 158)
        XCTAssertEqual(fx.gradedStepCount, 158)
        XCTAssertTrue(fx.gradedSolved)
        XCTAssertEqual(fx.gradedLevel, 3)
        let expected: [Technique: Int] = [.cageCombination: 64, .nakedSingle: 58, .hiddenSingle: 18, .ruleOf45: 5,
                                          .cageEnumeration: 13]
        XCTAssertEqual(fx.counts, expected)
        XCTAssertEqual(variants(fx, .ruleOf45, .innie).count, 2)
        XCTAssertEqual(variants(fx, .ruleOf45, .outie).count, 3)
        // From a player board: the first 20 placements of the explanation, one wrong digit; the trace starts there.
        let p: Puzzle = SamplePuzzles.killerFixture
        var values = [UInt8](repeating: 0, count: 81)
        var placed: Int = 0
        for s in fx.steps {
            guard let q = s.placements.first, placed < 20 else { continue }
            values[q.cell] = q.digit
            placed += 1
        }
        var expectedStart: [UInt8] = values
        guard let wrong = values.firstIndex(of: 0) else {
            XCTFail("no empty cell")
            return
        }
        values[wrong] = p.solution[wrong] % 9 + 1
        expectedStart[wrong] = 0
        guard let partial = Explainer.trace(puzzle: p, from: values) else {
            XCTFail("partial killer trace is nil")
            return
        }
        XCTAssertEqual(partial.start.values, expectedStart)
        XCTAssertEqual(partial.outcome, .solved)
        XCTAssertEqual(partial.end.values, p.solution)
        XCTAssertEqual(F.placementCount(partial), 61)
        XCTAssertEqual(StepChecker.problems(partial, solution: p.solution), [])
        let g: Grade = KillerGrader.grade(cages: p.cages, givens: expectedStart)
        XCTAssertEqual(partial.gradedLevel, g.level)
        XCTAssertEqual(partial.gradedSolved, g.solved)
        XCTAssertEqual(partial.passCounts, g.techniqueCounts)
    }

    func testKillerTraceEqualsGrade() {
        var cases: [(String, Puzzle, Grade?)] = [("fixture", SamplePuzzles.killerFixture, nil),
                                                 ("killer45", F.killer45, nil), ("killerTrial", F.killerTrial, nil)]
        XCTAssertEqual(LevelCorpus.missing, [])
        for preset in LevelCorpus.presets {
            for level in 1...5 {
                guard let e = LevelCorpus.entry(mode: .killer, preset: preset, level: level) else {
                    XCTFail("killer/\(preset.rawValue)/\(level) missing")
                    continue
                }
                cases.append(("killer/\(preset.rawValue)/\(level)", e.puzzle, e.grade))
            }
        }
        for (name, p, stored) in cases {
            let before: Grade = KillerGrader.grade(cages: p.cages, givens: p.givens)
            let restricted: Grade = KillerGrader.grade(cages: p.cages, givens: p.givens, maxLevel: 3)
            guard let t = trace(p, name) else { continue }
            let after: Grade = KillerGrader.grade(cages: p.cages, givens: p.givens)
            XCTAssertEqual(before, after, name)
            XCTAssertEqual(restricted, KillerGrader.grade(cages: p.cages, givens: p.givens, maxLevel: 3), name)
            if let s = stored { XCTAssertEqual(s, before, "\(name): stored grade") }
            XCTAssertEqual(t.gradedLevel, before.level, name)
            XCTAssertEqual(t.gradedSolved, before.solved, name)
            XCTAssertEqual(t.passCounts, before.techniqueCounts, name)
            XCTAssertEqual(t.passCounts.count, 7, name)
            XCTAssertEqual(t.outcome, .solved, name)
            let graded: [SolveStep] = Array(t.steps.prefix(t.gradedStepCount))
            for s in graded {
                XCTAssertNotNil(s.technique.killerLevel, "\(name): \(s.technique) in a killer tier-1 prefix")
            }
            for level in 1...5 {
                let n: Int = graded.filter { (s: SolveStep) -> Bool in s.technique.killerLevel == level }.count
                XCTAssertGreaterThanOrEqual(n, t.passCounts[level], "\(name) level \(level): a pass records >= 1 step")
                XCTAssertEqual(n > 0, t.passCounts[level] > 0, "\(name) level \(level)")
            }
            XCTAssertEqual(StepChecker.problems(t, solution: p.solution), [], name)
        }
        // killerTrial: tier 1 stuck after 84 steps (port).
        guard let kt = trace(F.killerTrial, "killerTrial") else { return }
        XCTAssertEqual(kt.gradedStepCount, 84)
        XCTAssertEqual(kt.gradedLevel, KillerTechnique.beyond)
        XCTAssertEqual(kt.passCounts, [0, 22, 2, 8, 8, 0, 0])
        XCTAssertEqual(kt.steps.count, 168)
    }

    func testCageCombinationCarriesCombos() {
        let p: Puzzle = SamplePuzzles.killerFixture
        guard let t = trace(p, "fixture") else { return }
        guard let first = t.steps.first else {
            XCTFail("no steps")
            return
        }
        // Cage 0 = cells 0, 9, sum 11: {5,6} {4,7} {3,8} {2,9}; 1 goes.
        XCTAssertEqual(first.technique, .cageCombination)
        XCTAssertEqual(first.variant, .plain)
        XCTAssertEqual(first.cages, [0])
        XCTAssertEqual(first.cells, [0, 9])
        XCTAssertEqual(first.eliminations, [F.cd(0, 1), F.cd(9, 1)])
        XCTAssertEqual(first.digits, 0x1FE)
        XCTAssertEqual(first.sum, SumFacts(target: 11, known: 0, emptyCells: 2, combos: [48, 72, 132, 258]))
        XCTAssertEqual(first.houses, [])
        XCTAssertTrue(first.placements.isEmpty)
        for q in [p, F.killer45] {
            guard let tq = trace(q, "combos") else { continue }
            let steps: [SolveStep] = F.steps(tq, .cageCombination)
            XCTAssertFalse(steps.isEmpty)
            for s in steps {
                guard let sum = s.sum, s.cages.count == 1 else {
                    XCTFail("cage combination without facts")
                    continue
                }
                let cage: Cage = q.cages[s.cages[0]]
                XCTAssertEqual(sum.known + sum.target, cage.sum)
                XCTAssertEqual(sum.emptyCells, s.cells.count)
                XCTAssertEqual(s.cells, s.cells.sorted())
                for c in s.cells { XCTAssertTrue(cage.cells.contains(c)) }
                XCTAssertFalse(sum.combos.isEmpty)
                XCTAssertEqual(sum.combos, sum.combos.sorted())
                let table: [UInt16] = CageCombinations.masks(count: sum.emptyCells, sum: sum.target)
                var union: UInt16 = 0
                for m in sum.combos {
                    XCTAssertTrue(table.contains(m))
                    union |= m
                }
                XCTAssertEqual(union, s.digits)
                for e in s.eliminations {
                    XCTAssertTrue(s.cells.contains(e.cell))
                    XCTAssertEqual(union & (UInt16(1) << UInt16(e.digit - 1)), 0)
                }
            }
        }
    }

    func testRuleOf45Arithmetic() {
        guard let fx = trace(SamplePuzzles.killerFixture, "fixture"), let k45 = trace(F.killer45, "killer45") else {
            return
        }
        // Fixture: first innie (step 30) and first outie (step 39).
        let innie: [SolveStep] = variants(fx, .ruleOf45, .innie)
        let outie: [SolveStep] = variants(fx, .ruleOf45, .outie)
        XCTAssertEqual(fx.firstIndex(of: .ruleOf45), 30)
        if let s = innie.first {
            XCTAssertEqual(s.placements, [F.cd(14, 8)])
            XCTAssertEqual(s.houses, [House.box(1)])
            XCTAssertEqual(s.cages, [3, 5, 12])
            XCTAssertEqual(s.sum, SumFacts(target: 45, known: 37, emptyCells: 1))
            XCTAssertEqual(s.cells, [14])
        } else {
            XCTFail("fixture has no innie")
        }
        if let s = outie.first {
            XCTAssertEqual(s.placements, [F.cd(33, 5)])
            XCTAssertEqual(s.houses, [House.box(2)])
            XCTAssertEqual(s.cages, [4, 6, 7, 8])
            XCTAssertEqual(s.sum, SumFacts(target: 58, known: 53, emptyCells: 1))
        } else {
            XCTFail("fixture has no outie")
        }
        // killer45: one-unit innie 23 and outie 24, two-row innie 32 and outie 33.
        XCTAssertEqual(k45.firstIndex(of: .ruleOf45), 23)
        XCTAssertEqual(k45.firstIndex(of: .ruleOf45Multi), 32)
        if k45.steps.count > 33 {
            let s23: SolveStep = k45.steps[23]
            XCTAssertEqual(s23.variant, .innie)
            XCTAssertEqual(s23.placements, [F.cd(27, 7)])
            XCTAssertEqual(s23.houses, [House.box(3)])
            XCTAssertEqual(s23.cages, [11, 14])
            XCTAssertEqual(s23.sum, SumFacts(target: 45, known: 38, emptyCells: 1))
            let s24: SolveStep = k45.steps[24]
            XCTAssertEqual(s24.variant, .outie)
            XCTAssertEqual(s24.placements, [F.cd(18, 9)])
            XCTAssertEqual(s24.cages, [7, 11, 14, 17])
            XCTAssertEqual(s24.sum, SumFacts(target: 58, known: 49, emptyCells: 1))
            let s32: SolveStep = k45.steps[32]
            XCTAssertEqual(s32.technique, .ruleOf45Multi)
            XCTAssertEqual(s32.variant, .innie)
            XCTAssertEqual(s32.placements, [F.cd(15, 4)])
            XCTAssertEqual(s32.houses, [House.row(0), House.row(1)])
            XCTAssertEqual(s32.cages, [0, 1, 2, 3, 4, 5])
            XCTAssertEqual(s32.sum, SumFacts(target: 90, known: 86, emptyCells: 1))
            let s33: SolveStep = k45.steps[33]
            XCTAssertEqual(s33.technique, .ruleOf45Multi)
            XCTAssertEqual(s33.variant, .outie)
            XCTAssertEqual(s33.placements, [F.cd(24, 6)])
            XCTAssertEqual(s33.houses, [House.row(0), House.row(1)])
            XCTAssertEqual(s33.cages, [0, 1, 2, 3, 4, 5, 6])
            XCTAssertEqual(s33.sum, SumFacts(target: 96, known: 90, emptyCells: 1))
        } else {
            XCTFail("killer45 trace too short")
        }
        // The checker itself rejects a wrong 45 sum and a missing combination.
        if k45.steps.count > 33, let sum = k45.steps[23].sum, let combo = k45.steps[0].sum {
            var bad: [SolveStep] = k45.steps
            let s: SolveStep = bad[23]
            bad[23] = SolveStep(technique: s.technique, variant: s.variant, placements: s.placements,
                                eliminations: s.eliminations, cells: s.cells, digits: s.digits, houses: s.houses,
                                cages: s.cages, sum: SumFacts(target: sum.target, known: sum.known + 1, emptyCells: 1))
            let c: SolveStep = bad[0]
            var corrupted: [SolveStep] = k45.steps
            corrupted[0] = SolveStep(technique: c.technique, variant: c.variant, placements: c.placements,
                                     eliminations: c.eliminations, cells: c.cells, digits: c.digits, houses: c.houses,
                                     cages: c.cages,
                                     sum: SumFacts(target: combo.target, known: combo.known, emptyCells: combo.emptyCells,
                                                   combos: Array(combo.combos.dropLast())))
            for steps in [bad, corrupted] {
                let t = SolveTrace(start: k45.start, steps: steps, outcome: k45.outcome, gradedLevel: k45.gradedLevel,
                                   gradedSolved: k45.gradedSolved, passCounts: k45.passCounts,
                                   gradedStepCount: k45.gradedStepCount, end: k45.end, cages: k45.cages)
                XCTAssertFalse(StepChecker.problems(t, solution: F.killer45.solution).isEmpty)
            }
        }
        // Generic arithmetic on every 45 step of both traces.
        for (t, p) in [(fx, SamplePuzzles.killerFixture), (k45, F.killer45)] {
            for s in t.steps where s.technique == .ruleOf45 || s.technique == .ruleOf45Multi {
                guard let sum = s.sum, let q = s.placements.first else {
                    XCTFail("45 step without facts")
                    continue
                }
                XCTAssertEqual(Int(q.digit), sum.target - sum.known)
                XCTAssertEqual(q.digit, p.solution[q.cell])
                XCTAssertEqual(s.technique == .ruleOf45, s.houses.count == 1)
                var cageSum: Int = 0
                for k in s.cages { cageSum += p.cages[k].sum }
                switch s.variant {
                case .innie:
                    XCTAssertEqual(sum.target, 45 * s.houses.count)
                    XCTAssertLessThanOrEqual(cageSum, sum.known)
                case .outie:
                    XCTAssertEqual(sum.target, cageSum)
                    XCTAssertGreaterThanOrEqual(sum.known, 45 * s.houses.count)
                case .plain, .naked, .hidden, .pointing, .claiming:
                    XCTFail("45 variant \(s.variant)")
                }
            }
        }
    }

    func testCageEnumerationShape() {
        let p: Puzzle = SamplePuzzles.killerFixture
        guard let t = trace(p, "fixture") else { return }
        XCTAssertEqual(t.firstIndex(of: .cageEnumeration), 52)
        guard let first = F.steps(t, .cageEnumeration).first else {
            XCTFail("fixture has no cage enumeration")
            return
        }
        XCTAssertEqual(first.variant, .plain)
        XCTAssertEqual(first.cages, [6])
        XCTAssertEqual(first.cells, [15, 24])
        XCTAssertEqual(first.eliminations, [F.cd(24, 7), F.cd(24, 9)])
        XCTAssertEqual(first.digits, 330)
        XCTAssertEqual(first.sum, SumFacts(target: 11, known: 13, emptyCells: 2))
        XCTAssertTrue(first.placements.isEmpty)
        XCTAssertTrue(first.houses.isEmpty)
        for s in F.steps(t, .cageEnumeration) {
            guard let sum = s.sum, s.cages.count == 1 else {
                XCTFail("enumeration without facts")
                continue
            }
            let cage: Cage = p.cages[s.cages[0]]
            XCTAssertTrue(s.cells.count >= 2 && s.cells.count <= 6)
            XCTAssertEqual(sum.emptyCells, s.cells.count)
            XCTAssertEqual(sum.known + sum.target, cage.sum)
            XCTAssertTrue(sum.combos.isEmpty)
            XCTAssertFalse(s.eliminations.isEmpty)
            for e in s.eliminations {
                XCTAssertTrue(s.cells.contains(e.cell))
                XCTAssertNotEqual(p.solution[e.cell], e.digit)
            }
        }
    }
}
