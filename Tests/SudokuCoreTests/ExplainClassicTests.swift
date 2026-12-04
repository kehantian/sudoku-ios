import Foundation
import XCTest
import SudokuCore

/// Classic tier-1 explanations (teach E1, PLAN-teach §3.1, §2.5, §6.1).
///
/// Exact shapes asserted below (first pointing on g3, first claiming on g4, first naked pair on g4, first hidden
/// triple on g5, first hidden pair and the X-Wing on g6) were taken from a line-by-line port of the engine
/// (orch scratch/e1/port.py). The fixtures contain no naked triple; that shape is checked generically when it occurs
/// (and by the census on the shipped levels).
final class ExplainClassicTests: XCTestCase {

    // MARK: - Fixtures

    private struct Fixture {
        let name: String
        let puzzle: Puzzle
        /// Classic grade level (ClassicGraderTests).
        let level: Int
    }

    private static func make(_ name: String, _ puzzle: String, _ solution: String, _ level: Int) -> Fixture {
        return Fixture(name: name, puzzle: SamplePuzzles.classic(puzzle: puzzle, solution: solution), level: level)
    }

    /// g1...g6 and wiki: all solved by tier 1.
    private static let solvable: [Fixture] = [
        ExplainClassicTests.make("wiki", SamplePuzzles.wikiPuzzle, SamplePuzzles.wikiSolution, 1),
        ExplainClassicTests.make("g1", SamplePuzzles.g1Puzzle, SamplePuzzles.s1, 1),
        ExplainClassicTests.make("g2", SamplePuzzles.g2Puzzle, SamplePuzzles.s1, 2),
        ExplainClassicTests.make("g3", SamplePuzzles.g3Puzzle, SamplePuzzles.s1, 3),
        ExplainClassicTests.make("g4", SamplePuzzles.g4Puzzle, SamplePuzzles.g4Solution, 4),
        ExplainClassicTests.make("g5", SamplePuzzles.g5Puzzle, SamplePuzzles.g5Solution, 5),
        ExplainClassicTests.make("g6", SamplePuzzles.g6Puzzle, SamplePuzzles.g6Solution, 6),
    ]

    private static let inkala: Fixture = ExplainClassicTests.make("inkala", SamplePuzzles.inkalaPuzzle, SamplePuzzles.inkalaSolution, 7)
    /// Two solutions; the wiki solution is one of them.
    private static let multi: Fixture = ExplainClassicTests.make("multi", SamplePuzzles.multiPuzzle, SamplePuzzles.wikiSolution, 7)
    /// No solution; the attached wiki solution is a placeholder (it contradicts a given).
    private static let noSolution: Fixture = ExplainClassicTests.make("none", SamplePuzzles.nonePuzzle, SamplePuzzles.wikiSolution, 7)

    private static func fixture(_ name: String) -> Fixture {
        for f in solvable where f.name == name {
            return f
        }
        return inkala
    }

    private func trace(_ f: Fixture, file: StaticString = #filePath, line: UInt = #line) -> SolveTrace? {
        // Inkala goes through tiers 2-3 since teach E2 (seconds, not milliseconds): one shared trace per process.
        let t: SolveTrace? = f.name == "inkala" ? ExplainFixtures.inkalaTrace : Explainer.trace(puzzle: f.puzzle)
        if t == nil { XCTFail("\(f.name): trace is nil without cancellation", file: file, line: line) }
        return t
    }

    private func steps(_ t: SolveTrace, _ technique: Technique, _ variant: StepVariant) -> [SolveStep] {
        return t.steps.filter { (s: SolveStep) -> Bool in s.technique == technique && s.variant == variant }
    }

    private func emptyCount(_ values: [UInt8]) -> Int {
        return values.filter { (v: UInt8) -> Bool in v == 0 }.count
    }

    private func placementCount(_ t: SolveTrace) -> Int {
        return t.steps.filter { (s: SolveStep) -> Bool in !s.placements.isEmpty }.count
    }

