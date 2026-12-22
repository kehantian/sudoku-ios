import XCTest
import SudokuCore
@testable import Sudoku

/// Y2 redesign slice Y3a (plan §11 "Y3a - local side", invariants S3, S4, S8, §6): what the app reads for a sync pass
/// (`AppModel.syncLocal`), how it applies a plan (`AppModel.apply`), verified backups (`FileStore.backUp`), the
/// stamps it writes, and the session write-failure latch. Hermetic `AppModel`s on temporary `FileStore`s; no sync
/// store is involved (sync stays inert in production until Y3b / Y4).
final class SyncLocalTests: XCTestCase {

    // MARK: - Fixtures

    private static let medium: Difficulty = Difficulty.preset(Preset.medium)

    @MainActor
    private static func makeModel(files: FileStore) -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config, files: files)
    }

    /// A temporary store that is removed (after restoring write permission) when the test ends.
    private func makeStore() -> FileStore {
        let store: FileStore = FileStore.temporary()
        let directory: URL = store.directory
        addTeardownBlock {
            SyncLocalTests.setPermissions(0o755, of: directory)
            SyncLocalTests.setPermissions(0o755,
                                          of: directory.appendingPathComponent(FileStore.syncReplacedDirectory))
            try? FileManager.default.removeItem(at: directory)
        }
        return store
    }

    private static func setPermissions(_ mode: Int, of url: URL) {
        try? FileManager.default.setAttributes([FileAttributeKey.posixPermissions: NSNumber(value: mode)],
                                               ofItemAtPath: url.path)
    }

    private static func levelRequest(_ level: Int) -> GenerationRequest {
        return GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy),
                                 source: SeedSource.level(level))
    }

    private static func infiniteRequest(_ index: Int) -> GenerationRequest {
        return GenerationRequest(mode: GameMode.classic, difficulty: SyncLocalTests.medium,
                                 source: SeedSource.infinite(index))
    }

    private static var infiniteSlot: String {
        return SaveSlot.key(for: SyncLocalTests.infiniteRequest(1))
    }

    @MainActor
    private static func save(_ request: GenerationRequest, updatedAt: Int? = nil) -> SaveGame {
        return SaveGame(request: request, baseSeed: 0, state: UITestFixtures.classicProgressState(),
                        elapsedSeconds: 312, noteMode: false, selectedCell: nil, assisted: false,
                        startedAt: 1_700_000_000, updatedAt: updatedAt)
    }

    private static func record(_ request: GenerationRequest, endedAt: Int, seq: Int = 0) -> HistoryRecord {
        return HistoryRecord(seq: seq, outcome: HistoryOutcome.completed, request: request,
                             baseSeedHex: SaveGame.hex(0), startedAt: 1_700_000_000, endedAt: endedAt, seconds: 300,
                             mistakes: 0, hints: 0, assisted: false, errorHints: true, newBest: false, streak: nil)
    }

    private static func document(_ content: SyncContent, tag: UInt8 = 1) throws -> SyncDocument {
        let payload: Data = try XCTUnwrap(SyncDocuments.encode(content))
        return SyncDocument(key: content.key, payload: payload, schema: SyncDocuments.currentSchema, tag: Data([tag]))
    }

    private static func infiniteProgress(cursor: Int) -> InfiniteProgress {
        var progress = InfiniteProgress()
        progress.cursors[InfiniteProgress.streamKey(mode: GameMode.classic, difficulty: SyncLocalTests.medium)] = cursor
        return progress
    }

    private static func replacedCopy(_ store: FileStore, _ name: String) -> Data? {
        let url: URL = store.directory.appendingPathComponent(FileStore.syncReplacedDirectory)
            .appendingPathComponent(name)
        return try? Data(contentsOf: url)
    }

    /// A plan touching every step: the main slot is replaced by a server save, the infinite slot retired, and all
    /// three stores rewritten.
    @MainActor
    private static func fullPlan() -> SyncPlan {
        var progress = LevelProgress()
        progress.records[LevelProgress.key(mode: GameMode.classic, preset: Preset.easy, level: 1)] =
            LevelRecord(completed: true, bestSeconds: 300, hints: 0)
        let incoming: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(5), updatedAt: 1_700_000_900)
        return SyncPlan(progress: progress, infinite: SyncLocalTests.infiniteProgress(cursor: 2),
                        history: [SyncLocalTests.record(SyncLocalTests.levelRequest(1), endedAt: 1_700_000_400,
                                                        seq: 1)],
                        writeSaves: [SaveSlot.main: incoming],
                        backUpSlots: [SyncLocalTests.infiniteSlot, SaveSlot.main],
                        retireSlots: [SyncLocalTests.infiniteSlot])
    }

    // MARK: - apply order (§11 Y3a)

    @MainActor
    func testApplyRunsInTheFixedOrder() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        app.storeSave(SyncLocalTests.save(SyncLocalTests.levelRequest(3)), refreshRecent: true, now: 1_700_000_100)
        app.storeSave(SyncLocalTests.save(SyncLocalTests.infiniteRequest(1)), refreshRecent: true, now: 1_700_000_200)
        let mainBefore: Data = try XCTUnwrap(store.read(SaveSlot.mainFileName))
        let infiniteName: String = SaveSlot.fileName(SyncLocalTests.infiniteSlot)
        let infiniteBefore: Data = try XCTUnwrap(store.read(infiniteName))
        let plan: SyncPlan = SyncLocalTests.fullPlan()

        store.logsOperations = true
        try app.apply(plan)

        let replaced: String = FileStore.syncReplacedDirectory + "/"
        XCTAssertEqual(store.operationLog, [
            "backup " + replaced + infiniteName,
            "backup " + replaced + SaveSlot.mainFileName,
            "delete " + infiniteName,
            "write " + SaveSlot.mainFileName,
            "write infinite.json",
            "write progress.json",
            "write history.json",
        ])
        // Verified copies of both replaced files.
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, SaveSlot.mainFileName), mainBefore)
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, infiniteName), infiniteBefore)
        XCTAssertFalse(store.exists(infiniteName))
        // Memory follows: slot keys, cache, main request, recent.
        XCTAssertEqual(app.slotKeys, [SaveSlot.main])
        XCTAssertEqual(app.mainRequest, SyncLocalTests.levelRequest(5))
        XCTAssertEqual(app.recent?.slot, SaveSlot.main)
        XCTAssertEqual(app.recent?.request, SyncLocalTests.levelRequest(5))
        XCTAssertEqual(app.loadSave(SaveSlot.main), plan.writeSaves[SaveSlot.main])
        XCTAssertFalse(app.hasSave(mode: GameMode.classic, difficulty: SyncLocalTests.medium))
        XCTAssertEqual(app.infinite.cursor(mode: GameMode.classic, difficulty: SyncLocalTests.medium), 2)
        XCTAssertEqual(app.progress.progress, plan.progress)
        XCTAssertEqual(app.history.log.records, plan.history)
        XCTAssertFalse(app.sessionWriteFailed)
    }

    /// Review-2 note 3: a slot in both `retireSlots` and `writeSaves` (the planner never emits this, but `apply` must
    /// not lose the new save) ends with the new save.
    @MainActor
    func testRetireRunsBeforeWriteForTheSameSlot() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        app.storeSave(SyncLocalTests.save(SyncLocalTests.levelRequest(3)), refreshRecent: true, now: 1_700_000_100)
        let incoming: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(4), updatedAt: 1_700_000_900)
        try app.apply(SyncPlan(writeSaves: [SaveSlot.main: incoming], backUpSlots: [SaveSlot.main],
                               retireSlots: [SaveSlot.main]))
        XCTAssertTrue(store.exists(SaveSlot.mainFileName))
        XCTAssertEqual(app.mainRequest, incoming.request)
        let reopened: AppModel = SyncLocalTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertEqual(reopened.loadSave(SaveSlot.main), incoming)
    }

    @MainActor
    func testBackupFailureAbortsBeforeAnySlotWrite() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        app.storeSave(SyncLocalTests.save(SyncLocalTests.levelRequest(3)), refreshRecent: true, now: 1_700_000_100)
        app.storeSave(SyncLocalTests.save(SyncLocalTests.infiniteRequest(1)), refreshRecent: true, now: 1_700_000_200)
        // `sync-replaced` is an ordinary file: no copy can be made there.
        XCTAssertTrue(store.write(Data("x".utf8), to: FileStore.syncReplacedDirectory))
        let infiniteName: String = SaveSlot.fileName(SyncLocalTests.infiniteSlot)
        let before: [String: Data?] = [
            SaveSlot.mainFileName: store.read(SaveSlot.mainFileName), infiniteName: store.read(infiniteName),
            "infinite.json": store.read("infinite.json"), "progress.json": store.read("progress.json"),
            "history.json": store.read("history.json"),
        ]
        let slotKeys: Set<String> = app.slotKeys
        let mainRequest: GenerationRequest? = app.mainRequest

        store.logsOperations = true
        XCTAssertThrowsError(try app.apply(SyncLocalTests.fullPlan())) { (error: Error) in
            XCTAssertEqual(error as? SyncApplyError, SyncApplyError.backupFailed(slot: SyncLocalTests.infiniteSlot))
        }
        XCTAssertEqual(store.operationLog, [])
        for (name, data) in before {
            XCTAssertEqual(store.read(name), data, name)
        }
        XCTAssertEqual(app.slotKeys, slotKeys)
        XCTAssertEqual(app.mainRequest, mainRequest)
        XCTAssertEqual(app.infinite.cursor(mode: GameMode.classic, difficulty: SyncLocalTests.medium), 1)
        XCTAssertEqual(app.progress.records, [:])
    }

    // MARK: - FileStore.backUp (S4)

    func testBackupReplacementKeepsThePriorCopyWhenTheCopyFails() throws {
        let store: FileStore = makeStore()
        let name = "slot.json"
        XCTAssertTrue(store.write(Data("first".utf8), to: name))
        XCTAssertTrue(store.backUp(name, toSubdirectory: FileStore.syncReplacedDirectory))
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, name), Data("first".utf8))
        // Newest wins.
        XCTAssertTrue(store.write(Data("second".utf8), to: name))
        XCTAssertTrue(store.backUp(name, toSubdirectory: FileStore.syncReplacedDirectory))
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, name), Data("second".utf8))
        // A missing source copies nothing and keeps the copy.
        XCTAssertFalse(store.backUp("absent.json", toSubdirectory: FileStore.syncReplacedDirectory))
        // The copy itself fails (the folder is read-only): the earlier copy is untouched.
        XCTAssertTrue(store.write(Data("third".utf8), to: name))
        let folder: URL = store.directory.appendingPathComponent(FileStore.syncReplacedDirectory)
        SyncLocalTests.setPermissions(0o555, of: folder)
        defer { SyncLocalTests.setPermissions(0o755, of: folder) }
        try XCTSkipIf(FileManager.default.isWritableFile(atPath: folder.path),
                      "file permissions are not enforced for this process")
        XCTAssertFalse(store.backUp(name, toSubdirectory: FileStore.syncReplacedDirectory))
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, name), Data("second".utf8))
        SyncLocalTests.setPermissions(0o755, of: folder)
        XCTAssertTrue(store.backUp(name, toSubdirectory: FileStore.syncReplacedDirectory))
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, name), Data("third".utf8))
    }

    // MARK: - Relaunch

    @MainActor
    func testRelaunchReadsBackWhatApplyWrote() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        var serverProgress = LevelProgress()
        serverProgress.records[LevelProgress.key(mode: GameMode.classic, preset: Preset.easy, level: 1)] =
            LevelRecord(completed: true, bestSeconds: 280, hints: 0)
        serverProgress.records[LevelProgress.key(mode: GameMode.classic, preset: Preset.easy, level: 2)] =
            LevelRecord(completed: true, bestSeconds: 333, hints: 1)
        let serverInfinite: InfiniteProgress = SyncLocalTests.infiniteProgress(cursor: 5)
        let serverHistory: [HistoryRecord] = [SyncLocalTests.record(SyncLocalTests.levelRequest(1),
                                                                    endedAt: 1_700_000_400)]
        let serverSave: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(5), updatedAt: 1_700_000_900)
        let server: [SyncDocument] = [
            try SyncLocalTests.document(SyncContent.progress(serverProgress)),
            try SyncLocalTests.document(SyncContent.infinite(serverInfinite)),
            try SyncLocalTests.document(SyncContent.history(serverHistory)),
            try SyncLocalTests.document(SyncContent.save(slot: SaveSlot.main,
                                                         SyncedSave(syncing: serverSave, fallbackUpdatedAt: 0))),
        ]
        let plan: SyncPlan = SyncPlanner.plan(local: app.syncLocal(), server: server)
        XCTAssertEqual(plan.skipped, [:])
        XCTAssertEqual(plan.uploads, [])
        try app.apply(plan)

        let reopened: AppModel = SyncLocalTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertEqual(reopened.progress.progress, serverProgress)
        XCTAssertEqual(reopened.infinite.progress, serverInfinite)
        XCTAssertEqual(reopened.history.log.records.map { (r: HistoryRecord) -> HistorySyncID in r.syncID },
                       serverHistory.map { (r: HistoryRecord) -> HistorySyncID in r.syncID })
        XCTAssertEqual(reopened.history.log.records, plan.history)
        XCTAssertEqual(reopened.mainRequest, serverSave.request)
        XCTAssertEqual(reopened.loadSave(SaveSlot.main)?.updatedAt, 1_700_000_900)
        // Quiet: one more pass against the same server changes and uploads nothing.
        let again: SyncPlan = SyncPlanner.plan(local: reopened.syncLocal(), server: server)
        XCTAssertFalse(again.changesLocalData)
        XCTAssertEqual(again.uploads, [])
        XCTAssertEqual(again.skipped, [:])
    }

    // MARK: - Unreadable local data (S3)

    @MainActor
    func testPartialInfiniteFileIsUnreadableUntilRewritten() throws {
        let store: FileStore = makeStore()
        let partial = #"{"cursors":{"classic/medium":3},"schemaVersion":1,"stats":{"classic/medium":5}}"#
        XCTAssertTrue(store.write(Data(partial.utf8), to: "infinite.json"))
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        // The tolerant reader kept the cursor, but not everything.
        XCTAssertEqual(app.infinite.cursor(mode: GameMode.classic, difficulty: SyncLocalTests.medium), 3)
        XCTAssertFalse(app.infinite.isFullyRead)
        let local: SyncLocal = app.syncLocal()
        XCTAssertEqual(local.infinite, SyncLocalDoc<InfiniteProgress>.unreadable)
        XCTAssertEqual(local.progress, SyncLocalDoc<LevelProgress>.value(LevelProgress()))
        let server: [SyncDocument] = [try SyncLocalTests.document(
            SyncContent.infinite(SyncLocalTests.infiniteProgress(cursor: 9)))]
        let plan: SyncPlan = SyncPlanner.plan(local: local, server: server)
        XCTAssertEqual(plan.skipped[SyncDocuments.infiniteKey], SyncSkip.unreadableLocal)
        XCTAssertNil(plan.infinite)
        XCTAssertEqual(store.read("infinite.json"), Data(partial.utf8))
        // Once the app rewrote the file it holds exactly the progress in memory.
        app.infinite.recordSkipped(mode: GameMode.classic, difficulty: SyncLocalTests.medium, index: 3)
        XCTAssertTrue(app.infinite.isFullyRead)
        XCTAssertEqual(app.syncLocal().infinite, SyncLocalDoc<InfiniteProgress>.value(app.infinite.progress))
    }

    @MainActor
    func testHistoryWithSkippedRecordsIsUnreadableUntilBackedUpAndRewritten() throws {
        let store: FileStore = makeStore()
        let original: Data = try SyncLocalTests.historyFileWithOneBadRecord()
        XCTAssertTrue(store.write(original, to: "history.json"))
        // An earlier backup of another file is kept.
        let backupFolder: URL = store.directory.appendingPathComponent("backup-history")
        try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
        try Data("older".utf8).write(to: backupFolder.appendingPathComponent("history.json"))

        let app: AppModel = SyncLocalTests.makeModel(files: store)
        XCTAssertEqual(app.history.log.droppedOnDecode, 1)
        XCTAssertFalse(app.history.isFullyRead)
        XCTAssertEqual(app.syncLocal().history, SyncLocalDoc<[HistoryRecord]>.unreadable)

        XCTAssertTrue(app.history.append(SyncLocalTests.record(SyncLocalTests.levelRequest(2), endedAt: 1_700_000_800)))
        XCTAssertEqual(try Data(contentsOf: backupFolder.appendingPathComponent("history.json")), Data("older".utf8))
        XCTAssertEqual(try Data(contentsOf: backupFolder.appendingPathComponent("history-2.json")), original)
        XCTAssertTrue(app.history.isFullyRead)
        XCTAssertEqual(app.history.log.droppedOnDecode, 0)
        XCTAssertEqual(app.syncLocal().history, SyncLocalDoc<[HistoryRecord]>.value(app.history.log.records))
        XCTAssertEqual(app.history.log.records.count, 2)
        XCTAssertFalse(app.sessionWriteFailed)
    }

    @MainActor
    func testHistoryBackupFailureRefusesTheRewrite() throws {
        let store: FileStore = makeStore()
        let original: Data = try SyncLocalTests.historyFileWithOneBadRecord()
        XCTAssertTrue(store.write(original, to: "history.json"))
        // `backup-history` is an ordinary file: the backup cannot be made.
        XCTAssertTrue(store.write(Data("x".utf8), to: "backup-history"))
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        XCTAssertFalse(app.history.append(SyncLocalTests.record(SyncLocalTests.levelRequest(2),
                                                                endedAt: 1_700_000_800)))
        XCTAssertEqual(store.read("history.json"), original)
        XCTAssertFalse(app.history.lastWriteSucceeded)
        XCTAssertEqual(app.syncLocal().history, SyncLocalDoc<[HistoryRecord]>.unreadable)
        XCTAssertTrue(app.sessionWriteFailed)
    }

    /// `{"records":[42,<one good record>],"schemaVersion":1}`: the reader skips the first element.
    private static func historyFileWithOneBadRecord() throws -> Data {
        var log = HistoryLog()
        log.append(SyncLocalTests.record(SyncLocalTests.levelRequest(1), endedAt: 1_700_000_400))
        let good: String = String(decoding: try XCTUnwrap(log.encoded()), as: UTF8.self)
        XCTAssertTrue(good.hasPrefix(#"{"records":["#))
        return Data(good.replacingOccurrences(of: #"{"records":["#, with: #"{"records":[42,"#).utf8)
    }

    /// A custom minefield stream is restored from its mf- file. The level slot is checked at launch even when
    /// the stream is newer, and a broken level file cannot supply a level ring or displace Continue.
    @MainActor
    func testMinefieldCustomStreamAndCorruptLevelAtLaunch() throws {
        let store = makeStore()
        let app = SyncLocalTests.makeModel(files: store)
        let garbage = Data("bad level".utf8)
        XCTAssertTrue(store.write(garbage, to: "mf-mine.json"))
        let custom = MinefieldCustom(mines: 2, clues: 24, maxTechnique: 1)
        let request = GenerationRequest(mode: .minefield, difficulty: .customMinefield(custom), source: .infinite(1))
        app.startCustomInfinite(mode: .minefield, classic: ClassicCustom(), killer: KillerCustom(), minefield: custom)
        XCTAssertEqual(app.path, [Route.game(.generate(request))])
        let save = SaveGame(request: request, baseSeed: 1, state: UITestFixtures.mineProgressState(), elapsedSeconds: 186)
        app.storeSave(save, refreshRecent: true)
        let slot = "inf-minefield-custom-n2-c24-t1"
        XCTAssertTrue(store.exists("mf-" + slot + ".json"))

        let reopened = SyncLocalTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertEqual(reopened.settings.minefieldCustom, custom)
        XCTAssertEqual(reopened.slotKeys, [slot])
        XCTAssertNil(reopened.mineRequest)
        XCTAssertFalse(store.exists("mf-mine.json"))
        XCTAssertEqual(store.read("mf-mine.json" + StoreMigration.unreadableSuffix), garbage)
        let recent = try XCTUnwrap(reopened.recent)
        XCTAssertEqual(recent.slot, slot)
        XCTAssertEqual(recent.progress, 6.0 / 18.0, accuracy: 1e-12)
        reopened.startCustomInfinite(mode: .minefield, classic: ClassicCustom(), killer: KillerCustom())
        XCTAssertEqual(reopened.path, [Route.game(.resume(slot))])
    }

    /// Non-empty store and slot files that fail to decode: quarantined when the folder allows it (then empty, i.e.
    /// `.value`), otherwise left in place and `.unreadable` for sync.
    @MainActor
    func testFilesWhoseQuarantineFailsAreUnreadable() throws {
        let store: FileStore = makeStore()
        _ = SyncLocalTests.makeModel(files: store)  // writes store.json, as a first launch does
        let garbage = Data("{ not json".utf8)
        let infiniteName: String = SaveSlot.fileName(SyncLocalTests.infiniteSlot)
        let names: [String] = ["progress.json", "infinite.json", "history.json", SaveSlot.mainFileName, infiniteName]
        for name in names {
            XCTAssertTrue(store.write(garbage, to: name))
        }
        SyncLocalTests.setPermissions(0o555, of: store.directory)
        defer { SyncLocalTests.setPermissions(0o755, of: store.directory) }
        try XCTSkipIf(FileManager.default.isWritableFile(atPath: store.directory.path),
                      "file permissions are not enforced for this process")

        let stuck: AppModel = SyncLocalTests.makeModel(files: FileStore(directory: store.directory))
        let local: SyncLocal = stuck.syncLocal()
        XCTAssertEqual(local.progress, SyncLocalDoc<LevelProgress>.unreadable)
        XCTAssertEqual(local.infinite, SyncLocalDoc<InfiniteProgress>.unreadable)
        XCTAssertEqual(local.history, SyncLocalDoc<[HistoryRecord]>.unreadable)
        XCTAssertEqual(local.saves[SaveSlot.main], SyncLocalDoc<SaveGame>.unreadable)
        XCTAssertEqual(local.saves[SyncLocalTests.infiniteSlot], SyncLocalDoc<SaveGame>.unreadable)
        for name in names {
            XCTAssertEqual(store.read(name), garbage, name)
        }
        // Nothing of it is overwritten or uploaded by a plan.
        let plan: SyncPlan = SyncPlanner.plan(local: local, server: [])
        XCTAssertFalse(plan.changesLocalData)
        XCTAssertEqual(plan.uploads, [])

        // With a writable folder the same files are quarantined and count as empty.
        SyncLocalTests.setPermissions(0o755, of: store.directory)
        let moved: AppModel = SyncLocalTests.makeModel(files: FileStore(directory: store.directory))
        let after: SyncLocal = moved.syncLocal()
        XCTAssertEqual(after.progress, SyncLocalDoc<LevelProgress>.value(LevelProgress()))
        XCTAssertEqual(after.infinite, SyncLocalDoc<InfiniteProgress>.value(InfiniteProgress()))
        XCTAssertEqual(after.history, SyncLocalDoc<[HistoryRecord]>.value([]))
        XCTAssertEqual(after.saves, [:])
        for name in names {
            XCTAssertFalse(store.exists(name), name)
            XCTAssertEqual(store.read(name + StoreMigration.unreadableSuffix), garbage, name)
        }
    }

    // MARK: - Retirement moves, never deletes (S4, Q5)

    @MainActor
    func testMergedCursorRetiresTheSlotIntoSyncReplaced() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        app.storeSave(SyncLocalTests.save(SyncLocalTests.infiniteRequest(1)), refreshRecent: true, now: 1_700_000_200)
        let name: String = SaveSlot.fileName(SyncLocalTests.infiniteSlot)
        let before: Data = try XCTUnwrap(store.read(name))
        let server: [SyncDocument] = [try SyncLocalTests.document(
            SyncContent.infinite(SyncLocalTests.infiniteProgress(cursor: 3)))]

        // Pinned (the game on screen): left alone.
        let pinned: SyncPlan = SyncPlanner.plan(local: app.syncLocal(), server: server,
                                                pinnedSlots: [SyncLocalTests.infiniteSlot])
        XCTAssertEqual(pinned.retireSlots, [])

        let plan: SyncPlan = SyncPlanner.plan(local: app.syncLocal(), server: server)
        XCTAssertEqual(plan.retireSlots, [SyncLocalTests.infiniteSlot])
        XCTAssertEqual(plan.backUpSlots, [SyncLocalTests.infiniteSlot])
        try app.apply(plan)
        XCTAssertFalse(store.exists(name))
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, name), before)
        XCTAssertFalse(app.slotKeys.contains(SyncLocalTests.infiniteSlot))
        XCTAssertNil(app.recent)
        XCTAssertEqual(app.infinite.cursor(mode: GameMode.classic, difficulty: SyncLocalTests.medium), 3)
    }

    /// Q5: a stale infinite slot (its puzzle was skipped) is moved to `sync-replaced/`, also with sync off.
    @MainActor
    func testStaleSlotIsMovedNotDeleted() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        app.storeSave(SyncLocalTests.save(SyncLocalTests.infiniteRequest(1)), refreshRecent: true, now: 1_700_000_200)
        let name: String = SaveSlot.fileName(SyncLocalTests.infiniteSlot)
        let before: Data = try XCTUnwrap(store.read(name))
        app.infinite.recordSkipped(mode: GameMode.classic, difficulty: SyncLocalTests.medium, index: 1)
        XCTAssertNil(app.loadSave(SyncLocalTests.infiniteSlot))
        XCTAssertFalse(store.exists(name))
        XCTAssertEqual(SyncLocalTests.replacedCopy(store, name), before)
    }

    /// §3.4: when the progress write of a first clear fails, the slot file survives (fix-review H2) and, after a
    /// relaunch, is not "ended" (its level record is not completed), so sync keeps it as a live save.
    @MainActor
    func testSaveOfAFailedProgressWriteSurvivesAndStaysLive() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        let save: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(3))
        app.storeSave(save, refreshRecent: true, now: 1_700_000_200)
        store.protectedNames = ["progress.json"]
        _ = app.recordCompleted(save.request, baseSeed: 0, startedAt: save.startedAt, seconds: 300, hints: 0,
                                mistakes: 0, assisted: false)
        XCTAssertTrue(store.exists(SaveSlot.mainFileName))
        XCTAssertTrue(app.sessionWriteFailed)

        let reopened: AppModel = SyncLocalTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertNil(reopened.progress.record(mode: GameMode.classic, preset: Preset.easy, level: 3))
        XCTAssertEqual(reopened.history.log.records.count, 1)
        XCTAssertEqual(reopened.history.log.records.first?.request, save.request)
        XCTAssertEqual(reopened.history.log.records.first?.outcome, HistoryOutcome.completed)
        XCTAssertFalse(reopened.sessionWriteFailed)
        let plan: SyncPlan = SyncPlanner.plan(local: reopened.syncLocal(), server: [])
        XCTAssertEqual(plan.retireSlots, [])
        XCTAssertEqual(plan.backUpSlots, [])
        XCTAssertTrue(plan.uploads.contains { (upload: SyncUpload) -> Bool in
            upload.document.key == SyncDocuments.saveKey(slot: SaveSlot.main)
        })
    }

    // MARK: - Session write failures (K20 / S8)

    @MainActor
    func testFailedStoreSaveLatchesTheSessionFlag() {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        XCTAssertFalse(app.sessionWriteFailed)
        store.protectedNames = [SaveSlot.mainFileName]
        app.storeSave(SyncLocalTests.save(SyncLocalTests.levelRequest(3)), refreshRecent: true, now: 1_700_000_200)
        XCTAssertTrue(app.sessionWriteFailed)
        // Sticky: a later successful write does not clear it.
        store.protectedNames = []
        app.storeSave(SyncLocalTests.save(SyncLocalTests.levelRequest(3)), refreshRecent: true, now: 1_700_000_300)
        XCTAssertTrue(store.exists(SaveSlot.mainFileName))
        XCTAssertTrue(app.sessionWriteFailed)
    }

    @MainActor
    func testFailedClearSaveLatchesTheSessionFlag() {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        let save: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(3))
        app.storeSave(save, refreshRecent: true, now: 1_700_000_200)
        XCTAssertFalse(app.sessionWriteFailed)
        store.protectedNames = [SaveSlot.mainFileName]
        app.clearSave(for: save.request)
        XCTAssertTrue(store.exists(SaveSlot.mainFileName))
        XCTAssertTrue(app.sessionWriteFailed)
    }

    func testDeleteReportsWhetherTheFileIsGone() {
        let store: FileStore = makeStore()
        XCTAssertTrue(store.delete("absent.json"))
        XCTAssertTrue(store.write(Data("x".utf8), to: "a.json"))
        XCTAssertTrue(store.delete("a.json"))
        XCTAssertFalse(store.exists("a.json"))
        XCTAssertFalse(store.sessionWriteFailed)
        XCTAssertTrue(store.write(Data("x".utf8), to: "b.json"))
        store.protectedNames = ["b.json"]
        XCTAssertFalse(store.delete("b.json"))
        XCTAssertTrue(store.exists("b.json"))
        XCTAssertTrue(store.sessionWriteFailed)
    }

    // MARK: - Stamps (§6, review-2 note 2)

    @MainActor
    func testStoreSaveStampsUpdatedAtAboveTheSaveItReplaces() throws {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        let save: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(3))
        app.storeSave(save, refreshRecent: true, now: 1_700_000_000)
        XCTAssertEqual(app.loadSave(SaveSlot.main)?.updatedAt, 1_700_000_000)
        // Clock set back: still above the previous stamp.
        app.storeSave(save, refreshRecent: false, now: 1_600_000_000)
        XCTAssertEqual(app.loadSave(SaveSlot.main)?.updatedAt, 1_700_000_001)
        let reopened: AppModel = SyncLocalTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertEqual(reopened.loadSave(SaveSlot.main)?.updatedAt, 1_700_000_001)
        // Continuing a save that came from a device with a fast clock stamps above it.
        let incoming: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(3), updatedAt: 1_900_000_000)
        try app.apply(SyncPlan(writeSaves: [SaveSlot.main: incoming], backUpSlots: [SaveSlot.main]))
        app.storeSave(save, refreshRecent: false, now: 1_700_000_100)
        XCTAssertEqual(app.loadSave(SaveSlot.main)?.updatedAt, 1_900_000_001)
        // The ceiling.
        XCTAssertEqual(AppModel.nextSaveStamp(previous: SyncedSave.maxStamp, now: 1_700_000_000), SyncedSave.maxStamp)
        XCTAssertEqual(AppModel.nextSaveStamp(previous: nil, now: SyncedSave.maxStamp + 10), SyncedSave.maxStamp)
        XCTAssertEqual(AppModel.nextSaveStamp(previous: nil, now: -5), 0)
        XCTAssertEqual(AppModel.nextSaveStamp(previous: 10, now: 20), 20)
    }

    /// A save written before sync existed (no `updatedAt`) is read for sync with its file's modification date.
    @MainActor
    func testLegacySaveCarriesItsFileDateForSync() throws {
        let store: FileStore = makeStore()
        let legacy: SaveGame = SyncLocalTests.save(SyncLocalTests.levelRequest(3))
        XCTAssertNil(legacy.updatedAt)
        XCTAssertTrue(store.write(try SaveCodec.encode(legacy), to: SaveSlot.mainFileName))
        let date = Date(timeIntervalSince1970: 1_650_000_000)
        try FileManager.default.setAttributes([FileAttributeKey.modificationDate: date],
                                              ofItemAtPath: store.url(SaveSlot.mainFileName).path)
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        guard case .value(let read)? = app.syncLocal().saves[SaveSlot.main] else {
            XCTFail("main slot not read")
            return
        }
        XCTAssertEqual(read.updatedAt, 1_650_000_000)
        // The first stamped write continues above the file date even with an older clock.
        app.storeSave(legacy, refreshRecent: false, now: 1_600_000_000)
        XCTAssertEqual(app.loadSave(SaveSlot.main)?.updatedAt, 1_650_000_001)
    }

    @MainActor
    func testInfiniteStreaksAreStamped() {
        let store: FileStore = makeStore()
        let app: AppModel = SyncLocalTests.makeModel(files: store)
        let before: Int = AppModel.nowSeconds()
        app.infinite.recordCompleted(mode: GameMode.classic, difficulty: SyncLocalTests.medium, index: 1, seconds: 200,
                                     assisted: false)
        let completed: Int? = app.infinite.stats(mode: GameMode.classic, difficulty: SyncLocalTests.medium).streakAt
        XCTAssertNotNil(completed)
        XCTAssertGreaterThanOrEqual(completed ?? 0, before)
        app.infinite.recordSkipped(mode: GameMode.classic, difficulty: SyncLocalTests.medium, index: 2)
        let skipped: Int? = app.infinite.stats(mode: GameMode.classic, difficulty: SyncLocalTests.medium).streakAt
        XCTAssertNotNil(skipped)
        XCTAssertGreaterThan(skipped ?? 0, completed ?? Int.max - 1)
    }
}
