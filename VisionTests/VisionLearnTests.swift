import XCTest
import SwiftUI
import SudokuCore
@testable import SudokuVision

/// Slice S3 (learn-infinite plan v2 §3.2, §4.3, §5): the Learn list and its catalog, the shared `LessonModel` on every
/// shown card, the still figure frame and palette, the `-vision-lesson` selector, the deterministic reopen, the
/// guarded 「游戏」 return to the hub and the one-shot return probe. The shim's byte-for-byte drift check runs in CI
/// (`scripts/vision-lesson-shim-check.sh`).
final class VisionLearnTests: XCTestCase {
    /// A UI-test app on a fresh directory and a session store with `options`.
    @MainActor
    private func hermetic(options: VisionLaunchOptions = VisionLaunchOptions(),
                          initialTab: AppTab? = nil) -> (AppModel, VisionSessionStore) {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.initialTab = initialTab
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch(config)
        return (launch.app, VisionSessionStore(options: options, closingSeconds: 60, storage: launch.storage))
    }

    /// Awaits `model.load()` with the plan's 10 s cap (§7.1).
    @MainActor
    private func load(_ model: LessonModel) async {
        let done: XCTestExpectation = XCTestExpectation(description: "lesson traces")
        Task { @MainActor in
            await model.load()
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 10)
    }

    // MARK: - List and catalog

    /// 基础 then 技巧, in catalog order, numbered 1–5 across the sections, titled by `LessonCopy`; 杀手数独 and 数学
    /// are not shipped in S3.
    func testSectionsFollowTheCatalogAndNumberAcross() {
        let sections: [VisionLearnSection] = VisionLearnCatalog.sections()
        XCTAssertEqual(sections.map { (s: VisionLearnSection) -> LessonGroup in s.group },
                       [LessonGroup.basics, LessonGroup.techniques])
        let rows: [VisionLearnRow] = sections.flatMap { (s: VisionLearnSection) -> [VisionLearnRow] in s.rows }
        XCTAssertEqual(rows.map { (r: VisionLearnRow) -> LessonID in r.lesson },
                       [LessonID.rules, LessonID.singles, LessonID.locked, LessonID.pairs, LessonID.xwing])
        XCTAssertEqual(rows.map { (r: VisionLearnRow) -> Int in r.number }, [1, 2, 3, 4, 5])
        for row in rows {
            XCTAssertEqual(row.title, LessonCopy.title(row.lesson))
            XCTAssertFalse(row.title.isEmpty)
        }
        for section in sections {
            XCTAssertFalse(LessonCopy.groupTitle(section.group).isEmpty)
        }
        // The same function with 数学 added keeps the order and numbers on (S5).
        let withMath: [VisionLearnSection] = VisionLearnCatalog.sections(groups: [LessonGroup.basics,
                                                                                  LessonGroup.techniques,
                                                                                  LessonGroup.math])
        XCTAssertEqual(withMath.last?.group, LessonGroup.math)
        XCTAssertEqual(withMath.last?.rows.first?.number, 6)
    }

    /// Every shown lesson has at least one card, and the row's count is its deck's.
    func testEveryShownLessonHasCards() {
        for row in VisionLearnCatalog.sections().flatMap({ (s: VisionLearnSection) -> [VisionLearnRow] in s.rows }) {
            let deck: [DeckCard] = LessonDeck.cards(for: row.lesson)
            XCTAssertGreaterThanOrEqual(deck.count, 1, row.lesson.rawValue)
            XCTAssertEqual(row.cardCount, deck.count, row.lesson.rawValue)
            XCTAssertFalse(S.lessonRowLabel(row.title, cards: row.cardCount).isEmpty)
        }
    }

    // MARK: - LessonModel on every shown card (P-L1)