    private func cd(_ cell: Int, _ digit: UInt8) -> CellDigit {
        return CellDigit(cell: cell, digit: digit)
    }

    private func mask(_ digits: [UInt8]) -> UInt16 {
        var m: UInt16 = 0
        for d in digits {
            m |= UInt16(1) << UInt16(d - 1)
        }
        return m
    }

    // MARK: - Tests

    func testTraceSolvesG1ToG6AndWiki() {
        for f in ExplainClassicTests.solvable {
            guard let t = trace(f) else { continue }
            XCTAssertEqual(t.outcome, .solved, f.name)
            XCTAssertTrue(t.gradedSolved, f.name)
            XCTAssertEqual(t.gradedLevel, f.level, f.name)
            XCTAssertEqual(t.start.values, f.puzzle.givens, f.name)
            XCTAssertEqual(t.end.values, f.puzzle.solution, f.name)
            XCTAssertEqual(t.board(before: t.steps.count).values, f.puzzle.solution, f.name)
            XCTAssertEqual(placementCount(t), emptyCount(f.puzzle.givens), f.name)
            XCTAssertEqual(t.gradedStepCount, t.steps.count, f.name)
            XCTAssertTrue(t.cages.isEmpty, f.name)
            for s in t.steps {
                XCTAssertTrue(s.technique.isGraded && s.technique.classicLevel != nil, f.name)
                XCTAssertLessThanOrEqual(s.technique.classicLevel ?? 99, f.level, f.name)
            }
            print("[explain] classic \(f.name): \(t.steps.count) steps, level \(t.gradedLevel), passes \(t.passCounts)")
        }
    }

    func testTraceLevelAndPassCountsEqualGrade() {
        var all: [Fixture] = ExplainClassicTests.solvable
        all.append(ExplainClassicTests.inkala)
        all.append(ExplainClassicTests.multi)
        all.append(ExplainClassicTests.noSolution)
        for f in all {
            guard let t = trace(f) else { continue }
            let g: Grade = ClassicGrader.grade(f.puzzle.givens)
            XCTAssertEqual(t.gradedLevel, g.level, f.name)
            XCTAssertEqual(t.gradedSolved, g.solved, f.name)
            XCTAssertEqual(t.passCounts, g.techniqueCounts, f.name)
            XCTAssertEqual(t.passCounts.count, 8, f.name)
            // Since teach E2 tiers 2-3 finish stuck puzzles: the frozen grade, not the outcome, matches `grade`.
            XCTAssertEqual(t.outcome == .solved && t.gradedStepCount == t.steps.count, g.solved, f.name)
            let graded: [SolveStep] = Array(t.steps.prefix(t.gradedStepCount))
            for level in 1...6 {
                let n: Int = graded.filter { (s: SolveStep) -> Bool in s.technique.classicLevel == level }.count
                XCTAssertGreaterThanOrEqual(n, t.passCounts[level], "\(f.name) level \(level): a pass records >= 1 step")
                XCTAssertEqual(n > 0, t.passCounts[level] > 0, "\(f.name) level \(level)")
            }
        }
        guard let ink = trace(ExplainClassicTests.inkala), let multi = trace(ExplainClassicTests.multi),
              let unsolvable = trace(ExplainClassicTests.noSolution) else { return }
        // Teach E2: tier 1 is stuck at once on inkala and after 21 steps on multi; tiers 2-3 then reach the attached
        // solution. The puzzle without a solution still ends invalid.
        XCTAssertEqual(ink.outcome, .solved)
        XCTAssertEqual(ink.gradedLevel, 7)
        XCTAssertFalse(ink.gradedSolved)
        XCTAssertEqual(ink.gradedStepCount, 0)
        XCTAssertEqual(ink.end.values, ExplainClassicTests.inkala.puzzle.solution)
        XCTAssertEqual(multi.outcome, .solved)
        XCTAssertEqual(multi.gradedStepCount, 21)
        XCTAssertEqual(multi.end.values, ExplainClassicTests.multi.puzzle.solution)
        XCTAssertNotEqual(unsolvable.outcome, .solved)
    }

