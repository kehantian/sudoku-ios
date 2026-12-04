import Foundation
import XCTest
import SudokuCore

/// Teach E6: the three explain-only killer techniques (COPY-E5-E6-FINAL §5). Hand-built minimal positions (one per
/// technique and form, the board of FINAL's filled example; orch scratch/e6/handbuilt.py), the `killerExtras` gate on
/// the pinned `killerTrial` trace, and real steps of the lesson fixtures. `StepChecker` (StepCheckerE6.swift)
/// re-derives every step independently.
final class KillerExtrasTests: XCTestCase {

    private typealias F = ExplainFixtures

    /// Solution grid used for the filled cells of the hand-built boards (the killer fixture's).
    private static let sol: [UInt8] = SamplePuzzles.grid(SamplePuzzles.killerSolution)

    private static func mask(_ digits: [UInt8]) -> UInt16 {
        var m: UInt16 = 0
        for d in digits {
            m |= UInt16(1) << UInt16(d - 1)
        }
        return m
    }

    /// `multi` cages plus a one-cell cage for every other cell (sum = its solution digit), sorted by first cell; the
    /// cells of `empty` are empty with those candidates, every other cell holds its solution digit.
    private static func board(_ multi: [Cage], empty: [Int: UInt16]) -> (board: BoardSnapshot, cages: [Cage]) {
        var covered: Set<Int> = []
        var cages: [Cage] = []
        for cage in multi {
            cages.append(Cage(cells: cage.cells.sorted(), sum: cage.sum))
            covered.formUnion(cage.cells)
        }
        for c in 0..<81 where !covered.contains(c) {
            cages.append(Cage(cells: [c], sum: Int(sol[c])))
        }
        cages.sort { (a: Cage, b: Cage) -> Bool in a.cells[0] < b.cells[0] }
        var values: [UInt8] = []
        var cands: [UInt16] = []
        for c in 0..<81 {
            if let m = empty[c] {
                values.append(0)
                cands.append(m)
            } else {
                values.append(sol[c])
                cands.append(0)
            }
        }
        return (BoardSnapshot(values: values, candidates: cands), cages)
    }

    private static func index(of cells: [Int], in cages: [Cage]) -> Int {
        return cages.firstIndex { (c: Cage) -> Bool in c.cells == cells.sorted() } ?? -1
    }

    private func check(_ step: SolveStep, _ b: BoardSnapshot, _ cages: [Cage], file: StaticString = #filePath,
                       line: UInt = #line) {
        let state = StepChecker.State(values: b.values, candidates: b.candidates)
        XCTAssertEqual(StepChecker.checkStep(step, state: state, layout: StepChecker.Layout(cages)), [],
                       file: file, line: line)
    }

    private static let all: UInt16 = 0x1FF

    // MARK: - Hand-built positions (FINAL §5 filled examples)

    /// 第 4 行: cages 14, 9, 8 inside; r4c5 {3,4,5,6,8} and r4c9 {6,7,8,9} make 14 = 6+8 or 5+9 → 3, 4 and 7 go.
    func testPairOf45SumHandBuilt() {
        let multi: [Cage] = [Cage(cells: [27, 28], sum: 14), Cage(cells: [29, 30], sum: 9),
                             Cage(cells: [32, 33, 34], sum: 8), Cage(cells: [31, 40], sum: 10),
                             Cage(cells: [35, 44], sum: 12)]
        let a = KillerExtrasTests.all
        let empty: [Int: UInt16] = [27: a, 28: a, 29: a, 30: a, 32: a, 33: a, 34: a,
                                    31: KillerExtrasTests.mask([3, 4, 5, 6, 8]), 35: KillerExtrasTests.mask([6, 7, 8, 9])]
        let (b, cages) = KillerExtrasTests.board(multi, empty: empty)
        guard let s = KillerExtras.pairOf45(board: b, cages: cages) else {
            XCTFail("no 45 pair step")
            return
        }
        XCTAssertEqual(s.technique, .ruleOf45Pair)
        XCTAssertEqual(s.variant, .innie)
        XCTAssertEqual(s.cells, [31, 35])
        XCTAssertEqual(s.houses, [House.row(3)])
        let inside: [Int] = [KillerExtrasTests.index(of: [27, 28], in: cages),
                             KillerExtrasTests.index(of: [29, 30], in: cages),
                             KillerExtrasTests.index(of: [32, 33, 34], in: cages)]
        XCTAssertEqual(s.cages, inside)
        XCTAssertEqual(s.eliminations, [F.cd(31, 3), F.cd(31, 4), F.cd(35, 7)])
        XCTAssertEqual(s.sum, SumFacts(target: 45, known: 31, emptyCells: 2, combos: [160, 272]))
        XCTAssertEqual(s.digits, KillerExtrasTests.mask([5, 6, 8, 9]))
        XCTAssertEqual(KillerExtras.step(board: b, cages: cages), s)
        check(s, b, cages)
        let ev: StepEvidence = StepEvidence.make(step: s, board: b, cages: cages)
        guard let p = ev.pair45 else {
            XCTFail("no pair facts")
            return
        }
        XCTAssertEqual(p.total, 45)
        XCTAssertEqual(p.insideCages, inside)
        XCTAssertEqual(p.insideSum, 31)
        XCTAssertEqual(p.filledLoose, 0)
        XCTAssertEqual(p.pair, [31, 35])
        XCTAssertTrue(p.sharesHouse)
        XCTAssertEqual(p.allowed, [160, 272])
        XCTAssertEqual(p.value, 14)
        XCTAssertEqual(ev.changed, [31, 35])
        XCTAssertNil(ev.cageLock)
        XCTAssertNil(ev.cageClash)
    }

