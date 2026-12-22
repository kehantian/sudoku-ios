import Foundation
import XCTest
import SudokuCore

/// APP-19 (PLAN-explain-flow-v2 §3.2, §3.3, §5.1): explanation chapters, a dependency slice of the existing trace.
///
/// Pinned values come from the Python port (orch scratch/app19/chapters.py, pins.py, kp.py) on the same fixtures;
/// the `killer-progress` example of the plan (r4c7 = 5, support = the 24-cage, 24 − 19 = 5) was derived by hand and
/// confirmed there. Traces are taken as the app takes them (`killerExtras: true`).
///
/// Printed lines (read from the Core log):
///   [chapters] killer-progress ch1 target T cell C digit D support [S] complete B
///   [chapters] killer-progress first5 (T:[S]) ...
///   [chapters] <group>: digits D, no-support Z %, mean M, p90 P, max X, capped C (Q %), steps hidden H %
///   [perf] chapters <n> traces, slice X s (trace time excluded)
final class ExplainChapterTests: XCTestCase {

    private typealias F = ExplainFixtures

    /// Wall-clock budget of `testSlicesAreSound` (the Core job has 20 minutes for every test).
    private static let censusBudgetSeconds: Double = 90

    private static func cd(_ cell: Int, _ digit: UInt8) -> CellDigit {
        return CellDigit(cell: cell, digit: digit)
    }

    private static func boards(_ t: SolveTrace) -> [BoardSnapshot] {
        return (0...t.steps.count).map { (k: Int) -> BoardSnapshot in t.board(before: k) }
    }

    private static func trace(_ puzzle: Puzzle, from values: [UInt8]? = nil) -> SolveTrace? {
        return Explainer.trace(puzzle: puzzle, from: values, killerExtras: true)
    }

    /// The `killer-progress` UI fixture: rows 1-3 filled.
    static func killerProgressValues() -> [UInt8] {
        let p: Puzzle = SamplePuzzles.killerFixture
        var values: [UInt8] = p.givens
        for i in 0..<27 {
            values[i] = p.solution[i]
        }
        return values
    }

    /// The `classic-progress` UI fixture: rows 1-4 filled except r2c2, a wrong 5 at r5c2.
    static func classicProgressValues() -> [UInt8] {
        let p: Puzzle = SamplePuzzles.classicFixture
        var values: [UInt8] = p.givens
        for i in 0..<36 where values[i] == 0 && i != 10 {
            values[i] = p.solution[i]
        }
        values[37] = 5
        return values
    }

    /// Premises of the first step of `technique` in `t`, with its index.
    private func premisesOfFirst(_ technique: Technique, in t: SolveTrace,
                                 file: StaticString = #filePath, line: UInt = #line) -> (Int, [CellDigit])? {
        guard let k = t.firstIndex(of: technique) else {
            XCTFail("no \(technique.rawValue) step", file: file, line: line)
            return nil
        }
        return (k, SolveTrace.premises(of: t.steps[k], before: t.board(before: k), cages: t.cages))
    }

    // MARK: - Premises