    func testGradeUnchangedWithRecorder() {
        var all: [Fixture] = ExplainClassicTests.solvable
        all.append(ExplainClassicTests.inkala)
        for f in all {
            let before: Grade = ClassicGrader.grade(f.puzzle.givens)
            let beforeRestricted: Grade = ClassicGrader.grade(f.puzzle.givens, maxLevel: 3)
            _ = Explainer.trace(puzzle: f.puzzle)
            let after: Grade = ClassicGrader.grade(f.puzzle.givens)
            XCTAssertEqual(before, after, f.name)
            XCTAssertEqual(beforeRestricted, ClassicGrader.grade(f.puzzle.givens, maxLevel: 3), f.name)
            XCTAssertEqual(after.level, f.level, f.name)
        }
        // Shipped levels 1...5 of every classic preset: the generator's stored grade (computed with the recorder
        // compiled in, but off) equals a fresh grade and the trace's frozen grade.
        XCTAssertEqual(LevelCorpus.missing, [])
        for preset in LevelCorpus.presets {
            for level in 1...5 {
                guard let e = LevelCorpus.entry(mode: .classic, preset: preset, level: level) else {
                    XCTFail("classic/\(preset.rawValue)/\(level) missing")
                    continue
                }
                let label: String = "classic/\(preset.rawValue)/\(level)"
                XCTAssertEqual(ClassicGrader.grade(e.puzzle.givens), e.grade, label)
                guard let t = Explainer.trace(puzzle: e.puzzle) else {
                    XCTFail(label)
                    continue
                }
                XCTAssertEqual(t.gradedLevel, e.grade.level, label)
                XCTAssertEqual(t.gradedSolved, e.grade.solved, label)
                XCTAssertEqual(t.passCounts, e.grade.techniqueCounts, label)
            }
        }
    }

    func testEveryStepIsSoundAndConforms() {
        var all: [Fixture] = ExplainClassicTests.solvable
        all.append(ExplainClassicTests.inkala)
        all.append(ExplainClassicTests.multi)
        for f in all {
            guard let t = trace(f) else { continue }
            let problems: [String] = StepChecker.problems(t, solution: f.puzzle.solution)
            XCTAssertEqual(problems, [], f.name)
        }
        if let t = trace(ExplainClassicTests.noSolution) {
            XCTAssertEqual(StepChecker.problems(t, solution: nil), [], "none")
        }
        // The checker itself rejects a corrupted step.
        guard let g6 = trace(ExplainClassicTests.fixture("g6")),
              let k = g6.firstIndex(of: .xWing) else {
            XCTFail("g6 has no X-Wing step")
            return
        }
        var bad: [SolveStep] = g6.steps
        let s: SolveStep = bad[k]
        bad[k] = SolveStep(technique: s.technique, variant: s.variant, placements: s.placements,
                           eliminations: Array(s.eliminations.dropLast()), cells: s.cells, digits: s.digits,
                           houses: s.houses)
        let corrupted = SolveTrace(start: g6.start, steps: bad, outcome: g6.outcome, gradedLevel: g6.gradedLevel,
                                   gradedSolved: g6.gradedSolved, passCounts: g6.passCounts,
                                   gradedStepCount: g6.gradedStepCount, end: g6.end)
        let solution: [UInt8] = ExplainClassicTests.fixture("g6").puzzle.solution
        XCTAssertFalse(StepChecker.problems(corrupted, solution: solution).isEmpty)
    }

