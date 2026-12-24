import XCTest
import SudokuCore
@testable import Sudoku

/// Y2 redesign slice Y3b (plan §11 "Y3b - coordinator", §12 "App tests", sync plan B4 / B10): the app's sync
/// coordinator against the in-memory fake. Every "device" is a hermetic `AppModel` on its own temporary `FileStore`;
/// devices of one test share one `InMemorySyncStore` server (one iCloud account). Rules of §12: no exact network call
/// counts (N6; "never called" is the only count checked), and every multi-device test ends with a quiescence check
/// (one more pass per device uploads nothing and changes no file).
final class SyncAppTests: XCTestCase {

    // MARK: - Fixtures

    /// One iCloud account: every store a device's factory makes is a new instance on the same server.
    private final class Cloud {
        /// Scripting handle of the shared server (its own call counts are unused).
        let server: InMemorySyncStore = InMemorySyncStore()
        /// Every store instance made by a factory of this cloud, oldest first.
        private(set) var made: [InMemorySyncStore] = []

        func factory() -> SyncStoreFactory {
            return { () -> any SyncStore in
                let store: InMemorySyncStore = InMemorySyncStore(sharingServerWith: self.server)
                self.made.append(store)
                return store
            }
        }

        /// Counts a store made elsewhere as one of this cloud's.
        func adopt(_ store: InMemorySyncStore) {
            made.append(store)
        }

        /// True when no store instance of this cloud was asked anything.
        var neverCalled: Bool {
            for store in made {
                if store.callCount(.availability) > 0 || store.callCount(.fetchAll) > 0 || store.callCount(.save) > 0 {
                    return false
                }
            }
            return true
        }
    }

    /// Where a `HookedStore` runs its hook: 1-based numbers of the store instance's own calls.
    fileprivate enum HookPoint: Equatable {
        /// After the n-th `fetchAll` returned its documents, before they reach the engine (toggle off, account switch).
        case afterFetch(Int)
        /// Before the n-th `availability()` answers (in a first pass, the 2nd one is the engine's re-check after the
        /// account-binding checkpoint and before step C).
        case beforeAvailability(Int)
    }

    /// The app a hook acts on, held weakly (M-36 / TEST-12): the coordinator retains the store factory, which retains
    /// the hooked store and its hook, so a hook that held the app strongly would keep the whole device alive.
    @MainActor
    private final class WeakApp {
        weak var app: AppModel?
    }

    /// A store wrapper that runs one hook, once, on the main actor at a fixed point of its calls. The point and the hook
    /// are fixed at init (nothing to mutate from a test while a pass runs), the counters are behind a lock, and the
    /// hook is dropped once it ran, so nothing it captured outlives its use (M-36 / TEST-12).
    private final class HookedStore: SyncStore, @unchecked Sendable {
        let base: InMemorySyncStore
        private let point: HookPoint
        private let lock: NSLock = NSLock()
        private var hook: (@MainActor () -> Void)?
        private var fetches: Int = 0
        private var availabilities: Int = 0
        private var didFire: Bool = false

        init(base: InMemorySyncStore, at point: HookPoint, hook: @escaping @MainActor () -> Void) {
            self.base = base
            self.point = point
            self.hook = hook
        }

        /// True once the hook ran.
        var fired: Bool {
            lock.lock()
            defer { lock.unlock() }
            return didFire
        }

        /// The hook when `call` is its point (and drops it), else nil.
        private func take(_ call: HookPoint) -> (@MainActor () -> Void)? {
            lock.lock()
            defer { lock.unlock() }
            guard call == point, let due = hook else { return nil }
            hook = nil
            didFire = true
            return due
        }

        private func nextFetch() -> HookPoint {
            lock.lock()
            defer { lock.unlock() }
            fetches += 1
            return HookPoint.afterFetch(fetches)
        }

        private func nextAvailability() -> HookPoint {
            lock.lock()
            defer { lock.unlock() }
            availabilities += 1
            return HookPoint.beforeAvailability(availabilities)
        }

        func availability() async -> SyncAvailability {
            if let due = take(nextAvailability()) {
                await due()
            }
            return await base.availability()
        }

        func fetchAll(createZone: Bool) async throws -> [SyncDocument] {
            let call: HookPoint = nextFetch()
            let documents: [SyncDocument] = try await base.fetchAll(createZone: createZone)
            if let due = take(call) {
                await due()
            }
            return documents
        }

        func save(_ document: SyncDocument) async throws -> SyncSaveResult {
            return try await base.save(document)
        }
    }

    private struct Device {
        let app: AppModel
        let files: FileStore
    }

    private static let t0: Int = 1_700_000_000

    /// A temporary store that is removed when the test ends.
    private func makeStore() -> FileStore {
        let store: FileStore = FileStore.temporary()
        let directory: URL = store.directory
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return store
    }

    @MainActor
    private func makeDevice(_ factory: SyncStoreFactory?, files: FileStore? = nil) -> Device {
        var config = UITestConfig()
        config.isUITest = true
        let store: FileStore = files ?? makeStore()
        return Device(app: AppModel(config: config, files: store, syncStore: factory), files: store)
    }

    @MainActor
    private func makeDevice(_ cloud: Cloud, files: FileStore? = nil) -> Device {
        return makeDevice(cloud.factory(), files: files)
    }