    /// The shared model opens every shown lesson, loads its traces (awaited, 10 s cap) and then has something to
    /// draw for each card: stages for board and trace cards, a practice and its puzzle for practice cards, a known
    /// exercise for exercise cards. The still frame of every board, trace and practice card exists.
    @MainActor
    func testLessonModelLoadsEveryShownCard() async {
        for row in VisionLearnCatalog.sections().flatMap({ (s: VisionLearnSection) -> [VisionLearnRow] in s.rows }) {
            let model: LessonModel = LessonModel(link: LessonLink(lesson: row.lesson, card: 0))
            XCTAssertEqual(model.title, LessonCopy.title(row.lesson))
            await load(model)
            XCTAssertTrue(model.isLoaded, row.lesson.rawValue)
            XCTAssertGreaterThanOrEqual(model.cardCount, 1, row.lesson.rawValue)
            for card in model.cards {
                let name: String = row.lesson.rawValue + ":" + String(card.index)
                XCTAssertFalse(card.text.isEmpty, name)
                switch card.card.kind {
                case .board, .pattern, .demo:
                    XCTAssertNil(model.drawing(for: card), name)
                    let figure: LessonFigure = model.figure(for: card)
                    XCTAssertFalse(figure.stages.isEmpty, name)
                    XCTAssertTrue(figure.stages.allSatisfy { (s: ExplainScene) -> Bool in s.cells.count == 81 }, name)
                    XCTAssertNotNil(VisionLessonView.stillFrame(card, model: model), name)
                    if model.usesTrace(card) {
                        XCTAssertNotNil(figure.spokenCaption, name)
                    }
                    XCTAssertFalse(VisionLessonView.figureLabel(card, model: model).isEmpty, name)
                case .practice:
                    XCTAssertNotNil(model.practice(for: card), name)
                    XCTAssertNotNil(model.practicePuzzle(for: card), name)
                    XCTAssertNotNil(VisionLessonView.stillFrame(card, model: model), name)
                    XCTAssertEqual(VisionLessonView.figureSide(card.card.kind), 540)
                case .exercise(let exercise):
                    XCTAssertNotNil(LatinExercise.named(exercise), name)
                    XCTAssertNil(VisionLessonView.stillFrame(card, model: model), name)
                case .figure:
                    XCTFail("a drawn 数学 figure in a shipped lesson: " + name)
                }
            }
        }
    }