    func testPremisesPerTechnique() {
        let c: (Int, UInt8) -> CellDigit = ExplainChapterTests.cd
        // Killer: the 24-cage (r4c7 the only empty cell, candidates 3 4 5 6 7) and the naked single r4c7 = 5.
        if let kp = ExplainChapterTests.trace(SamplePuzzles.killerFixture,
                                              from: ExplainChapterTests.killerProgressValues()) {
            XCTAssertEqual(SolveTrace.premises(of: kp.steps[0], before: kp.board(before: 0), cages: kp.cages),
                           [c(33, 1), c(33, 2), c(33, 8), c(33, 9)], "cageCombination")
            if kp.steps.count > 15 {
                XCTAssertEqual(kp.steps[15].technique, .nakedSingle)
                XCTAssertEqual(SolveTrace.premises(of: kp.steps[15], before: kp.board(before: 15), cages: kp.cages),
                               [c(33, 1), c(33, 2), c(33, 3), c(33, 4), c(33, 6), c(33, 7), c(33, 8), c(33, 9)],
                               "nakedSingle")
            }
        } else {
            XCTFail("killer-progress trace")
        }
        // Classic hidden single: g2 from the givens, step 3 places 1 in r2c7 (row 2).
        if let g2 = ExplainChapterTests.trace(SamplePuzzles.classicFixture), let r = premisesOfFirst(.hiddenSingle, in: g2) {
            XCTAssertEqual(r.0, 3)
            XCTAssertEqual(r.1, [c(10, 1), c(12, 1), c(13, 1), c(17, 1)], "hiddenSingle")
        }
        // Inkala: claiming (row 5 / box 4, digit 6), hidden pair (column 2, 3 and 6), trial (axiom).
        if let inkala = F.inkalaTrace {
            if let r = premisesOfFirst(.lockedCandidates, in: inkala) {
                XCTAssertEqual(r.0, 6)
                XCTAssertEqual(r.1, [c(39, 6), c(43, 6), c(44, 6)], "lockedCandidates claiming")
            }
            if let r = premisesOfFirst(.pair, in: inkala) {
                XCTAssertEqual(r.0, 41)
                XCTAssertEqual(r.1, [c(1, 3), c(1, 6), c(10, 3), c(10, 6), c(55, 3), c(55, 6)], "hidden pair")
            }
            if let r = premisesOfFirst(.trial, in: inkala) {
                XCTAssertEqual(r.1, [], "trial")
            }
        } else {
            XCTFail("inkala trace")
        }
        // g4 naked pair (row 7, 3 and 4), g5 hidden triple (row 3, 1 6 7), g6 X-Wing (rows 3-4, columns 6 and 9).
        let g4: Puzzle = SamplePuzzles.classic(puzzle: SamplePuzzles.g4Puzzle, solution: SamplePuzzles.g4Solution)
        if let t = ExplainChapterTests.trace(g4), let r = premisesOfFirst(.pair, in: t) {
            XCTAssertEqual(r.0, 18)
            var expected: [CellDigit] = []
            for cell in [60, 62] {
                for d in [1, 2, 5, 6, 7, 8, 9] {
                    expected.append(c(cell, UInt8(d)))
                }
            }
            XCTAssertEqual(r.1, expected, "naked pair")
        }
        let g5: Puzzle = SamplePuzzles.classic(puzzle: SamplePuzzles.g5Puzzle, solution: SamplePuzzles.g5Solution)
        if let t = ExplainChapterTests.trace(g5), let r = premisesOfFirst(.triple, in: t) {
            XCTAssertEqual(r.0, 12)
            var expected: [CellDigit] = []
            for cell in [18, 19, 20, 22] {
                for d in [1, 6, 7] {
                    expected.append(c(cell, UInt8(d)))
                }
            }
            XCTAssertEqual(r.1, expected, "hidden triple")
        }
        let g6: Puzzle = SamplePuzzles.classic(puzzle: SamplePuzzles.g6Puzzle, solution: SamplePuzzles.g6Solution)
        if let t = ExplainChapterTests.trace(g6), let r = premisesOfFirst(.xWing, in: t) {
            XCTAssertEqual(r.0, 22)
            XCTAssertEqual(r.1, [c(19, 1), c(20, 1), c(24, 1), c(25, 1), c(27, 1), c(28, 1), c(29, 1)], "xWing")
        }
        // 45 法则: no premise. E6 and cage enumeration: every absence of their cells (counts from the port).
        if let k45 = ExplainChapterTests.trace(F.killer45), let r = premisesOfFirst(.ruleOf45, in: k45) {
            XCTAssertEqual(r.0, 23)
            XCTAssertEqual(r.1, [], "ruleOf45")
        }
        if let e6 = ExplainChapterTests.trace(SamplePuzzles.killerE6) {
            let pins: [(Technique, Int, Int)] = [(.cageEnumeration, 20, 4), (.ruleOf45Pair, 31, 12),
                                                 (.cageClash, 47, 26), (.cageLock, 48, 12)]
            for (technique, index, count) in pins {
                if let r = premisesOfFirst(technique, in: e6) {
                    XCTAssertEqual(r.0, index, technique.rawValue)
                    XCTAssertEqual(r.1.count, count, technique.rawValue)
                }
            }
        } else {
            XCTFail("killerE6 trace")
        }
    }

