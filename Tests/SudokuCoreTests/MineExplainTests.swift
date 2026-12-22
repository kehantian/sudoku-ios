import XCTest
import Foundation
import SudokuCore

/// Minefield explanations, partial (plan §7.1 `MineExplainTests`, slice M3): traces, start boards, wrong marks,
/// the explain-only trial and reveal tiers, cancellation and sentence keys; M7a adds the hint steps
/// (`MineStep.isRoutine`, `MineTrace.hintSteps`). `NextHint.makeMine` itself is covered in `MinePersistenceTests`.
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

    // MARK: - Hint steps (M7a, decision 1 = option B)

    /// The definition, written out independently of `MineStep.isRoutine`.
    static func isRoutineByDefinition(_ step: MineStep) -> Bool {
        let saturation: Bool = step.technique == .unitSaturation || step.technique == .clueSaturation
        return saturation && step.mines.isEmpty
    }

    /// 81 player values (D25) for marks: open cells hold 2.
    static func values(of marks: [MineMark]) -> [UInt8] {
        return marks.map { (mark: MineMark) -> UInt8 in mark.rawValue }
    }

    func testIsRoutineDefinition() {
        func premise(_ ref: MineConstraintRef, total: Int, known: Int) -> MinePremise {
            return MinePremise(ref: ref, total: total, knownMines: known, unknown: [1, 2])
        }
        let fullUnit = premise(.unit(.row(0)), total: 2, known: 2)
        let openUnit = premise(.unit(.row(0)), total: 2, known: 0)
        let zero = premise(.clue(cell: 10), total: 0, known: 0)
        let fullClue = premise(.clue(cell: 10), total: 2, known: 2)
        let openClue = premise(.clue(cell: 10), total: 2, known: 0)
        let facts = MineTrialFacts(cell: 3, assumedMine: true, chainSteps: 0, broken: openUnit, tooMany: true)
        let cases: [(String, MineStep, Bool)] = [
            // Routine: a saturation step that decides no mine.
            ("unit, rest safe", MineStep(technique: .unitSaturation, variant: .allSafe, premises: [fullUnit],
                                         firstGroup: 1, mines: [], safes: [1, 2]), true),
            ("clue, rest safe", MineStep(technique: .clueSaturation, variant: .allSafe, premises: [fullClue],
                                         firstGroup: 1, mines: [], safes: [1, 2]), true),
            ("clue 0", MineStep(technique: .clueSaturation, variant: .allSafe, premises: [zero], firstGroup: 1,
                                mines: [], safes: [1, 2]), true),
            // Not routine: saturation that decides mines.
            ("unit, all mines", MineStep(technique: .unitSaturation, variant: .allMines, premises: [openUnit],
                                         firstGroup: 1, mines: [1, 2], safes: []), false),
            ("clue, all mines", MineStep(technique: .clueSaturation, variant: .allMines, premises: [openClue],
                                         firstGroup: 1, mines: [1, 2], safes: []), false),
            // Not routine: every other technique, also when it only decides safe cells.
            ("subset safe", MineStep(technique: .subset, variant: .clueInUnit, premises: [openClue, openUnit],
                                     firstGroup: 1, mines: [], safes: [3]), false),
            ("overlap both", MineStep(technique: .overlap, variant: .both, premises: [openClue, openUnit],
                                      firstGroup: 1, mines: [4], safes: [3]), false),
            ("region safe", MineStep(technique: .region, variant: .fish,
                                     premises: [openUnit, openUnit, openUnit, openUnit], firstGroup: 2, mines: [],
                                     safes: [5]), false),
            ("cases safe", MineStep(technique: .cases, variant: .allSafe, premises: [openClue, openUnit],
                                    firstGroup: 2, mines: [], safes: [3]), false),
            ("trial safe", MineStep(technique: .trial, variant: .allSafe, premises: [], firstGroup: 0, mines: [],
                                    safes: [3], trial: facts), false),
            ("reveal safe", MineStep(technique: .reveal, variant: .allSafe, premises: [], firstGroup: 0, mines: [],
                                     safes: [3]), false),
            ("reveal mine", MineStep(technique: .reveal, variant: .allMines, premises: [], firstGroup: 0, mines: [3],
                                     safes: []), false),
        ]
        for (name, step, expected) in cases {
            XCTAssertEqual(step.isRoutine, expected, name)
            XCTAssertEqual(step.isRoutine, MineExplainTests.isRoutineByDefinition(step), name)
        }
        // Every technique is covered by the definition: only the two saturation techniques can be routine.
        for technique in MineTechnique.allCases {
            let safeOnly = MineStep(technique: technique, variant: .allSafe, premises: [], firstGroup: 0, mines: [],
                                    safes: [3])
            let saturation: Bool = technique == .unitSaturation || technique == .clueSaturation
            XCTAssertEqual(safeOnly.isRoutine, saturation, technique.rawValue)
            let withMine = MineStep(technique: technique, variant: .allMines, premises: [], firstGroup: 0, mines: [3],
                                    safes: [])
            XCTAssertFalse(withMine.isRoutine, technique.rawValue)
        }
    }

    /// `hintSteps` of `trace`: ascending, in range, exactly the steps that are not routine.
    func assertHintSteps(_ trace: MineTrace, _ tag: String, file: StaticString = #filePath, line: UInt = #line) {
        let hints: [Int] = trace.hintSteps
        var expected: [Int] = []
        for k in 0..<trace.steps.count where !MineExplainTests.isRoutineByDefinition(trace.steps[k]) {
            expected.append(k)
        }
        XCTAssertEqual(hints, expected, tag, file: file, line: line)
        for (a, b) in zip(hints, hints.dropFirst()) {
            XCTAssertLessThan(a, b, "\(tag): ascending", file: file, line: line)
        }
        for k in hints {
            XCTAssertTrue(k >= 0 && k < trace.steps.count, "\(tag): in range", file: file, line: line)
            if k >= 0 && k < trace.steps.count {
                XCTAssertFalse(trace.steps[k].isRoutine, "\(tag): step \(k)", file: file, line: line)
            }
        }
    }

    func testHintStepsOnDugPuzzles() {
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            guard let trace = MineExplainer.trace(board) else {
                XCTFail("\(tag): no trace")
                continue
            }
            assertHintSteps(trace, tag)
            XCTAssertFalse(trace.hintSteps.isEmpty, "\(tag): from the open cells")
            // Every mine is decided by a hint step, and a routine step never decides one.
            var hinted: [Int] = []
            for k in trace.hintSteps { hinted.append(contentsOf: trace.steps[k].mines) }
            XCTAssertEqual(hinted.sorted(), board.mines.cells, tag)

            // Unfinished positions (a mine is still undecided). (a) Along the trace, about 8 per puzzle.
            var positions: [(String, [UInt8])] = []
            let gap: Int = max(1, trace.steps.count / 8)
            var k = gap
            while k < trace.steps.count {
                positions.append(("before step \(k)", MineExplainTests.values(of: trace.board(before: k))))
                k += gap
            }
            // (b) The usual way to play: only mines marked, all but 1, about half, and 1.
            var rng = SplitMix64(seed: dug.seed &+ 7)
            var mineCells: [Int] = board.mines.cells
            rng.shuffle(&mineCells)
            for count in [mineCells.count - 1, mineCells.count / 2, 1] {
                var values: [UInt8] = MineExplainTests.values(of: MineExplainer.startMarks(board))
                for cell in mineCells.prefix(count) { values[cell] = MineMark.mine.rawValue }
                positions.append(("\(count) mines marked", values))
            }
            for (name, values) in positions {
                let here = "\(tag) \(name)"
                let minesLeft: Int = board.mines.cells.filter { values[$0] != MineMark.mine.rawValue }.count
                if minesLeft == 0 { continue }
                guard let partial = MineExplainer.trace(board, from: values) else {
                    XCTFail("\(here): no trace")
                    continue
                }
                XCTAssertEqual(partial.outcome, .solved, here)
                assertHintSteps(partial, here)
                guard let first = partial.hintSteps.first else {
                    XCTFail("\(here): no hint step at an unfinished position")
                    continue
                }
                // The idle hint names the lowest cell of that step; `step` stays an index into `steps`.
                let step: MineStep = partial.steps[first]
                let cell: Int = (step.mines + step.safes).min() ?? -1
                let digit: UInt8 = step.mines.contains(cell) ? MineMark.mine.rawValue : MineMark.safe.rawValue
                XCTAssertEqual(NextHint.makeMine(board: board, values: values, trace: partial),
                               NextHint.placement(step: first, cell: cell, digit: digit), here)
            }

            // Finished for the player (every mine marked, safe cells left): only routine steps remain, no hint.
            var allMines: [UInt8] = MineExplainTests.values(of: MineExplainer.startMarks(board))
            for cell in board.mines.cells { allMines[cell] = MineMark.mine.rawValue }
            if let rest = MineExplainer.trace(board, from: allMines) {
                XCTAssertEqual(rest.outcome, .solved, tag)
                XCTAssertFalse(rest.steps.isEmpty, "\(tag): the closed safe cells are still undecided")
                XCTAssertEqual(rest.hintSteps, [], "\(tag): all mines marked")
                XCTAssertEqual(NextHint.makeMine(board: board, values: allMines, trace: rest), NextHint.none, tag)
            } else {
                XCTFail("\(tag): no trace with all mines marked")
            }
        }
    }

    /// The marks of the App fixture `mine-progress` (`UITestFixtures.mineProgressState`) on
    /// `MineSamplePuzzles.fixture`: the mines of rows 1-3 and the closed safe cells of rows 1-2.
    static var mineProgressValues: [UInt8] {
        var values: [UInt8] = MineExplainTests.values(of: MineExplainer.startMarks(MineSamplePuzzles.fixture))
        for i in [1, 8, 11, 14, 22, 26] { values[i] = MineMark.mine.rawValue }
        for i in [2, 3, 4, 7, 12, 15, 17] { values[i] = MineMark.safe.rawValue }
        return values
    }

    /// Pinned (M7 plan §4.3): with the `mine-progress` marks the trace starts with two routine steps (the rest of
    /// row 3, then the rest of column 9, are safe); the first hint step is the clue 2 at r3c3, which has one mine
    /// (r2c3) and one undecided cell left, r4c2. Values derived by hand and with a Python model of the L1 scan
    /// (the Linux machine that wrote this cannot run Swift): confirm on the first macOS run.
    func testFirstHintStepOfTheMineProgressFixture() throws {
        let board: MinefieldBoard = MineSamplePuzzles.fixture
        let values: [UInt8] = MineExplainTests.mineProgressValues
        XCTAssertEqual(MineExplainer.check(values, board: board), .ok)
        let trace = try XCTUnwrap(MineExplainer.trace(board, from: values))
        XCTAssertEqual(trace.outcome, .solved)
        XCTAssertEqual(trace.gradedLevel, MineTechniqueLevel.saturation)
        assertHintSteps(trace, "mine-progress")
        XCTAssertEqual(trace.steps.count, 28)
        XCTAssertEqual(trace.hintSteps, [2, 6, 8, 11, 15, 17, 19, 22, 23, 27])
        guard trace.steps.count > 2 else { return }

        let row3 = MineStep(technique: .unitSaturation, variant: .allSafe,
                            premises: [MinePremise(ref: .unit(.row(2)), total: 2, knownMines: 2,
                                                   unknown: [18, 19, 21, 23])],
                            firstGroup: 1, mines: [], safes: [18, 19, 21, 23])
        let column9 = MineStep(technique: .unitSaturation, variant: .allSafe,
                               premises: [MinePremise(ref: .unit(.column(8)), total: 2, knownMines: 2,
                                                      unknown: [44, 62, 71])],
                               firstGroup: 1, mines: [], safes: [44, 62, 71])
        let clue = MineStep(technique: .clueSaturation, variant: .allMines,
                            premises: [MinePremise(ref: .clue(cell: 20), total: 2, knownMines: 1, unknown: [28])],
                            firstGroup: 1, mines: [28], safes: [])
        XCTAssertEqual(trace.steps[0], row3)
        XCTAssertEqual(trace.steps[1], column9)
        XCTAssertEqual(trace.steps[2], clue)
        XCTAssertTrue(trace.steps[0].isRoutine)
        XCTAssertTrue(trace.steps[1].isRoutine)
        XCTAssertFalse(trace.steps[2].isRoutine)
        XCTAssertEqual(trace.steps[2].templateKey, "mine.explain.clue.mines")

        // The idle hint names r4c2 (cell 28) as a mine, at step index 2 of the trace.
        XCTAssertEqual(NextHint.makeMine(board: board, values: values, trace: trace),
                       NextHint.placement(step: 2, cell: 28, digit: MineMark.mine.rawValue))

        // From the open cells alone the first step already decides a mine (the clue 1 at r1c1: r1c2).
        let fresh = try XCTUnwrap(MineExplainer.trace(board))
        assertHintSteps(fresh, "fixture start")
        XCTAssertEqual(fresh.steps.count, 34)
        XCTAssertEqual(fresh.hintSteps, [0, 4, 5, 8, 10, 13, 16, 19, 22, 23, 24, 27, 29, 33])
        XCTAssertEqual(fresh.steps.first?.mines, [1])
    }

    /// One `[perf]` line (M7 plan §2.5): `MineExplainer.trace` from the open cells over the dug puzzles. No timing
    /// assertion.
    func testTracePerformancePrint() {
        let boards = MineGraderTests.dugBoards
        let start: Date = Date()
        var steps: Int = 0
        var hints: Int = 0
        for (_, board) in boards {
            guard let trace = MineExplainer.trace(board) else {
                XCTFail("no trace")
                continue
            }
            steps += trace.steps.count
            hints += trace.hintSteps.count
        }
        let micros: Int = Int(Date().timeIntervalSince(start) * 1_000_000)
        print("[perf] mine trace: \(boards.count) dug puzzles in \(micros) µs, steps \(steps), hint steps \(hints)")
        XCTAssertGreaterThan(steps, 0)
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
