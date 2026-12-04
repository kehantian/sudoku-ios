import Foundation
import XCTest
import SudokuCore

/// `StepEvidence` (teach E4a, PLAN-e4 §4.2, §4.6, §13.1): the facts explain sentences state.
///
/// Exact values come from the Python port of `StepEvidence.make` over the E1/E2 engine ports
/// (orch scratch/e4a/evidence.py, fixtures.py; the ports matched Swift on every fixture so far). The invariants
/// (`problems`) are what each sentence promises; they are checked on every step of the fixtures and a corpus sample.
final class StepEvidenceTests: XCTestCase {

    private typealias F = ExplainFixtures

    private func trace(_ puzzle: Puzzle?, _ name: String, from values: [UInt8]? = nil, file: StaticString = #filePath,
                       line: UInt = #line) -> SolveTrace? {
        guard let p = puzzle else {
            XCTFail("\(name): no puzzle", file: file, line: line)
            return nil
        }
        let t: SolveTrace? = Explainer.trace(puzzle: p, from: values)
        if t == nil { XCTFail("\(name): trace is nil without cancellation", file: file, line: line) }
        return t
    }

    private func first(_ t: SolveTrace, _ technique: Technique, _ variant: StepVariant) -> Int? {
        return t.steps.firstIndex { (s: SolveStep) -> Bool in s.technique == technique && s.variant == variant }
    }

    private func evidence(_ t: SolveTrace, _ index: Int, _ puzzle: Puzzle) -> StepEvidence {
        return StepEvidence.make(step: t.steps[index], board: t.board(before: index), puzzle: puzzle)
    }

    private func hd(_ house: House, _ digits: [UInt8]) -> HouseDigits {
        return HouseDigits(house: house, digits: digits)
    }

    private static func bit(_ d: UInt8) -> UInt16 {
        return Board.bit(d)
    }

    private static func holds(_ house: House, _ digit: UInt8, _ values: [UInt8]) -> Bool {
        return house.cells.contains { (c: Int) -> Bool in values[c] == digit }
    }

