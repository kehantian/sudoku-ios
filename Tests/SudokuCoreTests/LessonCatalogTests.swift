import Foundation
import XCTest
import SudokuCore

/// `LessonCatalog` (teach E4a, PLAN-e4 §7.2, §7.3, §7.4, §13.1): structure of the E4 lessons and the facts the
/// card texts rely on. Demo indices are printed as `[lesson] …` lines (port: g1 0, g2 3, g3 13, g4 18, g5 12, g6 22).
final class LessonCatalogTests: XCTestCase {

    private func trace(_ demo: LessonDemo, file: StaticString = #filePath, line: UInt = #line) -> SolveTrace? {
        guard let p = LessonCatalog.demoPuzzle(demo) else {
            XCTFail("\(demo.technique.rawValue): no demo puzzle", file: file, line: line)
            return nil
        }
        // Teach E6: as the app computes it (the explain-only killer techniques on); no other demo trace changes.
        let t: SolveTrace? = Explainer.trace(puzzle: p, killerExtras: true)
        if t == nil { XCTFail("\(demo.technique.rawValue): trace is nil", file: file, line: line) }
        return t
    }

    /// A demo step, the board before it and its puzzle.
    private struct DemoStep {
        let step: SolveStep
        let board: BoardSnapshot
        let puzzle: Puzzle
    }

    /// The demo step of `demo` and the board before it.
    private func demoStep(_ demo: LessonDemo, file: StaticString = #filePath,
                          line: UInt = #line) -> DemoStep? {
        guard let t = trace(demo, file: file, line: line), let p = LessonCatalog.demoPuzzle(demo) else { return nil }
        guard let i = LessonCatalog.demoIndex(demo, in: t) else {
            XCTFail("\(demo.technique.rawValue)/\(demo.variant.rawValue): no such step", file: file, line: line)
            return nil
        }
        return DemoStep(step: t.steps[i], board: t.board(before: i), puzzle: p)
    }

    private func isRow(_ h: House?) -> Bool {
        guard let house = h else { return false }
        if case .row = house { return true }
        return false
    }

    private func isColumn(_ h: House?) -> Bool {
        guard let house = h else { return false }
        if case .column = house { return true }
        return false
    }

    // MARK: - Tests

    func testEveryLessonAppearsOnce() {
        let ids: [LessonID] = LessonCatalog.lessons.map { (l: Lesson) -> LessonID in l.id }
        XCTAssertEqual(ids, [.rules, .singles, .locked, .pairs, .xwing, .sum45, .cages, .pair45, .cageLock, .cageClash,
                             .latin, .count, .seventeen, .coloring, .killerMath, .gauss,
                             .exactCover, .integerProgram, .symmetry, .growth])
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in LessonID.allCases {
            XCTAssertEqual(ids.filter { (x: LessonID) -> Bool in x == id }.count, 1, id.rawValue)
            XCTAssertEqual(LessonCatalog.lesson(id)?.id, id, id.rawValue)
        }
        XCTAssertEqual(LessonCatalog.groups, [.basics, .techniques, .killer, .math])
        XCTAssertEqual(LessonCatalog.lessons(in: .basics).map { (l: Lesson) -> LessonID in l.id }, [.rules])
        XCTAssertEqual(LessonCatalog.lessons(in: .techniques).map { (l: Lesson) -> LessonID in l.id },
                       [.singles, .locked, .pairs, .xwing])
        XCTAssertEqual(LessonCatalog.lessons(in: .killer).map { (l: Lesson) -> LessonID in l.id },
                       [.sum45, .cages, .pair45, .cageLock, .cageClash])
        XCTAssertEqual(LessonCatalog.lessons(in: .math).map { (l: Lesson) -> LessonID in l.id },
                       [.latin, .count, .seventeen, .coloring, .killerMath, .gauss,
                        .exactCover, .integerProgram, .symmetry, .growth])
        XCTAssertEqual(LessonGroup.allCases, [.basics, .techniques, .killer, .math])
    }