    // MARK: - Pinned chapters

    func testKillerProgressChapterOne() {
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        guard let t = ExplainChapterTests.trace(puzzle, from: ExplainChapterTests.killerProgressValues()) else {
            XCTFail("killer-progress trace")
            return
        }
        let chapters: [ExplainChapter] = t.chapters(boards: ExplainChapterTests.boards(t))
        guard let first = chapters.first else {
            XCTFail("no chapter")
            return
        }
        let p: CellDigit? = t.steps[first.target].placements.first
        print("[chapters] killer-progress ch1 target \(first.target) cell \(p?.cell ?? -1) digit \(p?.digit ?? 0) support \(first.support) complete \(first.complete)")
        let five: [String] = chapters.prefix(5).map { (ch: ExplainChapter) -> String in "\(ch.target):\(ch.support)" }
        print("[chapters] killer-progress first5 " + five.joined(separator: " ") + " (of \(chapters.count))")
        fflush(stdout)
        XCTAssertEqual(first.target, t.nextPlacement(after: -1))
        XCTAssertEqual(first.target, 15)
        XCTAssertEqual(p, ExplainChapterTests.cd(33, 5))
        XCTAssertEqual(t.steps[first.target].technique, .nakedSingle)
        XCTAssertEqual(first.support, [0])
        XCTAssertTrue(first.complete)
        XCTAssertEqual(first.stepCount, 2)
        XCTAssertEqual(t.steps[0].technique, .cageCombination)
        XCTAssertEqual(t.steps[0].cages, [6])
        XCTAssertEqual(puzzle.cages[6].sum, 24)
        // Cage G of `killerMap`: r2c6, r2c7, r3c7 (8 + 9 + 2 = 19, rows 1-3 filled) and r4c7.
        XCTAssertEqual(puzzle.cages[6].cells, [14, 15, 24, 33])
        // 「24 − 19 = 5」: the remaining sum and the placed sum of the support step.
        XCTAssertEqual(t.steps[0].sum?.target, 5)
        XCTAssertEqual(t.steps[0].sum?.known, 19)
        // Chapter 2 also has a support step, so ⏭ lands on an answer card there too.
        if chapters.count > 1 {
            XCTAssertEqual(chapters[1].target, 16)
            XCTAssertEqual(chapters[1].support, [13])
        }
    }

    func testClassicProgressChapterOne() {
        guard let t = ExplainChapterTests.trace(SamplePuzzles.classicFixture,
                                                from: ExplainChapterTests.classicProgressValues()) else {
            XCTFail("classic-progress trace")
            return
        }
        let chapters: [ExplainChapter] = t.chapters(boards: ExplainChapterTests.boards(t))
        XCTAssertEqual(chapters.count, t.steps.filter { (s: SolveStep) -> Bool in !s.placements.isEmpty }.count)
        guard let first = chapters.first else {
            XCTFail("no chapter")
            return
        }
        XCTAssertEqual(first, ExplainChapter(target: 0, support: [], complete: true))
        XCTAssertEqual(t.steps[0].placements, [ExplainChapterTests.cd(10, 7)])
        XCTAssertEqual(first.stepCount, 1)
    }

    // MARK: - Shape

    func testChapterTargetsArePlacements() {
        var traces: [SolveTrace] = []
        if let t = F.inkalaTrace { traces.append(t) }
        for p in [SamplePuzzles.killerFixture, F.killer45, F.killerTrial] {
            if let t = ExplainChapterTests.trace(p) { traces.append(t) }
        }
        XCTAssertEqual(traces.count, 4)
        for t in traces {
            let chapters: [ExplainChapter] = t.chapters(boards: ExplainChapterTests.boards(t))
            var placements: [Int] = []
            for (k, s) in t.steps.enumerated() where !s.placements.isEmpty {
                placements.append(k)
            }
            XCTAssertEqual(chapters.map { (ch: ExplainChapter) -> Int in ch.target }, placements)
            for ch in chapters {
                XCTAssertEqual(ch.support, ch.support.sorted())
                XCTAssertEqual(Set(ch.support).count, ch.support.count)
                for k in ch.support {
                    XCTAssertLessThan(k, ch.target)
                    XCTAssertTrue(t.steps[k].placements.isEmpty, "support \(k) of \(ch.target) places a digit")
                }
            }
            // Boards that do not belong to the trace: every chapter is empty and incomplete.
            let wrong: [ExplainChapter] = t.chapters(boards: [])
            XCTAssertEqual(wrong.map { (ch: ExplainChapter) -> Int in ch.target }, placements)
            XCTAssertTrue(wrong.allSatisfy { (ch: ExplainChapter) -> Bool in ch.support.isEmpty && !ch.complete })
        }
    }

