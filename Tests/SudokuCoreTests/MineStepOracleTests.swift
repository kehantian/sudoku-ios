import XCTest
import Foundation
import SudokuCore

/// Step-validity oracle over sampled traces (plan §7.1 `MineStepOracleTests`, slice M3): for every recorded step,
/// ① the premises recomputed from the board before the step equal the recorded ones, ② every conclusion with the
/// opposite value contradicts the premises (exhaustive search over the premises' undecided cells), ③ conclusions agree
/// with the answer, ④ the replay ends on the answer; plus per-technique structure and L5 arrangement counts. Trial
/// steps are checked against the whole puzzle. Runs by default with fixed seeds (smaller on iOS).
final class MineStepOracleTests: XCTestCase {

    func testOracleOnDugPuzzleTraces() {
        var totals: [MineTechnique: Int] = [:]
        var maxNodes = 0
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            guard let trace = MineExplainer.trace(board) else {
                XCTFail("\(tag): no trace")
                continue
            }
            XCTAssertEqual(trace.outcome, .solved, tag)
            XCTAssertTrue(trace.gradedSolved, tag)
            XCTAssertEqual(trace.gradedStepCount, trace.steps.count, "\(tag): no trial or reveal needed")
            let report = MineStepOracle.check(trace, board: board)
            XCTAssertEqual(report.failures, [], tag)
            XCTAssertEqual(report.steps, trace.steps.count, tag)
            for (t, c) in report.techniques { totals[t, default: 0] += c }
            maxNodes = max(maxNodes, report.maxNodes)
        }
        XCTAssertGreaterThan(totals[.cases] ?? 0, 0, "L5 steps are covered")
        XCTAssertGreaterThan(totals[.subset] ?? 0, 0, "L2 steps are covered")
        XCTAssertGreaterThan(totals[.overlap] ?? 0, 0, "L3 steps are covered")
        let summary = MineTechnique.allCases.map { "\($0.rawValue)=\(totals[$0] ?? 0)" }.joined(separator: " ")
        print("[minefield-exp] M3 oracle dug traces: \(summary) maxNodes=\(maxNodes)")
    }

    /// Random positions: open 35/50/65 %, right marks 0/10/25 %, and every 7th cell's mark flipped to a wrong one
    /// (the explainer must ignore wrong marks). Many of these are not unique or not gradable, so the traces also
    /// contain trial and reveal steps.
    func testOracleOnRandomPositions() {
        #if os(iOS)
        let perN = 3
        #else
        let perN = 8
        #endif
        var totals: [MineTechnique: Int] = [:]
        for n in 1...3 {
            for s in 0..<perN {
                let open = [35, 50, 65][s % 3]
                let known = [0, 10, 25][(s / 3) % 3]
                let inst = MineTestInstances.random(n: n, seed: UInt64(4000 + 10 * n + s), openPercent: open,
                                                    knownPercent: known)
                let board = MinefieldBoard(n: n, mines: inst.mines, open: inst.spec.open)
                var values: [UInt8] = inst.known.map { $0.rawValue }
                var flipped: [Int] = []
                for i in stride(from: 0, to: 81, by: 7) {
                    if values[i] == 1 {
                        values[i] = 2
                        flipped.append(i)
                    } else if values[i] == 2 {
                        values[i] = 1
                        flipped.append(i)
                    }
                }
                let tag = "n=\(n) s=\(s)"
                let expectedCheck: BoardCheck = flipped.isEmpty ? BoardCheck.ok : BoardCheck.wrong(cells: flipped)
                XCTAssertEqual(MineExplainer.check(values, board: board), expectedCheck, tag)
                guard let trace = MineExplainer.trace(board, from: values) else {
                    XCTFail("\(tag): no trace")
                    continue
                }
                XCTAssertEqual(trace.outcome, .solved, tag)
                for i in flipped { XCTAssertEqual(trace.start[i], .unknown, "\(tag): wrong mark \(i) ignored") }
                let report = MineStepOracle.check(trace, board: board)
                XCTAssertEqual(report.failures, [], tag)
                for (t, c) in report.techniques { totals[t, default: 0] += c }
                // Frozen grade = grader on the start marks.
                let grade = MineGrader.grade(board.spec, known: trace.start)
                XCTAssertEqual(trace.gradedLevel, grade.level, tag)
                XCTAssertEqual(trace.gradedSolved, grade.solved, tag)
                XCTAssertEqual(trace.passCounts, grade.techniqueCounts, tag)
                if grade.solved {
                    XCTAssertEqual(trace.gradedStepCount, trace.steps.count, tag)
                } else {
                    let next = trace.steps[trace.gradedStepCount].technique
                    XCTAssertTrue(next == .trial || next == .reveal, tag)
                    // Not gradable here; the explain-only tiers still finish it.
                }
            }
        }
        #if !os(iOS)
        XCTAssertGreaterThan(totals[.reveal] ?? 0, 0, "reveal steps are covered")
        XCTAssertGreaterThan(totals[.trial] ?? 0, 0, "trial steps are covered")
        #endif
        let summary = MineTechnique.allCases.map { "\($0.rawValue)=\(totals[$0] ?? 0)" }.joined(separator: " ")
        print("[minefield-exp] M3 oracle random positions: \(summary)")
    }

    /// The oracle itself must reject wrong steps.
    func testOracleRejectsBrokenSteps() {
        guard let first = MineGraderTests.dugBoards.first, let trace = MineExplainer.trace(first.board) else {
            XCTFail("no trace")
            return
        }
        let board = first.board
        guard let index = trace.steps.firstIndex(where: { $0.technique == .subset }) else {
            XCTFail("no L2 step")
            return
        }
        let step = trace.steps[index]
        func tampered(_ replacement: MineStep) -> MineTrace {
            var steps = trace.steps
            steps[index] = replacement
            return MineTrace(start: trace.start, steps: steps, outcome: trace.outcome, gradedLevel: trace.gradedLevel,
                             gradedSolved: trace.gradedSolved, passCounts: trace.passCounts,
                             gradedStepCount: trace.gradedStepCount)
        }
        // Premises that do not imply the conclusion (only the outer one).
        let weak = MineStep(technique: step.technique, variant: step.variant, premises: [step.premises[1]],
                            firstGroup: 1, mines: step.mines, safes: step.safes, region: step.region,
                            regionMines: step.regionMines, regionMaxMines: step.regionMaxMines)
        XCTAssertFalse(MineStepOracle.check(tampered(weak), board: board).failures.isEmpty)
        // A premise whose numbers do not match the board.
        let p = step.premises[0]
        let skewed = MinePremise(ref: p.ref, total: p.total, knownMines: p.knownMines + 1, unknown: p.unknown)
        let lying = MineStep(technique: step.technique, variant: step.variant, premises: [skewed, step.premises[1]],
                             firstGroup: 1, mines: step.mines, safes: step.safes, region: step.region,
                             regionMines: step.regionMines, regionMaxMines: step.regionMaxMines)
        XCTAssertFalse(MineStepOracle.check(tampered(lying), board: board).failures.isEmpty)
        // Swapped conclusion values.
        let swapped = MineStep(technique: step.technique, variant: step.variant, premises: step.premises,
                               firstGroup: 1, mines: step.safes, safes: step.mines, region: step.region,
                               regionMines: step.regionMines, regionMaxMines: step.regionMaxMines)
        XCTAssertFalse(MineStepOracle.check(tampered(swapped), board: board).failures.isEmpty)
    }
}
