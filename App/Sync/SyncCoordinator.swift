import Foundation
import SudokuCore

/// What asks for a sync pass (sync plan B4, Y2 redesign §11 Y3b). No timers and no background work: only these.
enum SyncTrigger: Hashable {
    /// The app's first frame is on screen (`RootView`'s task).
    case launch
    /// The scene became active again.
    case sceneActive
    /// A game ended (completed or skipped): exempt from the throttle, so the result reaches the other devices soon.
    case gameEnded
    /// A game was paused or left (`GameModel.pause`).
    case pauseOrLeave
    /// The user turned 「iCloud 同步」 on (`AppModel.setSyncEnabled(true)`): exempt from the throttle.
    case enabled

    /// True for the triggers the 30 s throttle does not apply to.
    var bypassesThrottle: Bool {
        switch self {
        case .gameEnded, .enabled:
            return true
        case .launch, .sceneActive, .pauseOrLeave:
            return false
        }
    }
}

/// Why `SyncCoordinator.trigger` did not start a pass.
enum SyncIdleReason: Hashable {
    /// No sync store in this build or launch (production until the CloudKit adapter exists; always under UI tests,
    /// XCTest and the simulator unless a test injects one).
    case noStore
    /// 「iCloud 同步」 is off.
    case switchedOff
    /// `sync/state.json` holds a halt (account changed, zone deleted) until the user turns sync on again.
    case halted
    /// K20 / S8: the v0.1 migration is incomplete in this session (its legacy files are protected).
    case migrationIncomplete
    /// K20 / S8: `sync/state.json` exists but could not be read (it may hide a halt).
    case stateUnreadable
    /// K20 / S8: a store, save-slot or `sync/state.json` write or delete failed in this session (sticky).
    case writeFailed
    /// One pass at a time: a pass is running (a throttled trigger is dropped).
    case passRunning
    /// Less than `SyncCoordinator.throttleSeconds` since the last pass started.
    case throttled
    /// The server asked to wait (`SyncPassResult.retryAfter`, kept in memory only, §9).
    case retryAfter
}

/// What `SyncCoordinator.trigger` did.
enum SyncTriggerResult: Hashable {
    /// A pass started.
    case started
    /// A pass is running; one more pass (exempt from the throttle) follows it.
    case queued
    /// Nothing started.
    case idle(SyncIdleReason)
}

/// The account-binding checkpoint of a pass (M-01) could not write `sync/state.json`: the pass stops before step C.
private enum SyncCheckpointFailure: Error {
    case stateNotWritten
}

/// Builds the sync store of one account. Called again after `SyncState.resetForEnable()` (sync turned on again), so
/// that a store bound to an earlier account (`.accountChanged` for good) is replaced (§3.5, §11 Y3b).
typealias SyncStoreFactory = () -> any SyncStore

