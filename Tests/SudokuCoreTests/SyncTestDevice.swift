import Foundation
import SudokuCore

// Y2 redesign, slice Y2c: simulated devices for `SyncEngineTests` and `SyncPropertyTests`. Several devices share one
// in-memory server (`InMemorySyncStore(sharingServerWith:)`); each has its own store instance, engine, persisted
// `SyncState` and local files. A device's exchange step does in memory what the app's step C does on disk (§11 Y3a):
// read the files, `SyncPlanner.plan`, back up, write. Tests run passes one after another (a device's files are
// only touched by its own pass, or between passes), so the `@unchecked Sendable` classes below need no lock beyond
// the hooks'.

enum SyncTestError: Error {
    case exchangeFailed
    case stateWriteFailed
}

/// Hooks a test can put around one device's store calls (one pass at a time; `SyncTestDevice.sync` clears them).
typealias SyncFetchHook = @Sendable () async throws -> Void
/// `index`: 1-based number of the `save` call in this pass; `key`: the document key.
typealias SyncSaveHook = @Sendable (_ index: Int, _ key: String) async throws -> Void

/// A `SyncStore` around one `InMemorySyncStore` instance, with hooks: after the fetch (another device's whole pass,
/// a deleted zone, a switched account, a cancelled task), before a save (a failure that keeps the write out) and after
/// a save (a lost response: the write happened, the caller hears an error).
final class SyncTestStore: SyncStore, @unchecked Sendable {
    let base: InMemorySyncStore
    private let lock = NSLock()
    private var afterFetchHook: SyncFetchHook? = nil
    private var beforeSaveHook: SyncSaveHook? = nil
    private var afterSaveHook: SyncSaveHook? = nil
    private var saveIndex: Int = 0

    init(_ base: InMemorySyncStore) {
        self.base = base
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func setHooks(afterFetch: SyncFetchHook? = nil, beforeSave: SyncSaveHook? = nil,
                  afterSave: SyncSaveHook? = nil) {
        locked {
            afterFetchHook = afterFetch
            beforeSaveHook = beforeSave
            afterSaveHook = afterSave
            saveIndex = 0
        }
    }

    func clearHooks() {
        setHooks()
    }

    private func takeAfterFetch() -> SyncFetchHook? {
        return locked {
            let hook = afterFetchHook
            afterFetchHook = nil
            return hook
        }
    }

    private func nextSave() -> (index: Int, before: SyncSaveHook?, after: SyncSaveHook?) {
        return locked {
            saveIndex += 1
            return (index: saveIndex, before: beforeSaveHook, after: afterSaveHook)
        }
    }

    func availability() async -> SyncAvailability {
        return await base.availability()
    }

    func fetchAll(createZone: Bool) async throws -> [SyncDocument] {
        let documents: [SyncDocument] = try await base.fetchAll(createZone: createZone)
        if let hook = takeAfterFetch() {
            try await hook()
        }
        return documents
    }

    func save(_ document: SyncDocument) async throws -> SyncSaveResult {
        let call = nextSave()
        if let hook = call.before {
            try await hook(call.index, document.key)
        }
        let result: SyncSaveResult = try await base.save(document)
        if let hook = call.after {
            try await hook(call.index, document.key)
        }
        return result
    }
}

/// The local files of one device, in memory: what `progress.json`, `infinite.json`, `history.json` and the save slots
/// hold. `unreadable` names document keys whose local side reads as `.unreadable` (S3).
struct SyncTestFiles: Hashable {
    var progress: LevelProgress = LevelProgress()
    var infinite: InfiniteProgress = InfiniteProgress()
    var history: HistoryLog = HistoryLog()
    var saves: [String: SaveGame] = [:]
    var unreadable: Set<String> = []

    /// `SyncLocal` as the app builds it at the start of step C.
    var local: SyncLocal {
        var saveDocs: [String: SyncLocalDoc<SaveGame>] = [:]
        for (slot, save) in saves {
            let doc: SyncLocalDoc<SaveGame> = unreadable.contains(SyncDocuments.saveKey(slot: slot))
                ? SyncLocalDoc<SaveGame>.unreadable : SyncLocalDoc<SaveGame>.value(save)
            saveDocs[slot] = doc
        }
        let progressDoc: SyncLocalDoc<LevelProgress> = unreadable.contains(SyncDocuments.progressKey)
            ? SyncLocalDoc<LevelProgress>.unreadable : SyncLocalDoc<LevelProgress>.value(progress)
        let infiniteDoc: SyncLocalDoc<InfiniteProgress> = unreadable.contains(SyncDocuments.infiniteKey)
            ? SyncLocalDoc<InfiniteProgress>.unreadable : SyncLocalDoc<InfiniteProgress>.value(infinite)
        let historyDoc: SyncLocalDoc<[HistoryRecord]> = unreadable.contains(SyncDocuments.historyKey)
            ? SyncLocalDoc<[HistoryRecord]>.unreadable : SyncLocalDoc<[HistoryRecord]>.value(history.records)
        return SyncLocal(progress: progressDoc, infinite: infiniteDoc, history: historyDoc, saves: saveDocs)
    }

