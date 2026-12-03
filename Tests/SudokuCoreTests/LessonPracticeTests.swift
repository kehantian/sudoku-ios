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
        guard let puzzle = LessonCatalog.demoPuzzle(demo), let trace = Explainer.trace(puzzle: puzzle) else {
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
}
