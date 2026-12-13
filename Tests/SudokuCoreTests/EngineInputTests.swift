import XCTest
import SudokuCore

/// B8 engine input hardening: review M-13 (CORE-06, CORE-13) and M-25 (CORE-12).
/// M-29 (CORE-17) is documentation only and has no runtime test; M-26 (CORE-10) is unchanged pending a decision.
final class EngineInputTests: XCTestCase {

    // MARK: - M-13 classic: full or duplicate boards are not solved

    func testClassicAllOnesIsNotSolved() {
        let ones: [UInt8] = [UInt8](repeating: 1, count: 81)
        let g: Grade = ClassicGrader.grade(ones)
        XCTAssertFalse(g.solved)
        XCTAssertEqual(g.level, ClassicTechnique.beyond)
    }

    func testClassicFullButWrongBoardIsNotSolved() {
        // Swap two digits inside row 1: every row still holds 1...9, but two columns (and a box or two) repeat.
        var board: [UInt8] = SamplePuzzles.grid(SamplePuzzles.wikiSolution)
        XCTAssertNotEqual(board[0], board[4])
        board.swapAt(0, 4)
        XCTAssertFalse(Puzzle.isValidSolution(board))
        let g: Grade = ClassicGrader.grade(board)
        XCTAssertFalse(g.solved)
        XCTAssertEqual(g.level, ClassicTechnique.beyond)
        // Control: the real solution is still solved at level 0.
        let ok: Grade = ClassicGrader.grade(SamplePuzzles.grid(SamplePuzzles.wikiSolution))
        XCTAssertTrue(ok.solved)
        XCTAssertEqual(ok.level, 0)
    }

    func testClassicDuplicateAndOutOfRangeGivensAreRejected() {
        var dup: [UInt8] = SamplePuzzles.grid(SamplePuzzles.wikiPuzzle)
        XCTAssertEqual(dup[0], 5)
        dup[2] = 5 // r1c3 = 5 duplicates r1c1
        let g: Grade = ClassicGrader.grade(dup)
        XCTAssertFalse(g.solved)
        XCTAssertEqual(g.level, ClassicTechnique.beyond)

        var big: [UInt8] = SamplePuzzles.grid(SamplePuzzles.wikiPuzzle)
        big[2] = 10
        let h: Grade = ClassicGrader.grade(big)
        XCTAssertFalse(h.solved)
        XCTAssertEqual(h.level, ClassicTechnique.beyond)

        // Control: the unmodified puzzle keeps its grade.
        let ok: Grade = ClassicGrader.grade(SamplePuzzles.grid(SamplePuzzles.wikiPuzzle))
        XCTAssertTrue(ok.solved)
        XCTAssertEqual(ok.level, 1)
    }

    func testClassicExplainerAgreesOnInvalidFullBoard() {
        let ones: [UInt8] = [UInt8](repeating: 1, count: 81)
        let puzzle = Puzzle(mode: .classic, givens: ones, solution: SamplePuzzles.grid(SamplePuzzles.wikiSolution))
        guard let t = Explainer.trace(puzzle: puzzle) else {
            XCTFail("trace is nil without cancellation")
            return
        }
        XCTAssertEqual(t.outcome, .invalid)
        XCTAssertFalse(t.gradedSolved)
        XCTAssertEqual(t.gradedLevel, ClassicTechnique.beyond)
        XCTAssertTrue(t.steps.isEmpty)
    }

    // MARK: - M-13 killer: wrong sums on a full board

    func testKillerFullBoardWithWrongSumIsNotSolved() {
        let p: Puzzle = SamplePuzzles.killerFixture
        // Control: correct cages, full board.
        let ok: Grade = KillerGrader.grade(cages: p.cages, givens: p.solution)
        XCTAssertTrue(ok.solved)
        XCTAssertEqual(ok.level, 0)

        // A valid Sudoku solution with one cage sum off by one (still a feasible sum for its size).
        var wrong: [Cage] = p.cages
        let first: Cage = wrong[0]
        wrong[0] = Cage(cells: first.cells, sum: first.sum + 1)
        let g: Grade = KillerGrader.grade(cages: wrong, givens: p.solution)
        XCTAssertFalse(g.solved)
        XCTAssertEqual(g.level, KillerTechnique.beyond)

        // The same wrong layout from no givens has no solution and must not grade as solved either.
        let empty: [UInt8] = [UInt8](repeating: 0, count: 81)
        XCTAssertFalse(KillerGrader.grade(cages: wrong, givens: empty).solved)

        let puzzle = Puzzle(mode: .killer, givens: p.solution, solution: p.solution, cages: wrong)
        guard let t = Explainer.trace(puzzle: puzzle) else {
            XCTFail("killer trace is nil without cancellation")
            return
        }
        XCTAssertEqual(t.outcome, .invalid)
        XCTAssertFalse(t.gradedSolved)
        XCTAssertEqual(t.gradedLevel, KillerTechnique.beyond)
    }