    /// 第 4 行: cages 14, 9 inside and 24 (r4c6–r4c9 filled + r5c9) cover 8 cells and stick out r5c9; 47 = 45 + 2, so
    /// r5c9 = r4c5 + 2: r4c5 {1,2,3,4} loses 3, 4; r5c9 {3,4,8,9} loses 8, 9.
    func testPairOf45DifferenceHandBuilt() {
        let multi: [Cage] = [Cage(cells: [27, 28], sum: 14), Cage(cells: [29, 30], sum: 9),
                             Cage(cells: [32, 33, 34, 35, 44], sum: 24), Cage(cells: [31, 40], sum: 10)]
        let a = KillerExtrasTests.all
        let empty: [Int: UInt16] = [27: a, 28: a, 29: a, 30: a, 31: KillerExtrasTests.mask([1, 2, 3, 4]),
                                    44: KillerExtrasTests.mask([3, 4, 8, 9])]
        let (b, cages) = KillerExtrasTests.board(multi, empty: empty)
        guard let s = KillerExtras.pairOf45(board: b, cages: cages) else {
            XCTFail("no 45 pair step")
            return
        }
        XCTAssertEqual(s.variant, .outie)
        XCTAssertEqual(s.cells, [31, 44])
        XCTAssertEqual(s.houses, [House.row(3)])
        XCTAssertEqual(s.eliminations, [F.cd(31, 3), F.cd(31, 4), F.cd(44, 8), F.cd(44, 9)])
        XCTAssertEqual(s.sum, SumFacts(target: 45, known: 47, emptyCells: 2, combos: []))
        check(s, b, cages)
        let ev: StepEvidence = StepEvidence.make(step: s, board: b, cages: cages)
        guard let p = ev.pair45 else {
            XCTFail("no pair facts")
            return
        }
        XCTAssertEqual(p.usedSum, 47)
        XCTAssertEqual(p.covered, 8)
        XCTAssertEqual(p.innie, 31)
        XCTAssertEqual(p.outie, 44)
        XCTAssertEqual(p.value, 2)
        XCTAssertEqual(p.usedCages.count, 3)
    }

    /// The cage of 8 in box 5 (1+2+5, 1+3+4, both with 1): r5c5, r5c6, r6c5 lose 1.
    func testCageLockHandBuilt() {
        let five: UInt16 = KillerExtrasTests.mask([1, 2, 3, 4, 5])
        let other: UInt16 = KillerExtrasTests.mask([1, 6, 7])
        let (b, cages) = KillerExtrasTests.board([Cage(cells: [30, 31, 39], sum: 8)],
                                                 empty: [30: five, 31: five, 39: five, 40: other, 41: other,
                                                         49: other])
        guard let s = KillerExtras.cageLock(board: b, cages: cages) else {
            XCTFail("no cage lock step")
            return
        }
        let k: Int = KillerExtrasTests.index(of: [30, 31, 39], in: cages)
        XCTAssertEqual(s.technique, .cageLock)
        XCTAssertEqual(s.variant, .plain)
        XCTAssertEqual(s.cages, [k])
        XCTAssertEqual(s.cells, [30, 31, 39])
        XCTAssertEqual(s.digits, 1)
        XCTAssertEqual(s.houses, [House.box(4)])
        XCTAssertEqual(s.eliminations, [F.cd(40, 1), F.cd(41, 1), F.cd(49, 1)])
        XCTAssertEqual(s.sum, SumFacts(target: 8, known: 0, emptyCells: 3, combos: [13, 19]))
        check(s, b, cages)
        let ev: StepEvidence = StepEvidence.make(step: s, board: b, cages: cages)
        XCTAssertEqual(ev.cageLock?.digit, 1)
        XCTAssertEqual(ev.cageLock?.unit, House.box(4))
        XCTAssertEqual(ev.cageLock?.holders, [30, 31, 39])
        XCTAssertEqual(ev.cageLock?.cage.allowed, [13, 19])
        XCTAssertEqual(ev.changed, [40, 41, 49])
    }