    /// The documents these files make (this build's encodings; empty data makes none): what a converged server holds.
    var projection: [String: Data] {
        var result: [String: Data] = [:]
        if !progress.records.isEmpty {
            result[SyncDocuments.progressKey] = SyncDocuments.encode(.progress(progress)) ?? Data()
        }
        if !infinite.stats.isEmpty || !infinite.cursors.isEmpty {
            result[SyncDocuments.infiniteKey] = SyncDocuments.encode(.infinite(infinite)) ?? Data()
        }
        if !history.records.isEmpty {
            result[SyncDocuments.historyKey] = SyncDocuments.encode(.history(history.records)) ?? Data()
        }
        for (slot, save) in saves {
            let wire = SyncedSave(syncing: save, fallbackUpdatedAt: save.updatedAt ?? 0)
            result[SyncDocuments.saveKey(slot: slot)] = SyncDocuments.encode(.save(slot: slot, wire)) ?? Data()
        }
        return result
    }

    /// What Y3a's `apply` does with a plan, in its order: back up, retire and write slots, infinite, progress,
    /// history. Returns the backed-up saves by slot (`sync-replaced/`).
    mutating func apply(_ plan: SyncPlan) -> [String: SaveGame] {
        var backups: [String: SaveGame] = [:]
        for slot in plan.backUpSlots {
            if let save = saves[slot] { backups[slot] = save }
        }
        for slot in plan.retireSlots {
            saves[slot] = nil
        }
        for (slot, save) in plan.writeSaves {
            saves[slot] = save
        }
        if let value = plan.infinite { infinite = value }
        if let value = plan.progress { progress = value }
        if let value = plan.history { history = HistoryLog(records: value) }
        return backups
    }
}

/// What a server holds, as values (`nil` = no document): for P2 and convergence checks.
struct SyncServerValues {
    var progress: LevelProgress?
    var infinite: InfiniteProgress?
    var history: [HistoryRecord]?
    /// Every document of a known type, payloads as stored, minus `empty` saves (an empty slot equals no file).
    var projection: [String: Data]
    /// Undecodable known-type documents (none expected in the property tests).
    var unreadable: [String]
    /// Every key on the server, sorted.
    var keys: [String]

    init(_ store: InMemorySyncStore) {
        let allKeys: [String] = store.keys
        self.keys = allKeys
        var projection: [String: Data] = [:]
        var unreadable: [String] = []
        for key in allKeys {
            guard let document = store.document(key), SyncDocuments.kind(of: key) != nil else { continue }
            guard let content = SyncDocuments.decode(document) else {
                unreadable.append(key)
                continue
            }
            switch content {
            case .progress(let value):
                progress = value
            case .infinite(let value):
                infinite = value
            case .history(let value):
                history = value
            case .save(_, let entry):
                if entry.isTombstone { continue }
            }
            projection[key] = document.payload
        }
        self.projection = projection
        self.unreadable = unreadable
    }

    /// The live saves on the server, by slot.
    func liveSaves(_ store: InMemorySyncStore) -> [String: SaveGame] {
        var result: [String: SaveGame] = [:]
        for key in projection.keys {
            guard case .save(let slot)? = SyncDocuments.kind(of: key), let document = store.document(key),
                  case .save(_, let entry)? = SyncDocuments.decode(document), let save = entry.save else { continue }
            result[slot] = save
        }
        return result
    }
}

/// One device: its store instance (on the shared server), its engine (one per launch), its `sync/state.json` (which
/// goes through JSON after every pass, as it will in the app), its files and its `sync-replaced/` folder.
final class SyncTestDevice: @unchecked Sendable {
    let name: String
    private(set) var server: InMemorySyncStore
    private(set) var store: SyncTestStore
    private(set) var engine: SyncEngine
    var state: SyncState = SyncState()
    var files: SyncTestFiles = SyncTestFiles()
    /// `sync-replaced/`: one file per slot, newest wins.
    var replaced: [String: SaveGame] = [:]
    var pinned: Set<String> = []
    /// Seconds this device's clock is ahead (negative: behind).
    var clockOffset: Int = 0

