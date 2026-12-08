import XCTest
import SudokuCore
@testable import SudokuVision

private struct InjectedFailure: Error {}

/// Slice S1b (learn-infinite plan v2 §3.1.2, §3.1.5, §3.1.6, §5): the Infinite picker, play and resume of the four
/// classic preset streams, 「下一题」 and 「跳过」 through the guarded handover, the queued-tap rules of the hub, and the
/// owner and session guards. Persistent cases run on real temporary directories through the paired factory, with the
/// production disk admission (S1a) at every entry and write.
final class VisionInfiniteTests: XCTestCase {
    private let easyName: String = VisionSlotNames.presetFileName(Preset.easy)
    private let mediumName: String = VisionSlotNames.presetFileName(Preset.medium)

    private func easy(_ index: Int) -> GenerationRequest {
        return VisionSlotNames.presetRequest(Preset.easy, index: index)
    }

    private func medium(_ index: Int) -> GenerationRequest {
        return VisionSlotNames.presetRequest(Preset.medium, index: index)
    }

    private var picker: [Route] {
        return [Route.infinite(GameMode.classic)]
    }

    /// A hermetic launch (fresh directory, the shared UI-test seeding) and a session store on its guard.
    @MainActor
    private func hermetic(seedInfinite: Bool = false, fixture: String? = nil,
                          record: Bool = false) -> (VisionLaunch, VisionSessionStore) {
        var config: UITestConfig = UITestConfig()
        config.seedInfinite = seedInfinite
        config.fixture = fixture
        config.recordFixtures = record
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch(config)
        return (launch, VisionSessionStore(closingSeconds: 60, storage: launch.storage))
    }

    /// Awaits the session's generation with the plan's 10 s cap (§7.1).
    @MainActor
    private func awaitLoad(_ session: VisionGameSession) async {
        guard let task = session.loadTask else { return }
        let done: XCTestExpectation = XCTestExpectation(description: "generation")
        Task { @MainActor in
            await task.value
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 10)
    }

    @MainActor
    private func liveSave(_ name: String, _ launch: VisionLaunch) -> SaveGame? {
        guard let data = VisionSlotFixtures.read(name, in: launch.storage.directory) else { return nil }
        return SaveCodec.decode(data)
    }

    // MARK: - Policy, navigation and launch options