    /// Row 1: the cage of 22 (5+8+9, 6+7+9) always holds 9, so the cage of 10 cannot be 1+9: 1 and 9 go.
    func testCageClashHandBuilt() {
        let ten: UInt16 = KillerExtrasTests.mask([1, 2, 3, 4, 6, 7, 8, 9])
        let high: UInt16 = KillerExtrasTests.mask([5, 6, 7, 8, 9])
        let (b, cages) = KillerExtrasTests.board([Cage(cells: [1, 2], sum: 10), Cage(cells: [5, 6, 7], sum: 22)],
                                                 empty: [1: ten, 2: ten, 5: high, 6: high, 7: high])
        guard let s = KillerExtras.cageClash(board: b, cages: cages) else {
            XCTFail("no cage clash step")
            return
        }
        let left: Int = KillerExtrasTests.index(of: [1, 2], in: cages)
        let right: Int = KillerExtrasTests.index(of: [5, 6, 7], in: cages)
        XCTAssertEqual(s.technique, .cageClash)
        XCTAssertEqual(s.cages, [left, right])
        XCTAssertEqual(s.cells, [1, 2])
        XCTAssertEqual(s.houses, [House.row(0)])
        XCTAssertEqual(s.eliminations, [F.cd(1, 1), F.cd(1, 9), F.cd(2, 1), F.cd(2, 9)])
        XCTAssertEqual(s.sum, SumFacts(target: 10, known: 0, emptyCells: 2, combos: [40, 68, 130]))
        check(s, b, cages)
        let ev: StepEvidence = StepEvidence.make(step: s, board: b, cages: cages)
        guard let c = ev.cageClash else {
            XCTFail("no clash facts")
            return
        }
        XCTAssertEqual(c.required, KillerExtrasTests.mask([9]))
        XCTAssertEqual(c.dropped, [KillerExtrasTests.mask([1, 9])])
        XCTAssertEqual(c.kept, [40, 68, 130])
        XCTAssertEqual(c.other.allowed, [352, 400])
        XCTAssertEqual(c.sharedDigit, 9)
        XCTAssertEqual(c.unit, House.row(0))
    }

    /// Malformed input gives nil, never a crash.
    func testMalformedBoards() {
        let empty = BoardSnapshot(values: [], candidates: [])
        XCTAssertNil(KillerExtras.step(board: empty, cages: SamplePuzzles.killerFixture.cages))
        let full = BoardSnapshot(values: [UInt8](repeating: 0, count: 81),
                                 candidates: [UInt16](repeating: 0x1FF, count: 81))
        XCTAssertNil(KillerExtras.step(board: full, cages: []))
    }

    // MARK: - The gate

    /// Without `killerExtras` the pinned trace is unchanged; with it, the explain-only step replaces killerTrial's
    /// three trials (port: step 84 is a 45 法则（两格） sum step; 165 steps, no trial). The frozen grade is the same.
    func testGateOnKillerTrial() {
        let p: Puzzle = F.killerTrial
        guard let plain = Explainer.trace(puzzle: p),
              let extra = Explainer.trace(puzzle: p, killerExtras: true),
              let unmemo = Explainer.trace(puzzle: p, memoize: false, killerExtras: true) else {
            XCTFail("trace is nil")
            return
        }
        XCTAssertEqual(plain.steps.count, 168)
        XCTAssertEqual(F.steps(plain, .trial).count, 3)
        XCTAssertEqual(extra, unmemo)
        XCTAssertEqual(extra.steps.count, 165)
        XCTAssertTrue(F.steps(extra, .trial).isEmpty)
        XCTAssertEqual(extra.gradedStepCount, plain.gradedStepCount)
        XCTAssertEqual(extra.gradedLevel, plain.gradedLevel)
        XCTAssertEqual(extra.passCounts, plain.passCounts)
        XCTAssertEqual(Array(extra.steps.prefix(84)), Array(plain.steps.prefix(84)))
        if extra.steps.count > 84 {
            XCTAssertEqual(extra.steps[84].technique, .ruleOf45Pair)
            XCTAssertEqual(extra.steps[84].variant, .innie)
        }
        XCTAssertEqual(extra.outcome, .solved)
        XCTAssertEqual(extra.end.values, p.solution)
        XCTAssertEqual(StepChecker.problems(extra, solution: p.solution), [])
        // Classic ignores the flag; the killer fixture never reaches it.
        XCTAssertEqual(Explainer.trace(puzzle: SamplePuzzles.killerFixture, killerExtras: true),
                       Explainer.trace(puzzle: SamplePuzzles.killerFixture))
        let g5 = SamplePuzzles.classic(puzzle: SamplePuzzles.g5Puzzle, solution: SamplePuzzles.g5Solution)
        XCTAssertEqual(Explainer.trace(puzzle: g5, killerExtras: true), Explainer.trace(puzzle: g5))
    }

