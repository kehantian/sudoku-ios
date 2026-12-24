import XCTest
import SudokuCore

/// Y2 redesign, slice Y2c: `SyncEngine.run` (plan §3.1, §3.6) against the in-memory store, with simulated devices
/// (`SyncTestDevice`). T6 (S7): one case per row of B4 (offline at fetch, offline at the k-th save, unavailable, quota,
/// account switched before fetch and before save, zone missing after a sync and before any sync, toggle off before and
/// during a pass); conflict; a throwing exchange; skipped documents and the outcome they give.
/// No exact call counts (N6): `callCount` is only used to show a call did not happen.
final class SyncEngineTests: XCTestCase {

    private let main: String = SaveSlot.main

    // MARK: - Helpers

    private func levels(_ store: InMemorySyncStore) -> [Int] {
        return SyncFixtures.completedLevels(SyncServerValues(store).progress)
    }

    private func levels(_ device: SyncTestDevice) -> [Int] {
        return SyncFixtures.completedLevels(device.files.progress)
    }

    private func encoded(_ content: SyncContent) throws -> Data {
        return try XCTUnwrap(SyncDocuments.encode(content))
    }

    /// One more pass changes nothing: synced, no upload, no local change (§12 quiescence).
    private func assertQuiet(_ device: SyncTestDevice, file: StaticString = #filePath, line: UInt = #line) async {
        let result: SyncPassResult = await device.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced, device.name, file: file, line: line)
        XCTAssertEqual(result.uploaded, [], device.name, file: file, line: line)
        XCTAssertEqual(device.lastPlan?.changesLocalData, false, device.name, file: file, line: line)
        XCTAssertTrue(device.stateCodingHeld, file: file, line: line)
    }

    /// Every device holds what the server holds.
    private func assertConverged(_ server: InMemorySyncStore, _ devices: [SyncTestDevice],
                                 file: StaticString = #filePath, line: UInt = #line) {
        let values = SyncServerValues(server)
        XCTAssertEqual(values.unreadable, [], file: file, line: line)
        for device in devices {
            XCTAssertEqual(device.files.projection, values.projection, device.name, file: file, line: line)
        }
    }

    /// A device with a level, an infinite puzzle completed, its history rows and a game in the main slot: four
    /// documents, uploaded in key order `history`, `infinite`, `progress`, `save-main`.
    private func richDevice(_ name: String, on server: InMemorySyncStore) -> SyncTestDevice {
        let device = SyncTestDevice(name, on: server)
        let level = SyncFixtures.game(SyncFixtures.levelRequest(1), seed: 1, startedAt: 1_700_000_000)
        let infinite = SyncFixtures.game(SyncFixtures.infiniteRequest(1), seed: 2, startedAt: 1_700_000_100)
        device.files.progress = SyncFixtures.levels([1])
        device.files.infinite.recordCompleted(mode: .classic, difficulty: SyncFixtures.easy, index: 1, seconds: 300,
                                              assisted: false, now: 1_700_000_400)
        device.files.history.append(SyncFixtures.row(level, endedAt: 1_700_000_300))
        device.files.history.append(SyncFixtures.row(infinite, endedAt: 1_700_000_400, streak: 1))
        device.files.saves[main] = SyncFixtures.game(SyncFixtures.levelRequest(2), seed: 3,
                                                     startedAt: 1_700_000_500, updatedAt: 1_700_000_600)
        return device
    }

    private let allKeys: [String] = ["history", "infinite", "progress", "save-main"]

    // MARK: - First sync, convergence

    func testFirstPassCreatesTheZoneAndUploadsWithoutTags() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        XCTAssertFalse(server.zoneExists)

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertEqual(result.uploaded, allKeys)
        XCTAssertEqual(result.conflicted, [])
        XCTAssertEqual(result.skipped, [:])
        XCTAssertNil(result.retryAfter)
        XCTAssertTrue(server.zoneExists)
        XCTAssertEqual(server.keys, allKeys)
        XCTAssertEqual(a.state, SyncState(userHash: "user-1", hasSynced: true, halt: nil))
        XCTAssertEqual(result.state, a.state)
        assertConverged(server, [a])
        await assertQuiet(a)
    }

    func testTwoAndThreeDevicesConverge() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([3, 4])
        let c = SyncTestDevice("c", on: server)
        c.files.saves[main] = SyncFixtures.game(SyncFixtures.levelRequest(5), seed: 9, startedAt: 1_700_001_000,
                                                updatedAt: 1_700_001_000)

        await a.sync()
        await b.sync()
        await c.sync()
        await a.sync()
        await b.sync()
        XCTAssertEqual(levels(server), [1, 3, 4])
        for device in [a, b, c] {
            XCTAssertEqual(levels(device), [1, 3, 4], device.name)
            // c's game is the newest save of the main slot; a's game went to `sync-replaced/`.
            XCTAssertEqual(device.files.saves[main]?.request, SyncFixtures.levelRequest(5), device.name)
        }
        XCTAssertEqual(a.replaced[main]?.request, SyncFixtures.levelRequest(2))
        assertConverged(server, [a, b, c])
        for device in [a, b, c] {
            await assertQuiet(device)
        }
    }

    // MARK: - T6: offline

    func testOfflineAtFetchChangesNothingAndTheNextPassSyncs() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let before: SyncTestFiles = a.files
        server.failNext(.fetchAll, with: .offline(retryAfter: 120))

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.offline)
        XCTAssertEqual(result.retryAfter, 120)
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(a.exchangeCount, 0, "nothing exchanged")
        XCTAssertEqual(a.files, before)
        XCTAssertEqual(a.state, SyncState(), "nothing learned about the account or the zone")
        XCTAssertEqual(server.keys, [])

        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        assertConverged(server, [a])
    }

    func testRetryAfterIsPassedOnWithinItsBound() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        let cases: [(Int?, Int?)] = [(1_000_000, SyncEngine.maxRetryAfter), (0, nil), (-5, nil), (nil, nil), (1, 1)]
        for (asked, expected) in cases {
            server.failNext(.fetchAll, with: .offline(retryAfter: asked))
            let result = await a.sync()
            XCTAssertEqual(result.outcome, SyncOutcome.offline)
            XCTAssertEqual(result.retryAfter, expected, "\(String(describing: asked))")
        }
        // A failure other than `offline` names no delay.
        server.failNext(.fetchAll, with: .failed)
        let failed = await a.sync()
        XCTAssertEqual(failed.outcome, SyncOutcome.offline)
        XCTAssertNil(failed.retryAfter)
    }

    func testOfflineAtTheKthSaveKeepsTheRestPendingAndTheNextPassConverges() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        a.store.setHooks(beforeSave: { index, _ in
            if index == 3 { throw SyncStoreError.offline(retryAfter: 30) }
        })

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.offline))
        XCTAssertEqual(result.uploaded, ["history", "infinite"])
        XCTAssertEqual(result.retryAfter, 30)
        XCTAssertEqual(server.keys, ["history", "infinite"])
        XCTAssertTrue(a.state.hasSynced)

        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertEqual(next.uploaded, ["progress", "save-main"])
        assertConverged(server, [a])
        await assertQuiet(a)
    }

    func testALostSaveResponseIsHarmless() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        // The first write reaches the server, the answer does not.
        a.store.setHooks(afterSave: { index, _ in
            if index == 1 { throw SyncStoreError.offline(retryAfter: nil) }
        })

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.offline))
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(server.keys, ["history"])

        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertFalse(next.uploaded.contains("history"), "the server copy already equals the local one")
        assertConverged(server, [a])
        await assertQuiet(a)
    }

    // MARK: - T6: account states

    func testUnavailableAccountRunsNoPass() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let before: SyncTestFiles = a.files
        server.setAccount(.unavailable)

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.unavailable)
        XCTAssertEqual(result.state, SyncState())
        XCTAssertEqual(a.server.callCount(.fetchAll), 0)
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(a.exchangeCount, 0)
        XCTAssertEqual(a.files, before)
        XCTAssertFalse(server.zoneExists)

        server.setAccount(.available(userHash: "user-1"))
        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
    }

    func testAccountSwitchedBeforeFetchHaltsUntilReenabled() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        await a.sync()
        XCTAssertEqual(a.state.userHash, "user-1")

        server.setAccount(.available(userHash: "user-2"))
        a.files.progress = SyncFixtures.levels([1, 2])
        let fetches: Int = a.server.callCount(.fetchAll)
        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.halted(.accountChanged))
        XCTAssertEqual(a.state.halt, SyncHalt.accountChanged)
        XCTAssertEqual(a.server.callCount(.fetchAll), fetches, "no fetch for another account")
        XCTAssertEqual(levels(server), [1])
        XCTAssertEqual(levels(a), [1, 2], "local data untouched")

        // The halt persists: no store call at all.
        let availability: Int = a.server.callCount(.availability)
        let again = await a.sync()
        XCTAssertEqual(again.outcome, SyncOutcome.halted(.accountChanged))
        XCTAssertEqual(a.server.callCount(.availability), availability)

        // The user turns sync on again: new state, new store and engine; this device's data merges into the account.
        a.reenable()
        let enabled = await a.sync()
        XCTAssertEqual(enabled.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.state.userHash, "user-2")
        XCTAssertNil(a.state.halt)
        XCTAssertEqual(levels(server), [1, 2])
        XCTAssertTrue(a.stateCodingHeld)
    }

    func testAccountSwitchedBeforeSaveHaltsAndWritesNothing() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let instance: InMemorySyncStore = a.server
        // Switch after the pre-exchange account check so the store must reject the upload itself.
        a.store.setHooks(beforeSave: { _, _ in
            instance.setAccount(.available(userHash: "user-2"))
        })

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.halted(.accountChanged))
        XCTAssertFalse(instance.savedKeys.isEmpty, "the pass must reach the store's save guard")
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(a.state.halt, SyncHalt.accountChanged)
        XCTAssertEqual(server.keys, [], "nothing reached the other account")
    }

    // MARK: - T6: zone

    func testZoneMissingAfterASyncHaltsWithoutReupload() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        await a.sync()
        XCTAssertTrue(a.state.hasSynced)

        server.deleteZone()
        a.files.progress = SyncFixtures.levels([1, 2])
        let exchanges: Int = a.exchangeCount
        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.halted(.zoneDeleted))
        XCTAssertEqual(a.state.halt, SyncHalt.zoneDeleted)
        XCTAssertFalse(server.zoneExists, "no automatic re-creation")
        XCTAssertEqual(server.keys, [], "no automatic re-upload")
        XCTAssertEqual(a.exchangeCount, exchanges)
        XCTAssertEqual(levels(a), [1, 2], "local data untouched")

        let fetches: Int = a.server.callCount(.fetchAll)
        let again = await a.sync()
        XCTAssertEqual(again.outcome, SyncOutcome.halted(.zoneDeleted))
        XCTAssertEqual(a.server.callCount(.fetchAll), fetches)

        a.reenable()
        let enabled = await a.sync()
        XCTAssertEqual(enabled.outcome, SyncOutcome.synced)
        XCTAssertTrue(server.zoneExists)
        XCTAssertEqual(levels(server), [1, 2])
    }

    func testZoneDeletedBetweenFetchAndSaveHalts() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        await a.sync()
        a.files.progress = SyncFixtures.levels([1, 2])
        let instance: InMemorySyncStore = a.server
        a.store.setHooks(afterFetch: {
            instance.deleteZone()
        })

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.halted(.zoneDeleted))
        XCTAssertEqual(result.uploaded, [])
        XCTAssertFalse(server.zoneExists)
        XCTAssertEqual(server.keys, [])
    }

    func testZoneMissingBeforeAnySyncIsCreated() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        // No zone yet (no device ever synced, or the user deleted the app's iCloud data before this device synced).
        XCTAssertFalse(server.zoneExists)

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertTrue(server.zoneExists)
        XCTAssertTrue(a.state.hasSynced)
        XCTAssertEqual(levels(server), [1])
    }

    func testHaltedStateMakesNoStoreCall() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        a.state = SyncState(userHash: "user-1", hasSynced: true, halt: .zoneDeleted)

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.halted(.zoneDeleted))
        XCTAssertEqual(a.server.callCount(.availability), 0)
        XCTAssertEqual(a.server.callCount(.fetchAll), 0)
        XCTAssertEqual(a.exchangeCount, 0)
    }

    // MARK: - T6: quota

    func testQuotaKeepsUploadsPendingForThisLaunchWhileDownloadsContinue() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        server.setQuotaFull(true)

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.quotaExceeded))
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(levels(a), [1, 2], "the download was applied")
        XCTAssertEqual(levels(server), [2])

        // Space is free again, but this engine instance does not try uploads again (B4: once per launch) …
        server.setQuotaFull(false)
        let saves: Int = a.server.callCount(.save)
        let again = await a.sync()
        XCTAssertEqual(again.outcome, SyncOutcome.pending(.quotaExceeded))
        XCTAssertEqual(a.server.callCount(.save), saves, "no upload tried")
        XCTAssertEqual(levels(server), [2])

        // The next launch does.
        a.relaunch()
        let relaunched = await a.sync()
        XCTAssertEqual(relaunched.outcome, SyncOutcome.synced)
        XCTAssertEqual(levels(server), [1, 2])
        await b.sync()
        assertConverged(server, [a, b])
    }

    // MARK: - T6: toggle off

    func testToggleOffBeforeAPassMakesNoStoreCall() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let before: SyncTestFiles = a.files

        let result: SyncPassResult = await Task { () async -> SyncPassResult in
            cancelCurrentSyncTask()
            return await a.sync()
        }.value
        XCTAssertEqual(result.outcome, SyncOutcome.disabled)
        XCTAssertEqual(result.state, SyncState())
        XCTAssertEqual(a.server.callCount(.availability), 0)
        XCTAssertEqual(a.server.callCount(.fetchAll), 0)
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(a.exchangeCount, 0)
        XCTAssertEqual(a.files, before)
    }

    func testToggleOffDuringTheFetchAppliesAndUploadsNothing() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        a.store.setHooks(afterFetch: {
            cancelCurrentSyncTask()
        })

        let result: SyncPassResult = await Task { () async -> SyncPassResult in
            return await a.sync()
        }.value
        XCTAssertEqual(result.outcome, SyncOutcome.disabled)
        XCTAssertEqual(a.exchangeCount, 0, "nothing applied after the toggle went off")
        XCTAssertEqual(levels(a), [1])
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(levels(server), [2])

        // On again: the next pass starts from scratch.
        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertEqual(levels(server), [1, 2])
    }

    func testToggleOffSeenByTheExchangeStepUploadsNothing() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let before: SyncTestFiles = a.files
        a.cancelNextExchange = true

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.disabled)
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(a.files, before)
        XCTAssertEqual(server.keys, [])
    }

    func testToggleOffBetweenUploadsStopsTheRest() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        // The toggle goes off while the first upload is in flight; that one may finish (N4), no other starts.
        a.store.setHooks(afterSave: { index, _ in
            if index == 1 { cancelCurrentSyncTask() }
        })

        let result: SyncPassResult = await Task { () async -> SyncPassResult in
            return await a.sync()
        }.value
        XCTAssertEqual(result.outcome, SyncOutcome.disabled)
        XCTAssertEqual(result.uploaded, ["history"])
        XCTAssertEqual(server.keys, ["history"])
    }

    // MARK: - Conflict

    func testAnotherDeviceWritingBetweenFetchAndSaveLeavesTheKeyPendingAndTheNextPassConverges() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        a.files.history.append(SyncFixtures.row(SyncFixtures.game(SyncFixtures.levelRequest(1)), endedAt: 1_700_000_900))
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        // b's whole pass runs after a's fetch and before a's uploads.
        a.store.setHooks(afterFetch: {
            _ = await b.sync()
        })

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.conflict))
        XCTAssertEqual(result.conflicted, ["progress"])
        XCTAssertEqual(result.uploaded, ["history"], "the other document was not touched by b")
        XCTAssertEqual(levels(server), [2], "b's write is not overwritten")
        XCTAssertEqual(levels(a), [1])

        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertEqual(levels(server), [1, 2])
        await b.sync()
        assertConverged(server, [a, b])
        await assertQuiet(a)
        await assertQuiet(b)
    }

    func testAConflictIsResolvedByOneImmediateRerun() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        a.store.setHooks(afterFetch: {
            _ = await b.sync()
        })

        let result = await a.syncResolvingConflict()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.checkpointCount, 1, "the retry reuses the first pass's durable binding")
        XCTAssertEqual(result.uploaded, ["progress"])
        XCTAssertEqual(levels(server), [1, 2])
        XCTAssertEqual(levels(a), [1, 2])
    }

    func testAConflictInTheRerunWaitsForTheNextTrigger() async throws {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        // Other devices write before each of a's two progress uploads (each a join of what they had read).
        let first: Data = try encoded(.progress(SyncFixtures.levels([2])))
        let second: Data = try encoded(.progress(SyncFixtures.levels([2, 3])))
        server.writeBeforeNextSave(SyncDocument(key: "progress", payload: first, schema: SyncDocuments.currentSchema))
        server.writeBeforeNextSave(SyncDocument(key: "progress", payload: second, schema: SyncDocuments.currentSchema))

        let result = await a.syncResolvingConflict()
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.conflict), "one re-run only")
        XCTAssertEqual(result.conflicted, ["progress"])
        XCTAssertEqual(levels(server), [2, 3])
        XCTAssertEqual(levels(a), [1, 2], "the re-run applied what it read")

        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertEqual(levels(server), [1, 2, 3])
        await assertQuiet(a)
    }

    func testRunResolvingConflictRunsOnceWithoutAConflict() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        server.failNext(.fetchAll, with: .offline(retryAfter: nil))

        let result = await a.syncResolvingConflict()
        XCTAssertEqual(result.outcome, SyncOutcome.offline, "no second pass after another outcome")
        XCTAssertEqual(a.exchangeCount, 0)
    }

    func testAnUploadWithoutTheTagReadInThisPassIsNotSent() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        a.files.history.append(SyncFixtures.row(SyncFixtures.game(SyncFixtures.levelRequest(1)), endedAt: 1_700_000_900))
        // An exchange that plans against other documents than the fetched ones (here: none): its `progress` upload
        // carries no tag although the server has a copy.
        a.planNextExchangeAgainst = []

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.conflict))
        XCTAssertEqual(result.conflicted, ["progress"])
        XCTAssertEqual(result.uploaded, ["history"], "an insert for a key the server does not have is fine")
        XCTAssertEqual(levels(server), [2])

        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertEqual(levels(server), [1, 2])
    }

    // MARK: - Exchange failure

    func testAThrowingExchangeUploadsNothingAndTheNextPassSucceeds() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let before: SyncTestFiles = a.files
        a.failNextExchange = true

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.applyFailed)
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(a.files, before)
        XCTAssertEqual(server.keys, [])

        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        assertConverged(server, [a])
    }

    // MARK: - Skipped documents

    func testSkippedDocumentsAreReportedAndKeepThePassFromBeingSynced() async {
        let server = InMemorySyncStore()
        let garbage = Data("garbage".utf8)
        server.put(key: "history", payload: garbage, schema: SyncDocuments.currentSchema)
        let a = richDevice("a", on: server)

        let result = await a.sync()
        XCTAssertEqual(result.skipped, ["history": .unreadableServer, "save-main": .prerequisiteSkipped])
        XCTAssertEqual(result.skipped, a.lastPlan?.skipped)
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.skippedDocuments))
        XCTAssertEqual(result.uploaded, ["infinite", "progress"], "the other documents still sync")
        XCTAssertEqual(server.document("history")?.payload, garbage, "never overwritten")
        XCTAssertNil(server.document("save-main"))
    }

    func testAnUnreadableLocalDocumentIsReported() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        a.files.unreadable = ["infinite"]

        let result = await a.sync()
        XCTAssertEqual(result.skipped, ["infinite": .unreadableLocal])
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.skippedDocuments))
        XCTAssertEqual(result.uploaded, ["history", "progress", "save-main"])
    }

    func testInvalidLocalDataGivesPendingInvalidLocalData() async {
        let server = InMemorySyncStore()
        let a = richDevice("a", on: server)
        let key: String = LevelProgress.key(mode: .classic, preset: .easy, level: 7)
        a.files.progress.records[key] = LevelRecord(completed: true, bestSeconds: Int(Int32.max) + 1, hints: 0)

        let result = await a.sync()
        // The main slot depends on `progress` (§3.4 prerequisite rule).
        XCTAssertEqual(result.skipped, ["progress": .invalidLocal, "save-main": .prerequisiteSkipped])
        XCTAssertEqual(result.outcome, SyncOutcome.pending(.invalidLocalData))
        XCTAssertEqual(result.uploaded, ["history", "infinite"])
        XCTAssertNil(server.document("progress"))

        // `invalidLocal` outranks the other skip reasons …
        server.put(key: "infinite", payload: Data("garbage".utf8), schema: SyncDocuments.currentSchema)
        let skipped = await a.sync()
        XCTAssertEqual(skipped.skipped["infinite"], SyncSkip.unreadableServer)
        XCTAssertEqual(skipped.outcome, SyncOutcome.pending(.invalidLocalData))

        // … but an upload failure or a conflict outranks it.
        a.files.history.append(SyncFixtures.row(SyncFixtures.game(SyncFixtures.levelRequest(4)), endedAt: 1_700_009_000))
        a.store.setHooks(beforeSave: { _, _ in
            throw SyncStoreError.offline(retryAfter: nil)
        })
        let offline = await a.sync()
        XCTAssertEqual(offline.outcome, SyncOutcome.pending(.offline))

        a.planNextExchangeAgainst = []
        let conflict = await a.sync()
        XCTAssertEqual(conflict.outcome, SyncOutcome.pending(.conflict))
    }

    // MARK: - Pinned slot through the engine

    func testThePinnedSlotIsNotReplacedThroughAPass() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        let newer = SyncFixtures.game(SyncFixtures.levelRequest(3), seed: 7, startedAt: 1_700_002_000,
                                      updatedAt: 1_700_009_000)
        b.files.saves[main] = newer
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        let onScreen = SyncFixtures.game(SyncFixtures.levelRequest(2), seed: 8, startedAt: 1_700_001_000,
                                         updatedAt: 1_700_001_000)
        a.files.saves[main] = onScreen
        a.pinned = [main]

        let pinned = await a.sync()
        XCTAssertEqual(pinned.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.files.saves[main], onScreen, "the game on screen never changes")
        XCTAssertNil(a.replaced[main])

        a.pinned = []
        await a.sync()
        XCTAssertEqual(a.files.saves[main]?.request, newer.request)
        XCTAssertEqual(a.replaced[main], onScreen)
        assertConverged(server, [a, b])
    }

    // MARK: - M-01 / DATA-01, DATA-12: account binding is durable before anything is applied

    /// Another account's server holding only level `levels`, as another device of that account left it.
    private func otherAccount(_ userHash: String, levels numbers: [Int]) async -> InMemorySyncStore {
        let server = InMemorySyncStore()
        server.setAccount(.available(userHash: userHash))
        if !numbers.isEmpty {
            let other = SyncTestDevice("other", on: server)
            other.files.progress = SyncFixtures.levels(numbers)
            await other.sync()
        }
        return server
    }

    func testFirstSyncMakesTheBindingDurableBeforeApplyingAnything() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        a.onNextCheckpoint = { () -> Void in
            // Inside the checkpoint: the binding is on disk, nothing of the account is applied yet.
            XCTAssertEqual(a.state, SyncState(userHash: "user-1", hasSynced: true, halt: nil))
            XCTAssertEqual(a.exchangeCount, 0)
            XCTAssertEqual(SyncFixtures.completedLevels(a.files.progress), [1])
            XCTAssertEqual(a.server.callCount(.save), 0)
        }

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.checkpointCount, 1)
        XCTAssertEqual(a.checkpointed, [SyncState(userHash: "user-1", hasSynced: true, halt: nil)])
        XCTAssertEqual(levels(a), [1, 2])
        XCTAssertEqual(levels(server), [1, 2])

        // Bound already: later passes through either entry point need no checkpoint.
        await assertQuiet(a)
        _ = await a.syncResolvingConflict()
        XCTAssertEqual(a.checkpointCount, 1)
    }

    func testAFailedCheckpointAppliesAndUploadsNothingAndAnotherAccountInheritsNothing() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        let before: SyncTestFiles = a.files
        a.stateWritesFail = true

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.checkpointFailed)
        XCTAssertEqual(result.uploaded, [])
        XCTAssertEqual(result.state, SyncState(userHash: "user-1", hasSynced: true, halt: nil),
                       "the binding is kept in memory for this session")
        XCTAssertEqual(a.checkpointCount, 1)
        XCTAssertEqual(a.exchangeCount, 0, "nothing downloaded was applied")
        XCTAssertEqual(a.files, before)
        XCTAssertEqual(a.server.callCount(.save), 0, "nothing uploaded")
        XCTAssertEqual(levels(server), [2])
        XCTAssertEqual(a.state, SyncState(), "nothing reached the disk")

        // The process ends; the next launch is on another account. It finds no binding and none of user-1's data.
        let other: InMemorySyncStore = await otherAccount("user-2", levels: [])
        a.restart(on: other)
        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertEqual(a.state.userHash, "user-2")
        XCTAssertEqual(levels(a), [1])
        XCTAssertEqual(levels(other), [1], "user-1's level 2 did not reach user-2")
        XCTAssertEqual(levels(server), [2])
    }

    func testAPassStoppedRightAfterTheCheckpointHaltsOnAnotherAccountAfterARestart() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        // The pass stops inside the checkpoint (toggle off; for the disk, the same as the process being killed
        // there): the binding was written, nothing after it ran.
        a.onNextCheckpoint = { () -> Void in
            cancelCurrentSyncTask()
        }

        let result: SyncPassResult = await Task { () async -> SyncPassResult in
            return await a.sync()
        }.value
        XCTAssertEqual(result.outcome, SyncOutcome.disabled)
        XCTAssertEqual(a.exchangeCount, 0)
        XCTAssertEqual(levels(a), [1])
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(a.checkpointed, [SyncState(userHash: "user-1", hasSynced: true, halt: nil)])

        // Relaunch on another account: the durable binding halts the pass before any fetch.
        let other: InMemorySyncStore = await otherAccount("user-2", levels: [5])
        a.restart(on: other)
        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.halted(.accountChanged))
        XCTAssertEqual(a.server.callCount(.fetchAll), 0)
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(levels(a), [1], "no data of user-2 either")
        XCTAssertEqual(levels(other), [5], "nothing of this device reached user-2")
    }

    func testAccountSwitchedAfterTheFirstFetchAppliesNothing() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        let instance: InMemorySyncStore = a.server
        a.store.setHooks(afterFetch: {
            instance.setAccount(.available(userHash: "user-2"))
        })

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.halted(.accountChanged))
        XCTAssertEqual(a.exchangeCount, 0, "user-1's documents were not applied")
        XCTAssertEqual(levels(a), [1])
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(levels(server), [2])
        XCTAssertEqual(a.state, SyncState(userHash: "user-1", hasSynced: true, halt: .accountChanged))
    }

    func testAccountSwitchedDuringADownloadOnlyPassAppliesNothing() async {
        let server = InMemorySyncStore()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        await a.sync()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        XCTAssertEqual(levels(server), [1, 2])

        // a has nothing to upload: the next pass would only download level 2.
        let exchanges: Int = a.exchangeCount
        let saves: Int = a.server.callCount(.save)
        let instance: InMemorySyncStore = a.server
        a.store.setHooks(afterFetch: {
            instance.setAccount(.available(userHash: "user-2"))
        })
        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.halted(.accountChanged), "not reported as synced")
        XCTAssertEqual(a.exchangeCount, exchanges)
        XCTAssertEqual(levels(a), [1], "the previous account's download was not applied")
        XCTAssertEqual(a.server.callCount(.save), saves)
        XCTAssertEqual(a.state.halt, SyncHalt.accountChanged)
        XCTAssertEqual(a.checkpointCount, 1, "bound already: only the first pass checkpointed")
    }

    func testSignOutAfterTheFetchAppliesNothing() async {
        let server = InMemorySyncStore()
        let b = SyncTestDevice("b", on: server)
        b.files.progress = SyncFixtures.levels([2])
        await b.sync()
        let a = SyncTestDevice("a", on: server)
        a.files.progress = SyncFixtures.levels([1])
        let instance: InMemorySyncStore = a.server
        a.store.setHooks(afterFetch: {
            instance.setAccount(.unavailable)
        })

        let result = await a.sync()
        XCTAssertEqual(result.outcome, SyncOutcome.unavailable)
        XCTAssertEqual(a.exchangeCount, 0)
        XCTAssertEqual(levels(a), [1])
        XCTAssertEqual(a.server.callCount(.save), 0)
        XCTAssertEqual(a.state, SyncState(userHash: "user-1", hasSynced: true, halt: nil), "bound, not halted")

        server.setAccount(.available(userHash: "user-1"))
        let next = await a.sync()
        XCTAssertEqual(next.outcome, SyncOutcome.synced)
        XCTAssertEqual(levels(a), [1, 2])
        XCTAssertEqual(levels(server), [1, 2])
    }
}