    /// g6 from the givens has chapters whose full slice exceeds 5 steps (port: 6 of 51).
    func testCapFallsBackToDepthOne() {
        let g6: Puzzle = SamplePuzzles.classic(puzzle: SamplePuzzles.g6Puzzle, solution: SamplePuzzles.g6Solution)
        guard let t = ExplainChapterTests.trace(g6) else {
            XCTFail("g6 trace")
            return
        }
        let boards: [BoardSnapshot] = ExplainChapterTests.boards(t)
        let capped: [ExplainChapter] = t.chapters(boards: boards)
        let full: [ExplainChapter] = t.chapters(boards: boards, maxSupport: Int.max)
        XCTAssertEqual(capped.count, full.count)
        var found: Int = 0
        for (x, ch) in capped.enumerated() {
            XCTAssertTrue(full[x].complete)
            if ch.complete {
                XCTAssertEqual(ch, full[x])
                XCTAssertLessThanOrEqual(ch.support.count, ExplainChapter.classicMaxSupport)
                continue
            }
            found += 1
            XCTAssertGreaterThan(full[x].support.count, ExplainChapter.classicMaxSupport)
            XCTAssertEqual(ch.support, ExplainChapterTests.depthOne(t, boards: boards, target: ch.target),
                           "chapter \(ch.target)")
            XCTAssertFalse(ch.support.isEmpty)
            XCTAssertTrue(Set(ch.support).isSubset(of: Set(full[x].support)))
        }
        XCTAssertGreaterThan(found, 0, "g6 has no capped chapter")
    }

    /// Depth 1: the elimination steps that produced the target's own premises (what a capped chapter shows).
    private static func depthOne(_ t: SolveTrace, boards: [BoardSnapshot], target: Int) -> [Int] {
        var direct: Set<Int> = []
        let premises: [CellDigit] = SolveTrace.premises(of: t.steps[target], before: boards[target], cages: t.cages)
        for f in premises {
            let bit: UInt16 = UInt16(1) << UInt16(f.digit - 1)
            for s in 0..<target where boards[s].candidates[f.cell] & bit != 0
                && boards[s + 1].candidates[f.cell] & bit == 0 {
                if t.steps[s].placements.isEmpty { direct.insert(s) }
            }
        }
        return direct.sorted()
    }

    /// KT Dec 9: the default cap follows the puzzle kind (the trace's cages): classic 5, killer 8.
    func testDefaultCapFollowsThePuzzleKind() {
        XCTAssertEqual(ExplainChapter.classicMaxSupport, 5)
        XCTAssertEqual(ExplainChapter.killerMaxSupport, 8)
        guard let classic = ExplainChapterTests.trace(SamplePuzzles.classicFixture),
              let killer = ExplainChapterTests.trace(SamplePuzzles.killerFixture) else {
            XCTFail("fixture traces")
            return
        }
        XCTAssertTrue(classic.cages.isEmpty)
        XCTAssertFalse(killer.cages.isEmpty)
        XCTAssertEqual(classic.defaultMaxSupport, ExplainChapter.classicMaxSupport)
        XCTAssertEqual(killer.defaultMaxSupport, ExplainChapter.killerMaxSupport)
        // An explicit cap still wins over the default.
        let boards: [BoardSnapshot] = ExplainChapterTests.boards(killer)
        XCTAssertEqual(killer.chapters(boards: boards, maxSupport: ExplainChapter.killerMaxSupport),
                       killer.chapters(boards: boards))
    }