    func testNakedSingleShape() {
        for name in ["wiki", "g1"] {
            let f: Fixture = ExplainClassicTests.fixture(name)
            guard let t = trace(f) else { continue }
            XCTAssertFalse(t.steps.isEmpty, name)
            for (n, s) in t.steps.enumerated() {
                XCTAssertEqual(s.technique, .nakedSingle, "\(name) step \(n): level-1 puzzle")
                XCTAssertEqual(s.variant, .plain)
                XCTAssertEqual(s.placements.count, 1)
                XCTAssertTrue(s.eliminations.isEmpty)
                guard let p = s.placements.first else { continue }
                let c: Int = p.cell
                XCTAssertEqual(s.cells, [c])
                XCTAssertEqual(s.digits, mask([p.digit]))
                let houses: [House] = [.row(c / 9), .column(c % 9), .box((c / 27) * 3 + (c % 9) / 3)]
                XCTAssertEqual(s.houses, houses)
                XCTAssertEqual(p.digit, f.puzzle.solution[c])
                XCTAssertEqual(t.board(before: n).candidates[c], mask([p.digit]), "\(name) step \(n)")
            }
        }
    }

    func testHiddenSingleShape() {
        let f: Fixture = ExplainClassicTests.fixture("g2")
        guard let t = trace(f) else { return }
        guard let first = t.firstIndex(of: .hiddenSingle) else {
            XCTFail("g2 has no hidden single")
            return
        }
        // The first hidden single of a pass comes after naked singles found nothing: its cell has more candidates.
        let s0: SolveStep = t.steps[first]
        if let p0 = s0.placements.first {
            XCTAssertGreaterThanOrEqual(t.board(before: first).candidates[p0.cell].nonzeroBitCount, 2)
        }
        let hidden: [SolveStep] = steps(t, .hiddenSingle, .plain)
        XCTAssertEqual(hidden.count, t.counts[.hiddenSingle] ?? 0)
        for s in hidden {
            XCTAssertEqual(s.placements.count, 1)
            XCTAssertTrue(s.eliminations.isEmpty)
            XCTAssertEqual(s.houses.count, 1)
            guard let p = s.placements.first, let h = s.houses.first else { continue }
            XCTAssertTrue(h.cells.contains(p.cell))
            XCTAssertEqual(s.cells, [p.cell])
            XCTAssertEqual(s.digits, mask([p.digit]))
            XCTAssertEqual(p.digit, f.puzzle.solution[p.cell])
        }
    }

    func testLockedPointingAndClaimingShapes() {
        guard let g3 = trace(ExplainClassicTests.fixture("g3")),
              let g4 = trace(ExplainClassicTests.fixture("g4")) else { return }
        let pointing: [SolveStep] = steps(g3, .lockedCandidates, .pointing)
        guard let p = pointing.first else {
            XCTFail("g3 has no pointing step")
            return
        }
        XCTAssertEqual(p.cells, [29, 47])
        XCTAssertEqual(p.digits, mask([6]))
        XCTAssertEqual(p.houses, [.box(3), .column(2)] as [House])
        XCTAssertEqual(p.eliminations, [cd(74, 6)])
        XCTAssertTrue(p.placements.isEmpty)
        guard let c = steps(g4, .lockedCandidates, .claiming).first else {
            XCTFail("g4 has no claiming step")
            return
        }
        XCTAssertEqual(c.cells, [3, 21])
        XCTAssertEqual(c.digits, mask([4]))
        XCTAssertEqual(c.houses, [.column(3), .box(1)] as [House])
        XCTAssertEqual(c.eliminations, [cd(4, 4), cd(22, 4)])
        // Generic shape over g3...g6.
        for name in ["g3", "g4", "g5", "g6"] {
            guard let t = trace(ExplainClassicTests.fixture(name)) else { continue }
            for s in t.steps where s.technique == .lockedCandidates {
                XCTAssertEqual(s.houses.count, 2, name)
                guard s.houses.count == 2 else { continue }
                let primary: [Int] = s.houses[0].cells
                let secondary: [Int] = s.houses[1].cells
                if case .box = s.houses[0] {
                    XCTAssertEqual(s.variant, .pointing, name)
                } else {
                    XCTAssertEqual(s.variant, .claiming, name)
                }
                XCTAssertGreaterThanOrEqual(s.cells.count, 2, name)
                for i in s.cells {
                    XCTAssertTrue(primary.contains(i) && secondary.contains(i), name)
                }
                XCTAssertFalse(s.eliminations.isEmpty, name)
                for e in s.eliminations {
                    XCTAssertTrue(secondary.contains(e.cell) && !primary.contains(e.cell), name)
                    XCTAssertEqual(mask([e.digit]), s.digits, name)
                }
            }
        }
    }

