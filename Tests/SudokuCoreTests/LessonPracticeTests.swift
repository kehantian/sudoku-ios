import Foundation
import XCTest
import SudokuCore

/// `LessonPractice` (teach E4c, KT Q2): the practice cards of the four technique lessons. Targets come from the real
/// fixture steps (PLAN-e4 §7.3); the cells below are KT's, so a drift of a fixture fails here first.
/// Cells are 0-based row-major (r1c5 = 4).
final class LessonPracticeTests: XCTestCase {

    private func cell(_ row: Int, _ column: Int) -> Int {
        return (row - 1) * 9 + (column - 1)
    }

    /// The practice card of `lesson` built from its fixture trace, as the app builds it.
    private func practice(_ id: LessonID, file: StaticString = #filePath, line: UInt = #line) -> LessonPractice? {
        guard let lesson = LessonCatalog.lesson(id), let last = lesson.cards.last else {
            XCTFail("\(id.rawValue): no cards", file: file, line: line)
            return nil
        }
        guard case .practice(let demo, let goal) = last.kind else {
            XCTFail("\(id.rawValue): the last card is not a practice card", file: file, line: line)
            return nil
        }
        guard let puzzle = LessonCatalog.demoPuzzle(demo), let trace = Explainer.trace(puzzle: puzzle, killerExtras: true) else {
            XCTFail("\(id.rawValue): no trace", file: file, line: line)
            return nil
        }
        let made: LessonPractice? = LessonPractice.make(demo, goal: goal, trace: trace)
        XCTAssertNotNil(made, "\(id.rawValue): the practice does not resolve", file: file, line: line)
        return made
    }

    func testTargetsOfTheFourFixtures() {
        // 最后一个数: g1 step 1, the naked single r1c5 (exactly one target).
        if let p = practice(.singles) {
            XCTAssertEqual(p.goal, .nakedSingle)
            XCTAssertEqual(p.targets, [cell(1, 5)])
            XCTAssertEqual(p.digit, 0)
        }
        // 区块: g3 pointing, 6 in box 4 → r9c3.
        if let p = practice(.locked) {
            XCTAssertEqual(p.goal, .pointingLine)
            XCTAssertEqual(p.targets, [cell(9, 3)])
            XCTAssertEqual(p.digit, 6)
        }
        // 数对与数组: g4 pair r7c7, r7c9 = {3, 4}, then r7c3, r7c5, r7c6.
        if let p = practice(.pairs) {
            XCTAssertEqual(p.goal, .nakedPairRow)
            XCTAssertEqual(p.targets, [cell(7, 7), cell(7, 9), cell(7, 3), cell(7, 5), cell(7, 6)])
            XCTAssertEqual(p.digit, 0)
        }
        // X翼: g6, 1 in rows 3, 4 only in columns 6, 9 → r5c6, r5c9, r8c6 (UITestSupport.practiceXWingTargets).
        if let p = practice(.xwing) {
            XCTAssertEqual(p.goal, .xWingRows)
            XCTAssertEqual(p.targets, [cell(5, 6), cell(5, 9), cell(8, 6)])
            XCTAssertEqual(p.targets, [41, 44, 68])
            XCTAssertEqual(p.digit, 1)
        }
    }

    /// Other answers the card text allows on the same board (so a right cell is never called wrong).
    func testOtherAnswersOnTheFixtureBoards() {
        if let p = practice(.singles) {
            // r2c3, r3c8 and r7c2 also see 8 different digits on g1 before step 1.
            let all: Set<Set<Int>> = Set(p.answers)
            let expected: Set<Set<Int>> = [Set<Int>([cell(1, 5)]), Set<Int>([cell(2, 3)]), Set<Int>([cell(3, 8)]),
                                           Set<Int>([cell(7, 2)])]
            XCTAssertEqual(all, expected)
            XCTAssertEqual(p.answers.first, p.targets)
        }
        if let p = practice(.locked) {
            XCTAssertEqual(p.answers, [p.targets])
        }
        if let p = practice(.pairs) {
            // r9c1, r9c2 = {6, 7} also clears r9c3 (7) and r9c7 (6) in row 9.
            XCTAssertEqual(p.answers.count, 2)
            XCTAssertEqual(p.answers.first, p.targets)
            let row9: Set<Int> = [cell(9, 1), cell(9, 2), cell(9, 3), cell(9, 7)]
            XCTAssertEqual(p.answers.last, row9)
        }
        if let p = practice(.xwing) {
            XCTAssertEqual(p.answers, [p.targets])
        }
    }

