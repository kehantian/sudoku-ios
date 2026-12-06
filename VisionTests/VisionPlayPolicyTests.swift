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
        let app: AppModel = AppModel(config: config, files: FileStore(directory: directory))
        let slot: String = try XCTUnwrap(app.newestSlot(mode: GameMode.classic),
                                         "control: the shared model would resume this save")
        XCTAssertNotEqual(slot, SaveSlot.main)
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.fileName(slot))
        let bytes: Data = try Data(contentsOf: slotFile)

        XCTAssertEqual(VisionPlayPolicy.play(app),
                       VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(levelOne))])
        let store: VisionSessionStore = VisionSessionStore()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        _ = await session.loadTask?.value
        XCTAssertEqual(session.game?.request, levelOne)
        store.boardClosed(app: app)
        XCTAssertEqual(VisionPlayPolicy.action(for: app), VisionPlayAction.resume, "the level, not the stream")
        XCTAssertTrue(app.slotKeys.contains(slot))
        XCTAssertEqual(try Data(contentsOf: slotFile), bytes)
        XCTAssertTrue(app.history.log.records.isEmpty)
    }

    /// The board boundary: an infinite request or an infinite slot never becomes a game, whoever put its route on
    /// the path. The route is popped; the save is not read, written or removed.
    @MainActor
    func testBoardRefusesInfiniteLaunches() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        var config: UITestConfig = UITestConfig()
        config.seedInfinite = true
        let app: AppModel = AppModel(config: config, files: FileStore(directory: directory))
        let slot: String = try XCTUnwrap(app.newestSlot(mode: GameMode.classic))
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.fileName(slot))
        let bytes: Data = try Data(contentsOf: slotFile)
        let store: VisionSessionStore = VisionSessionStore()

        app.path = [Route.game(GameLaunch.generate(classicStream))]
        XCTAssertNil(store.attach(app: app))
        XCTAssertTrue(app.path.isEmpty)

        app.path = [Route.game(GameLaunch.resume(slot))]
        XCTAssertNil(store.attach(app: app))
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertEqual(store.sessionCount, 0)
        XCTAssertTrue(app.slotKeys.contains(slot))
        XCTAssertEqual(try Data(contentsOf: slotFile), bytes)
        XCTAssertFalse(app.slotKeys.contains(SaveSlot.main), "nothing was started in the level slot")

        // The infinite fixture name shows the classic fixture.
        let (fixtureApp, fixtureStore) = VisionTestSupport.fixtureApp("infinite-almost")
        let session: VisionGameSession = try XCTUnwrap(fixtureStore.attach(app: fixtureApp))
        XCTAssertEqual(session.game?.isInfinite, false)
    }

    // MARK: - Board ownership

    /// Close, then 「继续」: the new board shows an equal launch (`resume("main")`). A late close signal from the
    /// old window must not end the new window's game.
    @MainActor
    func testOnlyTheOwningBoardClosesTheGame() throws {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.seedSave = true
        let app: AppModel = AppModel(config: config)
        let store: VisionSessionStore = VisionSessionStore()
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
        let app: AppModel = AppModel(config: config)
        let store: VisionSessionStore = VisionSessionStore(closingSeconds: closingSeconds)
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

        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertEqual(app.path, resume, "the resumed route is still on the path")
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.keepOpen)
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        XCTAssertNotNil(second.game)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(store.ownsBoard(fresh))
        XCTAssertTrue(app.history.log.records.isEmpty)
    }

    /// A window that never reports gone does not leave the hub's button dead: the dismissal ends by itself after
    /// `closingSeconds`. 「继续」 then works, and the old token still closes nothing.
    @MainActor
    func testClosingEndsByItselfWhenTheWindowNeverReports() async throws {
        let (app, store, _, old) = try openSeededBoard(closingSeconds: 0.1)
        let resume: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertTrue(store.closeBoard(app: app, presentation: old, dismiss: true).dismisses)
        XCTAssertFalse(store.canOpenBoard)
        XCTAssertNil(store.playFromHub(app))

        var waits: Int = 0
        while !store.canOpenBoard && waits < 100 {
            try await Task.sleep(for: .milliseconds(100))
            waits += 1
        }
        XCTAssertTrue(store.canOpenBoard)
        XCTAssertNil(store.closingBoard)

        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        let second: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        // The same window, still there, takes the board again with a new token.
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: old))
        second.setSceneActive(true)
        XCTAssertEqual(store.closeBoard(app: app, presentation: old, dismiss: false), VisionBoardClose())
        XCTAssertEqual(app.path, resume)
        XCTAssertFalse(second.isEnded)
        XCTAssertTrue(second.isCheckpointing)
        XCTAssertTrue(store.ownsBoard(fresh))
        store.boardClosed(app: app)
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
        let app: AppModel = AppModel(config: config, files: files)
        let store: VisionSessionStore = VisionSessionStore(checkpointSeconds: 0.2)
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
        let app: AppModel = VisionTestSupport.hermeticApp()
        let store: VisionSessionStore = VisionSessionStore()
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
    /// card. A hint that completes the game is not a bead.
    @MainActor
    func testWinningBeadPublishesItsCommit() throws {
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
        let hinted: VisionGameSession = try XCTUnwrap(hintStore.attach(app: hintApp))
        hinted.hint()
        XCTAssertEqual(hinted.game?.isCompleted, true)
        XCTAssertNil(hinted.lastCommit)
        XCTAssertFalse(hinted.completedByBead)
    }
}