    func testPairAndTripleShapes() {
        guard let g4 = trace(ExplainClassicTests.fixture("g4")),
              let g5 = trace(ExplainClassicTests.fixture("g5")),
              let g6 = trace(ExplainClassicTests.fixture("g6")) else { return }
        if let s = steps(g4, .pair, .naked).first {
            XCTAssertEqual(s.cells, [60, 62])
            XCTAssertEqual(s.digits, mask([3, 4]))
            XCTAssertEqual(s.houses, [.row(6)] as [House])
            XCTAssertEqual(s.eliminations, [cd(56, 3), cd(58, 3), cd(58, 4), cd(59, 4)])
        } else {
            XCTFail("g4 has no naked pair")
        }
        if let s = steps(g5, .triple, .hidden).first {
            XCTAssertEqual(s.cells, [23, 25, 26])
            XCTAssertEqual(s.digits, mask([1, 6, 7]))
            XCTAssertEqual(s.houses, [.row(2)] as [House])
            XCTAssertEqual(s.eliminations, [cd(23, 8), cd(23, 9), cd(25, 8), cd(26, 8), cd(26, 9)])
        } else {
            XCTFail("g5 has no hidden triple")
        }
        if let s = steps(g6, .pair, .hidden).first {
            XCTAssertEqual(s.cells, [0, 8])
            XCTAssertEqual(s.digits, mask([4, 5]))
            XCTAssertEqual(s.houses, [.row(0)] as [House])
            XCTAssertEqual(s.eliminations, [cd(0, 7)])
        } else {
            XCTFail("g6 has no hidden pair")
        }
        // Generic shape over g4...g6 (a naked triple is checked here if one ever appears).
        for t in [g4, g5, g6] {
            for s in t.steps where s.technique == .pair || s.technique == .triple {
                let k: Int = s.technique == .pair ? 2 : 3
                XCTAssertTrue(s.variant == .naked || s.variant == .hidden)
                XCTAssertEqual(s.cells.count, k)
                XCTAssertEqual(s.digits.nonzeroBitCount, k)
                XCTAssertEqual(s.houses.count, 1)
                XCTAssertTrue(s.placements.isEmpty)
                XCTAssertFalse(s.eliminations.isEmpty)
                guard let h = s.houses.first else { continue }
                for i in s.cells {
                    XCTAssertTrue(h.cells.contains(i))
                }
                for e in s.eliminations {
                    let inDigits: Bool = s.digits & mask([e.digit]) != 0
                    if s.variant == .naked {
                        XCTAssertTrue(inDigits && !s.cells.contains(e.cell) && h.cells.contains(e.cell))
                    } else {
                        XCTAssertTrue(!inDigits && s.cells.contains(e.cell))
                    }
                }
            }
        }
    }

    func testXWingShapeOnG6() {
        let f: Fixture = ExplainClassicTests.fixture("g6")
        guard let t = trace(f) else { return }
        let wings: [SolveStep] = steps(t, .xWing, .plain)
        XCTAssertEqual(wings.count, t.counts[.xWing] ?? 0)
        guard let s = wings.first else {
            XCTFail("g6 has no X-Wing step")
            return
        }
        XCTAssertEqual(s.cells, [23, 26, 32, 35])
        XCTAssertEqual(s.digits, mask([1]))
        XCTAssertEqual(s.houses, [.row(2), .row(3), .column(5), .column(8)] as [House])
        XCTAssertEqual(s.eliminations, [cd(41, 1), cd(44, 1), cd(68, 1)])
        XCTAssertTrue(s.placements.isEmpty)
        for e in s.eliminations {
            XCTAssertNotEqual(f.puzzle.solution[e.cell], e.digit)
        }
    }

