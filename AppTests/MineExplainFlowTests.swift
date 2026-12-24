import XCTest
import SudokuCore
@testable import Sudoku

/// Minefield M7c (plan §3.1, §3.2, §4.3; KT decisions of 2026-12-21): the model part of the minefield explain mode on
/// the UI-test fixtures (`MineSamplePuzzles.fixture`, N = 2, solved by saturation alone).
/// - Decision 1 = option B: cards are the mistake card and one card per hint step; routine 「其余安全」 steps have no
///   card, their safe cells are light rings on the explain board (`MineExplainScene.routineRings`).
/// - Decision 2: 「从头讲 / 从当前讲」 (`GameModel.toggleExplainSource`), ✓ hidden while told from the open cells.
/// In M7c the 提示 key is still disabled, so the tests call `GameModel.openMineExplain` directly.
///
/// Pinned values (the `mine-progress` trace: 28 steps, hint steps 2, 6, 8, 11, 15, 17, 19, 22, 23, 27; from the open
/// cells: 34 steps, 14 hint steps) come from a Python model of the L1 scan, the same one as M7a's
/// `testFirstHintStepOfTheMineProgressFixture`; they must be confirmed by the first macOS run.
final class MineExplainFlowTests: XCTestCase {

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

    /// Opens the minefield explain mode as 提示 will (M7d) and waits for the trace.
    @MainActor
    private static func open(_ game: GameModel) async -> MineExplainModel? {
        game.openMineExplain()
        await game.mineExplain?.load()
        return game.mineExplain
    }

    @MainActor
    private static func values(_ game: GameModel) -> [UInt8] {
        return game.state.cells.map { (cell: CellState) -> UInt8 in cell.value }
    }

    /// The hint steps of the `mine-progress` marks (indices into the trace).
    private static let progressHintSteps: [Int] = [2, 6, 8, 11, 15, 17, 19, 22, 23, 27]
    private static let firstSentence: String = "第 3 行第 3 列的数字 2周围还差 1 颗雷，正好只剩第 4 行第 2 列没定，所以是雷。"
    private static let secondSentence: String = "第 1 列还差 2 颗雷，正好只剩第 8、9 行没定，所以是雷。"

    // MARK: - Opening

    @MainActor
    func testOpeningSetsAssistedOnly() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        XCTAssertFalse(game.explainOpen)
        XCTAssertFalse(game.assisted)

        // M7d: the 提示 key's entry point opens the minefield explanation (never the sudoku one).
        game.openExplain()
        XCTAssertTrue(game.explainOpen)
        XCTAssertNil(game.explain)
        XCTAssertTrue(game.assisted, "opening is help (sticky)")
        XCTAssertEqual(game.state.hintsUsed, 0, "only 「填入」 counts a hint")
        guard let model = game.mineExplain else {
            XCTFail("no minefield explain model")
            return
        }
        XCTAssertTrue(model.isLoading)
        XCTAssertFalse(model.fromGivens)
        XCTAssertTrue(model.showsApply)
        XCTAssertEqual(model.title, "讲解")
        XCTAssertNil(model.currentCard)
        XCTAssertFalse(model.claimAnnouncement(), "nothing to announce while loading")
        XCTAssertEqual(game.mineExplainApplyCells, [], "✓ is disabled while loading")
        XCTAssertEqual(model.wrongCells, [])
        XCTAssertEqual(model.playerValues, MineExplainFlowTests.values(game))

        // Opening again, of either kind, changes nothing.
        game.openMineExplain()
        XCTAssertTrue(game.mineExplain === model)
        game.openExplain()
        XCTAssertNil(game.explain)
        XCTAssertTrue(game.mineExplain === model)
        XCTAssertFalse(game.canAutoNote)