    @MainActor
    func testPolicyAndPresetKeys() {
        for preset in Preset.allCases {
            let request: GenerationRequest = VisionSlotNames.presetRequest(preset, index: 3)
            XCTAssertTrue(VisionPlayPolicy.isVisionPlayable(request))
            XCTAssertFalse(VisionPlayPolicy.isClassicLevel(request), "the hub button keeps its level policy (D-I3)")
            XCTAssertEqual(VisionPlayPolicy.infinitePreset(of: request), preset)
            let slot: String = AppModel.infiniteSlot(mode: GameMode.classic, difficulty: Difficulty.preset(preset))
            XCTAssertEqual(VisionPlayPolicy.visionInfiniteSlot(preset), slot)
            XCTAssertEqual(VisionPlayPolicy.infinitePreset(ofSlot: slot), preset)
            XCTAssertEqual(SaveSlot.fileName(slot), VisionSlotNames.presetFileName(preset))
        }
        XCTAssertEqual(VisionPlayPolicy.visionInfiniteSlots.count, 4)
        XCTAssertEqual(Set(VisionPlayPolicy.visionInfiniteSlots).count, 4)
        XCTAssertNil(VisionPlayPolicy.infinitePreset(ofSlot: SaveSlot.main))
        let level: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: 1)
        XCTAssertTrue(VisionPlayPolicy.isVisionPlayable(level))
        XCTAssertNil(VisionPlayPolicy.infinitePreset(of: level))
        let killer: GenerationRequest = GenerationRequest(mode: GameMode.killer, difficulty: Difficulty.preset(Preset.easy),
                                                          source: SeedSource.infinite(2))
        XCTAssertNil(VisionPlayPolicy.infinitePreset(of: killer))
        let custom: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                          difficulty: Difficulty.customClassic(ClassicCustom()),
                                                          source: SeedSource.infinite(2))
        XCTAssertNil(VisionPlayPolicy.infinitePreset(of: custom))
        XCTAssertFalse(VisionPlayPolicy.isVisionPlayable(custom))
    }

    /// The hub's navigation binding replaces only the hub pages: a game route stays on top, in order.
    @MainActor
    func testHubBindingPreservesTheGameRoute() {
        let game: Route = Route.game(GameLaunch.generate(easy(2)))
        XCTAssertEqual(VisionNavigation.path(picker + [game], withHubPath: []), [game])
        XCTAssertEqual(VisionNavigation.path([game], withHubPath: picker), picker + [game])
        XCTAssertEqual(VisionNavigation.path(picker, withHubPath: []), [])
        XCTAssertEqual(VisionNavigation.path([], withHubPath: picker + [game]), picker, "a game route is never pushed")

        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        XCTAssertTrue(store.openInfinitePicker(app: app))
        app.path.append(game)
        let revision: Int = store.hubRevision
        store.setHubPath([], app: app)
        XCTAssertEqual(app.path, [game], "the back gesture drops the picker, never the game")
        XCTAssertEqual(store.hubRevision, revision + 1)
        store.setHubPath([], app: app)
        XCTAssertEqual(store.hubRevision, revision + 1, "an equal value changes nothing")
    }

    /// A bare `-vision-window open` (no `-uitest*` argument) is ignored; in a UI-test launch it and the other
    /// `-vision-*` hooks apply.
    @MainActor
    func testBareVisionWindowOpenIsIgnored() {
        let bare: VisionLaunchOptions = VisionLaunchOptions.launch(arguments: ["app", "-vision-window", "open"])
        XCTAssertEqual(bare, VisionLaunchOptions())
        XCTAssertFalse(bare.opensBoardWithOpenWindow)
        let real: VisionLaunchOptions = VisionLaunchOptions.launch(arguments: ["app", "-vision-hub", "infinite",
                                                                               "-vision-complete", "1",
                                                                               "-vision-ring", "40"])
        XCTAssertEqual(real, VisionLaunchOptions())
        let shot: VisionLaunchOptions = VisionLaunchOptions.launch(arguments: [
            "app", "-uitest-fixture", "classic-progress", "-vision-window", "open", "-vision-hub", "infinite"])
        XCTAssertTrue(shot.opensBoardWithOpenWindow, "the existing fallback capture still qualifies")
        XCTAssertEqual(shot.hubPage, VisionHubPage.infinite)
        XCTAssertNil(VisionLaunchOptions(arguments: ["app", "-vision-hub", "learn"]).hubPage)
        var parsed: VisionLaunchOptions = VisionLaunchOptions(arguments: ["app", "-vision-window", "open"])
        XCTAssertTrue(parsed.opensBoardWithOpenWindow)
        parsed = parsed.validated(isUITest: false)
        XCTAssertFalse(parsed.opensBoardWithOpenWindow)
    }

    /// `-vision-hub infinite` enters the picker once, and only in a UI-test launch.
    @MainActor
    func testLaunchHubPageEntersThePickerOnce() {
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.hubPage = VisionHubPage.infinite
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch()
        let store: VisionSessionStore = VisionSessionStore(options: options, storage: launch.storage)
        XCTAssertTrue(store.enterLaunchHubPage(app: launch.app))
        XCTAssertEqual(launch.app.path, picker)
        launch.app.path = []
        XCTAssertFalse(store.enterLaunchHubPage(app: launch.app), "first appearance only")
        XCTAssertTrue(launch.app.path.isEmpty)

        let plain: VisionLaunch = VisionSlotFixtures.launch(VisionTestSupport.temporaryDirectory())
        let plainStore: VisionSessionStore = VisionSessionStore(options: options, storage: plain.storage)
        XCTAssertFalse(plainStore.enterLaunchHubPage(app: plain.app), "not a UI-test launch")
        XCTAssertTrue(plain.app.path.isEmpty)
    }

    // MARK: - Entry and taps

    /// Rapid 「无限」 taps leave one picker; no entry with a game route or a board owner.
    @MainActor
    func testPickerEntryIsIdempotent() {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        XCTAssertTrue(store.openInfinitePicker(app: app))
        for _ in 0..<4 {
            XCTAssertFalse(store.openInfinitePicker(app: app))
        }
        XCTAssertEqual(app.path, picker)
        XCTAssertEqual(app.selectedMode, GameMode.classic)

        app.path = [Route.game(GameLaunch.generate(easy(1)))]
        XCTAssertFalse(store.openInfinitePicker(app: app), "a game route on the path")
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(easy(1)))])
        app.path = []
        _ = store.claimBoard()
        XCTAssertFalse(store.openInfinitePicker(app: app), "a board owns")
        XCTAssertTrue(app.path.isEmpty)
    }

    /// Five rapid row taps (any rows) leave exactly one game route, admitted from disk; each later tap asks only to
    /// open the board for it.
    @MainActor
    func testFiveRapidRowTapsLeaveOneGame() {
        let (launch, store) = hermetic(seedInfinite: true)
        let app: AppModel = launch.app
        store.openInfinitePicker(app: app)
        XCTAssertEqual(store.playInfinite(Preset.easy, app: app), VisionPickerResult.openPendingBoard)
        for preset in [Preset.medium, Preset.easy, Preset.hard, Preset.expert] {
            XCTAssertEqual(store.playInfinite(preset, app: app), VisionPickerResult.openPendingBoard)
        }
        XCTAssertEqual(app.path, picker + [Route.game(GameLaunch.generate(easy(13)))], "the disk cursor of 简单")
        _ = store.claimBoard()
        XCTAssertNil(store.playInfinite(Preset.medium, app: app), "a board owns the route")
        XCTAssertEqual(VisionNavigation.gameLaunches(app.path).count, 1)
    }

    /// A first picker tap after an unsafe preset preflight (the verified copy could not be made): the real directory
    /// was never opened, every row is unavailable, the tap appends nothing and the real bytes stay.
    @MainActor
    func testFirstPickerTapAfterUnsafePresetPreflight() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.markMigrated(directory)
        let save: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        try VisionSlotFixtures.write(save, easyName, in: directory)
        let before: [String: Data?] = VisionSlotFixtures.snapshot(directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory, ops: VisionSlotFixtures.failingWrites)
        XCTAssertTrue(launch.storage.prepared.isFallback)
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertTrue(store.openInfinitePicker(app: launch.app))
        for preset in Preset.allCases {
            XCTAssertFalse(store.isInfiniteAvailable(preset))
            XCTAssertNil(store.playInfinite(preset, app: launch.app))
        }
        XCTAssertEqual(launch.app.path, picker)
        XCTAssertEqual(VisionSlotFixtures.snapshot(directory), before)
    }

    // MARK: - The queued tap (§3.1.5)

    /// While the gate is closed only the latest valid tap is kept, with its origin and revision; a picker tap
    /// counts only on the picker.
    @MainActor
    func testOnlyTheLatestQueuedIntentRemains() {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        XCTAssertNil(store.playInfinite(Preset.easy, app: app), "not on the picker")
        store.boardDismissalRequested(presentation: UUID())
        XCTAssertNil(store.playInfinite(Preset.easy, app: app))
        XCTAssertNil(store.pendingIntent, "a picker tap away from the picker is not queued")
        store.openInfinitePicker(app: app)
        XCTAssertNil(store.playInfinite(Preset.easy, app: app))
        XCTAssertNil(store.playInfinite(Preset.hard, app: app))
        XCTAssertNil(store.playInfinite(Preset.medium, app: app))
        XCTAssertEqual(store.pendingIntent, VisionPlayIntent(kind: VisionPlayIntent.Kind.infinite(Preset.medium),
                                                             origin: picker, revision: store.hubRevision))
        XCTAssertEqual(app.path, picker, "nothing was appended while the gate was closed")
    }

    /// The release while the hub is inactive only signals; the active hub then takes the intent exactly once and
    /// its dispatch appends one route.
    @MainActor
    func testReleaseWhileInactiveThenDrainOnce() {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        store.openInfinitePicker(app: app)
        let old: UUID = UUID()
        store.boardDismissalRequested(presentation: old)
        XCTAssertNil(store.takeQueuedIntent(app: app), "nothing queued")
        XCTAssertNil(store.playInfinite(Preset.easy, app: app))
        XCTAssertNil(store.takeQueuedIntent(app: app), "the gate is closed")
        XCTAssertNotNil(store.pendingIntent, "an early take does not consume it")
        store.boardDismissalTimedOut(presentation: old)
        XCTAssertEqual(store.queuedPlays, 1)
        XCTAssertNotNil(store.pendingIntent, "the release does not consume it")
        // The hub becomes active: it drains.
        let intent: VisionPlayIntent? = store.takeQueuedIntent(app: app)
        XCTAssertEqual(intent?.kind, VisionPlayIntent.Kind.infinite(Preset.easy))
        XCTAssertNil(store.takeQueuedIntent(app: app), "exactly once")
        XCTAssertEqual(store.playInfinite(Preset.easy, app: app), VisionPickerResult.openPendingBoard)
        XCTAssertEqual(VisionNavigation.gameLaunches(app.path), [GameLaunch.generate(easy(1))])
        store.boardPresentationGone(old)
        XCTAssertEqual(store.queuedPlays, 1)
    }

    /// Leaving the originating picker discards the queued tap, also when an equal picker path is entered again
    /// before the release.
    @MainActor
    func testOriginInvalidationAndSamePathReentry() {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        store.openInfinitePicker(app: app)
        let old: UUID = UUID()
        store.boardDismissalRequested(presentation: old)
        XCTAssertNil(store.playInfinite(Preset.easy, app: app))
        store.setHubPath([], app: app)
        XCTAssertNil(store.pendingIntent, "popping the picker discards it")
        store.boardDismissalTimedOut(presentation: old)
        XCTAssertEqual(store.queuedPlays, 0, "nothing pending, nothing released")
        XCTAssertNil(store.takeQueuedIntent(app: app))

        // Pop and reentry to an equal picker path.
        store.openInfinitePicker(app: app)
        let second: UUID = UUID()
        store.boardDismissalRequested(presentation: second)
        XCTAssertNil(store.playInfinite(Preset.medium, app: app))
        let queued: VisionPlayIntent? = store.pendingIntent
        store.setHubPath([], app: app)
        XCTAssertTrue(store.openInfinitePicker(app: app))
        XCTAssertEqual(app.path, picker, "the same picker path again")
        XCTAssertNotEqual(store.hubRevision, queued?.revision)
        store.boardDismissalTimedOut(presentation: second)
        XCTAssertNil(store.takeQueuedIntent(app: app))
        XCTAssertTrue(VisionNavigation.gameLaunches(app.path).isEmpty)
    }

    /// The timeout releases a queued tap, the hub appends its route, and only then does the dismissed window go: its
    /// late disappearance discards nothing more, leaves one board request, and the route opens once on a fresh
    /// presentation (the dismissed one never takes it).
    @MainActor
    func testTimeoutThenLateDisappearanceOpensTheRouteOnce() throws {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        store.openInfinitePicker(app: app)
        let old: UUID = UUID()
        store.boardDismissalRequested(presentation: old)
        XCTAssertNil(store.playInfinite(Preset.easy, app: app))
        store.boardDismissalTimedOut(presentation: old)
        let intent: VisionPlayIntent = try XCTUnwrap(store.takeQueuedIntent(app: app))
        XCTAssertEqual(intent.kind, VisionPlayIntent.Kind.infinite(Preset.easy))
        XCTAssertEqual(store.playInfinite(Preset.easy, app: app), VisionPickerResult.openPendingBoard)
        XCTAssertNil(store.claimBoard(after: old), "the dismissed presentation never takes the route")
        // A second tap queued meanwhile would be for the same board: the disappearance discards it.
        let result: VisionBoardClose = store.closeBoard(app: app, presentation: old, dismiss: false)
        XCTAssertTrue(result.asksHubForBoard)
        XCTAssertNil(store.pendingIntent)
        XCTAssertTrue(store.takeBoardRequest(app: app))
        XCTAssertFalse(store.takeBoardRequest(app: app), "consumed once")
        XCTAssertEqual(store.playInfinite(Preset.easy, app: app), VisionPickerResult.openPendingBoard,
                       "the pending route is opened, not another")
        XCTAssertEqual(VisionNavigation.gameLaunches(app.path), [GameLaunch.generate(easy(1))])
        let fresh: UUID = try XCTUnwrap(store.claimBoard(after: nil))
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertTrue(store.ownsBoard(fresh))
        XCTAssertEqual(session.launch, GameLaunch.generate(easy(1)))
        store.boardClosed(app: app, owner: fresh)
        XCTAssertEqual(app.path, picker)
    }

    // MARK: - Attach

    /// The success path: the first snapshot is already committed in the vacant live name when the game attaches,
    /// with no shared replacement write; returning from the board pops only the game and leaves one picker.
    @MainActor
    func testGeneratedInfiniteAttachesWithTheCommittedFile() async throws {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        store.openInfinitePicker(app: app)
        XCTAssertEqual(store.playInfinite(Preset.easy, app: app), VisionPickerResult.openPendingBoard)
        let owner: UUID = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        await awaitLoad(session)
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.request, easy(1))
        let lease: VisionSlotLease = try XCTUnwrap(session.lease)
        let disk: Data = try XCTUnwrap(VisionSlotFixtures.read(easyName, in: launch.storage.directory))
        XCTAssertEqual(lease.expected, disk)
        XCTAssertEqual(SaveCodec.decode(disk)?.request, easy(1))
        XCTAssertEqual(SaveCodec.decode(disk)?.state, game.state)
        XCTAssertNil(launch.storage.store.writeCounts[easyName], "no shared replacement write")
        XCTAssertTrue(app.slotKeys.contains(VisionPlayPolicy.visionInfiniteSlot(Preset.easy)))
        XCTAssertTrue(app.progress.progress.records.isEmpty, "no level bookkeeping for a stream")

        session.setSceneActive(true)
        XCTAssertTrue(session.checkpoint())
        store.boardClosed(app: app, owner: owner)
        XCTAssertEqual(app.path, picker)
        XCTAssertEqual(store.sessionCount, 0)
    }

    /// The disk wins over a different same-request cache entry: after preflight the 中等 #4 file changes to another
    /// valid state; the picker resumes exactly those bytes, keeps an exact archive of them before any write, and
    /// pause and checkpoint then write through the guard.
    @MainActor
    func testResumeUsesTheDiskSaveAndArchivesItFirst() throws {
        let (launch, store) = hermetic(seedInfinite: true)
        let app: AppModel = launch.app
        let slot: String = VisionPlayPolicy.visionInfiniteSlot(Preset.medium)
        let cached: SaveGame = try XCTUnwrap(app.loadSave(slot))
        var changed: SaveGame = VisionSlotFixtures.streamSave(Preset.medium, 4, elapsed: 200)
        changed.selectedCell = nil
        XCTAssertNotEqual(changed.state, cached.state)
        let disk: Data = try SaveCodec.encode(changed)
        try VisionSlotFixtures.write(disk, mediumName, in: launch.storage.directory)

        store.openInfinitePicker(app: app)
        XCTAssertEqual(store.playInfinite(Preset.medium, app: app), VisionPickerResult.openPendingBoard)
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), GameLaunch.resume(slot))
        let archives: [(String, Data)] = VisionSlotFixtures.copies(of: mediumName,
                                                                   prefix: VisionSlotNames.originalPrefix,
                                                                   in: launch.storage.directory)
        XCTAssertTrue(archives.contains { $0.1 == disk }, "an exact archive before any write")
        _ = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.state, changed.state, "built from the disk bytes, not the cache")
        XCTAssertEqual(session.lease?.expected, disk)
        session.setSceneActive(true)
        XCTAssertTrue(session.checkpoint())
        session.setSceneActive(false)
        XCTAssertEqual(liveSave(mediumName, launch)?.request, medium(4))
        XCTAssertEqual(session.lease?.isWritable, true)
    }

    /// (1) No progress file and only a parked 简单 #13: the first tap attaches neither a resume nor #1.
    @MainActor
    func testOnlyParkedThirteenAttachesNothing() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let parked: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 13))
        let parkedName: String = VisionSlotNames.parkedPrefix + "1700000000-" + easyName
        try VisionSlotFixtures.write(parked, parkedName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        store.openInfinitePicker(app: launch.app)
        XCTAssertNil(store.playInfinite(Preset.easy, app: launch.app))
        XCTAssertEqual(launch.app.path, picker)
        // Whoever puts a route there, the board attaches nothing either.
        for route in [Route.game(GameLaunch.generate(easy(1))),
                      Route.game(GameLaunch.resume(VisionPlayPolicy.visionInfiniteSlot(Preset.easy)))] {
            launch.app.path = picker + [route]
            XCTAssertNil(store.attach(app: launch.app))
            XCTAssertEqual(launch.app.path, picker)
        }
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.read(parkedName, in: directory), parked)
    }

    /// (2) A malformed stats bucket beside a readable one: the real store is not opened, and the first tap leaves
    /// the real progress bytes intact.
    @MainActor
    func testMalformedStatsFirstTapLeavesTheRealProgress() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.markMigrated(directory)
        let text: String = #"{"cursors":{"classic/medium":4},"schemaVersion":1,"stats":{"classic/medium":"#
            + #"{"completed":3},"classic/easy":{"completed":-1}}}"#
        let data: Data = Data(text.utf8)
        try VisionSlotFixtures.write(data, VisionSlotNames.infiniteFile, in: directory)
        let before: [String: Data?] = VisionSlotFixtures.snapshot(directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertTrue(launch.storage.prepared.isFallback)
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        store.openInfinitePicker(app: launch.app)
        XCTAssertNil(store.playInfinite(Preset.medium, app: launch.app))
        XCTAssertNil(store.playInfinite(Preset.easy, app: launch.app))
        XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory), data)
        XCTAssertEqual(VisionSlotFixtures.snapshot(directory), before, "the real directory is untouched")
    }

    /// (3) A competing live file appears inside the exclusive publication, after the final admission: no playable
    /// model, no shared slot write, and the competing bytes stay.
    @MainActor
    func testCompetingFileAtExclusivePublicationAttachesNothing() async throws {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        let directory: URL = launch.storage.directory
        let competing: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1, elapsed: 42))
        let live: String = easyName
        var ops: VisionFileOps = VisionFileOps.standard
        ops.renameExclusive = { (source: URL, target: URL) throws -> Void in
            if target.lastPathComponent == live && !FileManager.default.fileExists(atPath: target.path) {
                try competing.write(to: target)
            }
            try VisionFileOps.standard.renameExclusive(source, target)
        }
        launch.storage.ops = ops
        store.openInfinitePicker(app: app)
        XCTAssertEqual(store.playInfinite(Preset.easy, app: app), VisionPickerResult.openPendingBoard)
        _ = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        await awaitLoad(session)
        XCTAssertNil(session.game, "no playable model")
        XCTAssertNil(session.lease)
        XCTAssertEqual(app.path, picker, "the route went back")
        XCTAssertEqual(VisionSlotFixtures.read(live, in: directory), competing)
        XCTAssertNil(launch.storage.store.writeCounts[live], "no didStart() or shared slot write")
        XCTAssertFalse(app.slotKeys.contains(VisionPlayPolicy.visionInfiniteSlot(Preset.easy)))
        XCTAssertTrue(VisionSlotFixtures.names(in: directory).filter { $0.hasPrefix(VisionSlotNames.stagingPrefix) }
            .isEmpty)
    }

    /// (5) After preflight a valid same-request snapshot with different bytes appears, and its first archive fails:
    /// no attachment, and no save afterwards, also across phase changes.
    @MainActor
    func testFailedArchiveOfAReplacedResumeAttachesNothing() throws {
        let (launch, store) = hermetic(seedInfinite: true)
        let app: AppModel = launch.app
        let replaced: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.medium, 4, elapsed: 99))
        try VisionSlotFixtures.write(replaced, mediumName, in: launch.storage.directory)
        // The shared seeding already wrote the slot once (before the guard protected it).
        let writesBefore: Int? = launch.storage.store.writeCounts[mediumName]
        launch.storage.ops = VisionSlotFixtures.failingWrites
        store.openInfinitePicker(app: app)
        XCTAssertNil(store.playInfinite(Preset.medium, app: app))
        XCTAssertFalse(store.isInfiniteAvailable(Preset.medium), "refused for the process")
        launch.storage.ops = VisionFileOps.standard
        let slot: String = VisionPlayPolicy.visionInfiniteSlot(Preset.medium)
        app.path = picker + [Route.game(GameLaunch.resume(slot))]
        XCTAssertNil(store.attach(app: app))
        XCTAssertEqual(app.path, picker)
        store.current?.setSceneActive(true)
        store.current?.setSceneActive(false)
        XCTAssertEqual(VisionSlotFixtures.read(mediumName, in: launch.storage.directory), replaced)
        XCTAssertEqual(launch.storage.store.writeCounts[mediumName], writesBefore, "no save afterwards")
    }

    /// (6) A valid Medium-only `infinite.json`, a vacant 简单 slot and an archive of 简单 #13: 简单's first tap attaches
    /// neither a resume nor #1, while 中等 stays playable.
    @MainActor
    func testMediumOnlyProgressBlocksEasyButNotMedium() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData([Preset.medium: 4]),
                                     VisionSlotNames.infiniteFile, in: directory)
        let archived: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 13))
        let archiveName: String = VisionSlotNames.originalPrefix + "1-abc-" + easyName
        try VisionSlotFixtures.write(archived, archiveName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        store.openInfinitePicker(app: launch.app)
        XCTAssertNil(store.playInfinite(Preset.easy, app: launch.app))
        XCTAssertEqual(launch.app.path, picker)
        XCTAssertEqual(store.playInfinite(Preset.medium, app: launch.app), VisionPickerResult.openPendingBoard)
        XCTAssertEqual(VisionNavigation.boardLaunch(launch.app.path), GameLaunch.generate(medium(4)))
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.read(archiveName, in: directory), archived)
    }

    // MARK: - Handover (§3.1.6)

    /// The recorded fixture: its exact snapshot is published into the vacant slot before any input; finishing the
    /// last cell records #13 completed with cursor 14; 「下一题」 replaces the top with #14, which is saved.
    @MainActor
    func testRecordedCompletionHandsOverToFourteen() async throws {
        let (launch, store) = hermetic(seedInfinite: true, fixture: "infinite-almost", record: true)
        let app: AppModel = launch.app
        let directory: URL = launch.storage.directory
        let owner: UUID = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.request, easy(13))
        let published: Data = try XCTUnwrap(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(session.lease?.expected, published)
        XCTAssertEqual(SaveCodec.decode(published)?.state, game.state)

        XCTAssertFalse(store.playNext(app: app, session: session, owner: owner), "not finished yet")
        session.tapCell(72)
        XCTAssertEqual(session.ringCell, 72)
        session.tapBead(9)
        XCTAssertTrue(game.isCompleted)
        XCTAssertEqual(session.outcome, VisionOutcomeResult.retired)
        XCTAssertTrue(app.history.log.containsEnded(easy(13), outcome: HistoryOutcome.completed))
        XCTAssertEqual(app.infinite.cursor(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)), 14)
        let disk = try XCTUnwrap(VisionSlotRules.readOutcomes(directory, ops: VisionFileOps.standard))
        XCTAssertTrue(disk.history.containsEnded(easy(13), outcome: HistoryOutcome.completed))
        XCTAssertEqual(disk.infinite.cursor(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)), 14)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory), "the live name is vacant")
        // The predecessor is kept in one hold, marked retired.
        let holds: [String] = VisionSlotFixtures.holds(of: easyName, in: directory)
        XCTAssertEqual(holds.count, 1)
        if let hold = holds.first {
            let held: Data? = VisionSlotFixtures.read(hold, in: directory)
            XCTAssertEqual(held.flatMap { (data: Data) -> SaveGame? in SaveCodec.decode(data) }?.request, easy(13))
            XCTAssertNotNil(VisionSlotFixtures.read(hold + VisionSlotNames.txSuffix, in: directory))
            XCTAssertNotNil(VisionSlotFixtures.read(hold + VisionSlotNames.resolvedSuffix, in: directory))
        }

        XCTAssertTrue(store.playNext(app: app, session: session, owner: owner))
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), GameLaunch.generate(easy(14)))
        let next: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertFalse(next === session)
        await awaitLoad(next)
        XCTAssertEqual(next.game?.request, easy(14))
        XCTAssertEqual(liveSave(easyName, launch)?.request, easy(14))
    }

    /// The same setup and 「跳过」: #13 is recorded skipped with cursor 14, and the successor #14 is saved.
    @MainActor
    func testRecordedSkipHandsOverToFourteen() async throws {
        let (launch, store) = hermetic(seedInfinite: true, fixture: "infinite-almost", record: true)
        let app: AppModel = launch.app
        let directory: URL = launch.storage.directory
        let owner: UUID = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertFalse(store.skip(app: app, session: session, owner: UUID()), "not the owner")
        XCTAssertTrue(store.skip(app: app, session: session, owner: owner))
        XCTAssertTrue(game.isClosed, "the old game is closed before the replacement")
        XCTAssertTrue(app.history.log.containsEnded(easy(13), outcome: HistoryOutcome.skipped))
        XCTAssertEqual(app.infinite.cursor(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)), 14)
        let disk = try XCTUnwrap(VisionSlotRules.readOutcomes(directory, ops: VisionFileOps.standard))
        XCTAssertTrue(disk.history.containsEnded(easy(13), outcome: HistoryOutcome.skipped))
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), GameLaunch.generate(easy(14)))
        XCTAssertTrue(session.isEnded)
        XCTAssertFalse(store.skip(app: app, session: session, owner: owner), "a second tap is a no-op")

        let next: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        await awaitLoad(next)
        XCTAssertEqual(next.game?.request, easy(14))
        XCTAssertEqual(liveSave(easyName, launch)?.request, easy(14))
    }

    /// Without `-uitest-record 1` the fixture records nothing: Next and Skip leave the cursor at 13 and history empty.
    @MainActor
    func testNonRecordingFixtureRecordsNothing() throws {
        let (launch, store) = hermetic(seedInfinite: true, fixture: "infinite-almost")
        let app: AppModel = launch.app
        let owner: UUID = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertNil(session.lease)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: launch.storage.directory))
        session.tapCell(72)
        session.tapBead(9)
        XCTAssertEqual(session.game?.isCompleted, true)
        XCTAssertTrue(store.playNext(app: app, session: session, owner: owner))
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), GameLaunch.generate(easy(13)))
        XCTAssertEqual(app.infinite.cursor(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)), 13)
        XCTAssertTrue(app.history.log.records.isEmpty)

        // Skip of the fixture: closed, nothing recorded, the disk-admitted successor on top.
        let (skipLaunch, skipStore) = hermetic(seedInfinite: true, fixture: "infinite-almost")
        let skipOwner: UUID = skipStore.claimBoard()
        let skipped: VisionGameSession = try XCTUnwrap(skipStore.attach(app: skipLaunch.app))
        XCTAssertTrue(skipStore.skip(app: skipLaunch.app, session: skipped, owner: skipOwner))
        XCTAssertEqual(skipped.game?.isClosed, true)
        XCTAssertEqual(VisionNavigation.boardLaunch(skipLaunch.app.path), GameLaunch.generate(easy(13)))
        XCTAssertTrue(skipLaunch.app.history.log.records.isEmpty)
        XCTAssertEqual(skipLaunch.app.infinite.cursor(mode: GameMode.classic,
                                                      difficulty: Difficulty.preset(Preset.easy)), 13)
    }

    // MARK: - Guards

    /// Stale session, non-owner, post-end and wrong completion-state actions are no-ops.
    @MainActor
    func testStaleNonOwnerAndWrongStateActionsAreNoOps() throws {
        let (launch, store) = hermetic(seedInfinite: true, fixture: "infinite-almost")
        let app: AppModel = launch.app
        let owner: UUID = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let path: [Route] = app.path
        XCTAssertFalse(store.playNext(app: app, session: session, owner: owner), "Next needs a finished game")
        XCTAssertFalse(store.playNext(app: app, session: session), "no token while a board owns")
        let stray: VisionGameSession = VisionGameSession(launch: session.launch)
        XCTAssertFalse(store.skip(app: app, session: stray, owner: owner), "not the current session")
        XCTAssertFalse(store.skip(app: app, session: session, owner: nil))
        XCTAssertEqual(app.path, path)
        XCTAssertEqual(session.game?.isClosed, false)

        session.tapCell(72)
        session.tapBead(9)
        XCTAssertFalse(store.skip(app: app, session: session, owner: owner), "Skip needs an unfinished game")
        XCTAssertFalse(store.playNext(app: app, session: session, owner: UUID()), "not the owner")
        XCTAssertEqual(app.path, path)

        store.boardClosed(app: app, owner: owner)
        XCTAssertTrue(session.isEnded)
        app.path = path
        XCTAssertFalse(store.playNext(app: app, session: session, owner: nil), "after the end")
        XCTAssertFalse(store.skip(app: app, session: session, owner: nil))
        XCTAssertEqual(app.path, path)
    }

    /// Double Next replaces the top route once.
    @MainActor
    func testDoubleNextReplacesOnce() throws {
        let (launch, store) = hermetic(seedInfinite: true, fixture: "infinite-almost")
        let app: AppModel = launch.app
        let owner: UUID = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        session.tapCell(72)
        session.tapBead(9)
        XCTAssertTrue(store.playNext(app: app, session: session, owner: owner))
        let after: [Route] = app.path
        XCTAssertFalse(store.playNext(app: app, session: session, owner: owner))
        XCTAssertTrue(session.isHandedOver)
        XCTAssertFalse(session.canPlayNext)
        XCTAssertEqual(app.path, after)
        XCTAssertEqual(VisionNavigation.gameLaunches(app.path).count, 1)
    }

    /// The owner changes while an Infinite puzzle generates, with the same route on top: the unfinished session is
    /// ended and removed at the transfer, its generation publishes and attaches nothing, and the new owner's attach
    /// starts a fresh session that alone saves.
    @MainActor
    func testOwnerChangeDuringGenerationStartsAFreshSession() async throws {
        let (launch, store) = hermetic()
        let app: AppModel = launch.app
        store.openInfinitePicker(app: app)
        XCTAssertEqual(store.playInfinite(Preset.easy, app: app), VisionPickerResult.openPendingBoard)
        _ = store.claimBoard()
        let first: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertTrue(first.isGeneratingInfinite)
        let firstTask: Task<Void, Never>? = first.loadTask
        let second: UUID = store.claimBoard()
        XCTAssertTrue(first.isEnded, "ended at the ownership transfer")
        XCTAssertEqual(store.sessionCount, 0)
        XCTAssertEqual(VisionNavigation.boardLaunch(app.path), GameLaunch.generate(easy(1)), "the route stays")
        let fresh: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        XCTAssertFalse(fresh === first, "the started empty session is not reused")
        if let task = firstTask {
            let done: XCTestExpectation = XCTestExpectation(description: "old generation")
            Task { @MainActor in
                await task.value
                done.fulfill()
            }
            await fulfillment(of: [done], timeout: 10)
        }
        XCTAssertNil(first.game)
        XCTAssertNil(first.lease)
        await awaitLoad(fresh)
        XCTAssertEqual(fresh.game?.request, easy(1))
        XCTAssertEqual(fresh.lease?.expected, VisionSlotFixtures.read(easyName, in: launch.storage.directory))
        XCTAssertTrue(store.ownsBoard(second))
        XCTAssertEqual(VisionSlotFixtures.names(in: launch.storage.directory)
            .filter { $0.hasSuffix(easyName) }, [easyName], "one save, no copy from the old generation")
    }
}
