import XCTest
import SudokuCore

/// Y2 redesign §12, slice Y2c: properties on generated runs (`SplitMix64`, fixed seeds). Two or three simulated devices
/// (`SyncTestDevice`) on one in-memory server play: start, continue and finish level and random games, start, finish
/// and skip infinite puzzles, append a duplicate history row, restore an older copy of a local file; each device's
/// clock is off by up to ± 2 years. Passes run in between and fail at random points (offline at the fetch, offline
/// before or after the k-th save, a throwing exchange, quota, another device's whole pass between fetch and save).
/// Then clean passes round-robin until a whole round is quiet.
///
/// - P1 convergence: every device ends equal to the server (and so to each other).
/// - P2 server monotonicity: across every single pass, `merge(before, after) == after` for `progress`, `infinite`,
///   `history`, and no document disappears.
/// - P3 order independence: the same operations with two different pass orders end in the same values.
/// - P4 no resurrection: a finished game instance is in no slot (device or server) after convergence.
///
/// No call counts (N6). On failure the message names the seed.
final class SyncPropertyTests: XCTestCase {

    /// Asserts the world found nothing wrong; returns false (so a loop can stop at the first failing seed).
    private func check(_ world: SyncWorld, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        XCTAssertTrue(world.violations.isEmpty, world.violations.prefix(8).joined(separator: "\n"),
                      file: file, line: line)
        return world.violations.isEmpty
    }

    func testP1DevicesConvergeOnGeneratedRuns() async {
        for seed in UInt64(1)...UInt64(100) {
            let options = SyncRunOptions(devices: seed % 2 == 0 ? 3 : 2, steps: 30, restores: true, passes: true)
            let world = SyncWorld(seed: seed, options: options)
            await world.run()
            if await world.converge() {
                world.checkConverged()
                world.checkNoEndedGameInASlot(trackFinished: false)
            }
            if !check(world) { return }
        }
    }

    func testP2ServerDocumentsOnlyGrowAcrossEveryPass() async {
        var passes: Int = 0
        for seed in UInt64(1_001)...UInt64(1_050) {
            let options = SyncRunOptions(devices: 3, steps: 40, restores: true, passes: true)
            let world = SyncWorld(seed: seed, options: options)
            await world.run()
            _ = await world.converge()
            passes += world.checkedPasses
            if !check(world) { return }
        }
        XCTAssertGreaterThan(passes, 500, "the property was checked on enough passes")
    }

    func testP3PassOrderDoesNotChangeTheResult() async {
        for seed in UInt64(2_001)...UInt64(2_060) {
            let options = SyncRunOptions(devices: seed % 2 == 0 ? 3 : 2, steps: 24, restores: false, passes: false)
            let ascending = SyncWorld(seed: seed, options: options)
            await ascending.run()
            _ = await ascending.converge()
            let shuffled = SyncWorld(seed: seed, options: options)
            await shuffled.run()
            _ = await shuffled.converge(shuffledWith: seed &* 0x9E37_79B9_7F4A_7C15)
            guard check(ascending), check(shuffled) else { return }
            ascending.checkConverged()
            shuffled.checkConverged()
            guard check(ascending), check(shuffled) else { return }
            XCTAssertEqual(ascending.projections(), shuffled.projections(), "seed \(seed)")
            if ascending.projections() != shuffled.projections() { return }
        }
    }

    /// With restored older files the save slots may legitimately end differently (a live game can lose to one the
    /// order reveals as ended later; the loser is in `sync-replaced/`), so only the joined documents are compared.
    func testP3JoinedDocumentsDoNotDependOnPassOrderWithRestoredFiles() async {
        for seed in UInt64(2_501)...UInt64(2_540) {
            let options = SyncRunOptions(devices: 3, steps: 30, restores: true, passes: false)
            let ascending = SyncWorld(seed: seed, options: options)
            await ascending.run()
            _ = await ascending.converge()
            let shuffled = SyncWorld(seed: seed, options: options)
            await shuffled.run()
            _ = await shuffled.converge(shuffledWith: seed &* 0x9E37_79B9_7F4A_7C15)
            guard check(ascending), check(shuffled) else { return }
            XCTAssertEqual(ascending.projections(joinsOnly: true), shuffled.projections(joinsOnly: true),
                           "seed \(seed)")
            if ascending.projections(joinsOnly: true) != shuffled.projections(joinsOnly: true) { return }
        }
    }

