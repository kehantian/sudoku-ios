import XCTest
import Foundation
import SudokuCore

/// Minefield explanations, partial (plan §7.1 `MineExplainTests`, slice M3): traces, start boards, wrong marks,
/// the explain-only trial and reveal tiers, cancellation and sentence keys. `NextHint.makeMine` is M5 scope.
/// The trial and reveal positions were found and pinned with the Python port of the M3 grader.
final class MineExplainTests: XCTestCase {

    /// N=2, unique (dug to uniqueness with the counter), stuck for L1–L5: the first step is a trial. Assuming the
    /// top-left cell is a mine breaks box 6 (index 5) after 10 propagation steps.
    static let trialPosition = """
        .ss.*ss2M
        .*1.2s1Ms
        *..2Msss2
        ..1*...2M
        .....**21
        .**.2.sss
        .3..2*.*s
        *.2*.2..1
        1.*..1*.s
        """

    /// N=1, no open cell, rows 3…8 fully marked, rows 0…2 undecided: six layouts fit, so after the column
    /// saturations nothing can be deduced and the trace has to reveal.
    static let revealPosition = """
        ....*....
        .*.......
        .......*.
        ssMssssss
        ssssssMss
        sssMsssss
        Mssssssss
        sssssMsss
        ssssssssM
        """

    // MARK: - Traces of graded puzzles