        await model.load()
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.isUnavailable)
        XCTAssertEqual(game.state.hintsUsed, 0)
    }

    @MainActor
    func testFirstCardIsTheFirstHintStepAndCardsSkipRoutineSteps() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        guard let model = await MineExplainFlowTests.open(game), let data = model.data else {
            XCTFail("no explanation")
            return
        }
        XCTAssertEqual(data.trace.outcome, TraceOutcome.solved)
        XCTAssertEqual(data.stepCount, 28)
        XCTAssertEqual(data.hintSteps, MineExplainFlowTests.progressHintSteps)
        XCTAssertEqual(data.hintSteps, data.trace.hintSteps)
        let expected: [MineExplainCard] = MineExplainFlowTests.progressHintSteps.map { (k: Int) -> MineExplainCard in
            MineExplainCard.step(k)
        }
        XCTAssertEqual(model.cards, expected, "one card per hint step, no mistake card")
        for card in model.cards {
            guard case .step(let k) = card else {
                XCTFail("unexpected card")
                continue
            }
            XCTAssertFalse(data.trace.steps[k].isRoutine, "card for routine step \(k)")
        }
        XCTAssertTrue(data.trace.steps[0].isRoutine)
        XCTAssertTrue(data.trace.steps[1].isRoutine)

        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(2))
        XCTAssertEqual(model.currentStepIndex, 2)
        XCTAssertEqual(model.currentStep?.technique, MineTechnique.clueSaturation)
        XCTAssertEqual(model.currentStep?.mines, [28])
        XCTAssertEqual(model.title, "饱和")
        XCTAssertEqual(model.sentence, MineExplainFlowTests.firstSentence)
        XCTAssertEqual(model.spokenSentence, MineExplainFlowTests.firstSentence)
        XCTAssertEqual(model.applyCells, [28])
        XCTAssertEqual(game.mineExplainApplyCells, [28])

        // The idle hint (M7e) names the same step and cell.
        XCTAssertEqual(NextHint.makeMine(board: model.board, values: model.playerValues, trace: data.trace),
                       NextHint.placement(step: 2, cell: 28, digit: 1))

        // Navigation: one card per press, announced once each; the keys are activity.
        XCTAssertFalse(model.canGoBack)
        XCTAssertTrue(model.canGoForward)
        XCTAssertTrue(model.claimAnnouncement())
        XCTAssertFalse(model.claimAnnouncement())
        let serial: Int = game.idleSerial
        game.explainGoForward()
        XCTAssertEqual(game.idleSerial, serial &+ 1)
        XCTAssertEqual(model.position, 1)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(6))
        XCTAssertEqual(model.title, "饱和")
        XCTAssertEqual(model.sentence, MineExplainFlowTests.secondSentence)
        XCTAssertTrue(model.claimAnnouncement())
        game.explainGoBack()
        XCTAssertEqual(game.idleSerial, serial &+ 2)
        XCTAssertEqual(model.position, 0)
        game.explainGoBack()
        XCTAssertEqual(model.position, 0)
        for _ in 0..<20 {
            game.explainGoForward()
        }
        XCTAssertEqual(model.position, 9)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(27))
        XCTAssertFalse(model.canGoForward)
        XCTAssertEqual(game.state.hintsUsed, 0, "reading cards is free")
        XCTAssertEqual(MineExplainFlowTests.values(game), model.playerValues, "the board is untouched")
    }

    @MainActor
    func testDataBoardsAndRoutineSafes() {
        let board: MinefieldBoard = MineSamplePuzzles.fixture
        let values: [UInt8] = UITestFixtures.mineProgressState().cells.map { (cell: CellState) -> UInt8 in cell.value }
        guard let trace = MineExplainer.trace(board, from: values) else {
            XCTFail("no trace")
            return
        }
        let data: MineExplainData = MineExplainData.make(trace: trace)
        XCTAssertEqual(data.boards.count, trace.steps.count + 1)
        for k in 0...trace.steps.count {
            XCTAssertEqual(data.board(before: k), trace.board(before: k), "board before step \(k)")
        }
        XCTAssertEqual(data.board(before: -3), trace.start)
        XCTAssertEqual(data.board(before: 999), trace.board(before: trace.steps.count))
        XCTAssertEqual(data.routineSafes(before: 0), [])
        XCTAssertEqual(data.routineSafes(before: 2), [18, 19, 21, 23, 44, 62, 71])
        XCTAssertEqual(data.routineSafes(before: 6), [18, 19, 21, 23, 36, 37, 44, 46, 54, 55, 62, 71, 79])
        // Routine steps conclude safe cells only, and together with the hint steps' cells they are the whole trace.
        var decided: Set<Int> = Set(data.routineSafes(before: trace.steps.count))
        for k in data.hintSteps {
            for c in trace.steps[k].mines + trace.steps[k].safes {
                decided.insert(c)
            }
        }
        var all: Set<Int> = []
        for step in trace.steps {
            for c in step.mines + step.safes {
                all.insert(c)
            }
        }
        XCTAssertEqual(decided, all)
    }

    @MainActor
    func testPreloadedOpensWithoutLoading() {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        let values: [UInt8] = MineExplainFlowTests.values(game)
        guard let board = game.mineBoard, let trace = MineExplainer.trace(board, from: values) else {
            XCTFail("no trace")
            return
        }
        let data: MineExplainData = MineExplainData.make(trace: trace)
        game.openMineExplain(preloaded: (data: data, values: values))
        guard let model = game.mineExplain else {
            XCTFail("no model")
            return
        }
        XCTAssertFalse(model.isLoading, "the idle hint's explanation opens with no spinner")
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(2))
        XCTAssertEqual(model.sentence, MineExplainFlowTests.firstSentence)
        XCTAssertTrue(model.claimAnnouncement())
        XCTAssertFalse(model.claimAnnouncement())
        XCTAssertTrue(game.assisted)
        game.closeExplain()

        // Data of another board is not used.
        var other: [UInt8] = values
        other[28] = MineRules.mineValue
        game.openMineExplain(preloaded: (data: data, values: other))
        XCTAssertEqual(game.mineExplain?.isLoading, true)
    }

    // MARK: - Idle hint (M7e, plan §3.3)

    /// Makes the countdown run and fires it as if its deadline had passed long ago (as `IdleHintTests.show`).
    @MainActor
    private static func showIdleHint(_ game: GameModel) async {
        game.setIdleEligible(true, at: Date())
        await game.idleFire(now: Date().addingTimeInterval(10_000))
    }

    /// `mine-progress`: the capsule names the lowest conclusion cell of the first hint step (r4c2; the two routine
    /// steps before it are skipped, decision 1 = option B), that cell flashes and the explanation is kept. Showing
    /// counts nothing. The tap is 提示: card 0 with no spinner.
    @MainActor
    func testIdleHintNamesTheFirstHintStepAndTapOpensCardZero() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        await MineExplainFlowTests.showIdleHint(game)
        guard let shown = game.idleHint else {
            XCTFail("no idle hint")
            return
        }
        XCTAssertEqual(shown.serial, 1)
        XCTAssertEqual(shown.hint, NextHint.placement(step: 2, cell: 28, digit: 1))
        XCTAssertEqual(shown.flash, [28])
        XCTAssertEqual(shown.values, MineExplainFlowTests.values(game))
        XCTAssertNil(shown.preloaded, "no sudoku explanation in the minefield mode")
        XCTAssertEqual(shown.minePreloaded?.hintSteps, MineExplainFlowTests.progressHintSteps)
        XCTAssertEqual(shown.minePreloaded?.trace.steps[2].mines, [28])
        XCTAssertEqual(IdleHintCopy.text(shown.hint, voice: S.ExplainVoice.visible), "试试第 4 行第 2 列")
        XCTAssertNil(game.idleDeadline, "one hint per quiet stretch")
        // Showing is not help and opens nothing.
        XCTAssertFalse(game.assisted)
        XCTAssertFalse(game.snapshot().isAssisted)
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertFalse(game.explainOpen)
        XCTAssertEqual(game.state.cells[28].value, 0)

        game.openIdleHint()
        XCTAssertNil(game.idleHint)
        XCTAssertNil(game.explain, "never the sudoku explanation")
        XCTAssertTrue(game.assisted)
        XCTAssertTrue(game.snapshot().isAssisted)
        XCTAssertEqual(game.state.hintsUsed, 0)
        guard let model = game.mineExplain else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertFalse(model.isLoading, "preloaded: no spinner")
        XCTAssertTrue(model.claimAnnouncement())
        XCTAssertFalse(model.claimAnnouncement())
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(2))
        XCTAssertEqual(model.sentence, MineExplainFlowTests.firstSentence)
        await model.load()
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(game.mineExplainApplyCells, [28])
        // Explain open: nothing fires.
        await MineExplainFlowTests.showIdleHint(game)
        XCTAssertNil(game.idleHint)
        // 「填入」 is what counts a hint.
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertEqual(game.state.cells[28].value, MineRules.mineValue)
    }

    /// Any input hides the capsule; the preloaded explanation is used only for the very board it was computed from.
    @MainActor
    func testIdleHintPreloadOnlyForTheSameBoard() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        await MineExplainFlowTests.showIdleHint(game)
        guard let shown = game.idleHint, let data = shown.minePreloaded else {
            XCTFail("no preloaded idle hint")
            return
        }
        // A mark is activity: the capsule goes and a new countdown starts.
        game.select(28)
        game.mark(MineMark.mine)
        XCTAssertNil(game.idleHint)
        XCTAssertNotNil(game.idleDeadline)
        XCTAssertNotEqual(MineExplainFlowTests.values(game), shown.values)
        XCTAssertFalse(game.assisted)
        // The old data does not fit the changed board: computed again, as for 提示.
        game.openMineExplain(preloaded: (data: data, values: shown.values))
        guard let model = game.mineExplain else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertTrue(model.isLoading, "stale preloaded data must not be used")
        await model.load()
        XCTAssertFalse(model.isLoading)
        guard let fresh = model.data, let first = fresh.hintSteps.first, let board = game.mineBoard else {
            XCTFail("no explanation of the changed board")
            return
        }
        XCTAssertEqual(model.playerValues, MineExplainFlowTests.values(game))
        XCTAssertEqual(model.currentCard, MineExplainCard.step(first))
        XCTAssertFalse(model.applyCells.contains(28), "r4c2 is marked now")
        let expected: NextHint = NextHint.makeMine(board: board, values: model.playerValues, trace: fresh.trace)
        game.closeExplain()

        // The next quiet stretch names the first hint step of the changed board, with its own explanation.
        await MineExplainFlowTests.showIdleHint(game)
        guard let next = game.idleHint else {
            XCTFail("no second idle hint")
            return
        }
        XCTAssertEqual(next.serial, 2)
        XCTAssertEqual(next.hint, expected)
        guard case .placement(let step, let cell, _) = next.hint else {
            XCTFail("the second hint is not a placement")
            return
        }
        XCTAssertEqual(step, first)
        XCTAssertEqual(cell, model.applyCells.min())
        XCTAssertNotEqual(cell, 28)
        XCTAssertEqual(next.flash, [cell])
        XCTAssertEqual(next.values, MineExplainFlowTests.values(game))
        XCTAssertEqual(next.minePreloaded?.hintSteps, fresh.hintSteps)
    }

    /// `mine-errors` (a wrong mine mark on r3c2): 「还有错误」 at once, with no trace; the wrong cell flashes only while
    /// 错误提示 is on. The tap opens the mistake card.
    @MainActor
    func testIdleHintMistakesFlashOnlyWithErrorHighlight() async {
        L10n.use(language: "zh-Hans")
        let app: AppModel = MineExplainFlowTests.makeApp()
        app.settings.setHighlightErrors(true)
        let game: GameModel = UITestFixtures.mineErrors(app: app)
        await MineExplainFlowTests.showIdleHint(game)
        XCTAssertEqual(game.idleHint?.hint, NextHint.mistakes([19]))
        XCTAssertEqual(game.idleHint?.flash, [19])
        XCTAssertNil(game.idleHint?.preloaded)
        XCTAssertNil(game.idleHint?.minePreloaded)
        XCTAssertFalse(game.assisted)

        let paperApp: AppModel = MineExplainFlowTests.makeApp()
        paperApp.settings.setHighlightErrors(false)
        let paper: GameModel = UITestFixtures.mineErrors(app: paperApp)
        await MineExplainFlowTests.showIdleHint(paper)
        guard let shown = paper.idleHint else {
            XCTFail("no idle hint in paper mode")
            return
        }
        XCTAssertEqual(shown.hint, NextHint.mistakes([19]))
        XCTAssertEqual(shown.flash, [], "paper mode never shows where the mistake is")
        XCTAssertEqual(IdleHintCopy.text(shown.hint, voice: S.ExplainVoice.visible), "还有错误")
        XCTAssertFalse(paper.assisted)
        paper.openIdleHint()
        XCTAssertNil(paper.idleHint)
        XCTAssertTrue(paper.assisted)
        XCTAssertEqual(paper.state.hintsUsed, 0)
        guard let model = paper.mineExplain else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertTrue(model.isLoading, "a mistakes hint keeps no explanation")
        await model.load()
        XCTAssertTrue(model.isMistakeCard)
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.wrongCells, [19])
    }

    /// A completed game shows no idle hint.
    @MainActor
    func testIdleHintStaysOffAfterCompletion() async {
        let game: GameModel = UITestFixtures.mineAlmost(app: MineExplainFlowTests.makeApp())
        game.select(78)
        game.mark(MineMark.mine)
        XCTAssertTrue(game.isCompleted)
        await MineExplainFlowTests.showIdleHint(game)
        XCTAssertNil(game.idleHint)
        XCTAssertFalse(game.assisted)
    }

    // MARK: - 「填入」

    @MainActor
    func testApplyWritesTheStepAsOneHint() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        guard let model = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        let mistakes: Int = game.state.mistakes
        let sweeps: Int = game.unitSweepSerial
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.cells[28].value, MineRules.mineValue)
        XCTAssertTrue(game.state.cells[28].isHinted)
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertEqual(game.state.mistakes, mistakes)
        XCTAssertEqual(game.selected, 28)
        XCTAssertTrue(game.assisted)
        XCTAssertEqual(game.mineMarkCount, 7)
        XCTAssertEqual(game.unitSweepSerial, sweeps, "r4c2 resolves no unit yet")
        XCTAssertEqual(model.appliedCells, [28])
        XCTAssertEqual(model.correctedCells, [], "it was not a wrong mark")
        XCTAssertEqual(model.position, 1, "moves to the next card")
        XCTAssertEqual(model.currentCard, MineExplainCard.step(6))
        XCTAssertEqual(model.sentence, MineExplainFlowTests.secondSentence)
        XCTAssertTrue(game.explainOpen)

        // Undo skips hinted cells (it takes back the fixture's last own mark instead).
        game.undo()
        XCTAssertEqual(game.state.cells[28].value, MineRules.mineValue)
        XCTAssertTrue(game.state.cells[28].isHinted)
        XCTAssertEqual(game.state.hintsUsed, 1)

        // The second card decides two cells: both are written, as one hint.
        XCTAssertEqual(game.mineExplainApplyCells, [63, 72])
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.cells[63].value, MineRules.mineValue)
        XCTAssertEqual(game.state.cells[72].value, MineRules.mineValue)
        XCTAssertTrue(game.state.cells[63].isHinted)
        XCTAssertTrue(game.state.cells[72].isHinted)
        XCTAssertEqual(game.state.hintsUsed, 2, "one hint per 「填入」, whatever the number of cells")
        XCTAssertEqual(game.selected, 63)
        XCTAssertEqual(model.appliedCells, [28, 63, 72])
        XCTAssertEqual(model.position, 2)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(8))

        // Back on a card whose conclusions are already on the board: ✓ is disabled and does nothing.
        game.explainGoBack()
        XCTAssertEqual(model.currentCard, MineExplainCard.step(6))
        XCTAssertEqual(model.applyCells, [63, 72])
        XCTAssertEqual(game.mineExplainApplyCells, [])
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 2)
        XCTAssertEqual(model.position, 1)
    }

    @MainActor
    func testWrongMarkOnAConclusionCellGivesTheMistakeCardFirst() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        game.select(28)
        game.mark(MineMark.safe)  // r4c2 is a mine
        XCTAssertEqual(game.state.cells[28].value, MineRules.safeValue)
        XCTAssertEqual(game.state.mistakes, 1)
        guard let model = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        XCTAssertEqual(model.wrongCells, [28])
        XCTAssertTrue(model.hasMistakeCard)
        XCTAssertEqual(model.cards.count, 11)
        XCTAssertEqual(model.cards.first, MineExplainCard.mistake)
        XCTAssertEqual(model.cards[1], MineExplainCard.step(2), "the wrong mark counts as undecided")
        XCTAssertTrue(model.isMistakeCard)
        XCTAssertEqual(model.title, "标错了")
        XCTAssertEqual(model.sentence, "第 4 行第 2 列标错了，讲解时当作未定。")
        XCTAssertNil(model.currentStep)
        XCTAssertEqual(model.applyCells, [])
        XCTAssertEqual(game.mineExplainApplyCells, [], "✓ is disabled on the mistake card")
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertEqual(model.position, 0)

        let mistakeScene: MineExplainScene = model.scene
        XCTAssertEqual(mistakeScene.cells[28].kind, MineCellKind.unknown)
        XCTAssertEqual(mistakeScene.cells[28].wrongMark, MineMark.safe)
        XCTAssertEqual(mistakeScene.cells[28].fill, ExplainFill.wrong)
        XCTAssertEqual(mistakeScene.spoken, [28])
        XCTAssertEqual(mistakeScene.unitEmphasis, [Bool](repeating: true, count: 27))
        XCTAssertEqual(mistakeScene.outline, [])
        XCTAssertEqual(mistakeScene.routineRings, [])
        XCTAssertEqual(mistakeScene.previews, [])
        XCTAssertFalse(mistakeScene.cells.contains { (cell: MineExplainCell) -> Bool in cell.dimmed })

        game.explainGoForward()
        XCTAssertEqual(model.currentCard, MineExplainCard.step(2))
        XCTAssertEqual(model.sentence, MineExplainFlowTests.firstSentence)
        let stepScene: MineExplainScene = model.scene
        XCTAssertEqual(stepScene.cells[28].preview, MineMark.mine)
        XCTAssertEqual(stepScene.cells[28].wrongMark, MineMark.unknown, "the preview replaces the wrong mark")
        XCTAssertEqual(stepScene.cells[28].fill, ExplainFill.target)
        XCTAssertEqual(game.mineExplainApplyCells, [28])

        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.cells[28].value, MineRules.mineValue, "the wrong mark is overwritten")
        XCTAssertTrue(game.state.cells[28].isHinted)
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertEqual(game.state.mistakes, 1, "a hint never adds a mistake")
        XCTAssertEqual(model.correctedCells, [28])
        XCTAssertEqual(model.position, 2)
        XCTAssertEqual(model.drawnWrongCells, [])
        XCTAssertEqual(model.scene.cells[28].wrongMark, MineMark.unknown)
        XCTAssertEqual(model.scene.cells[28].kind, MineCellKind.mine)
        XCTAssertEqual(model.scene.cells[28].origin, MineExplainOrigin.board)

        // The mistake card itself stays as it was at opening.
        game.explainGoBack()
        game.explainGoBack()
        XCTAssertTrue(model.isMistakeCard)
        XCTAssertEqual(model.drawnWrongCells, [28])
        XCTAssertEqual(model.sentence, "第 4 行第 2 列标错了，讲解时当作未定。")
    }

    @MainActor
    func testWrongMarkARoutineStepSettlesIsDrawnAsItsRing() async {
        L10n.use(language: "zh-Hans")
        // `mine-errors`: a wrong mine mark on r3c2 (19), which the routine row-3 step concludes safe.
        let game: GameModel = UITestFixtures.mineErrors(app: MineExplainFlowTests.makeApp())
        guard let model = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        XCTAssertEqual(model.wrongCells, [19])
        XCTAssertEqual(model.cards.count, 11)
        XCTAssertEqual(model.sentence, "第 3 行第 2 列标错了，讲解时当作未定。")
        let first: MineExplainScene = model.scene
        XCTAssertEqual(first.cells[19].wrongMark, MineMark.mine)
        XCTAssertEqual(first.cells[19].fill, ExplainFill.wrong)
        // The rails count the trace board, so the wrong mine mark is not counted: row 3 shows 2, not 3.
        XCTAssertEqual(first.unitCounts[2], 2)
        XCTAssertEqual(first.unitCounts[18], 2)
        XCTAssertEqual(game.mineUnitCounts[2].marked, 3)

        game.explainGoForward()
        XCTAssertEqual(model.currentCard, MineExplainCard.step(2))
        let scene: MineExplainScene = model.scene
        XCTAssertEqual(scene.cells[19].kind, MineCellKind.safe)
        XCTAssertEqual(scene.cells[19].origin, MineExplainOrigin.routine)
        XCTAssertEqual(scene.cells[19].wrongMark, MineMark.unknown)
        XCTAssertEqual(scene.routineRings, [18, 19, 21, 23, 44, 62, 71])
        // 「填入」 writes the hint step only: the wrong mark is still on the player's board.
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.cells[19].value, MineRules.mineValue)
        XCTAssertFalse(game.state.cells[19].isHinted)
        XCTAssertEqual(model.correctedCells, [])
        XCTAssertEqual(model.drawnWrongCells, [19])
    }

    @MainActor
    func testApplyingTheLastMineCompletesAndCloses() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineAlmost(app: MineExplainFlowTests.makeApp())
        guard let model = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        XCTAssertEqual(model.data?.stepCount, 12)
        XCTAssertEqual(model.cards, [MineExplainCard.step(10)], "every other step is routine")
        XCTAssertEqual(model.sentence, "第 7 列还差 1 颗雷，正好只剩第 9 行没定，所以是雷。")
        XCTAssertFalse(model.canGoForward)
        XCTAssertEqual(game.mineExplainApplyCells, [78])
        game.applyMineExplainedStep()
        XCTAssertTrue(game.isCompleted)
        XCTAssertNil(game.mineExplain, "completion closes explain mode")
        XCTAssertFalse(game.explainOpen)
        XCTAssertTrue(game.showsCompletion)
        XCTAssertEqual(game.state.cells[78].value, MineRules.mineValue)
        XCTAssertTrue(game.state.cells[78].isHinted)
        XCTAssertEqual(game.summary?.hints, 1)
        XCTAssertEqual(game.summary?.mistakes, 0)
        XCTAssertTrue(game.assisted)
        // Nothing opens on a finished game.
        game.openMineExplain()
        XCTAssertNil(game.mineExplain)
        XCTAssertEqual(game.mineExplainApplyCells, [])
    }

    @MainActor
    func testCloseAndRestartClear() async {
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        _ = await MineExplainFlowTests.open(game)
        XCTAssertTrue(game.explainOpen)
        let serial: Int = game.idleSerial
        game.closeExplain()
        XCTAssertEqual(game.idleSerial, serial &+ 1, "✕ is activity")
        XCTAssertNil(game.mineExplain)
        XCTAssertFalse(game.explainOpen)
        XCTAssertTrue(game.assisted, "the flag is sticky")
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertEqual(game.mineExplainApplyCells, [])
        game.applyMineExplainedStep()
        game.explainGoForward()
        game.toggleExplainSource()
        XCTAssertNil(game.mineExplain, "the explain keys do nothing when the mode is closed")
        XCTAssertEqual(game.state.hintsUsed, 0)

        // Every opening is a new explanation of the board as it is now.
        guard let second = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        XCTAssertEqual(second.position, 0)
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 1)
        game.restart()
        XCTAssertNil(game.mineExplain)
        XCTAssertFalse(game.explainOpen)
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertEqual(game.state.cells[28].value, 0)
        XCTAssertFalse(game.state.cells[28].isHinted)
        XCTAssertTrue(game.assisted, "restart keeps the flag")
    }

    // MARK: - Scene

    @MainActor
    func testSceneOfTheFirstCard() async {
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        guard let model = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        let scene: MineExplainScene = model.scene
        XCTAssertEqual(scene.cells.count, 81)
        // The clue premise: r3c3 (20) is the pattern cell, its eight neighbours the unit.
        XCTAssertEqual(scene.cells[20].kind, MineCellKind.clue(2))
        XCTAssertEqual(scene.cells[20].fill, ExplainFill.pattern)
        for c in [10, 11, 12, 19, 21, 29, 30] {
            XCTAssertEqual(scene.cells[c].fill, ExplainFill.house, "cell \(c)")
            XCTAssertFalse(scene.cells[c].dimmed, "cell \(c)")
        }
        // The conclusion: r4c2 (28), a mine preview on the target fill.
        XCTAssertEqual(scene.cells[28].kind, MineCellKind.unknown)
        XCTAssertEqual(scene.cells[28].preview, MineMark.mine)
        XCTAssertEqual(scene.cells[28].fill, ExplainFill.target)
        XCTAssertEqual(scene.previews, [28])
        XCTAssertEqual(scene.spoken, [28, 20])
        XCTAssertEqual(scene.outline, [], "saturation has no region")
        // Everything else is dimmed.
        let involved: Set<Int> = [10, 11, 12, 19, 20, 21, 28, 29, 30]
        for c in 0..<81 {
            XCTAssertEqual(scene.cells[c].dimmed, !involved.contains(c), "cell \(c)")
        }
        // Decision 1 = option B: the two routine steps before this card (row 3, column 9) are light rings.
        XCTAssertEqual(scene.routineRings, [18, 19, 21, 23, 44, 62, 71])
        XCTAssertEqual(scene.cells[19].kind, MineCellKind.safe)
        XCTAssertEqual(scene.cells[19].origin, MineExplainOrigin.routine)
        // The player's own marks and the open cells are the board's.
        XCTAssertEqual(scene.cells[11].kind, MineCellKind.mine)
        XCTAssertEqual(scene.cells[11].origin, MineExplainOrigin.board)
        XCTAssertEqual(scene.cells[12].kind, MineCellKind.safe)
        XCTAssertEqual(scene.cells[12].origin, MineExplainOrigin.board)
        XCTAssertEqual(scene.cells[0].kind, MineCellKind.clue(1))
        XCTAssertEqual(scene.cells[45].kind, MineCellKind.clue(0))
        XCTAssertFalse(scene.cells.contains { (cell: MineExplainCell) -> Bool in cell.wrongMark != MineMark.unknown })
        // A clue premise keeps no rail segment; the counts are the trace board's.
        XCTAssertEqual(scene.unitEmphasis, [Bool](repeating: false, count: 27))
        XCTAssertEqual(scene.rowEmphasis, [Bool](repeating: false, count: 9))
        XCTAssertEqual(scene.columnEmphasis, [Bool](repeating: false, count: 9))
        XCTAssertEqual(Array(scene.unitCounts[0..<9]), [2, 2, 2, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(Array(scene.unitCounts[9..<18]), [0, 1, 1, 0, 1, 1, 0, 0, 2])
        XCTAssertEqual(Array(scene.unitCounts[18..<27]), [2, 2, 2, 0, 0, 0, 0, 0, 0])

        // The second card without 「填入」: a unit premise (column 1). r4c2 was explained, not placed.
        game.explainGoForward()
        let second: MineExplainScene = model.scene
        XCTAssertEqual(second.cells[28].kind, MineCellKind.mine)
        XCTAssertEqual(second.cells[28].origin, MineExplainOrigin.hint)
        XCTAssertEqual(second.cells[28].preview, MineMark.unknown)
        XCTAssertEqual(second.previews, [63, 72])
        XCTAssertEqual(second.spoken, [63, 72])
        XCTAssertEqual(second.routineRings, [18, 19, 21, 23, 36, 37, 44, 46, 54, 55, 62, 71, 79])
        var emphasis: [Bool] = [Bool](repeating: false, count: 27)
        emphasis[9] = true
        XCTAssertEqual(second.unitEmphasis, emphasis)
        XCTAssertEqual(second.rowEmphasis, [Bool](repeating: false, count: 9))
        XCTAssertEqual(second.columnEmphasis, [true, false, false, false, false, false, false, false, false])
        XCTAssertEqual(second.boxEmphasis, [Bool](repeating: false, count: 9))
        for r in 0..<9 {
            let c: Int = r * 9
            XCTAssertFalse(second.cells[c].dimmed, "column 1, row \(r + 1)")
            XCTAssertEqual(second.cells[c].fill, (c == 63 || c == 72) ? ExplainFill.target : ExplainFill.house)
        }
        XCTAssertTrue(second.cells[28].dimmed)
        XCTAssertEqual(second.unitCounts[3], 1, "row 4 counts the explained mine")
        XCTAssertEqual(second.unitCounts[10], 2, "column 2 too")

        // After 「填入」 of the first card the same cell is the player's.
        game.explainGoBack()
        game.applyMineExplainedStep()
        XCTAssertEqual(model.currentCard, MineExplainCard.step(6))
        XCTAssertEqual(model.scene.cells[28].origin, MineExplainOrigin.board)
        XCTAssertEqual(model.scene.cells[28].kind, MineCellKind.mine)
    }

    @MainActor
    func testSceneOfSyntheticSteps() {
        let board: MinefieldBoard = MineSamplePuzzles.fixture
        let start: [MineMark] = MineExplainer.startMarks(board, from: nil)

        // 包含: row 5 (inner) and box 4 (outer); region = the outer's other cells, here the conclusions.
        let rowFive = MinePremise(ref: .unit(.row(4)), total: 2, knownMines: 1, unknown: [36, 37])
        let boxFour = MinePremise(ref: .unit(.box(3)), total: 2, knownMines: 1, unknown: [36, 37, 38, 46])
        let subset = MineStep(technique: .subset, variant: .unitInUnit, premises: [rowFive, boxFour], firstGroup: 1,
                              mines: [], safes: [38, 46], region: [38, 46], regionMines: 0, regionMaxMines: 0)
        let scene: MineExplainScene = MineExplainScene.make(step: subset, marks: start, shown: start, routine: [],
                                                            board: board, wrong: [44, 46], wrongValues: wrongValues())
        XCTAssertEqual(scene.outline, [38, 46])
        XCTAssertEqual(scene.previews, [38, 46])
        XCTAssertEqual(scene.cells[46].preview, MineMark.safe)
        XCTAssertEqual(scene.cells[46].fill, ExplainFill.target)
        XCTAssertEqual(scene.cells[46].wrongMark, MineMark.unknown, "a conclusion cell shows the preview")
        XCTAssertEqual(scene.cells[44].wrongMark, MineMark.mine, "another wrong mark stays red")
        XCTAssertEqual(scene.cells[44].fill, ExplainFill.house, "it is in row 5")
        XCTAssertFalse(scene.cells[44].dimmed)
        XCTAssertEqual(scene.cells[36].fill, ExplainFill.house)
        XCTAssertEqual(scene.cells[27].fill, ExplainFill.house, "an open cell of box 4")
        XCTAssertTrue(scene.cells[0].dimmed)
        XCTAssertEqual(scene.rowEmphasis, [false, false, false, false, true, false, false, false, false])
        XCTAssertEqual(scene.columnEmphasis, [Bool](repeating: false, count: 9))
        XCTAssertEqual(scene.boxEmphasis, [false, false, false, true, false, false, false, false, false])
        XCTAssertEqual(scene.spoken, [38, 46])
        XCTAssertEqual(scene.routineRings, [])
        XCTAssertEqual(scene.unitCounts, [Int](repeating: 0, count: 27))

        // 试探 with a broken clue: the assumed cell is the target, the clue cell red, its neighbours the unit.
        let broken = MinePremise(ref: .clue(cell: 20), total: 2, knownMines: 3, unknown: [])
        let facts = MineTrialFacts(cell: 19, assumedMine: true, chainSteps: 0, broken: broken, tooMany: true)
        let trial = MineStep(technique: .trial, variant: .allSafe, premises: [], firstGroup: 0, mines: [],
                             safes: [19], trial: facts)
        let trialScene: MineExplainScene = MineExplainScene.make(step: trial, marks: start, shown: start,
                                                                 routine: [], board: board, wrong: [],
                                                                 wrongValues: wrongValues())
        XCTAssertEqual(trialScene.cells[19].fill, ExplainFill.target)
        XCTAssertEqual(trialScene.cells[19].preview, MineMark.safe)
        XCTAssertEqual(trialScene.cells[20].fill, ExplainFill.wrong)
        XCTAssertEqual(trialScene.cells[11].fill, ExplainFill.house)
        XCTAssertEqual(trialScene.spoken, [19, 20])
        XCTAssertEqual(trialScene.unitEmphasis, [Bool](repeating: false, count: 27))
        XCTAssertEqual(trialScene.outline, [])

        // 试探 with a broken unit keeps that unit's rail segment.
        let brokenRow = MinePremise(ref: .unit(.row(2)), total: 2, knownMines: 3, unknown: [18])
        let rowFacts = MineTrialFacts(cell: 19, assumedMine: true, chainSteps: 2, broken: brokenRow, tooMany: true)
        let rowTrial = MineStep(technique: .trial, variant: .allSafe, premises: [], firstGroup: 0, mines: [],
                                safes: [19], trial: rowFacts)
        let rowScene: MineExplainScene = MineExplainScene.make(step: rowTrial, marks: start, shown: start,
                                                               routine: [], board: board, wrong: [],
                                                               wrongValues: wrongValues())
        XCTAssertEqual(rowScene.rowEmphasis, [false, false, true, false, false, false, false, false, false])
        XCTAssertEqual(rowScene.cells[18].fill, ExplainFill.house)
        XCTAssertEqual(rowScene.cells[19].fill, ExplainFill.target)

        // 直接给出: the target only.
        let reveal = MineStep(technique: .reveal, variant: .allMines, premises: [], firstGroup: 0, mines: [28],
                              safes: [])
        let revealScene: MineExplainScene = MineExplainScene.make(step: reveal, marks: start, shown: start,
                                                                  routine: [], board: board, wrong: [],
                                                                  wrongValues: wrongValues())
        for c in 0..<81 {
            XCTAssertEqual(revealScene.cells[c].dimmed, c != 28, "cell \(c)")
        }
        XCTAssertEqual(revealScene.cells[28].preview, MineMark.mine)

        // Marks the explanation derived: routine cells are rings only where they are safe and not on the board.
        var marks: [MineMark] = start
        marks[1] = MineMark.mine
        marks[18] = MineMark.safe
        marks[19] = MineMark.safe
        var shown: [MineMark] = start
        shown[19] = MineMark.safe
        let derived: MineExplainScene = MineExplainScene.plain(marks: marks, shown: shown, routine: [18, 19],
                                                               board: board, wrong: [], wrongValues: [])
        XCTAssertEqual(derived.cells[1].origin, MineExplainOrigin.hint)
        XCTAssertEqual(derived.cells[18].origin, MineExplainOrigin.routine)
        XCTAssertEqual(derived.cells[19].origin, MineExplainOrigin.board, "the player marked it")
        XCTAssertEqual(derived.routineRings, [18])
        XCTAssertEqual(derived.unitCounts[0], 1)
        XCTAssertEqual(derived.unitEmphasis, [Bool](repeating: true, count: 27))
    }

    /// 81 values with a wrong mine mark on 44 and a wrong safe mark on 46 (for the scene's red marks).
    private func wrongValues() -> [UInt8] {
        var values: [UInt8] = [UInt8](repeating: 0, count: 81)
        values[44] = MineRules.mineValue
        values[46] = MineRules.safeValue
        return values
    }

    // MARK: - 「从头讲 / 从当前讲」 (decision 2)

    @MainActor
    func testSourceToggle() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineProgress(app: MineExplainFlowTests.makeApp())
        guard let model = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        // One 「填入」 first, so that going back to the current board can show it is the board as it is now.
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertEqual(model.appliedCells, [28])

        // 「从头讲」: the same model, a new trace from the open cells only.
        let key: Int = model.loadKey
        let serial: Int = game.idleSerial
        game.toggleExplainSource()
        XCTAssertEqual(game.idleSerial, serial &+ 1, "the toggle is activity")
        XCTAssertTrue(game.mineExplain === model)
        XCTAssertTrue(model.fromGivens)
        XCTAssertTrue(model.isLoading)
        XCTAssertNotEqual(model.loadKey, key)
        XCTAssertEqual(model.cards, [])
        XCTAssertEqual(model.appliedCells, [])
        XCTAssertFalse(model.showsApply, "✓ is hidden while told from the open cells")
        XCTAssertEqual(game.mineExplainApplyCells, [])
        XCTAssertTrue(game.explainOpen)
        await model.load()
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(model.data?.stepCount, 34)
        XCTAssertEqual(model.data?.hintSteps, [0, 4, 5, 8, 10, 13, 16, 19, 22, 23, 24, 27, 29, 33])
        XCTAssertEqual(model.cards.count, 14)
        XCTAssertEqual(model.position, 0)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(0))
        XCTAssertEqual(model.title, "饱和")
        XCTAssertEqual(model.sentence, "第 1 行第 1 列的数字 1周围还差 1 颗雷，正好只剩第 1 行第 2 列没定，所以是雷。")
        XCTAssertEqual(model.applyCells, [])
        XCTAssertEqual(game.mineExplainApplyCells, [])
        game.applyMineExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 1, "no 「填入」 from the open cells")
        XCTAssertEqual(model.position, 0)
        // The board shows the open cells only: the player's marks are not there.
        let scene: MineExplainScene = model.scene
        XCTAssertEqual(scene.cells[1].kind, MineCellKind.unknown)
        XCTAssertEqual(scene.cells[1].preview, MineMark.mine)
        XCTAssertEqual(scene.cells[8].kind, MineCellKind.unknown, "the player's mine mark on r1c9 is not shown")
        XCTAssertEqual(scene.cells[2].kind, MineCellKind.unknown, "nor the safe mark on r1c3")
        XCTAssertEqual(scene.cells[28].kind, MineCellKind.unknown, "nor the hinted r4c2")
        XCTAssertEqual(scene.unitCounts, [Int](repeating: 0, count: 27))
        XCTAssertEqual(scene.routineRings, [])
        game.explainGoForward()
        XCTAssertEqual(model.currentCard, MineExplainCard.step(4))
        XCTAssertEqual(model.sentence, MineExplainFlowTests.secondSentence)
        let next: MineExplainScene = model.scene
        XCTAssertEqual(next.cells[1].kind, MineCellKind.mine)
        XCTAssertEqual(next.cells[1].origin, MineExplainOrigin.hint, "explained, although the player has marked it")
        XCTAssertEqual(next.routineRings, [18, 19, 36, 37, 46, 54, 55, 71, 79])

        // 「从当前讲」: a new explanation of the board as it is now, the hinted r4c2 included.
        game.toggleExplainSource()
        guard let current = game.mineExplain else {
            XCTFail("explain mode closed")
            return
        }
        XCTAssertFalse(current === model)
        XCTAssertFalse(current.fromGivens)
        XCTAssertTrue(current.showsApply)
        XCTAssertTrue(current.isLoading)
        XCTAssertEqual(current.playerValues, MineExplainFlowTests.values(game))
        XCTAssertEqual(current.playerValues[28], MineRules.mineValue)
        await current.load()
        XCTAssertEqual(current.data?.stepCount, 27)
        XCTAssertEqual(current.position, 0)
        XCTAssertEqual(current.currentCard, MineExplainCard.step(6))
        XCTAssertEqual(current.sentence, MineExplainFlowTests.secondSentence)
        XCTAssertEqual(current.scene.cells[28].kind, MineCellKind.mine)
        XCTAssertEqual(current.scene.cells[28].origin, MineExplainOrigin.board)
        XCTAssertEqual(game.mineExplainApplyCells, [63, 72])
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertTrue(current.claimAnnouncement(), "the new explanation announces its first card")
    }

    @MainActor
    func testSourceToggleRechecksMistakes() async {
        L10n.use(language: "zh-Hans")
        let game: GameModel = UITestFixtures.mineErrors(app: MineExplainFlowTests.makeApp())
        guard let model = await MineExplainFlowTests.open(game) else {
            XCTFail("no explanation")
            return
        }
        XCTAssertTrue(model.isMistakeCard)
        game.toggleExplainSource()
        await model.load()
        XCTAssertTrue(model.fromGivens)
        XCTAssertFalse(model.hasMistakeCard, "no mistake card from the open cells")
        XCTAssertEqual(model.cards.count, 14)
        XCTAssertEqual(model.currentCard, MineExplainCard.step(0))
        XCTAssertEqual(model.drawnWrongCells, [])
        XCTAssertFalse(model.scene.cells.contains { (cell: MineExplainCell) -> Bool in
            cell.wrongMark != MineMark.unknown
        })
        game.toggleExplainSource()
        guard let current = game.mineExplain else {
            XCTFail("explain mode closed")
            return
        }
        await current.load()
        XCTAssertEqual(current.wrongCells, [19], "the wrong mark is still on the board")
        XCTAssertTrue(current.isMistakeCard)
        XCTAssertEqual(current.cards.count, 11)
    }

    // MARK: - Classic and Killer are unchanged

    @MainActor
    func testSudokuModesNeverOpenTheMinefieldModel() {
        let app: AppModel = MineExplainFlowTests.makeApp()
        for game in [UITestFixtures.classicProgress(app: app), UITestFixtures.killerProgress(app: app)] {
            XCTAssertFalse(game.explainOpen)
            XCTAssertEqual(game.explainOpen, game.explain != nil)
            game.openMineExplain()
            XCTAssertNil(game.mineExplain, "no minefield explanation of a sudoku")
            XCTAssertFalse(game.explainOpen)
            XCTAssertFalse(game.assisted)
            XCTAssertTrue(game.canAutoNote)

            game.openExplain()
            XCTAssertNotNil(game.explain)
            XCTAssertNil(game.mineExplain)
            XCTAssertTrue(game.explainOpen)
            XCTAssertEqual(game.explainOpen, game.explain != nil)
            XCTAssertFalse(game.canAutoNote)
            XCTAssertEqual(game.mineExplainApplyCells, [])
            game.applyMineExplainedStep()
            XCTAssertEqual(game.state.hintsUsed, 0)
            let before: ExplainModel? = game.explain
            game.toggleExplainSource()
            XCTAssertTrue(game.explain === before, "「从头讲」 keeps the sudoku model")
            XCTAssertEqual(game.explain?.fromGivens, true)
            XCTAssertNil(game.mineExplain)

            game.closeExplain()
            XCTAssertNil(game.explain)
            XCTAssertFalse(game.explainOpen)
            XCTAssertEqual(game.explainOpen, game.explain != nil)
        }
    }
}