    func testKillerDuplicateDigitInCageIsRejected() {
        let p: Puzzle = SamplePuzzles.killerFixture
        // The same digit in two cells of one cage (the start check rejects it whether or not the cells share a unit).
        guard let cage = p.cages.first(where: { (c: Cage) -> Bool in c.cells.count >= 2 }) else {
            XCTFail("fixture has no multi-cell cage")
            return
        }
        var givens: [UInt8] = [UInt8](repeating: 0, count: 81)
        givens[cage.cells[0]] = 1
        givens[cage.cells[1]] = 1
        let g: Grade = KillerGrader.grade(cages: p.cages, givens: givens)
        XCTAssertFalse(g.solved)
        XCTAssertEqual(g.level, KillerTechnique.beyond)
    }

    func testKillerDuplicateOutsideSharedUnitsIsRejectedAtStart() {
        let p = SamplePuzzles.killerFixture
        // Both cells belong to cage G (24), but share no row, column or box.
        // Even the remaining sum 14 is reachable with unused digits 6 and 8.
        XCTAssertTrue(p.cages.contains(Cage(cells: [14, 15, 24, 33], sum: 24)))
        var givens = p.givens
        givens[14] = 5
        givens[24] = 5
        let grade = KillerGrader.grade(cages: p.cages, givens: givens)
        XCTAssertFalse(grade.solved)
        XCTAssertEqual(grade.techniqueCounts, [Int](repeating: 0, count: 7))
        let puzzle = Puzzle(mode: .killer, givens: givens, solution: p.solution, cages: p.cages)
        let trace = Explainer.trace(puzzle: puzzle)
        XCTAssertEqual(trace?.outcome, .invalid)
        XCTAssertEqual(trace?.steps.count, 0)
    }

    func testKillerWrongSumAfterLastPlacementIsNotSolved() {
        let p = SamplePuzzles.killerFixture
        var cages = p.cages
        XCTAssertEqual(cages[2], Cage(cells: [2, 11], sum: 6))
        cages[2] = Cage(cells: [2, 11], sum: 9)
        var givens = p.solution
        for i in [1, 2, 10, 11, 38, 74] { givens[i] = 0 }
        // Cells 2 and 11 start with {5,8} and {1,4}. Both 5+4 and 8+1 survive the
        // combination pass. Singles at 1 and 10 then force 5+1 in the same pass.
        let grade = KillerGrader.grade(cages: cages, givens: givens)
        XCTAssertFalse(grade.solved)
        XCTAssertEqual(grade.level, KillerTechnique.beyond)
        XCTAssertEqual(grade.techniqueCounts[KillerTechnique.nakedSingle], 1)
        let puzzle = Puzzle(mode: .killer, givens: givens, solution: p.solution, cages: cages)
        guard let trace = Explainer.trace(puzzle: puzzle) else { return XCTFail("missing trace") }
        XCTAssertEqual(trace.end.values, p.solution)
        XCTAssertEqual(trace.outcome, .invalid)
        XCTAssertFalse(trace.gradedSolved)
        XCTAssertEqual(trace.gradedLevel, grade.level)
        XCTAssertEqual(trace.passCounts, grade.techniqueCounts)
    }

    // MARK: - M-13 / CORE-13: abnormal cage sums are rejected before any arithmetic

    func testAbnormalCageSumsAreRejectedWithoutOverflow() {
        let p: Puzzle = SamplePuzzles.killerFixture
        guard let pair = p.cages.firstIndex(where: { (c: Cage) -> Bool in c.cells.count == 2 }) else {
            XCTFail("fixture has no two-cell cage")
            return
        }
        let cells: [Int] = p.cages[pair].cells
        // Two distinct digits sum to 3...17; everything else (including the Int extremes) is infeasible.
        let badSums: [Int] = [Int.min, Int.min + 1, -1, 0, 2, 18, 45, 46, Int.max]
        // A positive given in the abnormal cage (the CORE-13 overflow path), and the full solution.
        var oneGiven: [UInt8] = [UInt8](repeating: 0, count: 81)
        oneGiven[cells[0]] = p.solution[cells[0]]
        let givenSets: [[UInt8]] = [oneGiven, p.solution]
        for sum in badSums {
            var cages: [Cage] = p.cages
            cages[pair] = Cage(cells: cells, sum: sum)
            for givens in givenSets {
                let r: KillerSolveResult = KillerSolver.solve(cages: cages, givens: givens, nodeCap: 10_000)
                XCTAssertEqual(r.count, 0, "sum \(sum)")
                XCTAssertEqual(r.nodes, 0, "sum \(sum): rejected by the layout, before the search")
                XCTAssertFalse(r.capped, "sum \(sum)")
                let g: Grade = KillerGrader.grade(cages: cages, givens: givens)
                XCTAssertFalse(g.solved, "sum \(sum)")
                XCTAssertEqual(g.level, KillerTechnique.beyond, "sum \(sum)")
            }
            let puzzle = Puzzle(mode: .killer, givens: oneGiven, solution: p.solution, cages: cages)
            XCTAssertFalse(puzzle.validate(), "sum \(sum)")
            guard let t = Explainer.trace(puzzle: puzzle) else {
                XCTFail("sum \(sum): trace is nil")
                continue
            }
            XCTAssertEqual(t.outcome, .invalid, "sum \(sum)")
            XCTAssertTrue(t.steps.isEmpty, "sum \(sum)")
            XCTAssertEqual(t.board(before: 0).values.count, 81, "sum \(sum): replay is safe")
        }
        // One-cell cages: only 1...9.
        guard let single = p.cages.firstIndex(where: { (c: Cage) -> Bool in c.cells.count == 1 }) else {
            XCTFail("fixture has no one-cell cage")
            return
        }
        for sum in [Int.min, 0, 10, Int.max] {
            var cages: [Cage] = p.cages
            cages[single] = Cage(cells: p.cages[single].cells, sum: sum)
            XCTAssertEqual(KillerSolver.solve(cages: cages, givens: p.solution, nodeCap: 10_000).nodes, 0, "sum \(sum)")
            XCTAssertFalse(KillerGrader.grade(cages: cages, givens: p.solution).solved, "sum \(sum)")
        }
    }