/// Runs sync passes for the app (Y2 redesign §11 Y3b): decides when a pass may run, runs one at a time on a
/// `SyncEngine`, and keeps `sync/state.json`.
///
/// - Triggers (B4): launch after the first frame, scene active, game end, pause / leave, toggle on. At most one pass
///   per 30 s, except after a game end or the toggle turning on; a pass that ends with a conflict is followed by one
///   immediate second pass (`SyncEngine.runResolvingConflict`). A game end or toggle-on during a pass queues one more
///   pass after it.
/// - Guard (S8 / K20), checked before a pass starts and again, synchronously, at the start of step C: a store exists,
///   the toggle is on, no halt, the v0.1 migration is complete, `sync/state.json` was readable, and no file write or
///   delete failed in this session.
/// - Account binding (M-01 / DATA-01): when a pass's fetch binds the account (first sync, or the first after
///   `resetForEnable`), the engine's checkpoint step writes `sync/state.json` here, on the main actor, before step C
///   may read or write a store. A failed write (or a pass turned off meanwhile) stops the pass: nothing downloaded is
///   applied and nothing is uploaded, and the failed write latches `sessionWriteFailed`. So a relaunch on another
///   account always finds the account whose data this device may hold (and halts), or finds no binding and no data.
/// - Step C runs here on the main actor with no `await` inside: the stores are read as they are now, the planner runs
///   against the documents just fetched with the slot of the game on screen pinned (`AppModel.syncPinnedSlots`),
///   and the plan is applied.
/// - Toggle off cancels the running pass; its step C applies nothing, and its result is ignored (one upload already
///   in flight may finish, N4). A later pass waits for the cancelled one to end, so passes never overlap.
/// - A halt (`.accountChanged`, `.zoneDeleted`) is persisted and turns 「iCloud 同步」 off (B4). Turning it on again
///   resets the state (`resetForEnable`) and makes a new store and engine.
///
/// The store comes from a factory: production passes `SyncCoordinator.productionStoreFactory(config:)`, which is nil
/// in this build (there is no CloudKit adapter yet) and stays nil under UI tests, XCTest and the simulator. Hosted
/// tests inject an `InMemorySyncStore` factory.
@MainActor
final class SyncCoordinator {
    /// B4: at most one pass per 30 s unless a game ended.
    static let throttleSeconds: TimeInterval = 30
    /// The folder of the sync state (excluded from device backup, B2), inside the data directory.
    static let stateDirectory: String = "sync"
    /// `FileStore` name of the state file.
    static let stateFileName: String = "sync/state.json"

    private let files: FileStore
    private let makeStore: SyncStoreFactory?
    private weak var app: AppModel?

    /// The store and engine of the current account; made on the first pass and again after sync is turned on.
    private var engine: SyncEngine?
    /// The persisted state (also kept in memory when its write failed, so a halt holds for the session).
    private(set) var state: SyncState
    /// K20: `sync/state.json` exists but did not decode (or is newer than this build). No pass runs until the user
    /// turns sync on again, which replaces it with a fresh state.
    private(set) var stateUnreadable: Bool

    private var running: Task<Void, Never>? = nil
    /// A pass cancelled by toggle off that may still be finishing (one in-flight upload, N4); the next pass waits for it.
    private var cancelled: Task<Void, Never>? = nil
    /// Bumped by toggle off: a pass of an older generation applies nothing and its result is dropped.
    private var generation: Int = 0
    private var rerunRequested: Bool = false
    private var lastPassStartedAt: Date? = nil
    private var retryNotBefore: Date? = nil

    /// The result of the last finished pass (tests; never shown in the UI, B4 / Q9).
    private(set) var lastResult: SyncPassResult? = nil
    /// The clock of the throttle and retry-after (tests replace it).
    var now: () -> Date = { Date() }

    init(files: FileStore, makeStore: SyncStoreFactory?) {
        self.files = files
        self.makeStore = makeStore
        let loaded: (state: SyncState, unreadable: Bool) = SyncCoordinator.loadState(files: files)
        self.state = loaded.state
        self.stateUnreadable = loaded.unreadable
    }

    /// Absent: a device that never synced. Present but unreadable or newer: K20, no pass this session.
    private static func loadState(files: FileStore) -> (state: SyncState, unreadable: Bool) {
        let name: String = SyncCoordinator.stateFileName
        guard files.exists(name) else {
            return (state: SyncState(), unreadable: false)
        }
        if let data = files.read(name), let decoded = SyncState.decode(data) {
            return (state: decoded, unreadable: false)
        }
        NSLog("SyncCoordinator: %@ is unreadable; sync stays off for this session", name)
        return (state: SyncState(), unreadable: true)
    }

    /// Connects the app once its stores are loaded (B2 "Order at launch": only then may sync start). A halt that
    /// survived a failed settings write turns the toggle off now.
    func attach(_ app: AppModel) {
        self.app = app
        if state.halt != nil && app.settings.iCloudSync {
            app.settings.setICloudSync(false)
        }
    }