    /// KT Dec 9: killer explanations keep up to 8 support steps. For every killer fixture, a default chapter is
    /// complete iff its full slice has at most 8 steps; complete ones equal the full slice, capped ones show depth 1.
    func testKillerCapIsEight() {
        let items: [(String, Puzzle, [UInt8]?)] = [
            ("killer", SamplePuzzles.killerFixture, nil),
            ("killer45", F.killer45, nil),
            ("killerTrial", F.killerTrial, nil),
            ("killerE6", SamplePuzzles.killerE6, nil),
            ("killer-progress", SamplePuzzles.killerFixture, ExplainChapterTests.killerProgressValues()),
        ]
        var between: Int = 0
        for (label, puzzle, values) in items {
            guard let t = ExplainChapterTests.trace(puzzle, from: values) else {
                XCTFail("\(label) trace")
                continue
            }
            XCTAssertEqual(t.defaultMaxSupport, ExplainChapter.killerMaxSupport, label)
            let boards: [BoardSnapshot] = ExplainChapterTests.boards(t)
            let capped: [ExplainChapter] = t.chapters(boards: boards)
            let full: [ExplainChapter] = t.chapters(boards: boards, maxSupport: Int.max)
            XCTAssertEqual(capped.count, full.count, label)
            for (x, ch) in capped.enumerated() where x < full.count {
                let size: Int = full[x].support.count
                XCTAssertEqual(ch.complete, size <= ExplainChapter.killerMaxSupport,
                               "\(label) chapter \(ch.target): full slice \(size)")
                if ch.complete {
                    XCTAssertEqual(ch, full[x], "\(label) chapter \(ch.target)")
                    if size > ExplainChapter.classicMaxSupport {
                        between += 1
                    }
                } else {
                    XCTAssertEqual(ch.support, ExplainChapterTests.depthOne(t, boards: boards, target: ch.target),
                                   "\(label) chapter \(ch.target)")
                }
            }
        }
        print("[chapters] killer cap 8: \(between) chapters between 6 and 8")
        fflush(stdout)
    }

    // MARK: - Census