    func testDirectReplayAndStepConsumersRejectAbnormalSums() {
        // Explainer's invalid trace drops malformed cages. Supply them directly to the public APIs.
        let p = SamplePuzzles.killerFixture
        var givens = p.givens
        givens[0] = 9
        var candidates = [UInt16](repeating: Board.allDigits, count: 81)
        candidates[0] = 0
        for i in Board.peers[0] { candidates[i] &= ~Board.bit(9) }
        let board = BoardSnapshot(values: givens, candidates: candidates)
        let combo = SolveStep(technique: .cageCombination, variant: .plain, placements: [],
                              eliminations: [CellDigit(cell: 9, digit: 1)], cells: [9],
                              digits: Board.bit(2), houses: [], cages: [0])
        let region = SolveStep(technique: .ruleOf45, variant: .innie, placements: [], eliminations: [],
                               cells: [], digits: 0, houses: [.row(0)])
        XCTAssertEqual(StepEvidence.make(step: combo, board: board, cages: p.cages).cage?.remaining, 2)
        XCTAssertNotNil(StepEvidence.make(step: region, board: board, cages: p.cages).region)
        XCTAssertNotNil(LessonPractice.make(goal: .cageEliminations, step: combo, board: board, cages: p.cages))
        for sum in [Int.min, Int.max] {
            var cages = p.cages
            cages[0] = Cage(cells: [0, 9], sum: sum)
            let trace = SolveTrace(start: board, steps: [], outcome: .invalid, gradedLevel: KillerTechnique.beyond,
                                   gradedSolved: false, passCounts: [], gradedStepCount: 0, end: board, cages: cages)
            XCTAssertEqual(trace.board(before: 0), board)
            XCTAssertNil(KillerExtras.step(board: board, cages: cages))
            XCTAssertNil(StepEvidence.make(step: combo, board: board, cages: cages).cage)
            XCTAssertNil(StepEvidence.make(step: region, board: board, cages: cages).region)
            XCTAssertNil(LessonPractice.make(goal: .cageEliminations, step: combo, board: board, cages: cages))
        }
    }

    // MARK: - M-25: MineBits never holds a cell outside 0...80

    func testMineBitsCannotRepresentCell81() {
        let invalidHigh: UInt64 = ~MineBits.hiMask
        let raw = MineBits(lo: UInt64.max, hi: UInt64.max)
        XCTAssertEqual(raw, MineBits.all)
        XCTAssertEqual(raw.hi & invalidHigh, 0)
        XCTAssertEqual(raw.count, 81)
        XCTAssertEqual(raw.cells.last, 80)
        XCTAssertEqual(MineBits(lo: 0, hi: UInt64(1) << 17), MineBits.empty, "cell 81 is masked away")

        // Every operation stays normalized (`lo` / `hi` are publicly read-only, so these are the only mutations).
        var b = MineBits(cells: [0, 63, 64, 80])
        b.insert(80)
        b.remove(1)
        let results: [MineBits] = [
            b, b.complement, MineBits.empty.complement, b.union(raw), b.symmetricDifference(MineBits.all),
            b.subtracting(MineBits.empty), b.intersection(raw), b.inserting(79), b.removing(80),
        ]
        for r in results {
            XCTAssertEqual(r.hi & invalidHigh, 0)
            XCTAssertTrue(r.cells.allSatisfy { (c: Int) -> Bool in c >= 0 && c < 81 })
            XCTAssertTrue(r.isSubset(of: MineBits.all))
        }
    }
}