    /// The pinned capture cards exist after loading: 最后一个数 card 1 (the zh-Hans and zh-Hant lesson shots) and its
    /// practice card 3 (S4), 数独是什么 card 0 (the English shot).
    @MainActor
    func testPinnedCaptureCardsSurviveLoading() async {
        let singles: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.singles, card: 1))
        await load(singles)
        XCTAssertEqual(singles.currentCard?.index, 1)
        XCTAssertTrue(singles.cards.contains { (c: DeckCard) -> Bool in c.index == 3 })
        let rules: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.rules, card: 0))
        await load(rules)
        XCTAssertEqual(rules.currentCard?.index, 0)
        XCTAssertFalse(rules.canGoBack)
        rules.goForward()
        XCTAssertEqual(rules.cardIndex, 1)
        XCTAssertEqual(VisionLessonView.figureSide(LessonCardKind.board("rules.grid")), 440)
    }

    // MARK: - Figure frame and palette

    /// At progress 1 the frame is the last stage with the figure's marks: no cross-fade, no reveal, no tag.
    func testFrameAtProgressOneIsTheLastStageWithTheMarks() throws {
        let stages: [ExplainScene] = BoardFigures.handBuilt("rules.grid", occurrence: 0)
        let marks: FigureMarks = FigureMarks.handBuilt("rules.grid", occurrence: 0)
        let last: ExplainScene = try XCTUnwrap(stages.last)
        let frame: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: stages, marks: marks,
                                                                            progress: 1))
        XCTAssertEqual(frame.base, last)
        XCTAssertEqual(frame.shownScene, last)
        XCTAssertEqual(frame.last, last)
        XCTAssertNil(frame.next)
        XCTAssertEqual(frame.opacity, 0)
        XCTAssertNil(frame.revealing, "never revealing at progress 1")
        XCTAssertEqual(frame.marks, marks)
        XCTAssertEqual(frame.progress, 1)
        XCTAssertEqual(frame.revealFrom, VisionFigureTiming.revealFrom(stages.count))
        XCTAssertNil(frame.tag)
        // Progress beyond 1 is clamped to the same frame; no stage, no frame.
        XCTAssertEqual(VisionFigureFrame.make(stages: stages, marks: marks, progress: 3), frame)
        XCTAssertNil(VisionFigureFrame.make(stages: [], marks: marks, progress: 1))
    }

    /// A trace figure (最后一个数, card 0) at progress 1: its last stage and its marks, as `LessonModel` builds them.
    @MainActor
    func testTraceFrameAtProgressOneKeepsTheMarks() async throws {
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.singles, card: 0))
        await load(model)
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        let figure: LessonFigure = model.figure(for: card)
        XCTAssertFalse(figure.marks.isEmpty)
        let frame: VisionFigureFrame = try XCTUnwrap(VisionLessonView.stillFrame(card, model: model))
        XCTAssertEqual(frame.base, figure.stages.last)
        XCTAssertEqual(frame.marks, figure.marks)
        XCTAssertNil(frame.next)
        XCTAssertNil(frame.revealing)
        XCTAssertEqual(frame.drawsOverlay, figure.marks.hasOverlay)
    }

    /// The answer tag appears exactly when the marks carry stage tags, and names the dominant stage's answer.
    func testAnswerTagFollowsTheStageTags() throws {
        let stages: [ExplainScene] = BoardFigures.handBuilt("rules.grid", occurrence: 0)
        var marks: FigureMarks = FigureMarks()
        marks.stageTags = [Int](repeating: 1, count: max(0, stages.count - 1)) + [2]
        let frame: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: stages, marks: marks,
                                                                            progress: 1))
        XCTAssertEqual(frame.tag, S.seventeenAnswer(2))
        XCTAssertEqual(VisionFigureTiming.tagIndex(count: stages.count, stageTags: marks.stageTags, progress: 1),
                       stages.count - 1)
        XCTAssertEqual(VisionFigureTiming.tag(count: 2, stageTags: [], progress: 1), 1)
        // Two stages, key frames 0.5 / 1.0: the second stage's tag from half its fade-in on.
        XCTAssertEqual(VisionFigureTiming.tagIndex(count: 2, stageTags: [1, 2], progress: 0.5), 0)
        XCTAssertEqual(VisionFigureTiming.tagIndex(count: 2, stageTags: [1, 2], progress: 0.75), 1)
    }

    /// Every explain role has its colour, `.none` none (an exhaustive switch: a new role fails to compile here).
    func testPaletteMapsEveryExplainFill() {
        let all: [ExplainFill] = [ExplainFill.wrong, ExplainFill.target, ExplainFill.pattern, ExplainFill.house,
                                  ExplainFill.none]
        for fill in all {
            switch fill {
            case .wrong, .target, .pattern, .house:
                XCTAssertNotNil(VisionLearnPalette.fill(fill), "\(fill)")
            case .none:
                XCTAssertNil(VisionLearnPalette.fill(fill))
            }
        }
        XCTAssertEqual(VisionLearnPalette.dimOpacity, 0.35)
    }

    // MARK: - The -vision-lesson selector

    /// Valid selectors of the shipped groups open their card; 拉丁方 (数学) only once its group ships (S5).
    func testSelectorAcceptsShownCards() {
        XCTAssertEqual(VisionLearnCatalog.link(id: "rules", card: 0), LessonLink(lesson: LessonID.rules, card: 0))
        XCTAssertEqual(VisionLearnCatalog.link(id: "singles", card: 3), LessonLink(lesson: LessonID.singles, card: 3))
        XCTAssertEqual(VisionLearnCatalog.link(id: "singles", card: 1), LessonLink(lesson: LessonID.singles, card: 1))
        XCTAssertEqual(VisionLearnCatalog.link(id: "rules", card: 4), LessonLink(lesson: LessonID.rules, card: 4))
        XCTAssertNil(VisionLearnCatalog.link(id: "latin", card: 0), "数学 is not shipped in S3")
        XCTAssertEqual(VisionLearnCatalog.link(id: "latin", card: 0,
                                               groups: VisionLearnCatalog.shippedGroups + [LessonGroup.math]),
                       LessonLink(lesson: LessonID.latin, card: 0))
        // The launch value as written: `id:card`, or `id` alone for card 0.
        XCTAssertEqual(VisionLearnCatalog.link(selector: VisionLessonSelector("singles:3")),
                       LessonLink(lesson: LessonID.singles, card: 3))
        XCTAssertEqual(VisionLearnCatalog.link(selector: VisionLessonSelector("rules")),
                       LessonLink(lesson: LessonID.rules, card: 0))
    }

    /// A hidden group, a card outside the deck, a negative card, an unknown lesson and malformed values show the
    /// list.
    func testSelectorRejectsHiddenMissingAndJunk() {
        XCTAssertNil(VisionLearnCatalog.link(selector: VisionLessonSelector("cages:0")), "杀手数独 is hidden")
        XCTAssertNil(VisionLearnCatalog.link(selector: VisionLessonSelector("rules:99")))
        XCTAssertNil(VisionLearnCatalog.link(selector: VisionLessonSelector("rules:-1")))
        XCTAssertNil(VisionLearnCatalog.link(selector: VisionLessonSelector("junk")))
        XCTAssertEqual(VisionLessonSelector("rules:-1"), VisionLessonSelector(id: "rules", card: -1))
        XCTAssertNil(VisionLessonSelector(""))
        XCTAssertNil(VisionLessonSelector("rules:x"))
        XCTAssertNil(VisionLessonSelector("rules:1:2"))
        XCTAssertNil(VisionLessonSelector(":1"))
        XCTAssertNil(VisionLearnCatalog.link(selector: nil))
    }

    /// `-vision-lesson` and `-vision-learn-return` are UI-test hooks: dropped on a real-store launch.
    @MainActor
    func testLessonOptionsAreIgnoredWithoutUITest() {
        let args: [String] = ["app", "-vision-lesson", "singles:1", "-vision-learn-return", "1"]
        XCTAssertEqual(VisionLaunchOptions.launch(arguments: args), VisionLaunchOptions())
        let shot: VisionLaunchOptions = VisionLaunchOptions.launch(arguments: args + ["-uitest", "1", "-uitest-tab",
                                                                                      "learn"])
        XCTAssertEqual(shot.lesson, VisionLessonSelector(id: "singles", card: 1))
        XCTAssertTrue(shot.learnReturn)
        XCTAssertFalse(VisionLaunchOptions(arguments: ["app", "-vision-learn-return", "0"]).learnReturn)

        // A store whose app is not a UI-test launch ignores a selector it was given anyway.
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.lesson = VisionLessonSelector(id: "rules", card: 0)
        let real: AppModel = AppModel(config: UITestConfig(),
                                      files: FileStore(directory: VisionTestSupport.temporaryDirectory()))
        let store: VisionSessionStore = VisionSessionStore(options: options)
        XCTAssertNil(store.takeLaunchLesson(app: real))
        XCTAssertFalse(store.takeLearnAtLaunch(app: real))
    }

    /// The selector is consumed once, on the Learn window's first appearance; an invalid one gives the list.
    @MainActor
    func testLaunchLessonIsConsumedOnce() {
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.lesson = VisionLessonSelector(id: "singles", card: 1)
        let (app, store) = hermetic(options: options)
        XCTAssertFalse(store.didApplyLaunchLesson)
        XCTAssertEqual(store.takeLaunchLesson(app: app), LessonLink(lesson: LessonID.singles, card: 1))
        XCTAssertTrue(store.didApplyLaunchLesson)
        XCTAssertNil(store.takeLaunchLesson(app: app))

        var bad: VisionLaunchOptions = VisionLaunchOptions()
        bad.lesson = VisionLessonSelector(id: "cages", card: 0)
        let (app2, store2) = hermetic(options: bad)
        XCTAssertNil(store2.takeLaunchLesson(app: app2))
        XCTAssertTrue(app2.learnPath.isEmpty)
    }

    /// `-uitest-tab learn` opens the Learn window once, at the first hub appearance; nothing otherwise.
    @MainActor
    func testLearnTabOpensTheWindowOnce() {
        let (app, store) = hermetic(initialTab: AppTab.learn)
        XCTAssertTrue(store.takeLearnAtLaunch(app: app))
        XCTAssertFalse(store.takeLearnAtLaunch(app: app))
        let (plain, plainStore) = hermetic()
        XCTAssertFalse(plainStore.takeLearnAtLaunch(app: plain))
    }

    // MARK: - Reopen and return

    /// The hub's 「教学」 always shows the list: a non-empty `learnPath` is emptied before the window is opened, once.
    @MainActor
    func testLearnOpenResetsThePath() {
        let (app, _) = hermetic()
        app.learnPath = [LessonLink(lesson: LessonID.locked, card: 2)]
        var opened: Int = 0
        var pathAtOpen: [LessonLink] = [LessonLink(lesson: LessonID.rules, card: 0)]
        VisionLearnLaunch.open(app) {
            opened += 1
            pathAtOpen = app.learnPath
        }
        XCTAssertEqual(opened, 1)
        XCTAssertTrue(pathAtOpen.isEmpty, "emptied before the open request")
        XCTAssertTrue(app.learnPath.isEmpty)
        XCTAssertEqual(app.selectedTab, AppTab.play, "Vision never switches the iOS tab")
    }

    /// One valid 「游戏」 tap opens the hub exactly once and leaves both paths (the hub's picker page too) as they are.
    @MainActor
    func testReturnToHubOpensOnceWithoutChangingThePath() {
        let (app, store) = hermetic()
        XCTAssertTrue(store.openInfinitePicker(app: app))
        app.learnPath = [LessonLink(lesson: LessonID.singles, card: 1)]
        let path: [Route] = app.path
        let learnPath: [LessonLink] = app.learnPath
        XCTAssertTrue(store.canReturnToHub(app: app))
        var opened: Int = 0
        let returned: Bool = VisionLearnLaunch.returnToHub(app: app, sessions: store) { opened += 1 }
        XCTAssertTrue(returned)
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(app.path, path)
        XCTAssertEqual(app.learnPath, learnPath)
    }

    /// No open request while a board is owned, a game route waits, a board request is pending or the board's
    /// dismissal gate is closed.
    @MainActor
    func testReturnToHubRefusesOwnedPendingRequestedAndClosingBoards() throws {
        var opened: Int = 0
        let count: () -> Void = { opened += 1 }

        // Owned.
        let (app1, owned) = hermetic()
        _ = owned.claimBoard()
        XCTAssertFalse(owned.canReturnToHub(app: app1))
        XCTAssertFalse(VisionLearnLaunch.returnToHub(app: app1, sessions: owned, open: count))

        // A game route waits for its board.
        let (app2, pending) = hermetic()
        app2.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertFalse(pending.canReturnToHub(app: app2))
        XCTAssertFalse(VisionLearnLaunch.returnToHub(app: app2, sessions: pending, open: count))

        // The board's dismissal gate is closed.
        let (app3, closing) = hermetic()
        closing.boardDismissalRequested(presentation: UUID())
        XCTAssertFalse(closing.canOpenBoard)
        XCTAssertFalse(closing.canReturnToHub(app: app3))
        XCTAssertFalse(VisionLearnLaunch.returnToHub(app: app3, sessions: closing, open: count))

        // A board request is pending (the route then removed, so the request alone refuses).
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.seedSave = true
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch(config)
        let app4: AppModel = launch.app
        let requested: VisionSessionStore = VisionSessionStore(closingSeconds: 60, storage: launch.storage)
        XCTAssertEqual(requested.playFromHub(app4), VisionPlayAction.resume)
        _ = try XCTUnwrap(requested.attach(app: app4))
        let old: UUID = try XCTUnwrap(requested.claimBoard(after: nil))
        XCTAssertTrue(requested.closeBoard(app: app4, presentation: old, dismiss: true).dismisses)
        XCTAssertEqual(VisionPlayPolicy.play(app4), VisionPlayAction.resume)
        XCTAssertTrue(requested.closeBoard(app: app4, presentation: old, dismiss: false).asksHubForBoard)
        XCTAssertTrue(requested.boardIsRequested)
        XCTAssertFalse(VisionLearnLaunch.returnToHub(app: app4, sessions: requested, open: count))
        app4.path = []
        XCTAssertTrue(requested.boardIsRequested)
        XCTAssertNil(requested.boardOwner)
        XCTAssertTrue(requested.canOpenBoard)
        XCTAssertFalse(requested.canReturnToHub(app: app4))
        XCTAssertFalse(VisionLearnLaunch.returnToHub(app: app4, sessions: requested, open: count))

        XCTAssertEqual(opened, 0)
    }

    /// The return probe advances only in order (dismiss requested → hub gone → return → hub appeared), only for a
    /// `-vision-learn-return 1` launch on the Learn tab, and the marker is written once.
    @MainActor
    func testLearnReturnProbeAdvancesInOrder() throws {
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.learnReturn = true
        let (app, store) = hermetic(options: options, initialTab: AppTab.learn)
        XCTAssertFalse(store.hubAppeared())
        store.hubDisappeared()
        XCTAssertEqual(store.learnReturnProbe, VisionLearnReturnProbe.idle, "a disappearance before the request")
        XCTAssertFalse(store.takeLearnReturnStep())
        XCTAssertTrue(store.beginLearnReturnProbe(app: app))
        XCTAssertFalse(store.beginLearnReturnProbe(app: app), "first Learn appearance only")
        XCTAssertFalse(store.takeLearnReturnStep())
        store.hubDisappeared()
        XCTAssertEqual(store.learnReturnProbe, VisionLearnReturnProbe.hubGone)
        XCTAssertTrue(store.takeLearnReturnStep())
        XCTAssertFalse(store.takeLearnReturnStep())
        var opened: Int = 0
        let returned: Bool = VisionLearnLaunch.returnToHub(app: app, sessions: store) { opened += 1 }
        XCTAssertTrue(returned)
        XCTAssertEqual(opened, 1)
        XCTAssertTrue(store.hubAppeared())
        XCTAssertFalse(store.hubAppeared())
        XCTAssertEqual(store.learnReturnProbe, VisionLearnReturnProbe.done)

        let directory: URL = VisionTestSupport.temporaryDirectory()
        XCTAssertTrue(VisionLearnLaunch.writeReturnMarker(directory: directory))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent(VisionLearnLaunch.returnMarkerName).path))

        // Without the option, or without the Learn tab, the probe never starts.
        let (app2, store2) = hermetic(initialTab: AppTab.learn)
        XCTAssertFalse(store2.beginLearnReturnProbe(app: app2))
        let (app3, store3) = hermetic(options: options)
        XCTAssertFalse(store3.beginLearnReturnProbe(app: app3))

        // A refused return ends the probe without a marker.
        let (app4, store4) = hermetic(options: options, initialTab: AppTab.learn)
        XCTAssertTrue(store4.beginLearnReturnProbe(app: app4))
        store4.hubDisappeared()
        XCTAssertTrue(store4.takeLearnReturnStep())
        _ = store4.claimBoard()
        let refused: Bool = VisionLearnLaunch.returnToHub(app: app4, sessions: store4) {}
        XCTAssertFalse(refused)
        store4.learnReturnRefused()
        XCTAssertEqual(store4.learnReturnProbe, VisionLearnReturnProbe.refused)
        XCTAssertFalse(store4.hubAppeared())
    }
}