    /// The next exchange throws (a failed backup or file write: `.applyFailed`).
    var failNextExchange: Bool = false
    /// The next exchange finds sync turned off and throws `CancellationError` before reading anything.
    var cancelNextExchange: Bool = false
    /// `sync/state.json` cannot be written (M-01): the checkpoint step throws and the end-of-pass write changes
    /// nothing, so `state` (the disk) keeps what it held. Also models a process killed before any state write landed.
    var stateWritesFail: Bool = false
    /// Runs inside the next checkpoint step, after the binding was written (or not), before the engine goes on
    /// (cleared by `sync`).
    var onNextCheckpoint: (@Sendable () -> Void)? = nil

    /// Checkpoint steps so far, and the states they made durable (in order).
    private(set) var checkpointCount: Int = 0
    private(set) var checkpointed: [SyncState] = []
    /// The next exchange plans against these documents instead of the fetched ones (a caller that breaks the
    /// exchange contract).
    var planNextExchangeAgainst: [SyncDocument]? = nil

    /// Exchange calls so far (for "never called" checks).
    private(set) var exchangeCount: Int = 0
    /// The plan of the last exchange that planned (nil when the last pass did not reach planning).
    private(set) var lastPlan: SyncPlan? = nil
    /// False once a `SyncState` did not survive its JSON round trip.
    private(set) var stateCodingHeld: Bool = true

    /// A new device on `server`'s account (the device makes its own store instance on that server).
    init(_ name: String, on server: InMemorySyncStore) {
        self.name = name
        let instance = InMemorySyncStore(sharingServerWith: server)
        let testStore = SyncTestStore(instance)
        self.server = instance
        self.store = testStore
        self.engine = SyncEngine(store: testStore)
    }

    /// The app was relaunched: a new engine (the quota flag is forgotten), same store instance.
    func relaunch() {
        engine = SyncEngine(store: store)
    }

    /// The process ended and the app launched again on `server`'s account (possibly another account than before):
    /// new store instance and engine; `state` and `files` are what was on disk; in-memory flags are reset.
    func restart(on other: InMemorySyncStore) {
        let instance = InMemorySyncStore(sharingServerWith: other)
        server = instance
        store = SyncTestStore(instance)
        engine = SyncEngine(store: store)
        stateWritesFail = false
        onNextCheckpoint = nil
    }

    /// The user turned sync on again: the state is reset and the store and engine are recreated (§11 Y3b).
    func reenable() {
        state.resetForEnable()
        let instance = InMemorySyncStore(sharingServerWith: server)
        server = instance
        store = SyncTestStore(instance)
        engine = SyncEngine(store: store)
    }

    /// One pass; hooks set on `store` apply to this pass only.
    @discardableResult
    func sync() async -> SyncPassResult {
        lastPlan = nil
        let result: SyncPassResult = await engine.run(
            state: state,
            checkpoint: { [self] (bound: SyncState) async throws -> Void in try self.checkpoint(bound) },
            exchange: { [self] (documents: [SyncDocument]) async throws -> SyncExchangeResult in
                try self.exchange(documents)
            })
        store.clearHooks()
        onNextCheckpoint = nil
        persist(result.state)
        return result
    }

    /// One pass plus the immediate re-run after a conflict (§3.1).
    @discardableResult
    func syncResolvingConflict() async -> SyncPassResult {
        lastPlan = nil
        let result: SyncPassResult = await engine.runResolvingConflict(
            state: state,
            checkpoint: { [self] (bound: SyncState) async throws -> Void in try self.checkpoint(bound) },
            exchange: { [self] (documents: [SyncDocument]) async throws -> SyncExchangeResult in
                try self.exchange(documents)
            })
        store.clearHooks()
        onNextCheckpoint = nil
        persist(result.state)
        return result
    }

    private func persist(_ newState: SyncState) {
        if stateWritesFail { return }
        if let data = newState.encoded(), let back = SyncState.decode(data), back == newState {
            state = back
        } else {
            stateCodingHeld = false
            state = newState
        }
    }

    /// Step B1 (M-01): the binding goes to disk (`state`) before the engine may exchange.
    func checkpoint(_ bound: SyncState) throws {
        checkpointCount += 1
        let hook: (@Sendable () -> Void)? = onNextCheckpoint
        onNextCheckpoint = nil
        defer { hook?() }
        if stateWritesFail {
            throw SyncTestError.stateWriteFailed
        }
        persist(bound)
        checkpointed.append(state)
    }

