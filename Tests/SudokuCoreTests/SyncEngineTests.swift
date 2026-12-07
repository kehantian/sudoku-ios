import XCTest
import SudokuCore

/// Sync plan B4 / B6 (slice Y2): the sync pass against `InMemorySyncStore`. Several engines on one store are
/// several devices on one account. One case per row of the B4 table, plus convergence, conflicts, unreadable
/// documents, the pinned slot and tombstones.
final class SyncEngineTests: XCTestCase {

    // MARK: - Devices and fixtures

    private enum ApplyError: Error { case backupFailed }

    private actor Suspension {
        private var suspended: CheckedContinuation<Void, Never>?
        private var observer: CheckedContinuation<Void, Never>?

        func pause() async {
            await withCheckedContinuation { continuation in
                suspended = continuation
                observer?.resume()
                observer = nil
            }
        }

        func waitUntilPaused() async {
            if suspended != nil { return }
            await withCheckedContinuation { observer = $0 }
        }

        func resume() {
            suspended?.resume()
            suspended = nil
        }
    }

    private struct SuspendedFetchStore: SyncStore {
        let store: InMemorySyncStore
        let suspension: Suspension

        func availability() async -> SyncAvailability { await store.availability() }

        func changes(since token: Data?, allowZoneCreation: Bool, expectedUserHash: String) async throws
            -> (changed: [SyncDocument], deleted: [String], token: Data?, zoneIdentity: Data) {
            let fetched = try await store.changes(since: token, allowZoneCreation: allowZoneCreation,
                                                  expectedUserHash: expectedUserHash)
            await suspension.pause()
            return fetched
        }

        func save(_ document: SyncDocument, zoneIdentity: Data, expectedUserHash: String) async throws
            -> SyncSaveResult {
            return try await store.save(document, zoneIdentity: zoneIdentity, expectedUserHash: expectedUserHash)
        }

        func delete(key: String, tag: Data?) async throws {
            try await store.delete(key: key, tag: tag)
        }
    }

    private struct AccountSwitchingBeforeFetchStore: SyncStore {
        let store: InMemorySyncStore
        let nextAccount: SyncAvailability

        func availability() async -> SyncAvailability {
            let current = await store.availability()
            store.setAccount(nextAccount)
            return current
        }

        func changes(since token: Data?, allowZoneCreation: Bool, expectedUserHash: String) async throws
            -> (changed: [SyncDocument], deleted: [String], token: Data?, zoneIdentity: Data) {
            return try await store.changes(since: token, allowZoneCreation: allowZoneCreation,
                                           expectedUserHash: expectedUserHash)
        }

        func save(_ document: SyncDocument, zoneIdentity: Data, expectedUserHash: String) async throws
            -> SyncSaveResult {
            return try await store.save(document, zoneIdentity: zoneIdentity, expectedUserHash: expectedUserHash)
        }

        func delete(key: String, tag: Data?) async throws {
            try await store.delete(key: key, tag: tag)
        }
    }

    private actor LocalFiles {
        var data: SyncSnapshot
        var state: SyncState
        var historyJournal: SyncHistoryJournal
        var pins: Set<String>
        var backups: [String: SyncedSave] = [:]
        var writeLog: [String] = []
        var failBackup: Bool
        var failHistoryWrite: Bool

        init(data: SyncSnapshot, state: SyncState, historyJournal: SyncHistoryJournal = SyncHistoryJournal(),
             pins: Set<String> = [], failBackup: Bool = false, failHistoryWrite: Bool = false) {
            self.data = data
            self.state = state
            self.historyJournal = historyJournal
            self.pins = pins
            self.failBackup = failBackup
            self.failHistoryWrite = failHistoryWrite
        }

        func apply(_ checkpoint: SyncApplyCheckpoint) throws -> SyncAppliedCheckpoint {
            return try checkpoint.apply(current: data, state: state, historyJournal: historyJournal,
                                        pinnedSlots: pins) {
                proposed, slots, staged, journal in
                if failBackup && !slots.isEmpty { throw ApplyError.backupFailed }
                for slot in slots { backups[slot] = data.saves[slot] }
                writeLog.append("journal")
                historyJournal = journal
                state = staged
                writeLog.append("history")
                if failHistoryWrite { throw ApplyError.backupFailed }
                data = proposed
                state.tombstones = proposed.tombstones
                return data
            }
        }

        func finish(_ result: SyncPassResult) -> SyncState {
            let previousState = state
            state = result.stateForPersistence(current: previousState)
            historyJournal = result.historyJournalForPersistence(current: historyJournal, state: previousState)
            return state
        }

        func emptyMainSlot(at now: Int) {
            let lastStamp = data.saves[SaveSlot.main]?.updatedAt
            if state.recordSlotEmptied(SaveSlot.main, at: now, lastSaveStamp: lastStamp) {
                data.saves[SaveSlot.main] = nil
            }
        }

        func recover(with snapshot: SyncSnapshot) {
            data = snapshot
            state.requireFullFetch()
        }
    }

    /// One device: its engine (one per launch), its local data and its `state.json` (which goes through JSON after
    /// every pass, as it will in the app).
    private struct Device {
        var engine: SyncEngine
        var data: SyncSnapshot = SyncSnapshot()
        var state: SyncState = SyncState()
        var historyJournal: SyncHistoryJournal = SyncHistoryJournal()

        init(_ store: InMemorySyncStore) {
            self.engine = SyncEngine(store: store)
        }

        mutating func relaunch(_ store: InMemorySyncStore) {
            engine = SyncEngine(store: store)
        }

        @discardableResult
        mutating func sync(now: Int = 1_705_000_000, pinned: Set<String> = [], enabled: Bool = true,
                           file: StaticString = #filePath, line: UInt = #line) async -> SyncPassResult {
            let files = LocalFiles(data: data, state: state, historyJournal: historyJournal, pins: pinned)
            let result = await engine.run(local: data, state: state, historyJournal: historyJournal,
                                          enabled: enabled, now: now) {
                try await files.apply($0)
            }
            data = await files.data
            state = await files.finish(result)
            historyJournal = await files.historyJournal
            if let bytes = state.encoded(), let back = SyncState.decode(bytes) {
                XCTAssertEqual(back, state, "state survives JSON", file: file, line: line)
                state = back
            } else {
                XCTFail("state does not survive JSON", file: file, line: line)
            }
            if let bytes = historyJournal.encoded(), let back = SyncHistoryJournal.decode(bytes) {
                XCTAssertEqual(back, historyJournal, "history journal survives JSON", file: file, line: line)
                historyJournal = back
            } else {
                XCTFail("history journal does not survive JSON", file: file, line: line)
            }
            return result
        }
    }

    private let easy: Difficulty = Difficulty.preset(Preset.easy)
    private let november: Int = 1_700_000_000   // 2023-11-14 UTC
    private let december: Int = 1_702_000_000   // 2023-12-08 UTC
    private let progressKey: String = "progress-classic-easy"

    private func complete(_ device: inout Device, level: Int, seconds: Int = 100, hints: Int = 0) {
        device.data.progress.markCompleted(mode: .classic, preset: .easy, level: level, seconds: seconds, hints: hints)
    }

    private func levels(_ device: Device) -> [String] {
        return device.data.progress.records.keys.sorted()
    }

