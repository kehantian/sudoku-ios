import XCTest
import SudokuCore
@testable import SudokuVision

/// Navigation projection and the launch replay rule (PLAN-visionos §4.4): the hub and the board read one
/// `AppModel.path`, and a launch is applied at most once, whatever the board window does.
final class VisionNavigationTests: XCTestCase {
    /// Classic 简单 level 1, what `AppModel.levelRequest` builds (spelled out here: that method is main-actor
    /// isolated and this is a stored property of a nonisolated test case).
    private let levelOne: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                                difficulty: Difficulty.preset(Preset.easy),
                                                                source: SeedSource.level(1))

    // MARK: - Projection

    func testProjectionOfThePath() {
        let game: GameLaunch = GameLaunch.generate(levelOne)
        let levels: Route = Route.levels(GameMode.classic, Preset.easy)
        let picker: Route = Route.infinite(GameMode.classic)

        XCTAssertEqual(VisionNavigation.hubPath([]), [])
        XCTAssertNil(VisionNavigation.boardLaunch([]))
        XCTAssertEqual(VisionNavigation.gameLaunches([]), [])

        // The hub shows the path without its game route; the board shows the game route on top.
        let path: [Route] = [levels, Route.game(game)]
        XCTAssertEqual(VisionNavigation.hubPath(path), [levels])
        XCTAssertEqual(VisionNavigation.boardLaunch(path), game)
        XCTAssertEqual(VisionNavigation.gameLaunches(path), [game])

        // No game on top: no board.
        XCTAssertNil(VisionNavigation.boardLaunch([levels]))
        XCTAssertNil(VisionNavigation.boardLaunch([Route.game(game), picker]))
        XCTAssertEqual(VisionNavigation.hubPath([Route.game(game), picker]), [picker])
        XCTAssertEqual(VisionNavigation.gameLaunches([Route.game(game), picker]), [game])

        // Closing the board pops the game route on top and nothing else; a second close changes nothing.
        XCTAssertEqual(VisionNavigation.pathAfterBoardClosed(path), [levels])
        XCTAssertEqual(VisionNavigation.pathAfterBoardClosed([levels]), [levels])
        XCTAssertEqual(VisionNavigation.pathAfterBoardClosed([Route.game(game)]), [])
        XCTAssertEqual(VisionNavigation.pathAfterBoardClosed([]), [])
    }

    /// 「下一关」 replaces the top route (shared `playNext`), so the board's launch swaps and the hub's path is
    /// unchanged.
    @MainActor
    func testNextLevelReplacesTheBoardLaunch() {
        let app: AppModel = VisionTestSupport.hermeticApp()
        app.playMode(GameMode.classic)
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), GameLaunch.generate(levelOne))
        XCTAssertEqual(VisionNavigation.hubPath(app.path), [])
        app.playNext(after: levelOne)
        let levelTwo: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy,
                                                                level: 2)
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), GameLaunch.generate(levelTwo))
        XCTAssertEqual(VisionNavigation.hubPath(app.path), [])
    }

    // MARK: - Launch replay rule

    /// A generated game: the board attaching again and again (a window closed, reopened or rebuilt while the
    /// route is current) loads nothing more. One game model, one apply, no `abandoned` record.
    @MainActor
    func testGenerateLaunchIsAppliedOnce() async throws {
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch()
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        app.playMode(GameMode.classic)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertEqual(session.launch, GameLaunch.generate(levelOne))
        XCTAssertEqual(session.applyCount, 1)
        XCTAssertNil(session.game, "generation runs off the main actor")
        // Attaching while it still generates starts nothing new.
        XCTAssertTrue(store.attach(app: app) === session)
        _ = await session.loadTask?.value
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.request, levelOne)
        XCTAssertTrue(app.slotKeys.contains(SaveSlot.main), "the new game was saved once it was shown")
        let identity: String = game.testInstanceID

        for _ in 0..<3 {
            let again: VisionGameSession = try XCTUnwrap(store.attach(app: app))
            XCTAssertTrue(again === session)
            session.start(app: app)
        }
        _ = await session.loadTask?.value
        XCTAssertEqual(session.applyCount, 1)
        XCTAssertEqual(session.game?.testInstanceID, identity)
        XCTAssertEqual(store.sessionCount, 1)
        XCTAssertTrue(app.history.log.records.isEmpty)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(levelOne))])
    }

    /// Closing the board mid-game and returning through 「继续」 resumes the same game with its digits and writes
    /// no `abandoned` record (acceptance S8), although the save was played for more than the 60 s an abandoned
    /// record needs. A second close signal is a no-op.
    @MainActor
    func testCloseAndContinueResumesWithoutAbandonedRecord() throws {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.seedSave = true  // main slot: classic 简单 level 12, 312 s, r2c2 empty
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch(config)
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let resume: GameLaunch = GameLaunch.resume(SaveSlot.main)

        app.playMode(GameMode.classic)
        XCTAssertEqual(app.path, [Route.game(resume)])
        let first: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(first.game, "a resume loads at once")
        XCTAssertGreaterThanOrEqual(game.elapsed(at: Date()), HistoryLog.abandonMinimumSeconds)
        first.tapCell(10)
        first.tapBead(7)
        first.toggleNotes()
        XCTAssertEqual(game.state.cells[10].value, 7)

        // The window closes: paused and saved, route popped, session ended.
        store.boardClosed(app: app)
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertTrue(first.isEnded)
        XCTAssertNil(store.current)
        XCTAssertEqual(store.sessionCount, 0)
        store.boardClosed(app: app)
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertTrue(app.slotKeys.contains(SaveSlot.main), "closing never retires the save")

        // 「继续」: the same game, not a replay of anything.
        app.playMode(GameMode.classic)
        XCTAssertEqual(app.path, [Route.game(resume)])
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertFalse(second === first)
        let resumed: GameModel = try XCTUnwrap(second.game)
        XCTAssertEqual(resumed.request, game.request)
        XCTAssertEqual(resumed.state.cells[10].value, 7)
        XCTAssertTrue(resumed.noteMode, "note mode is saved with the game")
        XCTAssertEqual(resumed.selected, 10)
        XCTAssertEqual(resumed.state.mistakes, game.state.mistakes)
        XCTAssertGreaterThanOrEqual(resumed.elapsed(at: Date()), 312)
        XCTAssertTrue(app.history.log.records.isEmpty, "no abandoned record")

        // An ended session never acts again.
        first.start(app: app)
        first.tapCell(11)
        XCTAssertNil(first.ringCell)
        XCTAssertEqual(first.applyCount, 1)
    }

    /// Closing the board while its game still generates: the result is dropped; nothing is recorded or saved.
    @MainActor
    func testCloseWhileGeneratingDropsTheLoad() async throws {
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch()
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        app.playMode(GameMode.classic)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let task: Task<Void, Never>? = session.loadTask
        XCTAssertNotNil(task)
        store.boardClosed(app: app)
        _ = await task?.value
        XCTAssertNil(session.game)
        XCTAssertTrue(session.isEnded)
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertFalse(app.slotKeys.contains(SaveSlot.main))
        XCTAssertTrue(app.history.log.records.isEmpty)
        XCTAssertNil(app.progress.record(mode: GameMode.classic, preset: Preset.easy, level: 1),
                     "the level was never marked played")
    }

    /// Sessions live exactly as long as their route is on the path.
    @MainActor
    func testSessionsFollowThePath() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        let fixture: GameLaunch = GameLaunch.fixture("classic-progress")
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), fixture)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertTrue(store.current === session)
        let identity: String = try XCTUnwrap(session.game?.testInstanceID)
        XCTAssertTrue(store.attach(app: app) === session)
        XCTAssertEqual(session.game?.testInstanceID, identity, "a fixture launch is applied once too")
        XCTAssertEqual(session.applyCount, 1)

        // The route is replaced (as 「下一关」 does): the old session ends, the new launch gets its own.
        app.replaceTop(with: GameLaunch.fixture("classic-notes"))
        let next: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertFalse(next === session)
        XCTAssertTrue(session.isEnded)
        XCTAssertEqual(store.sessionCount, 1)
        XCTAssertEqual(next.game?.noteMode, true)

        // The route leaves the path: the board has nothing to show.
        app.leaveGame()
        XCTAssertNil(store.attach(app: app))
        XCTAssertNil(store.current)
        XCTAssertTrue(next.isEnded)
        XCTAssertEqual(store.sessionCount, 0)
    }

    /// §7.4 rule 1 at the board: no launch shows a killer game. A killer request or save pops its route and leaves
    /// the data alone; a killer fixture name shows the classic fixture.
    @MainActor
    func testNoKillerGameReachesTheBoard() throws {
        let app: AppModel = VisionTestSupport.hermeticApp()
        let store: VisionSessionStore = VisionSessionStore()
        let killer: GenerationRequest = AppModel.levelRequest(mode: GameMode.killer, preset: Preset.easy, level: 1)
        app.path = [Route.game(GameLaunch.generate(killer))]
        XCTAssertNil(store.attach(app: app))
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertEqual(store.sessionCount, 0)
        XCTAssertTrue(app.history.log.records.isEmpty)

        // A killer save in an infinite slot (classic play never writes it): resuming it is refused, the save stays.
        let stream: GenerationRequest = GenerationRequest(mode: GameMode.killer,
                                                          difficulty: Difficulty.preset(Preset.easy),
                                                          source: SeedSource.infinite(1))
        let killerGame: GameModel = UITestFixtures.killerProgress(app: app)
        let save: SaveGame = SaveGame(request: stream, baseSeed: 0, state: killerGame.state, elapsedSeconds: 421,
                                      noteMode: false, selectedCell: nil, assisted: false)
        app.storeSave(save, refreshRecent: true)
        let slot: String = SaveSlot.key(for: stream)
        app.path = [Route.game(GameLaunch.resume(slot))]
        XCTAssertNil(store.attach(app: app))
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertTrue(app.slotKeys.contains(slot), "the killer save is untouched")
        XCTAssertNil(app.newestSlot(mode: GameMode.classic), "and it is skipped when choosing what to continue")

        // 「继续」 / 「开始」 therefore starts classic level 1 beside it.
        app.playMode(GameMode.classic)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(levelOne))])
        XCTAssertTrue(app.slotKeys.contains(slot))

        let (fixtureApp, fixtureStore) = VisionTestSupport.fixtureApp("killer-progress")
        let session: VisionGameSession = try XCTUnwrap(fixtureStore.attach(app: fixtureApp))
        XCTAssertEqual(session.game?.isKiller, false)
    }
}
