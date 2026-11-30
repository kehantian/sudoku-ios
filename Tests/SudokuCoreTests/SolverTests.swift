import XCTest
import SudokuCore

final class SolverTests: XCTestCase {

    private func g(_ s: String) -> [UInt8] {
        return SamplePuzzles.grid(s)
    }

    func testWikiSolvesUniquely() {
        let r = ClassicSolver.solve(g(SamplePuzzles.wikiPuzzle), limit: 2)
        XCTAssertEqual(r.count, 1)
        XCTAssertFalse(r.capped)
        XCTAssertEqual(r.firstSolution ?? [], g(SamplePuzzles.wikiSolution))
        XCTAssertTrue(ClassicSolver.isUnique(g(SamplePuzzles.wikiPuzzle)))
    }

    func testInkalaSolvesUniquely() {
        let r = ClassicSolver.solve(g(SamplePuzzles.inkalaPuzzle), limit: 2)
        XCTAssertEqual(r.count, 1)
        XCTAssertFalse(r.capped)
        XCTAssertEqual(r.firstSolution ?? [], g(SamplePuzzles.inkalaSolution))
        print("[perf] inkala solver nodes: \(r.nodes)")
    }

    func testMultiHasTwoSolutions() {
        let r = ClassicSolver.solve(g(SamplePuzzles.multiPuzzle), limit: 2)
        XCTAssertEqual(r.count, 2)
        XCTAssertFalse(r.capped)
        XCTAssertFalse(ClassicSolver.isUnique(g(SamplePuzzles.multiPuzzle)))
    }

    func testNoneHasNoSolution() {
        let r = ClassicSolver.solve(g(SamplePuzzles.nonePuzzle), limit: 2)
        XCTAssertEqual(r.count, 0)
        XCTAssertFalse(r.capped)
        XCTAssertNil(r.firstSolution)
    }

    func testDirectRowConflictHasNoSolution() {
        var p = g(SamplePuzzles.wikiPuzzle)
        XCTAssertEqual(p[0], 5)
        p[2] = 5 // r1c3 = 5 duplicates r1c1
        let r = ClassicSolver.solve(p, limit: 2)
        XCTAssertEqual(r.count, 0)
        XCTAssertFalse(r.capped)
    }

    func testMalformedInputHasNoSolution() {
        XCTAssertEqual(ClassicSolver.solve([UInt8](repeating: 0, count: 80)).count, 0)
        var p = g(SamplePuzzles.wikiPuzzle)
        p[3] = 10
        XCTAssertEqual(ClassicSolver.solve(p).count, 0)
    }

    func testNodeCapReportsCapped() {
        let r = ClassicSolver.solve(g(SamplePuzzles.inkalaPuzzle), limit: 2, nodeCap: 10)
        XCTAssertTrue(r.capped)
        XCTAssertEqual(r.count, 0)
    }

    func testSolvedGridCountsOnce() {
        let r = ClassicSolver.solve(g(SamplePuzzles.wikiSolution), limit: 2)
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r.nodes, 1)
    }

    func testLimitOneStopsAtFirstSolution() {
        let r = ClassicSolver.solve([UInt8](repeating: 0, count: 81), limit: 1)
        XCTAssertEqual(r.count, 1)
        XCTAssertFalse(r.capped)
        XCTAssertTrue(Puzzle.isValidSolution(r.firstSolution ?? []))
    }

    func testGridFillerGolden() {
        let grid = GridFiller.fill(SplitMix64(seed: 0x82B8_8646_D893_744D))
        let expected = "831624579725139846649578123576243981192786354483951267958367412217495638364812795"
        XCTAssertEqual(grid, g(expected))
    }

    func testGridFillerProducesValidGrids() {
        var seen = Set<[UInt8]>()
        for n in 0..<50 {
            let grid = GridFiller.fill(SplitMix64(seed: UInt64(n) &* 0x9E37_79B9 &+ 17))
            XCTAssertTrue(Puzzle.isValidSolution(grid), "grid \(n) invalid")
            seen.insert(grid)
        }
        XCTAssertEqual(seen.count, 50)
    }

    func testGridFillerIsDeterministic() {
        let a = GridFiller.fill(SplitMix64(seed: 12_345))
        let b = GridFiller.fill(SplitMix64(seed: 12_345))
        XCTAssertEqual(a, b)
    }

    func testPuzzleValidation() {
        let wiki = SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution)
        XCTAssertTrue(wiki.validate())
        XCTAssertEqual(wiki.clueCount, 30)
        XCTAssertEqual(wiki.cageIndexByCell(), [])

        var badSolution = g(SamplePuzzles.wikiSolution)
        badSolution.swapAt(0, 1)
        XCTAssertFalse(Puzzle(mode: .classic, givens: g(SamplePuzzles.wikiPuzzle), solution: badSolution).validate())

        var badGivens = g(SamplePuzzles.wikiPuzzle)
        badGivens[2] = 1 // solution has 4 there
        XCTAssertFalse(Puzzle(mode: .classic, givens: badGivens, solution: g(SamplePuzzles.wikiSolution)).validate())

        XCTAssertFalse(Puzzle(mode: .classic, givens: [0], solution: g(SamplePuzzles.wikiSolution)).validate())
    }

    func testDifficultyKeys() {
        XCTAssertEqual(Difficulty.preset(.easy).key, "easy")
        XCTAssertEqual(Difficulty.preset(.expert).key, "expert")
        XCTAssertEqual(Difficulty.customClassic(ClassicCustom()).key, "custom-c32-t3")
        XCTAssertEqual(Difficulty.customKiller(KillerCustom()).key, "custom-m4-g0")
        XCTAssertEqual(Difficulty.customClassic(ClassicCustom(clues: 99, maxTechnique: 0)).key, "custom-c50-t1")
        XCTAssertEqual(Difficulty.customKiller(KillerCustom(maxCageSize: 1, givens: 40)).key, "custom-m2-g20")
        XCTAssertEqual(Difficulty.preset(.hard).preset, .hard)
        XCTAssertNil(Difficulty.customKiller(KillerCustom()).preset)
    }
}
