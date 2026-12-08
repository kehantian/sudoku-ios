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

    /// 基础, 技巧 then 数学 (S5), in catalog order, numbered 1–15 across the sections, titled by `LessonCopy`;
    /// 杀手数独 is not shipped.
    func testSectionsFollowTheCatalogAndNumberAcross() {
        let sections: [VisionLearnSection] = VisionLearnCatalog.sections()
        XCTAssertEqual(sections.map { (s: VisionLearnSection) -> LessonGroup in s.group },
                       [LessonGroup.basics, LessonGroup.techniques, LessonGroup.math])
        let rows: [VisionLearnRow] = sections.flatMap { (s: VisionLearnSection) -> [VisionLearnRow] in s.rows }
        XCTAssertEqual(rows.map { (r: VisionLearnRow) -> LessonID in r.lesson },
                       [LessonID.rules, LessonID.singles, LessonID.locked, LessonID.pairs, LessonID.xwing,
                        LessonID.latin, LessonID.count, LessonID.seventeen, LessonID.coloring, LessonID.killerMath,
                        LessonID.gauss, LessonID.exactCover, LessonID.integerProgram, LessonID.symmetry,
                        LessonID.growth])
        XCTAssertEqual(rows.map { (r: VisionLearnRow) -> Int in r.number }, Array(1...15))
        for row in rows {
            XCTAssertEqual(row.title, LessonCopy.title(row.lesson))
            XCTAssertFalse(row.title.isEmpty)
        }
        for section in sections {
            XCTAssertFalse(LessonCopy.groupTitle(section.group).isEmpty)
        }
        // 数学 continues the numbers after 技巧 (S5); without it, 基础 and 技巧 keep 1–5.
        XCTAssertEqual(sections.last?.group, LessonGroup.math)
        XCTAssertEqual(sections.last?.rows.first?.number, 6)
        XCTAssertEqual(sections.last?.rows.count, 10)
        let withoutMath: [VisionLearnSection] = VisionLearnCatalog.sections(groups: [LessonGroup.basics,
                                                                                     LessonGroup.techniques])
        XCTAssertEqual(withoutMath.flatMap { (s: VisionLearnSection) -> [VisionLearnRow] in s.rows }.count, 5)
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
                if let drawing = model.drawing(for: card) {
                    // A drawn 数学 figure (S5, including the 4 x 4 board count.swap4): no board frame, a label.
                    XCTAssertNil(VisionLessonView.stillFrame(card, model: model), name)
                    XCTAssertEqual(VisionLessonView.figureLabel(card, model: model), drawing.label, name)
                    continue
                }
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
                    // rules4 / latin4 (the mini exercise) or sym4 (S5); never a hidden 杀手数独 explorer.
                    XCTAssertTrue(LatinExercise.named(exercise) != nil || SymmetryExercise.named(exercise) != nil,
                                  name)
                    XCTAssertNil(VisionLessonView.stillFrame(card, model: model), name)
                case .figure:
                    XCTFail("a figure card without a drawing: " + name)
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

    /// Valid selectors of the shipped groups open their card; 拉丁方 (数学) since its group ships (S5).
    func testSelectorAcceptsShownCards() {
        XCTAssertEqual(VisionLearnCatalog.link(id: "rules", card: 0), LessonLink(lesson: LessonID.rules, card: 0))
        XCTAssertEqual(VisionLearnCatalog.link(id: "singles", card: 3), LessonLink(lesson: LessonID.singles, card: 3))
        XCTAssertEqual(VisionLearnCatalog.link(id: "singles", card: 1), LessonLink(lesson: LessonID.singles, card: 1))
        XCTAssertEqual(VisionLearnCatalog.link(id: "rules", card: 4), LessonLink(lesson: LessonID.rules, card: 4))
        XCTAssertEqual(VisionLearnCatalog.link(id: "latin", card: 0), LessonLink(lesson: LessonID.latin, card: 0),
                       "数学 ships in S5")
        XCTAssertNil(VisionLearnCatalog.link(id: "latin", card: 0,
                                             groups: [LessonGroup.basics, LessonGroup.techniques]),
                     "a group that is not shipped stays closed")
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

    // MARK: - S4: timing tables, frames and the frozen rule

    /// Key frames, reveal start and the cross-fade layers of iOS `BoardAnimationView` (copied into
    /// `VisionFigureTiming`) for 1, 2, 3 and 5 stages.
    @MainActor
    func testTimingTablesForOneTwoThreeAndFiveStages() {
        XCTAssertEqual(VisionFigureTiming.keyFrames(1), [1.0])
        XCTAssertEqual(VisionFigureTiming.keyFrames(2), [0.5, 1.0])
        XCTAssertEqual(VisionFigureTiming.keyFrames(3), [0.35, 0.70, 1.0])
        let five: [Double] = VisionFigureTiming.keyFrames(5)
        XCTAssertEqual(five.count, 5)
        for (k, frame) in five.enumerated() {
            XCTAssertEqual(frame, Double(k + 1) / 5, accuracy: 1e-12)
        }
        XCTAssertEqual(VisionFigureTiming.revealFrom(1), 0.7)
        XCTAssertEqual(VisionFigureTiming.revealFrom(2), 0.5)
        XCTAssertEqual(VisionFigureTiming.revealFrom(3), 0.70)
        XCTAssertEqual(VisionFigureTiming.revealFrom(5), 0.8, accuracy: 1e-12)

        // One stage: always the stage itself, nothing fading in.
        for p in [0.0, 0.5, 1.0] {
            let one: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: 1, progress: p)
            XCTAssertEqual(one.base, 0)
            XCTAssertNil(one.next)
            XCTAssertEqual(one.opacity, 0)
        }
        // Two stages: the second fades in from 0.5 to 1.0.
        let two: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: 2, progress: 0.75)
        XCTAssertEqual(two.base, 0)
        XCTAssertEqual(two.next, 1)
        XCTAssertEqual(two.opacity, 0.5, accuracy: 1e-9)
        // Three stages (0.35 / 0.70 / 1.0): before the first key frame, between the first two, at the end.
        let early: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: 3, progress: 0.2)
        XCTAssertEqual(early.base, 0)
        XCTAssertNil(early.next)
        let mid: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: 3, progress: 0.5)
        XCTAssertEqual(mid.base, 0)
        XCTAssertEqual(mid.next, 1)
        XCTAssertEqual(mid.opacity, (0.5 - 0.35) / 0.35, accuracy: 1e-9)
        let end: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: 3, progress: 1)
        XCTAssertEqual(end.base, 2)
        XCTAssertNil(end.next)
        // Five stages at 0.5: stage 1 (0.4) below, stage 2 half faded in.
        let fifth: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: 5, progress: 0.5)
        XCTAssertEqual(fifth.base, 1)
        XCTAssertEqual(fifth.next, 2)
        XCTAssertEqual(fifth.opacity, 0.5, accuracy: 1e-9)

        // The reveal window: only with strikes or places, after the last but one key frame, never at 1.
        var marks: FigureMarks = FigureMarks()
        marks.strikes = [10]
        XCTAssertFalse(VisionFigureTiming.isRevealing(count: 3, marks: FigureMarks.none, progress: 0.9))
        XCTAssertFalse(VisionFigureTiming.isRevealing(count: 3, marks: marks, progress: 0.69))
        XCTAssertTrue(VisionFigureTiming.isRevealing(count: 3, marks: marks, progress: 0.71))
        XCTAssertFalse(VisionFigureTiming.isRevealing(count: 3, marks: marks, progress: 1))
        XCTAssertFalse(VisionFigureTiming.isRevealing(count: 2, marks: marks, progress: 0.5))
        XCTAssertTrue(VisionFigureTiming.isRevealing(count: 2, marks: marks, progress: 0.6))
        XCTAssertTrue(VisionFigureTiming.isRevealing(count: 1, marks: marks, progress: 0))
        XCTAssertFalse(VisionFigureTiming.isRevealing(count: 1, marks: marks, progress: 1))
        XCTAssertTrue(VisionFigureTiming.isRevealing(count: 5, marks: marks, progress: 0.81))
        XCTAssertFalse(VisionFigureTiming.isRevealing(count: 5, marks: marks, progress: 0.79))
    }

    /// An empty 81-cell scene with struck candidates: cell 10 strikes 1 and 2, cell 20 strikes 4.
    private func struckScene() -> ExplainScene {
        var scene: ExplainScene = ExplainScene.plain(values: [UInt8](repeating: 0, count: 81),
                                                     givens: [Bool](repeating: false, count: 81), wrong: [],
                                                     wrongValues: [])
        scene.cells[10].candidates = 0b1011
        scene.cells[10].struck = 0b0011
        scene.cells[20].candidates = 0b1001
        scene.cells[20].struck = 0b1000
        return scene
    }

    /// The revealed last stage shows the struck candidates one by one, each at its own slot boundary (cell 10's two
    /// strikes in the first slot, cell 20's in the second), and is the last stage itself at progress 1.
    @MainActor
    func testRevealedShowsStrikesOneByOneAtTheSlotBoundaries() {
        let last: ExplainScene = struckScene()
        var marks: FigureMarks = FigureMarks()
        marks.strikes = [10, 20]
        let from: Double = VisionFigureTiming.revealFrom(3)
        // The boundaries as `revealed` computes them: slot start + slot × (j + 1) / (bits + 1).
        let slot: Double = FigureMarks.slotLength(count: 2, from: from)
        let first: Double = FigureMarks.slotStart(0, count: 2, from: from)
        let second: Double = FigureMarks.slotStart(1, count: 2, from: from)
        let a: Double = first + slot * Double(1) / Double(3)
        let b: Double = first + slot * Double(2) / Double(3)
        let c: Double = second + slot * Double(1) / Double(2)
        XCTAssertLessThan(a, b)
        XCTAssertLessThan(b, c)
        XCTAssertLessThan(c, 1)
        func struck(_ p: Double) -> [UInt16] {
            let scene: ExplainScene = VisionFigureTiming.revealed(last, before: nil, marks: marks, progress: p,
                                                                  from: from)
            return [scene.cells[10].struck, scene.cells[20].struck]
        }
        XCTAssertEqual(struck(from), [0, 0])
        XCTAssertEqual(struck(a - 1e-9), [0, 0])
        XCTAssertEqual(struck(a), [0b0001, 0])
        XCTAssertEqual(struck(b - 1e-9), [0b0001, 0])
        XCTAssertEqual(struck(b), [0b0011, 0])
        XCTAssertEqual(struck(c - 1e-9), [0b0011, 0])
        XCTAssertEqual(struck(c), [0b0011, 0b1000])
        XCTAssertEqual(VisionFigureTiming.revealed(last, before: nil, marks: marks, progress: 1, from: from), last)
    }

    /// The frame draws the revealing scene inside the reveal window only: the stage cross-fade before it, the last
    /// stage (never revealing) at progress 1. Checked on a hand-made figure and on 最后一个数 card 0, whose trace marks
    /// place a digit.
    @MainActor
    func testFrameRevealsInsideTheWindowAndNeverAtOne() async throws {
        let last: ExplainScene = struckScene()
        let blank: ExplainScene = ExplainScene.plain(values: [UInt8](repeating: 0, count: 81),
                                                     givens: [Bool](repeating: false, count: 81), wrong: [],
                                                     wrongValues: [])
        let stages: [ExplainScene] = [blank, blank, last]
        var marks: FigureMarks = FigureMarks()
        marks.strikes = [10, 20]
        let before: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: stages, marks: marks,
                                                                             progress: 0.5))
        XCTAssertNil(before.revealing)
        XCTAssertEqual(before.next, blank)
        XCTAssertEqual(before.opacity, (0.5 - 0.35) / 0.35, accuracy: 1e-9)
        let inside: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: stages, marks: marks,
                                                                             progress: 0.9))
        let expected: ExplainScene = VisionFigureTiming.revealed(last, before: blank, marks: marks, progress: 0.9,
                                                                 from: VisionFigureTiming.revealFrom(3))
        XCTAssertEqual(inside.revealing, expected)
        XCTAssertEqual(inside.shownScene, expected)
        XCTAssertNotEqual(inside.shownScene, last, "only part of the result is shown inside the window")
        let end: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: stages, marks: marks, progress: 1))
        XCTAssertNil(end.revealing)
        XCTAssertEqual(end.shownScene, last)

        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.singles, card: 0))
        await load(model)
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        let figure: LessonFigure = model.figure(for: card)
        XCTAssertTrue(figure.marks.reveals)
        let count: Int = figure.stages.count
        let from: Double = VisionFigureTiming.revealFrom(count)
        let window: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: figure.stages,
                                                                             marks: figure.marks,
                                                                             progress: (from + 1) / 2))
        XCTAssertNotNil(window.revealing)
        XCTAssertTrue(window.drawsOverlay)
        let still: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: figure.stages,
                                                                            marks: figure.marks, progress: 1))
        XCTAssertNil(still.revealing)
        XCTAssertEqual(still.shownScene, figure.stages.last)
    }

    /// The frozen rule (§4.3): Reduce Motion, VoiceOver, or a UI-test launch without `-uitest-motion 1` freeze the
    /// figure at its last key frame (progress 1); a plain launch and a `-uitest-motion 1` launch play.
    @MainActor
    func testFrozenRuleShowsTheLastKeyFrame() {
        XCTAssertTrue(VisionFigurePlayback.isFrozen(reduceMotion: true, voiceOver: false, isUITest: false,
                                                    motion: false))
        XCTAssertTrue(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: true, isUITest: false,
                                                    motion: false))
        XCTAssertTrue(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: false, isUITest: true,
                                                    motion: false))
        XCTAssertTrue(VisionFigurePlayback.isFrozen(reduceMotion: true, voiceOver: false, isUITest: true,
                                                    motion: true))
        XCTAssertTrue(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: true, isUITest: true,
                                                    motion: true))
        XCTAssertFalse(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: false, isUITest: true,
                                                     motion: true))
        XCTAssertFalse(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: false, isUITest: false,
                                                     motion: false))
        // The launch arguments of the screenshots: `-uitest 1` freezes, `-uitest-motion 1` plays.
        let shot: UITestConfig = UITestConfig(arguments: ["app", "-uitest", "1", "-uitest-tab", "learn"])
        XCTAssertTrue(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: false, config: shot))
        let moving: UITestConfig = UITestConfig(arguments: ["app", "-uitest", "1", "-uitest-motion", "1"])
        XCTAssertFalse(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: false, config: moving))
        XCTAssertFalse(VisionFigurePlayback.isFrozen(reduceMotion: false, voiceOver: false, config: UITestConfig()))

        // Frozen: the first key shown is the last one, at progress 1, for every stage count.
        var marks: FigureMarks = FigureMarks()
        marks.pulses = [3]
        for count in [1, 2, 3, 5] {
            let frames: [Double] = VisionFigurePlayback.frames(stageCount: count)
            let key: Int = VisionFigurePlayback.initialKey(stageCount: count, marks: marks, frozen: true)
            XCTAssertEqual(key, frames.count - 1)
            XCTAssertFalse(VisionFigurePlayback.animates(stageCount: count, marks: marks, frozen: true))
            XCTAssertEqual(VisionFigurePlayback.stillProgress(frozen: true, animates: false, key: key,
                                                              frames: frames), 1)
        }
    }

    /// The time path: plays when there is something to play, starts at progress 0 and ends at 1 over
    /// `VisionFigurePlayback.duration`; a tap replays it. On the frozen path a tap steps the key frames round.
    @MainActor
    func testPlayerTimePathAndTaps() {
        var marks: FigureMarks = FigureMarks()
        marks.pulses = [3]
        XCTAssertTrue(VisionFigurePlayback.animates(stageCount: 3, marks: FigureMarks.none, frozen: false))
        XCTAssertTrue(VisionFigurePlayback.animates(stageCount: 1, marks: marks, frozen: false))
        XCTAssertFalse(VisionFigurePlayback.animates(stageCount: 1, marks: FigureMarks.none, frozen: false),
                       "a demo step's single stage without marks stays still")
        XCTAssertFalse(VisionFigurePlayback.animates(stageCount: 0, marks: marks, frozen: false))
        let frames: [Double] = VisionFigurePlayback.frames(stageCount: 3)
        let key: Int = VisionFigurePlayback.initialKey(stageCount: 3, marks: marks, frozen: false)
        XCTAssertEqual(key, 0)
        XCTAssertEqual(VisionFigurePlayback.stillProgress(frozen: false, animates: true, key: key, frames: frames), 0)
        XCTAssertEqual(VisionFigurePlayback.stillProgress(frozen: false, animates: true, key: 2, frames: frames), 1)
        XCTAssertEqual(VisionFigurePlayback.progress(elapsed: -1), 0)
        XCTAssertEqual(VisionFigurePlayback.progress(elapsed: 0), 0)
        XCTAssertEqual(VisionFigurePlayback.progress(elapsed: VisionFigurePlayback.duration / 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(VisionFigurePlayback.progress(elapsed: 100), 1)
        XCTAssertEqual(VisionFigurePlayback.tap(frozen: false, animates: true, key: 2, frames: frames),
                       VisionFigureTap.replay)
        XCTAssertEqual(VisionFigurePlayback.tap(frozen: false, animates: false, key: 0, frames: [1.0]),
                       VisionFigureTap.none)
        XCTAssertEqual(VisionFigurePlayback.tap(frozen: true, animates: false, key: 2, frames: frames),
                       VisionFigureTap.step(0))
        XCTAssertEqual(VisionFigurePlayback.tap(frozen: true, animates: false, key: 0, frames: frames),
                       VisionFigureTap.step(1))
        XCTAssertEqual(VisionFigurePlayback.tap(frozen: true, animates: false, key: 0, frames: [1.0]),
                       VisionFigureTap.none)
        XCTAssertEqual(VisionFigurePlayback.stillProgress(frozen: true, animates: false, key: 1, frames: frames),
                       0.70)
    }

    // MARK: - S4: card kinds, demo stepping, practice and the mini exercise

    /// The pinned S4 capture selectors, by `DeckCard.index`: `singles:3` practice, `singles:2` demo, `rules:4` the
    /// `rules4` exercise; each opens on that card.
    @MainActor
    func testCaptureSelectorsHaveTheirCardKinds() throws {
        let singles: [DeckCard] = LessonDeck.cards(for: LessonID.singles)
        let practice: DeckCard = try XCTUnwrap(singles.first { (c: DeckCard) -> Bool in c.index == 3 })
        guard case .practice = practice.card.kind else {
            return XCTFail("singles:3 is not a practice card")
        }
        let demo: DeckCard = try XCTUnwrap(singles.first { (c: DeckCard) -> Bool in c.index == 2 })
        guard case .demo = demo.card.kind else {
            return XCTFail("singles:2 is not a demo card")
        }
        let rules: [DeckCard] = LessonDeck.cards(for: LessonID.rules)
        let exercise: DeckCard = try XCTUnwrap(rules.first { (c: DeckCard) -> Bool in c.index == 4 })
        XCTAssertEqual(exercise.card.kind, LessonCardKind.exercise("rules4"))
        for selector in ["singles:3", "singles:2", "rules:4"] {
            XCTAssertNotNil(VisionLearnCatalog.link(selector: VisionLessonSelector(selector)), selector)
        }
        XCTAssertEqual(VisionLessonView.figureSide(practice.card.kind), 540)
        XCTAssertEqual(VisionLessonView.figureSide(demo.card.kind), 440)
        XCTAssertEqual(VisionLessonView.figureSide(exercise.card.kind), 440)
    }

    /// The demo card steps the real trace through `LessonModel`: ‹ n / m › with `S.explainCounter`, a new player
    /// identity per step, a still single stage (nothing to play).
    @MainActor
    func testDemoCardStepsTheTrace() async throws {
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.singles, card: 2))
        await load(model)
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        XCTAssertEqual(card.index, 2)
        XCTAssertTrue(model.isDemoCard)
        let start: Int = try XCTUnwrap(model.demoPosition)
        let figure: LessonFigure = model.figure(for: card)
        XCTAssertEqual(figure.demoStep, start + 1)
        let count: Int = try XCTUnwrap(figure.demoCount)
        XCTAssertGreaterThan(count, 1)
        XCTAssertEqual(VisionLessonView.demoCounter(figure), S.explainCounter(start + 1, of: count))
        XCTAssertEqual(VisionLessonView.demoCounterSpoken(figure), S.explainCounterSpoken(start + 1, of: count))
        XCTAssertFalse(VisionFigurePlayback.animates(stageCount: figure.stages.count, marks: figure.marks,
                                                     frozen: false))
        let before: String = VisionLessonView.playerIdentity(card, figure: figure, loaded: model.isLoaded)
        if model.canStepDemoForward {
            model.stepDemoForward()
            XCTAssertEqual(model.demoPosition, start + 1)
        } else {
            model.stepDemoBack()
            XCTAssertEqual(model.demoPosition, start - 1)
        }
        let moved: LessonFigure = model.figure(for: card)
        XCTAssertNotEqual(moved.demoStep, figure.demoStep)
        let movedStep: Int = try XCTUnwrap(moved.demoStep)
        XCTAssertEqual(VisionLessonView.demoCounter(moved), S.explainCounter(movedStep, of: count))
        XCTAssertNotEqual(VisionLessonView.playerIdentity(card, figure: moved, loaded: model.isLoaded), before)
        XCTAssertFalse(moved.stages.isEmpty)
        // Off a demo card there is no counter.
        XCTAssertNil(VisionLessonView.demoCounter(LessonFigure.empty))
    }

    /// A practice card through `LessonModel`: the start status, a wrong tap (wrong fill, 「不是这一格。」), every target
    /// (target fill, found, the selected trait's label, 「找到了。」), and 「重来」 back to the start.
    @MainActor
    func testPracticeTapStatusAndReset() async throws {
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.singles, card: 3))
        await load(model)
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        XCTAssertEqual(card.index, 3)
        let puzzle: Puzzle = try XCTUnwrap(model.practicePuzzle(for: card))
        var practice: LessonPractice = try XCTUnwrap(model.practice(for: card))
        XCTAssertEqual(VisionPracticeLayer.status(practice), S.practiceStart)
        let answers: Set<Int> = practice.answers.reduce(into: Set<Int>()) { (all: inout Set<Int>, a: Set<Int>) in
            all.formUnion(a)
        }
        let miss: Int = try XCTUnwrap((0..<81).first { (i: Int) -> Bool in !answers.contains(i) })
        model.tapPractice(card, cell: miss)
        practice = try XCTUnwrap(model.practice(for: card))
        XCTAssertEqual(practice.lastMiss, miss)
        XCTAssertEqual(VisionPracticeLayer.status(practice), S.practiceWrong)
        XCTAssertEqual(VisionPracticeLayer.scene(practice, puzzle: puzzle).cells[miss].fill, ExplainFill.wrong)

        let targets: [Int] = practice.targets.sorted()
        XCTAssertFalse(targets.isEmpty)
        for (k, cell) in targets.enumerated() {
            model.tapPractice(card, cell: cell)
            practice = try XCTUnwrap(model.practice(for: card))
            XCTAssertTrue(practice.found.contains(cell))
            if k < targets.count - 1 {
                XCTAssertEqual(VisionPracticeLayer.status(practice), S.practicePartial(practice.remaining))
            }
        }
        XCTAssertTrue(practice.isDone)
        XCTAssertEqual(VisionPracticeLayer.status(practice), S.practiceDone)
        let scene: ExplainScene = VisionPracticeLayer.scene(practice, puzzle: puzzle)
        for cell in targets {
            XCTAssertEqual(scene.cells[cell].fill, ExplainFill.target)
            XCTAssertEqual(VisionPracticeLayer.cellLabel(practice, cell),
                           S.practiceCellLabel(cell, value: practice.board.values[cell], found: true))
        }
        XCTAssertNotEqual(scene.cells[miss].fill, ExplainFill.wrong, "a hit clears the miss")
        // Done: further taps change nothing.
        model.tapPractice(card, cell: miss)
        XCTAssertEqual(model.practice(for: card), practice)

        model.resetPractice(card)
        practice = try XCTUnwrap(model.practice(for: card))
        XCTAssertTrue(practice.found.isEmpty)
        XCTAssertNil(practice.lastMiss)
        XCTAssertEqual(VisionPracticeLayer.status(practice), S.practiceStart)
    }

    /// The practice board: 60 pt cells on the 540 pt figure, 81 cell labels from `S.practiceCellLabel`, the board
    /// before the step with its givens, drawn as one still frame without marks.
    @MainActor
    func testPracticeBoardHasSixtyPointCellsAndSharedLabels() async throws {
        XCTAssertEqual(VisionPracticeLayer.cellSide(VisionLessonView.practiceFigure), 60)
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.singles, card: 3))
        await load(model)
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        let puzzle: Puzzle = try XCTUnwrap(model.practicePuzzle(for: card))
        let practice: LessonPractice = try XCTUnwrap(model.practice(for: card))
        let scene: ExplainScene = VisionPracticeLayer.scene(practice, puzzle: puzzle)
        XCTAssertEqual(scene.cells.count, 81)
        let givens: [Bool] = BoardFigures.givenFlags(puzzle)
        var labels: Set<String> = []
        for i in 0..<81 {
            XCTAssertEqual(scene.cells[i].value, practice.board.values[i])
            XCTAssertEqual(scene.cells[i].isGiven, givens[i])
            XCTAssertEqual(scene.cells[i].fill, ExplainFill.none)
            let label: String = VisionPracticeLayer.cellLabel(practice, i)
            XCTAssertEqual(label, S.practiceCellLabel(i, value: practice.board.values[i], found: false))
            labels.insert(label)
        }
        XCTAssertEqual(labels.count, 81, "every cell button speaks its own name")
        let frame: VisionFigureFrame = try XCTUnwrap(VisionPracticeLayer.frame(scene))
        XCTAssertEqual(frame.shownScene, scene)
        XCTAssertEqual(frame.marks, FigureMarks.none)
        XCTAssertFalse(frame.drawsOverlay)
    }

    /// The `rules4` mini exercise through `LessonModel`: givens cannot be selected, a repeated digit names its house,
    /// the same digit again clears the cell, the solution reads 「填好了。」, and 「重来」 returns to the givens.
    @MainActor
    func testMiniExerciseSelectionAndCompletion() throws {
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.rules, card: 4))
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        XCTAssertEqual(card.card.kind, LessonCardKind.exercise("rules4"))
        XCTAssertEqual(model.exercise, LatinExercise.rules4)
        XCTAssertEqual(VisionMiniExerciseView.status(model.exercise), S.miniStart)
        XCTAssertNil(model.miniSelected)

        model.selectMini(1)
        XCTAssertNil(model.miniSelected, "a given cannot be selected")
        model.selectMini(0)
        XCTAssertEqual(model.miniSelected, 0)
        model.enterMini(2)
        XCTAssertEqual(model.exercise.values[0], 2)
        let conflict: LatinConflict = try XCTUnwrap(model.exercise.firstConflict)
        XCTAssertEqual(conflict.digit, 2)
        XCTAssertEqual(VisionMiniExerciseView.status(model.exercise),
                       S.miniConflict(house: conflict.house, digit: 2))
        XCTAssertTrue(model.exercise.conflicts.contains(0))
        model.enterMini(2)
        XCTAssertEqual(model.exercise.values[0], 0, "the same digit again clears the cell")
        XCTAssertEqual(VisionMiniExerciseView.status(model.exercise), S.miniStart)

        let solution: [UInt8] = [1, 2, 3, 4, 3, 4, 1, 2, 2, 1, 4, 3, 4, 3, 2, 1]
        for cell in 0..<16 where !model.exercise.isGiven(cell) {
            model.selectMini(cell)
            model.enterMini(Int(solution[cell]))
        }
        XCTAssertEqual(model.exercise.values, solution)
        XCTAssertTrue(model.exercise.isSolved)
        XCTAssertEqual(VisionMiniExerciseView.status(model.exercise), S.miniSolved)

        model.resetMini()
        XCTAssertEqual(model.exercise.values, LatinExercise.rules4.givens)
        XCTAssertNil(model.miniSelected)
        XCTAssertEqual(VisionMiniExerciseView.status(model.exercise), S.miniStart)
    }

    /// The mini board in the 440 pt square: a 364 pt board of 91 pt cells over a 60 pt key row; repeated cells take
    /// the wrong role's fill, the selected cell the target role's.
    @MainActor
    func testMiniBoardMeasuresAndFills() {
        let board: CGFloat = VisionMiniExerciseView.boardSide(VisionLessonView.boardFigure)
        XCTAssertEqual(board, 364)
        XCTAssertEqual(VisionMiniExerciseView.cellSide(board, size: 4), 91)
        XCTAssertGreaterThanOrEqual(VisionMiniExerciseView.keyHeight, 60)
        XCTAssertEqual(board + VisionMiniExerciseView.gap + VisionMiniExerciseView.keyHeight,
                       VisionLessonView.boardFigure)
        XCTAssertEqual(VisionMiniBoardGrid.fillRole(repeated: true, selected: true), ExplainFill.wrong)
        XCTAssertEqual(VisionMiniBoardGrid.fillRole(repeated: true, selected: false), ExplainFill.wrong)
        XCTAssertEqual(VisionMiniBoardGrid.fillRole(repeated: false, selected: true), ExplainFill.target)
        XCTAssertEqual(VisionMiniBoardGrid.fillRole(repeated: false, selected: false), ExplainFill.none)
    }

    // MARK: - S7-layout: room around the lesson text

    /// The lesson layout keeps its breathing room (S7-layout): at least 40 pt from the window edge and 48 pt between
    /// the figure and the text, and at the 960 pt minimum the text column stays at least 380 pt wide next to the
    /// 440 pt figure and 280 pt next to the 540 pt practice board.
    @MainActor
    func testLessonLayoutBreathingRoom() {
        let padding: CGFloat = VisionLessonView.padding
        let gap: CGFloat = VisionLessonView.columnGap
        XCTAssertGreaterThanOrEqual(padding, 40)
        XCTAssertGreaterThanOrEqual(gap, 48)
        let minWidth: CGFloat = VisionLearnWindow.minWidth
        let boardText: CGFloat = minWidth - 2 * padding - VisionLessonView.boardFigure - gap
        let practiceText: CGFloat = minWidth - 2 * padding - VisionLessonView.practiceFigure - gap
        XCTAssertGreaterThanOrEqual(boardText, 380)
        XCTAssertGreaterThanOrEqual(practiceText, 280)
    }

    // MARK: - S5: the 数学 group

    /// The 10 数学 lessons in catalog order.
    private let mathLessons: [LessonID] = [LessonID.latin, LessonID.count, LessonID.seventeen, LessonID.coloring,
                                           LessonID.killerMath, LessonID.gauss, LessonID.exactCover,
                                           LessonID.integerProgram, LessonID.symmetry, LessonID.growth]

    /// The deck card of `lesson` whose Core index (`DeckCard.index`) is `index`.
    private func deckCard(_ lesson: LessonID, _ index: Int) throws -> DeckCard {
        let deck: [DeckCard] = LessonDeck.cards(for: lesson)
        return try XCTUnwrap(deck.first { (c: DeckCard) -> Bool in c.index == index },
                             lesson.rawValue + ":" + String(index))
    }

    /// Every drawn figure of the 数学 group, once per name and occurrence, with its lesson and card.
    @MainActor
    private func mathDrawings() -> [(name: String, drawing: DrawnFigure)] {
        var result: [(name: String, drawing: DrawnFigure)] = []
        var seen: Set<String> = []
        for lesson in mathLessons {
            let model: LessonModel = LessonModel(link: LessonLink(lesson: lesson, card: 0))
            for card in model.cards {
                guard let drawing = model.drawing(for: card) else { continue }
                let key: String = drawing.name + "#" + String(drawing.occurrence)
                if seen.insert(key).inserted {
                    result.append((name: lesson.rawValue + ":" + String(card.index) + " " + key, drawing: drawing))
                }
            }
        }
        return result
    }

    /// 数学 ships with its 10 lessons, and every one of its cards maps to a figure kind (never the empty grid): a drawn
    /// figure for every `figure` card and for the 4 x 4 board count.swap4, a 9 x 9 board with a still frame for the
    /// other boards, the mini exercise for latin4 and the symmetry board for sym4.
    @MainActor
    func testEveryMathCardMapsToAFigureDrawingOrExercise() async throws {
        let math: VisionLearnSection? = VisionLearnCatalog.sections().first { (s: VisionLearnSection) -> Bool in
            s.group == LessonGroup.math
        }
        XCTAssertEqual(math?.rows.map { (r: VisionLearnRow) -> LessonID in r.lesson }, mathLessons)
        var kinds: Set<String> = []
        for lesson in mathLessons {
            let model: LessonModel = LessonModel(link: LessonLink(lesson: lesson, card: 0))
            await load(model)
            XCTAssertEqual(model.cardCount, LessonDeck.cards(for: lesson).count, lesson.rawValue)
            for card in model.cards {
                let name: String = lesson.rawValue + ":" + String(card.index)
                let kind: VisionLessonFigureKind = VisionLessonView.figureKind(card, model: model)
                XCTAssertNotEqual(kind, VisionLessonFigureKind.empty, name)
                switch card.card.kind {
                case .figure:
                    XCTAssertEqual(kind, VisionLessonFigureKind.drawing, name)
                case .board(let board):
                    if DrawnFigure.isDrawnBoard(board) {
                        XCTAssertEqual(kind, VisionLessonFigureKind.drawing, name)
                    } else {
                        XCTAssertEqual(kind, VisionLessonFigureKind.board, name)
                        XCTAssertNotNil(VisionLessonView.stillFrame(card, model: model), name)
                    }
                case .exercise(let exercise):
                    if exercise == "latin4" {
                        XCTAssertEqual(kind, VisionLessonFigureKind.latinExercise, name)
                    } else {
                        XCTAssertEqual(exercise, "sym4", name)
                        XCTAssertEqual(kind, VisionLessonFigureKind.symmetryExercise, name)
                    }
                case .pattern, .demo, .practice:
                    XCTFail("数学 has no trace cards: " + name)
                }
                XCTAssertEqual(VisionLessonView.figureSide(card.card.kind), VisionLessonView.boardFigure, name)
                kinds.insert(String(describing: kind))
            }
        }
        XCTAssertEqual(kinds, ["drawing", "board", "latinExercise", "symmetryExercise"])
        // The hidden 杀手数独 explorers stay the empty grid.
        let cages: DeckCard = try deckCard(LessonID.cages, 0)
        let explorer: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.cages, card: 0))
        XCTAssertEqual(VisionLessonView.figureKind(cages, model: explorer), VisionLessonFigureKind.empty)
    }

    /// Every drawn figure has a non-empty VoiceOver label (the figure's summary, 「小棋盘示意」 for the 4 x 4 board,
    /// else 「图示」), which the lesson view speaks, and plays over the two key frames of iOS `FigurePlayer`.
    @MainActor
    func testDrawnFiguresHaveLabelsAndTwoKeyFrames() throws {
        let drawings: [(name: String, drawing: DrawnFigure)] = mathDrawings()
        XCTAssertGreaterThanOrEqual(drawings.count, 20)
        for entry in drawings {
            XCTAssertFalse(entry.drawing.label.isEmpty, entry.name)
            let frames: [Double] = VisionFigurePlayback.frames(drawing: entry.drawing)
            XCTAssertEqual(frames, [0.5, 1.0], entry.name)
            XCTAssertEqual(VisionFigurePlayback.initialKey(drawing: entry.drawing, frozen: true), 1, entry.name)
            XCTAssertEqual(VisionFigurePlayback.initialKey(drawing: entry.drawing, frozen: false), 0, entry.name)
            XCTAssertTrue(VisionFigurePlayback.animates(drawing: entry.drawing, frozen: false), entry.name)
            XCTAssertFalse(VisionFigurePlayback.animates(drawing: entry.drawing, frozen: true), entry.name)
            // Frozen: the final picture, a tap steps to the half-way frame and back.
            XCTAssertEqual(VisionFigurePlayback.stillProgress(frozen: true, animates: false, key: 1, frames: frames),
                           1.0)
            XCTAssertEqual(VisionFigurePlayback.tap(frozen: true, animates: false, key: 1, frames: frames),
                           VisionFigureTap.step(0))
            XCTAssertEqual(VisionFigurePlayback.tap(frozen: false, animates: true, key: 1, frames: frames),
                           VisionFigureTap.replay)
        }
        XCTAssertEqual(DrawnFigure(name: "count.swap4", occurrence: 0).label, S.figureCaptionSmall)
        let summary: String = try XCTUnwrap(S.figureSummary("latin.square"))
        XCTAssertEqual(DrawnFigure(name: "latin.square", occurrence: 0).label, summary)
        // The lesson view speaks the drawing's label on a drawn card (latin:0, the zh-Hans math capture).
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.latin, card: 0))
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        XCTAssertEqual(VisionLessonView.figureLabel(card, model: model), summary)
    }

    /// 杀手数独里的数 card 3 (killer.row45): the still frame carries the row sweep, the cage outline of
    /// `LessonMath.row45Cage` and its sum `LessonMath.row45CageSum`, drawn by the copied `FigureMarks` (no separate
    /// cage layer).
    @MainActor
    func testRow45FrameHasTheCageOutlineAndSum() throws {
        let card: DeckCard = try deckCard(LessonID.killerMath, 3)
        XCTAssertEqual(card.card.kind, LessonCardKind.board("killer.row45"))
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.killerMath, card: 3))
        XCTAssertEqual(model.currentCard?.index, 3)
        XCTAssertEqual(VisionLessonView.figureKind(card, model: model), VisionLessonFigureKind.board)
        let frame: VisionFigureFrame = try XCTUnwrap(VisionLessonView.stillFrame(card, model: model))
        XCTAssertFalse(frame.marks.cageOutline.isEmpty)
        XCTAssertEqual(frame.marks.cageOutline, LessonMath.row45Cage)
        XCTAssertEqual(frame.marks.cageSum, LessonMath.row45CageSum)
        XCTAssertGreaterThan(frame.marks.cageSum, 0)
        XCTAssertEqual(frame.marks.sweeps, [House.row(LessonMath.row45Row).cells])
        XCTAssertTrue(frame.drawsOverlay)
        XCTAssertNil(frame.tag)
        XCTAssertEqual(frame.base.cells.count, 81)
    }

    /// 1 加到 9 card 2 (`gauss:2`, the en math capture) is the gauss.houses board by `DeckCard.index`: its frame
    /// sweeps a row, a column and a box, with no cage.
    @MainActor
    func testGaussHousesFrameHasSweepsAndNoCage() throws {
        let card: DeckCard = try deckCard(LessonID.gauss, 2)
        XCTAssertEqual(card.card.kind, LessonCardKind.board("gauss.houses"))
        XCTAssertEqual(VisionLearnCatalog.link(selector: VisionLessonSelector("gauss:2")),
                       LessonLink(lesson: LessonID.gauss, card: 2))
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.gauss, card: 2))
        XCTAssertEqual(model.currentCard?.index, 2)
        let frame: VisionFigureFrame = try XCTUnwrap(VisionLessonView.stillFrame(card, model: model))
        XCTAssertFalse(frame.marks.sweeps.isEmpty)
        XCTAssertEqual(frame.marks.sweeps, [House.row(4).cells, House.column(4).cells, House.box(4).cells])
        XCTAssertTrue(frame.marks.cageOutline.isEmpty)
        XCTAssertEqual(frame.marks.cageSum, 0)
        XCTAssertTrue(frame.marks.cages.isEmpty)
        XCTAssertNil(frame.tag)
        XCTAssertEqual(frame.base, model.figure(for: card).stages.last)
    }

    /// 至少 17 个数 card 0 (seventeen.two, first occurrence): stage tags [1, 2, 1, 2, 1]; the answer tag above the
    /// board names the dominant stage (the one fading in once it is half visible) at p = 0.5 and p = 1, and either
    /// side of a cross-fade. The later occurrences have one stage and no tag.
    @MainActor
    func testSeventeenTagNamesTheDominantStage() throws {
        let card: DeckCard = try deckCard(LessonID.seventeen, 0)
        XCTAssertEqual(card.card.kind, LessonCardKind.board("seventeen.two"))
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.seventeen, card: 0))
        let figure: LessonFigure = model.figure(for: card)
        XCTAssertEqual(figure.marks.stageTags, [1, 2, 1, 2, 1])
        XCTAssertEqual(figure.stages.count, 5)
        let tags: [Int] = figure.marks.stageTags
        for p in [0.5, 1.0] {
            let shown: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: 5, progress: p)
            var dominant: Int = shown.base
            if let next = shown.next, shown.opacity >= 0.5 {
                dominant = next
            }
            let frame: VisionFigureFrame = try XCTUnwrap(VisionFigureFrame.make(stages: figure.stages,
                                                                                marks: figure.marks, progress: p))
            XCTAssertEqual(frame.tag, S.seventeenAnswer(tags[dominant]), "p = \(p)")
        }
        // p = 1: the last stage, answer 1. Key frames 0.2 / 0.4 / … : at 0.45 stage 2 (index 1) still dominates,
        // at 0.55 stage 3 (index 2) has taken over.
        XCTAssertEqual(VisionFigureFrame.make(stages: figure.stages, marks: figure.marks, progress: 1)?.tag,
                       S.seventeenAnswer(1))
        XCTAssertEqual(VisionFigureFrame.make(stages: figure.stages, marks: figure.marks, progress: 0.45)?.tag,
                       S.seventeenAnswer(2))
        XCTAssertEqual(VisionFigureFrame.make(stages: figure.stages, marks: figure.marks, progress: 0.55)?.tag,
                       S.seventeenAnswer(1))
        XCTAssertEqual(VisionLessonView.stillFrame(card, model: model)?.tag, S.seventeenAnswer(1))
        let later: DeckCard = try deckCard(LessonID.seventeen, 1)
        let laterFrame: VisionFigureFrame = try XCTUnwrap(VisionLessonView.stillFrame(later, model: model))
        XCTAssertNil(laterFrame.tag)
        XCTAssertFalse(laterFrame.marks.pulses.isEmpty)
    }

    /// 换个样子 card 0 (sym4) through `LessonModel`: each key moves the whole board, which stays a sudoku and tints the
    /// lines of the last move; the status follows; 「重来」 returns to the start.
    @MainActor
    func testSymmetryExerciseMovesThroughLessonModel() throws {
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.symmetry, card: 0))
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        XCTAssertEqual(card.card.kind, LessonCardKind.exercise("sym4"))
        XCTAssertEqual(VisionLessonView.figureKind(card, model: model), VisionLessonFigureKind.symmetryExercise)
        let start: SymmetryExercise = SymmetryExercise.sym4
        XCTAssertEqual(model.symmetry, start)
        XCTAssertEqual(VisionSymmetryExerciseView.status(model.symmetry), S.symmetryStart)

        model.applySymmetry(SymmetryMove.swapRows)
        XCTAssertEqual(model.symmetry.values, SymmetryExercise.applying(SymmetryMove.swapRows, to: start.start,
                                                                        size: 4))
        XCTAssertEqual(model.symmetry.lastMove, SymmetryMove.swapRows)
        XCTAssertTrue(model.symmetry.isChanged)
        XCTAssertTrue(model.symmetry.isValid)
        XCTAssertEqual(VisionSymmetryExerciseView.status(model.symmetry), S.symmetryChanged)
        XCTAssertTrue(VisionSymmetryExerciseView.isMoved(0, size: 4, move: model.symmetry.lastMove))
        XCTAssertTrue(VisionSymmetryExerciseView.isMoved(7, size: 4, move: model.symmetry.lastMove))
        XCTAssertFalse(VisionSymmetryExerciseView.isMoved(8, size: 4, move: model.symmetry.lastMove))

        model.applySymmetry(SymmetryMove.mirror)
        XCTAssertTrue(model.symmetry.isValid)
        XCTAssertEqual(model.symmetry.lastMove, SymmetryMove.mirror)
        XCTAssertTrue(VisionSymmetryExerciseView.isMoved(5, size: 4, move: SymmetryMove.mirror))
        XCTAssertFalse(VisionSymmetryExerciseView.isMoved(1, size: 4, move: SymmetryMove.mirror))
        XCTAssertTrue(VisionSymmetryExerciseView.isMoved(1, size: 4, move: SymmetryMove.swapColumns))
        XCTAssertFalse(VisionSymmetryExerciseView.isMoved(3, size: 4, move: SymmetryMove.swapColumns))
        XCTAssertFalse(VisionSymmetryExerciseView.isMoved(0, size: 4, move: nil))

        model.resetSymmetry()
        XCTAssertEqual(model.symmetry.values, start.start)
        XCTAssertNil(model.symmetry.lastMove)
        XCTAssertEqual(VisionSymmetryExerciseView.status(model.symmetry), S.symmetryStart)
        let identifiers: Set<String> = Set(SymmetryMove.allCases.map { (m: SymmetryMove) -> String in
            VisionSymmetryExerciseView.identifier(m)
        })
        XCTAssertEqual(identifiers, ["sym_key_swap_rows", "sym_key_swap_columns", "sym_key_mirror"])
        for move in SymmetryMove.allCases {
            XCTAssertFalse(S.symmetryKey(move).isEmpty)
            XCTAssertFalse(S.symmetryKeyLabel(move).isEmpty)
        }
    }

    /// The pinned math captures: `latin:0` is the drawn 4 x 4 Latin square, and 拉丁方's latin4 card drives the S4
    /// mini exercise through `LessonModel`.
    @MainActor
    func testMathCaptureSelectorsAndTheLatinExercise() throws {
        XCTAssertEqual(VisionLearnCatalog.link(selector: VisionLessonSelector("latin:0")),
                       LessonLink(lesson: LessonID.latin, card: 0))
        let square: DeckCard = try deckCard(LessonID.latin, 0)
        XCTAssertEqual(square.card.kind, LessonCardKind.figure("latin.square"))
        let model: LessonModel = LessonModel(link: LessonLink(lesson: LessonID.latin, card: 1))
        let card: DeckCard = try XCTUnwrap(model.currentCard)
        XCTAssertEqual(card.card.kind, LessonCardKind.exercise("latin4"))
        XCTAssertEqual(VisionLessonView.figureKind(card, model: model), VisionLessonFigureKind.latinExercise)
        XCTAssertEqual(model.exercise, LatinExercise.latin4)
        XCTAssertEqual(VisionMiniExerciseView.status(model.exercise), S.miniStart)
        let empty: Int = try XCTUnwrap((0..<16).first { (c: Int) -> Bool in !model.exercise.isGiven(c) })
        model.selectMini(empty)
        XCTAssertEqual(model.miniSelected, empty)
        model.enterMini(1)
        XCTAssertEqual(model.exercise.values[empty], 1)
        model.resetMini()
        XCTAssertEqual(model.exercise.values, LatinExercise.latin4.givens)
    }

    /// The colours of `view` rendered at `side` points (scale 1), each pixel as packed RGBA; nil if nothing rendered.
    @MainActor
    private func renderedColours<Content: View>(_ view: Content, side: CGFloat) -> Set<UInt32>? {
        let renderer: ImageRenderer<Content> = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: side, height: side)
        guard let image = renderer.cgImage else { return nil }
        let width: Int = image.width
        let height: Int = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels: [UInt8] = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var colours: Set<UInt32> = []
        var k: Int = 0
        while k + 3 < pixels.count {
            let red: UInt32 = UInt32(pixels[k]) << 24
            let green: UInt32 = UInt32(pixels[k + 1]) << 16
            let blue: UInt32 = UInt32(pixels[k + 2]) << 8
            let alpha: UInt32 = UInt32(pixels[k + 3])
            colours.insert(red | green | blue | alpha)
            k += 4
        }
        return colours
    }

    /// Every drawn figure of the group renders (`ImageRenderer`, the final picture at progress 1) to a bitmap with at
    /// least 3 distinct colours that the empty figure square (an unknown name: the board square only) does not
    /// have, so each drawing puts its own marks on the board, not only background.
    @MainActor
    func testEveryDrawnFigureRendersItsOwnColours() throws {
        let side: CGFloat = 240
        let blank: VisionDrawnFigureView = VisionDrawnFigureView(figure: DrawnFigure(name: "", occurrence: 0),
                                                                 progress: 1, side: side)
        let background: Set<UInt32> = try XCTUnwrap(renderedColours(blank, side: side), "the empty square renders")
        XCTAssertGreaterThanOrEqual(background.count, 1)
        let drawings: [(name: String, drawing: DrawnFigure)] = mathDrawings()
        XCTAssertGreaterThanOrEqual(drawings.count, 20)
        for entry in drawings {
            let view: VisionDrawnFigureView = VisionDrawnFigureView(figure: entry.drawing, progress: 1, side: side)
            guard let colours = renderedColours(view, side: side) else {
                XCTFail("no cgImage: " + entry.name)
                continue
            }
            let own: Set<UInt32> = colours.subtracting(background)
            XCTAssertGreaterThanOrEqual(colours.count, 3, entry.name)
            XCTAssertGreaterThanOrEqual(own.count, 3, entry.name)
        }
    }
}