    func testCardShapes() {
        let counts: [LessonID: Int] = [.rules: 5, .singles: 4, .locked: 4, .pairs: 5, .xwing: 4, .sum45: 5, .cages: 5,
                                       .pair45: 5, .cageLock: 4, .cageClash: 5,
                                       .latin: 5, .count: 4, .seventeen: 3, .coloring: 4, .killerMath: 5, .gauss: 4,
                                       .exactCover: 5, .integerProgram: 4, .symmetry: 4, .growth: 4]
        var boardNames: [String] = []
        var figureNames: [String] = []
        for lesson in LessonCatalog.lessons {
            XCTAssertEqual(lesson.cards.count, counts[lesson.id], lesson.id.rawValue)
            for (index, card) in lesson.cards.enumerated() {
                let label: String = "\(lesson.id.rawValue) card \(index + 1)"
                switch card.kind {
                case .board(let name):
                    XCTAssertFalse(name.isEmpty, label)
                    boardNames.append(name)
                    XCTAssertTrue(lesson.group == .basics || lesson.group == .math || lesson.group == .killer, label)
                case .pattern(let demo, let firstStage, let lastStage):
                    XCTAssertTrue(0 <= firstStage && firstStage <= lastStage && lastStage <= 2, label)
                    XCTAssertTrue(lesson.techniques.contains(demo.technique), label)
                    XCTAssertLessThan(index, lesson.cards.count - 1, label)
                case .demo(let demo):
                    XCTAssertTrue(lesson.techniques.contains(demo.technique), label)
                    XCTAssertEqual(index, lesson.cards.count - 2, "\(label): the demo comes right before the practice")
                case .practice(let demo, _):
                    XCTAssertTrue(lesson.techniques.contains(demo.technique), label)
                    XCTAssertEqual(index, lesson.cards.count - 1, "\(label): the practice is the last card")
                case .exercise(let name):
                    if lesson.id == .symmetry {
                        // Teach E5c: the 换个样子 board (keys, not digits) is the first card.
                        XCTAssertEqual(name, "sym4", label)
                        XCTAssertNotNil(SymmetryExercise.named(name), label)
                        XCTAssertNil(LatinExercise.named(name), label)
                        XCTAssertEqual(index, 0, label)
                        continue
                    }
                    if lesson.id == .cages {
                        // Teach E5b: the combination explorer on cards 1–3 (presets 2 / 3, free, 2 / 10).
                        XCTAssertEqual(name, ["combo.2.3", "combo", "combo.2.10"][min(index, 2)], label)
                        XCTAssertNotNil(CageExplorer.named(name), label)
                        XCTAssertNil(LatinExercise.named(name), label)
                        XCTAssertLessThan(index, 3, label)
                        continue
                    }
                    XCTAssertNotNil(LatinExercise.named(name), label)
                    if lesson.id == .rules {
                        XCTAssertEqual(name, "rules4", label)
                        XCTAssertEqual(index, lesson.cards.count - 1, label)
                    } else {
                        XCTAssertEqual(lesson.id, .latin, label)
                        XCTAssertEqual(name, "latin4", label)
                        XCTAssertEqual(index, 1, label)
                    }
                case .figure(let name):
                    XCTAssertFalse(name.isEmpty, label)
                    XCTAssertTrue(lesson.group == .math || lesson.id == .sum45, label)
                    figureNames.append(name)
                default:
                    XCTFail("\(label): unexpected card kind")
                }
            }
            if lesson.group == .techniques || lesson.group == .killer {
                XCTAssertFalse(lesson.techniques.isEmpty, lesson.id.rawValue)
                XCTAssertNotNil(lesson.cards.last?.demo, lesson.id.rawValue)
                var lastIsPractice: Bool = false
                if let last = lesson.cards.last, case .practice = last.kind {
                    lastIsPractice = true
                }
                XCTAssertTrue(lastIsPractice, "\(lesson.id.rawValue): the last card is not a practice card")
            } else {
                XCTAssertTrue(lesson.techniques.isEmpty, lesson.id.rawValue)
            }
        }
        XCTAssertEqual(boardNames, ["rules.grid", "rules.lines", "rules.box", "rules.clash",
                                    "sum45.houses", "sum45.innie",
                                    "pair45.sum", "pair45.sum", "pair45.diff", "cageLock.menu", "cageLock.box",
                                    "cageClash.row", "cageClash.row", "cageClash.row",
                                    "count.swap4", "seventeen.two", "seventeen.two", "seventeen.two",
                                    "coloring.dots", "coloring.peers", "coloring.colors", "coloring.row",
                                    "killer.row45", "gauss.houses"])
        XCTAssertEqual(figureNames, ["gauss.bars", "latin.square", "latin.officers", "latin.pair3", "latin.officers",
                                     "count.roll", "count.scale", "count.ess",
                                     "killer.chips", "killer.chips", "killer.mirror", "killer.odd",
                                     "gauss.bars", "gauss.staircase", "gauss.squares",
                                     "cover.floor", "cover.matrix", "cover.matrix", "cover.matrix", "cover.links",
                                     "ip.switches", "ip.equation", "ip.cage", "ip.switches",
                                     "sym.matrix", "sym.count", "sym.compose",
                                     "growth.bars", "growth.bars", "growth.bars", "growth.bars"])
    }