    func testHitMissAlreadyResetDone() {
        guard var p = practice(.xwing) else { return }
        XCTAssertTrue(p.found.isEmpty)
        XCTAssertNil(p.lastMiss)
        XCTAssertFalse(p.isDone)
        XCTAssertEqual(p.remaining, 3)
        // A corner of the X-wing is not a target.
        XCTAssertEqual(p.tap(cell(3, 6)), .miss)
        XCTAssertEqual(p.lastMiss, cell(3, 6))
        XCTAssertEqual(p.remaining, 3)
        XCTAssertEqual(p.tap(cell(5, 6)), .hit)
        XCTAssertNil(p.lastMiss, "the next tap clears the miss")
        XCTAssertEqual(p.remaining, 2)
        XCTAssertEqual(p.tap(cell(5, 6)), .alreadyFound)
        XCTAssertEqual(p.remaining, 2)
        XCTAssertEqual(p.tap(cell(8, 6)), .hit)
        XCTAssertEqual(p.remaining, 1)
        XCTAssertFalse(p.isDone)
        XCTAssertEqual(p.tap(cell(5, 9)), .hit)
        XCTAssertEqual(p.remaining, 0)
        XCTAssertTrue(p.isDone)
        // Done: nothing changes any more.
        XCTAssertEqual(p.tap(cell(1, 1)), .miss)
        XCTAssertNil(p.lastMiss)
        XCTAssertTrue(p.isDone)
        p.reset()
        XCTAssertTrue(p.found.isEmpty)
        XCTAssertNil(p.lastMiss)
        XCTAssertFalse(p.isDone)
        XCTAssertEqual(p.remaining, 3)
    }

    func testPairsAcceptAnyOrderAndNeverMixAnswers() {
        guard let start = practice(.pairs) else { return }
        let targets: [Int] = [cell(7, 3), cell(7, 9), cell(7, 6), cell(7, 7), cell(7, 5)]
        var p: LessonPractice = start
        for (k, c) in targets.enumerated() {
            XCTAssertEqual(p.tap(c), .hit, "tap \(k + 1)")
            XCTAssertEqual(p.remaining, targets.count - k - 1)
        }
        XCTAssertTrue(p.isDone)
        // Reverse order works as well.
        var q: LessonPractice = start
        for c in targets.reversed() {
            XCTAssertEqual(q.tap(c), .hit)
        }
        XCTAssertTrue(q.isDone)
        // The row-9 pair is right too, but once a row-7 cell is found, row 9 is a miss.
        var r: LessonPractice = start
        XCTAssertEqual(r.tap(cell(7, 7)), .hit)
        XCTAssertEqual(r.tap(cell(9, 1)), .miss)
        XCTAssertEqual(r.remaining, 4)
        var s: LessonPractice = start
        XCTAssertEqual(s.tap(cell(9, 2)), .hit)
        XCTAssertEqual(s.remaining, 3)
        XCTAssertEqual(s.tap(cell(9, 7)), .hit)
        XCTAssertEqual(s.tap(cell(9, 3)), .hit)
        XCTAssertEqual(s.tap(cell(9, 1)), .hit)
        XCTAssertTrue(s.isDone)
    }