    func testBoardBeforeMatchesReplay() {
        var all: [Fixture] = ExplainClassicTests.solvable
        all.append(ExplainClassicTests.inkala)
        all.append(ExplainClassicTests.multi)
        for f in all {
            guard let t = trace(f) else { continue }
            let mine: [BoardSnapshot] = StepChecker.replay(t)
            XCTAssertEqual(mine.count, t.steps.count + 1, f.name)
            for i in 0...t.steps.count where i < mine.count {
                XCTAssertEqual(t.board(before: i), mine[i], "\(f.name) board before \(i)")
            }
            XCTAssertEqual(t.board(before: 0), t.start, f.name)
            XCTAssertEqual(t.board(before: -3), t.start, f.name)
            XCTAssertEqual(t.board(before: t.steps.count), t.end, f.name)
            XCTAssertEqual(t.board(before: t.steps.count + 5), t.end, f.name)
            checkNavigation(t, name: f.name)
        }
    }

    private func checkNavigation(_ t: SolveTrace, name: String) {
        for i in -1..<t.steps.count {
            let next: Int? = t.nextPlacement(after: i)
            var expected: Int? = nil
            var j: Int = i + 1
            while j < t.steps.count {
                if !t.steps[j].placements.isEmpty {
                    expected = j
                    break
                }
                j += 1
            }
            XCTAssertEqual(next, expected, "\(name) nextPlacement(after: \(i))")
        }
        var total: Int = 0
        for technique in Technique.allCases {
            let n: Int = t.counts[technique] ?? 0
            total += n
            let first: Int? = t.steps.firstIndex { (s: SolveStep) -> Bool in s.technique == technique }
            XCTAssertEqual(t.firstIndex(of: technique), first, "\(name) \(technique)")
            XCTAssertEqual(n > 0, first != nil, "\(name) \(technique)")
        }
        XCTAssertEqual(total, t.steps.count, name)
    }

    func testTraceFromPartialBoard() {
        let f: Fixture = ExplainClassicTests.fixture("g5")
        guard let full = trace(f) else { return }
        // The player has 20 correct digits of the explanation, one wrong digit, and a digit over a given.
        var values: [UInt8] = f.puzzle.givens
        var expected: [UInt8] = f.puzzle.givens
        var placed: Int = 0
        for s in full.steps {
            guard let p = s.placements.first, placed < 20 else { continue }
            values[p.cell] = p.digit
            expected[p.cell] = p.digit
            placed += 1
        }
        guard let wrongCell = values.firstIndex(of: 0),
              let givenCell = f.puzzle.givens.firstIndex(where: { (v: UInt8) -> Bool in v != 0 }) else {
            XCTFail("g5 board")
            return
        }
        values[wrongCell] = f.puzzle.solution[wrongCell] % 9 + 1
        values[givenCell] = f.puzzle.givens[givenCell] % 9 + 1
        XCTAssertEqual(Explainer.check(values, puzzle: f.puzzle), .wrong(cells: [givenCell, wrongCell].sorted()))
        guard let t = Explainer.trace(puzzle: f.puzzle, from: values) else {
            XCTFail("trace from board is nil")
            return
        }
        XCTAssertEqual(t.start.values, expected)
        XCTAssertEqual(t.start.values[wrongCell], 0)
        XCTAssertEqual(t.start.values[givenCell], f.puzzle.givens[givenCell])
        XCTAssertEqual(t.outcome, .solved)
        XCTAssertEqual(t.end.values, f.puzzle.solution)
        XCTAssertEqual(placementCount(t), emptyCount(expected))
        let g: Grade = ClassicGrader.grade(expected)
        XCTAssertEqual(t.gradedLevel, g.level)
        XCTAssertEqual(t.gradedSolved, g.solved)
        XCTAssertEqual(t.passCounts, g.techniqueCounts)
        XCTAssertEqual(StepChecker.problems(t, solution: f.puzzle.solution), [])
        // Wrong digits zeroed by the caller give the same trace.
        var zeroed: [UInt8] = values
        zeroed[wrongCell] = 0
        XCTAssertEqual(Explainer.trace(puzzle: f.puzzle, from: zeroed), t)
        // "From the givens": nil, the givens and an empty player board are the same start.
        let fromGivens: SolveTrace? = Explainer.trace(puzzle: f.puzzle, from: f.puzzle.givens)
        XCTAssertEqual(fromGivens, full)
        XCTAssertEqual(Explainer.trace(puzzle: f.puzzle, from: [UInt8](repeating: 0, count: 81)), full)
        // A finished board: no steps, level 0.
        guard let done = Explainer.trace(puzzle: f.puzzle, from: f.puzzle.solution) else {
            XCTFail("trace of a full board is nil")
            return
        }
        XCTAssertTrue(done.steps.isEmpty)
        XCTAssertEqual(done.outcome, .solved)
        XCTAssertEqual(done.gradedLevel, 0)
        XCTAssertTrue(done.gradedSolved)
        // A board that is not 81 cells.
        guard let short = Explainer.trace(puzzle: f.puzzle, from: [1, 2, 3]) else {
            XCTFail("short board trace is nil")
            return
        }
        XCTAssertEqual(short.outcome, .invalid)
        XCTAssertTrue(short.steps.isEmpty)
    }

