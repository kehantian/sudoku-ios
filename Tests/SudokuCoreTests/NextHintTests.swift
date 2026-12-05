import XCTest
import SudokuCore

/// APP-18 (PLAN-idle-hint §3.1, §9.1; PLAN-explain-flow-v2 §7.3): what the idle hint names. The placement is the
/// trace's first placement, which is chapter 1's target, so the hint and 提示's card 0 name the same cell. Python port:
/// orch scratch/app18/nexthint.py.
final class NextHintTests: XCTestCase {

    private static func trace(_ puzzle: Puzzle, from values: [UInt8]) -> SolveTrace? {
        return Explainer.trace(puzzle: puzzle, from: values, killerExtras: true)
    }

    private static func boards(_ t: SolveTrace) -> [BoardSnapshot] {
        return (0...t.steps.count).map { (k: Int) -> BoardSnapshot in t.board(before: k) }
    }

    /// The `classic-idle` UI fixture: rows 1-4 filled except r2c2 (no wrong digit).
    static func classicIdleValues() -> [UInt8] {
        let p: Puzzle = SamplePuzzles.classicFixture
        var values: [UInt8] = p.givens
        for i in 0..<36 where values[i] == 0 && i != 10 {
            values[i] = p.solution[i]
        }
        return values
    }

    /// Checks `hint` against the trace's first placement and chapter 1's target.
    private func assertMatchesChapterOne(_ hint: NextHint, trace t: SolveTrace,
                                         file: StaticString = #filePath, line: UInt = #line) {
        guard case .placement(let step, let cell, let digit) = hint else {
            XCTFail("not a placement: \(hint)", file: file, line: line)
            return
        }
        XCTAssertEqual(step, t.nextPlacement(after: -1), file: file, line: line)
        let chapters: [ExplainChapter] = t.chapters(boards: NextHintTests.boards(t))
        XCTAssertEqual(chapters.first?.target, step, file: file, line: line)
        XCTAssertEqual(t.steps[step].placements.first, CellDigit(cell: cell, digit: digit), file: file, line: line)
        XCTAssertEqual(hint.cell, cell, file: file, line: line)
    }

    func testClassicIdleNamesR2C2() throws {
        let puzzle: Puzzle = SamplePuzzles.classicFixture
        let values: [UInt8] = NextHintTests.classicIdleValues()
        let t: SolveTrace = try XCTUnwrap(NextHintTests.trace(puzzle, from: values))
        let hint: NextHint = NextHint.make(puzzle: puzzle, values: values, trace: t)
        print("[idlehint] classic-idle \(hint)")
        XCTAssertEqual(hint, NextHint.placement(step: 0, cell: 10, digit: 7))
        assertMatchesChapterOne(hint, trace: t)
    }

    func testClassicProgressNamesMistakesWithoutTrace() {
        let puzzle: Puzzle = SamplePuzzles.classicFixture
        let values: [UInt8] = ExplainChapterTests.classicProgressValues()
        XCTAssertEqual(NextHint.make(puzzle: puzzle, values: values, trace: nil), NextHint.mistakes([37]))
        // Mistakes win over any trace.
        let t: SolveTrace? = NextHintTests.trace(puzzle, from: values)
        XCTAssertEqual(NextHint.make(puzzle: puzzle, values: values, trace: t), NextHint.mistakes([37]))
        XCTAssertNil(NextHint.mistakes([37]).cell)
    }

    func testKillerProgressNamesChapterOne() throws {
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        let values: [UInt8] = ExplainChapterTests.killerProgressValues()
        let t: SolveTrace = try XCTUnwrap(NextHintTests.trace(puzzle, from: values))
        let hint: NextHint = NextHint.make(puzzle: puzzle, values: values, trace: t)
        print("[idlehint] killer-progress \(hint)")
        XCTAssertEqual(hint, NextHint.placement(step: 15, cell: 33, digit: 5))
        XCTAssertEqual(puzzle.solution[33], 5)
        assertMatchesChapterOne(hint, trace: t)
    }

    func testKillerAlmostNamesTheLastCell() throws {
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        var values: [UInt8] = puzzle.solution
        values[80] = 0
        let t: SolveTrace = try XCTUnwrap(NextHintTests.trace(puzzle, from: values))
        let hint: NextHint = NextHint.make(puzzle: puzzle, values: values, trace: t)
        XCTAssertEqual(hint, NextHint.placement(step: 0, cell: 80, digit: 9))
        assertMatchesChapterOne(hint, trace: t)
    }

    func testNothingToShow() {
        let puzzle: Puzzle = SamplePuzzles.classicFixture
        // A complete board: no placement step.
        let solved: [UInt8] = puzzle.solution
        XCTAssertEqual(NextHint.make(puzzle: puzzle, values: solved, trace: NextHintTests.trace(puzzle, from: solved)),
                       NextHint.none)
        // No trace (not computed or cancelled) and no wrong digit.
        XCTAssertEqual(NextHint.make(puzzle: puzzle, values: NextHintTests.classicIdleValues(), trace: nil),
                       NextHint.none)
        XCTAssertNil(NextHint.none.cell)
    }

    func testStaleTraceNamesNothing() throws {
        // A trace of an earlier board whose first placement is already filled on this one.
        let puzzle: Puzzle = SamplePuzzles.classicFixture
        let earlier: [UInt8] = NextHintTests.classicIdleValues()
        let t: SolveTrace = try XCTUnwrap(NextHintTests.trace(puzzle, from: earlier))
        var now: [UInt8] = earlier
        now[10] = puzzle.solution[10]
        XCTAssertEqual(NextHint.make(puzzle: puzzle, values: now, trace: t), NextHint.none)
    }
}
