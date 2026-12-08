import XCTest
import SudokuCore
@testable import SudokuVision

/// The classic-only rules of PLAN-visionos §7.4 against the shared model: a killer save in the level slot is parked
/// by rename before `AppModel` opens the store (never deleted, never replaced, never resumed, never recorded as
/// abandoned), the infinite slot files are shielded from the shared launch scan, a directory that cannot be made
/// safe is not opened, and `lastMode` is forced to classic.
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

        let launch: VisionLaunch = VisionStorage.makeLaunch(config: UITestConfig(),
                                                            files: FileStore(directory: directory))
        let app: AppModel = launch.app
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
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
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

    // MARK: - Infinite slots and the shared launch scan

    /// Inherited infinite saves under the separate rules of S1a. The excluded slots (a stale killer slot, which the
    /// shared launch scan deletes, and an unreadable killer slot, which it renames) keep their names and bytes in
    /// place. The classic preset slots are preflighted by the preset rules: an eligible 简单 #1 stays live with a
    /// verified original copy; a 中等 #3 below its cursor 5 is parked by exclusive rename. Through launch, a classic
    /// level played beside them, and a relaunch that reuses the copy and restores nothing stale.
    @MainActor
    func testInfiniteSlotsSurviveTheSharedLaunchScan() async throws {
        // What the shared model alone does to this directory.
        let probe: URL = VisionTestSupport.temporaryDirectory()
        let probeFiles: [String: Data] = try VisionStorageTests.seedInfiniteSlots(in: probe)
        XCTAssertEqual(probeFiles.count, 2)
        _ = AppModel(config: UITestConfig(), files: FileStore(directory: probe))
        for name in probeFiles.keys {
            XCTAssertFalse(FileManager.default.fileExists(atPath: probe.appendingPathComponent(name).path),
                           "control: the shared scan deletes or renames " + name)
        }

        let directory: URL = VisionTestSupport.temporaryDirectory()
        let files: [String: Data] = try VisionStorageTests.seedInfiniteSlots(in: directory)
        let easyName: String = VisionSlotNames.presetFileName(Preset.easy)
        let mediumName: String = VisionSlotNames.presetFileName(Preset.medium)
        let easy: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        let medium: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.medium, 3))
        try easy.write(to: directory.appendingPathComponent(easyName))
        try medium.write(to: directory.appendingPathComponent(mediumName))
        let infiniteURL: URL = directory.appendingPathComponent(VisionSlotNames.infiniteFile)
        var progress: InfiniteProgress = try XCTUnwrap(InfiniteProgress.decode(Data(contentsOf: infiniteURL)))
        progress.cursors[VisionSlotNames.streamKey(Preset.medium)] = 5
        try XCTUnwrap(progress.encoded()).write(to: infiniteURL)

        let launch: VisionLaunch = VisionStorage.makeLaunch(config: UITestConfig(),
                                                            files: FileStore(directory: directory))
        let prepared: VisionPreparedStore = launch.storage.prepared
        let app: AppModel = launch.app
        XCTAssertFalse(prepared.isFallback)
        XCTAssertEqual(prepared.protectedSlots, files.keys.sorted(), "the excluded slots are protected in place")
        XCTAssertTrue(prepared.parkedSlots.isEmpty, "a complete migration protects excluded slots in place")
        XCTAssertEqual(prepared.store.directory, directory)
        VisionStorageTests.assertFiles(files, in: directory)
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), easy, "the eligible preset save stays")
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.originalPrefix,
                                                 in: directory).map { $0.1 }, [easy])
        XCTAssertNil(VisionSlotFixtures.read(mediumName, in: directory), "the stale preset save left the live name")
        XCTAssertEqual(VisionSlotFixtures.copies(of: mediumName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [medium])
        XCTAssertTrue(app.slotKeys.contains(SaveSlot.key(for: VisionSlotNames.presetRequest(Preset.easy, index: 1))))

        // A classic level is played and closed beside them.
        let levelOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)
        XCTAssertEqual(VisionPlayPolicy.play(app, storage: launch.storage), VisionPlayAction.start(levelOne))
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        _ = await session.loadTask?.value
        XCTAssertNotNil(session.game)
        store.boardClosed(app: app)
        VisionStorageTests.assertFiles(files, in: directory)
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), easy)

        // The next launch protects the excluded slots again, reuses the preset copy and restores nothing stale.
        let relaunched: VisionLaunch = VisionStorage.makeLaunch(config: UITestConfig(),
                                                                files: FileStore(directory: directory))
        XCTAssertEqual(VisionPlayPolicy.action(for: relaunched.app, storage: relaunched.storage),
                       VisionPlayAction.resume)
        VisionStorageTests.assertFiles(files, in: directory)
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), easy)
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.originalPrefix,
                                                 in: directory).count, 1, "the identical copy is reused")
        XCTAssertNil(VisionSlotFixtures.read(mediumName, in: directory))
        XCTAssertTrue(relaunched.storage.prepared.restored.isEmpty)
        XCTAssertEqual(VisionSlotFixtures.copies(of: mediumName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [medium])
    }

    /// While the v0.1 migration is incomplete the shared model replaces `FileStore.protectedNames` with the legacy
    /// file names. The excluded slots are parked by rename under their existing names; every live preset entry,
    /// an eligible one included, is parked by exclusive rename, the four preset streams are unavailable and no
    /// persistent level attachment is allowed. The legacy level save stays where it is, with a verified copy. Once
    /// the migration completes, the one eligible parked preset save is copied back into its vacant live name.
    @MainActor
    func testInfiniteSlotsAreParkedWhileTheMigrationIsIncomplete() throws {
        let probe: URL = VisionTestSupport.temporaryDirectory()
        let probeFiles: [String: Data] = try VisionStorageTests.seedInfiniteSlots(in: probe)
        try VisionStorageTests.makeMigrationIncomplete(in: probe)
        XCTAssertTrue(StoreMigration.migrate(directory: probe).isIncomplete)
        _ = AppModel(config: UITestConfig(), files: FileStore(directory: probe))
        for name in probeFiles.keys {
            XCTAssertFalse(FileManager.default.fileExists(atPath: probe.appendingPathComponent(name).path),
                           "control: the shared scan deletes or renames " + name)
        }

        let directory: URL = VisionTestSupport.temporaryDirectory()
        let files: [String: Data] = try VisionStorageTests.seedInfiniteSlots(in: directory)
        let easyName: String = VisionSlotNames.presetFileName(Preset.easy)
        let easy: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        try easy.write(to: directory.appendingPathComponent(easyName))
        try VisionStorageTests.makeMigrationIncomplete(in: directory)
        let levelSave: Data = try Data(contentsOf: directory.appendingPathComponent(SaveSlot.mainFileName))
        let now: Date = Date(timeIntervalSince1970: 1_800_000_000)
        let prepared: VisionPreparedStore = VisionStorage.prepareStore(FileStore(directory: directory), now: now)
        XCTAssertFalse(prepared.isFallback)
        XCTAssertTrue(prepared.migrationIncomplete)
        XCTAssertTrue(prepared.protectedSlots.isEmpty)
        XCTAssertEqual(prepared.parkedSlots.count, files.count)
        XCTAssertTrue(VisionStorage.excludedSlotFiles(in: directory).isEmpty)
        XCTAssertTrue(VisionStorage.infiniteSlotFiles(in: directory).isEmpty)
        XCTAssertEqual(prepared.blockedPresets, Set(Preset.allCases))
        for (name, data) in files {
            let parkedName: String = "parked-slot-1800000000-" + name
            XCTAssertTrue(prepared.parkedSlots.contains(parkedName))
            XCTAssertNil(SaveSlot.key(fromFileName: parkedName), "the slot scan ignores a parked file")
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(parkedName)), data)
            XCTAssertFalse(FileManager.default.fileExists(
                atPath: directory.appendingPathComponent(name + StoreMigration.unreadableSuffix).path))
        }
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory), "the eligible preset save is parked too")
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [easy])

        let slots: VisionSlotGuard = VisionSlotGuard(prepared: prepared)
        slots.protectOwnedNames()
        let app: AppModel = AppModel(config: UITestConfig(), files: prepared.store)
        slots.didOpen(app: app)
        VisionStorage.pinClassic(app)
        XCTAssertFalse(slots.levelAttachAllowed)
        XCTAssertEqual(VisionPlayPolicy.action(for: app, storage: slots), VisionPlayAction.nothing)
        XCTAssertEqual(slots.admitInfinite(Preset.easy, app: app), VisionAdmission.refused)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(SaveSlot.mainFileName)), levelSave,
                       "the legacy level save is untouched too")
        XCTAssertEqual(VisionSlotFixtures.copies(of: SaveSlot.mainFileName, prefix: VisionSlotNames.originalPrefix,
                                                 in: directory).map { $0.1 }, [levelSave])

        // The migration can complete (the obstacle is gone): the parked preset save is restored by a copy.
        try FileManager.default.removeItem(at: directory.appendingPathComponent(StoreMigration.backupDirectoryName))
        let later: VisionLaunch = VisionStorage.makeLaunch(config: UITestConfig(),
                                                           files: FileStore(directory: directory))
        XCTAssertFalse(later.storage.prepared.migrationIncomplete)
        XCTAssertEqual(later.storage.prepared.restored, [easyName])
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), easy)
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [easy], "the parked original stays")
        let request: GenerationRequest = VisionSlotNames.presetRequest(Preset.easy, index: 1)
        guard case .resume(let save, let data) = later.storage.admitInfinite(Preset.easy, app: later.app) else {
            return XCTFail("the restored save is admitted as a resume")
        }
        XCTAssertEqual(save.request, request)
        XCTAssertEqual(data, easy)
    }

    /// An infinite slot that cannot be parked while the migration is incomplete: the directory is not opened.
    @MainActor
    func testFailedSlotParkNeverOpensTheDirectory() throws {
        struct Refused: Error {}
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let files: [String: Data] = try VisionStorageTests.seedInfiniteSlots(in: directory)
        try VisionStorageTests.makeMigrationIncomplete(in: directory)
        let prepared: VisionPreparedStore = VisionStorage.prepareStore(
            FileStore(directory: directory), move: { (_: URL, _: URL) throws -> Void in throw Refused() })
        XCTAssertTrue(prepared.isFallback)
        XCTAssertNotEqual(prepared.store.directory, directory)
        let app: AppModel = AppModel(config: UITestConfig(), files: prepared.store)
        VisionStorage.pinClassic(app)
        VisionStorageTests.assertFiles(files, in: directory)
    }

    // MARK: - A killer level save that cannot be parked

    /// The move of a killer `current.json` fails: nothing is deleted, and the shared model is not opened on the
    /// directory (it would read the killer game as the current one; a classic level would then overwrite it and
    /// record it as abandoned). The session runs on a temporary store and the directory stays byte for byte.
    @MainActor
    func testFailedParkOfKillerLevelSaveNeverOpensTheDirectory() async throws {
        struct Refused: Error {}
        let refuse: (URL, URL) throws -> Void = { (_: URL, _: URL) throws -> Void in throw Refused() }
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let data: Data = try VisionStorageTests.killerLevelSaveData()
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        try data.write(to: slotFile)

        XCTAssertEqual(VisionStorage.parkKillerLevelSlot(in: directory, move: refuse), VisionParkOutcome.failed)
        XCTAssertEqual(try Data(contentsOf: slotFile), data)

        let prepared: VisionPreparedStore = VisionStorage.prepareStore(FileStore(directory: directory),
                                                                       move: refuse)
        XCTAssertTrue(prepared.isFallback)
        XCTAssertNil(prepared.parkedLevelSave)
        XCTAssertNotEqual(prepared.store.directory, directory)

        // A whole classic game on the fallback store: started, played, closed.
        let launch: VisionLaunch = VisionStorage.makeLaunch(config: UITestConfig(),
                                                            files: FileStore(directory: directory), move: refuse)
        XCTAssertTrue(launch.storage.prepared.isFallback)
        let app: AppModel = launch.app
        XCTAssertNil(app.mainRequest, "the killer game is not the current game of this session")
        let levelOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)
        XCTAssertEqual(VisionPlayPolicy.play(app), VisionPlayAction.start(levelOne))
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        _ = await session.loadTask?.value
        XCTAssertNotNil(session.game)
        store.boardClosed(app: app)
        XCTAssertTrue(app.history.log.records.isEmpty)

        XCTAssertEqual(try Data(contentsOf: slotFile), data, "the killer save is byte for byte where it was")
        let names: [String] = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(names, [SaveSlot.mainFileName], "nothing was added, renamed or removed")

        // Once the move works again the save is parked as usual.
        let later: VisionPreparedStore = VisionStorage.prepareStore(FileStore(directory: directory))
        XCTAssertFalse(later.isFallback)
        let parkedName: String = try XCTUnwrap(later.parkedLevelSave)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(parkedName)), data)
    }

    // MARK: - Legacy random save in the level slot

    /// An inherited v0.1 store: only `current.json`, a classic random game (schema 1). The shared model alone keeps
    /// it in the level slot, where the slice can neither show it nor start a level. Parked before the model opens,
    /// it keeps its bytes, the hub starts classic level 1, and no `abandoned` record is written for it although
    /// it was played for more than the 60 s such a record needs.
    @MainActor
    func testLegacyRandomSaveIsParkedAndALevelStarts() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let data: Data = try VisionStorageTests.legacyRandomSaveData()
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        try data.write(to: slotFile)

        // Control: what the shared model alone leaves the hub with.
        let probe: URL = VisionTestSupport.temporaryDirectory()
        try data.write(to: probe.appendingPathComponent(SaveSlot.mainFileName))
        let unprotected: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: probe))
        XCTAssertTrue(unprotected.slotKeys.contains(SaveSlot.main))
        XCTAssertEqual(VisionPlayPolicy.action(for: unprotected), VisionPlayAction.nothing)

        let launch: VisionLaunch = VisionStorage.makeLaunch(config: UITestConfig(),
                                                            files: FileStore(directory: directory))
        let app: AppModel = launch.app
        let parked: [String] = VisionStorage.parkedLegacyFiles(in: directory)
        XCTAssertEqual(parked.count, 1)
        let parkedName: String = try XCTUnwrap(parked.first)
        XCTAssertNil(SaveSlot.key(fromFileName: parkedName), "the slot scan ignores a parked file")
        XCTAssertTrue(VisionStorage.parkedFiles(in: directory).isEmpty, "a distinct name, not the killer one")
        XCTAssertTrue(VisionStorage.parkedSlotFiles(in: directory).isEmpty)
        let parkedFile: URL = directory.appendingPathComponent(parkedName)
        XCTAssertEqual(try Data(contentsOf: parkedFile), data, "the bytes are untouched")
        XCTAssertFalse(FileManager.default.fileExists(atPath: slotFile.path))
        XCTAssertFalse(app.slotKeys.contains(SaveSlot.main))
        XCTAssertNil(app.mainRequest)
        XCTAssertNil(app.recent)

        let levelOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)
        let request: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy,
                                                               level: 1)
        XCTAssertEqual(VisionPlayPolicy.action(for: app), VisionPlayAction.start(levelOne))
        XCTAssertEqual(VisionPlayPolicy.play(app), VisionPlayAction.start(levelOne))
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        _ = await session.loadTask?.value
        XCTAssertEqual(session.game?.request, request)
        XCTAssertEqual(app.mainRequest, request)
        XCTAssertTrue(app.history.log.records.isEmpty, "no abandoned record for the parked game")
        XCTAssertEqual(try Data(contentsOf: parkedFile), data)

        // The next launch resumes the level and parks nothing more.
        store.boardClosed(app: app)
        let relaunched: AppModel = VisionStorage.makeAppModel(config: UITestConfig(),
                                                              files: FileStore(directory: directory))
        XCTAssertEqual(relaunched.mainRequest, request)
        XCTAssertEqual(VisionPlayPolicy.action(for: relaunched), VisionPlayAction.resume)
        XCTAssertEqual(VisionStorage.parkedLegacyFiles(in: directory), parked)
        XCTAssertEqual(try Data(contentsOf: parkedFile), data)
        XCTAssertTrue(relaunched.history.log.records.isEmpty)
    }

    /// Only a random save is parked by this step, and never over an existing parked file.
    @MainActor
    func testLegacyParkLeavesOtherSavesAndNeverReplaces() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        let nothing: VisionParkOutcome = VisionParkOutcome.nothingToPark
        XCTAssertEqual(VisionStorage.parkLegacyRandomLevelSlot(in: directory), nothing, "no file")
        let classic: Data = try VisionStorageTests.classicLevelSaveData()
        let killer: Data = try VisionStorageTests.killerLevelSaveData()
        let others: [Data] = [classic, killer, Data("not json".utf8)]
        for other in others {
            try other.write(to: slotFile)
            XCTAssertEqual(VisionStorage.parkLegacyRandomLevelSlot(in: directory), nothing)
            XCTAssertEqual(try Data(contentsOf: slotFile), other)
        }
        XCTAssertTrue(VisionStorage.parkedLegacyFiles(in: directory).isEmpty)

        let now: Date = Date(timeIntervalSince1970: 1_800_000_000)
        let first: Data = try VisionStorageTests.legacyRandomSaveData()
        try first.write(to: slotFile)
        XCTAssertEqual(VisionStorage.parkLegacyRandomLevelSlot(in: directory, now: now),
                       VisionParkOutcome.parked("parked-legacy-current-1800000000.json"))
        let second: Data = try VisionStorageTests.legacyRandomSaveData(elapsed: 999)
        XCTAssertNotEqual(first, second)
        try second.write(to: slotFile)
        XCTAssertEqual(VisionStorage.parkLegacyRandomLevelSlot(in: directory, now: now),
                       VisionParkOutcome.parked("parked-legacy-current-1800000000-1.json"))
        let names: [String] = VisionStorage.parkedLegacyFiles(in: directory)
        XCTAssertEqual(names.count, 2)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(names[0])), second)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(names[1])), first)
    }

    /// The move fails: the directory is not opened (the existing rule for a killer save). The random save stays
    /// byte for byte where it was, and the session on the temporary store still offers classic level 1.
    @MainActor
    func testFailedParkOfLegacyRandomSaveNeverOpensTheDirectory() throws {
        struct Refused: Error {}
        let refuse: (URL, URL) throws -> Void = { (_: URL, _: URL) throws -> Void in throw Refused() }
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let data: Data = try VisionStorageTests.legacyRandomSaveData()
        let slotFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        try data.write(to: slotFile)

        XCTAssertEqual(VisionStorage.parkLegacyRandomLevelSlot(in: directory, move: refuse),
                       VisionParkOutcome.failed)
        let prepared: VisionPreparedStore = VisionStorage.prepareStore(FileStore(directory: directory),
                                                                       move: refuse)
        XCTAssertTrue(prepared.isFallback)
        XCTAssertNil(prepared.parkedLegacySave)
        XCTAssertNotEqual(prepared.store.directory, directory)
        let app: AppModel = AppModel(config: UITestConfig(), files: prepared.store)
        VisionStorage.pinClassic(app)
        let levelOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)
        XCTAssertEqual(VisionPlayPolicy.play(app), VisionPlayAction.start(levelOne))
        XCTAssertTrue(app.history.log.records.isEmpty)

        XCTAssertEqual(try Data(contentsOf: slotFile), data)
        let names: [String] = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(names, [SaveSlot.mainFileName], "nothing was added, renamed or removed")

        let later: VisionPreparedStore = VisionStorage.prepareStore(FileStore(directory: directory))
        XCTAssertFalse(later.isFallback)
        let parkedName: String = try XCTUnwrap(later.parkedLegacySave)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(parkedName)), data)
    }

    /// Whatever sits in the level slot that is not a classic level, the hub offers classic level 1 after the store
    /// was prepared and opened, and the file's bytes are still in the directory under some name.
    @MainActor
    func testHubOffersALevelWhateverIsInTheLevelSlot() throws {
        let easy: Difficulty = Difficulty.preset(Preset.easy)
        let stream: GenerationRequest = GenerationRequest(mode: GameMode.classic, difficulty: easy,
                                                          source: SeedSource.infinite(2))
        let misplaced: SaveGame = SaveGame(request: stream, baseSeed: 0,
                                           state: UITestFixtures.classicProgressState(), elapsedSeconds: 312,
                                           noteMode: false, selectedCell: nil, assisted: false)
        let newerLevel: String = #"{"schemaVersion":99,"request":{"mode":"classic","source":{"kind":"level","level":3}}}"#
        let newerRandom: String = #"{"schemaVersion":99,"request":{"mode":"classic","source":{"kind":"random","seed":"1f"}}}"#
        var cases: [(String, Data)] = []
        cases.append(("killer level", try VisionStorageTests.killerLevelSaveData()))
        cases.append(("legacy random", try VisionStorageTests.legacyRandomSaveData()))
        cases.append(("infinite save in the level slot", try SaveCodec.encode(misplaced)))
        cases.append(("not json", Data("not a save".utf8)))
        cases.append(("newer classic level", Data(newerLevel.utf8)))
        cases.append(("newer random", Data(newerRandom.utf8)))
        cases.append(("empty file", Data()))
        let levelOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)

        for (label, data) in cases {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            try data.write(to: directory.appendingPathComponent(SaveSlot.mainFileName))
            let app: AppModel = VisionStorage.makeAppModel(config: UITestConfig(),
                                                           files: FileStore(directory: directory))
            XCTAssertEqual(VisionPlayPolicy.action(for: app), VisionPlayAction.start(levelOne), label)
            XCTAssertFalse(app.slotKeys.contains(SaveSlot.main), label)
            if !data.isEmpty {
                XCTAssertTrue(VisionStorageTests.holds(data, in: directory), label)
            }
        }

        // And a classic level there is resumed.
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let level: Data = try VisionStorageTests.classicLevelSaveData()
        try level.write(to: directory.appendingPathComponent(SaveSlot.mainFileName))
        let app: AppModel = VisionStorage.makeAppModel(config: UITestConfig(),
                                                       files: FileStore(directory: directory))
        XCTAssertEqual(VisionPlayPolicy.action(for: app), VisionPlayAction.resume)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(SaveSlot.mainFileName)), level)
    }

    // MARK: - Helpers

    /// Some file directly in `directory` has exactly the bytes `data`.
    private static func holds(_ data: Data, in directory: URL) -> Bool {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names {
            let found: Data? = try? Data(contentsOf: directory.appendingPathComponent(name))
            if found == data {
                return true
            }
        }
        return false
    }

    /// A classic random game as v0.1 wrote it: schema 1, no `assisted` flag, played for longer than an `abandoned`
    /// record needs. The shared codec reads it and its slot is the level slot.
    @MainActor
    private static func legacyRandomSaveData(elapsed: Int = 312) throws -> Data {
        let request: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                           difficulty: Difficulty.preset(Preset.easy),
                                                           source: SeedSource.random(0x1F2E_3D4C))
        var save: SaveGame = SaveGame(request: request, baseSeed: 0x1F2E_3D4C,
                                      state: UITestFixtures.classicProgressState(), elapsedSeconds: elapsed,
                                      noteMode: false, selectedCell: nil, assisted: false, startedAt: nil,
                                      schemaVersion: 1)
        save.assisted = nil
        let data: Data = try SaveCodec.encode(save)
        let decoded: SaveGame = try XCTUnwrap(SaveCodec.decode(data), "the fixture must be a valid save")
        XCTAssertEqual(decoded.request, request)
        XCTAssertNil(decoded.assisted)
        XCTAssertEqual(SaveSlot.key(for: decoded.request), SaveSlot.main)
        XCTAssertGreaterThanOrEqual(decoded.elapsedSeconds, HistoryLog.abandonMinimumSeconds)
        return data
    }

    /// A store directory as the iPad build could leave it (migration complete): killer 简单 infinite puzzle 1 was
    /// skipped while its slot file is still on disk (a stale save), and a second killer slot file is unreadable.
    /// Returns the two slot files' names and bytes.
    @MainActor
    private static func seedInfiniteSlots(in directory: URL) throws -> [String: Data] {
        let ios: AppModel = AppModel(config: UITestConfig(), files: FileStore(directory: directory))
        let easy: Difficulty = Difficulty.preset(Preset.easy)
        let stream: GenerationRequest = GenerationRequest(mode: GameMode.killer, difficulty: easy,
                                                          source: SeedSource.infinite(1))
        ios.infinite.recordSkipped(mode: GameMode.killer, difficulty: easy, index: 1)
        XCTAssertTrue(ios.infinite.lastWriteSucceeded)
        XCTAssertTrue(ios.infinite.isStale(stream))
        let game: GameModel = UITestFixtures.killerProgress(app: ios)
        let save: SaveGame = SaveGame(request: stream, baseSeed: 0, state: game.state, elapsedSeconds: 421,
                                      noteMode: false, selectedCell: nil, assisted: false)
        let staleData: Data = try SaveCodec.encode(save)
        XCTAssertNotNil(SaveCodec.decode(staleData))
        let staleName: String = SaveSlot.fileName(SaveSlot.key(for: stream))
        let brokenName: String = "save-inf-killer-broken.json"
        XCTAssertNotNil(SaveSlot.key(fromFileName: brokenName))
        let brokenData: Data = Data("not a save".utf8)
        try staleData.write(to: directory.appendingPathComponent(staleName))
        try brokenData.write(to: directory.appendingPathComponent(brokenName))
        return [staleName: staleData, brokenName: brokenData]
    }

    /// Turns `directory` into a store whose v0.1 migration cannot complete: no `store.json`, a legacy level save
    /// (classic, older than every other file), and `backup-v1` as an ordinary file.
    @MainActor
    private static func makeMigrationIncomplete(in directory: URL) throws {
        let marker: URL = directory.appendingPathComponent(StoreMigration.infoFileName)
        if FileManager.default.fileExists(atPath: marker.path) {
            try FileManager.default.removeItem(at: marker)
        }
        let backup: URL = directory.appendingPathComponent(StoreMigration.backupDirectoryName)
        try Data("not a directory".utf8).write(to: backup)
        let level: Data = try classicLevelSaveData()
        let levelFile: URL = directory.appendingPathComponent(SaveSlot.mainFileName)
        try level.write(to: levelFile)
        // Older than the infinite slots: the shared scan reads slot files newest first and stops at the first
        // valid one, so it reaches the infinite slots only when they are newer than the level save.
        let old: Date = Date(timeIntervalSince1970: 1_500_000_000)
        try FileManager.default.setAttributes([FileAttributeKey.modificationDate: old], ofItemAtPath: levelFile.path)
    }

    /// Every file of `files` is in `directory` under its name with its bytes, and none was quarantined.
    private static func assertFiles(_ files: [String: Data], in directory: URL,
                                    file: StaticString = #filePath, line: UInt = #line) {
        for (name, data) in files {
            let found: Data? = try? Data(contentsOf: directory.appendingPathComponent(name))
            XCTAssertEqual(found, data, name, file: file, line: line)
            let quarantined: URL = directory.appendingPathComponent(name + StoreMigration.unreadableSuffix)
            XCTAssertFalse(FileManager.default.fileExists(atPath: quarantined.path), name, file: file, line: line)
        }
    }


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
