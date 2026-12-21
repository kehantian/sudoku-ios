import XCTest
import SudokuCore
@testable import Sudoku

/// Minefield M7c (plan §4.2, §4.3): the sentences of the minefield explanation. The fixture is solved by saturation
/// alone, so every other form is rendered from a synthetic `MineStep` (its public initializer): L1 both kinds, the
/// four L2 variants, L3, L4 band / stack / fish, L5 three shapes (one with more than two constraints), the four trial
/// forms, the two reveals and the two mistake sentences.
/// - zh-Hans: word-for-word goldens.
/// - Every language: non-empty, no leftover placeholder or key; English without Han characters; Chinese with them.
/// - zh-Hant: samples with rows and columns swapped (行 ↔ 列).
/// - Keys: the key the app picks equals `MineStep.templateKey`, except the documented differences (trial `.now` /
///   `.chain`; shapes without their own wording fall back to 直接给出).
/// The zh-Hant and en texts are drafts (`needs_review`, K-M17): their goldens here move with the review in M10.
final class MineL10nTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - Samples

    private struct Sample {
        let name: String
        let step: MineStep
        /// The zh-Hans sentence.
        let golden: String
        /// The catalog key the app uses.
        let key: String
    }

    private static func unit(_ house: House, total: Int, known: Int, unknown: [Int]) -> MinePremise {
        return MinePremise(ref: MineConstraintRef.unit(house), total: total, knownMines: known, unknown: unknown)
    }

    private static func clue(_ cell: Int, total: Int, known: Int, unknown: [Int]) -> MinePremise {
        return MinePremise(ref: MineConstraintRef.clue(cell: cell), total: total, knownMines: known, unknown: unknown)
    }

    private static func trial(assumedMine: Bool, chain: Int, broken: MinePremise, tooMany: Bool) -> MineStep {
        let facts = MineTrialFacts(cell: 19, assumedMine: assumedMine, chainSteps: chain, broken: broken,
                                   tooMany: tooMany)
        return MineStep(technique: .trial, variant: assumedMine ? .allSafe : .allMines, premises: [], firstGroup: 0,
                        mines: assumedMine ? [] : [19], safes: assumedMine ? [19] : [], trial: facts)
    }

    /// The first card of the `mine-progress` fixture: the 2 at r3c3 with one undecided neighbour.
    private static let firstCardStep = MineStep(technique: .clueSaturation, variant: .allMines,
                                                premises: [clue(20, total: 2, known: 1, unknown: [28])],
                                                firstGroup: 1, mines: [28], safes: [])
    private static let rowStep = MineStep(technique: .unitSaturation, variant: .allMines,
                                          premises: [unit(.row(2), total: 2, known: 1, unknown: [21])],
                                          firstGroup: 1, mines: [21], safes: [])
    private static let columnStep = MineStep(technique: .unitSaturation, variant: .allMines,
                                             premises: [unit(.column(0), total: 2, known: 0, unknown: [63, 72])],
                                             firstGroup: 1, mines: [63, 72], safes: [])
    private static let fishStep = MineStep(
        technique: .region, variant: .fish,
        premises: [unit(.row(1), total: 2, known: 1, unknown: [10, 14]),
                   unit(.row(4), total: 2, known: 1, unknown: [37, 41]),
                   unit(.column(1), total: 2, known: 1, unknown: [10, 37, 64]),
                   unit(.column(5), total: 2, known: 1, unknown: [14, 41])],
        firstGroup: 2, mines: [], safes: [64], region: [64], regionMines: 0, regionMaxMines: 0)

    private static func samples() -> [Sample] {
        let brokenRow: MinePremise = unit(.row(2), total: 2, known: 3, unknown: [18])
        let brokenColumn: MinePremise = unit(.column(1), total: 2, known: 0, unknown: [1])
        let brokenClue: MinePremise = clue(10, total: 2, known: 3, unknown: [])
        return [
            // L1 饱和
            Sample(name: "unit.mines row", step: rowStep,
                   golden: "第 3 行还差 1 颗雷，正好只剩第 4 列没定，所以是雷。", key: "mine.explain.unit.mines"),
            Sample(name: "unit.mines column", step: columnStep,
                   golden: "第 1 列还差 2 颗雷，正好只剩第 8、9 行没定，所以是雷。", key: "mine.explain.unit.mines"),
            Sample(name: "unit.mines box",
                   step: MineStep(technique: .unitSaturation, variant: .allMines,
                                  premises: [unit(.box(4), total: 3, known: 1, unknown: [30, 40])], firstGroup: 1,
                                  mines: [30, 40], safes: []),
                   golden: "第 5 宫还差 2 颗雷，正好只剩第 4 行第 4 列和第 5 行第 5 列没定，所以是雷。",
                   key: "mine.explain.unit.mines"),
            Sample(name: "clue.mines one", step: firstCardStep,
                   golden: "第 3 行第 3 列的数字 2周围还差 1 颗雷，正好只剩第 4 行第 2 列没定，所以是雷。",
                   key: "mine.explain.clue.mines"),
            Sample(name: "clue.mines two",
                   step: MineStep(technique: .clueSaturation, variant: .allMines,
                                  premises: [clue(20, total: 3, known: 1, unknown: [28, 29])], firstGroup: 1,
                                  mines: [28, 29], safes: []),
                   golden: "第 3 行第 3 列的数字 3周围还差 2 颗雷，正好只剩第 4 行第 2、3 列没定，所以是雷。",
                   key: "mine.explain.clue.mines"),
            // L2 包含
            Sample(name: "subset clueInUnit safe",
                   step: MineStep(technique: .subset, variant: .clueInUnit,
                                  premises: [clue(10, total: 1, known: 0, unknown: [18, 19]),
                                             unit(.row(2), total: 2, known: 1, unknown: [18, 19, 23, 24])],
                                  firstGroup: 1, mines: [], safes: [23, 24], region: [23, 24], regionMines: 0,
                                  regionMaxMines: 0),
                   golden: "第 2 行第 2 列的数字 1还差的 1 颗雷只能落在第 3 行里，而第 3 行一共也只差 1 颗，所以第 3 行的其余第 6、7 列是安全的。",
                   key: "mine.explain.subset.safe"),
            Sample(name: "subset unitInClue mines",
                   step: MineStep(technique: .subset, variant: .unitInClue,
                                  premises: [unit(.row(2), total: 2, known: 1, unknown: [18, 19]),
                                             clue(10, total: 3, known: 0, unknown: [1, 2, 18, 19])],
                                  firstGroup: 1, mines: [1, 2], safes: [], region: [1, 2], regionMines: 2,
                                  regionMaxMines: 2),
                   golden: "第 2 行第 2 列的数字 3还差 3 颗雷，其中落在第 3 行没定的格子里的正好 1 颗，所以剩下的第 1 行第 2、3 列是雷。",
                   key: "mine.explain.subset.mines"),
            Sample(name: "subset clueInClue safe",
                   step: MineStep(technique: .subset, variant: .clueInClue,
                                  premises: [clue(10, total: 1, known: 0, unknown: [1, 2]),
                                             clue(11, total: 1, known: 0, unknown: [1, 2, 3, 21])],
                                  firstGroup: 1, mines: [], safes: [3, 21], region: [3, 21], regionMines: 0,
                                  regionMaxMines: 0),
                   golden: "第 2 行第 2 列的数字 1还差的 1 颗雷只能落在第 2 行第 3 列周围里，而第 2 行第 3 列周围一共也只差 1 颗，所以第 2 行第 3 列周围的其余第 1、3 行第 4 列是安全的。",
                   key: "mine.explain.subset.safe"),
            Sample(name: "subset unitInUnit mines",
                   step: MineStep(technique: .subset, variant: .unitInUnit,
                                  premises: [unit(.row(4), total: 2, known: 1, unknown: [36, 37]),
                                             unit(.box(3), total: 3, known: 0, unknown: [28, 36, 37, 46])],
                                  firstGroup: 1, mines: [28, 46], safes: [], region: [28, 46], regionMines: 2,
                                  regionMaxMines: 2),
                   golden: "第 4 宫还差 3 颗雷，其中落在第 5 行没定的格子里的正好 1 颗，所以剩下的第 4、6 行第 2 列是雷。",
                   key: "mine.explain.subset.mines"),
            // L3 交叠
            Sample(name: "overlap both",
                   step: MineStep(technique: .overlap, variant: .both,
                                  premises: [unit(.row(2), total: 2, known: 1, unknown: [18, 19, 23]),
                                             clue(10, total: 2, known: 0, unknown: [1, 18, 19])],
                                  firstGroup: 1, mines: [1], safes: [23], region: [18, 19], regionMines: 1,
                                  regionMaxMines: 1),
                   golden: "第 3 行和第 2 行第 2 列周围共用第 3 行第 1、2 列，共用格里正好 1 颗雷：第 3 行的另外第 6 列是安全的，第 2 行第 2 列周围的另外第 1 行第 2 列是雷。",
                   key: "mine.explain.overlap.both"),
            // L4 区域计数
            Sample(name: "region band safe",
                   step: MineStep(technique: .region, variant: .band,
                                  premises: [unit(.row(0), total: 2, known: 1, unknown: [0, 1]),
                                             unit(.row(1), total: 2, known: 1, unknown: [9, 10]),
                                             unit(.box(0), total: 2, known: 0, unknown: [0, 1, 9, 10, 18]),
                                             unit(.box(1), total: 2, known: 2, unknown: [])],
                                  firstGroup: 2, mines: [], safes: [18], region: [18], regionMines: 0,
                                  regionMaxMines: 0),
                   golden: "第 1、2 行还差的 2 颗雷都在第 1、2 宫里，而第 1、2 宫一共也只差 2 颗，所以第 1、2 宫的其余第 3 行第 1 列是安全的。",
                   key: "mine.explain.region.safe"),
            Sample(name: "region stack mines",
                   step: MineStep(technique: .region, variant: .stack,
                                  premises: [unit(.column(0), total: 2, known: 1, unknown: [0, 9]),
                                             unit(.column(1), total: 2, known: 1, unknown: [1, 10]),
                                             unit(.box(0), total: 3, known: 0, unknown: [0, 1, 9, 10, 20]),
                                             unit(.box(3), total: 3, known: 2, unknown: [29])],
                                  firstGroup: 2, mines: [20, 29], safes: [], region: [20, 29], regionMines: 2,
                                  regionMaxMines: 2),
                   golden: "第 1、4 宫一共还差 4 颗雷，其中落在第 1、2 列没定的格子里的正好 2 颗，所以剩下的第 3、4 行第 3 列是雷。",
                   key: "mine.explain.region.mines"),
            Sample(name: "region fish safe", step: fishStep,
                   golden: "第 2、5 行还差的 2 颗雷都在第 2、6 列里，而第 2、6 列一共也只差 2 颗，所以第 2、6 列的其余第 8 行第 2 列是安全的。",
                   key: "mine.explain.region.safe"),
            // L5 排查
            Sample(name: "cases mines, two constraints",
                   step: MineStep(technique: .cases, variant: .allMines,
                                  premises: [unit(.row(2), total: 2, known: 0, unknown: [18, 19, 20]),
                                             clue(10, total: 1, known: 0, unknown: [18, 19])],
                                  firstGroup: 2, mines: [20], safes: [], region: [18, 19, 20], arrangements: 2),
                   golden: "只看第 3 行和第 2 行第 2 列的数字 1，第 3 行第 1、2、3 列一共只有 2 种放法，每一种里第 3 行第 3 列都是雷。",
                   key: "mine.explain.cases.mines"),
            Sample(name: "cases safe, one constraint",
                   step: MineStep(technique: .cases, variant: .allSafe,
                                  premises: [clue(40, total: 2, known: 0, unknown: [30, 31, 32, 48])],
                                  firstGroup: 1, mines: [], safes: [48], region: [30, 31, 32, 48], arrangements: 3),
                   golden: "只看第 5 行第 5 列的数字 2，这 4 格一共只有 3 种放法，每一种里第 6 行第 4 列都是安全的。",
                   key: "mine.explain.cases.safe"),
            Sample(name: "cases both, four constraints",
                   step: MineStep(technique: .cases, variant: .both,
                                  premises: [unit(.row(2), total: 2, known: 0, unknown: [18, 19, 20]),
                                             unit(.column(2), total: 2, known: 0, unknown: [20, 29, 38]),
                                             clue(10, total: 1, known: 0, unknown: [18, 19, 20]),
                                             clue(28, total: 1, known: 0, unknown: [18, 19, 20, 29, 38])],
                                  firstGroup: 4, mines: [20], safes: [29, 38], region: [18, 19, 20, 29, 38],
                                  arrangements: 4),
                   golden: "只看标出的这 4 处，这 5 格一共只有 4 种放法，每一种里第 3 行第 3 列都是雷、第 4、5 行第 3 列都是安全的。",
                   key: "mine.explain.cases.both"),
            // 试探
            Sample(name: "trial asMine now", step: trial(assumedMine: true, chain: 0, broken: brokenRow, tooMany: true),
                   golden: "假设第 3 行第 2 列是雷，第 3 行的雷就多了，所以它是安全的。",
                   key: "mine.explain.trial.asMine.now"),
            Sample(name: "trial asMine chain",
                   step: trial(assumedMine: true, chain: 3, broken: brokenClue, tooMany: false),
                   golden: "假设第 3 行第 2 列是雷，顺着推 3 步，第 2 行第 2 列周围的雷就放不够了，所以它是安全的。",
                   key: "mine.explain.trial.asMine.chain"),
            Sample(name: "trial asSafe now",
                   step: trial(assumedMine: false, chain: 0, broken: brokenColumn, tooMany: false),
                   golden: "假设第 3 行第 2 列是安全的，第 2 列的雷就放不够了，所以它是雷。",
                   key: "mine.explain.trial.asSafe.now"),
            Sample(name: "trial asSafe chain",
                   step: trial(assumedMine: false, chain: 1, broken: brokenClue, tooMany: true),
                   golden: "假设第 3 行第 2 列是安全的，顺着推 1 步，第 2 行第 2 列周围的雷就多了，所以它是雷。",
                   key: "mine.explain.trial.asSafe.chain"),
            // 直接给出
            Sample(name: "reveal mine",
                   step: MineStep(technique: .reveal, variant: .allMines, premises: [], firstGroup: 0, mines: [28],
                                  safes: []),
                   golden: "这一步没有现成的技巧可讲，直接给出答案：第 4 行第 2 列是雷。", key: "mine.explain.reveal.mine"),
            Sample(name: "reveal safe",
                   step: MineStep(technique: .reveal, variant: .allSafe, premises: [], firstGroup: 0, mines: [],
                                  safes: [29]),
                   golden: "这一步没有现成的技巧可讲，直接给出答案：第 4 行第 3 列是安全的。", key: "mine.explain.reveal.safe"),
        ]
    }

    /// Shapes without their own wording (they fall back to 直接给出): the three routine steps, which never get a card
    /// (M7 decision 1 = option B), and an overlap that is not the two-sided shape (not produced by real traces).
    private static func fallbacks() -> [Sample] {
        return [
            Sample(name: "routine unit.safe",
                   step: MineStep(technique: .unitSaturation, variant: .allSafe,
                                  premises: [unit(.row(2), total: 2, known: 2, unknown: [18, 19])], firstGroup: 1,
                                  mines: [], safes: [18, 19]),
                   golden: "这一步没有现成的技巧可讲，直接给出答案：第 3 行第 1、2 列是安全的。", key: "mine.explain.reveal.safe"),
            Sample(name: "routine clue.zero",
                   step: MineStep(technique: .clueSaturation, variant: .allSafe,
                                  premises: [clue(45, total: 0, known: 0, unknown: [46, 54, 55])], firstGroup: 1,
                                  mines: [], safes: [46, 54, 55]),
                   golden: "这一步没有现成的技巧可讲，直接给出答案：这 3 格是安全的。", key: "mine.explain.reveal.safe"),
            Sample(name: "routine clue.safe",
                   step: MineStep(technique: .clueSaturation, variant: .allSafe,
                                  premises: [clue(27, total: 1, known: 1, unknown: [36, 37])], firstGroup: 1,
                                  mines: [], safes: [36, 37]),
                   golden: "这一步没有现成的技巧可讲，直接给出答案：第 5 行第 1、2 列是安全的。", key: "mine.explain.reveal.safe"),
            Sample(name: "overlap one-sided",
                   step: MineStep(technique: .overlap, variant: .allSafe,
                                  premises: [unit(.row(2), total: 2, known: 1, unknown: [18, 19, 23]),
                                             clue(10, total: 2, known: 0, unknown: [1, 18, 19])],
                                  firstGroup: 1, mines: [], safes: [23], region: [18, 19], regionMines: 1,
                                  regionMaxMines: 2),
                   golden: "这一步没有现成的技巧可讲，直接给出答案：第 3 行第 6 列是安全的。", key: "mine.explain.reveal.safe"),
        ]
    }

    // MARK: - zh-Hans

    func testZhHansSentenceGoldens() {
        L10n.use(language: "zh-Hans")
        for sample in MineL10nTests.samples() + MineL10nTests.fallbacks() {
            XCTAssertEqual(S.mineExplainSentence(sample.step), sample.golden, sample.name)
            XCTAssertEqual(S.mineExplainSentence(sample.step, voice: S.ExplainVoice.spoken), sample.golden,
                           sample.name + " (spoken)")
        }
        XCTAssertEqual(S.mineExplainMistake([28]), "第 4 行第 2 列标错了，讲解时当作未定。")
        XCTAssertEqual(S.mineExplainMistake([19, 28, 30]), "有 3 格标错了，讲解时当作未定。")
        XCTAssertEqual(S.mineExplainMistakeTitle, "标错了")
    }

    func testZhHansTitles() {
        L10n.use(language: "zh-Hans")
        let expected: [(MineTechnique, String)] = [
            (.unitSaturation, "饱和"), (.clueSaturation, "饱和"), (.subset, "包含"), (.overlap, "交叠"),
            (.region, "区域计数"), (.cases, "排查"), (.trial, "试探"), (.reveal, "直接给出"),
        ]
        XCTAssertEqual(expected.count, MineTechnique.allCases.count)
        for (technique, title) in expected {
            XCTAssertEqual(S.mineTechniqueName(technique), title, technique.rawValue)
        }
    }

    // MARK: - Keys

    func testKeysFollowTheTemplateKey() {
        var used: Set<String> = []
        for sample in MineL10nTests.samples() {
            let key: String = S.mineExplainKey(sample.step)
            XCTAssertEqual(key, sample.key, sample.name)
            used.insert(key)
            XCTAssertFalse(sample.step.isRoutine, sample.name)
            if sample.step.technique == MineTechnique.trial {
                let suffix: String = (sample.step.trial?.chainSteps ?? 0) > 0 ? ".chain" : ".now"
                XCTAssertEqual(key, sample.step.templateKey + suffix, sample.name)
            } else {
                XCTAssertEqual(key, sample.step.templateKey, sample.name)
            }
        }
        // Every sentence key of the catalog (plan §4.2) is reached by a sample.
        let sentenceKeys: Set<String> = [
            "mine.explain.unit.mines", "mine.explain.clue.mines", "mine.explain.subset.safe",
            "mine.explain.subset.mines", "mine.explain.overlap.both", "mine.explain.region.safe",
            "mine.explain.region.mines", "mine.explain.cases.mines", "mine.explain.cases.safe",
            "mine.explain.cases.both", "mine.explain.trial.asMine.now", "mine.explain.trial.asMine.chain",
            "mine.explain.trial.asSafe.now", "mine.explain.trial.asSafe.chain", "mine.explain.reveal.mine",
            "mine.explain.reveal.safe",
        ]
        XCTAssertEqual(used, sentenceKeys)

        // The documented differences: no wording of their own, so the 直接给出 sentence.
        let templateKeys: [String] = ["mine.explain.unit.safe", "mine.explain.clue.zero", "mine.explain.clue.safe",
                                      "mine.explain.overlap.safe"]
        let fallbacks: [Sample] = MineL10nTests.fallbacks()
        XCTAssertEqual(fallbacks.count, templateKeys.count)
        for (sample, templateKey) in zip(fallbacks, templateKeys) {
            XCTAssertEqual(sample.step.templateKey, templateKey, sample.name)
            XCTAssertEqual(S.mineExplainKey(sample.step), sample.key, sample.name)
            XCTAssertEqual(sample.step.isRoutine, sample.step.technique != MineTechnique.overlap, sample.name)
        }
    }

    // MARK: - Every language

    /// Why `text` is not a finished text in `language`, or nil.
    private static func problem(_ text: String, language: String) -> String? {
        if text.isEmpty {
            return "empty"
        }
        if text.contains("%") || text.contains("@") {
            return "placeholder left"
        }
        // Not just "mine.": an English sentence may end with 「… is a mine.」
        if text.contains("mine.explain") || text.contains("mine.technique") || text.contains("explain.")
            || text.contains("list.") {
            return "key left"
        }
        if language == "en" && L10nGoldens.hasCJK(text) {
            return "CJK in English"
        }
        if language != "en" && !L10nGoldens.hasCJK(text) {
            return "no CJK in Chinese"
        }
        return nil
    }

    @MainActor
    func testEveryFormRendersInEveryLanguage() {
        var steps: [(String, MineStep)] = []
        for sample in MineL10nTests.samples() + MineL10nTests.fallbacks() {
            steps.append((sample.name, sample.step))
        }
        // Real traces of the fixture: from the open cells and from the `mine-progress` marks, every step (the routine
        // ones too: they have no card, but a sentence must never come out broken).
        let board: MinefieldBoard = MineSamplePuzzles.fixture
        let progress: [UInt8] = UITestFixtures.mineProgressState().cells.map { (cell: CellState) -> UInt8 in
            cell.value
        }
        let starts: [(String, [UInt8]?)] = [("givens", nil), ("progress", progress)]
        for (name, values) in starts {
            guard let trace = MineExplainer.trace(board, from: values) else {
                XCTFail(name + ": no trace")
                continue
            }
            XCTAssertEqual(trace.outcome, TraceOutcome.solved, name)
            XCTAssertFalse(trace.hintSteps.isEmpty, name)
            for (index, step) in trace.steps.enumerated() {
                steps.append((name + "#\(index)", step))
            }
            for k in trace.hintSteps {
                XCTAssertEqual(S.mineExplainKey(trace.steps[k]), trace.steps[k].templateKey, name + "#\(k)")
            }
        }

        XCTAssertTrue(L10n.supported.contains("zh-Hans"))
        XCTAssertTrue(L10n.supported.contains("zh-Hant"))
        XCTAssertTrue(L10n.supported.contains("en"))
        var longestEnglish: String = ""
        for language in L10n.supported {
            L10n.use(language: language)
            XCTAssertEqual(L10n.language, language)
            var texts: [(String, String)] = []
            for (name, step) in steps {
                let visible: String = S.mineExplainSentence(step)
                texts.append((name, visible))
                texts.append((name + " spoken", S.mineExplainSentence(step, voice: S.ExplainVoice.spoken)))
                if language == "en" && visible.count > longestEnglish.count {
                    longestEnglish = visible
                }
            }
            for technique in MineTechnique.allCases {
                texts.append(("title " + technique.rawValue, S.mineTechniqueName(technique)))
            }
            texts.append(("mistake title", S.mineExplainMistakeTitle))
            texts.append(("mistake one", S.mineExplainMistake([28])))
            texts.append(("mistake one spoken", S.mineExplainMistake([28], voice: S.ExplainVoice.spoken)))
            texts.append(("mistake many", S.mineExplainMistake([19, 28, 30])))
            var failures: Int = 0
            for (name, text) in texts {
                if let problem = MineL10nTests.problem(text, language: language) {
                    failures += 1
                    if failures <= 20 {
                        XCTFail(language + " " + name + ": " + problem + ": '" + text + "'")
                    }
                }
            }
            XCTAssertEqual(failures, 0, language + ": \(failures) bad minefield explain texts")
        }
        print("[l10n] minefield explain texts per language: \(steps.count) steps")
        print("[l10n] max en minefield sentence \(longestEnglish.count): " + longestEnglish)
    }

    // MARK: - zh-Hant and en drafts

    /// zh-Hant swaps 行 and 列: cell names and units through the shared `explain.*` keys, families through the new
    /// `mine.explain.family.*` drafts.
    func testZhHantSwapsRowsAndColumns() {
        L10n.use(language: "zh-Hant")
        XCTAssertEqual(S.mineExplainSentence(MineL10nTests.rowStep), "第 3 列還差 1 顆雷，正好只剩第 4 行沒定，所以是雷。")
        XCTAssertEqual(S.mineExplainSentence(MineL10nTests.columnStep),
                       "第 1 行還差 2 顆雷，正好只剩第 8、9 列沒定，所以是雷。")
        XCTAssertEqual(S.mineExplainSentence(MineL10nTests.firstCardStep),
                       "第 3 列第 3 行的數字 2周圍還差 1 顆雷，正好只剩第 4 列第 2 行沒定，所以是雷。")
        XCTAssertEqual(S.mineExplainSentence(MineL10nTests.fishStep),
                       "第 2、5 列還差的 2 顆雷都在第 2、6 行裡，而第 2、6 行一共也只差 2 顆，所以第 2、6 行的其餘第 8 列第 2 行是安全的。")
        XCTAssertEqual(S.mineExplainMistake([28]), "第 4 列第 2 行標錯了，講解時當作未定。")
        XCTAssertEqual(S.mineExplainMistakeTitle, "標錯了")
        XCTAssertEqual(S.mineTechniqueName(MineTechnique.trial), "試探")
    }

    /// English drafts: the sentence starts with a capital letter and the mine count takes its plural form.
    func testEnglishDraftsUsePlurals() {
        L10n.use(language: "en")
        XCTAssertEqual(S.mineExplainSentence(MineL10nTests.firstCardStep),
                       "The 2 in row 3, column 3 needs 1 more mine around it and has exactly that many undecided "
                       + "neighbors left (row 4, column 2), so every one of them is a mine.")
        XCTAssertEqual(S.mineExplainSentence(MineL10nTests.columnStep),
                       "Column 1 needs 2 more mines and has exactly that many undecided cells left (rows 8 and 9), "
                       + "so every one of them is a mine.")
        XCTAssertEqual(S.mineExplainMistake([28]),
                       "The mark in row 4, column 2 is wrong; the explanation treats it as undecided.")
        XCTAssertEqual(S.mineExplainMistake([19, 28, 30]),
                       "3 marks are wrong; the explanation treats them as undecided.")
        let chain: MineStep = MineL10nTests.trial(
            assumedMine: true, chain: 1,
            broken: MineL10nTests.unit(.row(2), total: 2, known: 3, unknown: [18]), tooMany: true)
        XCTAssertEqual(S.mineExplainSentence(chain),
                       "If row 3, column 2 were a mine, after 1 step, row 3 would have too many mines, so it is safe.")
    }
}