    private func record(level: Int, endedAt: Int, seconds: Int = 10) -> HistoryRecord {
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(level))
        return HistoryRecord(seq: 0, outcome: HistoryOutcome.completed, request: request,
                             baseSeedHex: "000000000000BEEF", startedAt: endedAt - seconds, endedAt: endedAt,
                             seconds: seconds, mistakes: 0, hints: 0, assisted: false, errorHints: true,
                             newBest: false, streak: nil)
    }

    private func save(elapsed: Int, updatedAt: Int, source: SeedSource = .level(3)) -> SyncedSave {
        let p = SamplePuzzles.classicFixture
        var s = GameState(puzzle: p)
        var empties: [Int] = []
        for i in 0..<81 where p.givens[i] == 0 { empties.append(i) }
        s.toggleNote(3, at: empties[0])
        s.setValue(p.solution[empties[1]], at: empties[1], countMistake: true)
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: source)
        let game = SaveGame(request: request, baseSeed: 0x0123_4567_89AB_CDEF, state: s, elapsedSeconds: elapsed,
                            noteMode: false, selectedCell: nil, assisted: false, startedAt: 1_700_000_000,
                            updatedAt: updatedAt)
        return SyncedSave(updatedAt: updatedAt, save: game)
    }

    /// The progress document another device would write for these classic/easy levels.
    private func progressDocument(levels: [Int]) -> SyncDocument {
        var progress = LevelProgress()
        for level in levels {
            progress.markCompleted(mode: .classic, preset: .easy, level: level, seconds: 100, hints: 0)
        }
        let payload: Data = SyncDocuments.payloads(of: SyncSnapshot(progress: progress))[progressKey] ?? Data()
        return SyncDocument(key: progressKey, payload: payload, schema: SyncDocuments.currentSchema)
    }

    private func serverLevels(_ store: InMemorySyncStore) -> [String] {
        guard let document = store.document(progressKey),
              let progress = LevelProgress.decode(document.payload) else { return [] }
        return progress.records.keys.sorted()
    }

    private func serverSaveStamp(_ store: InMemorySyncStore, slot: String) -> Int? {
        guard let document = store.document(SyncDocuments.saveKey(slot: slot)) else { return nil }
        return SyncedSave.decode(document.payload)?.updatedAt
    }

    private func assertConverged(_ a: Device, _ b: Device, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.data.progress, b.data.progress, file: file, line: line)
        XCTAssertEqual(a.data.infinite, b.data.infinite, file: file, line: line)
        XCTAssertEqual(a.data.history, b.data.history, file: file, line: line)
        XCTAssertEqual(SyncDocuments.payloads(of: a.data), SyncDocuments.payloads(of: b.data), file: file, line: line)
    }

    /// One more pass changes nothing anywhere: no upload, nothing to apply.
    private func assertQuiet(_ device: inout Device, _ store: InMemorySyncStore,
                             now: Int = 1_705_000_000,
                             file: StaticString = #filePath, line: UInt = #line) async {
        let saves: Int = store.callCount(.save)
        let result = await device.sync(now: now, file: file, line: line)
        XCTAssertEqual(result.outcome, SyncOutcome.synced, file: file, line: line)
        XCTAssertFalse(result.changedLocally, file: file, line: line)
        XCTAssertEqual(result.uploaded, [], file: file, line: line)
        XCTAssertEqual(store.callCount(.save), saves, "a settled device uploads nothing", file: file, line: line)
    }

    // MARK: - Convergence

    func testTwoDevicesConverge() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        complete(&a, level: 1, seconds: 100, hints: 0)
        a.data.history = [record(level: 1, endedAt: november)]
        a.data.saves["main"] = save(elapsed: 50, updatedAt: 500)
        complete(&b, level: 1, seconds: 80, hints: 1)
        b.data.progress.markCompleted(mode: .killer, preset: .hard, level: 7, seconds: 300, hints: 0)
        b.data.infinite.cursors["classic/easy"] = 4
        b.data.infinite.stats["classic/easy"] = InfiniteStats(completed: 3, currentStreak: 3, bestStreak: 3,
                                                              bestSeconds: 90, totalSeconds: 400, streakAt: 700)
        b.data.history = [record(level: 7, endedAt: december)]

        let first = await a.sync()
        XCTAssertEqual(first.outcome, SyncOutcome.synced)
        XCTAssertTrue(first.fullFetch)
        XCTAssertFalse(first.changedLocally)
        XCTAssertEqual(first.uploaded, ["history-202311", progressKey, "save-main"])
        XCTAssertNotNil(a.state.token)
        XCTAssertEqual(a.state.pending, [])

        let second = await b.sync()
        XCTAssertEqual(second.outcome, SyncOutcome.synced)
        XCTAssertTrue(second.changedLocally)
        XCTAssertEqual(second.replacedSlots, [])
        let third = await a.sync()
        XCTAssertEqual(third.outcome, SyncOutcome.synced)
        XCTAssertFalse(third.fullFetch)

        assertConverged(a, b)
        XCTAssertEqual(a.data.progress.records["classic/easy/1"], LevelRecord(completed: true, bestSeconds: 80, hints: 1))
        XCTAssertEqual(a.data.progress.records["killer/hard/7"]?.completed, true)
        XCTAssertEqual(a.data.infinite.cursors["classic/easy"], 4)
        XCTAssertEqual(a.data.infinite.stats["classic/easy"]?.currentStreak, 3)
        XCTAssertEqual(a.data.history.count, 2)
        XCTAssertEqual(a.data.history.map { $0.seq }, [1, 2])
        XCTAssertEqual(b.data.saves["main"]?.updatedAt, 500)
        XCTAssertEqual(b.data.saves["main"]?.save?.elapsedSeconds, 50)
        XCTAssertEqual(store.keys, ["history-202311", "history-202312", "infinite", progressKey,
                                    "progress-killer-hard", "save-main"])
        XCTAssertEqual(store.callCount(.delete), 0)

        await assertQuiet(&a, store)
        await assertQuiet(&b, store)
    }

    func testThreeDevicesConverge() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        var c = Device(store)
        // All three played offline: different levels, and A and B walked the same infinite stream.
        complete(&a, level: 1)
        complete(&b, level: 2)
        complete(&c, level: 3)
        a.data.infinite.cursors["classic/easy"] = 5
        a.data.infinite.stats["classic/easy"] = InfiniteStats(completed: 4, currentStreak: 4, bestStreak: 4,
                                                              bestSeconds: 70, totalSeconds: 500, streakAt: 100)
        b.data.infinite.cursors["classic/easy"] = 3
        b.data.infinite.stats["classic/easy"] = InfiniteStats(completed: 2, currentStreak: 0, bestStreak: 2,
                                                              bestSeconds: 60, totalSeconds: 200, streakAt: 200)
        a.data.history = [record(level: 1, endedAt: november)]
        b.data.history = [record(level: 2, endedAt: november + 60)]
        c.data.history = [record(level: 3, endedAt: december), record(level: 1, endedAt: november)]

        await a.sync()
        await b.sync()
        await c.sync()
        await a.sync()
        await b.sync()

        assertConverged(a, b)
        assertConverged(b, c)
        XCTAssertEqual(levels(c), ["classic/easy/1", "classic/easy/2", "classic/easy/3"])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2", "classic/easy/3"])
        XCTAssertEqual(c.data.infinite.cursors["classic/easy"], 5)
        let stats = c.data.infinite.stats["classic/easy"]
        XCTAssertEqual(stats?.completed, 4)
        XCTAssertEqual(stats?.currentStreak, 0, "the later streak stamp wins")
        XCTAssertEqual(stats?.bestSeconds, 60)
        XCTAssertEqual(c.data.history.count, 3, "the game A and C both recorded is there once")

        await assertQuiet(&a, store)
        await assertQuiet(&b, store)
        await assertQuiet(&c, store)

        // The other order of the same three devices ends in the same place.
        let store2 = InMemorySyncStore()
        var a2 = Device(store2)
        var b2 = Device(store2)
        var c2 = Device(store2)
        complete(&a2, level: 1)
        complete(&b2, level: 2)
        complete(&c2, level: 3)
        await c2.sync()
        await b2.sync()
        await a2.sync()
        await b2.sync()
        await c2.sync()
        assertConverged(a2, b2)
        assertConverged(b2, c2)
        XCTAssertEqual(a2.data.progress, a.data.progress)
    }

    // MARK: - B4 rows

    /// Row "Offline / network error": play is unaffected, changed keys stay pending, the next trigger retries and
    /// honours a retry-after.
    func testOfflineQueuesAndRetries() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        store.setOffline(true, retryAfter: 60)

        let failed = await a.sync(now: 1_000)
        XCTAssertEqual(failed.outcome, SyncOutcome.offline)
        XCTAssertEqual(a.state.pending, [progressKey])
        XCTAssertEqual(a.state.retryNotBefore, 1_060)
        XCTAssertEqual(levels(a), ["classic/easy/1"])
        XCTAssertEqual(store.callCount(.changes), 1)
        XCTAssertEqual(store.callCount(.save), 0)

        let early = await a.sync(now: 1_030)
        XCTAssertEqual(early.outcome, SyncOutcome.deferred)
        XCTAssertEqual(store.callCount(.changes), 1, "retry-after is honoured")
        XCTAssertEqual(a.state.pending, [progressKey])

        store.setOffline(false)
        let back = await a.sync(now: 1_060)
        XCTAssertEqual(back.outcome, SyncOutcome.synced)
        XCTAssertEqual(back.uploaded, [progressKey])
        XCTAssertEqual(a.state.pending, [])
        XCTAssertNil(a.state.retryNotBefore)

        // Played while offline (no retry-after this time): queued, then uploaded by the next pass.
        complete(&a, level: 2)
        store.setOffline(true)
        let again = await a.sync(now: 2_000)
        XCTAssertEqual(again.outcome, SyncOutcome.offline)
        XCTAssertNil(a.state.retryNotBefore)
        XCTAssertEqual(a.state.pending, [progressKey])
        XCTAssertEqual(levels(a), ["classic/easy/1", "classic/easy/2"])
        store.setOffline(false)
        let done = await a.sync(now: 2_001)
        XCTAssertEqual(done.outcome, SyncOutcome.synced)
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2"])

        // The network drops between fetch and upload.
        complete(&a, level: 3)
        store.failNext(.save, with: SyncStoreError.offline(retryAfter: nil))
        let half = await a.sync(now: 3_000)
        XCTAssertEqual(half.outcome, SyncOutcome.pending(.offline))
        XCTAssertEqual(a.state.pending, [progressKey])
        let whole = await a.sync(now: 3_001)
        XCTAssertEqual(whole.outcome, SyncOutcome.synced)
        XCTAssertEqual(serverLevels(store).count, 3)

        // A retry-after stamp far in the future (the clock was moved) does not stop sync for good.
        a.state.retryNotBefore = 3_002 + SyncEngine.maxRetryAfter + 1
        let moved = await a.sync(now: 3_002)
        XCTAssertEqual(moved.outcome, SyncOutcome.synced)
    }

    /// Row "Signed out, restricted, or iCloud switched off for this app": no pass runs.
    func testUnavailableAccountRunsNoPass() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        store.setAccount(SyncAvailability.unavailable)

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.unavailable)
        XCTAssertEqual(store.callCount(.changes), 0)
        XCTAssertEqual(store.callCount(.save), 0)
        XCTAssertEqual(a.state, SyncState())
        XCTAssertEqual(levels(a), ["classic/easy/1"])

        store.setAccount(SyncAvailability.available(userHash: "user-1"))
        let later = await a.sync()
        XCTAssertEqual(later.outcome, SyncOutcome.synced)
        XCTAssertEqual(serverLevels(store), ["classic/easy/1"])
    }

    /// Row "Quota full": uploads stay pending and are retried at most once per launch; downloads continue.
    func testQuotaFullKeepsUploadsPendingAndDownloadsContinue() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        complete(&b, level: 2)
        await b.sync()
        complete(&a, level: 1)
        store.setQuotaFull(true)

        let first = await a.sync()
        XCTAssertEqual(first.outcome, SyncOutcome.pending(.quotaExceeded))
        XCTAssertEqual(levels(a), ["classic/easy/1", "classic/easy/2"], "downloads continue")
        XCTAssertEqual(a.state.pending, [progressKey])
        let savesAfterFirst: Int = store.callCount(.save)

        complete(&b, level: 3)
        store.setQuotaFull(false)
        await b.sync()
        store.setQuotaFull(true)
        let second = await a.sync()
        XCTAssertEqual(second.outcome, SyncOutcome.pending(.quotaExceeded))
        XCTAssertEqual(levels(a).count, 3, "downloads continue in later passes too")
        XCTAssertEqual(store.callCount(.save), savesAfterFirst + 1, "only B saved; A did not try again this launch")

        // Space was freed, but this launch has had its one try.
        store.setQuotaFull(false)
        let third = await a.sync()
        XCTAssertEqual(third.outcome, SyncOutcome.pending(.quotaExceeded))
        XCTAssertEqual(store.callCount(.save), savesAfterFirst + 1)

        a.relaunch(store)
        let fourth = await a.sync()
        XCTAssertEqual(fourth.outcome, SyncOutcome.synced)
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2", "classic/easy/3"])
    }

    /// Row "Account switched": sync turns itself off; turning it on again merges into the new account.
    func testAccountSwitchTurnsSyncOff() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        await a.sync()
        XCTAssertEqual(a.state.userHash, "user-1")
        let changes: Int = store.callCount(.changes)
        let saves: Int = store.callCount(.save)

        store.setAccount(SyncAvailability.available(userHash: "user-2"))
        complete(&a, level: 2)
        let switched = await a.sync()
        XCTAssertEqual(switched.outcome, SyncOutcome.halted(.accountChanged))
        XCTAssertEqual(a.state.halt, SyncHalt.accountChanged)
        XCTAssertEqual(store.callCount(.changes), changes)
        XCTAssertEqual(store.callCount(.save), saves, "nothing is uploaded to the other account")
        XCTAssertEqual(levels(a), ["classic/easy/1", "classic/easy/2"])

        let asked: Int = store.callCount(.availability)
        let still = await a.sync()
        XCTAssertEqual(still.outcome, SyncOutcome.halted(.accountChanged))
        XCTAssertEqual(store.callCount(.availability), asked, "a halted device does not touch the store")

        a.state.resetForEnable()
        let merged = await a.sync()
        XCTAssertEqual(merged.outcome, SyncOutcome.synced)
        XCTAssertTrue(merged.fullFetch)
        XCTAssertEqual(a.state.userHash, "user-2")
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2"])
    }

    /// Row "User deleted the app's iCloud data (zone gone)": sync turns itself off, local data untouched, no
    /// automatic re-upload.
    func testZoneDeletedTurnsSyncOffWithoutReupload() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        a.data.history = [record(level: 1, endedAt: november)]
        await a.sync()
        XCTAssertEqual(store.keys, ["history-202311", progressKey])

        store.deleteZone()
        complete(&a, level: 2)
        let saves: Int = store.callCount(.save)
        let gone = await a.sync()
        XCTAssertEqual(gone.outcome, SyncOutcome.halted(.zoneDeleted))
        XCTAssertEqual(a.state.halt, SyncHalt.zoneDeleted)
        XCTAssertEqual(store.keys, [], "no automatic re-upload")
        XCTAssertEqual(store.callCount(.save), saves)
        XCTAssertEqual(levels(a), ["classic/easy/1", "classic/easy/2"])
        XCTAssertEqual(a.data.history.count, 1)

        let calls: Int = store.callCount(.changes)
        let still = await a.sync()
        XCTAssertEqual(still.outcome, SyncOutcome.halted(.zoneDeleted))
        XCTAssertEqual(store.callCount(.changes), calls)
        XCTAssertEqual(store.keys, [])

        // The user's explicit choice: on again, everything is uploaded into a new zone.
        a.state.resetForEnable()
        let on = await a.sync()
        XCTAssertEqual(on.outcome, SyncOutcome.synced)
        XCTAssertEqual(store.keys, ["history-202311", progressKey])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2"])
    }

    /// Row "Change token expired": full fetch, then merge as usual.
    func testExpiredTokenFetchesEverythingAndMerges() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        complete(&a, level: 1)
        await a.sync()
        complete(&b, level: 2)
        await b.sync()
        complete(&a, level: 3)

        store.expireTokens()
        let changes: Int = store.callCount(.changes)
        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertTrue(result.fullFetch)
        XCTAssertEqual(store.callCount(.changes), changes + 2, "one refused call, one full fetch")
        XCTAssertEqual(levels(a), ["classic/easy/1", "classic/easy/2", "classic/easy/3"])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2", "classic/easy/3"])

        await b.sync()
        assertConverged(a, b)
        await assertQuiet(&a, store)
        await assertQuiet(&b, store)
    }

    func testRecoveryAndExpiredTokenCannotCreateADeletedZone() async {
        for recovery in [true, false] {
            let store = InMemorySyncStore()
            var a = Device(store)
            await a.sync()
            XCTAssertTrue(a.state.hasSynced)
            XCTAssertTrue(a.state.known.isEmpty, "the first fetch saw an empty zone")

            if recovery {
                a.state.requireFullFetch()
                XCTAssertNil(a.state.token)
                if let restored = a.state.encoded().flatMap(SyncState.decode) {
                    a.state = restored
                } else {
                    XCTFail("recovery state does not survive JSON")
                }
            } else {
                store.failNext(.changes, with: .tokenExpired)
            }
            store.deleteZone()
            complete(&a, level: 1)

            let result = await a.sync()
            XCTAssertEqual(result.outcome, .halted(.zoneDeleted))
            XCTAssertEqual(store.callCount(.changes), recovery ? 2 : 3)
            XCTAssertEqual(store.callCount(.save), 0)
            XCTAssertTrue(store.keys.isEmpty)

            a.state.resetForEnable()
            let enabled = await a.sync()
            XCTAssertEqual(enabled.outcome, .synced)
            XCTAssertEqual(serverLevels(store), ["classic/easy/1"])
        }
    }

    func testRecreatedZoneHaltsIncrementalFetchAndTokenlessRecovery() async {
        for fetchMode in ["incremental", "tokenless", "expired"] {
            let store = InMemorySyncStore()
            var a = Device(store)
            complete(&a, level: 1)
            await a.sync()
            let originalZone = a.state.zoneIdentity
            XCTAssertNotNil(originalZone)

            store.deleteZone()
            var b = Device(store)
            complete(&b, level: 2)
            await b.sync()
            XCTAssertNotEqual(b.state.zoneIdentity, originalZone)

            if fetchMode == "tokenless" { a.state.requireFullFetch() }
            if fetchMode == "expired" { store.failNext(.changes, with: .tokenExpired) }
            let saves = store.callCount(.save)
            let result = await a.sync()
            XCTAssertEqual(result.outcome, .halted(.zoneDeleted), fetchMode)
            XCTAssertEqual(a.state.zoneIdentity, originalZone, fetchMode)
            XCTAssertEqual(store.callCount(.save), saves, fetchMode)
            XCTAssertEqual(serverLevels(store), ["classic/easy/2"], fetchMode)
            XCTAssertEqual(levels(a), ["classic/easy/1"], fetchMode)

            a.state.resetForEnable()
            let enabled = await a.sync()
            XCTAssertEqual(enabled.outcome, .synced, fetchMode)
            XCTAssertEqual(a.state.zoneIdentity, b.state.zoneIdentity, fetchMode)
            XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2"], fetchMode)
        }
    }

    func testRecreatedZoneBetweenFetchAndUploadRejectsTheWrite() async {
        let store = InMemorySyncStore()
        let engine = SyncEngine(store: store)
        var local = SyncSnapshot()
        local.progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 100, hints: 0)
        let remote = progressDocument(levels: [2])
        let state = SyncState()
        let files = LocalFiles(data: local, state: state)
        let result = await engine.run(local: local, state: state, now: 1_000) { checkpoint in
            store.deleteZone()
            store.put(key: remote.key, payload: remote.payload, schema: remote.schema)
            return try await files.apply(checkpoint)
        }

        XCTAssertEqual(result.outcome, .halted(.zoneDeleted))
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(serverLevels(store), ["classic/easy/2"])
    }

    func testPreviouslySyncedStateWithoutZoneIdentityRequiresReenable() async throws {
        let store = InMemorySyncStore()
        var a = Device(store)
        a.state = try XCTUnwrap(SyncState.decode(Data(#"{"hasFetchedZone":true}"#.utf8)))
        complete(&a, level: 1)

        let result = await a.sync()
        XCTAssertEqual(result.outcome, .halted(.zoneDeleted))
        XCTAssertEqual(store.callCount(.changes), 0)
        XCTAssertEqual(store.callCount(.save), 0)
        XCTAssertEqual(levels(a), ["classic/easy/1"])
    }

    /// Row "Toggle turned off": passes stop, both copies stay as they are.
    func testToggleOffStopsPasses() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        await a.sync()
        let availability: Int = store.callCount(.availability)
        let changes: Int = store.callCount(.changes)
        let saves: Int = store.callCount(.save)
        let stateBefore: SyncState = a.state

        complete(&a, level: 2)
        let off = await a.sync(enabled: false)
        XCTAssertEqual(off.outcome, SyncOutcome.disabled)
        XCTAssertEqual(store.callCount(.availability), availability)
        XCTAssertEqual(store.callCount(.changes), changes)
        XCTAssertEqual(store.callCount(.save), saves)
        XCTAssertEqual(a.state, stateBefore)
        XCTAssertEqual(levels(a), ["classic/easy/1", "classic/easy/2"])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1"])

        let on = await a.sync(enabled: true)
        XCTAssertEqual(on.outcome, SyncOutcome.synced)
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2"])
    }

    func testDisablingDuringFetchPreventsApplyAndUpload() async {
        let store = InMemorySyncStore()
        let suspension = Suspension()
        let engine = SyncEngine(store: SuspendedFetchStore(store: store, suspension: suspension))
        let state = SyncState()
        var local = SyncSnapshot(saves: ["main": save(elapsed: 50, updatedAt: 500)])
        local.progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 50, hints: 0)
        let remote = save(elapsed: 90, updatedAt: 900)
        store.put(key: "save-main", payload: remote.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        store.put(key: progressKey, payload: progressDocument(levels: [2]).payload, schema: SyncDocuments.currentSchema)
        let start = local
        let files = LocalFiles(data: start, state: state)

        let inFlight = Task {
            await engine.run(local: start, state: state, now: 1_000) { try await files.apply($0) }
        }
        await suspension.waitUntilPaused()
        let disabled = await engine.run(local: start, state: state, enabled: false, now: 1_001) {
            try await files.apply($0)
        }
        await suspension.resume()
        let stopped = await inFlight.value

        XCTAssertEqual(disabled.outcome, .disabled)
        XCTAssertEqual(stopped.outcome, .disabled)
        let unchanged = await files.data
        XCTAssertEqual(unchanged, start)
        XCTAssertEqual(store.callCount(.save), 0)
        XCTAssertEqual(serverLevels(store), ["classic/easy/2"])
        var reenabled = state
        reenabled.resetForEnable()
        XCTAssertEqual(stopped.stateForPersistence(current: reenabled), reenabled)
    }

    func testDisablingBeforeTheCommitPreventsAHandedOffCheckpointFromApplying() async {
        let store = InMemorySyncStore()
        let suspension = Suspension()
        let engine = SyncEngine(store: store)
        let local = SyncSnapshot(saves: ["main": save(elapsed: 50, updatedAt: 500)])
        let remote = save(elapsed: 90, updatedAt: 900)
        store.put(key: "save-main", payload: remote.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        let state = SyncState()
        let files = LocalFiles(data: local, state: state)

        let inFlight = Task {
            await engine.run(local: local, state: state, now: 1_000) { checkpoint in
                await suspension.pause()
                return try await files.apply(checkpoint)
            }
        }
        await suspension.waitUntilPaused()
        _ = await engine.run(local: local, state: state, enabled: false, now: 1_001) { try await files.apply($0) }
        await suspension.resume()
        let stopped = await inFlight.value
        let unchanged = await files.data
        let backups = await files.backups
        XCTAssertEqual(stopped.outcome, .disabled)
        XCTAssertEqual(unchanged, local)
        XCTAssertTrue(backups.isEmpty)
        XCTAssertEqual(store.callCount(.save), 0)
    }

    func testCompletedResultCannotRestoreSupersededBookkeeping() async {
        let store = InMemorySyncStore()
        let engine = SyncEngine(store: store)
        let local = SyncSnapshot()
        let initial = SyncState()
        let files = LocalFiles(data: local, state: initial)
        let result = await engine.run(local: local, state: initial, now: 1_000) { try await files.apply($0) }
        let staged = await files.state
        XCTAssertNotNil(result.stateForPersistence(current: staged).token)

        var reenabled = staged
        reenabled.resetForEnable()
        XCTAssertEqual(result.stateForPersistence(current: reenabled), reenabled)

        _ = await engine.run(local: local, state: staged, enabled: false, now: 1_001) { try await files.apply($0) }
        XCTAssertEqual(result.stateForPersistence(current: staged), staged)
    }

    // MARK: - Conflicts

    /// "Server record changed": merge with the returned record and save again.
    func testConflictMergesAndRetries() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        await a.sync()

        complete(&a, level: 2)
        // Another device uploads levels 1 and 3 between A's fetch and A's save.
        store.writeBeforeNextSave(progressDocument(levels: [1, 3]))
        let saves: Int = store.callCount(.save)
        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertEqual(result.uploaded, [progressKey])
        XCTAssertTrue(result.changedLocally)
        XCTAssertEqual(store.callCount(.save), saves + 2, "one refused save, one retry")
        XCTAssertEqual(levels(a), ["classic/easy/1", "classic/easy/2", "classic/easy/3"])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2", "classic/easy/3"])
        await assertQuiet(&a, store)
    }

    /// The retry is bounded; what could not be uploaded stays pending and nothing merged is lost.
    func testConflictRetryIsBounded() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        await a.sync()

        complete(&a, level: 2)
        for i in 0..<5 {
            store.writeBeforeNextSave(progressDocument(levels: [1, 10 + i]))
        }
        let saves: Int = store.callCount(.save)
        let first = await a.sync()
        XCTAssertEqual(first.outcome, SyncOutcome.pending(.conflict))
        XCTAssertEqual(store.callCount(.save), saves + SyncEngine.maxConflictRounds)
        XCTAssertEqual(a.state.pending, [progressKey])
        XCTAssertEqual(first.uploaded, [])
        XCTAssertEqual(levels(a).count, 5, "levels 1, 2 and the three the server showed")

        // The next pass meets the two remaining writes and gets through on its third try.
        let second = await a.sync()
        XCTAssertEqual(second.outcome, SyncOutcome.synced)
        XCTAssertEqual(levels(a).count, 7)
        XCTAssertEqual(serverLevels(store), levels(a))
        XCTAssertEqual(a.state.pending, [])
        await assertQuiet(&a, store)
    }

    // MARK: - Documents this build cannot read

    /// A document with a newer schema is ignored: not merged, never overwritten, and the rest still syncs.
    func testNewerSchemaIsIgnoredAndNeverOverwritten() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        let future: Data = Data("{\"cursors\":{\"classic/easy\":9},\"schemaVersion\":1,\"stats\":{},\"v2\":[1]}".utf8)
        store.put(key: SyncDocuments.infiniteKey, payload: future, schema: SyncDocuments.currentSchema + 1)
        store.put(key: "future-thing", payload: Data("{}".utf8), schema: 1)
        a.data.infinite.cursors["classic/easy"] = 2
        complete(&a, level: 1)

        let first = await a.sync()
        XCTAssertEqual(first.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.state.blocked, [SyncDocuments.infiniteKey: SyncDocuments.currentSchema + 1])
        XCTAssertEqual(a.data.infinite.cursors["classic/easy"], 2, "not merged")
        XCTAssertEqual(store.document(SyncDocuments.infiniteKey)?.payload, future, "not overwritten")
        XCTAssertEqual(serverLevels(store), ["classic/easy/1"], "the other documents sync")
        XCTAssertEqual(a.state.pending, [])

        // Still so after local changes and more passes.
        a.data.infinite.cursors["classic/easy"] = 3
        await a.sync()
        await a.sync()
        XCTAssertEqual(store.document(SyncDocuments.infiniteKey)?.payload, future)
        XCTAssertEqual(store.document("future-thing")?.payload, Data("{}".utf8), "an unknown document type is left alone")
        XCTAssertFalse(store.savedKeys.contains(SyncDocuments.infiniteKey))
        XCTAssertFalse(store.savedKeys.contains("future-thing"))

        // A state written by an older build with blocked documents: this build looks at everything again
        // (and here still cannot read the document).
        a.state.documentSchema = SyncDocuments.currentSchema - 1
        let again = await a.sync()
        XCTAssertTrue(again.fullFetch)
        XCTAssertEqual(a.state.documentSchema, SyncDocuments.currentSchema)
        XCTAssertEqual(a.state.blocked[SyncDocuments.infiniteKey], SyncDocuments.currentSchema + 1)
        XCTAssertEqual(store.document(SyncDocuments.infiniteKey)?.payload, future)

        // The other device is updated... or rather writes something this build reads: syncing resumes.
        var other = SyncSnapshot()
        other.infinite.cursors["classic/easy"] = 9
        let readable: Data = SyncDocuments.payloads(of: other)[SyncDocuments.infiniteKey] ?? Data()
        store.put(key: SyncDocuments.infiniteKey, payload: readable, schema: SyncDocuments.currentSchema)
        let resumed = await a.sync()
        XCTAssertEqual(resumed.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.state.blocked, [:])
        XCTAssertEqual(a.data.infinite.cursors["classic/easy"], 9)
        await assertQuiet(&a, store)
    }

    /// A payload that does not decode completely is treated the same way, even with a known schema.
    func testUndecodablePayloadIsIgnoredAndNeverOverwritten() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        let mine: HistoryRecord = record(level: 1, endedAt: november)
        let theirs: HistoryRecord = record(level: 2, endedAt: november + 60)
        let good: Data = SyncDocuments.payloads(of: SyncSnapshot(history: [theirs]))["history-202311"] ?? Data()
        XCTAssertGreaterThan(good.count, 2)
        // One readable record and one this build cannot read.
        let text: String = String(decoding: good, as: UTF8.self)
        let partly: Data = Data(("[{\"unknown\":true}," + String(text.dropFirst())).utf8)
        store.put(key: "history-202311", payload: partly, schema: SyncDocuments.currentSchema)
        let garbage: Data = Data("not json".utf8)
        store.put(key: progressKey, payload: garbage, schema: SyncDocuments.currentSchema)
        // Readable JSON, but with a record of another month in it.
        let stray: Data = SyncDocuments.payloads(of: SyncSnapshot(history: [record(level: 5, endedAt: december)]))["history-202312"] ?? Data()
        store.put(key: "history-202401", payload: stray, schema: SyncDocuments.currentSchema)

        a.data.history = [mine, record(level: 6, endedAt: 1_704_067_200)]
        complete(&a, level: 1)
        let first = await a.sync()
        XCTAssertEqual(first.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.state.blocked.keys.sorted(), ["history-202311", "history-202401", progressKey])
        XCTAssertEqual(a.data.history.count, 2)
        XCTAssertEqual(store.document("history-202311")?.payload, partly)
        XCTAssertEqual(store.document(progressKey)?.payload, garbage)
        XCTAssertEqual(store.document("history-202401")?.payload, stray)
        XCTAssertEqual(store.callCount(.save), 0)

        // The server's copy becomes readable: merged, and now uploaded with this device's record.
        store.put(key: "history-202311", payload: good, schema: SyncDocuments.currentSchema)
        let second = await a.sync()
        XCTAssertEqual(second.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.state.blocked.keys.sorted(), ["history-202401", progressKey])
        XCTAssertEqual(a.data.history.count, 3)
        XCTAssertEqual(second.uploaded, ["history-202311"])
        let server = try? JSONDecoder().decode([HistoryRecord].self, from: store.document("history-202311")?.payload ?? Data())
        XCTAssertEqual(server?.count, 2)
        XCTAssertEqual(server?.map { $0.seq }, [0, 0])
    }

    func testMalformedInfiniteProgressIsBlockedButLocalDecodingRemainsTolerant() async {
        let invalidDocuments = [
            #"{"schemaVersion":1,"stats":{},"cursors":{"classic/easy":17,"killer/easy":"bad"}}"#,
            #"{"schemaVersion":1,"stats":{"classic/easy":{"completed":2,"currentStreak":"bad","bestStreak":2,"bestSeconds":5,"totalSeconds":12}},"cursors":{}}"#,
            #"{"schemaVersion":1,"stats":{"classic/easy":{"completed":2,"currentStreak":2,"bestStreak":2,"bestSeconds":5,"totalSeconds":12,"streakAt":"bad"}},"cursors":{}}"#,
            #"{"schemaVersion":"1","stats":{},"cursors":{}}"#,
            #"{"schemaVersion":0,"stats":{},"cursors":{}}"#,
            #"{"schemaVersion":2,"stats":{},"cursors":{}}"#,
            #"{"schemaVersion":1,"stats":{}}"#,
        ]
        XCTAssertNotNil(InfiniteProgress.decode(Data(invalidDocuments[0].utf8)))
        XCTAssertNotNil(InfiniteProgress.decode(Data(invalidDocuments[1].utf8)))

        let store = InMemorySyncStore()
        var a = Device(store)
        a.data.infinite.cursors["classic/easy"] = 5
        for json in invalidDocuments {
            let payload = Data(json.utf8)
            let key = SyncDocuments.infiniteKey
            store.put(key: key, payload: payload, schema: SyncDocuments.currentSchema)
            await a.sync()
            XCTAssertNotNil(a.state.blocked[key], json)
            XCTAssertEqual(a.data.infinite.cursors, ["classic/easy": 5], json)
            XCTAssertEqual(store.document(key)?.payload, payload, json)
        }
        XCTAssertEqual(store.callCount(.save), 0)
    }

    func testUnsafeNumericDocumentsAreBlockedAndNotUploaded() async throws {
        let store = InMemorySyncStore()
        var device = Device(store)
        complete(&device, level: 1)
        device.data.infinite.cursors["classic/easy"] = 5
        device.data.history = [record(level: 1, endedAt: november)]
        let localSave = save(elapsed: 50, updatedAt: 500)
        device.data.saves["main"] = localSave
        let infiniteSave = save(elapsed: 50, updatedAt: 500, source: .infinite(5))
        device.data.saves["inf-classic-easy"] = infiniteSave
        let local = device.data.normalized()

        var unsafe = SyncSnapshot()
        unsafe.progress.records["classic/easy/2"] = LevelRecord(completed: true, bestSeconds: Int.max, hints: 0)
        unsafe.infinite.cursors = ["classic/easy": Int.max]
        unsafe.history = [record(level: 2, endedAt: november)]
        unsafe.history[0].seconds = Int.max
        unsafe.saves["main"] = save(elapsed: Int.max, updatedAt: 900)
        unsafe.saves["inf-classic-easy"] = save(elapsed: 80, updatedAt: 900, source: .infinite(Int.max))
        XCTAssertTrue(SyncDocuments.payloads(of: unsafe).isEmpty)
        let legacySave = try XCTUnwrap(unsafe.saves["main"]?.save)
        XCTAssertEqual(SaveCodec.decode(try SaveCodec.encode(legacySave))?.elapsedSeconds, Int.max)
        let infinitePayload = try XCTUnwrap(unsafe.infinite.encoded())
        XCTAssertEqual(InfiniteProgress.decode(infinitePayload)?.cursors["classic/easy"], Int.max)

        let invalidPayloads = [
            progressKey: try XCTUnwrap(unsafe.progress.encoded()),
            SyncDocuments.infiniteKey: infinitePayload,
            "history-202311": try JSONEncoder().encode(local.history + unsafe.history),
            "save-main": try XCTUnwrap(unsafe.saves["main"]?.encoded()),
            "save-inf-classic-easy": try XCTUnwrap(unsafe.saves["inf-classic-easy"]?.encoded())
        ]
        for (key, payload) in invalidPayloads {
            store.put(key: key, payload: payload, schema: SyncDocuments.currentSchema)
        }
        await device.sync()
        XCTAssertEqual(Set(device.state.blocked.keys), Set(invalidPayloads.keys))
        XCTAssertEqual(device.data, local)
        XCTAssertEqual(store.callCount(.save), 0)
        for (key, payload) in invalidPayloads {
            XCTAssertEqual(store.document(key)?.payload, payload)
        }
    }

    func testUnsafeCountersAreBlocked() async throws {
        let store = InMemorySyncStore()
        var device = Device(store)
        let local = save(elapsed: 50, updatedAt: 500)
        device.data.saves["main"] = local
        let remote = try XCTUnwrap(save(elapsed: 80, updatedAt: 900).encoded())
        let json = String(decoding: remote, as: UTF8.self)
        for field in ["mistakes", "hintsUsed"] {
            let invalid = json.replacingOccurrences(of: "\"\(field)\":0", with: "\"\(field)\":\(Int.max)")
            XCTAssertNotEqual(json, invalid)
            store.put(key: "save-main", payload: Data(invalid.utf8), schema: SyncDocuments.currentSchema)
            await device.sync()
            XCTAssertEqual(device.state.blocked["save-main"], SyncDocuments.currentSchema, field)
            XCTAssertEqual(device.data.saves["main"], local, field)
        }

        for stats in [
            InfiniteStats(completed: Int.max),
            InfiniteStats(currentStreak: Int.max),
            InfiniteStats(totalSeconds: Int.max - 1)
        ] {
            var progress = InfiniteProgress()
            progress.stats["classic/easy"] = stats
            let payload = try XCTUnwrap(progress.encoded())
            store.put(key: SyncDocuments.infiniteKey, payload: payload, schema: SyncDocuments.currentSchema)
            await device.sync()
            XCTAssertEqual(device.state.blocked[SyncDocuments.infiniteKey], SyncDocuments.currentSchema)
            XCTAssertTrue(device.data.infinite.stats.isEmpty)
        }
        XCTAssertEqual(store.callCount(.save), 0)
    }

    // MARK: - Save slots

    func testSaveDocumentsRequireSupportedSlotKeysAndMatchingRequests() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        let live = save(elapsed: 40, updatedAt: 500)
        a.data.saves["main"] = live
        let infinite = save(elapsed: 90, updatedAt: 900, source: .infinite(2))
        let tombstone = SyncedSave.tombstone(at: 900)
        store.put(key: "save-main", payload: infinite.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        store.put(key: "save-inf-classic-easy", payload: live.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        store.put(key: "save-", payload: tombstone.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        store.put(key: "save-inf-classic-custom-c032-t3", payload: tombstone.encoded() ?? Data(),
                  schema: SyncDocuments.currentSchema)
        store.put(key: "save-inf-killer-custom-m4-g0", payload: tombstone.encoded() ?? Data(),
                  schema: SyncDocuments.currentSchema)

        let result = await a.sync()
        XCTAssertEqual(a.state.blocked.keys.sorted(), ["save-", "save-inf-classic-custom-c032-t3",
                                                       "save-inf-classic-easy", "save-main"])
        XCTAssertEqual(a.data.saves, ["main": live, "inf-killer-custom-m4-g0": tombstone])
        XCTAssertEqual(result.replacedSlots, [])
        XCTAssertEqual(store.callCount(.save), 0)

        store.put(key: "save-inf-classic-easy", payload: infinite.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        await a.sync()
        XCTAssertEqual(a.data.saves["inf-classic-easy"], infinite)
        XCTAssertNil(a.state.blocked["save-inf-classic-easy"])
    }

    /// "The game on screen wins": a remote save that would replace it waits in the state.
    func testPinnedSlotHoldsRemoteWinnerUntilUnpinned() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        a.data.saves["main"] = save(elapsed: 50, updatedAt: 500)
        b.data.saves["main"] = save(elapsed: 90, updatedAt: 900)
        await b.sync()

        let held = await a.sync(pinned: ["main"])
        XCTAssertEqual(held.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.data.saves["main"]?.updatedAt, 500, "the board on screen is not replaced")
        XCTAssertEqual(held.replacedSlots, [])
        XCTAssertFalse(held.changedLocally)
        XCTAssertNotNil(a.state.held["save-main"])
        XCTAssertEqual(serverSaveStamp(store, slot: "main"), 900, "and the older local save is not uploaded over it")

        // Still on screen, nothing new: still held.
        let again = await a.sync(pinned: ["main"])
        XCTAssertEqual(again.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.data.saves["main"]?.updatedAt, 500)
        XCTAssertNotNil(a.state.held["save-main"])

        // The screen is left: compared again, the remote save wins and the local one is reported as replaced.
        let released = await a.sync()
        XCTAssertEqual(released.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.data.saves["main"]?.updatedAt, 900)
        XCTAssertEqual(a.data.saves["main"]?.save?.elapsedSeconds, 90)
        XCTAssertEqual(released.replacedSlots, ["main"])
        XCTAssertEqual(a.state.held, [:])
        await assertQuiet(&a, store)
    }

    /// A held remote save loses once the player has played on; the local save is then uploaded as usual.
    func testPinnedSlotUploadsWhenLocalIsNewer() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        a.data.saves["main"] = save(elapsed: 50, updatedAt: 500)
        b.data.saves["main"] = save(elapsed: 90, updatedAt: 900)
        await b.sync()
        await a.sync(pinned: ["main"])
        XCTAssertNotNil(a.state.held["save-main"])

        a.data.saves["main"] = save(elapsed: 120, updatedAt: 1_200)
        let result = await a.sync(pinned: ["main"])
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.state.held, [:])
        XCTAssertEqual(a.data.saves["main"]?.updatedAt, 1_200)
        XCTAssertEqual(result.replacedSlots, [])
        XCTAssertEqual(serverSaveStamp(store, slot: "main"), 1_200)

        let other = await b.sync()
        XCTAssertEqual(other.replacedSlots, ["main"])
        XCTAssertEqual(b.data.saves["main"]?.updatedAt, 1_200)
        await assertQuiet(&a, store)
        await assertQuiet(&b, store)
    }

    /// A finished game empties the slot on the other device (tombstone); a game started after it comes back.
    func testTombstoneEmptiesTheSlotElsewhere() async throws {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        a.data.saves["main"] = save(elapsed: 50, updatedAt: 500)
        await a.sync()
        await b.sync()
        XCTAssertEqual(b.data.saves["main"]?.updatedAt, 500)

        // A finishes the game.
        a.state.recordSlotEmptied("main", at: 800, lastSaveStamp: 500)
        a.data.saves = SyncSnapshot.saves(live: [:], tombstones: a.state.tombstones)
        XCTAssertEqual(a.data.saves["main"], SyncedSave.tombstone(at: 800))
        await a.sync()
        let emptied = await b.sync()
        XCTAssertEqual(emptied.replacedSlots, ["main"])
        XCTAssertEqual(b.data.saves["main"], SyncedSave.tombstone(at: 800))
        XCTAssertEqual(b.state.tombstones, ["main": 800])
        XCTAssertEqual(store.callCount(.delete), 0, "an emptied slot is a tombstone document, never a deletion")

        // B starts a new game with its clock behind: the save is stamped after the tombstone and survives.
        let game = try XCTUnwrap(save(elapsed: 5, updatedAt: 600).save)
        let stamped = b.state.stampLiveSave(game, at: 600)
        b.data.saves["main"] = SyncedSave(syncing: stamped, fallbackUpdatedAt: 600)
        XCTAssertEqual(b.data.saves["main"]?.updatedAt, 801)
        XCTAssertEqual(b.data.saves["main"]?.save?.updatedAt, 801)
        await b.sync()
        let returned = await a.sync()
        XCTAssertEqual(returned.replacedSlots, [], "A had no game in the slot")
        XCTAssertEqual(a.data.saves["main"]?.updatedAt, 801)
        XCTAssertEqual(a.data.saves["main"]?.save?.elapsedSeconds, 5)
        XCTAssertEqual(a.state.tombstones, [:])
        await assertQuiet(&a, store)
        await assertQuiet(&b, store)
    }

    func testSlotEmptiedStampNeverGoesBackwards() {
        var state = SyncState()
        state.recordSlotEmptied("main", at: 100)
        XCTAssertEqual(state.tombstones["main"], 100)
        state.recordSlotEmptied("main", at: 50)
        XCTAssertEqual(state.tombstones["main"], 101)
        state.recordSlotEmptied("main", at: 60, lastSaveStamp: 300)
        XCTAssertEqual(state.tombstones["main"], 301)
        state.recordSlotEmptied("inf-classic-easy", at: 10, lastSaveStamp: 10)
        XCTAssertEqual(state.tombstones["inf-classic-easy"], 11)
    }

    func testExtremeRemoteSlotStampsAreBlocked() async throws {
        for invalid in [SyncedSave.tombstone(at: Int.max), save(elapsed: 60, updatedAt: Int.max)] {
            let store = InMemorySyncStore()
            let payload = try XCTUnwrap(invalid.encoded())
            store.put(key: "save-main", payload: payload, schema: SyncDocuments.currentSchema)

            var a = Device(store)
            let local = save(elapsed: 50, updatedAt: 500)
            a.data.saves["main"] = local
            let result = await a.sync()
            XCTAssertEqual(a.data.saves["main"], local)
            XCTAssertEqual(a.state.blocked["save-main"], SyncDocuments.currentSchema)
            XCTAssertEqual(result.replacedSlots, [])
            XCTAssertEqual(store.callCount(.save), 0)
            XCTAssertEqual(store.document("save-main")?.payload, payload)
        }
    }

    func testUnrepresentableSlotSuccessorSuspendsSlotAndKeepsLocalSave() throws {
        let live = save(elapsed: 50, updatedAt: 500)
        let game = try XCTUnwrap(live.save)
        var state = SyncState()
        state.tombstones["main"] = Int.max
        XCTAssertEqual(SyncSnapshot.saves(live: ["main": live], tombstones: state.tombstones), ["main": live])
        XCTAssertTrue(state.recordSlotEmptied("main", at: 600))
        XCTAssertTrue(state.suspendedSlots.contains("main"))
        XCTAssertNil(state.tombstones["main"])
        XCTAssertTrue(state.recordSlotEmptied("inf-classic-easy", at: 600, lastSaveStamp: Int.max))
        XCTAssertTrue(state.suspendedSlots.contains("inf-classic-easy"))
        XCTAssertNil(state.tombstones["inf-classic-easy"])

        let timestampLimit = SyncedSave.maxStamp
        let lastTombstone = SyncedSave.tombstone(at: timestampLimit)
        var exhausted = SyncState()
        exhausted.tombstones["main"] = timestampLimit
        XCTAssertEqual(SyncSnapshot.saves(live: ["main": live], tombstones: exhausted.tombstones),
                       ["main": lastTombstone])
        let localSave = exhausted.stampLiveSave(game, at: 600)
        XCTAssertNil(localSave.updatedAt)
        XCTAssertTrue(exhausted.suspendedSlots.contains("main"))
        XCTAssertNil(exhausted.tombstones["main"])
    }

    func testSlotStampExhaustionSuspendsOnlyAffectedSlotAndAllowsLocalSave() async throws {
        let store = InMemorySyncStore()
        let key = "save-main"
        let base = SyncedSave.maxStamp - 500
        let maxTombstone = SyncedSave.tombstone(at: SyncedSave.maxStamp)
        let otherSave = save(elapsed: 40, updatedAt: base, source: .infinite(2))
        store.put(key: key, payload: try XCTUnwrap(maxTombstone.encoded()), schema: SyncDocuments.currentSchema)
        store.put(key: "save-inf-classic-easy", payload: try XCTUnwrap(otherSave.encoded()),
                  schema: SyncDocuments.currentSchema)

        var a = Device(store)
        let initial = await a.sync(now: base + 100)
        XCTAssertEqual(initial.outcome, .synced)
        XCTAssertEqual(a.state.tombstones["main"], SyncedSave.maxStamp)
        XCTAssertEqual(a.data.saves["inf-classic-easy"], otherSave)

        // Gameplay starts a new game in the exhausted slot and saves locally.
        let newGame = try XCTUnwrap(save(elapsed: 12, updatedAt: 100).save)
        let savedLocally = a.state.stampLiveSave(newGame, at: SyncedSave.maxStamp)
        XCTAssertNil(savedLocally.updatedAt)
        XCTAssertTrue(a.state.suspendedSlots.contains("main"))
        XCTAssertFalse(a.state.suspendedSlots.contains("inf-classic-easy"))
        XCTAssertNil(a.state.tombstones["main"])
        a.data.saves["main"] = SyncedSave(syncing: savedLocally, fallbackUpdatedAt: base + 200)

        // Another slot and progress continue syncing normally, while the suspended slot stays local.
        let updatedOther = save(elapsed: 80, updatedAt: SyncedSave.maxStamp, source: .infinite(2))
        a.data.saves["inf-classic-easy"] = updatedOther
        complete(&a, level: 2)
        let next = await a.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(next.outcome, .synced)
        XCTAssertEqual(next.replacedSlots, [])
        XCTAssertEqual(next.uploaded, [progressKey, "save-inf-classic-easy"])
        XCTAssertEqual(a.data.saves["main"]?.save?.elapsedSeconds, 12)
        XCTAssertEqual(serverSaveStamp(store, slot: "main"), SyncedSave.maxStamp)
        XCTAssertEqual(serverSaveStamp(store, slot: "inf-classic-easy"), SyncedSave.maxStamp)
        XCTAssertEqual(serverLevels(store), ["classic/easy/2"])

        // Emptying the suspended slot later stays local and does not resurrect the server's max-stamp save.
        store.put(key: key, payload: try XCTUnwrap(save(elapsed: 99, updatedAt: SyncedSave.maxStamp).encoded()),
                  schema: SyncDocuments.currentSchema)
        XCTAssertTrue(a.state.recordSlotEmptied("main", at: SyncedSave.maxStamp, lastSaveStamp: base + 200))
        a.data.saves["main"] = nil
        let emptied = await a.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(emptied.outcome, .synced)
        XCTAssertNil(a.data.saves["main"])
        XCTAssertTrue(a.state.suspendedSlots.contains("main"))
    }

    func testRemoteImplausiblyFutureSaveStampsAreBlocked() async throws {
        let store = InMemorySyncStore()
        let localMain = save(elapsed: 50, updatedAt: 500)
        var device = Device(store)
        device.data.saves["main"] = localMain
        await device.sync(now: 1_000)

        let saves = store.callCount(.save)
        let tooFar = 1_000 + SyncedSave.maxFutureStampSkew + 1
        for futureStamp in [tooFar, SyncedSave.maxStamp] {
            let futureTombstone = SyncedSave.tombstone(at: futureStamp)
            let futureSave = save(elapsed: 99, updatedAt: futureStamp, source: .infinite(2))
            store.put(key: "save-main", payload: try XCTUnwrap(futureTombstone.encoded()),
                      schema: SyncDocuments.currentSchema)
            store.put(key: "save-inf-classic-easy", payload: try XCTUnwrap(futureSave.encoded()),
                      schema: SyncDocuments.currentSchema)

            let result = await device.sync(now: 1_000)
            XCTAssertEqual(result.outcome, .synced)
            XCTAssertEqual(result.replacedSlots, [])
            XCTAssertEqual(device.state.blocked["save-main"], SyncDocuments.currentSchema)
            XCTAssertEqual(device.state.blocked["save-inf-classic-easy"], SyncDocuments.currentSchema)
            XCTAssertEqual(device.data.saves["main"], localMain)
            XCTAssertNil(device.data.saves["inf-classic-easy"])
            XCTAssertTrue(device.state.suspendedSlots.isEmpty)
            XCTAssertEqual(store.callCount(.save), saves)
        }
    }

    func testReenablingSyncPreservesSlotSuspensionForSameZoneUntilResolved() async throws {
        let store = InMemorySyncStore()
        let maxTombstone = SyncedSave.tombstone(at: SyncedSave.maxStamp)
        store.put(key: "save-main", payload: try XCTUnwrap(maxTombstone.encoded()),
                  schema: SyncDocuments.currentSchema)

        var a = Device(store)
        let initial = await a.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(initial.outcome, .synced)
        XCTAssertEqual(a.state.tombstones["main"], SyncedSave.maxStamp)

        let newGame = try XCTUnwrap(save(elapsed: 12, updatedAt: 100).save)
        let savedLocally = a.state.stampLiveSave(newGame, at: SyncedSave.maxStamp)
        XCTAssertNil(savedLocally.updatedAt)
        XCTAssertTrue(a.state.suspendedSlots.contains("main"))
        a.data.saves["main"] = SyncedSave(syncing: savedLocally, fallbackUpdatedAt: 700)

        // Toggle sync off, then back on in the same zone: the new local game must survive full fetch.
        let disabled = await a.sync(now: 750, enabled: false)
        XCTAssertEqual(disabled.outcome, .disabled)
        a.state.resetForEnable()

        let sameZoneAtCeiling = await a.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(sameZoneAtCeiling.outcome, .synced)
        XCTAssertTrue(sameZoneAtCeiling.fullFetch)
        XCTAssertEqual(sameZoneAtCeiling.replacedSlots, [])
        XCTAssertEqual(a.data.saves["main"]?.save?.elapsedSeconds, 12)
        XCTAssertTrue(a.state.suspendedSlots.contains("main"))
        XCTAssertEqual(serverSaveStamp(store, slot: "main"), SyncedSave.maxStamp)

        // Re-enabling again at a normal clock also keeps the suspension while the server still holds maxStamp.
        a.state.resetForEnable()
        let sameZoneLater = await a.sync(now: 800)
        XCTAssertEqual(sameZoneLater.outcome, .synced)
        XCTAssertEqual(sameZoneLater.replacedSlots, [])
        XCTAssertEqual(a.data.saves["main"]?.save?.elapsedSeconds, 12)
        XCTAssertTrue(a.state.suspendedSlots.contains("main"))

        // Once the offending server value is removed, re-syncing lifts the suspension and uploads the local save.
        try await store.delete(key: "save-main", tag: nil)
        a.state.resetForEnable()
        let resolved = await a.sync(now: 800)
        XCTAssertEqual(resolved.outcome, .synced)
        XCTAssertFalse(a.state.suspendedSlots.contains("main"))
        XCTAssertEqual(resolved.uploaded, ["save-main"])
        XCTAssertEqual(serverSaveStamp(store, slot: "main"), 700)

        // Switching to a different zone on re-enable also clears the old zone's suspension.
        store.put(key: "save-main", payload: try XCTUnwrap(maxTombstone.encoded()),
                  schema: SyncDocuments.currentSchema)
        a.data.saves["main"] = nil
        _ = await a.sync(now: SyncedSave.maxStamp)
        let anotherLocal = a.state.stampLiveSave(newGame, at: SyncedSave.maxStamp)
        a.data.saves["main"] = SyncedSave(syncing: anotherLocal, fallbackUpdatedAt: 900)
        XCTAssertTrue(a.state.suspendedSlots.contains("main"))

        store.deleteZone()
        a.state.resetForEnable()
        let newZone = await a.sync(now: 950)
        XCTAssertEqual(newZone.outcome, .synced)
        XCTAssertFalse(a.state.suspendedSlots.contains("main"))
        XCTAssertEqual(newZone.uploaded, ["save-main"])
        XCTAssertEqual(serverSaveStamp(store, slot: "main"), 900)
    }

    // MARK: - Local apply checkpoints

    func testRelaunchBacksUpAFileLeftByAnInterruptedSlotClear() async throws {
        let store = InMemorySyncStore()
        let oldSave = save(elapsed: 50, updatedAt: 500)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let saveURL = directory.appendingPathComponent(SaveSlot.fileName("main"))
        let stateURL = directory.appendingPathComponent("state.json")
        let game = try XCTUnwrap(oldSave.save)
        try SaveCodec.encode(game).write(to: saveURL, options: .atomic)
        var state = SyncState()
        XCTAssertTrue(state.recordSlotEmptied("main", at: 800, lastSaveStamp: oldSave.updatedAt))
        try XCTUnwrap(state.encoded()).write(to: stateURL, options: .atomic)
        // The process exits before removing the save file.
        let durableState = try XCTUnwrap(SyncState.decode(try Data(contentsOf: stateURL)))
        let loaded = try XCTUnwrap(SaveCodec.decode(try Data(contentsOf: saveURL)))
        let local = SyncSnapshot(saves: ["main": SyncedSave(syncing: loaded, fallbackUpdatedAt: 500)])
        store.put(key: "save-main", payload: try XCTUnwrap(oldSave.encoded()), schema: SyncDocuments.currentSchema)

        let engine = SyncEngine(store: store)
        let failedBackup = LocalFiles(data: local, state: durableState, failBackup: true)
        let failed = await engine.run(local: local, state: durableState, now: 900) {
            try await failedBackup.apply($0)
        }
        XCTAssertEqual(failed.outcome, .applyFailed)
        XCTAssertEqual(store.callCount(.save), 0)
        let leftOnDisk = await failedBackup.data
        XCTAssertEqual(leftOnDisk, local)

        let relaunched = SyncEngine(store: store)
        let files = LocalFiles(data: leftOnDisk, state: durableState)
        let result = await relaunched.run(local: leftOnDisk, state: durableState, now: 901) {
            try await files.apply($0)
        }
        let backups = await files.backups
        XCTAssertEqual(backups, ["main": oldSave])
        XCTAssertTrue(result.changedLocally)
        XCTAssertEqual(result.replacedSlots, ["main"])
        XCTAssertEqual(result.snapshot.saves["main"], .tombstone(at: 800))
        let uploaded = try XCTUnwrap(store.document("save-main"))
        XCTAssertEqual(SyncedSave.decode(uploaded.payload), .tombstone(at: 800))
    }

    func testApplyBacksUpTheSaveThatAppearedDuringFetchAndStopsOnBackupFailure() async {
        let store = InMemorySyncStore()
        let engine = SyncEngine(store: store)
        let start = SyncSnapshot()
        let initial = SyncState()
        let localSave = save(elapsed: 30, updatedAt: 500)
        let remoteSave = save(elapsed: 90, updatedAt: 900)
        store.put(key: "save-main", payload: remoteSave.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        var current = SyncSnapshot(saves: ["main": localSave])
        current.progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 100, hints: 0)

        let pinned = LocalFiles(data: current, state: initial, pins: ["main"])
        let held = await engine.run(local: start, state: initial, now: 1_000) {
            try await pinned.apply($0)
        }
        let staged = await pinned.state
        XCTAssertTrue(staged.hasSynced)
        XCTAssertNil(staged.token)
        let heldState = await pinned.finish(held)
        XCTAssertEqual(held.snapshot.saves["main"], localSave)
        XCTAssertNotNil(heldState.held["save-main"])
        XCTAssertEqual(held.replacedSlots, [])
        XCTAssertEqual(held.uploaded, [progressKey])

        let newerRemoteSave = save(elapsed: 100, updatedAt: 950)
        store.put(key: "save-main", payload: newerRemoteSave.encoded() ?? Data(), schema: SyncDocuments.currentSchema)
        let failedBackup = LocalFiles(data: current, state: heldState, failBackup: true)
        let saves = store.callCount(.save)
        let failed = await engine.run(local: start, state: heldState, now: 1_001) {
            try await failedBackup.apply($0)
        }
        XCTAssertEqual(failed.outcome, .applyFailed)
        XCTAssertEqual(store.callCount(.save), saves)
        let stillLocal = await failedBackup.data
        XCTAssertEqual(stillLocal.saves["main"], localSave)

        let retryState = await failedBackup.finish(failed)
        XCTAssertEqual(retryState.token, heldState.token)
        let files = LocalFiles(data: current, state: retryState)
        let retried = await engine.run(local: start, state: retryState, now: 1_002) {
            try await files.apply($0)
        }
        let backups = await files.backups
        XCTAssertEqual(backups, ["main": localSave])
        XCTAssertEqual(retried.replacedSlots, ["main"])
        XCTAssertEqual(retried.snapshot.saves["main"], newerRemoteSave)
    }

    func testConflictCheckpointUsesNewTombstoneAndPersistenceKeepsLaterEdits() async {
        let store = InMemorySyncStore()
        let engine = SyncEngine(store: store)
        let start = SyncSnapshot(saves: ["main": save(elapsed: 30, updatedAt: 500)])
        let initial = SyncState()
        let files = LocalFiles(data: start, state: initial)
        let remote = save(elapsed: 60, updatedAt: 600)
        store.writeBeforeNextSave(SyncDocument(key: "save-main", payload: remote.encoded() ?? Data(),
                                               schema: SyncDocuments.currentSchema))

        let result = await engine.run(local: start, state: initial, now: 700) { checkpoint in
            if store.callCount(.save) == 1 { await files.emptyMainSlot(at: 700) }
            return try await files.apply(checkpoint)
        }
        XCTAssertEqual(result.outcome, .synced)
        XCTAssertEqual(result.replacedSlots, [])
        XCTAssertEqual(result.snapshot.saves["main"], .tombstone(at: 700))
        XCTAssertEqual(serverSaveStamp(store, slot: "main"), 700)
        XCTAssertEqual(store.callCount(.save), 2)

        await files.emptyMainSlot(at: 800)
        let persisted = await files.finish(result)
        XCTAssertEqual(persisted.tombstones, ["main": 800])
    }

    func testRecoveryAfterIncrementalFetchRestartsBeforeUploading() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        for level in 1...3 { complete(&a, level: level) }
        await a.sync()
        await a.sync()

        var reduced = Device(store)
        complete(&reduced, level: 9)
        let recovered = reduced.data
        let files = LocalFiles(data: a.data, state: a.state)
        let changes = store.callCount(.changes)
        let saves = store.callCount(.save)
        let result = await a.engine.run(local: a.data, state: a.state, now: 1_000) { checkpoint in
            if store.callCount(.changes) == changes + 1 { await files.recover(with: recovered) }
            return try await files.apply(checkpoint)
        }

        XCTAssertEqual(result.outcome, .synced)
        XCTAssertTrue(result.fullFetch)
        XCTAssertEqual(store.callCount(.changes), changes + 2)
        XCTAssertEqual(store.callCount(.save), saves + 1)
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2", "classic/easy/3", "classic/easy/9"])
        let restartedState = await files.finish(result)
        XCTAssertNotNil(restartedState.token)

        // Quarantine can also happen after the last checkpoint while the result is being returned.
        await files.recover(with: recovered)
        let lateState = await files.finish(result)
        XCTAssertNil(lateState.token)
        a.state = lateState
        a.data = recovered
        let retried = await a.sync()
        XCTAssertTrue(retried.fullFetch)
        XCTAssertEqual(retried.uploaded, [])
        XCTAssertEqual(retried.snapshot.progress.records.keys.sorted(), serverLevels(store))
    }

    // MARK: - History documents

    func testHistoryMonthKeysAreUTC() {
        XCTAssertEqual(SyncDocuments.historyKey(endedAt: 0), "history-197001")
        XCTAssertEqual(SyncDocuments.historyKey(endedAt: -1), "history-196912")
        XCTAssertEqual(SyncDocuments.historyKey(endedAt: 951_782_400), "history-200002")      // 2000-02-29
        XCTAssertEqual(SyncDocuments.historyKey(endedAt: 1_704_067_199), "history-202312")    // 2023-12-31 23:59:59
        XCTAssertEqual(SyncDocuments.historyKey(endedAt: 1_704_067_200), "history-202401")    // 2024-01-01 00:00:00
        XCTAssertEqual(SyncDocuments.progressKey(mode: .killer, preset: .expert), "progress-killer-expert")
        XCTAssertEqual(SyncDocuments.saveKey(slot: "inf-classic-easy"), "save-inf-classic-easy")

        var snapshot = SyncSnapshot()
        snapshot.history = [record(level: 2, endedAt: december), record(level: 1, endedAt: november),
                            record(level: 1, endedAt: november)]
        snapshot.progress.markPlayed(mode: .killer, preset: .medium, level: 4)
        snapshot.saves["inf-classic-easy"] = SyncedSave.tombstone(at: 7)
        let payloads = SyncDocuments.payloads(of: snapshot)
        XCTAssertEqual(payloads.keys.sorted(), ["history-202311", "history-202312", "progress-killer-medium",
                                                "save-inf-classic-easy"])
        XCTAssertEqual(SyncDocuments.payloads(of: SyncSnapshot()).count, 0, "empty data makes no document")
        // `seq` and the order of the local list are not part of a document.
        var renumbered = snapshot
        renumbered.history = [record(level: 1, endedAt: november), record(level: 2, endedAt: december)]
        renumbered.history[0].seq = 41
        XCTAssertEqual(SyncDocuments.payloads(of: renumbered), payloads)
    }

    func testCappedHistoryConvergesAcrossMonths() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        // B: five games on 9–13 November. A: 1 000 later games, one per hour from 14 November into December.
        for day in 1...5 {
            b.data.history.append(record(level: day, endedAt: november - 86_400 * day))
        }
        for i in 0..<HistoryLog.maxRecords {
            a.data.history.append(record(level: 1 + i % 300, endedAt: november + 3_600 * i))
        }
        await b.sync()
        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.data.history.count, HistoryLog.maxRecords)
        XCTAssertEqual(a.data.history.first?.endedAt, november, "the five older games fall to the local cap")
        XCTAssertEqual(result.uploaded, ["history-202311", "history-202312"])

        let nov = try? JSONDecoder().decode([HistoryRecord].self, from: store.document("history-202311")?.payload ?? Data())
        XCTAssertEqual(nov?.count, 391, "both devices' November records survive")
        let dec = try? JSONDecoder().decode([HistoryRecord].self, from: store.document("history-202312")?.payload ?? Data())
        XCTAssertEqual(dec?.count, 614)

        await assertQuiet(&a, store)
        await b.sync()
        assertConverged(a, b)
        await assertQuiet(&b, store)
    }

    func testCappedHistoryConvergesWithinOneMonthAndKeepsNewestRows() async {
        let store = InMemorySyncStore()
        let key = "history-202311"
        var a = Device(store)
        var b = Device(store)
        let tied = [record(level: 1, endedAt: november), record(level: 2, endedAt: november)]
        let orderedTies = tied.sorted { $0.syncID < $1.syncID }
        a.data.history = tied + (1..<(HistoryLog.maxRecords - 1)).map { record(level: 1, endedAt: november + $0) }
        let first = await a.sync()
        XCTAssertEqual(first.uploaded, [key])
        await b.sync()
        assertConverged(a, b)
        await assertQuiet(&a, store)

        let newest = record(level: 2, endedAt: november + HistoryLog.maxRecords)
        a.data.history = Array(a.data.history.dropFirst()) + [newest]
        let update = await a.sync()
        XCTAssertEqual(update.outcome, .synced)
        XCTAssertEqual(update.uploaded, [key])
        let server = try? JSONDecoder().decode([HistoryRecord].self, from: store.document(key)?.payload ?? Data())
        XCTAssertEqual(server?.count, HistoryLog.maxRecords)
        XCTAssertEqual(server?.first?.syncID, orderedTies.last?.syncID)
        XCTAssertEqual(a.data.history.count, HistoryLog.maxRecords)
        XCTAssertEqual(a.data.history.last?.syncID, newest.syncID)

        await assertQuiet(&a, store)
        await b.sync()
        assertConverged(a, b)
        await assertQuiet(&b, store)

        var c = Device(store)
        c.data.history = Array(orderedTies.prefix(1))
        let saves = store.callCount(.save)
        let alreadyCapped = await c.sync()
        XCTAssertEqual(alreadyCapped.outcome, .synced)
        XCTAssertEqual(store.callCount(.save), saves)
        XCTAssertTrue(c.state.historyBacklog.isEmpty)
        XCTAssertEqual(c.historyJournal.records.map(\.syncID), orderedTies.prefix(1).map(\.syncID),
                       "the bounded server month never confirmed this row")
        assertConverged(a, c)
        await assertQuiet(&c, store)
    }

    func testHistoryDisplacedBeforeAnUploadFailureIsRetriedAfterRelaunch() async {
        let store = InMemorySyncStore()
        let key = "history-202311"
        var a = Device(store)
        var b = Device(store)
        let oldest = record(level: 1, endedAt: november - 1)
        a.data.history = [oldest]
        b.data.history = (0..<HistoryLog.maxRecords).map { record(level: 2, endedAt: december + $0) }
        await b.sync()
        store.failNext(.save, with: .offline(retryAfter: nil))

        let pending = await a.sync()
        XCTAssertEqual(pending.outcome, .pending(.offline))
        XCTAssertEqual(a.state.pending, [key])
        XCTAssertTrue(a.state.historyBacklog.isEmpty)
        XCTAssertEqual(a.historyJournal.records.map(\.syncID), [oldest.syncID])
        assertConverged(a, b)

        a.relaunch(store)
        let retried = await a.sync()
        XCTAssertEqual(retried.outcome, .synced)
        XCTAssertEqual(retried.uploaded, [key])
        XCTAssertTrue(a.state.historyBacklog.isEmpty)
        XCTAssertTrue(a.historyJournal.isEmpty)
        let server = try? JSONDecoder().decode([HistoryRecord].self, from: store.document(key)?.payload ?? Data())
        XCTAssertEqual(server?.count, 1)
        XCTAssertEqual(server?.first?.syncID, oldest.syncID)
        await assertQuiet(&a, store)
    }

    // MARK: - Maintenance and bookkeeping

    /// A single document deleted on the server (not the zone) is simply uploaded again from the local data.
    func testDeletedDocumentIsUploadedAgain() async throws {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        await a.sync()
        try await store.delete(key: progressKey, tag: nil)
        XCTAssertNil(store.document(progressKey))

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertEqual(result.uploaded, [progressKey])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1"])
        XCTAssertEqual(levels(a), ["classic/easy/1"])
    }

    func testDeleteBetweenFetchAndUploadRejectsTheStaleTag() async throws {
        let store = InMemorySyncStore()
        var device = Device(store)
        complete(&device, level: 1)
        await device.sync()
        let tag = try XCTUnwrap(store.document(progressKey)?.tag)
        complete(&device, level: 2)
        let files = LocalFiles(data: device.data, state: device.state)
        let key = progressKey
        let result = await device.engine.run(local: device.data, state: device.state, now: 1_000) { checkpoint in
            try await store.delete(key: key, tag: tag)
            return try await files.apply(checkpoint)
        }
        XCTAssertEqual(result.outcome, .pending(.offline))
        XCTAssertEqual(result.uploaded, [])
        XCTAssertNil(store.document(key))

        device.state = await files.finish(result)
        let retried = await device.sync()
        XCTAssertEqual(retried.uploaded, [key])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1", "classic/easy/2"])
    }

    /// B2: "a quarantined local file contributes nothing; the join then restores that data from iCloud". The app
    /// asks for a full fetch, so the thinner local value is never uploaded over the server's copy.
    func testLostLocalDataIsRestoredNotUploadedOverTheServer() async {
        let store = InMemorySyncStore()
        var a = Device(store)
        complete(&a, level: 1)
        complete(&a, level: 2)
        complete(&a, level: 3)
        a.data.history = [record(level: 1, endedAt: november)]
        await a.sync()
        await a.sync()

        // `progress.json` and `history.json` were quarantined; the player then finishes one more level.
        a.data = SyncSnapshot()
        complete(&a, level: 9)
        a.state.requireFullFetch()
        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertTrue(result.fullFetch)
        let all: [String] = ["classic/easy/1", "classic/easy/2", "classic/easy/3", "classic/easy/9"]
        XCTAssertEqual(levels(a), all)
        XCTAssertEqual(serverLevels(store), all)
        XCTAssertEqual(a.data.history.count, 1)
        await assertQuiet(&a, store)
    }

    func testStateCoding() {
        XCTAssertEqual(SyncState.decode(Data("{}".utf8)), SyncState(), "missing keys default")
        XCTAssertNil(SyncState.decode(Data("{\"schemaVersion\":2}".utf8)), "a newer state file is not read")
        XCTAssertNil(SyncState.decode(Data("{\"halt\":\"somethingNew\"}".utf8)), "an unknown halt is not dropped")
        XCTAssertNil(SyncState.decode(Data("[]".utf8)))

        var state = SyncState()
        state.token = Data([0, 1, 2, 255])
        state.known["infinite"] = SyncKnownDocument(tag: Data([7]), hash: "00000000000000AB")
        state.known["save-main"] = SyncKnownDocument(tag: nil, hash: "0000000000000001")
        state.pending = ["infinite"]
        state.blocked["history-202311"] = 2
        state.futureRetryAt["save-main"] = 2_000
        state.held["save-main"] = SyncHeldDocument(payload: Data("{}".utf8), schema: 1, tag: Data([9]))
        state.tombstones["main"] = 800
        state.userHash = "user-1"
        state.halt = SyncHalt.zoneDeleted
        state.retryNotBefore = 1_060
        guard let bytes = state.encoded() else {
            XCTFail("state does not encode")
            return
        }
        XCTAssertEqual(SyncState.decode(bytes), state)
        XCTAssertTrue(state.hasSynced)
        XCTAssertFalse(SyncState().hasSynced)

        state.resetForEnable()
        XCTAssertFalse(state.hasSynced)
        XCTAssertNil(state.userHash)
        XCTAssertNil(state.halt)
        XCTAssertNil(state.retryNotBefore)
        XCTAssertTrue(state.pending.isEmpty)
        XCTAssertEqual(state.tombstones, ["main": 800])
        XCTAssertEqual(state.encoded().flatMap(SyncState.decode), state)

        var suspended = SyncState()
        suspended.tombstones["main"] = SyncedSave.maxStamp
        if let game = save(elapsed: 10, updatedAt: 100).save {
            _ = suspended.stampLiveSave(game, at: SyncedSave.maxStamp)
        }
        suspended.resetForEnable()
        XCTAssertEqual(suspended.suspendedSlots, ["main"])
        XCTAssertEqual(suspended.encoded().flatMap(SyncState.decode), suspended)

        XCTAssertEqual(SyncHistoryJournal.decode(Data("{}".utf8)), SyncHistoryJournal())
        XCTAssertNil(SyncHistoryJournal.decode(Data("{\"schemaVersion\":2}".utf8)))
        let journal = SyncHistoryJournal(records: [record(level: 1, endedAt: november)])
        XCTAssertEqual(journal.encoded().flatMap(SyncHistoryJournal.decode), journal)
    }

    /// Snapshot merging keeps newer local saves and joins the other data.
    func testSnapshotMergingKeepsWhatWasPlayedDuringThePass() {
        var now = SyncSnapshot()
        now.progress.markCompleted(mode: .classic, preset: .easy, level: 2, seconds: 50, hints: 0)
        now.history = [record(level: 2, endedAt: december)]
        now.saves["main"] = save(elapsed: 70, updatedAt: 900)
        var fromPass = SyncSnapshot()
        fromPass.progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 60, hints: 0)
        fromPass.history = [record(level: 1, endedAt: november)]
        fromPass.saves["main"] = save(elapsed: 50, updatedAt: 500)
        fromPass.saves["inf-classic-easy"] = SyncedSave.tombstone(at: 300)

        let applied = now.merging(fromPass)
        XCTAssertEqual(applied.progress.records.keys.sorted(), ["classic/easy/1", "classic/easy/2"])
        XCTAssertEqual(applied.history.map { $0.endedAt }, [november, december])
        XCTAssertEqual(applied.history.map { $0.seq }, [1, 2])
        XCTAssertEqual(applied.saves["main"]?.updatedAt, 900)
        XCTAssertEqual(applied.tombstones, ["inf-classic-easy": 300])
        XCTAssertEqual(applied, fromPass.merging(now))
        XCTAssertEqual(applied.merging(fromPass), applied)
    }

    // MARK: - Review-4 regressions

    func testDelayedPassResultCannotOverwriteNewerPassBacklog() async throws {
        let store = InMemorySyncStore()
        var b = Device(store)
        b.data.history = (0..<HistoryLog.maxRecords).map { record(level: 2, endedAt: december + $0) }
        await b.sync()

        let engine = SyncEngine(store: store)
        let files = LocalFiles(data: SyncSnapshot(), state: SyncState())
        let resultA = await engine.run(local: await files.data, state: await files.state, now: 1_705_000_000) {
            try await files.apply($0)
        }
        XCTAssertEqual(resultA.outcome, .synced)

        // Pass B runs before A persists its final result, displaces a local row at the cap, and fails upload.
        let oldest = record(level: 1, endedAt: november - 1)
        let dataForB = SyncSnapshot(history: [oldest])
        let stateBeforeB = await files.state
        let filesB = LocalFiles(data: dataForB, state: stateBeforeB)
        store.failNext(.save, with: .offline(retryAfter: nil))
        let resultB = await engine.run(local: dataForB, state: stateBeforeB, now: 1_705_000_001) {
            try await filesB.apply($0)
        }
        XCTAssertEqual(resultB.outcome, .pending(.offline))
        let stateAfterB = await filesB.finish(resultB)
        let journalAfterB = await filesB.historyJournal
        XCTAssertTrue(stateAfterB.historyBacklog.isEmpty)
        XCTAssertEqual(journalAfterB.records.map(\.syncID), [oldest.syncID])
        XCTAssertEqual(stateAfterB.pending, ["history-202311"])
        XCTAssertNil(store.document("history-202311"))

        // Persisting A's older result in reverse order must not overwrite B's journal or state.
        let stateAfterDelayedA = resultA.stateForPersistence(current: stateAfterB)
        let journalAfterDelayedA = resultA.historyJournalForPersistence(current: journalAfterB, state: stateAfterB)
        XCTAssertEqual(stateAfterDelayedA, stateAfterB)
        XCTAssertEqual(journalAfterDelayedA, journalAfterB)

        // The next pass uploads the preserved journal row and clears it upon server confirmation.
        let currentData = await filesB.data
        let filesC = LocalFiles(data: currentData, state: stateAfterDelayedA, historyJournal: journalAfterDelayedA)
        let resultC = await engine.run(local: currentData, state: stateAfterDelayedA,
                                       historyJournal: journalAfterDelayedA, now: 1_705_000_002) {
            try await filesC.apply($0)
        }
        XCTAssertEqual(resultC.outcome, .synced)
        XCTAssertEqual(resultC.uploaded, ["history-202311"])
        _ = await filesC.finish(resultC)
        let clearedJournal = await filesC.historyJournal
        XCTAssertTrue(clearedJournal.isEmpty)
        let server = try JSONDecoder().decode([HistoryRecord].self,
                                              from: XCTUnwrap(store.document("history-202311")?.payload))
        XCTAssertEqual(server.map(\.syncID), [oldest.syncID])
    }

    func testAccountSwitchBeforeFetchHaltsEvenOnFirstTokenlessFetch() async {
        // First tokenless fetch: account switches between availability() and changes().
        let firstStore = InMemorySyncStore()
        let firstSwitch = AccountSwitchingBeforeFetchStore(store: firstStore,
                                                           nextAccount: .available(userHash: "user-2"))
        let firstEngine = SyncEngine(store: firstSwitch)
        var local = SyncSnapshot()
        local.progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 100, hints: 0)
        let firstFiles = LocalFiles(data: local, state: SyncState())
        let firstResult = await firstEngine.run(local: local, state: SyncState(), now: 1_000) {
            try await firstFiles.apply($0)
        }
        let firstState = await firstFiles.finish(firstResult)
        XCTAssertEqual(firstResult.outcome, .halted(.accountChanged))
        XCTAssertEqual(firstState.halt, .accountChanged)
        XCTAssertNil(firstState.userHash)
        XCTAssertEqual(firstStore.callCount(.save), 0)
        XCTAssertTrue(firstStore.keys.isEmpty)

        // Re-enabling explicitly syncs with the new account.
        var reenabled = firstState
        reenabled.resetForEnable()
        let directEngine = SyncEngine(store: firstStore)
        let reenabledFiles = LocalFiles(data: local, state: reenabled)
        let merged = await directEngine.run(local: local, state: reenabled, now: 1_001) {
            try await reenabledFiles.apply($0)
        }
        let mergedState = await reenabledFiles.finish(merged)
        XCTAssertEqual(merged.outcome, .synced)
        XCTAssertEqual(mergedState.userHash, "user-2")
        XCTAssertEqual(serverLevels(firstStore), ["classic/easy/1"])

        // Incremental fetch after a prior sync: switch before fetch halts as well.
        let store = InMemorySyncStore()
        var device = Device(store)
        complete(&device, level: 1)
        await device.sync()
        let saves = store.callCount(.save)
        complete(&device, level: 2)

        let switchingEngine = SyncEngine(store: AccountSwitchingBeforeFetchStore(
            store: store, nextAccount: .available(userHash: "user-2")))
        let files = LocalFiles(data: device.data, state: device.state)
        let incremental = await switchingEngine.run(local: device.data, state: device.state, now: 1_002) {
            try await files.apply($0)
        }
        let incrementalState = await files.finish(incremental)
        XCTAssertEqual(incremental.outcome, .halted(.accountChanged))
        XCTAssertEqual(incrementalState.halt, .accountChanged)
        XCTAssertEqual(incrementalState.userHash, "user-1")
        XCTAssertEqual(store.callCount(.save), saves)
        XCTAssertEqual(serverLevels(store), ["classic/easy/1"])
    }

    func testAccountSwitchBeforeUploadHaltsWithoutUploading() async {
        let store = InMemorySyncStore()
        let engine = SyncEngine(store: store)
        var local = SyncSnapshot()
        local.progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 100, hints: 0)
        let files = LocalFiles(data: local, state: SyncState())

        let result = await engine.run(local: local, state: SyncState(), now: 1_000) { checkpoint in
            store.setAccount(.available(userHash: "user-2"))
            return try await files.apply(checkpoint)
        }
        let haltedState = await files.finish(result)
        XCTAssertEqual(result.outcome, .halted(.accountChanged))
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(haltedState.halt, .accountChanged)
        XCTAssertEqual(store.callCount(.save), 1)
        XCTAssertEqual(serverLevels(store), [])

        let blocked = await engine.run(local: local, state: haltedState, now: 1_001) {
            try await files.apply($0)
        }
        XCTAssertEqual(blocked.outcome, .halted(.accountChanged))
        XCTAssertEqual(store.callCount(.save), 1)

        var reenabled = haltedState
        reenabled.resetForEnable()
        let filesAfterEnable = LocalFiles(data: local, state: reenabled)
        let resumed = await engine.run(local: local, state: reenabled, now: 1_002) {
            try await filesAfterEnable.apply($0)
        }
        XCTAssertEqual(resumed.outcome, .synced)
        XCTAssertEqual(serverLevels(store), ["classic/easy/1"])
    }

    func testRemoteOutOfRangeTimestampsAreBlocked() async throws {
        let store = InMemorySyncStore()
        var device = Device(store)
        device.data.infinite.stats["classic/easy"] = InfiniteStats(completed: 3, currentStreak: 2, bestStreak: 2,
                                                                   bestSeconds: 90, totalSeconds: 300, streakAt: 1_000)
        device.data.history = [record(level: 1, endedAt: november)]
        let validHistory = try XCTUnwrap(
            SyncDocuments.payloads(of: SyncSnapshot(history: device.data.history))["history-202311"]
        )
        store.put(key: "history-202311", payload: validHistory, schema: SyncDocuments.currentSchema)

        for badStreakAt in [-1, SyncedSave.maxStamp + 1, Int.max] {
            var badInfinite = InfiniteProgress()
            badInfinite.stats["classic/easy"] = InfiniteStats(completed: 9, currentStreak: 0, bestStreak: 9,
                                                              bestSeconds: 10, totalSeconds: 90,
                                                              streakAt: badStreakAt)
            let payload = try XCTUnwrap(badInfinite.encoded())
            store.put(key: SyncDocuments.infiniteKey, payload: payload, schema: SyncDocuments.currentSchema)
            await device.sync()
            XCTAssertEqual(device.state.blocked[SyncDocuments.infiniteKey], SyncDocuments.currentSchema)
            XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.currentStreak, 2)
            XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.streakAt, 1_000)
            XCTAssertEqual(store.document(SyncDocuments.infiniteKey)?.payload, payload)
        }

        for badEndedAt in [-1, SyncedSave.maxStamp + 1, Int.max] {
            let badRecord = record(level: 9, endedAt: badEndedAt)
            let key = SyncDocuments.historyKey(endedAt: badEndedAt)
            let payload = try JSONEncoder().encode([badRecord])
            store.put(key: key, payload: payload, schema: SyncDocuments.currentSchema)
            await device.sync()
            XCTAssertEqual(device.state.blocked[key], SyncDocuments.currentSchema)
            XCTAssertEqual(device.data.history.map(\.endedAt), [november])
            XCTAssertEqual(store.document(key)?.payload, payload)
        }

        for badStamp in [-1, SyncedSave.maxStamp + 1] {
            let badTombstone = SyncedSave.tombstone(at: badStamp)
            let payload = try XCTUnwrap(badTombstone.encoded())
            store.put(key: "save-main", payload: payload, schema: SyncDocuments.currentSchema)
            await device.sync()
            XCTAssertEqual(device.state.blocked["save-main"], SyncDocuments.currentSchema)
            XCTAssertNil(device.data.saves["main"])
        }
        XCTAssertEqual(store.callCount(.save), 0)
    }

    func testMaxValidStreakStampDoesNotLetLowerRemoteStreakWinAndFlagsOutOfRangeLocal() async throws {
        let store = InMemorySyncStore()
        var remote = InfiniteProgress()
        remote.stats["classic/easy"] = InfiniteStats(completed: 2, currentStreak: 0, bestStreak: 2,
                                                     bestSeconds: 80, totalSeconds: 160,
                                                     streakAt: SyncedSave.maxStamp)
        store.put(key: SyncDocuments.infiniteKey, payload: try XCTUnwrap(remote.encoded()),
                  schema: SyncDocuments.currentSchema)

        var device = Device(store)
        let first = await device.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(first.outcome, .synced)
        XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.streakAt, SyncedSave.maxStamp)

        // Completing locally advances streakAt past maxStamp so the lower remote streak cannot win ties,
        // while valid cursor and independent stats still upload and only the streak pair falls back.
        device.data.infinite.recordCompleted(mode: .classic, difficulty: easy, index: 1,
                                             seconds: 50, assisted: false, now: SyncedSave.maxStamp)
        XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.currentStreak, 1)
        XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.streakAt, SyncedSave.maxStamp + 1)

        let second = await device.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(second.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(device.state.pending, [SyncDocuments.infiniteKey])
        XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.currentStreak, 1)
        XCTAssertEqual(second.uploaded, [SyncDocuments.infiniteKey])
        XCTAssertEqual(store.callCount(.save), 1)
        let serverDoc = try XCTUnwrap(store.document(SyncDocuments.infiniteKey))
        let serverInfinite = try XCTUnwrap(InfiniteProgress.decode(serverDoc.payload))
        XCTAssertEqual(serverInfinite.cursors["classic/easy"], 2)
        XCTAssertEqual(serverInfinite.stats["classic/easy"],
                       InfiniteStats(completed: 3, currentStreak: 0, bestStreak: 2, bestSeconds: 50,
                                     totalSeconds: 210, streakAt: SyncedSave.maxStamp))

        let steady = await device.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(steady.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(steady.uploaded, [])
        XCTAssertEqual(store.callCount(.save), 1)
    }

    func testInfiniteCursorBudgetBlocksImpracticalCursors() async throws {
        let store = InMemorySyncStore()
        var device = Device(store)
        device.data.infinite.cursors["classic/easy"] = 3

        for badCursor in [SyncDocuments.maxInfiniteIndex + 1, 1_000_000, Int.max] {
            var bad = InfiniteProgress()
            bad.cursors["classic/easy"] = badCursor
            let payload = try XCTUnwrap(bad.encoded())
            store.put(key: SyncDocuments.infiniteKey, payload: payload, schema: SyncDocuments.currentSchema)
            await device.sync()
            XCTAssertEqual(device.state.blocked[SyncDocuments.infiniteKey], SyncDocuments.currentSchema)
            XCTAssertEqual(device.data.infinite.cursors["classic/easy"], 3)
            XCTAssertEqual(store.document(SyncDocuments.infiniteKey)?.payload, payload)
        }

        let overBudgetSave = save(elapsed: 50, updatedAt: 500, source: .infinite(SyncDocuments.maxInfiniteIndex + 1))
        store.put(key: "save-inf-classic-easy", payload: try XCTUnwrap(overBudgetSave.encoded()),
                  schema: SyncDocuments.currentSchema)
        await device.sync()
        XCTAssertEqual(device.state.blocked["save-inf-classic-easy"], SyncDocuments.currentSchema)
        XCTAssertNil(device.data.saves["inf-classic-easy"])
        XCTAssertEqual(store.callCount(.save), 0)

        var atBudget = InfiniteProgress()
        atBudget.cursors["classic/easy"] = SyncDocuments.maxInfiniteIndex
        store.put(key: SyncDocuments.infiniteKey, payload: try XCTUnwrap(atBudget.encoded()),
                  schema: SyncDocuments.currentSchema)
        let accepted = await device.sync()
        XCTAssertEqual(accepted.outcome, .synced)
        XCTAssertNil(device.state.blocked[SyncDocuments.infiniteKey])
        XCTAssertEqual(device.data.infinite.cursors["classic/easy"], SyncDocuments.maxInfiniteIndex)
    }

    func testOutOfRangeLocalInfiniteCannotReportSyncedWhenOmitted() async throws {
        let store = InMemorySyncStore()
        var onlyOutOfRange = Device(store)
        onlyOutOfRange.data.infinite.cursors["classic/easy"] = SyncDocuments.maxInfiniteIndex + 1
        let omitted = await onlyOutOfRange.sync(now: 1_000)
        XCTAssertEqual(omitted.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(onlyOutOfRange.state.pending, [SyncDocuments.infiniteKey])
        XCTAssertNil(store.document(SyncDocuments.infiniteKey))

        var device = Device(store)
        device.data.infinite.cursors["classic/easy"] = SyncDocuments.maxInfiniteIndex
        device.data.infinite.recordCompleted(mode: .classic, difficulty: easy, index: SyncDocuments.maxInfiniteIndex,
                                             seconds: 90, assisted: false, now: 1_000)
        device.data.infinite.recordCompleted(mode: .killer, difficulty: easy, index: 1,
                                             seconds: 80, assisted: false, now: 1_001)
        complete(&device, level: 1)

        XCTAssertEqual(device.data.infinite.cursors["classic/easy"], SyncDocuments.maxInfiniteIndex + 1)
        XCTAssertEqual(device.data.infinite.cursors["killer/easy"], 2)

        let result = await device.sync(now: 1_002)
        XCTAssertEqual(result.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(device.state.pending, [SyncDocuments.infiniteKey])
        let uploadedInfinite = try XCTUnwrap(
            store.document(SyncDocuments.infiniteKey).flatMap { InfiniteProgress.decode($0.payload) }
        )
        XCTAssertNil(uploadedInfinite.cursors["classic/easy"])
        XCTAssertEqual(uploadedInfinite.cursors["killer/easy"], 2)
        XCTAssertEqual(result.uploaded, [SyncDocuments.infiniteKey, progressKey])
        XCTAssertEqual(serverLevels(store), ["classic/easy/1"])

        // Offline fetch failure still keeps the out-of-range infinite document pending.
        store.setOffline(true)
        let offline = await device.sync(now: 1_003)
        XCTAssertEqual(offline.outcome, .offline)
        XCTAssertEqual(device.state.pending, [SyncDocuments.infiniteKey])
    }

    func testUnrelatedInfiniteStreamConvergesAfterAnotherCrossesBound() async throws {
        let store = InMemorySyncStore()
        var a = Device(store)
        var b = Device(store)
        let hard = Difficulty.preset(.hard)

        // Both devices start synced at the cursor budget for classic/easy and maxStamp for killer/hard.
        a.data.infinite.cursors["classic/easy"] = SyncDocuments.maxInfiniteIndex
        b.data.infinite.stats["killer/hard"] = InfiniteStats(completed: 1, currentStreak: 0, bestStreak: 1,
                                                             bestSeconds: 70, totalSeconds: 70,
                                                             streakAt: SyncedSave.maxStamp)
        await a.sync(now: SyncedSave.maxStamp)
        await b.sync(now: SyncedSave.maxStamp)
        await a.sync(now: SyncedSave.maxStamp)

        // Device A crosses both bounds: classic/easy cursor -> 10_001 and killer/hard streakAt -> maxStamp + 1,
        // while also advancing an unrelated stream (killer/easy). Device B advances another unrelated stream.
        a.data.infinite.recordSkipped(mode: .classic, difficulty: easy, index: SyncDocuments.maxInfiniteIndex,
                                      now: SyncedSave.maxStamp)
        a.data.infinite.recordCompleted(mode: .killer, difficulty: hard, index: 1,
                                        seconds: 60, assisted: false, now: SyncedSave.maxStamp)
        a.data.infinite.recordCompleted(mode: .killer, difficulty: easy, index: 1,
                                        seconds: 50, assisted: false, now: SyncedSave.maxStamp)
        b.data.infinite.recordCompleted(mode: .classic, difficulty: hard, index: 1,
                                        seconds: 40, assisted: false, now: SyncedSave.maxStamp)

        let syncA1 = await a.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(syncA1.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(syncA1.uploaded, [SyncDocuments.infiniteKey])
        XCTAssertEqual(a.data.infinite.cursors["classic/easy"], SyncDocuments.maxInfiniteIndex + 1)
        XCTAssertEqual(a.data.infinite.stats["killer/hard"]?.streakAt, SyncedSave.maxStamp + 1)
        XCTAssertEqual(a.data.infinite.stats["killer/hard"]?.currentStreak, 1)

        let syncB1 = await b.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(syncB1.outcome, .synced)
        XCTAssertEqual(b.data.infinite.cursors["classic/easy"], SyncDocuments.maxInfiniteIndex)
        XCTAssertEqual(b.data.infinite.cursors["killer/easy"], 2)
        XCTAssertEqual(b.data.infinite.cursors["classic/hard"], 2)
        XCTAssertEqual(b.data.infinite.stats["killer/hard"],
                       InfiniteStats(completed: 2, currentStreak: 0, bestStreak: 1, bestSeconds: 60,
                                     totalSeconds: 130, streakAt: SyncedSave.maxStamp))

        let syncA2 = await a.sync(now: SyncedSave.maxStamp)
        XCTAssertEqual(syncA2.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(syncA2.uploaded, [])
        XCTAssertEqual(a.data.infinite.cursors["classic/easy"], SyncDocuments.maxInfiniteIndex + 1)
        XCTAssertEqual(a.data.infinite.cursors["killer/easy"], 2)
        XCTAssertEqual(a.data.infinite.cursors["classic/hard"], 2)
        XCTAssertEqual(a.data.infinite.stats["killer/easy"], b.data.infinite.stats["killer/easy"])
        XCTAssertEqual(a.data.infinite.stats["classic/hard"], b.data.infinite.stats["classic/hard"])
        XCTAssertEqual(a.data.infinite.stats["killer/hard"]?.currentStreak, 1)

        // Server preserved the last readable streak pair for killer/hard alongside independent valid stats.
        let serverDoc = try XCTUnwrap(store.document(SyncDocuments.infiniteKey))
        let serverInfinite = try XCTUnwrap(InfiniteProgress.decode(serverDoc.payload))
        XCTAssertEqual(serverInfinite.cursors["classic/easy"], SyncDocuments.maxInfiniteIndex)
        XCTAssertEqual(serverInfinite.cursors["killer/easy"], 2)
        XCTAssertEqual(serverInfinite.cursors["classic/hard"], 2)
        XCTAssertEqual(serverInfinite.stats["killer/hard"],
                       InfiniteStats(completed: 2, currentStreak: 0, bestStreak: 1, bestSeconds: 60,
                                     totalSeconds: 130, streakAt: SyncedSave.maxStamp))
        await assertQuiet(&b, store, now: SyncedSave.maxStamp)
    }

    // MARK: - Review-6 regressions

    func testTemporaryClockSkewRecoversSaveSlotWhenClockCatchesUpWithoutServerWrite() async throws {
        let store = InMemorySyncStore()
        var sender = Device(store)
        var receiver = Device(store)

        // Sender's clock is 1 day + 100s ahead of receiver's clock (1_000).
        let skewedTime = 1_000 + SyncedSave.maxFutureStampSkew + 100
        let expectedRetryAt = skewedTime - SyncedSave.maxFutureStampSkew
        let skewedSave = save(elapsed: 90, updatedAt: skewedTime)
        sender.data.saves["main"] = skewedSave
        await sender.sync(now: skewedTime)

        let localSave = save(elapsed: 20, updatedAt: 500)
        receiver.data.saves["main"] = localSave
        let initialSaves = store.callCount(.save)

        // Receiver defers the future save, records the retry time, and advances its fetch token.
        let first = await receiver.sync(now: 1_000)
        XCTAssertEqual(first.outcome, .synced)
        XCTAssertEqual(receiver.state.blocked["save-main"], SyncDocuments.currentSchema)
        XCTAssertEqual(receiver.state.futureRetryAt["save-main"], expectedRetryAt)
        XCTAssertEqual(receiver.data.saves["main"], localSave)
        XCTAssertNotNil(receiver.state.token)
        XCTAssertEqual(store.callCount(.save), initialSaves)

        // Still 1s before retry time: stays deferred with no full fetch or upload.
        let stillEarly = await receiver.sync(now: expectedRetryAt - 1)
        XCTAssertEqual(stillEarly.outcome, .synced)
        XCTAssertFalse(stillEarly.fullFetch)
        XCTAssertEqual(receiver.state.blocked["save-main"], SyncDocuments.currentSchema)
        XCTAssertEqual(receiver.data.saves["main"], localSave)
        XCTAssertEqual(store.callCount(.save), initialSaves)

        // Receiver's clock catches up without any new server write: refetches and applies the save.
        let caughtUp = await receiver.sync(now: expectedRetryAt)
        XCTAssertEqual(caughtUp.outcome, .synced)
        XCTAssertTrue(caughtUp.fullFetch)
        XCTAssertEqual(caughtUp.replacedSlots, ["main"])
        XCTAssertNil(receiver.state.blocked["save-main"])
        XCTAssertNil(receiver.state.futureRetryAt["save-main"])
        XCTAssertEqual(receiver.data.saves["main"], skewedSave)

        // Same recovery works for a tombstone sent with temporary future clock skew.
        let skewedTombstoneTime = expectedRetryAt + SyncedSave.maxFutureStampSkew + 200
        let tombstoneRetryAt = skewedTombstoneTime - SyncedSave.maxFutureStampSkew
        XCTAssertTrue(sender.state.recordSlotEmptied("main", at: skewedTombstoneTime, lastSaveStamp: skewedTime))
        sender.data.saves["main"] = nil
        await sender.sync(now: skewedTombstoneTime)

        let tombstoneDeferred = await receiver.sync(now: expectedRetryAt)
        XCTAssertEqual(tombstoneDeferred.outcome, .synced)
        XCTAssertEqual(receiver.state.blocked["save-main"], SyncDocuments.currentSchema)
        XCTAssertEqual(receiver.state.futureRetryAt["save-main"], tombstoneRetryAt)
        XCTAssertEqual(receiver.data.saves["main"], skewedSave)

        let tombstoneApplied = await receiver.sync(now: tombstoneRetryAt)
        XCTAssertEqual(tombstoneApplied.outcome, .synced)
        XCTAssertTrue(tombstoneApplied.fullFetch)
        XCTAssertEqual(tombstoneApplied.replacedSlots, ["main"])
        XCTAssertNil(receiver.state.blocked["save-main"])
        XCTAssertNil(receiver.state.futureRetryAt["save-main"])
        XCTAssertEqual(receiver.data.saves["main"], SyncedSave.tombstone(at: skewedTombstoneTime))
        await assertQuiet(&receiver, store)
    }

    func testFutureHistoryAndStreakTimestampsAreDeferredAndDoNotCrowdOutNormalPlay() async throws {
        let store = InMemorySyncStore()
        var device = Device(store)
        let now = 1_705_000_000
        device.data.history = (0..<5).map { record(level: 1 + $0, endedAt: now - 100 + $0) }
        device.data.infinite.stats["classic/easy"] = InfiniteStats(completed: 4, currentStreak: 4, bestStreak: 4,
                                                                   bestSeconds: 50, totalSeconds: 200,
                                                                   streakAt: now - 50)
        await device.sync(now: now)

        // Remote year-9999 history and streak timestamps are deferred before apply and never overwrite the server.
        let farFutureRecord = record(level: 99, endedAt: SyncedSave.maxStamp, seconds: 10)
        let farFutureHistoryKey = SyncDocuments.historyKey(endedAt: SyncedSave.maxStamp)
        let farFutureHistoryPayload = try JSONEncoder().encode([farFutureRecord])
        store.put(key: farFutureHistoryKey, payload: farFutureHistoryPayload, schema: SyncDocuments.currentSchema)

        var farFutureInfinite = InfiniteProgress()
        farFutureInfinite.stats["classic/easy"] = InfiniteStats(completed: 9, currentStreak: 0, bestStreak: 9,
                                                                bestSeconds: 20, totalSeconds: 180,
                                                                streakAt: SyncedSave.maxStamp)
        let farFutureInfinitePayload = try XCTUnwrap(farFutureInfinite.encoded())
        store.put(key: SyncDocuments.infiniteKey, payload: farFutureInfinitePayload,
                  schema: SyncDocuments.currentSchema)

        let deferred = await device.sync(now: now)
        XCTAssertEqual(deferred.outcome, .synced)
        XCTAssertEqual(device.state.blocked[farFutureHistoryKey], SyncDocuments.currentSchema)
        XCTAssertEqual(device.state.blocked[SyncDocuments.infiniteKey], SyncDocuments.currentSchema)
        XCTAssertEqual(device.state.futureRetryAt[farFutureHistoryKey],
                       SyncedSave.maxStamp - SyncedSave.maxFutureStampSkew)
        XCTAssertEqual(device.state.futureRetryAt[SyncDocuments.infiniteKey],
                       SyncedSave.maxStamp - SyncedSave.maxFutureStampSkew)
        XCTAssertFalse(device.data.history.contains { $0.endedAt == SyncedSave.maxStamp })
        XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.currentStreak, 4)

        // Normal subsequent play at the 1,000-record history cap and streak updates are unaffected.
        device.data.history = (0..<HistoryLog.maxRecords).map { record(level: 1 + ($0 % 50), endedAt: now + 1 + $0) }
        device.data.infinite.recordCompleted(mode: .classic, difficulty: easy, index: 1,
                                             seconds: 40, assisted: false, now: now + 10)
        let normalPlay = await device.sync(now: now + 10)
        XCTAssertEqual(normalPlay.outcome, .synced)
        XCTAssertEqual(device.data.history.count, HistoryLog.maxRecords)
        XCTAssertFalse(device.data.history.contains { $0.endedAt == SyncedSave.maxStamp })
        XCTAssertEqual(device.data.infinite.stats["classic/easy"]?.currentStreak, 5)
        XCTAssertEqual(store.document(farFutureHistoryKey)?.payload, farFutureHistoryPayload)
        XCTAssertEqual(store.document(SyncDocuments.infiniteKey)?.payload, farFutureInfinitePayload)

        // Temporary future skew on history recovers once the receiver's clock catches up without a server write.
        let skewBase = now + 2_000
        let skewedEndedAt = skewBase + SyncedSave.maxFutureStampSkew + 120
        let skewedRecord = record(level: 7, endedAt: skewedEndedAt, seconds: 15)
        let skewedMonthKey = SyncDocuments.historyKey(endedAt: skewedEndedAt)
        store.put(key: skewedMonthKey, payload: try JSONEncoder().encode([skewedRecord]),
                  schema: SyncDocuments.currentSchema)

        let beforeDue = await device.sync(now: skewBase)
        XCTAssertEqual(beforeDue.outcome, .synced)
        XCTAssertEqual(device.state.blocked[skewedMonthKey], SyncDocuments.currentSchema)
        XCTAssertEqual(device.state.futureRetryAt[skewedMonthKey], skewedEndedAt - SyncedSave.maxFutureStampSkew)
        XCTAssertFalse(device.data.history.contains { $0.syncID == skewedRecord.syncID })

        let due = await device.sync(now: skewedEndedAt - SyncedSave.maxFutureStampSkew)
        XCTAssertTrue(due.fullFetch)
        XCTAssertNil(device.state.blocked[skewedMonthKey])
        XCTAssertNil(device.state.futureRetryAt[skewedMonthKey])
        XCTAssertTrue(device.data.history.contains { $0.syncID == skewedRecord.syncID })
    }

    func testInfiniteUploadPreservesIndependentValidStatsWhenStreakStampIsOutOfRangeOrFuture() async throws {
        let store = InMemorySyncStore()
        let now = 1_705_000_000
        var sender = Device(store)
        sender.data.infinite.stats["classic/easy"] = InfiniteStats(completed: 2, currentStreak: 2, bestStreak: 2,
                                                                   bestSeconds: 60, totalSeconds: 130,
                                                                   streakAt: now - 100)
        await sender.sync(now: now)

        // Local bucket has valid completions/best time/total time, while streakAt jumped far into the future.
        sender.data.infinite.stats["classic/easy"] = InfiniteStats(completed: 4, currentStreak: 3, bestStreak: 3,
                                                                   bestSeconds: 45, totalSeconds: 220,
                                                                   streakAt: now + SyncedSave.maxFutureStampSkew + 500)
        let upload = await sender.sync(now: now)
        XCTAssertEqual(upload.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(upload.uploaded, [SyncDocuments.infiniteKey])

        var receiver = Device(store)
        let pull = await receiver.sync(now: now)
        XCTAssertEqual(pull.outcome, .synced)
        XCTAssertEqual(receiver.data.infinite.stats["classic/easy"],
                       InfiniteStats(completed: 4, currentStreak: 2, bestStreak: 3, bestSeconds: 45,
                                     totalSeconds: 220, streakAt: now - 100))
    }

    func testBackupRestorePreservesDisplacedUnconfirmedHistoryJournal() async throws {
        let store = InMemorySyncStore()
        let key = "history-202311"
        var device = Device(store)
        var other = Device(store)
        let oldest = record(level: 1, endedAt: november - 1)
        device.data.history = [oldest]
        other.data.history = (0..<HistoryLog.maxRecords).map { record(level: 2, endedAt: december + $0) }
        await other.sync()

        // Verify the journal is written before rewriting history.json at the apply checkpoint.
        store.failNext(.save, with: .offline(retryAfter: nil))
        let files = LocalFiles(data: device.data, state: device.state, historyJournal: device.historyJournal)
        let failedUpload = await device.engine.run(local: device.data, state: device.state,
                                                   historyJournal: device.historyJournal, now: 1_705_000_000) {
            try await files.apply($0)
        }
        XCTAssertEqual(failedUpload.outcome, .pending(.offline))
        let writeLog = await files.writeLog
        XCTAssertEqual(writeLog, ["journal", "history"])
        device.data = await files.data
        device.state = await files.finish(failedUpload)
        device.historyJournal = await files.historyJournal
        XCTAssertEqual(device.data.history.count, HistoryLog.maxRecords)
        XCTAssertFalse(device.data.history.contains { $0.syncID == oldest.syncID })
        XCTAssertTrue(device.state.historyBacklog.isEmpty)
        XCTAssertEqual(device.historyJournal.records.map(\.syncID), [oldest.syncID])

        // Simulate restoring a device backup during the upload failure: sync/state.json is excluded from backup,
        // while history.json and sync-history-backlog.json (the backup-eligible journal) are restored.
        let journalBytes = try XCTUnwrap(device.historyJournal.encoded())
        device.state = SyncState()
        device.historyJournal = try XCTUnwrap(SyncHistoryJournal.decode(journalBytes))
        device.relaunch(store)

        // A second upload failure after restore still keeps the journal until server confirmation.
        store.failNext(.save, with: .offline(retryAfter: nil))
        let stillOffline = await device.sync()
        XCTAssertEqual(stillOffline.outcome, .pending(.offline))
        XCTAssertEqual(device.historyJournal.records.map(\.syncID), [oldest.syncID])
        XCTAssertNil(store.document(key))

        // Once the server confirms the displaced month upload, the journal is cleared.
        let confirmed = await device.sync()
        XCTAssertEqual(confirmed.outcome, .synced)
        XCTAssertEqual(confirmed.uploaded, [key])
        XCTAssertTrue(device.historyJournal.isEmpty)
        let server = try JSONDecoder().decode([HistoryRecord].self, from: XCTUnwrap(store.document(key)?.payload))
        XCTAssertEqual(server.map(\.syncID), [oldest.syncID])

        // If rewriting history.json fails after persisting the journal, the next pass recovers cleanly.
        let failingOther = record(level: 3, endedAt: november - 2)
        let brokenFiles = LocalFiles(data: SyncSnapshot(history: [failingOther]), state: SyncState(),
                                     failHistoryWrite: true)
        let broken = await SyncEngine(store: store).run(local: SyncSnapshot(history: [failingOther]),
                                                        state: SyncState(), now: 1_705_000_001) {
            try await brokenFiles.apply($0)
        }
        XCTAssertEqual(broken.outcome, .applyFailed)
        let savedJournalAfterFail = await brokenFiles.historyJournal
        XCTAssertEqual(savedJournalAfterFail.records.map(\.syncID), [failingOther.syncID])
        let unchangedServer = try JSONDecoder().decode([HistoryRecord].self, from: XCTUnwrap(store.document(key)?.payload))
        XCTAssertEqual(unchangedServer.map(\.syncID), [oldest.syncID])
    }

    // MARK: - Review-7 regressions

    func testRestartAfterJournalWriteRetainsJournalOnlyHistory() async throws {
        let store = InMemorySyncStore()
        let key = SyncDocuments.historyKey(endedAt: november)
        let row = record(level: 1, endedAt: november)
        var device = Device(store)
        await device.sync()
        device.state.requireFullFetch()
        device.historyJournal = SyncHistoryJournal(records: [row])

        let files = LocalFiles(data: device.data, state: device.state, historyJournal: device.historyJournal,
                               failHistoryWrite: true)
        let interrupted = await device.engine.run(local: device.data, state: device.state,
                                                   historyJournal: device.historyJournal, now: 1_705_000_000) {
            try await files.apply($0)
        }
        XCTAssertEqual(interrupted.outcome, .applyFailed)
        let writes = await files.writeLog
        XCTAssertEqual(writes, ["journal", "history"])
        XCTAssertNil(store.document(key))

        // Restart from only the durable values at the failure boundary, without persisting the pass result.
        device.data = await files.data
        XCTAssertTrue(device.data.history.isEmpty)
        let stagedState = await files.state
        let stagedJournal = await files.historyJournal
        device.state = try XCTUnwrap(stagedState.encoded().flatMap(SyncState.decode))
        device.historyJournal = try XCTUnwrap(stagedJournal.encoded().flatMap(SyncHistoryJournal.decode))
        XCTAssertEqual(device.historyJournal.records.map(\.syncID), [row.syncID])
        device.relaunch(store)

        // Once history.json is durable, the journal copy can be pruned even if upload fails.
        store.failNext(.save, with: .offline(retryAfter: nil))
        let restored = await device.sync()
        XCTAssertEqual(restored.outcome, .pending(.offline))
        XCTAssertEqual(device.data.history.map(\.syncID), [row.syncID])
        XCTAssertTrue(device.historyJournal.isEmpty)
        XCTAssertNil(store.document(key))

        let uploaded = await device.sync()
        XCTAssertEqual(uploaded.uploaded, [key])
        let server = try JSONDecoder().decode([HistoryRecord].self, from: XCTUnwrap(store.document(key)?.payload))
        XCTAssertEqual(server.map(\.syncID), [row.syncID])
    }

    func testIncrementalClockRollbackKeepsConfirmedStreak() async throws {
        let store = InMemorySyncStore()
        let key = SyncDocuments.infiniteKey
        let bucket = "classic/easy"
        let now = 1_705_000_000
        let stats = InfiniteStats(completed: 3, currentStreak: 3, bestStreak: 3, bestSeconds: 50,
                                  totalSeconds: 180, streakAt: now)
        var device = Device(store)
        device.data.infinite.stats[bucket] = stats
        await device.sync(now: now)
        await assertQuiet(&device, store, now: now)
        let original = try XCTUnwrap(store.document(key))
        let saves = store.callCount(.save)

        let rollback = await device.sync(now: now - SyncedSave.maxFutureStampSkew - 1)
        XCTAssertFalse(rollback.fullFetch)
        XCTAssertEqual(rollback.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(rollback.uploaded, [])
        XCTAssertEqual(store.callCount(.save), saves)
        XCTAssertEqual(store.document(key), original)
        XCTAssertEqual(device.data.infinite.stats[bucket], stats)

        var reader = Device(store)
        await reader.sync(now: now)
        XCTAssertEqual(reader.data.infinite.stats[bucket], stats)
    }

    func testInfiniteUploadDefersBucketWithNoSafeStreak() async throws {
        let store = InMemorySyncStore()
        let now = 1_705_000_000
        let bucket = "classic/easy"
        let stats = InfiniteStats(completed: 3, currentStreak: 3, bestStreak: 3, bestSeconds: 50,
                                  totalSeconds: 180, streakAt: now + SyncedSave.maxFutureStampSkew + 1)
        var device = Device(store)
        device.data.infinite.stats[bucket] = stats
        device.data.infinite.cursors["killer/easy"] = 2
        let result = await device.sync(now: now)
        XCTAssertEqual(result.outcome, .pending(.invalidLocalData))
        XCTAssertEqual(result.uploaded, [SyncDocuments.infiniteKey])
        XCTAssertEqual(device.data.infinite.stats[bucket], stats)

        let document = try XCTUnwrap(store.document(SyncDocuments.infiniteKey))
        let server = try XCTUnwrap(InfiniteProgress.decode(document.payload))
        XCTAssertNil(server.stats[bucket])
        XCTAssertEqual(server.cursors, ["killer/easy": 2])
    }

    func testIncrementalInfiniteUploadPreservesServerEntriesAfterPartialDiskRead() async throws {
        let store = InMemorySyncStore()
        let key = SyncDocuments.infiniteKey
        var device = Device(store)
        device.data.infinite.cursors = ["classic/easy": 5, "killer/easy": 9]
        let serverOnly = InfiniteStats(completed: 8, currentStreak: 6, bestStreak: 6, bestSeconds: 35,
                                       totalSeconds: 440, streakAt: 1_000)
        device.data.infinite.stats["killer/easy"] = serverOnly
        await device.sync()
        await assertQuiet(&device, store)

        let partiallyReadableDiskFile = """
            {"schemaVersion":1,"cursors":{"classic/easy":"damaged","killer/easy":9},
             "stats":{"classic/easy":{"completed":2,"currentStreak":2,"bestStreak":2,
                                      "bestSeconds":45,"totalSeconds":110,"streakAt":1001}}}
            """
        let partial = try XCTUnwrap(InfiniteProgress.decode(Data(partiallyReadableDiskFile.utf8)))
        device.data.infinite = partial
        XCTAssertTrue(partial.cursors.isEmpty)
        let localStats = try XCTUnwrap(partial.stats["classic/easy"])
        let update = await device.sync()
        XCTAssertFalse(update.fullFetch)
        XCTAssertFalse(update.changedLocally)
        XCTAssertEqual(update.outcome, .synced)
        XCTAssertEqual(update.uploaded, [key])
        XCTAssertTrue(device.data.infinite.cursors.isEmpty)

        let document = try XCTUnwrap(store.document(key))
        let server = try XCTUnwrap(InfiniteProgress.decode(document.payload))
        XCTAssertEqual(server.cursors, ["classic/easy": 5, "killer/easy": 9])
        XCTAssertEqual(server.stats, ["classic/easy": localStats, "killer/easy": serverOnly])
        let caughtUp = await device.sync()
        XCTAssertEqual(caughtUp.uploaded, [])
        XCTAssertEqual(device.data.infinite, server)
        await assertQuiet(&device, store)

        // Earlier bookkeeping can contain the tag without the cached payload. Ask the server for the
        // current document via a conflict rather than using that tag to replace the full server copy.
        let stateBytes = try XCTUnwrap(device.state.encoded())
        var oldState = try XCTUnwrap(JSONSerialization.jsonObject(with: stateBytes) as? [String: Any])
        oldState["serverInfinite"] = nil
        device.state = try XCTUnwrap(SyncState.decode(JSONSerialization.data(withJSONObject: oldState)))
        device.data.infinite = partial
        let saves = store.callCount(.save)
        let recovered = await device.sync()
        XCTAssertFalse(recovered.fullFetch)
        XCTAssertEqual(recovered.outcome, .synced)
        XCTAssertEqual(recovered.uploaded, [])
        XCTAssertEqual(store.callCount(.save), saves + 1)
        XCTAssertEqual(device.data.infinite, server)
        XCTAssertEqual(store.document(key), document)
    }
}