    // MARK: - Gate (B6, Y4a)

    /// True only where a real (CloudKit) store may be built: never under UI tests, XCTest or the simulator (CI builds
    /// unsigned, without the entitlement).
    nonisolated static func realStoreAllowed(config: UITestConfig) -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        if config.isUITest { return false }
        if SyncCoordinator.isRunningUnderXCTest { return false }
        return true
        #endif
    }

    /// True inside an XCTest process (hosted app tests, UI-test runner).
    nonisolated static var isRunningUnderXCTest: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return true }
        return NSClassFromString("XCTestCase") != nil
    }

    /// The store factory of a production launch. nil in this build: the CloudKit adapter is slice Y4a, which returns
    /// its store here when `realStoreAllowed(config:)` is true.
    nonisolated static func productionStoreFactory(config: UITestConfig) -> SyncStoreFactory? {
        guard SyncCoordinator.realStoreAllowed(config: config) else { return nil }
        return nil
    }

    // MARK: - Triggers

    /// Why no pass may run now, or nil (S8 / K20). Also re-checked at the start of step C.
    func blockReason() -> SyncIdleReason? {
        guard makeStore != nil, let app = app else { return SyncIdleReason.noStore }
        if !app.settings.iCloudSync { return SyncIdleReason.switchedOff }
        if app.migrationIncomplete { return SyncIdleReason.migrationIncomplete }
        if stateUnreadable { return SyncIdleReason.stateUnreadable }
        if app.sessionWriteFailed { return SyncIdleReason.writeFailed }
        if state.halt != nil { return SyncIdleReason.halted }
        return nil
    }

    /// Asks for a pass (B4). Starts one unless the guard blocks it, a pass is running (a game end or toggle-on then
    /// queues one more), the server asked to wait, or the throttle applies.
    @discardableResult
    func trigger(_ reason: SyncTrigger) -> SyncTriggerResult {
        if let blocked = blockReason() {
            return SyncTriggerResult.idle(blocked)
        }
        if running != nil {
            if reason.bypassesThrottle {
                rerunRequested = true
                return SyncTriggerResult.queued
            }
            return SyncTriggerResult.idle(SyncIdleReason.passRunning)
        }
        let time: Date = now()
        if reason != SyncTrigger.enabled, let notBefore = retryNotBefore, time < notBefore {
            return SyncTriggerResult.idle(SyncIdleReason.retryAfter)
        }
        if !reason.bypassesThrottle, let last = lastPassStartedAt,
           time.timeIntervalSince(last) < SyncCoordinator.throttleSeconds {
            return SyncTriggerResult.idle(SyncIdleReason.throttled)
        }
        start(at: time)
        return SyncTriggerResult.started
    }

    /// Toggle off: the running pass is cancelled and nothing of it is applied or kept (§7 "Toggle off during a pass").
    func disable() {
        generation += 1
        rerunRequested = false
        if let task = running {
            task.cancel()
            cancelled = task
        }
        running = nil
    }

    /// Toggle on (the user's explicit choice, B4): forget the account and the zone, clear a halt, replace an
    /// unreadable state file (K20 blocks only until the user turns sync on again), make a new store and engine on the
    /// next pass, and run one now.
    func enable() {
        disable()
        // No store in this launch (this build's production, UI tests): nothing to reset, and no `sync/` is written.
        guard makeStore != nil else { return }
        var fresh: SyncState = state
        fresh.resetForEnable()
        if persist(fresh) {
            stateUnreadable = false
        }
        engine = nil
        retryNotBefore = nil
        trigger(SyncTrigger.enabled)
    }

    /// Waits until no pass is running or finishing (tests).
    func waitUntilIdle() async {
        while true {
            if let task = running {
                await task.value
                continue
            }
            if let task = cancelled {
                cancelled = nil
                await task.value
                continue
            }
            return
        }
    }

    // MARK: - One pass

    private func start(at time: Date) {
        if engine == nil, let make = makeStore {
            engine = SyncEngine(store: make())
        }
        guard let engine = engine else { return }
        lastPassStartedAt = time
        let pass: Int = generation
        let startState: SyncState = state
        let previous: Task<Void, Never>? = cancelled
        let coordinator: SyncCoordinator = self
        running = Task { @MainActor in
            if let previous = previous {
                await previous.value
            }
            let result: SyncPassResult = await engine.runResolvingConflict(
                state: startState,
                checkpoint: { (bound: SyncState) async throws -> Void in
                    try await coordinator.checkpoint(bound, pass: pass)
                },
                exchange: { (documents: [SyncDocument]) async throws -> SyncExchangeResult in
                    return try await coordinator.exchange(documents, pass: pass)
                })
            coordinator.finish(result, pass: pass)
        }
    }

    /// Step B1 (M-01): makes the account binding of this pass durable before step C. Throws `CancellationError` when
    /// the pass was cancelled or the guard no longer holds (nothing is written then), and `SyncCheckpointFailure` when
    /// `sync/state.json` could not be written (the state is still kept in memory, and the failed write latches
    /// `sessionWriteFailed`, so this session runs no further pass).
    private func checkpoint(_ bound: SyncState, pass: Int) throws {
        guard pass == generation, !Task.isCancelled, blockReason() == nil, app != nil else {
            throw CancellationError()
        }
        guard persist(bound) else {
            throw SyncCheckpointFailure.stateNotWritten
        }
    }

    /// Step C (§3.1): one synchronous call on the main actor. Throws `CancellationError` when the pass was cancelled
    /// or the guard no longer holds (nothing is read or written then).
    private func exchange(_ documents: [SyncDocument], pass: Int) throws -> SyncExchangeResult {
        guard pass == generation, !Task.isCancelled, blockReason() == nil, let app = app else {
            throw CancellationError()
        }
        return try app.syncExchange(documents)
    }

    private func finish(_ result: SyncPassResult, pass: Int) {
        // Turned off meanwhile: nothing of this pass is kept (a later toggle-on starts from a reset state anyway).
        guard pass == generation else { return }
        running = nil
        lastResult = result
        if result.state != state {
            persist(result.state)
        }
        if let seconds = result.retryAfter {
            retryNotBefore = now().addingTimeInterval(TimeInterval(seconds))
        }
        if case .halted = result.outcome {
            // B4: account switched or zone deleted -> sync turns itself off; the store is not used again.
            rerunRequested = false
            engine = nil
            app?.settings.setICloudSync(false)
            return
        }
        if rerunRequested {
            rerunRequested = false
            if blockReason() == nil {
                let time: Date = now()
                if let notBefore = retryNotBefore, time < notBefore { return }
                start(at: time)
            }
        }
    }

    // MARK: - sync/state.json

    /// Keeps `newState` in memory and writes it (sorted-keys JSON) into `sync/`, which is excluded from device backup
    /// (B2: a restored backup starts with a clean first sync). A failed write latches the session's write failure
    /// (`FileStore.sessionWriteFailed`), so this session runs no further pass; the state in memory (a halt included)
    /// still holds. Returns true when the file was written.
    @discardableResult
    private func persist(_ newState: SyncState) -> Bool {
        state = newState
        guard let data = newState.encoded() else {
            files.noteWriteFailure()
            return false
        }
        prepareStateDirectory()
        guard files.write(data, to: SyncCoordinator.stateFileName) else { return false }
        excludeFromBackup(files.url(SyncCoordinator.stateFileName))
        return true
    }

    /// Creates `sync/` (a failure surfaces as the failed write that follows) and excludes it from backup.
    private func prepareStateDirectory() {
        let folder: URL = files.directory.appendingPathComponent(SyncCoordinator.stateDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        excludeFromBackup(folder)
    }

    private func excludeFromBackup(_ url: URL) {
        var target: URL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }
}
