import XCTest
import SudokuCore
@testable import SudokuVision

/// The classic-only rules of PLAN-visionos §7.4 against the shared model: a killer save in the level slot is parked
/// by rename before `AppModel` opens the store (never deleted, never replaced, never resumed, never recorded as
/// abandoned), and `lastMode` is forced to classic.
final class VisionStorageTests: XCTestCase {

    // MARK: - Parking

    @MainActor
    func testKillerLevelSaveIsParkedByRename() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let data: Data = try VisionStorageTests.killerLevelSaveData()
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        try data.write(to: slotFile)

        let name: String = try XCTUnwrap(VisionStorage.parkKillerLevelSave(in: directory))
        XCTAssertTrue(name.hasPrefix(VisionStorage.parkedPrefix))
        XCTAssertNil(SaveSlot.key(fromFileName: name), "the slot scan ignores a parked file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: slotFile.path))
        let parked: Data = try Data(contentsOf: directory.appendingPathComponent(name))
        XCTAssertEqual(parked, data, "the bytes are untouched")
        XCTAssertEqual(VisionStorage.parkedFiles(in: directory), [name])
        // Nothing left to park.
        XCTAssertNil(VisionStorage.parkKillerLevelSave(in: directory))
        XCTAssertEqual(VisionStorage.parkedFiles(in: directory), [name])
    }

    /// A second killer save parked in the same second gets its own name; the first parked file is not replaced.
    @MainActor
    func testParkingNeverReplacesAParkedFile() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        let now: Date = Date(timeIntervalSince1970: 1_800_000_000)
        let first: Data = try VisionStorageTests.killerLevelSaveData()
        try first.write(to: slotFile)
        let firstName: String = try XCTUnwrap(VisionStorage.parkKillerLevelSave(in: directory, now: now))
        XCTAssertEqual(firstName, "parked-killer-current-1800000000.json")