    func testP4AFinishedGameIsInNoSlotAfterConvergence() async {
        var finished: Int = 0
        for seed in UInt64(3_001)...UInt64(3_080) {
            let options = SyncRunOptions(devices: seed % 2 == 0 ? 3 : 2, steps: 40, restores: false, passes: true)
            let world = SyncWorld(seed: seed, options: options)
            await world.run()
            if await world.converge() {
                world.checkConverged()
                world.checkNoEndedGameInASlot(trackFinished: true)
            }
            finished += world.finished.count
            if !check(world) { return }
        }
        XCTAssertGreaterThan(finished, 50, "the property was checked on enough finished games")
    }
}

// MARK: - The simulated world

fileprivate struct SyncRunOptions {
    var devices: Int
    var steps: Int
    /// "Restore an older copy of a local file" is among the operations.
    var restores: Bool
    /// Passes (with failures) and relaunches run between the operations.
    var passes: Bool
}

/// One game instance (§3.4): request, normalized seed, start time.
fileprivate struct SyncGameInstance: Hashable {
    let request: GenerationRequest
    let seedHex: String
    let startedAt: Int?

    init(_ save: SaveGame) {
        self.request = save.request
        self.seedHex = SyncGameInstance.normalized(save.baseSeedHex)
        self.startedAt = save.startedAt
    }

    init(row: HistoryRecord) {
        self.request = row.request
        self.seedHex = SyncGameInstance.normalized(row.baseSeedHex)
        self.startedAt = row.startedAt
    }

    static func normalized(_ hex: String) -> String {
        return UInt64(hex, radix: 16).map { SaveGame.hex($0) } ?? hex
    }
}

/// "Ended" of §3.4, restated here independently of the planner: infinite games by the cursor; level games of a
/// preset by a completed level record and a completed row of that instance; other level and random games by the row.
fileprivate func syncGameEnded(_ save: SaveGame, progress: LevelProgress, infinite: InfiniteProgress,
                               history: [HistoryRecord]) -> Bool {
    switch save.request.source {
    case .infinite:
        return infinite.isStale(save.request)
    case .level(let level):
        if let preset = save.request.difficulty.preset,
           progress.record(mode: save.request.mode, preset: preset, level: level)?.completed != true {
            return false
        }
    case .random:
        break
    }
    let instance = SyncGameInstance(save)
    return history.contains { row in
        row.outcome == HistoryOutcome.completed && SyncGameInstance(row: row) == instance
    }
}

