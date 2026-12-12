import Foundation
import XCTest
import SudokuCore

/// Explain-only tiers 2 (`trial`, 试数) and 3 (`reveal`, 直接给出) (teach E2, PLAN-teach §3.3, D5).
///
/// Counts asserted below come from the E2 Python port (orch scratch/e2/port2.py, run.py, empty.py); soundness is
/// checked independently: with the solution, with `StepChecker`, and by solving the board before each trial with the
/// assumption placed (no solution may exist).
final class ExplainFallbackTests: XCTestCase {

    private typealias F = ExplainFixtures

    func testInkalaReachesSolution() {
        let p: Puzzle = F.inkala
        guard let t = F.inkalaTrace else {
            XCTFail("inkala trace is nil")
            return
        }
        XCTAssertEqual(t.outcome, .solved)
        XCTAssertEqual(t.end.values, p.solution)
        XCTAssertEqual(t.start.values, p.givens)
        let g: Grade = ClassicGrader.grade(p.givens)
        XCTAssertEqual(t.gradedLevel, g.level)
        XCTAssertEqual(t.gradedLevel, ClassicTechnique.beyond)
        XCTAssertFalse(t.gradedSolved)
        XCTAssertEqual(t.passCounts, g.techniqueCounts)
        XCTAssertEqual(t.gradedStepCount, 0)
        XCTAssertEqual(F.placementCount(t), 60)
        XCTAssertEqual(StepChecker.problems(t, solution: p.solution), [])
        // Port: 100 steps, 32 trials, 2 reveals.
        XCTAssertEqual(t.steps.count, 100)
        XCTAssertEqual(t.counts[.trial], 32)
        XCTAssertEqual(t.counts[.reveal], 2)
        XCTAssertEqual(t.steps.first?.technique, .trial)
        print("[explain] classic inkala: \(t.steps.count) steps, trial \(t.counts[.trial] ?? 0), reveal \(t.counts[.reveal] ?? 0)")
        // Cancellation is also checked inside tier 2 (once per assumption): tier 1 is stuck at once here, so a
        // cancel on the 50th call can only come from the trial scan.
        var calls: Int = 0
        let later: () -> Bool = { () -> Bool in
            calls += 1
            return calls >= 50
        }
        XCTAssertNil(Explainer.trace(puzzle: p, isCancelled: later))
        XCTAssertEqual(calls, 50)
    }

    func testTrialEliminationIsSound() {
        var cases: [(String, Puzzle, SolveTrace?)] = [("inkala", F.inkala, F.inkalaTrace)]
        cases.append(("killerTrial", F.killerTrial, Explainer.trace(puzzle: F.killerTrial)))
        for (name, p, traced) in cases {
            guard let t = traced else {
                XCTFail("\(name): nil trace")
                continue
            }
            XCTAssertEqual(StepChecker.problems(t, solution: p.solution), [], name)
            var trials: Int = 0
            for (k, s) in t.steps.enumerated() where s.technique == .trial {
                trials += 1
                guard let facts = s.trial else {
                    XCTFail("\(name) step \(k): no trial facts")
                    continue
                }
                let a: CellDigit = facts.assumption
                XCTAssertEqual(s.eliminations, [a], "\(name) step \(k)")
                XCTAssertTrue(s.placements.isEmpty)
                XCTAssertNotEqual(p.solution[a.cell], a.digit, "\(name) step \(k): refutes the solution digit")
                XCTAssertTrue((facts.deadCell == nil) != (facts.deadHouse == nil), "\(name) step \(k)")
                XCTAssertGreaterThanOrEqual(facts.chain, 0)
                XCTAssertGreaterThanOrEqual(k, t.gradedStepCount, "\(name): trial before the frozen grade")
                // Independent: the board before the step plus the assumption has no solution.
                var board: [UInt8] = t.board(before: k).values
                XCTAssertEqual(board[a.cell], 0)
                board[a.cell] = a.digit
                switch p.mode {
                case .classic:
                    XCTAssertEqual(ClassicSolver.solve(board, limit: 1).count, 0, "\(name) step \(k)")
                case .killer:
                    XCTAssertEqual(KillerSolver.solve(cages: p.cages, givens: board, limit: 1).count, 0,
                                   "\(name) step \(k)")
                case .minefield:
                    XCTFail("\(name): the sudoku explainer has no minefield fixtures")
                }
            }
            XCTAssertGreaterThan(trials, 0, name)
        }
        // killerTrial, exact facts (port): dead house, then two dead cells.
        guard let kt = Explainer.trace(puzzle: F.killerTrial) else { return }
        let trials: [SolveStep] = F.steps(kt, .trial)
        XCTAssertEqual(trials.count, 3)
        XCTAssertEqual(kt.firstIndex(of: .trial), 84)
        XCTAssertNil(kt.firstIndex(of: .reveal))
        let expected: [TrialFacts] = [
            TrialFacts(assumption: F.cd(0, 1), chain: 2, deadCell: nil, deadHouse: .row(1)),
            TrialFacts(assumption: F.cd(3, 2), chain: 10, deadCell: 40, deadHouse: nil),
            TrialFacts(assumption: F.cd(15, 7), chain: 1, deadCell: 9, deadHouse: nil),
        ]
        let facts: [TrialFacts] = trials.compactMap { (s: SolveStep) -> TrialFacts? in s.trial }
        XCTAssertEqual(facts, expected)
        if let s = trials.first {
            XCTAssertEqual(s.houses, [House.row(1)])
            XCTAssertEqual(s.cells, [0])
        }
    }

