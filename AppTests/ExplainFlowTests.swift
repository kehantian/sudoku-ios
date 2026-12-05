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
}