    func testCheckReportsWrongCells() {
        let f: Fixture = ExplainClassicTests.fixture("g5")
        let solution: [UInt8] = f.puzzle.solution
        XCTAssertEqual(Explainer.check(f.puzzle.givens, puzzle: f.puzzle), .ok)
        XCTAssertEqual(Explainer.check(solution, puzzle: f.puzzle), .ok)
        XCTAssertEqual(Explainer.check([UInt8](repeating: 0, count: 81), puzzle: f.puzzle), .ok)
        var values: [UInt8] = f.puzzle.givens
        values[40] = solution[40] % 9 + 1
        values[3] = solution[3] % 9 + 1
        values[80] = solution[80]
        XCTAssertEqual(Explainer.check(values, puzzle: f.puzzle), .wrong(cells: [3, 40]))
        // Only the cells present are compared.
        XCTAssertEqual(Explainer.check(Array(values.prefix(10)), puzzle: f.puzzle), .wrong(cells: [3]))
        XCTAssertEqual(Explainer.check([], puzzle: f.puzzle), .ok)
    }

    func testCancellationReturnsNil() {
        let f: Fixture = ExplainClassicTests.fixture("g6")
        XCTAssertNil(Explainer.trace(puzzle: f.puzzle, isCancelled: { () -> Bool in true }))
        var calls: Int = 0
        let later: () -> Bool = { () -> Bool in
            calls += 1
            return calls > 3
        }
        XCTAssertNil(Explainer.trace(puzzle: f.puzzle, isCancelled: later))
        XCTAssertGreaterThan(calls, 3)
        let never: SolveTrace? = Explainer.trace(puzzle: f.puzzle, isCancelled: { () -> Bool in false })
        XCTAssertNotNil(never)
        XCTAssertEqual(never, Explainer.trace(puzzle: f.puzzle))
    }

