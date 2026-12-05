import XCTest
import SudokuCore
@testable import Sudoku

/// APP-19 (PLAN-explain-flow-v2 §2, §5.2): the card flow of explain mode. 提示 opens on card 0 (the mistake card, or
/// the answer card of the next digit), ◀ ▶ move one card, ⏭ goes to the next chapter, ✓ fills the chapter's digit from
/// any of its cards, the counter counts only the digit's steps. Real traces of the UI fixtures (`killer-progress`: rows
/// 1-3 solved, chapter 1 = r4c7 5 after the 24-cage; `classic-progress`: the wrong 5 at r5c2, chapter 1 = r2c2 7) on a
/// hermetic `AppModel` (`isUITest`: temporary storage; fixtures never save). Python port: orch scratch/app19.
final class ExplainFlowTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    private static func killerProgressValues() -> [UInt8] {
        let p: Puzzle = SamplePuzzles.killerFixture
        var values: [UInt8] = p.givens
        for i in 0..<27 {
            values[i] = p.solution[i]
        }
        return values
    }

    /// The index of the first card of `chapter`.
    @MainActor
    private static func firstCard(of chapter: Int, in model: ExplainModel) -> Int? {
        return model.cards.firstIndex { (card: ExplainCard) -> Bool in card.chapter == chapter }
    }

    // MARK: - Cards

    func testCardsShape() {
        let chapters: [ExplainChapter] = [
            ExplainChapter(target: 2, support: [0, 1], complete: true),
            ExplainChapter(target: 3, support: [], complete: true),
            ExplainChapter(target: 5, support: [4], complete: false),
        ]
        let withMistake: [ExplainCard] = ExplainModel.cards(chapters: chapters, mistake: true)
        let expected: [ExplainCard] = [
            .goal(chapter: 0),
            .step(chapter: 0, step: 0, ordinal: 1, count: 3),
            .step(chapter: 0, step: 1, ordinal: 2, count: 3),
            .step(chapter: 0, step: 2, ordinal: 3, count: 3),
            .step(chapter: 1, step: 3, ordinal: 1, count: 1),
            .goal(chapter: 2),
            .step(chapter: 2, step: 4, ordinal: 1, count: 2),
            .step(chapter: 2, step: 5, ordinal: 2, count: 2),
        ]
        XCTAssertEqual(withMistake, [ExplainCard.mistake] + expected)
        XCTAssertEqual(ExplainModel.cards(chapters: chapters, mistake: false), expected)
        XCTAssertEqual(ExplainModel.cards(chapters: [], mistake: true), [ExplainCard.mistake])
        XCTAssertNil(ExplainCard.mistake.chapter)
        XCTAssertEqual(ExplainCard.goal(chapter: 2).chapter, 2)
    }

    // MARK: - Opening and navigation

    @MainActor
    func testKillerOpensOnAnswerCard() async {
        L10n.use(language: "zh-Hans")
        let model = ExplainModel(puzzle: SamplePuzzles.killerFixture, playerValues: ExplainFlowTests.killerProgressValues(),
                                 focus: nil, loadKey: 1)
        await model.load()
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.currentCard, ExplainCard.goal(chapter: 0))
        XCTAssertEqual(model.title, "下一个数")
        XCTAssertEqual(model.title, S.explainNextDigit)
        XCTAssertEqual(model.sentence, S.explainGoal(33, digit: 5, steps: 2, voice: S.ExplainVoice.visible))
        XCTAssertEqual(model.sentence, "第 4 行第 7 列填 5。下面 2 步说明为什么。")
        XCTAssertEqual(model.spokenSentence, S.explainGoal(33, digit: 5, steps: 2, voice: S.ExplainVoice.spoken))
        XCTAssertNil(model.counter)
        XCTAssertNil(model.currentStep)
        XCTAssertNil(model.lessonEntry)
        XCTAssertEqual(model.chips, [])
        XCTAssertEqual(model.chapterTarget, CellDigit(cell: 33, digit: 5))
        XCTAssertFalse(model.canGoBack)
        XCTAssertTrue(model.canGoForward)

        model.goForward()
        XCTAssertEqual(model.counter?.ordinal, 1)
        XCTAssertEqual(model.counter?.count, 2)
        XCTAssertEqual(model.currentStep?.technique, Technique.cageCombination)
        XCTAssertEqual(model.currentStep?.cages, [6])
        XCTAssertTrue(model.sentence.contains("24 − 19 = 5"), model.sentence)
        XCTAssertEqual(model.chapterTarget, CellDigit(cell: 33, digit: 5))

        model.goForward()
        XCTAssertEqual(model.counter?.ordinal, 2)
        XCTAssertEqual(model.counter?.count, 2)
        XCTAssertEqual(model.currentStep?.technique, Technique.nakedSingle)
        XCTAssertEqual(model.currentStep?.placements, [CellDigit(cell: 33, digit: 5)])
        XCTAssertEqual(model.title, "唯余")
        XCTAssertTrue(model.sentence.hasPrefix("第 4 行第 7 列："), model.sentence)

        model.goBack()
        model.goBack()
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.currentCard, ExplainCard.goal(chapter: 0))

        // ⏭ from the answer card: chapter 2's first card (r8c4 = 8 also needs one earlier step).
        let next: Int? = ExplainFlowTests.firstCard(of: 1, in: model)
        XCTAssertNotNil(next)
        XCTAssertEqual(model.nextChapterCardIndex, next)
        model.goToNextDigit()
        XCTAssertEqual(model.position, next)
        XCTAssertEqual(model.chapterIndex, 1)
        XCTAssertEqual(model.currentCard, ExplainCard.goal(chapter: 1))
        XCTAssertEqual(model.chapterTarget, CellDigit(cell: 66, digit: 8))
        XCTAssertFalse(model.sentence.contains("第 4 行第 7 列填 5"))

        // The last card has nowhere to go.
        while model.canGoForward {
            model.goForward()
        }
        XCTAssertNil(model.nextChapterCardIndex)
        XCTAssertEqual(model.position, model.cards.count - 1)
    }

    @MainActor
    func testMistakeCardThenChapterOne() async {
        L10n.use(language: "zh-Hans")
        let state: GameState = UITestFixtures.classicProgressState()
        let values: [UInt8] = state.cells.map { (cell: CellState) -> UInt8 in cell.value }
        let model = ExplainModel(puzzle: state.puzzle, playerValues: values, focus: nil, loadKey: 1)
        await model.load()
        XCTAssertEqual(model.position, 0)
        XCTAssertTrue(model.isMistakeCard)
        XCTAssertEqual(model.currentCard, ExplainCard.mistake)
        XCTAssertNil(model.counter)
        XCTAssertNil(model.chapterTarget)
        XCTAssertEqual(model.title, S.explainMistakeTitle)
        XCTAssertTrue(model.sentence.contains("第 5 行第 2 列"), model.sentence)
        XCTAssertFalse(model.canGoBack)
        XCTAssertEqual(model.nextChapterCardIndex, 1)

        model.goForward()
        XCTAssertEqual(model.position, 1)
        XCTAssertEqual(model.currentCard, ExplainCard.step(chapter: 0, step: 0, ordinal: 1, count: 1))
        XCTAssertNil(model.counter)
        XCTAssertEqual(model.chapterTarget, CellDigit(cell: 10, digit: 7))
        XCTAssertEqual(model.title, "唯余")
        XCTAssertTrue(model.sentence.hasPrefix("第 2 行第 2 列："), model.sentence)

        model.goBack()
        XCTAssertTrue(model.isMistakeCard)
        model.goToNextDigit()
        XCTAssertEqual(model.position, 1)
        // ⏭ on a one-card chapter: the next chapter's card.
        model.goToNextDigit()
        XCTAssertEqual(model.chapterIndex, 1)
    }

    // MARK: - 填入

    @MainActor
    func testApplyFromAnyCard() async {
        L10n.use(language: "zh-Hans")
        let app: AppModel = ExplainFlowTests.makeApp()
        let game: GameModel = UITestFixtures.killerProgress(app: app)
        XCTAssertFalse(game.assisted)
        game.openExplain()
        XCTAssertTrue(game.assisted)
        XCTAssertEqual(game.state.hintsUsed, 0)
        guard let explain = game.explain else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertNil(game.explainApplyCell, "nothing to fill while loading")
        await explain.load()
        XCTAssertEqual(explain.currentCard, ExplainCard.goal(chapter: 0))
        XCTAssertEqual(game.explainApplyCell, 33)
        explain.goForward()
        XCTAssertEqual(game.explainApplyCell, 33, "support card")
        explain.goForward()
        XCTAssertEqual(game.explainApplyCell, 33, "placing card")
        explain.goBack()
        game.applyExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertEqual(game.state.cells[33].value, 5)
        XCTAssertTrue(game.assisted)
        XCTAssertEqual(explain.chapterIndex, 1)
        XCTAssertEqual(explain.position, ExplainFlowTests.firstCard(of: 1, in: explain))
        XCTAssertEqual(game.explainApplyCell, 66)

        // From the givens there is nothing to fill.
        game.toggleExplainSource()
        guard let fromGivens = game.explain else {
            XCTFail("explain closed")
            return
        }
        await fromGivens.load()
        XCTAssertTrue(fromGivens.fromGivens)
        XCTAssertNil(game.explainApplyCell)

        // The mistake card fills nothing.
        let other: GameModel = UITestFixtures.classicProgress(app: app)
        other.openExplain()
        guard let mistake = other.explain else {
            XCTFail("explain did not open")
            return
        }
        await mistake.load()
        XCTAssertTrue(mistake.isMistakeCard)
        XCTAssertNil(other.explainApplyCell)
        mistake.goForward()
        XCTAssertEqual(other.explainApplyCell, 10)
    }

    @MainActor
    func testSecondOpenStartsOver() async {
        let app: AppModel = ExplainFlowTests.makeApp()
        let game: GameModel = UITestFixtures.killerProgress(app: app)
        game.openExplain()
        guard let first = game.explain else {
            XCTFail("explain did not open")
            return
        }
        await first.load()
        first.goForward()
        first.goForward()
        XCTAssertEqual(first.position, 2)
        let firstKey: Int = first.loadKey
        game.closeExplain()
        XCTAssertNil(game.explain)
        game.openExplain()
        guard let second = game.explain else {
            XCTFail("explain did not reopen")
            return
        }
        XCTAssertNotEqual(second.loadKey, firstKey)
        await second.load()
        XCTAssertEqual(second.position, 0)
        XCTAssertEqual(second.currentCard, ExplainCard.goal(chapter: 0))
        XCTAssertEqual(second.chapterTarget, CellDigit(cell: 33, digit: 5))
        // 「从头讲」 then 「从当前讲」: card 0 each time.
        second.goForward()
        game.toggleExplainSource()
        guard let givens = game.explain else {
            XCTFail("explain closed")
            return
        }
        await givens.load()
        XCTAssertTrue(givens.fromGivens)
        XCTAssertEqual(givens.position, 0)
        game.toggleExplainSource()
        guard let current = game.explain else {
            XCTFail("explain closed")
            return
        }
        await current.load()
        XCTAssertFalse(current.fromGivens)
        XCTAssertEqual(current.position, 0)
        XCTAssertEqual(current.currentCard, ExplainCard.goal(chapter: 0))
    }

    // MARK: - Hook

    @MainActor
    func testFocusHook() async {
        let state: GameState = UITestFixtures.classicProgressState()
        let values: [UInt8] = state.cells.map { (cell: CellState) -> UInt8 in cell.value }
        let classic = ExplainModel(puzzle: state.puzzle, playerValues: values, focus: Technique.hiddenSingle,
                                   loadKey: 1)
        await classic.load()
        XCTAssertTrue(classic.fromGivens, "the current board has no hidden single card")
        XCTAssertEqual(classic.currentStep?.technique, Technique.hiddenSingle)
        XCTAssertEqual(classic.position, 3)
        XCTAssertNil(classic.counter)

        let killer = ExplainModel(puzzle: SamplePuzzles.killerFixture,
                                  playerValues: ExplainFlowTests.killerProgressValues(),
                                  focus: Technique.cageCombination, loadKey: 1)
        await killer.load()
        XCTAssertFalse(killer.fromGivens)
        XCTAssertEqual(killer.position, 1)
        XCTAssertEqual(killer.currentStep?.technique, Technique.cageCombination)
        XCTAssertEqual(killer.counter?.ordinal, 1)
        XCTAssertEqual(killer.counter?.count, 2)
    }

    // MARK: - Board

    @MainActor
    func testGoalScene() async {
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        let model = ExplainModel(puzzle: puzzle, playerValues: ExplainFlowTests.killerProgressValues(), focus: nil,
                                 loadKey: 1)
        await model.load()
        let goal: ExplainScene = model.scene(cages: puzzle.cages)
        XCTAssertEqual(goal.cells[33].fill, ExplainFill.target)
        XCTAssertEqual(goal.cells[33].placing, 5)
        XCTAssertEqual(goal.cells.filter { (c: ExplainCell) -> Bool in c.dimmed }.count, 0)
        XCTAssertEqual(goal.spoken, [33])
        XCTAssertEqual(goal.outlined, [])

        model.goForward()
        let support: ExplainScene = model.scene(cages: puzzle.cages)
        XCTAssertEqual(support.cells[33].fill, ExplainFill.target)
        XCTAssertFalse(support.cells[33].dimmed)
        XCTAssertEqual(support.cells[33].placing, 0)
        XCTAssertEqual(support.spoken.first, 33)
        XCTAssertEqual(support.outlined, [6])

        model.goForward()
        let placing: ExplainScene = model.scene(cages: puzzle.cages)
        XCTAssertEqual(placing.cells[33].fill, ExplainFill.target)
        XCTAssertEqual(placing.cells[33].placing, 5)
    }

    // MARK: - APP-19 review fixes

    /// B2: `killer-progress` with a wrong 1 at r4c7 (its digit is 5) and a wrong 9 at r9c3 (its digit is 8, placed in
    /// chapter 7). The mistake card shows both; after ✓ on chapter 1 (r4c7 = 5) chapter 2's answer card (r8c4 = 8)
    /// draws the 5 of its snapshot, not the old wrong 1. Chapter 2's support card (trace step 13, before r4c7 was
    /// placed) keeps r4c7 blank: neither the 5 its snapshot predates nor the corrected 1 (APP-19 re-review B2). The
    /// uncorrected 9 at r9c3 still draws, and the mistake card is unchanged.
    @MainActor
    func testAnswerCardKeepsCorrectedDigit() async {
        let app: AppModel = ExplainFlowTests.makeApp()
        let game: GameModel = UITestFixtures.killerProgress(app: app)
        let puzzle: Puzzle = game.state.puzzle
        XCTAssertEqual(puzzle.solution[33], 5)
        XCTAssertEqual(puzzle.solution[74], 8)
        game.select(33)
        game.input(digit: 1)
        XCTAssertEqual(game.state.cells[33].value, 1)
        game.select(74)
        game.input(digit: 9)
        XCTAssertEqual(game.state.cells[74].value, 9)
        game.openExplain()
        guard let explain = game.explain else {
            XCTFail("explain did not open")
            return
        }
        await explain.load()
        XCTAssertEqual(explain.wrongCells, [33, 74])
        XCTAssertEqual(explain.correctedCells, [])
        XCTAssertTrue(explain.isMistakeCard)
        let mistake: ExplainScene = explain.scene(cages: puzzle.cages)
        XCTAssertEqual(mistake.cells[33].wrongDigit, 1)
        XCTAssertEqual(mistake.cells[33].fill, ExplainFill.wrong)
        XCTAssertEqual(mistake.cells[33].value, 0)
        XCTAssertEqual(mistake.cells[74].wrongDigit, 9)

        explain.goForward()
        XCTAssertEqual(explain.currentCard, ExplainCard.goal(chapter: 0))
        XCTAssertEqual(explain.chapterTarget, CellDigit(cell: 33, digit: 5))
        let first: ExplainScene = explain.scene(cages: puzzle.cages)
        XCTAssertEqual(first.cells[33].placing, 5)
        XCTAssertEqual(first.cells[33].wrongDigit, 0)
        XCTAssertEqual(first.cells[33].fill, ExplainFill.target)

        XCTAssertEqual(game.explainApplyCell, 33)
        game.applyExplainedStep()
        XCTAssertEqual(game.state.cells[33].value, 5)
        XCTAssertEqual(explain.currentCard, ExplainCard.goal(chapter: 1))
        XCTAssertEqual(explain.chapterTarget, CellDigit(cell: 66, digit: 8))
        let answer: ExplainScene = explain.scene(cages: puzzle.cages)
        XCTAssertEqual(answer.cells[33].value, 5, "the answer card must draw the digit of its snapshot")
        XCTAssertEqual(answer.cells[33].wrongDigit, 0, "the corrected wrong digit is drawn again")
        XCTAssertNotEqual(answer.cells[33].fill, ExplainFill.wrong)
        XCTAssertEqual(answer.cells[66].placing, 8)
        XCTAssertEqual(answer.cells[66].fill, ExplainFill.target)
        XCTAssertEqual(explain.correctedCells, [33])
        XCTAssertEqual(answer.cells[74].wrongDigit, 9, "an uncorrected wrong digit must still draw")

        // ▶ to chapter 2's support card: trace step 13, whose snapshot predates r4c7 = 5. The cell stays blank (the
        // historical board), and the 1 corrected by ✓ is not drawn over it.
        explain.goForward()
        XCTAssertEqual(explain.currentCard, ExplainCard.step(chapter: 1, step: 13, ordinal: 1, count: 2))
        XCTAssertEqual(explain.currentBoard?.values[33], 0)
        let support: ExplainScene = explain.scene(cages: puzzle.cages)
        XCTAssertEqual(support.cells[33].wrongDigit, 0, "the corrected wrong digit is drawn on a support card")
        XCTAssertEqual(support.cells[33].value, 0, "a digit placed later is drawn into an earlier snapshot")
        XCTAssertEqual(support.cells[33].placing, 0)
        XCTAssertNotEqual(support.cells[33].fill, ExplainFill.wrong)
        XCTAssertEqual(support.cells[74].wrongDigit, 9, "an uncorrected wrong digit must still draw")

        // Chapter 2's placing card (its board is after r4c7 = 5) draws the 5 too. Its support step comes earlier in
        // the trace, before r4c7 is placed, so that card's snapshot still has r4c7 empty.
        let chapterTwo: CellDigit = CellDigit(cell: 66, digit: 8)
        while explain.chapterIndex == 1 && explain.canGoForward {
            if explain.currentStep?.placements.first == chapterTwo {
                break
            }
            explain.goForward()
        }
        XCTAssertEqual(explain.currentStep?.placements.first, chapterTwo)
        let placing: ExplainScene = explain.scene(cages: puzzle.cages)
        XCTAssertEqual(placing.cells[33].value, 5)
        XCTAssertEqual(placing.cells[33].wrongDigit, 0)
        XCTAssertNotEqual(placing.cells[33].fill, ExplainFill.wrong)

        // The mistake card is the list at open: back on card 0 both red digits are there.
        while explain.canGoBack {
            explain.goBack()
        }
        XCTAssertTrue(explain.isMistakeCard)
        let again: ExplainScene = explain.scene(cages: puzzle.cages)
        XCTAssertEqual(again.cells[33].wrongDigit, 1)
        XCTAssertEqual(again.cells[74].wrongDigit, 9)

        // A source switch drops the corrections; reopening starts a fresh explanation of the board as it is now.
        explain.toggleSource(newKey: 99)
        XCTAssertEqual(explain.correctedCells, [])
        game.closeExplain()
        game.openExplain()
        XCTAssertEqual(game.explain?.correctedCells, [])
        XCTAssertEqual(game.explain?.wrongCells, [74])
    }

    /// APP-18 review N1: one opening announcement per load (none while loading), again after a source switch.
    @MainActor
    func testOpeningAnnouncementOncePerLoad() async {
        let model = ExplainModel(puzzle: SamplePuzzles.killerFixture,
                                 playerValues: ExplainFlowTests.killerProgressValues(), focus: nil, loadKey: 1)
        XCTAssertFalse(model.claimAnnouncement(), "nothing to announce while loading")
        await model.load()
        XCTAssertTrue(model.claimAnnouncement())
        XCTAssertFalse(model.claimAnnouncement(), "a rebuilt panel must not announce again")
        await model.load()
        XCTAssertFalse(model.claimAnnouncement(), "load() with nothing to do is no new load")
        model.toggleSource(newKey: 2)
        XCTAssertFalse(model.claimAnnouncement())
        await model.load()
        XCTAssertTrue(model.claimAnnouncement())
        XCTAssertFalse(model.claimAnnouncement())
    }

    /// APP-19 re-review R1: one announcement per card identity (load, card index). A focused load (the hook opens on
    /// card 1) changes the position and the loading state: the panel asks twice and a rebuilt panel asks again, but
    /// only the first claim succeeds. Every ◀ ▶ ⏭ move claims its new card once; a source switch's new load claims
    /// its opening card even at the same index.
    @MainActor
    func testAnnouncementOncePerCard() async {
        let model = ExplainModel(puzzle: SamplePuzzles.killerFixture,
                                 playerValues: ExplainFlowTests.killerProgressValues(),
                                 focus: Technique.cageCombination, loadKey: 1)
        XCTAssertFalse(model.claimAnnouncement(), "nothing to announce while loading")
        await model.load()
        XCTAssertEqual(model.position, 1)
        XCTAssertTrue(model.claimAnnouncement(), "the focused opening card")
        XCTAssertFalse(model.claimAnnouncement(), "the second observer of the same load")
        XCTAssertFalse(model.claimAnnouncement(), "a rebuilt panel")
        model.goForward()
        XCTAssertTrue(model.claimAnnouncement())
        XCTAssertFalse(model.claimAnnouncement())
        model.goBack()
        XCTAssertTrue(model.claimAnnouncement(), "back on card 1: a new move")
        XCTAssertFalse(model.claimAnnouncement())
        model.goToNextDigit()
        XCTAssertGreaterThan(model.position, 1)
        XCTAssertTrue(model.claimAnnouncement())
        XCTAssertFalse(model.claimAnnouncement())
        model.toggleSource(newKey: 2)
        XCTAssertFalse(model.claimAnnouncement(), "nothing while the new trace loads")
        await model.load()
        XCTAssertEqual(model.position, 0)
        XCTAssertTrue(model.claimAnnouncement(), "the new load's opening card")
        XCTAssertFalse(model.claimAnnouncement())
    }

    /// B2 at the scene level: only wrong cells still empty in the snapshot keep their red digit.
    func testGoalSceneDrawsWrongDigitsOnlyInEmptyCells() {
        var values: [UInt8] = [UInt8](repeating: 0, count: 81)
        values[33] = 5
        let board: BoardSnapshot = BoardSnapshot(values: values, candidates: [UInt16](repeating: 0, count: 81))
        let givens: [Bool] = [Bool](repeating: false, count: 81)
        var wrongValues: [UInt8] = [UInt8](repeating: 0, count: 81)
        wrongValues[33] = 1
        wrongValues[40] = 3
        XCTAssertEqual(ExplainScene.openWrong([33, 40], values: values), [40])
        let scene: ExplainScene = ExplainScene.goal(board: board, cell: 66, digit: 8, givens: givens, wrong: [33, 40],
                                                    wrongValues: wrongValues)
        XCTAssertEqual(scene.cells[33].value, 5)
        XCTAssertEqual(scene.cells[33].wrongDigit, 0)
        XCTAssertEqual(scene.cells[33].fill, ExplainFill.none)
        XCTAssertEqual(scene.cells[40].value, 0)
        XCTAssertEqual(scene.cells[40].wrongDigit, 3)
        XCTAssertEqual(scene.cells[40].fill, ExplainFill.wrong)
        XCTAssertEqual(scene.cells[66].placing, 8)
        XCTAssertEqual(scene.cells[66].fill, ExplainFill.target)
        XCTAssertEqual(scene.spoken, [66])
    }

    /// B4 (D8): a trial whose dead cell is the chapter's cell (as support step 53 of e2/puzzles.jsonl#39 at r3c6)
    /// draws it red on its own; on a support card of that chapter `markGoal` gives it the target fill and keeps the
    /// trial's candidate markings.
    func testTrialDeadCellOnChapterCellHasTargetFill() {
        var cands: [UInt16] = [UInt16](repeating: 0x1FF, count: 81)
        cands[23] = 0
        let board: BoardSnapshot = BoardSnapshot(values: [UInt8](repeating: 0, count: 81), candidates: cands)
        let trial: TrialFacts = TrialFacts(assumption: CellDigit(cell: 5, digit: 2), chain: 2, deadCell: 23,
                                           deadHouse: nil)
        let step: SolveStep = SolveStep(technique: Technique.trial, variant: StepVariant.plain, placements: [],
                                        eliminations: [CellDigit(cell: 5, digit: 2)], cells: [5],
                                        digits: Board.bit(2), houses: [], trial: trial)
        let evidence: StepEvidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [],
                                                  blockedEarlier: [], changed: [], cage: nil, region: nil)
        let givens: [Bool] = [Bool](repeating: false, count: 81)
        var scene: ExplainScene = ExplainScene.make(step: step, board: board, givens: givens, wrong: [],
                                                    wrongValues: [], cages: [], evidence: evidence)
        XCTAssertEqual(scene.cells[23].fill, ExplainFill.wrong, "the trial alone marks its dead cell")
        let deadBefore: ExplainCell = scene.cells[23]
        let assumedBefore: ExplainCell = scene.cells[5]
        XCTAssertEqual(assumedBefore.fill, ExplainFill.target)
        XCTAssertEqual(assumedBefore.struck, Board.bit(2))
        scene.markGoal(23)
        XCTAssertEqual(scene.cells[23].fill, ExplainFill.target)
        XCTAssertFalse(scene.cells[23].dimmed)
        XCTAssertEqual(scene.cells[23].candidates, deadBefore.candidates)
        XCTAssertEqual(scene.cells[23].struck, deadBefore.struck)
        XCTAssertEqual(scene.cells[5], assumedBefore, "the trial's assumption keeps its markings")
        XCTAssertEqual(scene.spoken.first, 23)
    }

    /// e2/puzzles.jsonl#39 (killer k5, no givens; the review's B4 case): on every answer and step card the chapter's
    /// cell has the target fill and is not dimmed, including support trials whose dead cell is that cell.
    @MainActor
    func testChapterCellIsTargetOnEveryCardOfE2Sample39() async {
        let digits: String = "584319627273654189169872534418736295937425861625981743341568972892147356756293418"
        let solution: [UInt8] = digits.compactMap { (c: Character) -> UInt8? in
            guard let v = c.wholeNumberValue else { return nil }
            return UInt8(v)
        }
        XCTAssertEqual(solution.count, 81)
        let layout: [([Int], Int)] = [
            ([0, 1, 2, 10, 19], 30), ([3], 3), ([4, 5, 6], 16), ([7, 8, 16], 17), ([9, 18, 27], 7),
            ([11, 12, 20, 21], 26), ([13], 5), ([14, 22, 23], 13), ([15], 1), ([17], 9), ([24, 32, 33], 13),
            ([25, 26, 34, 35], 21), ([28, 29], 9), ([30, 31], 10), ([36, 37, 38, 45, 46], 27),
            ([39, 47, 48, 49, 56], 27), ([40, 41], 7), ([42, 50, 51], 16), ([43, 44, 53, 62], 12),
            ([52, 61, 70, 71], 22), ([54, 55, 63], 15), ([57, 58, 66], 12), ([59, 60, 68, 69, 78], 31),
            ([64, 72, 73], 21), ([65, 74], 8), ([67, 75, 76, 77], 18), ([79, 80], 9),
        ]
        var cages: [Cage] = []
        for entry in layout {
            cages.append(Cage(cells: entry.0, sum: entry.1))
        }
        let empty: [UInt8] = [UInt8](repeating: 0, count: 81)
        let puzzle: Puzzle = Puzzle(mode: GameMode.killer, givens: empty, solution: solution, cages: cages)
        let model = ExplainModel(puzzle: puzzle, playerValues: empty, focus: nil, loadKey: 1)
        await model.load()
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.isUnavailable)
        XCTAssertGreaterThanOrEqual(model.cards.count, 81)
        var deadOnTarget: Int = 0
        var checked: Int = 0
        while true {
            if let target = model.chapterTarget {
                let scene: ExplainScene = model.scene(cages: puzzle.cages)
                let place: String = "card \(model.position) \(String(describing: model.currentCard))"
                XCTAssertEqual(scene.cells[target.cell].fill, ExplainFill.target, place)
                XCTAssertFalse(scene.cells[target.cell].dimmed, place)
                if model.currentStep?.trial?.deadCell == target.cell {
                    deadOnTarget += 1
                }
                checked += 1
            }
            if !model.canGoForward {
                break
            }
            model.goForward()
        }
        XCTAssertEqual(checked, model.cards.count)
        // Informational: the Python port finds such trials (support step 53 of the chapter of r3c6 = 2).
        print("e2#39: \(checked) cards, \(deadOnTarget) with a trial dead cell on the chapter's cell")
    }
}
