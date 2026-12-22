import XCTest
import SudokuCore
@testable import SudokuVision

/// Vision V1 (visionOS sync plan §2.4, §4): Minefield data left by the iPad build in the store that Vision opens.
/// Minefield save files (`mf-*.json`) are excluded slots and are protected in place; Minefield history, stream and
/// level records are read and kept beside Classic play; no Minefield game reaches the digit board, `mine-*` fixtures
/// included (Minefield is shown from V4 on).
final class VisionMinefieldDataTests: XCTestCase {
    /// Minefield 中等 level 1 (spelled out: `AppModel.levelRequest` is main-actor isolated and this is a stored property
    /// of a nonisolated test case).
    private static let mineLevel: GenerationRequest = GenerationRequest(mode: GameMode.minefield,
                                                                        difficulty: Difficulty.preset(Preset.medium),
                                                                        source: SeedSource.level(1))
    private static let levelOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)

    private static func mineStream(_ index: Int) -> GenerationRequest {
        return GenerationRequest(mode: GameMode.minefield, difficulty: Difficulty.preset(Preset.medium),
                                 source: SeedSource.infinite(index))
    }

    // MARK: - Save files

    /// An unfinished Minefield level, a stale Minefield Infinite save (the shared launch scan retires it) and an
    /// unreadable Minefield slot file (the scan renames it) keep their names and bytes through launch, a Classic level
    /// played beside them, and a relaunch. The hub offers Classic, and the Minefield game is never recorded as
    /// abandoned.
    @MainActor
    func testMinefieldSavesAreProtectedInPlace() async throws {
        // What the shared model alone does to this directory.
        let probe: URL = VisionTestSupport.temporaryDirectory()
        _ = try VisionMinefieldDataTests.seedSaves(in: probe)
        let control: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: probe))
        XCTAssertEqual(control.selectedMode, GameMode.minefield, "control: the shared model comes back in Minefield")
        XCTAssertNotNil(VisionSlotFixtures.read("mf-mine.json", in: probe))
        XCTAssertNil(VisionSlotFixtures.read("mf-inf-minefield-medium.json", in: probe),
                     "control: the shared scan retires the stale save")
        XCTAssertNil(VisionSlotFixtures.read("mf-inf-minefield-hard.json", in: probe),
                     "control: the shared scan renames the unreadable file")

        let directory: URL = VisionTestSupport.temporaryDirectory()
        let files: [String: Data] = try VisionMinefieldDataTests.seedSaves(in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let prepared: VisionPreparedStore = launch.storage.prepared
        XCTAssertFalse(prepared.isFallback)
        XCTAssertEqual(prepared.protectedSlots, files.keys.sorted())
        XCTAssertTrue(prepared.parkedSlots.isEmpty)
        XCTAssertTrue(prepared.parkedLive.isEmpty)
        VisionMinefieldDataTests.assertFiles(files, in: directory)
        let app: AppModel = launch.app
        XCTAssertEqual(app.selectedMode, GameMode.classic)

        // A Classic level is played and closed beside them.
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.start(VisionMinefieldDataTests.levelOne))
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        _ = await session.loadTask?.value
        XCTAssertEqual(session.game?.request, AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy,
                                                                    level: 1))
        store.boardClosed(app: app)
        XCTAssertTrue(app.history.log.records.isEmpty, "no abandoned record for the Minefield game")
        VisionMinefieldDataTests.assertFiles(files, in: directory)

        // The next launch protects them again and resumes the Classic level.
        let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(relaunched.storage.prepared.isFallback)
        XCTAssertEqual(relaunched.storage.prepared.protectedSlots, files.keys.sorted())
        XCTAssertEqual(VisionPlayPolicy.action(for: relaunched.app, storage: relaunched.storage),
                       VisionPlayAction.resume)
        VisionMinefieldDataTests.assertFiles(files, in: directory)
    }

    // MARK: - History, stream and level records

    /// `history.json`, `infinite.json` and `progress.json` with Minefield records (a level, a preset stream and a
    /// custom stream): the real store is opened, not a temporary one, with every record; the Classic streams are not
    /// affected; a Classic completion is appended after the Minefield records, which a relaunch still reads.
    @MainActor
    func testHistoryWithMinefieldRecordsIsOpenedAndKept() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let ios: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: directory))
        let custom: GenerationRequest = GenerationRequest(mode: GameMode.minefield,
                                                          difficulty: Difficulty.customMinefield(MinefieldCustom()),
                                                          source: SeedSource.infinite(1))
        let ended: [GenerationRequest] = [VisionMinefieldDataTests.mineLevel, VisionMinefieldDataTests.mineStream(1),
                                          custom]
        for request in ended {
            _ = ios.recordCompleted(request, baseSeed: 0x1234, startedAt: 1_700_000_000, seconds: 186, hints: 0,
                                    mistakes: 0, assisted: false)
        }
        XCTAssertFalse(ios.sessionWriteFailed)
        let kept: [HistoryRecord] = ios.history.log.records
        XCTAssertEqual(kept.map { (record: HistoryRecord) -> GenerationRequest in record.request }, ended)
        try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.levelSave()), SaveSlot.mainFileName,
                                     in: directory)

        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let app: AppModel = launch.app
        XCTAssertFalse(launch.storage.prepared.isFallback, launch.storage.prepared.fallbackReason ?? "")
        XCTAssertEqual(launch.storage.store.directory, directory)
        XCTAssertEqual(app.history.log.records, kept)
        XCTAssertEqual(app.infinite.progress, ios.infinite.progress)
        XCTAssertEqual(app.progress.progress, ios.progress.progress)
        // Minefield 中等 #1 ended; Classic 中等 still starts at #1.
        XCTAssertTrue(launch.storage.prepared.blockedPresets.isEmpty)
        XCTAssertEqual(launch.storage.admitInfinite(Preset.medium, app: app),
                       VisionAdmission.generate(VisionSlotNames.presetRequest(Preset.medium, index: 1)))

        // The winning bead of the Classic level in the level slot (r9c1, solution 9).
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertEqual(store.playFromHub(app), VisionPlayAction.resume)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        session.tapCell(72)
        session.tapBead(9)
        XCTAssertEqual(session.game?.isCompleted, true)
        XCTAssertEqual(session.outcome, VisionOutcomeResult.retired)
        let log: HistoryLog = try XCTUnwrap(VisionSlotRules.validHistory(
            XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))))
        XCTAssertEqual(Array(log.records.dropLast()), kept)
        XCTAssertEqual(log.records.last?.request, VisionSlotFixtures.levelThree)
        XCTAssertEqual(log.records.last?.outcome, HistoryOutcome.completed)

        let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(relaunched.storage.prepared.isFallback)
        XCTAssertEqual(relaunched.app.history.log.records, log.records)
        XCTAssertEqual(relaunched.app.infinite.progress, ios.infinite.progress)
        XCTAssertEqual(relaunched.app.progress.record(mode: GameMode.minefield, preset: Preset.medium,
                                                      level: 1)?.completed, true)
    }

    // MARK: - The board

    /// No launch shows a Minefield game on the digit board. A Minefield request or slot pops its route and leaves the
    /// files alone; a `mine-*` fixture name shows the classic fixture, as a killer fixture name does.
    @MainActor
    func testNoMinefieldGameReachesTheBoard() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let files: [String: Data] = try VisionMinefieldDataTests.seedSaves(in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let app: AppModel = launch.app
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertTrue(app.slotKeys.contains(SaveSlot.mine), "the shared model knows the Minefield level")
        let refused: [GameLaunch] = [
            GameLaunch.generate(VisionMinefieldDataTests.mineLevel),
            GameLaunch.generate(VisionMinefieldDataTests.mineStream(2)),
            GameLaunch.resume(SaveSlot.mine),
            GameLaunch.resume(SaveSlot.key(for: VisionMinefieldDataTests.mineStream(1))),
        ]
        for mine in refused {
            app.path = [Route.game(mine)]
            XCTAssertNil(store.attach(app: app))
            XCTAssertTrue(app.path.isEmpty)
        }
        XCTAssertEqual(store.sessionCount, 0)
        XCTAssertTrue(app.history.log.records.isEmpty)
        VisionMinefieldDataTests.assertFiles(files, in: directory)

        let names: [String] = UITestFixtures.names.filter { (name: String) -> Bool in name.hasPrefix("mine-") }
        XCTAssertFalse(names.isEmpty)
        for name in names {
            let (fixtureApp, fixtureStore) = VisionTestSupport.fixtureApp(name)
            XCTAssertEqual(UITestFixtures.model(named: name, app: fixtureApp)?.isMinefield, true, "control: " + name)
            let session: VisionGameSession = try XCTUnwrap(fixtureStore.attach(app: fixtureApp))
            let game: GameModel = try XCTUnwrap(session.game)
            XCTAssertFalse(game.isMinefield, name)
            XCTAssertEqual(game.state, UITestFixtures.classicProgressState(), name)
        }
    }

    // MARK: - Helpers

    /// The Minefield side of a store as the iPad build could leave it (migration complete, last mode Minefield): the
    /// unfinished level 1 of 中等, the save of 中等 #1 although that index was skipped (stale), and a 困难 slot file that
    /// does not decode. The level save is the oldest of the three: the shared scan reads slot files newest first and
    /// stops at the first valid one, so it reaches the other two. Returns the three names and their bytes.
    @MainActor
    private static func seedSaves(in directory: URL) throws -> [String: Data] {
        let ios: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: directory))
        ios.selectMode(GameMode.minefield)
        ios.infinite.recordSkipped(mode: GameMode.minefield, difficulty: Difficulty.preset(Preset.medium), index: 1)
        XCTAssertTrue(ios.infinite.lastWriteSucceeded)
        XCTAssertTrue(ios.infinite.isStale(mineStream(1)))
        XCTAssertEqual(SaveSlot.fileName(SaveSlot.key(for: mineLevel)), "mf-mine.json")
        XCTAssertEqual(SaveSlot.fileName(SaveSlot.key(for: mineStream(1))), "mf-inf-minefield-medium.json")
        XCTAssertEqual(SaveSlot.key(fromFileName: "mf-inf-minefield-hard.json"), "inf-minefield-hard")
        let files: [String: Data] = [
            "mf-mine.json": try saveData(mineLevel),
            "mf-inf-minefield-medium.json": try saveData(mineStream(1)),
            "mf-inf-minefield-hard.json": Data("not a save".utf8),
        ]
        for (name, data) in files {
            try VisionSlotFixtures.write(data, name, in: directory)
        }
        let old: Date = Date(timeIntervalSince1970: 1_500_000_000)
        try FileManager.default.setAttributes([FileAttributeKey.modificationDate: old],
                                              ofItemAtPath: directory.appendingPathComponent("mf-mine.json").path)
        return files
    }

    /// An encoded, valid Minefield save of `request` (the `mine-progress` fixture's state, 186 s: long enough for an
    /// `abandoned` record).
    @MainActor
    private static func saveData(_ request: GenerationRequest) throws -> Data {
        let save: SaveGame = SaveGame(request: request, baseSeed: 0, state: UITestFixtures.mineProgressState(),
                                      elapsedSeconds: 186, noteMode: false, selectedCell: nil, assisted: false)
        XCTAssertGreaterThanOrEqual(save.elapsedSeconds, HistoryLog.abandonMinimumSeconds)
        let data: Data = try SaveCodec.encode(save)
        XCTAssertEqual(SaveCodec.decode(data)?.request, request, "the fixture must be a valid save")
        return data
    }

    /// Every file of `files` is in `directory` under its name with its bytes, and none was quarantined.
    @MainActor
    private static func assertFiles(_ files: [String: Data], in directory: URL, file: StaticString = #filePath,
                                    line: UInt = #line) {
        for (name, data) in files {
            XCTAssertEqual(VisionSlotFixtures.read(name, in: directory), data, name, file: file, line: line)
            XCTAssertNil(VisionSlotFixtures.read(name + StoreMigration.unreadableSuffix, in: directory), name,
                         file: file, line: line)
        }
    }
}