    func testSinglesDoneAfterOneCellAndUnresolvedSteps() {
        guard var p = practice(.singles) else { return }
        XCTAssertEqual(p.remaining, 1)
        XCTAssertEqual(p.tap(cell(1, 1)), .miss, "r1c1 is a given")
        XCTAssertEqual(p.tap(cell(1, 5)), .hit)
        XCTAssertTrue(p.isDone)
        p.reset()
        XCTAssertEqual(p.tap(cell(7, 2)), .hit)
        XCTAssertTrue(p.isDone)
        // A goal that does not fit the step gives no card.
        let empty = BoardSnapshot(values: [UInt8](repeating: 0, count: 81),
                                  candidates: [UInt16](repeating: Board.allDigits, count: 81))
        let noPlacement = SolveStep(technique: .xWing, variant: .plain, placements: [], eliminations: [],
                                    cells: [], digits: Board.bit(1), houses: [])
        XCTAssertNil(LessonPractice.make(goal: .nakedSingle, step: noPlacement, board: empty))
        XCTAssertNil(LessonPractice.make(goal: .xWingRows, step: noPlacement, board: empty))
        XCTAssertNil(LessonPractice.make(goal: .pointingLine, step: noPlacement, board: empty))
        XCTAssertNil(LessonPractice.make(goal: .nakedPairRow, step: noPlacement, board: empty))
    }
    // MARK: - Killer practice (teach E5b, COPY-E5-E6-FINAL §6.1, §6.2)

    /// 为什么总是 45: the killer fixture's first innie (step 31 of 158): box 2 minus the cages wholly inside it leaves
    /// r2c6 alone (UITestSupport.practiceSum45Target); it is the only such cell on that board, so it is the only answer.
    func testKillerTargets() {
        if let p = practice(.sum45) {
            XCTAssertEqual(p.goal, .innieCell)
            XCTAssertEqual(p.targets, [cell(2, 6)])
            XCTAssertEqual(p.targets, [14])
            XCTAssertEqual(p.answers, [p.targets])
            XCTAssertEqual(p.digit, 0)
            XCTAssertEqual(p.board.values.filter { (v: UInt8) -> Bool in v != 0 }.count, 4)
        }
        // 笼子：凑数: step 1, cage r1c1–r2c1 (2 cells, 11) loses 1 in both cells.
        if let p = practice(.cages) {
            XCTAssertEqual(p.goal, .cageEliminations)
            XCTAssertEqual(p.targets, [cell(1, 1), cell(2, 1)])
            XCTAssertEqual(p.targets, [0, 9])
            XCTAssertEqual(p.digit, 0)
        }
    }

    /// 笼子：凑数 accepts every cage whose combinations all miss some digit (22 on that board, KT's E4c rule); the cages
    /// partition the board, so answers never share a cell. A cage whose combinations use every digit (cage 12,
    /// r3c4–r3c6, 3 cells / 15) is a wrong answer.
    func testKillerAnswersAndTaps() {
        guard let start = practice(.cages) else { return }
        XCTAssertEqual(start.answers.count, 22)
        XCTAssertEqual(start.answers.first, start.targets)
        var seen: Set<Int> = []
        for a in start.answers {
            XCTAssertTrue(seen.isDisjoint(with: a), "answers share a cell")
            seen.formUnion(a)
        }
        XCTAssertTrue(start.answers.contains([cell(3, 1)]), "the 1-cell cage of 3")
        XCTAssertTrue(start.answers.contains([cell(1, 2), cell(2, 2)]), "cage 12 / 2 cells")
        for c in [cell(3, 4), cell(3, 5), cell(3, 6)] {
            XCTAssertFalse(seen.contains(c), "a cell of the 3-cell cage of 15")
        }
        var p: LessonPractice = start
        XCTAssertEqual(p.tap(cell(3, 5)), .miss)
        XCTAssertEqual(p.tap(cell(1, 1)), .hit)
        XCTAssertEqual(p.remaining, 1)
        XCTAssertEqual(p.tap(cell(1, 2)), .miss, "another cage once a cage is chosen")
        XCTAssertEqual(p.tap(cell(2, 1)), .hit)
        XCTAssertTrue(p.isDone)
        // Another cage is right too.
        var q: LessonPractice = start
        XCTAssertEqual(q.tap(cell(2, 2)), .hit)
        XCTAssertEqual(q.tap(cell(1, 2)), .hit)
        XCTAssertTrue(q.isDone)
        // 为什么总是 45: a neighbour is wrong, r2c6 finishes at once.
        guard var r = practice(.sum45) else { return }
        XCTAssertEqual(r.tap(cell(2, 5)), .miss)
        XCTAssertEqual(r.tap(cell(2, 6)), .hit)
        XCTAssertTrue(r.isDone)
        // Without cages the killer goals give no card.
        let empty = BoardSnapshot(values: [UInt8](repeating: 0, count: 81),
                                  candidates: [UInt16](repeating: Board.allDigits, count: 81))
        let place = SolveStep(technique: .ruleOf45, variant: .innie, placements: [CellDigit(cell: 14, digit: 8)],
                              eliminations: [], cells: [14], digits: Board.bit(8), houses: [])
        XCTAssertNil(LessonPractice.make(goal: .innieCell, step: place, board: empty))
        XCTAssertNil(LessonPractice.make(goal: .cageEliminations, step: place, board: empty))
    }