    func testTraceMatchesGraderOnDugPuzzles() {
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            guard let trace = MineExplainer.trace(board) else {
                XCTFail("\(tag): no trace")
                continue
            }
            let grade = MineGrader.grade(board.spec)
            XCTAssertEqual(trace.gradedLevel, grade.level, tag)
            XCTAssertEqual(trace.gradedSolved, grade.solved, tag)
            XCTAssertEqual(trace.passCounts, grade.techniqueCounts, tag)
            XCTAssertEqual(trace.outcome, .solved, tag)
            XCTAssertEqual(trace.board(before: trace.steps.count), board.answer, tag)
            XCTAssertEqual(trace.board(before: 0), trace.start, tag)
            XCTAssertEqual(trace.board(before: -3), trace.start, "\(tag): index clamped")
            XCTAssertEqual(trace.board(before: trace.steps.count + 5), board.answer, "\(tag): index clamped")
            // Start: open cells safe, nothing else.
            for i in 0..<81 {
                XCTAssertEqual(trace.start[i], board.open.contains(i) ? .safe : .unknown, tag)
            }
            // Same input, same trace.
            XCTAssertEqual(MineExplainer.trace(board), trace, tag)
            // L1 passes record one step per saturated constraint; every graded step has a level.
            for step in trace.steps { XCTAssertNotNil(step.technique.level, tag) }
        }
    }

    func testPartialBoardsAndWrongMarks() {
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            var rng = SplitMix64(seed: dug.seed &+ 99)
            var closed = board.open.complement.cells
            rng.shuffle(&closed)
            var right: [UInt8] = Array(repeating: 0, count: 81)
            for cell in closed.prefix(20) { right[cell] = board.mines.contains(cell) ? 1 : 2 }
            var values = right
            var wrong: [Int] = []
            for cell in closed.dropFirst(20).prefix(3) {
                values[cell] = board.mines.contains(cell) ? 2 : 1
                wrong.append(cell)
            }
            wrong.sort()
            XCTAssertEqual(MineExplainer.check(right, board: board), .ok, tag)
            XCTAssertEqual(MineExplainer.check(values, board: board), .wrong(cells: wrong), tag)
            guard let trace = MineExplainer.trace(board, from: values),
                  let clean = MineExplainer.trace(board, from: right) else {
                XCTFail("\(tag): no trace")
                continue
            }
            XCTAssertEqual(trace, clean, "\(tag): wrong marks are ignored")
            for i in 0..<81 {
                let expected: MineMark
                if board.open.contains(i) {
                    expected = .safe
                } else if right[i] == 1 {
                    expected = .mine
                } else if right[i] == 2 {
                    expected = .safe
                } else {
                    expected = .unknown
                }
                XCTAssertEqual(trace.start[i], expected, "\(tag) cell \(i)")
            }
            XCTAssertEqual(MineExplainer.startMarks(board, from: values), trace.start, tag)
            // Right marks only help (monotone): still graded and solved, never harder.
            let grade = MineGrader.grade(board.spec, known: trace.start)
            XCTAssertTrue(trace.gradedSolved, tag)
            XCTAssertEqual(trace.gradedLevel, grade.level, tag)
            XCTAssertLessThanOrEqual(trace.gradedLevel, MineGrader.grade(board.spec).level, tag)
            // The first step's premises are read off the start board (oracle ①), and the whole trace checks out.
            let report = MineStepOracle.check(trace, board: board)
            XCTAssertEqual(report.failures, [], tag)
            if let first = trace.steps.first {
                for p in first.premises {
                    XCTAssertEqual(MineStepOracle.recompute(p.ref, board: board, before: trace.start), p, tag)
                }
            }
        }
    }

    func testCheck() {
        let board = MineGraderTests.dugBoards[0].board
        let mine = board.mines.cells[0]
        guard let safe = board.safes.subtracting(board.open).first, let open = board.open.first else {
            XCTFail("board shape")
            return
        }
        var values: [UInt8] = Array(repeating: 0, count: 81)
        XCTAssertEqual(MineExplainer.check(values, board: board), .ok)
        values[mine] = 1
        values[safe] = 2
        XCTAssertEqual(MineExplainer.check(values, board: board), .ok)
        values[open] = 1
        XCTAssertEqual(MineExplainer.check(values, board: board), .ok, "open cells are never wrong")
        values[mine] = 2
        values[safe] = 1
        XCTAssertEqual(MineExplainer.check(values, board: board), .wrong(cells: [min(mine, safe), max(mine, safe)]))
        values[mine] = 7
        XCTAssertEqual(MineExplainer.check(values, board: board), .wrong(cells: [safe]), "unknown values ignored")
        XCTAssertEqual(MineExplainer.check(Array(values.prefix(min(safe, 81))), board: board), .ok,
                       "short arrays compare their prefix")
    }

    // MARK: - Explain-only tiers

    func testTrialStep() {
        let parsed = MineGraderFixtures.position(MineExplainTests.trialPosition, n: 2)
        let board = parsed.board
        XCTAssertTrue(MineRules.isValidBoard(board))
        XCTAssertEqual(board.clues, parsed.picturedClues)
        let known = MineGraderFixtures.known(parsed.values, board: board)
        XCTAssertEqual(MineSolver.count(board.spec, known: known, limit: 2).count, 1, "unique")
        XCTAssertEqual(MineSolver.count(board.spec, limit: 2).count, 1, "unique from the open cells too")
        let grade = MineGrader.grade(board.spec, known: known)
        XCTAssertEqual(grade, Grade(level: 6, solved: false, techniqueCounts: Array(repeating: 0, count: 7)))
        guard let trace = MineExplainer.trace(board, from: parsed.values), let step = trace.steps.first else {
            XCTFail("no trace")
            return
        }
        XCTAssertEqual(trace.gradedStepCount, 0)
        XCTAssertEqual(trace.gradedLevel, MineTechniqueLevel.beyond)
        XCTAssertFalse(trace.gradedSolved)
        XCTAssertEqual(trace.passCounts, Array(repeating: 0, count: 7))
        XCTAssertEqual(step.technique, .trial)
        XCTAssertEqual(step.variant, .allSafe)
        XCTAssertEqual(step.safes, [0])
        XCTAssertEqual(step.mines, [])
        XCTAssertEqual(step.premises, [])
        XCTAssertEqual(step.firstGroup, 0)
        XCTAssertEqual(step.templateKey, "mine.explain.trial.asMine")
        let broken = MinePremise(ref: .unit(.box(5)), total: 2, knownMines: 3, unknown: [])
        XCTAssertEqual(step.trial, MineTrialFacts(cell: 0, assumedMine: true, chainSteps: 10, broken: broken,
                                                  tooMany: true))
        XCTAssertEqual(trace.outcome, .solved)
        let report = MineStepOracle.check(trace, board: board)
        XCTAssertEqual(report.failures, [])
    }

    func testRevealStep() {
        let parsed = MineGraderFixtures.position(MineExplainTests.revealPosition, n: 1)
        let board = parsed.board
        XCTAssertTrue(MineRules.isValidBoard(board))
        let known = MineGraderFixtures.known(parsed.values, board: board)
        XCTAssertEqual(MineN1Layouts.matching(board.spec, known: known).count, 6, "six layouts fit")
        guard let trace = MineExplainer.trace(board, from: parsed.values) else {
            XCTFail("no trace")
            return
        }
        XCTAssertEqual(trace.gradedStepCount, 6, "six column saturations, then stuck")
        XCTAssertEqual(trace.passCounts, [0, 1, 0, 0, 0, 0, 0])
        XCTAssertFalse(trace.gradedSolved)
        XCTAssertEqual(trace.gradedLevel, MineTechniqueLevel.beyond)
        XCTAssertEqual(trace.steps.count, 14)
        XCTAssertEqual(trace.steps[6].technique, .reveal)
        XCTAssertEqual(trace.steps[6].safes, [1])
        XCTAssertEqual(trace.steps[6].templateKey, "mine.explain.reveal.safe")
        XCTAssertEqual(trace.steps[7].technique, .reveal)
        XCTAssertEqual(trace.steps[7].mines, [4])
        XCTAssertEqual(trace.steps[7].templateKey, "mine.explain.reveal.mine")
        XCTAssertFalse(trace.steps.contains { $0.technique == .trial }, "no assumption fails when six layouts fit")
        XCTAssertEqual(trace.outcome, .solved)
        XCTAssertEqual(trace.board(before: trace.steps.count), board.answer)
        let report = MineStepOracle.check(trace, board: board)
        XCTAssertEqual(report.failures, [])
    }

    // MARK: - Cancellation and invalid input

    func testCancellation() {
        let board = MineGraderTests.dugBoards[0].board
        XCTAssertNil(MineExplainer.trace(board, isCancelled: { true }))
        var calls = 0
        XCTAssertNil(MineExplainer.trace(board, isCancelled: {
            calls += 1
            return calls > 3
        }))
        XCTAssertEqual(calls, 4, "checked before the first round and once per round")
        XCTAssertEqual(MineExplainer.trace(board, isCancelled: { false }), MineExplainer.trace(board))
    }

    func testInvalidBoard() {
        var rng = SplitMix64(seed: 5)
        let mines = MineLayoutSampler.sample(n: 1, using: &rng)
        let bad = MinefieldBoard(n: 1, mines: mines, open: MineBits(cells: [mines.cells[0]]))
        guard let trace = MineExplainer.trace(bad) else {
            XCTFail("no trace")
            return
        }
        XCTAssertEqual(trace.outcome, .invalid)
        XCTAssertEqual(trace.steps, [])
        XCTAssertFalse(trace.gradedSolved)
        XCTAssertEqual(trace.gradedLevel, MineTechniqueLevel.beyond)
    }

    // MARK: - Sentence keys

    func testTemplateKeys() {
        func premise(_ ref: MineConstraintRef, total: Int) -> MinePremise {
            return MinePremise(ref: ref, total: total, knownMines: 0, unknown: [1, 2])
        }
        let unit = premise(.unit(.row(0)), total: 2)
        let zero = premise(.clue(cell: 10), total: 0)
        let two = premise(.clue(cell: 10), total: 2)
        let cases: [(MineStep, String)] = [
            (MineStep(technique: .unitSaturation, variant: .allSafe, premises: [unit], firstGroup: 1, mines: [],
                      safes: [1]), "mine.explain.unit.safe"),
            (MineStep(technique: .unitSaturation, variant: .allMines, premises: [unit], firstGroup: 1, mines: [1],
                      safes: []), "mine.explain.unit.mines"),
            (MineStep(technique: .clueSaturation, variant: .allSafe, premises: [zero], firstGroup: 1, mines: [],
                      safes: [1, 2]), "mine.explain.clue.zero"),
            (MineStep(technique: .clueSaturation, variant: .allSafe, premises: [two], firstGroup: 1, mines: [],
                      safes: [1]), "mine.explain.clue.safe"),
            (MineStep(technique: .clueSaturation, variant: .allMines, premises: [two], firstGroup: 1, mines: [1, 2],
                      safes: []), "mine.explain.clue.mines"),
            (MineStep(technique: .subset, variant: .clueInUnit, premises: [two, unit], firstGroup: 1, mines: [],
                      safes: [3]), "mine.explain.subset.safe"),
            (MineStep(technique: .overlap, variant: .both, premises: [two, unit], firstGroup: 1, mines: [4],
                      safes: [3]), "mine.explain.overlap.both"),
            (MineStep(technique: .region, variant: .fish, premises: [unit, unit, unit, unit], firstGroup: 2,
                      mines: [5], safes: []), "mine.explain.region.mines"),
            (MineStep(technique: .cases, variant: .both, premises: [two, unit], firstGroup: 2, mines: [4],
                      safes: [3]), "mine.explain.cases.both"),
        ]
        for (step, key) in cases { XCTAssertEqual(step.templateKey, key) }
        let facts = MineTrialFacts(cell: 3, assumedMine: false, chainSteps: 0, broken: unit, tooMany: false)
        let trial = MineStep(technique: .trial, variant: .allMines, premises: [], firstGroup: 0, mines: [3], safes: [],
                             trial: facts)
        XCTAssertEqual(trial.templateKey, "mine.explain.trial.asSafe")
    }
}