/// Devices, their clocks and one server, driven by one seeded generator. Everything that consumes the generator
/// depends only on the seed and on the devices' own files, so two worlds of one seed run the same operations.
fileprivate final class SyncWorld {
    let seed: UInt64
    let options: SyncRunOptions
    let server: InMemorySyncStore = InMemorySyncStore()
    private(set) var devices: [SyncTestDevice] = []
    private var rng: SplitMix64
    private var time: Int = 1_700_000_000
    private var snapshots: [[SyncTestFiles]] = []
    private(set) var violations: [String] = []
    /// Level and random games finished, infinite puzzles completed or skipped, on any device.
    private(set) var finished: [SyncGameInstance] = []
    /// Passes whose before/after server values were compared (P2).
    private(set) var checkedPasses: Int = 0

    init(seed: UInt64, options: SyncRunOptions) {
        self.seed = seed
        self.options = options
        self.rng = SplitMix64(seed: seed)
        let twoYears: Int = 2 * 365 * 86_400
        for i in 0..<max(1, options.devices) {
            let device = SyncTestDevice("device \(i)", on: server)
            device.clockOffset = rng.below(2 * twoYears + 1) - twoYears
            devices.append(device)
            snapshots.append([])
        }
    }

    private func note(_ text: String) {
        violations.append("seed \(seed): \(text)")
    }

    private func now(_ device: SyncTestDevice) -> Int {
        return time + device.clockOffset
    }

    private func pickDifficulty() -> Difficulty {
        return rng.below(2) == 0 ? SyncFixtures.easy : SyncFixtures.hard
    }

    private func infiniteSlot(_ difficulty: Difficulty) -> String {
        return SaveSlot.key(for: SyncFixtures.infiniteRequest(1, difficulty: difficulty))
    }

    // MARK: Operations

    func run() async {
        for _ in 0..<options.steps {
            await step()
        }
    }

    private func step() async {
        time += 1 + rng.below(600)
        let index: Int = rng.below(devices.count)
        let device: SyncTestDevice = devices[index]
        switch rng.below(options.passes ? 15 : 9) {
        case 0, 1:
            playMain(device)
        case 2:
            finishMain(device)
        case 3, 4:
            playInfinite(device, difficulty: pickDifficulty())
        case 5:
            endInfinite(device, difficulty: pickDifficulty(), skip: false)
        case 6:
            endInfinite(device, difficulty: pickDifficulty(), skip: true)
        case 7:
            duplicateHistory(device)
        case 8:
            if options.restores {
                restore(device, index: index)
            } else {
                playMain(device)
            }
        case 9:
            device.relaunch()
        default:
            await pass(index)
        }
        snapshots[index].append(device.files)
        if snapshots[index].count > 12 {
            snapshots[index].removeFirst()
        }
    }

    /// Continue the level game, or start another one (a level, sometimes a legacy random game); a replaced game with
    /// enough play time leaves an `abandoned` row, as in the app.
    private func playMain(_ device: SyncTestDevice) {
        let now: Int = self.now(device)
        let current: SaveGame? = device.files.saves[SaveSlot.main]
        if var save = current, rng.below(3) != 0 {
            save.elapsedSeconds += 1 + rng.below(300)
            save.updatedAt = SyncFixtures.stamp(now: now, over: save.updatedAt)
            device.files.saves[SaveSlot.main] = save
            return
        }
        if let old = current, let row = HistoryLog.abandoned(from: old, endedAt: now, errorHints: true) {
            device.files.history.append(row)
        }
        let request: GenerationRequest
        if rng.below(5) == 0 {
            request = SyncFixtures.randomRequest(rng.next())
        } else {
            request = SyncFixtures.levelRequest(1 + rng.below(4))
        }
        let seed: UInt64 = rng.next()
        let elapsed: Int = rng.below(120)
        device.files.saves[SaveSlot.main] = SyncFixtures.game(
            request, seed: seed, startedAt: now, updatedAt: SyncFixtures.stamp(now: now, over: current?.updatedAt),
            elapsed: elapsed)
    }

    /// The app's order: history row, then progress, then the slot is emptied.
    private func finishMain(_ device: SyncTestDevice) {
        guard let save = device.files.saves[SaveSlot.main] else { return }
        let now: Int = self.now(device)
        device.files.history.append(SyncFixtures.row(save, .completed, endedAt: now))
        if case .level(let level) = save.request.source, let preset = save.request.difficulty.preset {
            device.files.progress.markCompleted(mode: save.request.mode, preset: preset, level: level,
                                                seconds: save.elapsedSeconds, hints: save.state.hintsUsed)
        }
        device.files.saves[SaveSlot.main] = nil
        finished.append(SyncGameInstance(save))
    }

    /// Continue the stream's puzzle, or open the puzzle at the cursor (a stale save is replaced, as
    /// `retireStaleSlot` would).
    private func playInfinite(_ device: SyncTestDevice, difficulty: Difficulty) {
        let now: Int = self.now(device)
        let slot: String = infiniteSlot(difficulty)
        let current: SaveGame? = device.files.saves[slot]
        if var save = current, !device.files.infinite.isStale(save.request) {
            save.elapsedSeconds += 1 + rng.below(300)
            save.updatedAt = SyncFixtures.stamp(now: now, over: save.updatedAt)
            device.files.saves[slot] = save
            return
        }
        let index: Int = device.files.infinite.cursor(mode: .classic, difficulty: difficulty)
        let seed: UInt64 = rng.next()
        let elapsed: Int = rng.below(120)
        device.files.saves[slot] = SyncFixtures.game(
            SyncFixtures.infiniteRequest(index, difficulty: difficulty), seed: seed, startedAt: now,
            updatedAt: SyncFixtures.stamp(now: now, over: current?.updatedAt), elapsed: elapsed)
    }

    private func endInfinite(_ device: SyncTestDevice, difficulty: Difficulty, skip: Bool) {
        let slot: String = infiniteSlot(difficulty)
        guard let save = device.files.saves[slot], !device.files.infinite.isStale(save.request),
              case .infinite(let index) = save.request.source else { return }
        let now: Int = self.now(device)
        if skip {
            device.files.history.append(HistoryLog.skipped(from: save, endedAt: now, errorHints: true))
            device.files.infinite.recordSkipped(mode: save.request.mode, difficulty: save.request.difficulty,
                                                index: index, now: now)
        } else {
            let result = device.files.infinite.recordCompleted(mode: save.request.mode,
                                                               difficulty: save.request.difficulty, index: index,
                                                               seconds: save.elapsedSeconds, assisted: false, now: now)
            device.files.history.append(SyncFixtures.row(save, .completed, endedAt: now, streak: result.streak))
        }
        device.files.saves[slot] = nil
        finished.append(SyncGameInstance(save))
    }

    private func duplicateHistory(_ device: SyncTestDevice) {
        let records: [HistoryRecord] = device.files.history.records
        guard !records.isEmpty else { return }
        device.files.history.append(records[rng.below(records.count)])
    }

    /// An older copy of one local file comes back (a restored backup, an old file left behind).
    private func restore(_ device: SyncTestDevice, index: Int) {
        let older: [SyncTestFiles] = snapshots[index]
        guard !older.isEmpty else { return }
        let snapshot: SyncTestFiles = older[rng.below(older.count)]
        let slots: [String] = snapshot.saves.keys.sorted()
        let choice: Int = rng.below(3 + slots.count)
        switch choice {
        case 0:
            device.files.progress = snapshot.progress
        case 1:
            device.files.infinite = snapshot.infinite
        case 2:
            device.files.history = snapshot.history
        default:
            let slot: String = slots[choice - 3]
            device.files.saves[slot] = snapshot.saves[slot]
        }
    }

    /// One pass of `devices[index]`, failing at a random point (or not).
    private func pass(_ index: Int) async {
        let device: SyncTestDevice = devices[index]
        var quota = false
        switch rng.below(10) {
        case 0:
            server.failNext(.fetchAll, with: .offline(retryAfter: nil))
        case 1:
            let k: Int = 1 + rng.below(3)
            device.store.setHooks(beforeSave: { call, _ in
                if call == k { throw SyncStoreError.offline(retryAfter: nil) }
            })
        case 2:
            let k: Int = 1 + rng.below(3)
            device.store.setHooks(afterSave: { call, _ in
                if call == k { throw SyncStoreError.offline(retryAfter: nil) }
            })
        case 3:
            device.failNextExchange = true
        case 4, 5:
            if devices.count > 1 {
                let other: SyncTestDevice = devices[(index + 1 + rng.below(devices.count - 1)) % devices.count]
                device.store.setHooks(afterFetch: {
                    _ = await other.sync()
                })
            }
        case 6:
            quota = true
            server.setQuotaFull(true)
        default:
            break
        }
        let before = SyncServerValues(server)
        let result: SyncPassResult = await device.sync()
        if quota {
            server.setQuotaFull(false)
        }
        checkPass(result, device: device, before: before)
    }

    // MARK: Convergence

    /// Clean passes (every device relaunched, so no quota flag is left) until a whole round is quiet: every pass
    /// `.synced`, nothing uploaded, nothing changed locally. Ascending device order, or (with a seed) reversed in the
    /// first round and shuffled in every later one.
    func converge(shuffledWith orderSeed: UInt64? = nil) async -> Bool {
        server.setQuotaFull(false)
        for device in devices {
            device.relaunch()
        }
        var orderRNG = SplitMix64(seed: orderSeed ?? 0)
        for round in 0..<12 {
            var order: [Int] = Array(devices.indices)
            if orderSeed != nil {
                if round == 0 {
                    order.reverse()
                } else {
                    orderRNG.shuffle(&order)
                }
            }
            var quiet = true
            for index in order {
                let device: SyncTestDevice = devices[index]
                let before = SyncServerValues(server)
                let result: SyncPassResult = await device.sync()
                checkPass(result, device: device, before: before)
                if result.outcome != SyncOutcome.synced || !result.uploaded.isEmpty
                    || device.lastPlan?.changesLocalData != false {
                    quiet = false
                }
            }
            if quiet { return true }
        }
        note("no quiet round after 12 rounds")
        return false
    }

    // MARK: Checks

    /// P2 for one pass, plus: no halt, no unreadable server document, the state survives JSON.
    private func checkPass(_ result: SyncPassResult, device: SyncTestDevice, before: SyncServerValues) {
        checkedPasses += 1
        let after = SyncServerValues(server)
        let context: String = "\(device.name), outcome \(result.outcome)"
        switch result.outcome {
        case .halted, .unavailable, .disabled, .checkpointFailed:
            note("\(context): unexpected outcome")
        default:
            break
        }
        if !device.stateCodingHeld {
            note("\(context): the state does not survive JSON")
        }
        if !after.unreadable.isEmpty {
            note("\(context): unreadable server documents \(after.unreadable)")
        }
        let missing: [String] = before.keys.filter { !after.keys.contains($0) }
        if !missing.isEmpty {
            note("\(context): documents disappeared \(missing)")
        }
        if let old = before.progress {
            if let new = after.progress {
                if SyncMerge.levelProgress(old, new) != new { note("\(context): progress lost something") }
            } else {
                note("\(context): progress vanished")
            }
        }
        if let old = before.infinite {
            if let new = after.infinite {
                if SyncMerge.infinite(old, new) != new { note("\(context): infinite lost something") }
            } else {
                note("\(context): infinite vanished")
            }
        }
        if let old = before.history {
            if let new = after.history {
                if SyncDocuments.canonicalHistory(SyncMerge.history(old, new)) != new {
                    note("\(context): history lost something")
                }
            } else {
                note("\(context): history vanished")
            }
        }
    }

    /// P1: every device holds what the server holds.
    func checkConverged() {
        let server = SyncServerValues(self.server)
        for device in devices {
            let mine: [String: Data] = device.files.projection
            if mine != server.projection {
                let keys: [String] = Set(mine.keys).union(server.projection.keys)
                    .filter { mine[$0] != server.projection[$0] }.sorted()
                note("\(device.name) differs from the server in \(keys)")
            }
        }
    }

    /// P4: no slot, on a device or on the server, holds a game the converged data marks as ended; with
    /// `trackFinished`, also none of the instances finished during the run.
    func checkNoEndedGameInASlot(trackFinished: Bool) {
        let values = SyncServerValues(server)
        let progress: LevelProgress = values.progress ?? LevelProgress()
        let infinite: InfiniteProgress = values.infinite ?? InfiniteProgress()
        let history: [HistoryRecord] = values.history ?? []
        var holders: [(String, SaveGame)] = []
        let live: [String: SaveGame] = values.liveSaves(server)
        for slot in live.keys.sorted() {
            if let save = live[slot] { holders.append(("server " + slot, save)) }
        }
        for device in devices {
            for slot in device.files.saves.keys.sorted() {
                if let save = device.files.saves[slot] { holders.append((device.name + " " + slot, save)) }
            }
        }
        let finishedGames: Set<SyncGameInstance> = Set(finished)
        for (holder, save) in holders {
            if syncGameEnded(save, progress: progress, infinite: infinite, history: history) {
                note("\(holder) holds an ended game \(save.request)")
            }
            if trackFinished && finishedGames.contains(SyncGameInstance(save)) {
                note("\(holder) holds a finished game \(save.request)")
            }
        }
    }

    /// The server's documents and every device's, by holder (P3).
    func projections(joinsOnly: Bool = false) -> [String: [String: Data]] {
        let joins: Set<String> = [SyncDocuments.progressKey, SyncDocuments.infiniteKey, SyncDocuments.historyKey]
        func filtered(_ documents: [String: Data]) -> [String: Data] {
            return joinsOnly ? documents.filter { joins.contains($0.key) } : documents
        }
        var result: [String: [String: Data]] = ["server": filtered(SyncServerValues(server).projection)]
        for device in devices {
            result[device.name] = filtered(device.files.projection)
        }
        return result
    }
}