    /// The 数学 group (teach E5, PLAN-e4 §10.1): listed after the technique groups, 3–5 cards per lesson, no
    /// techniques and no real-puzzle cards, so no explain chip ever links to a math lesson.
    func testMathGroup() {
        let math: [Lesson] = LessonCatalog.lessons(in: .math)
        XCTAssertEqual(math.count, 10)
        for lesson in math {
            XCTAssertTrue(lesson.techniques.isEmpty, lesson.id.rawValue)
            XCTAssertTrue(lesson.cards.count >= 3 && lesson.cards.count <= 5, lesson.id.rawValue)
            for card in lesson.cards {
                XCTAssertNil(card.demo, lesson.id.rawValue)
            }
        }
        for technique in Technique.allCases {
            if let entry = LessonCatalog.entry(for: technique) {
                let group: LessonGroup? = LessonCatalog.lesson(entry.lesson)?.group
                XCTAssertNotEqual(group, LessonGroup.math, technique.rawValue)
            }
        }
        if let last = LessonCatalog.groups.last {
            XCTAssertEqual(last, LessonGroup.math)
        }
    }

    func testEveryDemoResolves() {
        var seen: [LessonDemo] = []
        for lesson in LessonCatalog.lessons {
            for card in lesson.cards {
                guard let demo = card.demo, !seen.contains(demo) else { continue }
                seen.append(demo)
                guard let t = trace(demo) else { continue }
                guard let i = LessonCatalog.demoIndex(demo, in: t) else {
                    XCTFail("\(lesson.id.rawValue): \(demo.technique.rawValue)/\(demo.variant.rawValue) not found")
                    continue
                }
                let s: SolveStep = t.steps[i]
                XCTAssertEqual(s.technique, demo.technique)
                XCTAssertEqual(s.variant, demo.variant)
                if s.technique.isGraded {
                    XCTAssertTrue(i < t.gradedStepCount, "\(demo.technique.rawValue): demo step after the graded prefix")
                } else {
                    // Teach E6: explain-only steps come after the frozen grade.
                    XCTAssertTrue(i >= t.gradedStepCount, "\(demo.technique.rawValue): explain-only step before the freeze")
                }
                let place: String = s.placements.map { (p: CellDigit) -> String in "r\(p.cell / 9 + 1)c\(p.cell % 9 + 1)=\(p.digit)" }.joined(separator: " ")
                print("[lesson] \(lesson.id.rawValue) \(demo.technique.rawValue)/\(demo.variant.rawValue): step \(i + 1)/\(t.steps.count), cells \(s.cells), houses \(s.houses), placements [\(place)], eliminations \(s.eliminations.count)")
            }
        }
        XCTAssertEqual(seen.count, 11)
    }