    private static func levelRequest(_ level: Int) -> GenerationRequest {
        return GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy),
                                 source: SeedSource.level(level))
    }

    private static let medium: Difficulty = Difficulty.preset(Preset.medium)

    private static func infiniteRequest(_ index: Int) -> GenerationRequest {
        return GenerationRequest(mode: GameMode.classic, difficulty: SyncAppTests.medium,
                                 source: SeedSource.infinite(index))
    }

    @MainActor
    private static func save(_ request: GenerationRequest, elapsed: Int = 312) -> SaveGame {
        return SaveGame(request: request, baseSeed: 7, state: UITestFixtures.classicProgressState(),
                        elapsedSeconds: elapsed, noteMode: false, selectedCell: nil, assisted: false,
                        startedAt: SyncAppTests.t0)
    }

    /// Plays and finishes a level game the way `GameModel` does (save, then `recordCompleted`, which also asks for a
    /// pass).
    @MainActor
    private static func finishLevel(_ app: AppModel, _ level: Int, seconds: Int) {
        let request: GenerationRequest = SyncAppTests.levelRequest(level)
        app.storeSave(SyncAppTests.save(request), refreshRecent: true)
        _ = app.recordCompleted(request, baseSeed: 7, startedAt: SyncAppTests.t0, seconds: seconds, hints: 0,
                                mistakes: 0, assisted: false)
    }

    @MainActor
    private static func finishInfinite(_ app: AppModel, _ index: Int, seconds: Int) {
        _ = app.recordCompleted(SyncAppTests.infiniteRequest(index), baseSeed: 9, startedAt: SyncAppTests.t0 + index,
                                seconds: seconds, hints: 0, mistakes: 0, assisted: false)
    }

    @MainActor
    private static func record(_ app: AppModel, level: Int) -> LevelRecord? {
        return app.progress.record(mode: GameMode.classic, preset: Preset.easy, level: level)
    }

    /// Runs one whole pass now (a game-end trigger is exempt from the throttle) and returns its result.
    @MainActor
    @discardableResult
    private func pass(_ device: Device, file: StaticString = #filePath, line: UInt = #line) async -> SyncPassResult? {
        await device.app.sync.waitUntilIdle()
        let started: SyncTriggerResult = device.app.sync.trigger(SyncTrigger.gameEnded)
        XCTAssertEqual(started, SyncTriggerResult.started, "a pass should start", file: file, line: line)
        await device.app.sync.waitUntilIdle()
        return device.app.sync.lastResult
    }

    /// Every top-level JSON file of the device (stores, slots, settings) with its bytes.
    private static func files(_ store: FileStore) -> [String: Data] {
        var result: [String: Data] = [:]
        for name in store.list() where name.hasSuffix(".json") {
            if let data = store.read(name) {
                result[name] = data
            }
        }
        return result
    }

    /// §12 quiescence: one more pass per device is `.synced`, uploads nothing and changes no file.
    @MainActor
    private func assertQuiet(_ devices: [Device], file: StaticString = #filePath, line: UInt = #line) async {
        for device in devices {
            let before: [String: Data] = SyncAppTests.files(device.files)
            let result: SyncPassResult? = await pass(device, file: file, line: line)
            XCTAssertEqual(result?.outcome, SyncOutcome.synced, file: file, line: line)
            XCTAssertEqual(result?.uploaded ?? ["missing result"], [], file: file, line: line)
            XCTAssertEqual(SyncAppTests.files(device.files), before, "a quiet pass changed a file", file: file,
                           line: line)
        }
    }

    // MARK: - B10 1: a level finished on A is done on B, once

    @MainActor
    func testFinishedLevelReachesTheOtherDevice() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)

        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        let first: SyncPassResult? = await pass(a)
        XCTAssertEqual(first?.outcome, SyncOutcome.synced)
        let second: SyncPassResult? = await pass(b)
        XCTAssertEqual(second?.outcome, SyncOutcome.synced)

        XCTAssertEqual(SyncAppTests.record(b.app, level: 1), LevelRecord(completed: true, bestSeconds: 300, hints: 0))
        XCTAssertEqual(b.app.progress.progress, a.app.progress.progress)
        XCTAssertEqual(b.app.history.log.records.count, 1, "「记录」 shows the game once")
        XCTAssertEqual(b.app.history.log.records.map { $0.syncID }, a.app.history.log.records.map { $0.syncID })
        XCTAssertFalse(b.app.slotKeys.contains(SaveSlot.main), "the finished game is not a save on B")
        await assertQuiet([a, b])
    }

    // MARK: - B10 2: a half-played game continues on the other device and back

    @MainActor
    func testHalfPlayedGameContinuesOnTheOtherDevice() async throws {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        let request: GenerationRequest = SyncAppTests.levelRequest(5)

        a.app.storeSave(SyncAppTests.save(request, elapsed: 312), refreshRecent: true, now: SyncAppTests.t0)
        await pass(a)
        await pass(b)
        XCTAssertTrue(b.app.slotKeys.contains(SaveSlot.main))
        XCTAssertEqual(b.app.recent?.slot, SaveSlot.main, "「继续」 shows A's board")
        var continued: SaveGame = try XCTUnwrap(b.app.loadSave(SaveSlot.main))
        XCTAssertEqual(continued.request, request)
        XCTAssertEqual(continued.elapsedSeconds, 312)

        continued.elapsedSeconds = 400
        b.app.storeSave(continued, refreshRecent: true, now: SyncAppTests.t0 + 100)
        await pass(b)
        await pass(a)
        XCTAssertEqual(a.app.loadSave(SaveSlot.main)?.elapsedSeconds, 400, "A shows B's progress")
        XCTAssertEqual(a.app.recent?.elapsedSeconds, 400)
        await assertQuiet([a, b])
    }

    // MARK: - B10 3: offline on both, different levels, then online

    @MainActor
    func testOfflineDevicesMergeDifferentLevels() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        cloud.server.setOffline(true)

        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        SyncAppTests.finishLevel(b.app, 2, seconds: 420)
        let offline: SyncPassResult? = await pass(a)
        XCTAssertEqual(offline?.outcome, SyncOutcome.offline)
        await pass(b)

        cloud.server.setOffline(false)
        await pass(a)
        await pass(b)
        await pass(a)
        for device in [a, b] {
            XCTAssertEqual(SyncAppTests.record(device.app, level: 1)?.completed, true)
            XCTAssertEqual(SyncAppTests.record(device.app, level: 2)?.completed, true)
            XCTAssertEqual(device.app.history.log.records.count, 2)
        }
        XCTAssertEqual(a.app.progress.progress, b.app.progress.progress)
        await assertQuiet([a, b])
    }

    // MARK: - B10 4: one infinite stream played offline on both

    @MainActor
    func testInfiniteStreamPlayedOfflineOnBothAgrees() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        cloud.server.setOffline(true)

        SyncAppTests.finishInfinite(a.app, 1, seconds: 200)
        SyncAppTests.finishInfinite(a.app, 2, seconds: 250)
        SyncAppTests.finishInfinite(b.app, 1, seconds: 180)
        await a.app.sync.waitUntilIdle()
        await b.app.sync.waitUntilIdle()

        cloud.server.setOffline(false)
        await pass(a)
        await pass(b)
        await pass(a)
        let mode: GameMode = GameMode.classic
        XCTAssertEqual(a.app.infinite.cursor(mode: mode, difficulty: SyncAppTests.medium), 3)
        XCTAssertEqual(b.app.infinite.cursor(mode: mode, difficulty: SyncAppTests.medium), 3)
        XCTAssertEqual(a.app.infinite.stats(mode: mode, difficulty: SyncAppTests.medium),
                       b.app.infinite.stats(mode: mode, difficulty: SyncAppTests.medium), "count and streak agree")
        XCTAssertEqual(a.app.infinite.progress, b.app.infinite.progress)
        await assertQuiet([a, b])
    }

    // MARK: - B10 6: toggle off, play, toggle on

    @MainActor
    func testTurnedOffDeviceMergesWhenTurnedOn() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let bCloud = Cloud()
        // B's stores are counted apart from A's (same server: bCloud's factory is not used).
        let bFactory: SyncStoreFactory = { () -> any SyncStore in
            let store = InMemorySyncStore(sharingServerWith: cloud.server)
            bCloud.adopt(store)
            return store
        }
        let b: Device = makeDevice(bFactory)

        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        await pass(a)

        b.app.setSyncEnabled(false)
        XCTAssertFalse(b.app.settings.iCloudSync)
        SyncAppTests.finishLevel(b.app, 2, seconds: 420)
        XCTAssertEqual(b.app.sync.trigger(SyncTrigger.gameEnded), SyncTriggerResult.idle(SyncIdleReason.switchedOff))
        XCTAssertEqual(b.app.sync.trigger(SyncTrigger.launch), SyncTriggerResult.idle(SyncIdleReason.switchedOff))
        await b.app.sync.waitUntilIdle()
        XCTAssertNil(b.app.sync.lastResult, "no pass while sync is off")
        XCTAssertTrue(bCloud.made.isEmpty && bCloud.neverCalled, "B asked the store nothing while off")
        XCTAssertNil(SyncAppTests.record(a.app, level: 2))

        // Toggle on: a pass runs at once and B's game merges in.
        b.app.setSyncEnabled(true)
        XCTAssertTrue(b.app.settings.iCloudSync)
        await b.app.sync.waitUntilIdle()
        XCTAssertEqual(b.app.sync.lastResult?.outcome, SyncOutcome.synced)
        XCTAssertEqual(SyncAppTests.record(b.app, level: 1)?.completed, true)
        await pass(a)
        XCTAssertEqual(SyncAppTests.record(a.app, level: 2)?.completed, true)
        await assertQuiet([a, b])
    }

    // MARK: - B10 7: delete and reinstall

    @MainActor
    func testReinstalledDeviceGetsEverythingBack() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        SyncAppTests.finishLevel(a.app, 2, seconds: 320)
        await pass(a)
        SyncAppTests.finishLevel(b.app, 3, seconds: 500)
        SyncAppTests.finishInfinite(b.app, 1, seconds: 200)
        b.app.storeSave(SyncAppTests.save(SyncAppTests.levelRequest(9)), refreshRecent: true, now: SyncAppTests.t0)
        await pass(b)

        // B is deleted and installed again: a fresh data directory, no sync state.
        let reinstalled: Device = makeDevice(cloud)
        let result: SyncPassResult? = await pass(reinstalled)
        XCTAssertEqual(result?.outcome, SyncOutcome.synced)
        XCTAssertEqual(reinstalled.app.progress.progress, b.app.progress.progress)
        for level in 1...3 {
            XCTAssertEqual(SyncAppTests.record(reinstalled.app, level: level)?.completed, true, "level \(level)")
        }
        XCTAssertEqual(reinstalled.app.history.log.records.map { $0.syncID },
                       b.app.history.log.records.map { $0.syncID })
        XCTAssertEqual(reinstalled.app.infinite.progress, b.app.infinite.progress)
        XCTAssertEqual(reinstalled.app.loadSave(SaveSlot.main)?.request, SyncAppTests.levelRequest(9))
        await pass(a)
        await assertQuiet([a, reinstalled])
    }

    // MARK: - B10 8: the game on screen never changes

    @MainActor
    func testGameOnScreenNeverChanges() async throws {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        let request: GenerationRequest = SyncAppTests.levelRequest(5)
        a.app.storeSave(SyncAppTests.save(request, elapsed: 100), refreshRecent: true, now: SyncAppTests.t0)
        await pass(a)
        await pass(b)
        XCTAssertEqual(b.app.loadSave(SaveSlot.main)?.elapsedSeconds, 100)

        // The same game is open on both.
        a.app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        b.app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        XCTAssertEqual(a.app.syncPinnedSlots(), [SaveSlot.main])

        // A plays and syncs; B syncs while the game is on its screen: B's slot is not replaced.
        var onA: SaveGame = try XCTUnwrap(a.app.loadSave(SaveSlot.main))
        onA.elapsedSeconds = 200
        a.app.storeSave(onA, refreshRecent: false, now: SyncAppTests.t0 + 100)
        await pass(a)
        let bFile: Data = try XCTUnwrap(b.files.read(SaveSlot.mainFileName))
        await pass(b)
        XCTAssertEqual(b.files.read(SaveSlot.mainFileName), bFile, "the board on B's screen was replaced")
        XCTAssertEqual(b.app.loadSave(SaveSlot.main)?.elapsedSeconds, 100)

        // B plays on (later), syncs; A syncs with the game on its screen: A's slot is not replaced either.
        var onB: SaveGame = try XCTUnwrap(b.app.loadSave(SaveSlot.main))
        onB.elapsedSeconds = 300
        b.app.storeSave(onB, refreshRecent: false, now: SyncAppTests.t0 + 200)
        await pass(b)
        let aFile: Data = try XCTUnwrap(a.files.read(SaveSlot.mainFileName))
        await pass(a)
        XCTAssertEqual(a.files.read(SaveSlot.mainFileName), aFile, "the board on A's screen was replaced")
        XCTAssertEqual(a.app.loadSave(SaveSlot.main)?.elapsedSeconds, 200)

        // A leaves the game: the next pass takes B's newer save (A's own is kept in sync-replaced/).
        a.app.path = []
        await pass(a)
        XCTAssertEqual(a.app.loadSave(SaveSlot.main)?.elapsedSeconds, 300)
        let replaced: URL = a.files.directory.appendingPathComponent(FileStore.syncReplacedDirectory)
            .appendingPathComponent(SaveSlot.mainFileName)
        XCTAssertEqual(try? Data(contentsOf: replaced), aFile)
        b.app.path = []
        await assertQuiet([a, b])
    }

    /// §3.4: a pinned game that another device already finished (its index is below the merged cursor) is left alone
    /// entirely while it is on screen, also by the next pass's local read; it is retired once the screen is gone.
    @MainActor
    func testPinnedInfiniteGameFinishedElsewhereStaysWhileOnScreen() async throws {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        let request: GenerationRequest = SyncAppTests.infiniteRequest(1)
        let slot: String = SaveSlot.key(for: request)
        let name: String = SaveSlot.fileName(slot)
        b.app.storeSave(SyncAppTests.save(request), refreshRecent: true, now: SyncAppTests.t0)
        b.app.path = [Route.game(GameLaunch.resume(slot))]

        SyncAppTests.finishInfinite(a.app, 1, seconds: 200)
        await pass(a)
        await pass(b)
        XCTAssertEqual(b.app.infinite.cursor(mode: GameMode.classic, difficulty: SyncAppTests.medium), 2)
        let onScreen: Data = try XCTUnwrap(b.files.read(name))
        await pass(b)
        XCTAssertEqual(b.files.read(name), onScreen, "the game on screen was retired by a pass")
        XCTAssertTrue(b.app.slotKeys.contains(slot))

        b.app.path = []
        await pass(b)
        XCTAssertFalse(b.files.exists(name))
        let replaced: URL = b.files.directory.appendingPathComponent(FileStore.syncReplacedDirectory)
            .appendingPathComponent(name)
        XCTAssertEqual(try? Data(contentsOf: replaced), onScreen, "moved to sync-replaced/, not deleted")
        await assertQuiet([a, b])
    }

    /// Y3b review 1 note 1: a pinned infinite slot that an earlier pass made stale (the other device advanced the
    /// cursor) must also survive a LATER pass that writes another slot: `apply`'s `recent` recompute used to read every
    /// slot through `readSlot`, which retired the stale one while it was on screen. It stays until the screen is gone,
    /// and it is not offered as `recent` meanwhile.
    @MainActor
    func testPinnedStaleInfiniteSlotSurvivesAPassThatWritesAnotherSlot() async throws {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        let request: GenerationRequest = SyncAppTests.infiniteRequest(1)
        let slot: String = SaveSlot.key(for: request)
        let name: String = SaveSlot.fileName(slot)
        b.app.storeSave(SyncAppTests.save(request), refreshRecent: true, now: SyncAppTests.t0)
        b.app.path = [Route.game(GameLaunch.resume(slot))]

        SyncAppTests.finishInfinite(a.app, 1, seconds: 200)
        await pass(a)
        await pass(b)
        XCTAssertEqual(b.app.infinite.cursor(mode: GameMode.classic, difficulty: SyncAppTests.medium), 2)
        let onScreen: Data = try XCTUnwrap(b.files.read(name))

        // A starts a level game; B's next pass writes B's main slot while the stale infinite game is on screen.
        a.app.storeSave(SyncAppTests.save(SyncAppTests.levelRequest(5)), refreshRecent: true,
                        now: SyncAppTests.t0 + 50)
        await pass(a)
        await pass(b)
        XCTAssertEqual(b.files.read(name), onScreen, "the game on screen was retired by the pass's recent recompute")
        XCTAssertTrue(b.app.slotKeys.contains(slot))
        let replaced: URL = b.files.directory.appendingPathComponent(FileStore.syncReplacedDirectory)
            .appendingPathComponent(name)
        XCTAssertFalse(FileManager.default.fileExists(atPath: replaced.path), "moved to sync-replaced/ while on screen")
        XCTAssertEqual(b.app.loadSave(SaveSlot.main)?.request, SyncAppTests.levelRequest(5))
        XCTAssertEqual(b.app.recent?.slot, SaveSlot.main, "a stale pinned slot is not offered as recent")

        // The screen is gone: the next pass moves the stale slot to sync-replaced/.
        b.app.path = []
        await pass(b)
        XCTAssertFalse(b.files.exists(name))
        XCTAssertEqual(try? Data(contentsOf: replaced), onScreen, "moved to sync-replaced/, not deleted")
        await assertQuiet([a, b])
    }

    // MARK: - Pinned slot of a game still generating (§11 Y3b, review-1 blocker 3)

    @MainActor
    func testPassDuringGameLoadKeepsThatSlot() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        let b: Device = makeDevice(cloud)
        a.app.storeSave(SyncAppTests.save(SyncAppTests.levelRequest(5)), refreshRecent: true, now: SyncAppTests.t0)
        await pass(a)

        // B starts level 3: the game screen is on top and its generation is in flight (no slot file yet).
        let launch: GameLaunch = GameLaunch.generate(SyncAppTests.levelRequest(3))
        b.app.path = [Route.game(launch)]
        let ticket: GameLoadGate.Ticket = b.app.beginGameLoad()
        XCTAssertNil(b.app.openGameSlot())
        XCTAssertEqual(b.app.syncPinnedSlots(), [SaveSlot.main])
        await pass(b)
        XCTAssertFalse(b.files.exists(SaveSlot.mainFileName), "the slot the load is about to show was written")
        XCTAssertFalse(b.app.slotKeys.contains(SaveSlot.main))
        XCTAssertTrue(b.app.mayApplyGameLoad(ticket, launch: launch, isCancelled: false))

        // Once that screen is gone, the same pass takes the server's save.
        b.app.path = []
        await pass(b)
        XCTAssertEqual(b.app.loadSave(SaveSlot.main)?.request, SyncAppTests.levelRequest(5))
        await assertQuiet([a, b])
    }

    // MARK: - Account switch and deleted zone (B4, §11 Y3b)

    @MainActor
    func testAccountChangeHaltsTurnsSyncOffAndReenablingWorksInTheSameLaunch() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        a.app.progress.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 1, seconds: 300, hints: 0)
        let first: SyncPassResult? = await pass(a)
        XCTAssertEqual(first?.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.app.sync.state.userHash, "user-1")

        cloud.server.setAccount(SyncAvailability.available(userHash: "user-2"))
        let halted: SyncPassResult? = await pass(a)
        XCTAssertEqual(halted?.outcome, SyncOutcome.halted(SyncHalt.accountChanged))
        XCTAssertFalse(a.app.settings.iCloudSync, "sync turns itself off")
        XCTAssertEqual(a.app.sync.state.halt, SyncHalt.accountChanged)
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.gameEnded), SyncTriggerResult.idle(SyncIdleReason.switchedOff))

        // A relaunch keeps the halt and the switch off.
        let relaunched: Device = makeDevice(Cloud(), files: a.files)
        XCTAssertEqual(relaunched.app.sync.state.halt, SyncHalt.accountChanged)
        XCTAssertFalse(relaunched.app.settings.iCloudSync)

        // Turning sync on again in the same launch: a new store for the new account, a first sync that merges.
        let storesBefore: Int = cloud.made.count
        a.app.setSyncEnabled(true)
        await a.app.sync.waitUntilIdle()
        XCTAssertGreaterThan(cloud.made.count, storesBefore, "the store bound to user-1 is replaced")
        XCTAssertEqual(a.app.sync.lastResult?.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.app.sync.state.userHash, "user-2")
        XCTAssertNil(a.app.sync.state.halt)
        XCTAssertTrue(a.app.settings.iCloudSync)
        await assertQuiet([a])
    }

    @MainActor
    func testDeletedZoneHaltsTurnsSyncOffAndDoesNotReupload() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        a.app.progress.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 1, seconds: 300, hints: 0)
        await pass(a)
        XCTAssertTrue(cloud.server.keys.contains("progress"))

        cloud.server.deleteZone()
        let halted: SyncPassResult? = await pass(a)
        XCTAssertEqual(halted?.outcome, SyncOutcome.halted(SyncHalt.zoneDeleted))
        XCTAssertFalse(a.app.settings.iCloudSync)
        XCTAssertEqual(cloud.server.keys, [], "no automatic re-upload")
        XCTAssertFalse(cloud.server.zoneExists)
        XCTAssertEqual(SyncAppTests.record(a.app, level: 1)?.completed, true, "local data untouched")

        a.app.setSyncEnabled(true)
        await a.app.sync.waitUntilIdle()
        XCTAssertEqual(a.app.sync.lastResult?.outcome, SyncOutcome.synced)
        XCTAssertTrue(cloud.server.keys.contains("progress"), "turning sync on again uploads into a new zone")
        await assertQuiet([a])
    }

    // MARK: - sync/state.json (B2)

    @MainActor
    func testStateIsPersistedAndExcludedFromBackup() async throws {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        XCTAssertFalse(a.files.exists(SyncCoordinator.stateFileName), "nothing is written before a pass")
        await pass(a)
        let data: Data = try XCTUnwrap(a.files.read(SyncCoordinator.stateFileName))
        let state: SyncState = try XCTUnwrap(SyncState.decode(data))
        XCTAssertEqual(state, SyncState(userHash: "user-1", hasSynced: true, halt: nil))
        let folder: URL = a.files.directory.appendingPathComponent(SyncCoordinator.stateDirectory, isDirectory: true)
        let values: URLResourceValues = try folder.resourceValues(forKeys: [URLResourceKey.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
        XCTAssertNil(SaveSlot.key(fromFileName: SyncCoordinator.stateDirectory), "the folder is not a save slot")

        let relaunched: Device = makeDevice(cloud, files: a.files)
        XCTAssertEqual(relaunched.app.sync.state, state)
        XCTAssertFalse(relaunched.app.sync.stateUnreadable)
    }

    // MARK: - S8 / K20: unsafe sessions never call the store

    @MainActor
    func testIncompleteMigrationNeverCallsTheStore() async {
        let cloud = Cloud()
        let store: FileStore = makeStore()
        // A v0.1 file whose backup cannot be made (`backup-v1` is an ordinary file): the migration stays incomplete.
        XCTAssertTrue(store.write(Data("{}".utf8), to: "progress.json"))
        XCTAssertTrue(store.write(Data("not a directory".utf8), to: StoreMigration.backupDirectoryName))
        let device: Device = makeDevice(cloud, files: store)
        XCTAssertTrue(device.app.migrationIncomplete)
        XCTAssertEqual(device.app.sync.trigger(SyncTrigger.launch),
                       SyncTriggerResult.idle(SyncIdleReason.migrationIncomplete))
        XCTAssertEqual(device.app.sync.trigger(SyncTrigger.gameEnded),
                       SyncTriggerResult.idle(SyncIdleReason.migrationIncomplete))
        await device.app.sync.waitUntilIdle()
        XCTAssertTrue(cloud.made.isEmpty && cloud.neverCalled)
    }

    @MainActor
    func testFailedWritesStopSyncForTheSession() async {
        let cloud = Cloud()
        let request: GenerationRequest = SyncAppTests.levelRequest(4)

        // storeSave
        let saving: Device = makeDevice(cloud)
        saving.files.protectedNames = [SaveSlot.mainFileName]
        saving.app.storeSave(SyncAppTests.save(request), refreshRecent: true)
        saving.files.protectedNames = []
        XCTAssertEqual(saving.app.sync.trigger(SyncTrigger.gameEnded),
                       SyncTriggerResult.idle(SyncIdleReason.writeFailed))

        // clearSave
        let clearing: Device = makeDevice(cloud)
        clearing.app.storeSave(SyncAppTests.save(request), refreshRecent: true)
        clearing.files.protectedNames = [SaveSlot.mainFileName]
        clearing.app.clearSave(for: request)
        clearing.files.protectedNames = []
        XCTAssertEqual(clearing.app.sync.trigger(SyncTrigger.gameEnded),
                       SyncTriggerResult.idle(SyncIdleReason.writeFailed))

        // a store (progress.json): finishing the level also asks for a pass, which must not run either
        let recording: Device = makeDevice(cloud)
        recording.files.protectedNames = ["progress.json"]
        SyncAppTests.finishLevel(recording.app, 4, seconds: 333)
        recording.files.protectedNames = []
        XCTAssertEqual(recording.app.sync.trigger(SyncTrigger.launch),
                       SyncTriggerResult.idle(SyncIdleReason.writeFailed))

        for device in [saving, clearing, recording] {
            await device.app.sync.waitUntilIdle()
            XCTAssertNil(device.app.sync.lastResult)
        }
        XCTAssertTrue(cloud.made.isEmpty && cloud.neverCalled)
    }

    @MainActor
    func testUnreadableStateNeverCallsTheStoreUntilSyncIsTurnedOnAgain() async throws {
        let cloud = Cloud()
        let store: FileStore = makeStore()
        try FileManager.default.createDirectory(
            at: store.directory.appendingPathComponent(SyncCoordinator.stateDirectory, isDirectory: true),
            withIntermediateDirectories: true)
        let garbage: Data = Data("{\"halt\":\"somethingNew\"".utf8)
        XCTAssertTrue(store.write(garbage, to: SyncCoordinator.stateFileName))
        let device: Device = makeDevice(cloud, files: store)
        XCTAssertTrue(device.app.sync.stateUnreadable)
        XCTAssertEqual(device.app.sync.trigger(SyncTrigger.launch),
                       SyncTriggerResult.idle(SyncIdleReason.stateUnreadable))
        await device.app.sync.waitUntilIdle()
        XCTAssertTrue(cloud.made.isEmpty && cloud.neverCalled)
        XCTAssertEqual(store.read(SyncCoordinator.stateFileName), garbage, "the file is left as it is")

        // The user turns sync off and on again: a fresh state replaces the file and the pass runs.
        device.app.setSyncEnabled(false)
        device.app.setSyncEnabled(true)
        await device.app.sync.waitUntilIdle()
        XCTAssertFalse(device.app.sync.stateUnreadable)
        XCTAssertEqual(device.app.sync.lastResult?.outcome, SyncOutcome.synced)
        XCTAssertNotNil(store.read(SyncCoordinator.stateFileName).flatMap { SyncState.decode($0) })
    }

    // MARK: - Toggle off during a pass (§7)

    @MainActor
    func testTogglingOffMidPassAppliesNothing() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        a.app.storeSave(SyncAppTests.save(SyncAppTests.levelRequest(5)), refreshRecent: true, now: SyncAppTests.t0)
        await pass(a)
        let serverKeys: [String] = cloud.server.keys

        weak var releasedApp: AppModel? = nil
        weak var releasedStore: HookedStore? = nil
        do {
            let target: WeakApp = WeakApp()
            let hooked = HookedStore(base: InMemorySyncStore(sharingServerWith: cloud.server),
                                     at: HookPoint.afterFetch(1)) { () -> Void in
                target.app?.setSyncEnabled(false)
            }
            let b: Device = makeDevice({ () -> any SyncStore in hooked })
            target.app = b.app
            releasedApp = b.app
            releasedStore = hooked
            b.app.progress.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 7, seconds: 700,
                                         hints: 0)
            let bFiles: [String: Data] = SyncAppTests.files(b.files)
            XCTAssertEqual(b.app.sync.trigger(SyncTrigger.launch), SyncTriggerResult.started)
            await b.app.sync.waitUntilIdle()

            XCTAssertTrue(hooked.fired)
            XCTAssertFalse(b.app.settings.iCloudSync)
            XCTAssertNil(b.app.sync.lastResult, "the cancelled pass's result is dropped")
            XCTAssertNil(SyncAppTests.record(b.app, level: 1), "nothing was applied after the toggle")
            XCTAssertFalse(b.app.slotKeys.contains(SaveSlot.main))
            XCTAssertTrue(b.app.history.log.records.isEmpty)
            var after: [String: Data] = SyncAppTests.files(b.files)
            after["settings.json"] = bFiles["settings.json"]
            XCTAssertEqual(after, bFiles, "only the switch itself was written")
            XCTAssertEqual(hooked.base.savedKeys, [], "nothing was uploaded after the toggle")
            XCTAssertEqual(cloud.server.keys, serverKeys)
            XCTAssertFalse(b.files.exists(SyncCoordinator.stateFileName))
        }
        // M-36 / TEST-12: once the pass is idle and the test lets go of the device, nothing keeps it alive (no cycle
        // through store factory -> hooked store -> hook -> app -> coordinator -> factory).
        XCTAssertNil(releasedApp, "the device's AppModel was not released")
        XCTAssertNil(releasedStore, "the hooked store was not released")
    }

    // MARK: - Triggers: one pass at a time, 30 s throttle, game-end exemption, retry-after

    @MainActor
    func testOnePassAtATimeAndTheThrottle() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        var clock: Date = Date(timeIntervalSince1970: 1_800_000_000)
        a.app.sync.now = { () -> Date in clock }

        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.launch), SyncTriggerResult.started)
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.sceneActive), SyncTriggerResult.idle(SyncIdleReason.passRunning))
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.pauseOrLeave),
                       SyncTriggerResult.idle(SyncIdleReason.passRunning))
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.gameEnded), SyncTriggerResult.queued,
                       "a game end during a pass is not lost")
        await a.app.sync.waitUntilIdle()
        XCTAssertEqual(a.app.sync.lastResult?.outcome, SyncOutcome.synced)

        clock = clock.addingTimeInterval(10)
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.sceneActive), SyncTriggerResult.idle(SyncIdleReason.throttled))
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.pauseOrLeave), SyncTriggerResult.idle(SyncIdleReason.throttled))
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.launch), SyncTriggerResult.idle(SyncIdleReason.throttled))
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.gameEnded), SyncTriggerResult.started, "game end: no throttle")
        await a.app.sync.waitUntilIdle()

        clock = clock.addingTimeInterval(29)
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.sceneActive), SyncTriggerResult.idle(SyncIdleReason.throttled))
        clock = clock.addingTimeInterval(1)
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.sceneActive), SyncTriggerResult.started)
        await a.app.sync.waitUntilIdle()
    }

    @MainActor
    func testRetryAfterIsHonoured() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        var clock: Date = Date(timeIntervalSince1970: 1_800_000_000)
        a.app.sync.now = { () -> Date in clock }
        cloud.server.setOffline(true, retryAfter: 120)
        let offline: SyncPassResult? = await pass(a)
        XCTAssertEqual(offline?.outcome, SyncOutcome.offline)
        XCTAssertEqual(offline?.retryAfter, 120)

        cloud.server.setOffline(false)
        clock = clock.addingTimeInterval(60)
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.gameEnded), SyncTriggerResult.idle(SyncIdleReason.retryAfter))
        clock = clock.addingTimeInterval(61)
        XCTAssertEqual(a.app.sync.trigger(SyncTrigger.gameEnded), SyncTriggerResult.started)
        await a.app.sync.waitUntilIdle()
        XCTAssertEqual(a.app.sync.lastResult?.outcome, SyncOutcome.synced)
    }

    // MARK: - Conflict: one immediate second pass (§3.1)

    @MainActor
    func testConflictRunsOneImmediateSecondPass() async throws {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        await pass(a)
        a.app.progress.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 1, seconds: 300, hints: 0)

        // Another device writes `progress` between A's fetch and A's save.
        var other = LevelProgress()
        other.records[LevelProgress.key(mode: GameMode.classic, preset: Preset.easy, level: 2)] =
            LevelRecord(completed: true, bestSeconds: 222, hints: 0)
        let content: SyncContent = SyncContent.progress(other)
        let payload: Data = try XCTUnwrap(SyncDocuments.encode(content))
        cloud.server.writeBeforeNextSave(SyncDocument(key: content.key, payload: payload,
                                                      schema: SyncDocuments.currentSchema))

        let result: SyncPassResult? = await pass(a)
        XCTAssertEqual(result?.outcome, SyncOutcome.synced, "the second pass resolved the conflict at once")
        XCTAssertEqual(SyncAppTests.record(a.app, level: 1)?.completed, true)
        XCTAssertEqual(SyncAppTests.record(a.app, level: 2)?.bestSeconds, 222)

        let b: Device = makeDevice(cloud)
        await pass(b)
        XCTAssertEqual(b.app.progress.progress, a.app.progress.progress)
        await assertQuiet([a, b])
    }

    // MARK: - Gate (B6) and inert launches

    @MainActor
    func testRealStoreIsGatedOffUnderTestsAndNoStoreMeansNoPass() async {
        XCTAssertTrue(SyncCoordinator.isRunningUnderXCTest)
        XCTAssertFalse(SyncCoordinator.realStoreAllowed(config: UITestConfig()))
        var uiTest = UITestConfig()
        uiTest.isUITest = true
        XCTAssertFalse(SyncCoordinator.realStoreAllowed(config: uiTest))
        XCTAssertNil(SyncCoordinator.productionStoreFactory(config: UITestConfig()))
        XCTAssertNil(SyncCoordinator.productionStoreFactory(config: uiTest))

        let inert: Device = makeDevice(nil)
        XCTAssertEqual(inert.app.sync.trigger(SyncTrigger.launch), SyncTriggerResult.idle(SyncIdleReason.noStore))
        SyncAppTests.finishLevel(inert.app, 1, seconds: 300)
        inert.app.setSyncEnabled(false)
        inert.app.setSyncEnabled(true)
        await inert.app.sync.waitUntilIdle()
        XCTAssertNil(inert.app.sync.lastResult)
        XCTAssertFalse(inert.files.exists(SyncCoordinator.stateFileName))
    }

    // MARK: - Risk 10: time of step C on worst-case data (measured, logged; no timing assertion)

    @MainActor
    func testWorstCaseDataSyncsAndStepCTimeIsLogged() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        var records: [String: LevelRecord] = [:]
        for mode in [GameMode.classic, GameMode.killer] {
            for preset in Preset.allCases {
                for level in 1...LevelCatalog.levelCount {
                    records[LevelProgress.key(mode: mode, preset: preset, level: level)] =
                        LevelRecord(completed: true, bestSeconds: 3_000 + level, hints: level % 4)
                }
            }
        }
        XCTAssertTrue(a.app.progress.apply(merged: LevelProgress(records: records)))
        var history: [HistoryRecord] = []
        for i in 0..<HistoryLog.maxRecords {
            let request: GenerationRequest = SyncAppTests.levelRequest(i % LevelCatalog.levelCount + 1)
            history.append(HistoryRecord(seq: i + 1, outcome: HistoryOutcome.completed, request: request,
                                         baseSeedHex: SaveGame.hex(UInt64(i)), startedAt: SyncAppTests.t0 + i,
                                         endedAt: SyncAppTests.t0 + 600 + i, seconds: 600, mistakes: i % 3,
                                         hints: i % 2, assisted: false, errorHints: true, newBest: false,
                                         streak: nil))
        }
        XCTAssertTrue(a.app.history.apply(merged: history))
        a.app.storeSave(SyncAppTests.save(SyncAppTests.levelRequest(5)), refreshRecent: true, now: SyncAppTests.t0)
        let upload: SyncPassResult? = await pass(a)
        XCTAssertEqual(upload?.outcome, SyncOutcome.synced)

        let b: Device = makeDevice(cloud)
        let started: Date = Date()
        let download: SyncPassResult? = await pass(b)
        let seconds: Double = Date().timeIntervalSince(started)
        NSLog("SyncAppTests: first pass of a fresh device on worst-case data took %.3f s", seconds)
        XCTAssertEqual(download?.outcome, SyncOutcome.synced)
        XCTAssertEqual(b.app.progress.progress, a.app.progress.progress)
        XCTAssertEqual(b.app.history.log.records.count, HistoryLog.maxRecords)

        let quietStart: Date = Date()
        await pass(b)
        NSLog("SyncAppTests: a quiet pass on worst-case data took %.3f s", Date().timeIntervalSince(quietStart))
        await assertQuiet([a, b])
    }

    // MARK: - M-01 / DATA-01, DATA-12: the account binding is on disk before anything is applied

    /// A copy of `store`'s whole directory as it is now (what a process killed at this moment leaves on disk).
    private func diskImage(of store: FileStore) -> FileStore? {
        let name: String = "uitest-" + UUID().uuidString
        let target: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: target)
        }
        do {
            try FileManager.default.copyItem(at: store.directory, to: target)
        } catch {
            return nil
        }
        return FileStore(directory: target)
    }

    /// What a hook saw on disk, mid-pass.
    @MainActor
    private final class DiskProbe {
        var image: FileStore? = nil
        var state: SyncState? = nil
        var files: [String: Data]? = nil
        var levelOneApplied: Bool? = nil
    }

    @MainActor
    func testBindingIsOnDiskBeforeTheFirstDownloadIsAppliedAndSurvivesARestart() async throws {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        await pass(a)

        // B's first pass: right after the checkpoint (the engine's account re-check before step C), copy B's disk.
        let bStore: FileStore = makeStore()
        let target: WeakApp = WeakApp()
        let probe: DiskProbe = DiskProbe()
        let hooked = HookedStore(base: InMemorySyncStore(sharingServerWith: cloud.server),
                                 at: HookPoint.beforeAvailability(2)) { () -> Void in
            probe.state = bStore.read(SyncCoordinator.stateFileName).flatMap { (data: Data) -> SyncState? in
                SyncState.decode(data)
            }
            probe.files = SyncAppTests.files(bStore)
            if let app = target.app {
                probe.levelOneApplied = SyncAppTests.record(app, level: 1) != nil
            }
            probe.image = self.diskImage(of: bStore)
        }
        let b: Device = makeDevice({ () -> any SyncStore in hooked }, files: bStore)
        target.app = b.app
        b.app.progress.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 7, seconds: 700, hints: 0)
        let bFiles: [String: Data] = SyncAppTests.files(b.files)

        let result: SyncPassResult? = await pass(b)
        XCTAssertEqual(result?.outcome, SyncOutcome.synced)
        XCTAssertTrue(hooked.fired)
        XCTAssertEqual(probe.state, SyncState(userHash: "user-1", hasSynced: true, halt: nil),
                       "the binding was on disk before step C")
        XCTAssertEqual(probe.levelOneApplied, false, "nothing of the account was applied before the binding")
        XCTAssertEqual(probe.files ?? [:], bFiles, "no store or slot file was written before the binding")
        XCTAssertEqual(SyncAppTests.record(b.app, level: 1)?.completed, true, "the pass then applied the download")

        // The process is killed at that moment; the next launch is on another account. The binding survived, so the
        // pass halts: nothing of user-1 reaches user-2 and nothing of user-2 is merged in.
        let image: FileStore = try XCTUnwrap(probe.image)
        let other = Cloud()
        other.server.setAccount(SyncAvailability.available(userHash: "user-2"))
        let relaunched: Device = makeDevice(other, files: image)
        XCTAssertEqual(relaunched.app.sync.state.userHash, "user-1")
        let halted: SyncPassResult? = await pass(relaunched)
        XCTAssertEqual(halted?.outcome, SyncOutcome.halted(SyncHalt.accountChanged))
        XCTAssertFalse(relaunched.app.settings.iCloudSync)
        XCTAssertEqual(other.server.keys, [], "nothing reached user-2")
        XCTAssertEqual(other.made.last?.callCount(.fetchAll) ?? -1, 0)
        XCTAssertNil(SyncAppTests.record(relaunched.app, level: 1))

        // The original devices (still on user-1) converge: A takes B's level 7, then both are quiet.
        await pass(a)
        XCTAssertEqual(SyncAppTests.record(a.app, level: 7)?.completed, true)
        await assertQuiet([a, b])
    }

    @MainActor
    func testFailedBindingWriteAppliesAndUploadsNothingAndAnotherAccountInheritsNothing() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        a.app.storeSave(SyncAppTests.save(SyncAppTests.levelRequest(5)), refreshRecent: true, now: SyncAppTests.t0)
        await pass(a)
        let serverKeys: [String] = cloud.server.keys
        let serverProgress: SyncDocument? = cloud.server.document("progress")

        let b: Device = makeDevice(cloud)
        b.app.progress.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 7, seconds: 700, hints: 0)
        let bFiles: [String: Data] = SyncAppTests.files(b.files)
        b.files.protectedNames = [SyncCoordinator.stateFileName]
        let result: SyncPassResult? = await pass(b)
        b.files.protectedNames = []

        XCTAssertEqual(result?.outcome, SyncOutcome.checkpointFailed)
        XCTAssertEqual(result?.uploaded ?? ["missing result"], [])
        XCTAssertNil(SyncAppTests.record(b.app, level: 1), "the download was not applied")
        XCTAssertFalse(b.app.slotKeys.contains(SaveSlot.main))
        XCTAssertTrue(b.app.history.log.records.isEmpty)
        XCTAssertEqual(SyncAppTests.files(b.files), bFiles, "no store or slot file was written")
        XCTAssertFalse(b.files.exists(SyncCoordinator.stateFileName))
        XCTAssertEqual(cloud.made.last?.savedKeys ?? ["missing store"], [], "nothing was uploaded")
        XCTAssertEqual(cloud.server.keys, serverKeys)
        XCTAssertEqual(cloud.server.document("progress"), serverProgress)
        // This session: the binding holds in memory and the failed write stops every further pass.
        XCTAssertEqual(b.app.sync.state, SyncState(userHash: "user-1", hasSynced: true, halt: nil))
        XCTAssertTrue(b.files.sessionWriteFailed)
        XCTAssertEqual(b.app.sync.trigger(SyncTrigger.gameEnded), SyncTriggerResult.idle(SyncIdleReason.writeFailed))
        XCTAssertTrue(b.app.settings.iCloudSync, "a failed write is not a halt")

        // The next launch is on another account: no binding on disk, and none of user-1's data either.
        let other = Cloud()
        other.server.setAccount(SyncAvailability.available(userHash: "user-2"))
        let relaunched: Device = makeDevice(other, files: FileStore(directory: b.files.directory))
        XCTAssertEqual(relaunched.app.sync.state, SyncState())
        let next: SyncPassResult? = await pass(relaunched)
        XCTAssertEqual(next?.outcome, SyncOutcome.synced)
        XCTAssertEqual(relaunched.app.sync.state.userHash, "user-2")
        XCTAssertNil(SyncAppTests.record(relaunched.app, level: 1))
        XCTAssertEqual(SyncAppTests.record(relaunched.app, level: 7)?.completed, true)
        XCTAssertFalse(relaunched.app.slotKeys.contains(SaveSlot.main))
        XCTAssertEqual(other.server.keys, ["progress"], "none of user-1's documents reached user-2")
        await assertQuiet([relaunched])
    }

    @MainActor
    func testAccountSwitchAfterADownloadOnlyFetchAppliesNothing() async {
        let cloud = Cloud()
        let a: Device = makeDevice(cloud)
        SyncAppTests.finishLevel(a.app, 1, seconds: 300)
        await pass(a)

        // B's second fetch is followed by a switch to another account, before B's step C.
        let server: InMemorySyncStore = cloud.server
        let hooked = HookedStore(base: InMemorySyncStore(sharingServerWith: cloud.server),
                                 at: HookPoint.afterFetch(2)) { () -> Void in
            server.setAccount(SyncAvailability.available(userHash: "user-2"))
        }
        let b: Device = makeDevice({ () -> any SyncStore in hooked })
        let first: SyncPassResult? = await pass(b)
        XCTAssertEqual(first?.outcome, SyncOutcome.synced)
        XCTAssertEqual(SyncAppTests.record(b.app, level: 1)?.completed, true)

        SyncAppTests.finishLevel(a.app, 2, seconds: 222)
        await pass(a)
        let bFiles: [String: Data] = SyncAppTests.files(b.files)
        let saved: [String] = hooked.base.savedKeys
        // B has nothing to upload: this pass would only download level 2.
        let halted: SyncPassResult? = await pass(b)
        XCTAssertTrue(hooked.fired)
        XCTAssertEqual(halted?.outcome, SyncOutcome.halted(SyncHalt.accountChanged), "not reported as synced")
        XCTAssertNil(SyncAppTests.record(b.app, level: 2), "the previous account's download was not applied")
        XCTAssertEqual(b.app.history.log.records.count, 1)
        var after: [String: Data] = SyncAppTests.files(b.files)
        after["settings.json"] = bFiles["settings.json"]
        XCTAssertEqual(after, bFiles, "only the switch itself was written")
        XCTAssertEqual(hooked.base.savedKeys, saved)
        XCTAssertFalse(b.app.settings.iCloudSync)
        XCTAssertEqual(b.app.sync.state, SyncState(userHash: "user-1", hasSynced: true, halt: SyncHalt.accountChanged))

        // A (its store instance never saw user-2) is still quiet on user-1.
        server.setAccount(SyncAvailability.available(userHash: "user-1"))
        await assertQuiet([a])
    }
}