    func testTechniqueCatalogue() {
        let raw: [String] = Technique.allCases.map { (t: Technique) -> String in t.rawValue }
        XCTAssertEqual(raw, ["nakedSingle", "hiddenSingle", "lockedCandidates", "pair", "triple", "xWing",
                             "cageCombination", "ruleOf45", "cageEnumeration", "ruleOf45Multi", "ruleOf45Pair", "cageLock",
                             "cageClash", "trial", "reveal"])
        let classic: [Int] = Technique.allCases.compactMap { (t: Technique) -> Int? in t.classicLevel }
        XCTAssertEqual(classic, [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(Technique.nakedSingle.classicLevel, ClassicTechnique.nakedSingle)
        XCTAssertEqual(Technique.hiddenSingle.classicLevel, ClassicTechnique.hiddenSingle)
        XCTAssertEqual(Technique.lockedCandidates.classicLevel, ClassicTechnique.lockedCandidates)
        XCTAssertEqual(Technique.pair.classicLevel, ClassicTechnique.pairs)
        XCTAssertEqual(Technique.triple.classicLevel, ClassicTechnique.triples)
        XCTAssertEqual(Technique.xWing.classicLevel, ClassicTechnique.xWing)
        XCTAssertEqual(Technique.nakedSingle.killerLevel, KillerTechnique.nakedSingle)
        XCTAssertEqual(Technique.hiddenSingle.killerLevel, KillerTechnique.hiddenSingle)
        XCTAssertEqual(Technique.lockedCandidates.killerLevel, KillerTechnique.lockedCandidates)
        XCTAssertEqual(Technique.pair.killerLevel, KillerTechnique.pairs)
        XCTAssertEqual(Technique.triple.killerLevel, KillerTechnique.triples)
        XCTAssertNil(Technique.xWing.killerLevel)
        XCTAssertEqual(Technique.cageCombination.killerLevel, KillerTechnique.cageCombination)
        XCTAssertEqual(Technique.ruleOf45.killerLevel, KillerTechnique.ruleOf45)
        XCTAssertEqual(Technique.cageEnumeration.killerLevel, KillerTechnique.cageEnumeration)
        XCTAssertEqual(Technique.ruleOf45Multi.killerLevel, KillerTechnique.ruleOf45Multi)
        let killerOnly: [Technique] = Technique.allCases.filter { (t: Technique) -> Bool in t.isKillerOnly }
        XCTAssertEqual(killerOnly, [.cageCombination, .ruleOf45, .cageEnumeration, .ruleOf45Multi, .ruleOf45Pair,
                                    .cageLock, .cageClash])
        for t in killerOnly {
            XCTAssertNil(t.classicLevel)
        }
        let ungraded: [Technique] = Technique.allCases.filter { (t: Technique) -> Bool in !t.isGraded }
        // Teach E6: the three explain-only killer techniques are ungraded and killer-only.
        XCTAssertEqual(ungraded, [.ruleOf45Pair, .cageLock, .cageClash, .trial, .reveal])
        for t in ungraded {
            XCTAssertNil(t.classicLevel)
            XCTAssertNil(t.killerLevel)
            XCTAssertEqual(t.isKillerOnly, t != .trial && t != .reveal)
        }
        // Codable as its raw value.
        do {
            let data: Data = try JSONEncoder().encode(Technique.allCases)
            let back: [Technique] = try JSONDecoder().decode([Technique].self, from: data)
            XCTAssertEqual(back, Technique.allCases)
            let one: Data = try JSONEncoder().encode([Technique.xWing])
            XCTAssertEqual(String(data: one, encoding: .utf8), "[\"xWing\"]")
        } catch {
            XCTFail("Technique coding: \(error)")
        }
        // A killer puzzle whose cages do not partition the grid (here: none) is invalid, as `KillerGrader.grade`
        // gives level 6 (teach E2; E1 returned an empty placeholder for every killer puzzle).
        let killer = Puzzle(mode: .killer, givens: [UInt8](repeating: 0, count: 81),
                            solution: SamplePuzzles.grid(SamplePuzzles.killerSolution), cages: [])
        guard let k = Explainer.trace(puzzle: killer) else {
            XCTFail("killer trace without cages is nil")
            return
        }
        XCTAssertTrue(k.steps.isEmpty)
        XCTAssertEqual(k.outcome, .invalid)
        XCTAssertEqual(k.gradedLevel, KillerTechnique.beyond)
        XCTAssertEqual(k.passCounts, [Int](repeating: 0, count: 7))
    }
}