    func testEntryForTechnique() {
        let expected: [Technique: LessonEntry] = [
            .nakedSingle: LessonEntry(lesson: .singles, card: 0),
            .hiddenSingle: LessonEntry(lesson: .singles, card: 1),
            .lockedCandidates: LessonEntry(lesson: .locked, card: 0),
            .pair: LessonEntry(lesson: .pairs, card: 0),
            .triple: LessonEntry(lesson: .pairs, card: 2),
            .xWing: LessonEntry(lesson: .xwing, card: 0),
            // Teach E5b: the killer techniques open on the demo card (the first card with their step), the two
            // without a demo on card 1 of their lesson.
            .ruleOf45: LessonEntry(lesson: .sum45, card: 3),
            .ruleOf45Multi: LessonEntry(lesson: .sum45, card: 0),
            .cageCombination: LessonEntry(lesson: .cages, card: 3),
            .cageEnumeration: LessonEntry(lesson: .cages, card: 0),
            // Teach E6: the three explain-only killer techniques open on their demo card.
            .ruleOf45Pair: LessonEntry(lesson: .pair45, card: 3),
            .cageLock: LessonEntry(lesson: .cageLock, card: 2),
            .cageClash: LessonEntry(lesson: .cageClash, card: 3),
        ]
        for technique in Technique.allCases {
            XCTAssertEqual(LessonCatalog.entry(for: technique), expected[technique], technique.rawValue)
        }
    }

    /// What KT's card texts (PLAN-e4 §7.4) need from the demo steps.
    func testCopyRelevantStepKinds() {
        // 最后一个数-1: the row, column and box of the g1 step already show the 8 other digits (form A or B).
        if let d = demoStep(LessonDemo(technique: .nakedSingle, variant: .plain)) {
            let ev: StepEvidence = StepEvidence.make(step: d.step, board: d.board, puzzle: d.puzzle)
            XCTAssertEqual(ev.earlierRemoved, [])
            XCTAssertEqual(ev.cageSeen, [])
            var digits: [UInt8] = []
            for h in ev.seen { digits += h.digits }
            XCTAssertEqual(digits.count, 8)
            XCTAssertEqual(Set(digits).count, 8)
        }
        // 最后一个数-2: the g2 hidden single's unit is a row.
        if let d = demoStep(LessonDemo(technique: .hiddenSingle, variant: .plain)) {
            let s: SolveStep = d.step
            XCTAssertTrue(isRow(s.houses.first), "hidden single unit \(s.houses)")
        }
        // 区块-1/2: pointing, exactly 2 cells, in a column.
        if let d = demoStep(LessonDemo(technique: .lockedCandidates, variant: .pointing)) {
            let s: SolveStep = d.step
            XCTAssertEqual(s.cells.count, 2)
            XCTAssertEqual(s.houses.count, 2)
            XCTAssertTrue(isColumn(s.houses.last), "pointing line \(s.houses)")
        }
        // 数对与数组-1/2: naked pair in a row.
        if let d = demoStep(LessonDemo(technique: .pair, variant: .naked)) {
            let s: SolveStep = d.step
            XCTAssertEqual(s.cells.count, 2)
            XCTAssertTrue(isRow(s.houses.first), "pair unit \(s.houses)")
        }
        // 数对与数组-3: a hidden triple (the three digits fill the three cells).
        if let d = demoStep(LessonDemo(technique: .triple, variant: .hidden)) {
            let s: SolveStep = d.step
            XCTAssertEqual(s.cells.count, 3)
            XCTAssertEqual(s.digits.nonzeroBitCount, 3)
        }
        // X翼-1/2: base lines are rows, cover lines are columns.
        if let d = demoStep(LessonDemo(technique: .xWing, variant: .plain)) {
            let s: SolveStep = d.step
            XCTAssertEqual(s.houses.count, 4)
            if s.houses.count == 4 {
                XCTAssertTrue(isRow(s.houses[0]) && isRow(s.houses[1]), "base \(s.houses)")
                XCTAssertTrue(isColumn(s.houses[2]) && isColumn(s.houses[3]), "cover \(s.houses)")
            }
        }
    }
}
