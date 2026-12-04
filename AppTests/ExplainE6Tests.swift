import XCTest
import SudokuCore
@testable import Sudoku

/// Teach E6 sentences (COPY-E5-E6-FINAL §5): the zh-Hans text of each hand-built position (the boards of
/// `KillerExtrasTests`) is byte for byte FINAL's filled example; every E6 step of the lessons' fixture
/// (`SamplePuzzles.killerE6`, explained with `killerExtras` as the app does) renders in every language with no
/// placeholder, key or (in English) CJK left. Ports: orch scratch/e6/handbuilt.py, widths_l10n.py.
final class ExplainE6Tests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    private static let sol: [UInt8] = SamplePuzzles.grid(SamplePuzzles.killerSolution)

    private static func mask(_ digits: [Int]) -> UInt16 {
        var m: UInt16 = 0
        for d in digits {
            m |= UInt16(1) << UInt16(d - 1)
        }
        return m
    }

    /// As `KillerExtrasTests.board`: `multi` cages plus one-cell cages, sorted by first cell; `empty` cells empty with
    /// those candidates, the rest filled with the killer fixture's solution.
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

    private func sentence(_ step: SolveStep?, _ b: BoardSnapshot, _ cages: [Cage], file: StaticString = #filePath,
                          line: UInt = #line) -> String {
        guard let s = step else {
            XCTFail("no step", file: file, line: line)
            return ""
        }
        let ev: StepEvidence = StepEvidence.make(step: s, board: b, cages: cages)
        return S.explainSentence(s, evidence: ev, cages: cages)
    }

    func testFinalExamplesZhHans() {
        L10n.use(language: "zh-Hans")
        let all: UInt16 = 0x1FF
        // 45 法则（两格）, sum form.
        let sum = ExplainE6Tests.board([Cage(cells: [27, 28], sum: 14), Cage(cells: [29, 30], sum: 9),
                                        Cage(cells: [32, 33, 34], sum: 8), Cage(cells: [31, 40], sum: 10),
                                        Cage(cells: [35, 44], sum: 12)],
                                       empty: [27: all, 28: all, 29: all, 30: all, 32: all, 33: all, 34: all,
                                               31: ExplainE6Tests.mask([3, 4, 5, 6, 8]),
                                               35: ExplainE6Tests.mask([6, 7, 8, 9])])
        XCTAssertEqual(sentence(KillerExtras.pairOf45(board: sum.board, cages: sum.cages), sum.board, sum.cages),
                       "第 4 行总和 45，整块在这一行里的笼子 14、9、8 共 31，剩下 2 格合起来是 45 − 31 = 14，只能是 6+8、5+9，所以这 2 格划掉 3、4、7。")
        // 45 法则（两格）, difference form.
        let diff = ExplainE6Tests.board([Cage(cells: [27, 28], sum: 14), Cage(cells: [29, 30], sum: 9),
                                         Cage(cells: [32, 33, 34, 35, 44], sum: 24), Cage(cells: [31, 40], sum: 10)],
                                        empty: [27: all, 28: all, 29: all, 30: all,
                                                31: ExplainE6Tests.mask([1, 2, 3, 4]),
                                                44: ExplainE6Tests.mask([3, 4, 8, 9])])
        XCTAssertEqual(sentence(KillerExtras.pairOf45(board: diff.board, cages: diff.cages), diff.board, diff.cages),
                       "笼子 14、9、24 共 47，盖住第 4 行的 8 格，还伸出去 1 格。比 45 多 2，伸出去的那格就比剩下的那格大 2，配不上的 4 个候选划掉。")
        // 笼子必有数.
        let five: UInt16 = ExplainE6Tests.mask([1, 2, 3, 4, 5])
        let other: UInt16 = ExplainE6Tests.mask([1, 6, 7])
        let lock = ExplainE6Tests.board([Cage(cells: [30, 31, 39], sum: 8)],
                                        empty: [30: five, 31: five, 39: five, 40: other, 41: other, 49: other])
        XCTAssertEqual(sentence(KillerExtras.cageLock(board: lock.board, cages: lock.cages), lock.board, lock.cages),
                       "这个笼子 3 格总和 8，只能是 1+3+4、1+2+5，都有 1。能放 1 的格都在第 5 宫，所以第 5 宫别处另外 3 格划掉 1。")
        // 笼间组合, shared form.
        let ten: UInt16 = ExplainE6Tests.mask([1, 2, 3, 4, 6, 7, 8, 9])
        let high: UInt16 = ExplainE6Tests.mask([5, 6, 7, 8, 9])
        let clash = ExplainE6Tests.board([Cage(cells: [1, 2], sum: 10), Cage(cells: [5, 6, 7], sum: 22)],
                                         empty: [1: ten, 2: ten, 5: high, 6: high, 7: high])
        XCTAssertEqual(sentence(KillerExtras.cageClash(board: clash.board, cages: clash.cages), clash.board,
                                clash.cages),
                       "同一行的另一个笼子 3 格总和 22，只能是 6+7+9、5+8+9，都有 9。所以这个笼子 2 格总和 10 不能是 1+9，这 2 格划掉 1、9。")
        // Names and chips.
        XCTAssertEqual(S.techniqueName(.ruleOf45Pair, houses: []), "45 法则（两格）")
        XCTAssertEqual(S.techniqueName(.cageLock, houses: []), "笼子必有数")
        XCTAssertEqual(S.techniqueName(.cageClash, houses: []), "笼间组合")
        if let s = KillerExtras.cageClash(board: clash.board, cages: clash.cages) {
            XCTAssertEqual(S.explainChipCombos(s).map { (m: UInt16) -> String in S.explainComboChip(m) },
                           ["46", "37", "28"])
        }
    }

    func testFixtureStepsRenderInEveryLanguage() {
        let p: Puzzle = SamplePuzzles.killerE6
        guard let t = Explainer.trace(puzzle: p, killerExtras: true) else {
            XCTFail("no trace")
            return
        }
        let kinds: [Technique] = [.ruleOf45Pair, .cageLock, .cageClash]
        var count: Int = 0
        for language in L10n.supported {
            L10n.use(language: language)
            for (index, step) in t.steps.enumerated() where kinds.contains(step.technique) {
                let ev: StepEvidence = StepEvidence.make(step: step, board: t.board(before: index), cages: p.cages)
                let texts: [String] = [S.explainSentence(step, evidence: ev, cages: p.cages),
                                       S.explainSpokenSentence(step, evidence: ev, cages: p.cages),
                                       S.techniqueName(step.technique, houses: step.houses)]
                for text in texts {
                    count += 1
                    XCTAssertFalse(text.isEmpty, language)
                    XCTAssertFalse(text.contains("%"), language + ": " + text)
                    XCTAssertFalse(text.contains("explain."), language + ": " + text)
                    if language == "en" {
                        XCTAssertFalse(L10nGoldens.hasCJK(text), "en: " + text)
                    } else {
                        XCTAssertTrue(L10nGoldens.hasCJK(text), language + ": " + text)
                    }
                }
            }
        }
        XCTAssertGreaterThan(count, 0)
        // zh-Hans of the lesson demo steps (port: practice_e6.py).
        L10n.use(language: "zh-Hans")
        if t.steps.count > 48 {
            let pair: SolveStep = t.steps[31]
            let pe: StepEvidence = StepEvidence.make(step: pair, board: t.board(before: 31), cages: p.cages)
            XCTAssertEqual(S.explainSentence(pair, evidence: pe, cages: p.cages),
                           "第 3 宫总和 45，整块在这一宫里的笼子 9、20 共 29，剩下 2 格合起来是 45 − 29 = 16，只能是 7+9，所以这 2 格只留 7 和 9。")
            let clash: SolveStep = t.steps[47]
            let ce: StepEvidence = StepEvidence.make(step: clash, board: t.board(before: 47), cages: p.cages)
            XCTAssertEqual(S.explainSentence(clash, evidence: ce, cages: p.cages),
                           "同一宫的另一个笼子 4 格总和 20，只能是 3+4+5+8、1+5+6+8，都有 5。所以这个笼子 3 格总和 9 不能是 1+3+5，这 2 格划掉 5。")
            let lock: SolveStep = t.steps[48]
            let le: StepEvidence = StepEvidence.make(step: lock, board: t.board(before: 48), cages: p.cages)
            XCTAssertEqual(S.explainSentence(lock, evidence: le, cages: p.cages),
                           "这个笼子 3 格总和 10，只能是 1+3+6、1+2+7，都有 1。能放 1 的格都在第 1 宫，所以第 1 宫别处另外 3 格划掉 1。")
        }
    }
}