    func testRevealUsesSolutionDigit() {
        let multiPuzzle: Puzzle = SamplePuzzles.classic(puzzle: SamplePuzzles.multiPuzzle,
                                                        solution: SamplePuzzles.wikiSolution)
        guard let ink = F.inkalaTrace, let multi = Explainer.trace(puzzle: multiPuzzle) else {
            XCTFail("nil trace")
            return
        }
        for (name, t, p) in [("inkala", ink, F.inkala), ("multi", multi, multiPuzzle)] {
            let reveals: [Int] = t.steps.indices.filter { (k: Int) -> Bool in t.steps[k].technique == .reveal }
            XCTAssertFalse(reveals.isEmpty, name)
            for k in reveals {
                let s: SolveStep = t.steps[k]
                guard let q = s.placements.first, s.placements.count == 1 else {
                    XCTFail("\(name) step \(k): reveal without one placement")
                    continue
                }
                XCTAssertEqual(q.digit, p.solution[q.cell], "\(name) step \(k)")
                XCTAssertTrue(s.eliminations.isEmpty)
                XCTAssertNil(s.trial)
                let before: BoardSnapshot = t.board(before: k)
                var best: Int = -1
                var bestCount: Int = 10
                for i in 0..<81 where before.values[i] == 0 && before.candidates[i].nonzeroBitCount < bestCount {
                    best = i
                    bestCount = before.candidates[i].nonzeroBitCount
                }
                XCTAssertEqual(q.cell, best, "\(name) step \(k): fewest candidates, lowest index")
                XCTAssertGreaterThanOrEqual(k, t.gradedStepCount, "\(name) step \(k): reveal before the frozen grade")
            }
        }
        // Port: multi (two solutions) is stuck after 21 steps, finds no trial and needs 3 reveals.
        XCTAssertEqual(multi.gradedStepCount, 21)
        XCTAssertEqual(multi.counts[.reveal], 3)
        XCTAssertNil(multi.counts[.trial])
        XCTAssertEqual(multi.end.values, multiPuzzle.solution)
        // Without a solution there is nothing to reveal: the trace stops where tiers 1 and 2 are stuck.
        let unknown = Puzzle(mode: .classic, givens: multiPuzzle.givens, solution: [], cages: [])
        guard let stopped = Explainer.trace(puzzle: unknown) else {
            XCTFail("nil trace without solution")
            return
        }
        XCTAssertEqual(stopped.outcome, .unfinished)
        XCTAssertEqual(stopped.steps.count, 21)
        XCTAssertEqual(stopped.gradedStepCount, 21)
        XCTAssertNil(stopped.firstIndex(of: .reveal))
        XCTAssertEqual(StepChecker.problems(stopped, solution: nil), [])
    }

    func testFallbackTerminatesOnEmptyGrid() {
        let solution: [UInt8] = SamplePuzzles.grid(SamplePuzzles.s1)
        let p = Puzzle(mode: .classic, givens: [UInt8](repeating: 0, count: 81), solution: solution, cages: [])
        let t0: Date = Date()
        guard let t = Explainer.trace(puzzle: p) else {
            XCTFail("empty-grid trace is nil")
            return
        }
        let ms: Double = Date().timeIntervalSince(t0) * 1000
        XCTAssertEqual(t.outcome, .solved)
        XCTAssertEqual(t.end.values, solution)
        XCTAssertEqual(t.gradedStepCount, 0)
        XCTAssertEqual(t.gradedLevel, ClassicTechnique.beyond)
        XCTAssertEqual(t.passCounts, [Int](repeating: 0, count: 8))
        XCTAssertEqual(F.placementCount(t), 81)
        XCTAssertEqual(StepChecker.problems(t, solution: solution), [])
        // Port: 90 steps, 46 reveals, no trial (no single assumption fails on a nearly empty grid).
        XCTAssertEqual(t.steps.count, 90)
        XCTAssertEqual(t.counts[.reveal], 46)
        XCTAssertNil(t.counts[.trial])
        print("[perf] explain classic empty grid: \(t.steps.count) steps, reveal \(t.counts[.reveal] ?? 0), \(String(format: "%.1f", ms)) ms")
        fflush(stdout)
        // Killer counterpart: no givens and nine row cages of sum 45 (they add nothing to the classic rules), so tier 1
        // can do little; tiers 2-3 must still finish on the attached solution.
        var cages: [Cage] = []
        for r in 0..<9 {
            cages.append(Cage(cells: Array((r * 9)..<(r * 9 + 9)), sum: 45))
        }
        let k = Puzzle(mode: .killer, givens: [UInt8](repeating: 0, count: 81), solution: solution, cages: cages)
        guard let kt = Explainer.trace(puzzle: k) else {
            XCTFail("killer row-cage trace is nil")
            return
        }
        XCTAssertEqual(kt.outcome, .solved)
        XCTAssertEqual(kt.end.values, solution)
        XCTAssertEqual(StepChecker.problems(kt, solution: solution), [])
        XCTAssertEqual(kt.gradedLevel, KillerTechnique.beyond)
        print("[explain] killer row cages: \(kt.steps.count) steps, trial \(kt.counts[.trial] ?? 0), reveal \(kt.counts[.reveal] ?? 0)")
    }
}