    /// Every fact a sentence states, checked against the step and the board before it ([] = fine).
    static func problems(_ step: SolveStep, board: BoardSnapshot, evidence ev: StepEvidence,
                         cages: [Cage]) -> [String] {
        var result: [String] = []
        var want: Set<Int> = []
        for p in step.placements { want.insert(p.cell) }
        for e in step.eliminations { want.insert(e.cell) }
        if ev.changed != want.sorted() { result.append("changed") }
        let values: [UInt8] = board.values
        switch step.technique {
        case .nakedSingle:
            guard let p = step.placements.first else { return result + ["no placement"] }
            var all: [UInt8] = ev.cageSeen + ev.earlierRemoved
            for h in ev.seen { all += h.digits }
            let nine: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8, 9]
            let expected: [UInt8] = nine.filter { (d: UInt8) -> Bool in d != p.digit }
            if all.sorted() != expected { result.append("naked single digits \(all)") }
            for h in ev.seen {
                for d in h.digits where !holds(h.house, d, values) {
                    result.append("seen \(d) not in \(h.house)")
                }
            }
            for d in ev.earlierRemoved where board.candidates[p.cell] & bit(d) != 0 {
                result.append("earlier \(d) still a candidate")
            }
        case .hiddenSingle:
            guard let p = step.placements.first, let unit = step.houses.first else { return result + ["shape"] }
            var cover: Set<Int> = []
            for h in ev.blockers {
                if h.digits != [p.digit] || !holds(h.house, p.digit, values) { result.append("blocker \(h.house)") }
                for c in h.house.cells { cover.insert(c) }
            }
            for x in unit.cells where x != p.cell && values[x] == 0 {
                if !cover.contains(x) && !ev.blockedEarlier.contains(x) { result.append("uncovered \(x)") }
                if board.candidates[x] & bit(p.digit) != 0 { result.append("cell \(x) still has the digit") }
            }
            for x in ev.blockedEarlier where cover.contains(x) {
                result.append("earlier cell \(x) is covered")
            }
        case .cageCombination, .cageEnumeration:
            guard let c = ev.cage, let k = step.cages.first, k == c.cage, k < cages.count else {
                return result + ["no cage facts"]
            }
            var filledSum: Int = 0
            for v in c.filled { filledSum += Int(v) }
            if filledSum + c.remaining != c.total || c.total != cages[k].sum { result.append("cage sum") }
            if c.cellCount != cages[k].cells.count || c.filled.count + c.emptyCells.count != c.cellCount {
                result.append("cage cells")
            }
            if let sum = step.sum, sum.target != c.remaining || sum.emptyCells != c.emptyCells.count {
                result.append("sum facts")
            }
            if step.technique == .cageCombination && c.allowed != (step.sum?.combos ?? []) {
                result.append("allowed \(c.allowed) vs \(step.sum?.combos ?? [])")
            }
            var used: UInt16 = 0
            for v in c.filled { used |= bit(v) }
            for m in c.excludedByFilled where m & used == 0 { result.append("excluded by filled \(m)") }
            for m in c.excludedByCandidates where m & used != 0 || m & ~c.candidates & Board.allDigits == 0 {
                result.append("excluded by candidates \(m)")
            }
            if step.technique == .cageCombination {
                var allowed: UInt16 = 0
                for m in c.allowed { allowed |= m }
                for e in step.eliminations where allowed & bit(e.digit) != 0 {
                    result.append("eliminated \(e.digit) is in a combination")
                }
            }
        case .ruleOf45, .ruleOf45Multi:
            guard let r = ev.region, let sum = step.sum, let p = step.placements.first else {
                return result + ["no region facts"]
            }
            if r.houses != step.houses || r.total != 45 * step.houses.count { result.append("region") }
            switch step.variant {
            case .outie:
                if sum.target != r.touchingSum || sum.known != r.total + r.filledOutside || step.cages != r.touchingCages {
                    result.append("outie arithmetic")
                }
            case .plain, .naked, .hidden, .pointing, .claiming, .innie:
                if sum.target != r.total || sum.known != r.insideSum + r.filledInside || step.cages != r.insideCages {
                    result.append("innie arithmetic")
                }
            }
            if sum.target - sum.known != Int(p.digit) { result.append("45 digit") }
        case .ruleOf45Pair:
            // Teach E6: the region and the pair (or the innie / outie) of the step.
            guard let p = ev.pair45, let sum = step.sum else { return result + ["no pair facts"] }
            if p.houses != step.houses || p.total != 45 * step.houses.count || sum.target != p.total {
                result.append("pair region")
            }
            if step.variant == .outie {
                if p.usedCages != step.cages || sum.known != p.usedSum || p.value != p.usedSum - p.total
                    || [p.innie, p.outie].sorted() != step.cells {
                    result.append("pair difference")
                }
            } else if p.pair != step.cells || sum.known != p.insideSum + p.filledLoose
                        || p.value != p.total - sum.known || (p.sharesHouse && p.allowed != sum.combos) {
                result.append("pair sum")
            }
        case .cageLock:
            guard let lock = ev.cageLock else { return result + ["no cage lock facts"] }
            if lock.holders != step.cells || Board.bit(lock.digit) != step.digits || [lock.unit] != step.houses
                || lock.cage.allowed != step.sum?.combos {
                result.append("cage lock facts")
            }
        case .cageClash:
            guard let clash = ev.cageClash else { return result + ["no cage clash facts"] }
            if clash.kept != step.sum?.combos || clash.dropped.isEmpty || [clash.unit] != step.houses
                || [clash.cage.cage, clash.other.cage] != step.cages {
                result.append("cage clash facts")
            }
        case .lockedCandidates, .pair, .triple, .xWing, .trial, .reveal:
            if ev.cage != nil || ev.region != nil || !ev.seen.isEmpty || !ev.blockers.isEmpty {
                result.append("unexpected facts")
            }
        }
        return result
    }

    /// All step problems of a trace, as "<name> step <i> <technique>: …".
    private func traceProblems(_ t: SolveTrace, _ name: String) -> [String] {
        var result: [String] = []
        let boards: [BoardSnapshot] = StepChecker.replay(t)
        for (i, step) in t.steps.enumerated() where i < boards.count {
            let ev: StepEvidence = StepEvidence.make(step: step, board: boards[i], cages: t.cages)
            for p in StepEvidenceTests.problems(step, board: boards[i], evidence: ev, cages: t.cages) {
                result.append("\(name) step \(i) \(step.technique.rawValue): \(p)")
            }
        }
        return result
    }

    /// The `classic-progress` UI fixture: rows 1-4 filled except r2c2, a wrong 5 at r5c2.
    private func classicProgressValues() -> [UInt8] {
        let p: Puzzle = SamplePuzzles.classicFixture
        var values: [UInt8] = p.givens
        for i in 0..<36 where values[i] == 0 && i != 10 {
            values[i] = p.solution[i]
        }
        values[37] = 5
        return values
    }

    /// The `killer-progress` UI fixture: rows 1-3 filled.
    private func killerProgressValues() -> [UInt8] {
        let p: Puzzle = SamplePuzzles.killerFixture
        var values: [UInt8] = p.givens
        for i in 0..<27 {
            values[i] = p.solution[i]
        }
        return values
    }

    // MARK: - Tests

    func testNakedSingleEvidence() {
        guard let g1 = LessonPuzzles.puzzle(for: .nakedSingle), let t = trace(g1, "g1") else { return }
        let ev: StepEvidence = evidence(t, 0, g1)
        XCTAssertEqual(t.steps[0].placements, [F.cd(4, 6)])
        XCTAssertEqual(ev.seen, [hd(.row(0), [1, 2, 4, 7, 8]), hd(.column(4), [3, 9]), hd(.box(1), [5])])
        XCTAssertEqual(ev.cageSeen, [])
        XCTAssertEqual(ev.earlierRemoved, [])
        XCTAssertEqual(ev.changed, [4])
        // Light `22-explain`: step 1 of `classic-progress` from the current board, one house holds the other 8.
        let fixture: Puzzle = SamplePuzzles.classicFixture
        if let cp = trace(fixture, "classic-progress", from: classicProgressValues()) {
            XCTAssertEqual(cp.steps.first?.placements, [F.cd(10, 7)])
            let e: StepEvidence = evidence(cp, 0, fixture)
            XCTAssertEqual(e.seen, [hd(.row(1), [1, 2, 3, 4, 5, 6, 8, 9])])
            XCTAssertEqual(e.earlierRemoved, [])
        }
        // Inkala has naked singles whose other candidates went in earlier steps.
        guard let inkala = F.inkalaTrace else {
            XCTFail("inkala trace")
            return
        }
        var withEarlier: Int = 0
        for (i, s) in inkala.steps.enumerated() where s.technique == .nakedSingle {
            if !evidence(inkala, i, F.inkala).earlierRemoved.isEmpty { withEarlier += 1 }
        }
        XCTAssertGreaterThan(withEarlier, 0)
        for (name, p) in [("g1", g1), ("inkala", F.inkala), ("killer", SamplePuzzles.killerFixture)] {
            guard let tr = trace(p, name) else { continue }
            let found: [String] = traceProblems(tr, name).filter { (s: String) -> Bool in s.contains("nakedSingle") }
            XCTAssertEqual(found, [], name)
        }
    }

    func testHiddenSingleBlockersCoverUnit() {
        guard let g2 = LessonPuzzles.puzzle(for: .hiddenSingle), let t = trace(g2, "g2") else { return }
        guard let i = first(t, .hiddenSingle, .plain) else {
            XCTFail("g2 has no hidden single")
            return
        }
        XCTAssertEqual(i, 3)
        XCTAssertEqual(t.steps[i].placements, [F.cd(15, 1)])
        XCTAssertEqual(t.steps[i].houses, [.row(1)])
        let ev: StepEvidence = evidence(t, i, g2)
        // Dark `22-explain`: 第 1 宫、第 2 宫和第 9 列已经有 1.
        XCTAssertEqual(ev.blockers, [hd(.box(0), [1]), hd(.box(1), [1]), hd(.column(8), [1])])
        XCTAssertEqual(ev.blockedEarlier, [])
        XCTAssertEqual(ev.changed, [15])
        guard let inkala = F.inkalaTrace else {
            XCTFail("inkala trace")
            return
        }
        var withEarlier: Int = 0
        for (k, s) in inkala.steps.enumerated() where s.technique == .hiddenSingle {
            if !evidence(inkala, k, F.inkala).blockedEarlier.isEmpty { withEarlier += 1 }
        }
        XCTAssertGreaterThan(withEarlier, 0)
        for (name, p) in [("g2", g2), ("inkala", F.inkala), ("killer", SamplePuzzles.killerFixture)] {
            guard let tr = trace(p, name) else { continue }
            let found: [String] = traceProblems(tr, name).filter { (s: String) -> Bool in s.contains("hiddenSingle") }
            XCTAssertEqual(found, [], name)
        }
    }

    func testLockedEvidence() {
        guard let g3 = LessonPuzzles.puzzle(for: .lockedCandidates), let t = trace(g3, "g3") else { return }
        guard let i = first(t, .lockedCandidates, .pointing) else {
            XCTFail("g3 has no pointing step")
            return
        }
        XCTAssertEqual(t.steps[i].cells, [29, 47])
        XCTAssertEqual(t.steps[i].houses, [.box(3), .column(2)])
        let ev: StepEvidence = evidence(t, i, g3)
        XCTAssertEqual(ev.changed, [74])
        XCTAssertNil(ev.cage)
        XCTAssertNil(ev.region)
        for (name, p) in [("g3", g3), ("inkala", F.inkala)] {
            guard let tr = trace(p, name) else { continue }
            XCTAssertEqual(traceProblems(tr, name), [], name)
        }
    }

    func testSubsetAndXWingEvidence() {
        let cases: [(Technique, StepVariant, [Int])] = [(.pair, .naked, [56, 58, 59]), (.triple, .hidden, [23, 25, 26]),
                                                        (.xWing, .plain, [41, 44, 68])]
        for (technique, variant, changed) in cases {
            let name: String = technique.rawValue
            guard let p = LessonPuzzles.puzzle(for: technique), let t = trace(p, name) else { continue }
            guard let i = first(t, technique, variant) else {
                XCTFail("\(name): no \(variant.rawValue) step")
                continue
            }
            let ev: StepEvidence = evidence(t, i, p)
            XCTAssertEqual(ev.changed, changed, name)
            XCTAssertTrue(ev.seen.isEmpty && ev.blockers.isEmpty && ev.cage == nil && ev.region == nil, name)
            XCTAssertEqual(traceProblems(t, name), [], name)
        }
    }

    func testCageCombinationEvidence() {
        let fixture: Puzzle = SamplePuzzles.killerFixture
        guard let t = trace(fixture, "killer") else { return }
        XCTAssertEqual(t.steps[0].technique, .cageCombination)
        let ev: StepEvidence = evidence(t, 0, fixture)
        if let c = ev.cage {
            XCTAssertEqual(c.cage, 0)
            XCTAssertEqual(c.cellCount, 2)
            XCTAssertEqual(c.total, 11)
            XCTAssertEqual(c.filled, [])
            XCTAssertEqual(c.emptyCells, [0, 9])
            XCTAssertEqual(c.remaining, 11)
            XCTAssertEqual(c.allowed, [48, 72, 132, 258])
            XCTAssertEqual(c.allowed, t.steps[0].sum?.combos ?? [])
        } else {
            XCTFail("no cage facts")
        }
        // `23-explain-killer`: step 2 of `killer-progress` (KT's example: 4 格总和 26，已填 7，剩下 3 格要凑 19;
        // 5+6+8、4+6+9、2+8+9; 3+7+9 and 4+7+8 reuse the 7).
        if let kp = trace(fixture, "killer-progress", from: killerProgressValues()), kp.steps.count > 1 {
            XCTAssertEqual(kp.steps[1].technique, .cageCombination)
            let e: StepEvidence = evidence(kp, 1, fixture)
            if let c = e.cage {
                XCTAssertEqual(c.cage, 11)
                XCTAssertEqual(c.cellCount, 4)
                XCTAssertEqual(c.total, 26)
                XCTAssertEqual(c.filled, [7])
                XCTAssertEqual(c.emptyCells, [29, 30, 31])
                XCTAssertEqual(c.remaining, 19)
                XCTAssertEqual(c.allowed, [176, 296, 386])
                XCTAssertEqual(c.excludedByFilled, [200, 324])
                XCTAssertEqual(c.excludedByCandidates, [])
                XCTAssertEqual(c.unplaceable, 0)
            } else {
                XCTFail("killer-progress: no cage facts")
            }
            XCTAssertEqual(e.changed, [29, 30])
        }
        for (name, p) in [("killer", fixture), ("killer45", F.killer45), ("killerTrial", F.killerTrial)] {
            guard let tr = trace(p, name) else { continue }
            let found: [String] = traceProblems(tr, name).filter { (s: String) -> Bool in s.contains("cage") }
            XCTAssertEqual(found, [], name)
        }
    }

    func testRuleOf45Evidence() {
        let fixture: Puzzle = SamplePuzzles.killerFixture
        guard let t = trace(fixture, "killer") else { return }
        if let i = first(t, .ruleOf45, .innie), let r = evidence(t, i, fixture).region {
            XCTAssertEqual(i, 30)
            XCTAssertEqual(r.houses, [.box(1)])
            XCTAssertEqual(r.total, 45)
            XCTAssertEqual(r.insideCages, [3, 5, 12])
            XCTAssertEqual(r.insideSum, 37)
            XCTAssertEqual(r.touchingCages, [3, 5, 6, 12])
            XCTAssertEqual(r.touchingSum, 61)
            XCTAssertEqual(r.filledInside, 0)
        } else {
            XCTFail("no innie with region facts")
        }
        if let i = first(t, .ruleOf45, .outie), let r = evidence(t, i, fixture).region {
            XCTAssertEqual(i, 39)
            XCTAssertEqual(r.houses, [.box(2)])
            XCTAssertEqual(r.touchingCages, [4, 6, 7, 8])
            XCTAssertEqual(r.touchingSum, 58)
            XCTAssertEqual(r.filledOutside, 8)
        } else {
            XCTFail("no outie with region facts")
        }
        guard let multi = trace(F.killer45, "killer45") else { return }
        XCTAssertGreaterThan(F.steps(multi, .ruleOf45Multi).count, 0)
        for (name, tr) in [("killer", t), ("killer45", multi)] {
            let found: [String] = traceProblems(tr, name).filter { (s: String) -> Bool in s.contains("ruleOf45") }
            XCTAssertEqual(found, [], name)
        }
    }

    func testEvidenceInvariantsOverCorpusSample() {
        XCTAssertEqual(LevelCorpus.missing, [], "LevelCorpus has missing levels")
        var puzzles: [(String, Puzzle)] = []
        for technique in [Technique.nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing] {
            if let p = LessonPuzzles.puzzle(for: technique) { puzzles.append((technique.rawValue, p)) }
        }
        puzzles.append(("inkala", F.inkala))
        puzzles.append(("killer", SamplePuzzles.killerFixture))
        puzzles.append(("killer45", F.killer45))
        puzzles.append(("killerTrial", F.killerTrial))
        for list in LevelCorpus.lists {
            for entry in list.entries where entry.level <= 5 {
                puzzles.append(("\(list.label) #\(entry.level)", entry.puzzle))
            }
        }
        var steps: Int = 0
        var maxSeenHouses: Int = 0
        var maxBlockers: Int = 0
        var maxBlockedEarlier: Int = 0
        var maxChanged: Int = 0
        var maxCombos: Int = 0
        var maxRegionCages: Int = 0
        var all: [String] = []
        for (name, p) in puzzles {
            guard let t = trace(p, name) else { continue }
            let boards: [BoardSnapshot] = StepChecker.replay(t)
            for (i, step) in t.steps.enumerated() where i < boards.count {
                let ev: StepEvidence = StepEvidence.make(step: step, board: boards[i], puzzle: p)
                all += StepEvidenceTests.problems(step, board: boards[i], evidence: ev, cages: t.cages).map {
                    (s: String) -> String in "\(name) step \(i) \(step.technique.rawValue): \(s)"
                }
                steps += 1
                maxSeenHouses = max(maxSeenHouses, ev.seen.count)
                maxBlockers = max(maxBlockers, ev.blockers.count)
                maxBlockedEarlier = max(maxBlockedEarlier, ev.blockedEarlier.count)
                maxChanged = max(maxChanged, ev.changed.count)
                if let c = ev.cage { maxCombos = max(maxCombos, c.allowed.count) }
                if let r = ev.region {
                    let shown: Int = step.variant == .outie ? r.touchingCages.count : r.insideCages.count
                    maxRegionCages = max(maxRegionCages, shown)
                }
            }
        }
        XCTAssertEqual(Array(all.prefix(20)), [])
        XCTAssertGreaterThan(steps, 1000)
        print("[evidence] \(puzzles.count) puzzles, \(steps) steps: max seen houses \(maxSeenHouses), blockers \(maxBlockers), blocked earlier \(maxBlockedEarlier), changed \(maxChanged), combinations \(maxCombos), region cages \(maxRegionCages)")
    }
}