        let second: Data = try VisionStorageTests.killerLevelSaveData(elapsed: 999)
        XCTAssertNotEqual(first, second)
        try second.write(to: slotFile)
        let secondName: String = try XCTUnwrap(VisionStorage.parkKillerLevelSave(in: directory, now: now))
        XCTAssertNotEqual(secondName, firstName)
        XCTAssertEqual(VisionStorage.parkedFiles(in: directory).count, 2)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(firstName)), first)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(secondName)), second)
    }

    /// Classic saves, unreadable files and a missing file are left exactly as they are.
    @MainActor
    func testOnlyKillerSavesAreParked() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        XCTAssertNil(VisionStorage.parkKillerLevelSave(in: directory), "no file")

        let classic: Data = try VisionStorageTests.classicLevelSaveData()
        try classic.write(to: slotFile)
        XCTAssertNil(VisionStorage.parkKillerLevelSave(in: directory))
        XCTAssertEqual(try Data(contentsOf: slotFile), classic)

        let garbage: Data = Data("not json".utf8)
        try garbage.write(to: slotFile)
        XCTAssertNil(VisionStorage.parkKillerLevelSave(in: directory))
        XCTAssertEqual(try Data(contentsOf: slotFile), garbage)
        XCTAssertTrue(VisionStorage.parkedFiles(in: directory).isEmpty)

        // A killer save this build cannot decode (a newer schema) is still parked, not left to be quarantined.
        let newer: Data = Data(#"{"schemaVersion":99,"request":{"mode":"killer"}}"#.utf8)
        XCTAssertNil(SaveCodec.decode(newer))
        try newer.write(to: slotFile)
        let name: String = try XCTUnwrap(VisionStorage.parkKillerLevelSave(in: directory))
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(name)), newer)
    }

    // MARK: - Against the shared model

    /// With a killer game in the level slot (421 s played, enough for an `abandoned` record), the Vision model
    /// starts classic level 1 beside it: the killer save is parked, nothing is recorded as abandoned, and the
    /// classic game takes the level slot.
    @MainActor
    func testClassicPlayNeverTouchesTheParkedKillerSave() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let data: Data = try VisionStorageTests.killerLevelSaveData()
        try data.write(to: directory.appendingPathComponent(SaveSlot.mainFileName))

        // What the shared model alone would do: it sees the killer game in the main slot.
        let probe: URL = VisionTestSupport.temporaryDirectory()
        try data.write(to: probe.appendingPathComponent(SaveSlot.mainFileName))
        let unprotected: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: probe))
        XCTAssertEqual(unprotected.mainRequest?.mode, GameMode.killer)

        let app: AppModel = VisionStorage.makeAppModel(config: UITestConfig(),
                                                       files: FileStore(directory: directory))
        let parked: [String] = VisionStorage.parkedFiles(in: directory)
        XCTAssertEqual(parked.count, 1)
        XCTAssertFalse(app.slotKeys.contains(SaveSlot.main))
        XCTAssertNil(app.mainRequest)
        XCTAssertNil(app.recent)
        XCTAssertNil(app.newestSlot(mode: GameMode.killer), "the killer game cannot be resumed")

        app.playMode(GameMode.classic)
        let levelOne: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy,
                                                                level: 1)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(levelOne))],
                       "a game, not the level grid the shared model opens over another mode's save")
        let store: VisionSessionStore = VisionSessionStore()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        _ = await session.loadTask?.value
        XCTAssertEqual(session.game?.request, levelOne)
        XCTAssertEqual(app.mainRequest, levelOne)
        XCTAssertTrue(app.history.log.records.isEmpty, "no abandoned record for the killer game")
        XCTAssertEqual(VisionStorage.parkedFiles(in: directory), parked)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(parked[0])), data)

        // The next launch finds the classic game and the parked file, and parks nothing more.
        store.boardClosed(app: app)
        let relaunched: AppModel = VisionStorage.makeAppModel(config: UITestConfig(),
                                                              files: FileStore(directory: directory))
        XCTAssertEqual(relaunched.mainRequest, levelOne)
        XCTAssertEqual(relaunched.newestSlot(mode: GameMode.classic), SaveSlot.main)
        XCTAssertEqual(VisionStorage.parkedFiles(in: directory), parked)
        XCTAssertTrue(relaunched.history.log.records.isEmpty)
    }

    /// §7.4 rule 1: a stored `lastMode` of killer (data inherited from the iPad build) is set to classic in the
    /// local store, so the next launch reads classic too.
    @MainActor
    func testLastModeIsForcedToClassic() {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let ios: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: directory))
        ios.selectMode(GameMode.killer)
        XCTAssertEqual(AppModel(config: UITestConfig(), files: FileStore(directory: directory)).selectedMode,
                       GameMode.killer, "the shared model alone would come back in killer mode")

        let app: AppModel = VisionStorage.makeAppModel(config: UITestConfig(),
                                                       files: FileStore(directory: directory))
        XCTAssertEqual(app.selectedMode, GameMode.classic)
        XCTAssertEqual(app.settings.lastMode, GameMode.classic)
        XCTAssertEqual(app.heroStartRequest().mode, GameMode.classic)
        let reopened: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: directory))
        XCTAssertEqual(reopened.settings.lastMode, GameMode.classic, "written to the store")
    }

    /// While the app only hosts these tests its own store is hermetic.
    @MainActor
    func testHostedAppUsesAHermeticStore() {
        XCTAssertTrue(VisionStorage.isHostingTests)
        XCTAssertTrue(VisionStorage.launchConfig().isUITest)
    }

    // MARK: - Helpers

    /// An encoded killer level save (killer 简单 level 2, the `killer-progress` fixture's state).
    @MainActor
    private static func killerLevelSaveData(elapsed: Int = 421) throws -> Data {
        let app: AppModel = VisionTestSupport.hermeticApp()
        let game: GameModel = UITestFixtures.killerProgress(app: app)
        let save: SaveGame = SaveGame(request: game.request, baseSeed: 0, state: game.state,
                                      elapsedSeconds: elapsed, noteMode: false, selectedCell: nil,
                                      assisted: false)
        XCTAssertEqual(SaveSlot.key(for: save.request), SaveSlot.main)
        let data: Data = try SaveCodec.encode(save)
        let decoded: SaveGame = try XCTUnwrap(SaveCodec.decode(data), "the fixture save must be a valid save")
        XCTAssertEqual(decoded.request.mode, GameMode.killer)
        return data
    }

    @MainActor
    private static func classicLevelSaveData() throws -> Data {
        let request: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy,
                                                               level: 12)
        let save: SaveGame = SaveGame(request: request, baseSeed: 0, state: UITestFixtures.classicProgressState(),
                                      elapsedSeconds: 312, noteMode: false, selectedCell: nil, assisted: false)
        return try SaveCodec.encode(save)
    }
}