    /// Step C.
    func exchange(_ documents: [SyncDocument]) throws -> SyncExchangeResult {
        exchangeCount += 1
        if cancelNextExchange {
            cancelNextExchange = false
            throw CancellationError()
        }
        if failNextExchange {
            failNextExchange = false
            throw SyncTestError.exchangeFailed
        }
        let server: [SyncDocument] = planNextExchangeAgainst ?? documents
        planNextExchangeAgainst = nil
        let plan: SyncPlan = SyncPlanner.plan(local: files.local, server: server, pinnedSlots: pinned)
        let backups: [String: SaveGame] = files.apply(plan)
        for (slot, save) in backups {
            replaced[slot] = save
        }
        lastPlan = plan
        return plan.exchangeResult
    }
}

// MARK: - Game fixtures

/// Games and history rows as the app makes them, on the classic fixture puzzle.
enum SyncFixtures {
    static let easy: Difficulty = Difficulty.preset(Preset.easy)
    static let hard: Difficulty = Difficulty.preset(Preset.hard)

    static func levelRequest(_ level: Int, difficulty: Difficulty = SyncFixtures.easy) -> GenerationRequest {
        return GenerationRequest(mode: .classic, difficulty: difficulty, source: .level(level))
    }

    static func infiniteRequest(_ index: Int, difficulty: Difficulty = SyncFixtures.easy) -> GenerationRequest {
        return GenerationRequest(mode: .classic, difficulty: difficulty, source: .infinite(index))
    }

    static func randomRequest(_ seed: UInt64) -> GenerationRequest {
        return GenerationRequest(mode: .classic, difficulty: SyncFixtures.easy, source: .random(seed))
    }

    /// A game in progress: one note and one correct digit on the classic fixture.
    static func game(_ request: GenerationRequest, seed: UInt64 = 0x0123_4567_89AB_CDEF,
                     startedAt: Int? = 1_700_000_000, updatedAt: Int? = 1_700_000_500,
                     elapsed: Int = 312) -> SaveGame {
        let puzzle = SamplePuzzles.classicFixture
        var state = GameState(puzzle: puzzle)
        var empties: [Int] = []
        for i in 0..<81 where puzzle.givens[i] == 0 { empties.append(i) }
        _ = state.toggleNote(3, at: empties[0])
        _ = state.setValue(puzzle.solution[empties[1]], at: empties[1], countMistake: true)
        return SaveGame(request: request, baseSeed: seed, state: state, elapsedSeconds: elapsed, noteMode: false,
                        selectedCell: nil, assisted: false, startedAt: startedAt, updatedAt: updatedAt)
    }

    /// The history row of `save`'s game ending with `outcome` at `endedAt`.
    static func row(_ save: SaveGame, _ outcome: HistoryOutcome = .completed, endedAt: Int,
                    streak: Int? = nil) -> HistoryRecord {
        return HistoryRecord(seq: 0, outcome: outcome, request: save.request, baseSeedHex: save.baseSeedHex,
                             startedAt: save.startedAt, endedAt: endedAt, seconds: save.elapsedSeconds,
                             mistakes: save.state.mistakes, hints: save.state.hintsUsed, assisted: save.isAssisted,
                             errorHints: true, newBest: false, streak: streak)
    }

    /// Level progress with these classic/easy levels completed.
    static func levels(_ numbers: [Int], seconds: Int = 100) -> LevelProgress {
        var progress = LevelProgress()
        for n in numbers {
            progress.markCompleted(mode: .classic, preset: .easy, level: n, seconds: seconds + n, hints: 0)
        }
        return progress
    }

    /// The completed classic/easy level numbers of `progress`, sorted.
    static func completedLevels(_ progress: LevelProgress?) -> [Int] {
        guard let progress = progress else { return [] }
        var result: [Int] = []
        for n in 1...200 where progress.record(mode: .classic, preset: .easy, level: n)?.completed == true {
            result.append(n)
        }
        return result
    }

    /// `min(maxStamp, max(now, previous + 1))` (§6): the stamp `AppModel.storeSave` writes over `previous`.
    static func stamp(now: Int, over previous: Int?) -> Int {
        guard let previous = previous else { return min(SyncedSave.maxStamp, max(0, now)) }
        let next: Int = previous < SyncedSave.maxStamp ? previous + 1 : SyncedSave.maxStamp
        return min(SyncedSave.maxStamp, max(now, next))
    }
}

/// Cancels the task this is called from (sync turned off while a pass runs: the coordinator cancels the pass task).
/// Call it only inside a task made for the pass (`Task { … }.value`), never in the test's own task.
func cancelCurrentSyncTask() {
    withUnsafeCurrentTask { task in
        task?.cancel()
    }
}