    // MARK: - Real level (killer 专家 84 = SamplePuzzles.killerE6, the lessons' fixture; port: orch scratch/e6)

    func testRealLevelSteps() {
        let p: Puzzle = SamplePuzzles.killerE6
        XCTAssertTrue(p.validate())
        guard let t = Explainer.trace(puzzle: p, killerExtras: true) else {
            XCTFail("trace is nil")
            return
        }
        XCTAssertEqual(t.outcome, .solved)
        XCTAssertEqual(t.end.values, p.solution)
        XCTAssertEqual(t.steps.count, 176)
        XCTAssertEqual(t.gradedStepCount, 31)
        XCTAssertEqual(t.gradedLevel, KillerTechnique.beyond)
        XCTAssertEqual(t.passCounts, [0, 4, 0, 2, 2, 0, 0])
        let g: Grade = KillerGrader.grade(cages: p.cages, givens: p.givens)
        XCTAssertEqual(t.passCounts, g.techniqueCounts)
        XCTAssertNil(t.firstIndex(of: .trial))
        XCTAssertNil(t.firstIndex(of: .reveal))
        XCTAssertEqual(t.counts[.ruleOf45Pair], 2)
        XCTAssertEqual(t.counts[.cageClash], 1)
        XCTAssertEqual(t.counts[.cageLock], 2)
        XCTAssertEqual(t.firstIndex(of: .ruleOf45Pair), 31)
        XCTAssertEqual(t.firstIndex(of: .cageClash), 47)
        XCTAssertEqual(t.firstIndex(of: .cageLock), 48)
        XCTAssertEqual(StepChecker.problems(t, solution: p.solution), [])
        XCTAssertEqual(Explainer.trace(puzzle: p, memoize: false, killerExtras: true), t)
        guard t.steps.count > 48 else { return }
        // Box 3: cages 9 and 20 inside, r2c8 and r3c8 make 16 = 7+9 only.
        let pair: SolveStep = t.steps[31]
        XCTAssertEqual(pair.variant, .innie)
        XCTAssertEqual(pair.cells, [16, 25])
        XCTAssertEqual(pair.houses, [House.box(2)])
        XCTAssertEqual(pair.cages, [3, 4])
        XCTAssertEqual(pair.digits, 320)
        XCTAssertEqual(pair.sum, SumFacts(target: 45, known: 29, emptyCells: 2, combos: [320]))
        XCTAssertEqual(pair.eliminations.count, 13)
        let pe: StepEvidence = StepEvidence.make(step: pair, board: t.board(before: 31), cages: p.cages)
        XCTAssertEqual(pe.pair45?.value, 16)
        XCTAssertEqual(pe.pair45?.allowed, [320])
        // Box 3: the cage of 20 (3+4+5+8, 1+5+6+8) always has 5 → the cage of 9 cannot be 1+3+5: r1c7, r2c7 lose 5.
        let clash: SolveStep = t.steps[47]
        XCTAssertEqual(clash.cages, [3, 4])
        XCTAssertEqual(clash.houses, [House.box(2)])
        XCTAssertEqual(clash.eliminations, [F.cd(6, 5), F.cd(15, 5)])
        XCTAssertEqual(clash.sum, SumFacts(target: 9, known: 0, emptyCells: 3, combos: [14, 35]))
        let ce: StepEvidence = StepEvidence.make(step: clash, board: t.board(before: 47), cages: p.cages)
        XCTAssertEqual(ce.cageClash?.sharedDigit, 5)
        XCTAssertEqual(ce.cageClash?.dropped, [21])
        // Box 1: the cage of 10 (1+3+6, 1+2+7) holds 1 → r2c2, r3c1, r3c2 lose 1.
        let lock: SolveStep = t.steps[48]
        XCTAssertEqual(lock.cages, [0])
        XCTAssertEqual(lock.cells, [0, 1, 9])
        XCTAssertEqual(lock.houses, [House.box(0)])
        XCTAssertEqual(lock.eliminations, [F.cd(10, 1), F.cd(18, 1), F.cd(19, 1)])
        XCTAssertEqual(lock.sum, SumFacts(target: 10, known: 0, emptyCells: 3, combos: [37, 67]))
    }
}