    /// Teach E6 (COPY-E5-E6-FINAL §6.3–6.5) on `SamplePuzzles.killerE6` (killer/expert/84; port: orch
    /// scratch/e6/practice_e6.py): every answer is unique on its board.
    func testKillerExtrasTargets() {
        // 两格的 45: step 32, box 3 leaves r2c8, r3c8 (UITestSupport.practicePair45Targets).
        if let p = practice(.pair45) {
            XCTAssertEqual(p.goal, .pairCells)
            XCTAssertEqual(p.targets, [cell(2, 8), cell(3, 8)])
            XCTAssertEqual(p.targets, [16, 25])
            XCTAssertEqual(p.answers, [[16, 25]])
            XCTAssertEqual(p.digit, 0)
            XCTAssertEqual(p.outlined, [])
            var q: LessonPractice = p
            XCTAssertEqual(q.tap(15), .miss)
            XCTAssertEqual(q.tap(16), .hit)
            XCTAssertEqual(q.remaining, 1)
            XCTAssertEqual(q.tap(25), .hit)
            XCTAssertTrue(q.isDone)
        }
        // 每组都有的数: step 49, the cage r1c1, r1c2, r2c1 (10: 1+3+6, 1+2+7) holds 1 → r2c2, r3c1, r3c2 lose it.
        if let p = practice(.cageLock) {
            XCTAssertEqual(p.goal, .cageLockCells)
            XCTAssertEqual(p.targets, [10, 18, 19])
            XCTAssertEqual(p.answers, [[10, 18, 19]])
            XCTAssertEqual(p.digit, 1)
        }
        // 两个笼子抢数: step 48, box 3: the cage of 20 (3+4+5+8, 1+5+6+8) always has 5, so the cage of 9 cannot be
        // 1+3+5 → r1c7, r2c7 lose 5; nothing goes the other way.
        if let p = practice(.cageClash) {
            XCTAssertEqual(p.goal, .cageClashCells)
            XCTAssertEqual(p.targets, [6, 15])
            XCTAssertEqual(p.answers, [[6, 15]])
            XCTAssertEqual(p.outlined, [3, 4])
        }
        // A wrong step kind gives no card.
        let board = BoardSnapshot(values: [UInt8](repeating: 0, count: 81),
                                  candidates: [UInt16](repeating: 0x1FF, count: 81))
        let place = SolveStep(technique: .nakedSingle, variant: .plain, placements: [CellDigit(cell: 0, digit: 1)],
                              eliminations: [], cells: [0], digits: 1, houses: [House.row(0)])
        let cages: [Cage] = SamplePuzzles.killerE6.cages
        XCTAssertNil(LessonPractice.make(goal: .pairCells, step: place, board: board, cages: cages))
        XCTAssertNil(LessonPractice.make(goal: .cageLockCells, step: place, board: board, cages: cages))
        XCTAssertNil(LessonPractice.make(goal: .cageClashCells, step: place, board: board, cages: cages))
    }
}