    /// Every complete chapter of the fixtures and of the first 10 shipped levels per mode and preset is re-checked by
    /// `StepChecker.checkChapter` (own replay, no `premises`). Capped (depth-1) chapters are partial by design and are
    /// checked for shape only. Core job only; stops sampling past `censusBudgetSeconds` and says so.
    func testSlicesAreSound() {
        #if os(iOS)
        print("[chapters] census: skipped on iOS (Core job only)")
        #else
        var groups: [(String, [(String, Puzzle, [UInt8]?)])] = []
        let classicFixtures: [(String, Puzzle, [UInt8]?)] = [
            ("wiki", SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution), nil),
            ("inkala", F.inkala, nil),
            ("g1", SamplePuzzles.classic(puzzle: SamplePuzzles.g1Puzzle, solution: SamplePuzzles.s1), nil),
            ("g2", SamplePuzzles.classicFixture, nil),
            ("g3", SamplePuzzles.classic(puzzle: SamplePuzzles.g3Puzzle, solution: SamplePuzzles.s1), nil),
            ("g4", SamplePuzzles.classic(puzzle: SamplePuzzles.g4Puzzle, solution: SamplePuzzles.g4Solution), nil),
            ("g5", SamplePuzzles.classic(puzzle: SamplePuzzles.g5Puzzle, solution: SamplePuzzles.g5Solution), nil),
            ("g6", SamplePuzzles.classic(puzzle: SamplePuzzles.g6Puzzle, solution: SamplePuzzles.g6Solution), nil),
            ("classic-progress", SamplePuzzles.classicFixture, ExplainChapterTests.classicProgressValues()),
        ]
        groups.append(("fixtures classic", classicFixtures))
        let killerFixtures: [(String, Puzzle, [UInt8]?)] = [
            ("killer", SamplePuzzles.killerFixture, nil),
            ("killer45", F.killer45, nil),
            ("killerTrial", F.killerTrial, nil),
            ("killerE6", SamplePuzzles.killerE6, nil),
            ("killer-progress", SamplePuzzles.killerFixture, ExplainChapterTests.killerProgressValues()),
        ]
        groups.append(("fixtures killer", killerFixtures))
        for mode in LevelCorpus.modes {
            for preset in LevelCorpus.presets {
                guard let list = LevelCorpus.list(mode: mode, preset: preset) else { continue }
                let picked: [(String, Puzzle, [UInt8]?)] = list.entries.prefix(10).map {
                    (e: LevelCorpus.Entry) -> (String, Puzzle, [UInt8]?) in ("\(list.label)/\(e.level)", e.puzzle, nil)
                }
                groups.append(("\(mode.rawValue) \(preset.rawValue)", picked))
            }
        }
        // The budget starts once the shared corpus exists (building it is not this test's time).
        let start: Date = Date()
        var failures: Int = 0
        var traced: Int = 0
        var sliceSeconds: Double = 0
        var stopped: Bool = false
        for (title, items) in groups {
            if stopped { break }
            var sizes: [Int] = []
            var capped: Int = 0
            var eliminationSteps: Int = 0
            var shownSteps: Int = 0
            for (label, puzzle, values) in items {
                if Date().timeIntervalSince(start) > ExplainChapterTests.censusBudgetSeconds {
                    stopped = true
                    break
                }
                guard let t = ExplainChapterTests.trace(puzzle, from: values) else {
                    XCTFail("\(label): trace is nil")
                    failures += 1
                    continue
                }
                traced += 1
                let t0: Date = Date()
                let boards: [BoardSnapshot] = ExplainChapterTests.boards(t)
                let chapters: [ExplainChapter] = t.chapters(boards: boards)
                sliceSeconds += Date().timeIntervalSince(t0)
                let real: [BoardSnapshot] = StepChecker.replay(t)
                var shown: Set<Int> = []
                var problems: [String] = []
                for ch in chapters {
                    sizes.append(ch.support.count)
                    shown.formUnion(ch.support)
                    if !ch.complete {
                        capped += 1
                        if ch.support.isEmpty || ch.support != ch.support.sorted() {
                            problems.append("capped chapter \(ch.target): support \(ch.support)")
                        }
                        continue
                    }
                    for p in StepChecker.checkChapter(trace: t, chapter: ch, solution: puzzle.solution,
                                                      replayed: real) {
                        problems.append("chapter \(ch.target): " + p)
                    }
                }
                eliminationSteps += t.steps.filter { (s: SolveStep) -> Bool in s.placements.isEmpty }.count
                shownSteps += shown.count
                if !problems.isEmpty {
                    failures += 1
                    if failures <= 10 {
                        XCTFail("\(label): " + problems.prefix(5).joined(separator: "; "))
                    }
                }
            }
            printGroup(title, sizes: sizes, capped: capped, eliminationSteps: eliminationSteps, shown: shownSteps)
        }
        if stopped {
            print("[chapters] census: stopped sampling past \(Int(ExplainChapterTests.censusBudgetSeconds)) s")
        }
        print("[perf] chapters \(traced) traces, slice \(String(format: "%.3f", sliceSeconds)) s (trace time excluded), wall \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        fflush(stdout)
        XCTAssertEqual(failures, 0, "chapter census: traces with unsound chapters")
        #endif
    }

    private func printGroup(_ title: String, sizes: [Int], capped: Int, eliminationSteps: Int, shown: Int) {
        let n: Int = sizes.count
        if n == 0 {
            print("[chapters] \(title): no traces")
            return
        }
        let sorted: [Int] = sizes.sorted()
        let noSupport: Int = sizes.filter { (s: Int) -> Bool in s == 0 }.count
        let total: Int = sizes.reduce(0, +)
        let p90: Int = sorted[min(n - 1, (n * 9) / 10)]
        let hidden: Double = eliminationSteps == 0 ? 0 : Double(eliminationSteps - shown) * 100 / Double(eliminationSteps)
        let f: (Double) -> String = { (x: Double) -> String in String(format: "%.1f", x) }
        print("[chapters] \(title): digits \(n), no-support \(f(Double(noSupport) * 100 / Double(n))) %, mean \(String(format: "%.2f", Double(total) / Double(n))), p90 \(p90), max \(sorted[n - 1]), capped \(capped) (\(f(Double(capped) * 100 / Double(n))) %), steps hidden \(f(hidden)) %")
        fflush(stdout)
    }
}
