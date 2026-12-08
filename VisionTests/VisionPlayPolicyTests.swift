import XCTest
import SudokuCore
@testable import SudokuVision

/// The slice's boundary (PLAN-visionos §11: classic levels only, no infinite play): what the hub continues or
/// starts, what the board accepts, which board window may close a game, the elapsed-time checkpoint, and the
/// winning bead's commit.
final class VisionPlayPolicyTests: XCTestCase {
    private let levelOne: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                                difficulty: Difficulty.preset(Preset.easy),
                                                                source: SeedSource.level(1))
    private let classicStream: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                                     difficulty: Difficulty.preset(Preset.easy),
                                                                     source: SeedSource.infinite(1))

    // MARK: - The decision

    func testOnlyClassicLevelsAreInTheSlice() {
        XCTAssertTrue(VisionPlayPolicy.isClassicLevel(levelOne))
        XCTAssertFalse(VisionPlayPolicy.isClassicLevel(classicStream))
        let random: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                          difficulty: Difficulty.preset(Preset.easy),
                                                          source: SeedSource.random(7))
        XCTAssertFalse(VisionPlayPolicy.isClassicLevel(random))
        let killer: GenerationRequest = GenerationRequest(mode: GameMode.killer,
                                                          difficulty: Difficulty.preset(Preset.easy),
                                                          source: SeedSource.level(1))
        XCTAssertFalse(VisionPlayPolicy.isClassicLevel(killer))
    }

    func testDecision() {
        let easyOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)
        let hardFour: VisionLevelRef = VisionLevelRef(preset: Preset.hard, level: 4)
        let random: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                          difficulty: Difficulty.preset(Preset.easy),
                                                          source: SeedSource.random(7))

        // A game route on top stays, whatever else is true.
        XCTAssertEqual(VisionPlayPolicy.decide(top: GameLaunch.generate(levelOne), levelSlotOccupied: true,
                                               levelSlotRequest: levelOne, nextLevels: [easyOne]),
                       VisionPlayAction.keepOpen)
        // A classic level in the level slot is resumed.
        XCTAssertEqual(VisionPlayPolicy.decide(top: nil, levelSlotOccupied: true, levelSlotRequest: levelOne,
                                               nextLevels: [easyOne]),
                       VisionPlayAction.resume)
        // Anything else in the level slot blocks a start: a level would overwrite it.
        XCTAssertEqual(VisionPlayPolicy.decide(top: nil, levelSlotOccupied: true, levelSlotRequest: random,
                                               nextLevels: [easyOne]),
                       VisionPlayAction.nothing)
        XCTAssertEqual(VisionPlayPolicy.decide(top: nil, levelSlotOccupied: true, levelSlotRequest: nil,
                                               nextLevels: [easyOne]),
                       VisionPlayAction.nothing)
        // A free level slot: the first unfinished classic level.
        XCTAssertEqual(VisionPlayPolicy.decide(top: nil, levelSlotOccupied: false, levelSlotRequest: nil,
                                               nextLevels: [hardFour, easyOne]),
                       VisionPlayAction.start(hardFour))
        // Every classic level is done: nothing, and in particular no infinite puzzle.
        XCTAssertEqual(VisionPlayPolicy.decide(top: nil, levelSlotOccupied: false, levelSlotRequest: nil,
                                               nextLevels: []),
                       VisionPlayAction.nothing)
    }

    @MainActor
    func testFreshStoreStartsLevelOne() {
        let app: AppModel = VisionTestSupport.hermeticApp()
        let levels: [VisionLevelRef] = VisionPlayPolicy.nextLevels(app)
        XCTAssertEqual(levels.count, Preset.allCases.count)
        XCTAssertEqual(levels.first, VisionLevelRef(preset: Preset.easy, level: 1))
        let action: VisionPlayAction = VisionPlayPolicy.action(for: app)
        XCTAssertEqual(action, VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))
        XCTAssertEqual(VisionPlayPolicy.request(of: action, app: app), levelOne)
        XCTAssertEqual(VisionPlayPolicy.play(app), action)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(levelOne))])
        // A second tap while the game generates starts nothing.
        XCTAssertEqual(VisionPlayPolicy.play(app), VisionPlayAction.keepOpen)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(levelOne))])
        XCTAssertEqual(VisionPlayPolicy.request(of: VisionPlayAction.keepOpen, app: app), levelOne)
    }

    @MainActor
    func testLevelSlotIsResumed() {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.seedSave = true  // main slot: classic 简单 level 12
        let app: AppModel = AppModel(config: config)
        let saved: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: 12)
        let action: VisionPlayAction = VisionPlayPolicy.action(for: app)
        XCTAssertEqual(action, VisionPlayAction.resume)
        XCTAssertEqual(VisionPlayPolicy.request(of: action, app: app), saved)
        VisionPlayPolicy.play(app)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.resume(SaveSlot.main))])
    }

    // MARK: - Infinite saves

    /// An inherited classic infinite save is the newest classic save, so the shared `playMode(.classic)` would
    /// resume it. The hub starts classic level 1 instead, and the infinite save keeps its bytes through the whole
    /// game.
    @MainActor
    func testHubNeverResumesAnInfiniteSave() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        var config: UITestConfig = UITestConfig()
        config.seedInfinite = true  // an in-progress classic 中等 infinite puzzle (index 4)
        let launch: VisionLaunch = VisionStorage.makeLaunch(config: config, files: FileStore(directory: directory))
        let app: AppModel = launch.app
        let slot: String = try XCTUnwrap(app.newestSlot(mode: GameMode.classic),
                                         "control: the shared model would resume this save")
        XCTAssertNotEqual(slot, SaveSlot.main)
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.fileName(slot))
        let bytes: Data = try Data(contentsOf: slotFile)

        XCTAssertEqual(VisionPlayPolicy.play(app),
                       VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(levelOne))])
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        _ = await session.loadTask?.value
        XCTAssertEqual(session.game?.request, levelOne)
        store.boardClosed(app: app)
        XCTAssertEqual(VisionPlayPolicy.action(for: app), VisionPlayAction.resume, "the level, not the stream")
        XCTAssertTrue(app.slotKeys.contains(slot))
        XCTAssertEqual(try Data(contentsOf: slotFile), bytes)
        XCTAssertTrue(app.history.log.records.isEmpty)
    }

    /// The board boundary (rewritten in S1b for the excluded requests, learn-infinite plan §5): classic preset
    /// Infinite games are playable now, but a killer or custom request, a legacy random one, and a killer or
    /// custom slot never become a game, whoever put its route on the path, on a guarded store. The route is popped;
    /// no file is read, written or removed (only the five live names ever reach admission). The killer fixture,
    /// and the infinite fixture outside a UI-test launch, show the classic fixture.
    @MainActor
    func testBoardRefusesInfiniteLaunches() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        var config: UITestConfig = UITestConfig()
        config.seedInfinite = true  // classic 中等 #4 in progress, cursors for classic custom and killer streams
        let launch: VisionLaunch = VisionStorage.makeLaunch(config: config, files: FileStore(directory: directory))
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let before: [String: Data?] = VisionSlotFixtures.snapshot(directory)
        let custom: Difficulty = Difficulty.customClassic(ClassicCustom())
        let excluded: [GenerationRequest] = [
            GenerationRequest(mode: GameMode.killer, difficulty: Difficulty.preset(Preset.easy),
                              source: SeedSource.level(1)),
            GenerationRequest(mode: GameMode.killer, difficulty: Difficulty.preset(Preset.easy),
                              source: SeedSource.infinite(3)),
            GenerationRequest(mode: GameMode.classic, difficulty: custom, source: SeedSource.infinite(6)),
            GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy),
                              source: SeedSource.random(7)),
        ]
        for request in excluded {
            XCTAssertFalse(VisionPlayPolicy.isVisionPlayable(request))
            app.path = [Route.game(GameLaunch.generate(request))]
            XCTAssertNil(store.attach(app: app))
            XCTAssertTrue(app.path.isEmpty)
        }
        XCTAssertTrue(VisionPlayPolicy.isVisionPlayable(classicStream))
        let excludedSlots: [String] = [
            AppModel.infiniteSlot(mode: GameMode.classic, difficulty: custom),
            AppModel.infiniteSlot(mode: GameMode.killer, difficulty: Difficulty.preset(Preset.easy)),
        ]
        for slot in excludedSlots {
            XCTAssertNil(VisionPlayPolicy.infinitePreset(ofSlot: slot))
            app.path = [Route.game(GameLaunch.resume(slot))]
            XCTAssertNil(store.attach(app: app))
            XCTAssertTrue(app.path.isEmpty)
        }
        XCTAssertEqual(store.sessionCount, 0)
        XCTAssertEqual(VisionSlotFixtures.snapshot(directory), before, "nothing was read into a write")
        XCTAssertTrue(app.history.log.records.isEmpty)
        XCTAssertFalse(app.slotKeys.contains(SaveSlot.main), "nothing was started in the level slot")

        // Outside a UI-test launch the infinite fixture name shows the classic fixture.
        let plainApp: AppModel = AppModel(config: UITestConfig(),
                                          files: FileStore(directory: VisionTestSupport.temporaryDirectory()))
        plainApp.path = [Route.game(GameLaunch.fixture("infinite-almost"))]
        let plainSession: VisionGameSession = try XCTUnwrap(VisionSessionStore().attach(app: plainApp))
        XCTAssertEqual(plainSession.game?.isInfinite, false)
        // The killer fixture shows the classic fixture in a UI-test launch too.
        let (killerApp, killerStore) = VisionTestSupport.fixtureApp("killer-progress")
        let killerSession: VisionGameSession = try XCTUnwrap(killerStore.attach(app: killerApp))
        XCTAssertEqual(killerSession.game?.isKiller, false)
        // In a UI-test launch the infinite fixture is itself: classic 简单 #13, not recorded.
        let (fixtureApp, fixtureStore) = VisionTestSupport.fixtureApp("infinite-almost")
        let session: VisionGameSession = try XCTUnwrap(fixtureStore.attach(app: fixtureApp))
        XCTAssertEqual(session.game?.request, VisionSlotNames.presetRequest(Preset.easy, index: 13))
        XCTAssertEqual(session.game?.persists, false)
        XCTAssertNil(session.lease)
    }

    // MARK: - Board ownership

    /// Close, then 「继续」: the new board shows an equal launch (`resume("main")`). A late close signal from the
    /// old window must not end the new window's game.
    @MainActor
    func testOnlyTheOwningBoardClosesTheGame() throws {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.seedSave = true
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch(config)
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]

        XCTAssertFalse(store.ownsBoard(nil))
        XCTAssertFalse(store.boardClosed(app: app, owner: nil))
        VisionPlayPolicy.play(app)
        let first: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let old: UUID = store.claimBoard()
        XCTAssertTrue(store.ownsBoard(old))
        XCTAssertTrue(store.boardClosed(app: app, owner: old))
        XCTAssertNil(store.boardOwner)
        XCTAssertTrue(first.isEnded)
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertFalse(store.boardClosed(app: app, owner: old), "a second signal from the same window")

        VisionPlayPolicy.play(app)
        XCTAssertEqual(app.path, resume)
        // The old window's signal arrives before the new window took the board: nothing happens.
        XCTAssertFalse(store.boardClosed(app: app, owner: old))
        XCTAssertEqual(app.path, resume)
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertEqual(second.launch, first.launch)
        let fresh: UUID = store.claimBoard()
        second.setSceneActive(true)
        XCTAssertTrue(second.isCheckpointing)

        // And after: the path, the session and its clock are untouched.
        XCTAssertFalse(store.boardClosed(app: app, owner: old))
        XCTAssertFalse(store.boardClosed(app: app, owner: UUID()))
        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(store.current === second)
        XCTAssertTrue(second.isCheckpointing, "the game was not paused")
        XCTAssertTrue(store.ownsBoard(fresh))

        // A window that never closed is replaced by a newer one: only the newer one closes the game.
        let newer: UUID = store.claimBoard()
        XCTAssertFalse(store.boardClosed(app: app, owner: fresh))
        XCTAssertEqual(app.path, resume)
        XCTAssertTrue(store.boardClosed(app: app, owner: newer))
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertTrue(second.isEnded)
        XCTAssertFalse(second.isCheckpointing)
    }

    // MARK: - Close, then 「继续」 at once

    /// A store with the seeded classic level open on the board: the hub's button, the board's `sync` (attach, then
    /// take the board), in the calls the views make.
    @MainActor
    private func openSeededBoard(closingSeconds: Double) throws -> (AppModel, VisionSessionStore, VisionGameSession,
                                                                     UUID) {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.seedSave = true  // main slot: classic 简单 level 12, 312 s
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch(config)
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(closingSeconds: closingSeconds, storage: launch.storage)
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let token: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        session.setSceneActive(true)
        return (app, store, session, token)
    }

    /// 「返回」, then 「继续」 before the board window is gone (the fallback flow shows the hub first). The hub is
    /// refused until the old presentation reports gone; the game resumed after that is untouched by a late second
    /// report of the old presentation.
    @MainActor
    func testContinueWaitsUntilTheClosedBoardIsGone() throws {
        let (app, store, first, old) = try openSeededBoard(closingSeconds: 60)
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        let nothing: VisionBoardClose = VisionBoardClose()

        let back: VisionBoardClose = store.closeBoard(app: app, presentation: old, dismiss: true)
        XCTAssertEqual(back, VisionBoardClose(closedGame: true, handsBack: true, dismisses: true))
        XCTAssertTrue(first.isEnded)
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertEqual(store.closingBoard, old)
        XCTAssertFalse(store.canOpenBoard)

        // The tap that used to bring the dismissed window forward: nothing happens.
        XCTAssertNil(store.playFromHub(app))
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertNil(store.claimBoard(after: old), "the window on its way out takes no game")
        XCTAssertNil(store.claimBoard(after: nil))
        XCTAssertNil(store.boardOwner)
        // Another presentation's report does not end this dismissal.
        XCTAssertEqual(store.closeBoard(app: app, presentation: UUID(), dismiss: false), nothing)
        XCTAssertFalse(store.canOpenBoard)

        // The old presentation is gone: the close has completed.
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), nothing)
        XCTAssertNil(store.closingBoard)
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertTrue(store.dismissedBoards.isEmpty)
        XCTAssertEqual(store.queuedPlays, 1, "the tap made while the board was closing is released, once")

        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        XCTAssertEqual(app.path, resume)
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertFalse(second === first)
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        XCTAssertNotEqual(fresh, old)
        second.setSceneActive(true)

        // A late second report of the old presentation: it names the old token and changes nothing.
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), nothing)
        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(store.current === second)
        XCTAssertTrue(second.isCheckpointing, "the game was not paused")
        XCTAssertTrue(store.ownsBoard(fresh))
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertTrue(app.history.log.records.isEmpty)

        // The new presentation going away closes its own game; nothing is left pending.
        let gone: VisionBoardClose = store.closeBoard(app: app, presentation: fresh, dismiss: false)
        XCTAssertEqual(gone, VisionBoardClose(closedGame: true, handsBack: true, dismisses: false))
        XCTAssertTrue(second.isEnded)
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertTrue(store.canOpenBoard)
    }

    /// The review's interleaving, with the hub's gate bypassed: the path gets the resumed route while the board
    /// window is still going away. The window takes no token, so its pending disappearance (which names the old
    /// token in any case) leaves the path and the game alone.
    @MainActor
    func testPendingDisappearanceNeverClosesTheResumedGame() throws {
        let (app, store, _, old) = try openSeededBoard(closingSeconds: 60)
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: true).dismisses)

        XCTAssertEqual(VisionPlayPolicy.play(app), VisionPlayAction.resume)
        XCTAssertEqual(app.path, resume)
        XCTAssertNil(store.claimBoard(after: old))
        XCTAssertNil(store.boardOwner)

        // The route is left alone, and the old presentation's last act is to leave a board request for the hub.
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false),
                       VisionBoardClose(asksHubForBoard: true))
        XCTAssertEqual(app.path, resume, "the resumed route is still on the path")
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertTrue(store.boardIsRequested)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.keepOpen)
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        XCTAssertNotNil(second.game)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(store.ownsBoard(fresh))
        XCTAssertTrue(app.history.log.records.isEmpty)
    }

    /// A window that never reports gone does not leave the hub's button dead: the gate opens by itself after
    /// `closingSeconds` (the real delayed task), and the queued 「继续」 is released. The old window, if it is still
    /// there, takes no game; a window that was never dismissed does.
    @MainActor
    func testClosingEndsByItselfWhenTheWindowNeverReports() async throws {
        let (app, store, _, old) = try openSeededBoard(closingSeconds: 0.1)
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: true).dismisses)
        XCTAssertFalse(store.canOpenBoard)
        XCTAssertNil(store.playFromHub(app))
        XCTAssertEqual(store.queuedPlays, 0)

        var waits: Int = 0
        while !store.canOpenBoard && waits < 100 {
            try await Task.sleep(for: .milliseconds(100))
            waits += 1
        }
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertNil(store.closingBoard)
        XCTAssertEqual(store.queuedPlays, 1)
        XCTAssertEqual(store.dismissedBoards, Set<UUID>([old]), "time does not confirm that the window is gone")

        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        // The same window, still there, does not take the board.
        XCTAssertFalse(store.canAttachBoard(presentation: old))
        XCTAssertNil(store.claimBoard(after: old))
        // The window is in fact gone and never said so: the board opens as a new presentation.
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        second.setSceneActive(true)
        XCTAssertTrue(store.dismissedBoards.isEmpty)
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(second.isCheckpointing)
        XCTAssertTrue(store.ownsBoard(fresh))
        XCTAssertEqual(store.queuedPlays, 1)
        store.boardClosed(app: app)
    }

    // MARK: - The timeout fires before the old window is gone

    /// 「返回」, the 1 s timeout (fired directly), with the old window still there.
    @MainActor
    private func closeAndTimeOut() throws -> (AppModel, VisionSessionStore, UUID) {
        let (app, store, first, old) = try openSeededBoard(closingSeconds: 60)
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: true).dismisses)
        XCTAssertTrue(first.isEnded)
        XCTAssertEqual(store.sessionCount, 0)
        store.boardDismissalTimedOut(presentation: old)
        XCTAssertTrue(store.canOpenBoard, "the hub's button works again")
        XCTAssertNil(store.closingBoard)
        XCTAssertEqual(store.dismissedBoards, Set<UUID>([old]))
        XCTAssertEqual(store.queuedPlays, 0, "no tap was queued")
        return (app, store, old)
    }

    /// The review's sequence: the timeout fires while the old window is still there, then 「继续」 brings that
    /// window forward, then its pending dismissal completes. The old window never takes a token and never starts
    /// the session, so it has no disappearance report that could close the resumed game: its only report names
    /// the old token, leaves the route alone and leaves a board request for the hub; the presentation the hub then
    /// opens owns the game.
    @MainActor
    func testContinueAfterTheTimeoutSurvivesTheOldWindowsLateDisappearance() throws {
        let (app, store, old) = try closeAndTimeOut()
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]

        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        XCTAssertEqual(app.path, resume)
        // The old window sees the route change (`VisionBoardScene.sync`): it may not attach, at any time.
        XCTAssertFalse(store.canAttachBoard(presentation: old))
        XCTAssertNil(store.claimBoard(after: old))
        XCTAssertNil(store.claimBoard(after: old))
        XCTAssertNil(store.boardOwner)
        XCTAssertEqual(store.sessionCount, 0, "no session was started in the window on its way out")
        XCTAssertNil(store.current)

        // The pending dismissal completes.
        let late: VisionBoardClose = store.closeBoard(app: app, presentation: old, dismiss: false)
        XCTAssertEqual(late, VisionBoardClose(closedGame: false, handsBack: false, dismisses: false,
                                              asksHubForBoard: true))
        XCTAssertEqual(app.path, resume, "the resumed game stays open")
        XCTAssertTrue(store.dismissedBoards.isEmpty)
        XCTAssertTrue(store.canOpenBoard)
        // The hub opens the board for the waiting route (in place of itself); the request is handed out once.
        XCTAssertTrue(store.takeBoardRequest(app: app))
        XCTAssertFalse(store.takeBoardRequest(app: app))

        // The new presentation (a window with new state) shows the game.
        XCTAssertTrue(store.canAttachBoard(presentation: nil))
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        XCTAssertNotEqual(fresh, old)
        second.setSceneActive(true)
        XCTAssertNotNil(second.game)

        // Another late report of the old presentation changes nothing.
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(store.current === second)
        XCTAssertTrue(second.isCheckpointing, "the game was not paused")
        XCTAssertTrue(store.ownsBoard(fresh))
        XCTAssertTrue(app.history.log.records.isEmpty)
        XCTAssertEqual(store.queuedPlays, 0)
        store.boardClosed(app: app)
    }

    /// The same sequence when the board window keeps its state across presentations: the new presentation still
    /// holds the old token. It may attach once the old presentation reported gone, and gets a token the old
    /// presentation never had.
    @MainActor
    func testWindowThatKeptItsStateAttachesOnlyAfterItsDismissalIsConfirmed() throws {
        let (app, store, old) = try closeAndTimeOut()
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        XCTAssertNil(store.claimBoard(after: old))

        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: false).asksHubForBoard)
        XCTAssertTrue(store.canAttachBoard(presentation: old))
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: old))
        XCTAssertNotEqual(fresh, old)
        second.setSceneActive(true)

        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(second.isCheckpointing)
        XCTAssertTrue(store.ownsBoard(fresh))
        store.boardClosed(app: app)
    }

    /// The old presentation never reports gone, and the window comes back holding the old token: its root
    /// appearing again is the confirmation (`boardAppeared`). An appearance with any other token confirms nothing.
    @MainActor
    func testReappearingWindowConfirmsItsOwnDismissal() throws {
        let (app, store, old) = try closeAndTimeOut()
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)

        store.boardAppeared(presentation: nil)
        store.boardAppeared(presentation: UUID())
        XCTAssertFalse(store.canAttachBoard(presentation: old))
        XCTAssertNil(store.claimBoard(after: old))

        store.boardAppeared(presentation: old)
        XCTAssertTrue(store.dismissedBoards.isEmpty)
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: old))
        second.setSceneActive(true)
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(store.ownsBoard(fresh))
        store.boardClosed(app: app)
    }

    /// A 「继续」 tapped while the gate is closed is released exactly once, by the timeout or by the old window's
    /// report, whichever comes first; the other one releases nothing more.
    @MainActor
    func testQueuedContinueIsReleasedOnce() throws {
        // Timeout first.
        let (app, store, _, old) = try openSeededBoard(closingSeconds: 60)
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: true).dismisses)
        XCTAssertNil(store.playFromHub(app))
        XCTAssertNil(store.playFromHub(app), "a second tap is the same queued tap")
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertEqual(store.queuedPlays, 0)
        store.boardDismissalTimedOut(presentation: UUID())
        XCTAssertFalse(store.canOpenBoard, "another presentation's timeout opens nothing")
        store.boardDismissalTimedOut(presentation: old)
        XCTAssertEqual(store.queuedPlays, 1)
        // The hub runs the released tap; the old window is still there and then goes.
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        XCTAssertNil(store.claimBoard(after: old))
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: false).asksHubForBoard)
        XCTAssertEqual(store.queuedPlays, 1)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.resume(SaveSlot.main))])
        store.boardClosed(app: app)

        // Report first.
        let (app2, store2, _, old2) = try openSeededBoard(closingSeconds: 60)
        XCTAssertTrue(store2.closeBoard(app: app2, presentation: old2, dismiss: true).dismisses)
        XCTAssertNil(store2.playFromHub(app2))
        XCTAssertEqual(store2.closeBoard(app: app2, presentation: old2, dismiss: false), VisionBoardClose())
        XCTAssertEqual(store2.queuedPlays, 1)
        store2.boardDismissalTimedOut(presentation: old2)
        XCTAssertEqual(store2.queuedPlays, 1)
        XCTAssertTrue(app2.path.isEmpty, "the store only releases the tap; the hub plays it")

        // No tap, no release.
        let (app3, store3, _, old3) = try openSeededBoard(closingSeconds: 60)
        XCTAssertTrue(store3.closeBoard(app: app3, presentation: old3, dismiss: true).dismisses)
        XCTAssertEqual(store3.closeBoard(app: app3, presentation: old3, dismiss: false), VisionBoardClose())
        XCTAssertEqual(store3.queuedPlays, 0)
    }

    /// 「返回」 on the dismissed window that is still there after the timeout, with a resumed route it could not
    /// show: the route goes with it (the save is untouched, nothing is recorded), so its disappearance does not
    /// reopen the board over the hub.
    @MainActor
    func testBackOnTheDismissedWindowTakesTheUnshownRouteWithIt() throws {
        let (app, store, old) = try closeAndTimeOut()
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)

        let back: VisionBoardClose = store.closeBoard(app: app, presentation: old, dismiss: true)
        XCTAssertEqual(back, VisionBoardClose(closedGame: false, handsBack: true, dismisses: true))
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertTrue(app.history.log.records.isEmpty)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume, "the save is still there")
        store.boardClosed(app: app)
    }

    // MARK: - The board request left for the hub (KT decision D4: the board replaces the hub)

    /// 「继续」 after the timeout reached the window on its way out, and that window then goes. In the push flow
    /// its going brings the hub back, so nothing but the hub may open the board: the late disappearance only
    /// leaves one board request in the store. The resumed game stays open, the hub takes the request exactly once,
    /// and nothing asks for a board a second time.
    @MainActor
    func testLateDisappearanceLeavesOneBoardRequestForTheHub() throws {
        let (app, store, old) = try closeAndTimeOut()
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertFalse(store.boardIsRequested)
        XCTAssertFalse(store.takeBoardRequest(app: app), "nothing to take before the late disappearance")

        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        XCTAssertNil(store.claimBoard(after: old))
        XCTAssertFalse(store.boardIsRequested, "the old window is still there: no request yet")

        // The pending dismissal completes. The old token asks the hub, and opens no board by itself.
        let late: VisionBoardClose = store.closeBoard(app: app, presentation: old, dismiss: false)
        XCTAssertEqual(late, VisionBoardClose(asksHubForBoard: true))
        XCTAssertFalse(late.handsBack)
        XCTAssertFalse(late.dismisses)
        XCTAssertTrue(store.boardIsRequested)
        XCTAssertEqual(app.path, resume, "the resumed game stays open")
        XCTAssertNil(store.boardOwner)
        XCTAssertEqual(store.sessionCount, 0)
        XCTAssertTrue(store.canAttachBoard(presentation: nil), "a new presentation may show the game")
        XCTAssertEqual(store.queuedPlays, 0, "the request is not a queued tap")

        // A second report of the same presentation asks for nothing more.
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertTrue(store.boardIsRequested)

        // The hub consumes the request: exactly once.
        XCTAssertTrue(store.takeBoardRequest(app: app))
        XCTAssertFalse(store.boardIsRequested)
        XCTAssertFalse(store.takeBoardRequest(app: app))
        XCTAssertEqual(app.path, resume)

        // The board the hub opened is a new presentation; it shows the resumed game.
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        second.setSceneActive(true)
        XCTAssertNotNil(second.game)
        XCTAssertEqual(second.applyCount, 1)

        // Nothing asks for a board again: not another late report, not the timeout of the old token.
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        store.boardDismissalTimedOut(presentation: old)
        XCTAssertFalse(store.boardIsRequested)
        XCTAssertFalse(store.takeBoardRequest(app: app))
        XCTAssertEqual(store.queuedPlays, 0)
        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(second.isCheckpointing, "the game was not paused")
        XCTAssertTrue(store.ownsBoard(fresh))
        XCTAssertTrue(app.history.log.records.isEmpty)
        store.boardClosed(app: app)
    }

    /// A pending board request is dropped as soon as the board is opened, taken or closed some other way, so the
    /// hub never opens a second board for it.
    @MainActor
    func testBoardRequestIsDroppedWhenItNoLongerApplies() throws {
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]

        // 「继续」 tapped on the hub before it took the request: that tap opens the board.
        let (app, store, old) = try closeAndTimeOut()
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: false).asksHubForBoard)
        XCTAssertTrue(store.boardIsRequested)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.keepOpen)
        XCTAssertFalse(store.boardIsRequested)
        XCTAssertFalse(store.takeBoardRequest(app: app))
        XCTAssertEqual(app.path, resume)
        store.boardClosed(app: app)

        // A window takes the board before the hub took the request (a window that kept its state shows the game).
        let (app2, store2, old2) = try closeAndTimeOut()
        XCTAssertEqual(store2.playFromHub(app2), VisionPlayAction.resume)
        XCTAssertTrue(store2.closeBoard(app: app2, presentation: old2, dismiss: false).asksHubForBoard)
        let shown: VisionGameSession = try XCTUnwrap(store2.attach(app: app2))
        XCTAssertNotNil(store2.claimBoard(after: old2))
        XCTAssertFalse(store2.boardIsRequested)
        XCTAssertFalse(store2.takeBoardRequest(app: app2))
        XCTAssertFalse(shown.isEnded)
        XCTAssertEqual(app2.path, resume)
        store2.boardClosed(app: app2)

        // The route is closed before the hub took the request.
        let (app3, store3, old3) = try closeAndTimeOut()
        XCTAssertEqual(store3.playFromHub(app3), VisionPlayAction.resume)
        XCTAssertTrue(store3.closeBoard(app: app3, presentation: old3, dismiss: false).asksHubForBoard)
        store3.boardClosed(app: app3)
        XCTAssertTrue(app3.path.isEmpty)
        XCTAssertFalse(store3.boardIsRequested)
        XCTAssertFalse(store3.takeBoardRequest(app: app3))

        // A window owns the board when the hub asks (a request set while another window had the game cannot
        // happen through `closeBoard`; the take refuses it all the same).
        let (app4, store4, old4) = try closeAndTimeOut()
        XCTAssertEqual(store4.playFromHub(app4), VisionPlayAction.resume)
        XCTAssertNotNil(store4.attach(app: app4))
        let owner: UUID = try XCTUnwrap(store4.claimBoard(after: nil))
        XCTAssertEqual(store4.closeBoard(app: app4, presentation: old4, dismiss: false), VisionBoardClose())
        XCTAssertFalse(store4.boardIsRequested, "the game has its window: the late report asks for nothing")
        XCTAssertTrue(store4.ownsBoard(owner))
        store4.boardClosed(app: app4)
    }

    /// A tap still queued when the late disappearance finds the route already on the path (the hub's gate
    /// bypassed) is not released on top of the board request: one request, no second one through `queuedPlays`.
    @MainActor
    func testQueuedTapAndLateDisappearanceAskForOneBoard() throws {
        let (app, store, _, old) = try openSeededBoard(closingSeconds: 60)
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: true).dismisses)
        XCTAssertNil(store.playFromHub(app), "queued: the gate is closed")
        XCTAssertEqual(VisionPlayPolicy.play(app), VisionPlayAction.resume)

        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false),
                       VisionBoardClose(asksHubForBoard: true))
        XCTAssertEqual(store.queuedPlays, 0)
        XCTAssertTrue(store.boardIsRequested)
        XCTAssertTrue(store.takeBoardRequest(app: app))
        XCTAssertFalse(store.takeBoardRequest(app: app))
        store.boardDismissalTimedOut(presentation: old)
        XCTAssertEqual(store.queuedPlays, 0)
        XCTAssertEqual(app.path, resume)
        store.boardClosed(app: app)
    }

    // MARK: - A board backgrounded with no disappearance report (fallback flow)

    /// The seeded classic level open on the board of a store in the given flow, attached and taken as
    /// `VisionBoardScene.sync` does, not yet active.
    @MainActor
    private func openSeededBoard(fallback: Bool, files: FileStore) throws -> (AppModel, VisionSessionStore,
                                                                              VisionGameSession, UUID) {
        var config: UITestConfig = UITestConfig()
        config.seedSave = true  // main slot: classic 简单 level 12, 312 s
        let launch: VisionLaunch = VisionStorage.makeLaunch(config: config, files: files)
        let app: AppModel = launch.app
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.opensBoardWithOpenWindow = fallback
        let store: VisionSessionStore = VisionSessionStore(options: options, storage: launch.storage)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let token: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        return (app, store, session, token)
    }

    /// The system closes the board while it is the app's only window: the scene goes to the background and no
    /// disappearance is reported. The hub the next launch presents retires that presentation through the owner's
    /// close path, once; the game is saved, not abandoned, and 「继续」 resumes it, whether the system brings the
    /// old window back or opens a new one.
    @MainActor
    func testHubRetiresABoardBackgroundedWithNoDisappearanceReport() throws {
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        for revivesOldWindow in [false, true] {
            let files: FileStore = FileStore(directory: VisionTestSupport.temporaryDirectory())
            let (app, store, session, token) = try openSeededBoard(fallback: true, files: files)
            session.setSceneActive(true)
            store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.active)
            XCTAssertNil(store.backgroundedBoard)
            XCTAssertFalse(store.retireBackgroundedBoard(app: app), "an active board is not retired")

            // The window is closed by the system: what the board's scene-phase handler does.
            store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.inactive)
            XCTAssertNil(store.backgroundedBoard)
            session.setSceneActive(false)
            store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.background)
            XCTAssertEqual(store.backgroundedBoard, token)
            XCTAssertEqual(app.path, resume, "no disappearance report: the route is still there")
            XCTAssertFalse(session.isEnded)

            // The hub appears.
            XCTAssertTrue(store.retireBackgroundedBoard(app: app))
            XCTAssertTrue(app.path.isEmpty)
            XCTAssertTrue(session.isEnded)
            XCTAssertFalse(session.isCheckpointing)
            XCTAssertNil(store.boardOwner)
            XCTAssertNil(store.backgroundedBoard)
            XCTAssertNil(store.current)
            XCTAssertEqual(store.sessionCount, 0)
            XCTAssertTrue(store.canOpenBoard, "nothing was dismissed: the gate stays open")
            XCTAssertTrue(store.dismissedBoards.isEmpty)
            XCTAssertFalse(store.boardIsRequested)
            XCTAssertNotNil(app.loadSave(SaveSlot.main), "the game is saved")
            XCTAssertTrue(app.history.log.records.isEmpty, "no abandoned record")

            // Exactly once: the hub's second signal (appearance, then the phase change) changes and writes nothing.
            let writes: Int = files.writeCounts[SaveSlot.mainFileName] ?? 0
            let bytes: Data = try XCTUnwrap(files.read(SaveSlot.mainFileName))
            XCTAssertFalse(store.retireBackgroundedBoard(app: app))
            XCTAssertTrue(app.path.isEmpty)
            XCTAssertEqual(files.writeCounts[SaveSlot.mainFileName] ?? 0, writes)
            XCTAssertEqual(files.read(SaveSlot.mainFileName), bytes)

            // The backgrounded window's view, if it is still alive, sees the route go and asks to be dismissed
            // (`VisionBoardScene.sync`): no hand-back (no second hub), no dismissal, the gate stays open.
            XCTAssertEqual(store.retiredBoard, token)
            XCTAssertEqual(store.closeBoard(app: app, presentation: token, dismiss: true), VisionBoardClose())
            XCTAssertTrue(store.canOpenBoard)
            XCTAssertTrue(store.dismissedBoards.isEmpty)
            XCTAssertEqual(store.queuedPlays, 0)

            // 「继续」 resumes the same game at once, in the old window brought back or in a new one.
            XCTAssertEqual(VisionPlayPolicy.action(for: app), VisionPlayAction.resume)
            XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
            XCTAssertEqual(app.path, resume)
            XCTAssertTrue(store.canAttachBoard(presentation: token))
            let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
            let held: UUID? = revivesOldWindow ? token : nil
            let fresh: UUID = try XCTUnwrap(store.claimBoard(after: held))
            second.setSceneActive(true)
            store.boardPhaseChanged(presentation: fresh, phase: VisionBoardPhase.active)
            XCTAssertNil(store.retiredBoard)
            XCTAssertFalse(second === session)
            XCTAssertEqual(second.applyCount, 1)
            XCTAssertEqual(second.game?.request, session.game?.request)
            XCTAssertEqual(second.game?.state.cells, session.game?.state.cells)

            // The old presentation's late report, and another hub signal, leave the resumed game alone.
            XCTAssertEqual(store.closeBoard(app: app, presentation: token, dismiss: false), VisionBoardClose())
            store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.background)
            XCTAssertFalse(store.retireBackgroundedBoard(app: app))
            XCTAssertEqual(app.path, resume)
            XCTAssertFalse(second.isEnded)
            XCTAssertTrue(second.isCheckpointing)
            XCTAssertTrue(store.ownsBoard(fresh))
            XCTAssertTrue(app.history.log.records.isEmpty)
            store.boardClosed(app: app)
        }
    }

    /// A hub that appears while the board it asked for is still opening does not retire it; nor is a board
    /// retired that came back to the foreground, or any board of the push flow.
    @MainActor
    func testHubNeverRetiresABoardThatIsOpeningOrActive() throws {
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        let files: FileStore = FileStore(directory: VisionTestSupport.temporaryDirectory())

        // 「继续」 was tapped; the board window has not taken the board yet.
        var config: UITestConfig = UITestConfig()
        config.seedSave = true
        let launch: VisionLaunch = VisionStorage.makeLaunch(config: config, files: files)
        let app: AppModel = launch.app
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.opensBoardWithOpenWindow = true
        let store: VisionSessionStore = VisionSessionStore(options: options, storage: launch.storage)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        store.boardPhaseChanged(presentation: nil, phase: VisionBoardPhase.background)
        XCTAssertFalse(store.retireBackgroundedBoard(app: app))
        XCTAssertEqual(app.path, resume)

        // It took the board and was never active: its first phases are not a close.
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let token: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        XCTAssertFalse(store.retireBackgroundedBoard(app: app))
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.background)
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.inactive)
        XCTAssertNil(store.backgroundedBoard)
        XCTAssertFalse(store.retireBackgroundedBoard(app: app))

        // Active, then only inactive.
        session.setSceneActive(true)
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.active)
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.inactive)
        XCTAssertFalse(store.retireBackgroundedBoard(app: app))

        // Background and back: the marker is gone. Another window's phase is never the owner's.
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.background)
        XCTAssertEqual(store.backgroundedBoard, token)
        store.boardPhaseChanged(presentation: UUID(), phase: VisionBoardPhase.active)
        XCTAssertEqual(store.backgroundedBoard, token)
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.active)
        XCTAssertNil(store.backgroundedBoard)
        XCTAssertFalse(store.retireBackgroundedBoard(app: app))

        // A newer presentation takes the board from a backgrounded one: it starts unmarked.
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.background)
        let newer: UUID = store.claimBoard()
        XCTAssertNil(store.backgroundedBoard)
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.background)
        XCTAssertFalse(store.retireBackgroundedBoard(app: app))
        XCTAssertTrue(store.ownsBoard(newer))

        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(session.isEnded)
        XCTAssertTrue(session.isCheckpointing, "the game was never paused")
        XCTAssertTrue(app.history.log.records.isEmpty)
        store.boardClosed(app: app)

        // Push flow: the hub stays behind the board, so even a backgrounded owner is left alone.
        let (app2, store2, session2, token2) = try openSeededBoard(
            fallback: false, files: FileStore(directory: VisionTestSupport.temporaryDirectory()))
        session2.setSceneActive(true)
        store2.boardPhaseChanged(presentation: token2, phase: VisionBoardPhase.active)
        session2.setSceneActive(false)
        store2.boardPhaseChanged(presentation: token2, phase: VisionBoardPhase.background)
        XCTAssertFalse(store2.retireBackgroundedBoard(app: app2))
        XCTAssertEqual(app2.path, resume)
        XCTAssertFalse(session2.isEnded)
        XCTAssertTrue(store2.ownsBoard(token2))
        // Its disappearance closes the game and hands back, as before.
        XCTAssertEqual(store2.closeBoard(app: app2, presentation: token2, dismiss: false),
                       VisionBoardClose(closedGame: true, handsBack: true))
        XCTAssertTrue(app2.path.isEmpty)
    }

    /// Fallback flow: the backgrounded board reports gone after all, before any hub retired it. Its game is closed
    /// by that report, and no hub is opened from it (the system presents the hub on the next launch).
    @MainActor
    func testBackgroundedBoardsLateDisappearanceOpensNoSecondHub() throws {
        let files: FileStore = FileStore(directory: VisionTestSupport.temporaryDirectory())
        let (app, store, session, token) = try openSeededBoard(fallback: true, files: files)
        session.setSceneActive(true)
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.active)

        // Control: an owner that is not in the background hands back when it goes.
        let (app2, store2, session2, token2) = try openSeededBoard(
            fallback: true, files: FileStore(directory: VisionTestSupport.temporaryDirectory()))
        session2.setSceneActive(true)
        store2.boardPhaseChanged(presentation: token2, phase: VisionBoardPhase.active)
        XCTAssertEqual(store2.closeBoard(app: app2, presentation: token2, dismiss: false),
                       VisionBoardClose(closedGame: true, handsBack: true))

        session.setSceneActive(false)
        store.boardPhaseChanged(presentation: token, phase: VisionBoardPhase.background)
        XCTAssertEqual(store.closeBoard(app: app, presentation: token, dismiss: false),
                       VisionBoardClose(closedGame: true))
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertTrue(session.isEnded)
        XCTAssertNil(store.backgroundedBoard)
        XCTAssertFalse(store.retireBackgroundedBoard(app: app), "nothing is left to retire")
        // The same window then sees no route: it does not hand back either.
        XCTAssertEqual(store.closeBoard(app: app, presentation: token, dismiss: true), VisionBoardClose())
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertTrue(store.dismissedBoards.isEmpty)
        // Seen again (it appears), it is an ordinary window: with no route it dismisses itself and hands back.
        store.boardAppeared(presentation: token)
        XCTAssertNil(store.retiredBoard)
        XCTAssertEqual(store.closeBoard(app: app, presentation: token, dismiss: true),
                       VisionBoardClose(handsBack: true, dismisses: true))
        // Control: so does a window that was never backgrounded, after its game was closed.
        XCTAssertNil(store2.retiredBoard)
        XCTAssertEqual(store2.closeBoard(app: app2, presentation: token2, dismiss: true),
                       VisionBoardClose(handsBack: true, dismisses: true))
        XCTAssertFalse(store2.canOpenBoard)
        XCTAssertNotNil(app.loadSave(SaveSlot.main))
        XCTAssertTrue(app.history.log.records.isEmpty)
        XCTAssertEqual(VisionPlayPolicy.action(for: app), VisionPlayAction.resume)
    }

    // MARK: - Ended sessions

    /// The ornament actions and the 「重新开始」 confirmation do nothing on an ended session, like the ring input:
    /// the game it still holds is not changed and nothing is written to the level slot.
    @MainActor
    func testEndedSessionIgnoresOrnamentActions() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        var config: UITestConfig = UITestConfig()
        config.seedSave = true  // main slot: classic 简单 level 12, 312 s
        let files: FileStore = FileStore(directory: directory)
        let launch: VisionLaunch = VisionStorage.makeLaunch(config: config, files: files)
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)

        // A real move first, so that undo, erase and restart all have something to change.
        let facts: [VisionCellFacts] = VisionGameSession.facts(of: game.state)
        var target: Int? = nil
        for i in 0..<facts.count where target == nil {
            if facts[i].isEditable && facts[i].value == 0 {
                target = i
            }
        }
        let cell: Int = try XCTUnwrap(target)
        XCTAssertFalse(game.noteMode, "the seeded save is in entry mode, so a digit is placed")
        // Through the session's ring actions, so the move is written under the prepared store's guard (S1a).
        var digit: Int = 1
        while digit <= 9 && game.state.cells[cell].value == 0 {
            if session.ringCell != cell {
                session.tapCell(cell)
            }
            session.tapBead(digit)
            digit += 1
        }
        XCTAssertNotEqual(game.state.cells[cell].value, 0)
        XCTAssertFalse(game.isCompleted)
        XCTAssertTrue(game.canUndo)
        XCTAssertEqual(game.selected, cell)

        // Control: on a live session the actions reach the game.
        session.undo()
        XCTAssertEqual(game.state.cells[cell].value, 0)
        if session.ringCell != cell {
            session.tapCell(cell)
        }
        session.tapBead(digit - 1)
        XCTAssertNotEqual(game.state.cells[cell].value, 0)
        XCTAssertTrue(game.canUndo)

        // The board closes (this pauses and saves): the session is ended and keeps its game.
        store.boardClosed(app: app)
        XCTAssertTrue(session.isEnded)
        XCTAssertTrue(session.game === game)
        let state: GameState = game.state
        let noteMode: Bool = game.noteMode
        let writes: Int = files.writeCounts[SaveSlot.mainFileName] ?? 0
        let bytes: Data = try XCTUnwrap(files.read(SaveSlot.mainFileName))

        session.undo()
        XCTAssertEqual(game.state, state, "undo")
        session.erase()
        XCTAssertEqual(game.state, state, "erase")
        session.hint()
        XCTAssertEqual(game.state, state, "hint")
        session.restart()
        XCTAssertEqual(game.state, state, "restart, as the confirmation dialog calls it")
        session.toggleNotes()
        session.tapCell(cell)
        session.tapBead(1)

        XCTAssertEqual(game.state, state)
        XCTAssertEqual(game.noteMode, noteMode)
        XCTAssertEqual(game.selected, cell)
        XCTAssertNil(session.ringCell)
        XCTAssertFalse(session.isCheckpointing)
        XCTAssertEqual(files.writeCounts[SaveSlot.mainFileName] ?? 0, writes, "nothing was written")
        XCTAssertEqual(files.read(SaveSlot.mainFileName), bytes)
        XCTAssertTrue(app.history.log.records.isEmpty)
    }

    // MARK: - Elapsed-time checkpoint

    /// The player looks at the board and makes no move; the process then ends with no pause and no close signal
    /// (`boardClosed` is never called). The next launch reads the checkpointed time, not the 312 s of the last
    /// save. While the board is not active nothing is written.
    @MainActor
    func testElapsedTimeIsCheckpointedWithoutAClose() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        var config: UITestConfig = UITestConfig()
        config.seedSave = true  // main slot: classic 简单 level 12, 312 s
        let files: FileStore = FileStore(directory: directory)
        let launch: VisionLaunch = VisionStorage.makeLaunch(config: config, files: files)
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(checkpointSeconds: 0.2, storage: launch.storage)
        XCTAssertEqual(VisionPlayPolicy.play(app), VisionPlayAction.resume)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertNotNil(session.game)
        XCTAssertFalse(session.isCheckpointing, "no loop before the board is active")
        XCTAssertFalse(session.checkpoint(), "and no write")
        let seeded: Int = files.writeCounts[SaveSlot.mainFileName] ?? 0

        session.setSceneActive(true)
        XCTAssertTrue(session.isCheckpointing)
        try await Task.sleep(for: .seconds(2.5))
        let active: Int = files.writeCounts[SaveSlot.mainFileName] ?? 0
        XCTAssertGreaterThanOrEqual(active - seeded, 2, "the loop saved without any input")

        // A new process on the same directory, with no close of any kind in between.
        let reopened: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: directory))
        let save: SaveGame = try XCTUnwrap(reopened.loadSave(SaveSlot.main))
        XCTAssertGreaterThanOrEqual(save.elapsedSeconds, 313, "resumes with the checkpointed time")
        XCTAssertTrue(reopened.history.log.records.isEmpty)

        // Paused: one save by the pause itself, then no loop and no further writes.
        session.setSceneActive(false)
        XCTAssertFalse(session.isCheckpointing)
        let paused: Int = files.writeCounts[SaveSlot.mainFileName] ?? 0
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertEqual(files.writeCounts[SaveSlot.mainFileName] ?? 0, paused)

        // Active again, then ended: the loop stops with the session.
        session.setSceneActive(true)
        XCTAssertTrue(session.isCheckpointing)
        store.boardClosed(app: app)
        XCTAssertFalse(session.isCheckpointing)
    }

    /// A generated game arrives after the scene reported active: its checkpoint loop starts when it loads.
    @MainActor
    func testCheckpointStartsWhenAGeneratedGameLoads() async throws {
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch()
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        VisionPlayPolicy.play(app)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        session.setSceneActive(true)
        XCTAssertFalse(session.isCheckpointing, "nothing to save while the game generates")
        _ = await session.loadTask?.value
        XCTAssertNotNil(session.game)
        XCTAssertTrue(session.isCheckpointing)
        store.boardClosed(app: app)
        XCTAssertFalse(session.isCheckpointing)
    }

    // MARK: - The winning bead

    /// The bead that completes the game still publishes its commit, so its animation plays before the completion
    /// card. A hint that completes the game is not a bead: since S6 「提示」 opens 讲解 and 「填入」 completes it.
    @MainActor
    func testWinningBeadPublishesItsCommit() async throws {
        // `classic-almost`: everything correct except r9c1 (index 72, solution 9).
        let (app, store) = VisionTestSupport.fixtureApp("classic-almost")
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertFalse(session.completedByBead)
        session.tapCell(72)
        XCTAssertEqual(session.ringCell, 72)
        session.tapBead(9)
        XCTAssertTrue(game.isCompleted)
        XCTAssertTrue(game.showsCompletion)
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(session.lastCommit, VisionCommit(serial: 1, digit: 9, cell: 72))
        XCTAssertTrue(session.completedByBead)

        let (hintApp, hintStore) = VisionTestSupport.fixtureApp("classic-almost")
        defer { withExtendedLifetime(hintStore) {} }
        _ = hintStore.claimBoard()
        let hinted: VisionGameSession = try XCTUnwrap(hintStore.attach(app: hintApp))
        let hintedGame: GameModel = try XCTUnwrap(hinted.game)
        hinted.hint()
        XCTAssertNotNil(hintedGame.explain, "「提示」 opens 讲解")
        await awaitExplainTask(hinted)
        XCTAssertFalse(hintedGame.isCompleted)
        XCTAssertEqual(hintedGame.explainApplyCell, 72)
        hinted.explainApply()
        XCTAssertEqual(hinted.game?.isCompleted, true)
        XCTAssertNil(hinted.lastCommit)
        XCTAssertFalse(hinted.completedByBead)
    }
}
