import XCTest
import SudokuCore
@testable import SudokuVision

private struct Refused: Error {}

/// Fixtures of the S1a storage tests: saves, outcome files and launches on real temporary directories.
@MainActor
enum VisionSlotFixtures {
    /// A classic preset Infinite save on the `classic-almost` state: one empty cell, r9c1 (index 72, solution 9),
    /// selected; one hint used; not assisted.
    static func streamSave(_ preset: Preset, _ index: Int, elapsed: Int = 300) -> SaveGame {
        return SaveGame(request: VisionSlotNames.presetRequest(preset, index: index), baseSeed: 0x1234,
                        state: UITestFixtures.classicAlmostState(), elapsedSeconds: elapsed, noteMode: false,
                        selectedCell: 72, assisted: false, startedAt: 1_700_000_000)
    }

    static let levelThree: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                                 difficulty: Difficulty.preset(Preset.easy),
                                                                 source: SeedSource.level(3))

    /// Classic 简单 level 3 on the `classic-almost` state (r9c1 empty, selected), 754 s.
    static func levelSave(elapsed: Int = 754) -> SaveGame {
        return SaveGame(request: levelThree, baseSeed: 0, state: UITestFixtures.classicAlmostState(),
                        elapsedSeconds: elapsed, noteMode: false, selectedCell: 72, assisted: false,
                        startedAt: 1_700_000_000)
    }

    static func write(_ data: Data, _ name: String, in directory: URL) throws {
        try data.write(to: directory.appendingPathComponent(name, isDirectory: false))
    }

    static func read(_ name: String, in directory: URL) -> Data? {
        return try? Data(contentsOf: directory.appendingPathComponent(name, isDirectory: false))
    }

    static func names(in directory: URL) -> [String] {
        return VisionSlotRules.directoryNames(directory)
    }

    /// Every file and its bytes (sub-directories as nil).
    static func snapshot(_ directory: URL) -> [String: Data?] {
        var result: [String: Data?] = [:]
        for name in names(in: directory) {
            result[name] = read(name, in: directory)
        }
        return result
    }

    /// The copies of `live` under `prefix` (not sidecars), with their bytes.
    static func copies(of live: String, prefix: String, in directory: URL) -> [(String, Data)] {
        var list: [(String, Data)] = []
        for name in names(in: directory) where name.hasPrefix(prefix) && name.hasSuffix("-" + live) {
            if let data = read(name, in: directory) {
                list.append((name, data))
            }
        }
        return list
    }

    static func holds(of live: String, in directory: URL) -> [String] {
        return names(in: directory).filter { (name: String) -> Bool in VisionHoldName.parse(name)?.live == live }
    }

    static func infiniteData(_ cursors: [Preset: Int], stats: [String: InfiniteStats] = [:]) throws -> Data {
        var progress: InfiniteProgress = InfiniteProgress()
        for (preset, cursor) in cursors {
            progress.cursors[VisionSlotNames.streamKey(preset)] = cursor
        }
        progress.stats = stats
        return try XCTUnwrap(progress.encoded())
    }

    static func ended(_ outcome: HistoryOutcome, _ request: GenerationRequest, seq: Int = 0) -> HistoryRecord {
        return HistoryRecord(seq: seq, outcome: outcome, request: request, baseSeedHex: SaveGame.hex(1),
                             startedAt: nil, endedAt: 1_700_000_000, seconds: 100, mistakes: 0, hints: 0,
                             assisted: false, errorHints: true, newBest: false, streak: 0)
    }

    static func historyData(_ records: [HistoryRecord]) throws -> Data {
        var log: HistoryLog = HistoryLog()
        for record in records {
            log.append(record)
        }
        return try XCTUnwrap(log.encoded())
    }

    /// A launch through the paired factory on `directory`; `protect` makes those writes fail in the prepared store
    /// (the shared write-failure hook), before the launch's own reconciliation.
    static func launch(_ directory: URL, protect: [String] = [],
                       ops: VisionFileOps = VisionFileOps.standard) -> VisionLaunch {
        let store: FileStore = FileStore(directory: directory)
        store.protectedNames.formUnion(protect)
        return VisionStorage.makeLaunch(config: UITestConfig(), files: store, ops: ops)
    }

    /// Admits and attaches the live save of `preset` as a resume.
    static func resume(_ launch: VisionLaunch, _ preset: Preset) throws -> (GameModel, VisionSlotLease) {
        guard case .resume(let save, let data) = launch.storage.admitInfinite(preset, app: launch.app) else {
            XCTFail("the live save of " + preset.rawValue + " is not admitted")
            throw Refused()
        }
        return try XCTUnwrap(launch.storage.attachResume(save, data: data, app: launch.app))
    }

    /// Ops whose create-only writes all fail.
    static var failingWrites: VisionFileOps {
        var ops: VisionFileOps = VisionFileOps.standard
        ops.writeNew = { (_: Data, _: URL) throws -> Void in throw Refused() }
        return ops
    }

    /// A valid `store.json`, so that the migration writes nothing in a directory a test compares byte for byte.
    static func markMigrated(_ directory: URL) throws {
        try write(Data(#"{"dataVersion":2}"#.utf8), StoreMigration.infoFileName, in: directory)
    }
}

/// Slice S1a (plan learn-infinite v2 §3.1.3-§3.1.4, §5): the five-slot preflight, byte-preserving recovery, the
/// Infinite hold and its launch reconciliation, the outcome gate and the successor admission, all at the
/// production disk boundary of real temporary directories. Classic cases run through the real session.
final class VisionSlotRecoveryTests: XCTestCase {
    private let easyName: String = VisionSlotNames.presetFileName(Preset.easy)
    private let mediumName: String = VisionSlotNames.presetFileName(Preset.medium)
    private let main: String = SaveSlot.mainFileName

    private func easy(_ index: Int) -> GenerationRequest {
        return VisionSlotNames.presetRequest(Preset.easy, index: index)
    }

    // MARK: - Preflight of the live names

    /// (1) A stale 简单 save (index 3 below cursor 5) is parked by exclusive rename with its bytes; the stream then
    /// generates at its cursor.
    @MainActor
    func testStaleLiveSaveIsParked() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let stale: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 3))
        try VisionSlotFixtures.write(stale, easyName, in: directory)
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData([Preset.easy: 5]),
                                     VisionSlotNames.infiniteFile, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [stale])
        XCTAssertFalse(launch.app.slotKeys.contains(SaveSlot.key(for: easy(3))))
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.generate(easy(5)))
    }

    /// (2) A malformed live save beside an existing quarantine: the save is parked, the existing `.unreadable` is
    /// never touched (the shared quarantine would have replaced it).
    @MainActor
    func testMalformedLiveWithExistingUnreadableIsParked() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let garbage: Data = Data("not a save".utf8)
        let older: Data = Data("an older quarantine".utf8)
        try VisionSlotFixtures.write(garbage, easyName, in: directory)
        try VisionSlotFixtures.write(older, easyName + StoreMigration.unreadableSuffix, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [garbage])
        XCTAssertEqual(VisionSlotFixtures.read(easyName + StoreMigration.unreadableSuffix, in: directory), older)
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.generate(easy(1)))
    }

    /// (3) A save of another stream in the 简单 slot file is parked, not adopted.
    @MainActor
    func testMismatchedLiveIsParked() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let medium: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.medium, 1))
        try VisionSlotFixtures.write(medium, easyName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [medium])
        XCTAssertTrue(launch.app.slotKeys.isEmpty)
    }

    /// (4) A live name that is not a readable regular file (a symbolic link) is moved aside as an entry; the file it
    /// pointed to is left alone.
    @MainActor
    func testUnreadableLiveEntryIsMovedAside() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let elsewhere: URL = VisionTestSupport.temporaryDirectory().appendingPathComponent("target.json")
        let target: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        try target.write(to: elsewhere)
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent(easyName),
                                                   withDestinationURL: elsewhere)
        XCTAssertEqual(VisionFileOps.probeEntry(directory.appendingPathComponent(easyName)), VisionEntry.unsafe)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertEqual(VisionFileOps.probeEntry(directory.appendingPathComponent(easyName)), VisionEntry.absent)
        XCTAssertEqual(launch.storage.prepared.parkedLive.count, 1)
        XCTAssertEqual(try Data(contentsOf: elsewhere), target)
        XCTAssertFalse(launch.app.slotKeys.contains(SaveSlot.key(for: easy(1))))
    }

    /// (5) The verified copy of an eligible live save cannot be made: the directory is not opened and stays byte
    /// for byte.
    @MainActor
    func testPreservationFailureFallsBack() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.markMigrated(directory)
        let save: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        try VisionSlotFixtures.write(save, easyName, in: directory)
        let before: [String: Data?] = VisionSlotFixtures.snapshot(directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory, ops: VisionSlotFixtures.failingWrites)
        XCTAssertTrue(launch.storage.prepared.isFallback)
        XCTAssertNotEqual(launch.storage.store.directory, directory)
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused)
        XCTAssertEqual(VisionSlotFixtures.snapshot(directory), before)
    }

    /// (6) An eligible live save wins across three launches: its bytes stay, one original copy is made and then
    /// reused, and it is admitted as a resume every time.
    @MainActor
    func testEligibleLiveWinsAcrossThreeLaunches() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let save: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        try VisionSlotFixtures.write(save, easyName, in: directory)
        for _ in 0..<3 {
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertFalse(launch.storage.prepared.isFallback)
            XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), save)
            guard case .resume(_, let data) = launch.storage.admitInfinite(Preset.easy, app: launch.app) else {
                return XCTFail("the eligible save is resumed")
            }
            XCTAssertEqual(data, save)
            XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.originalPrefix,
                                                     in: directory).map { $0.1 }, [save])
        }
    }

    /// (7) An incomplete migration: every live preset entry is parked, the streams are unavailable, a pending
    /// hold is not reconciled (nothing written) and starts the gate closed, and no persistent level attaches.
    @MainActor
    func testIncompleteMigrationParksPresetsAndWritesNothingForHolds() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let live: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.medium, 1))
        try VisionSlotFixtures.write(live, mediumName, in: directory)
        let held: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        let holdName: String = VisionHoldName.make(outcome: HistoryOutcome.skipped, live: easyName)
        try VisionSlotFixtures.write(held, holdName, in: directory)
        try VisionSlotFixtures.write(Data("not a directory".utf8), StoreMigration.backupDirectoryName, in: directory)
        try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.levelSave()), main, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let prepared: VisionPreparedStore = launch.storage.prepared
        XCTAssertTrue(prepared.migrationIncomplete)
        XCTAssertEqual(prepared.blockedPresets, Set(Preset.allCases))
        XCTAssertEqual(prepared.pendingHolds, [holdName])
        XCTAssertFalse(launch.storage.isOutcomeGateOpen)
        XCTAssertNil(VisionSlotFixtures.read(mediumName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.copies(of: mediumName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [live])
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory), "the hold is not copied back")
        XCTAssertNil(VisionSlotFixtures.read(holdName + VisionSlotNames.resolvedSuffix, in: directory))
        XCTAssertEqual(VisionSlotFixtures.read(holdName, in: directory), held)
        XCTAssertFalse(launch.storage.levelAttachAllowed)
        XCTAssertEqual(VisionPlayPolicy.action(for: launch.app, storage: launch.storage), VisionPlayAction.nothing)
        launch.app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertNil(store.attach(app: launch.app), "no persistent level attachment this launch")
        XCTAssertNotNil(VisionSlotFixtures.read(main, in: directory))
    }

    // MARK: - Recovery of parked copies

    /// (8) A byte-identical parked copy (the earlier timestamp name format) is copied back into the vacant live
    /// name and resumed through the shared model; the parked file stays.
    @MainActor
    func testByteIdenticalParkedCopyIsRestoredAndResumed() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let save: SaveGame = VisionSlotFixtures.streamSave(Preset.easy, 1)
        let data: Data = try SaveCodec.encode(save)
        let parked: String = "parked-slot-1800000000-" + easyName
        try VisionSlotFixtures.write(data, parked, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertEqual(launch.storage.prepared.restored, [easyName])
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), data)
        XCTAssertEqual(VisionSlotFixtures.read(parked, in: directory), data)
        let (game, lease) = try VisionSlotFixtures.resume(launch, Preset.easy)
        XCTAssertEqual(game.request, save.request)
        XCTAssertEqual(game.state, save.state)
        XCTAssertEqual(lease.expected, data)
        XCTAssertEqual(launch.app.loadSave(SaveSlot.key(for: save.request))?.state, save.state)
    }

    /// (9) Candidates are filtered before they are counted: a stale parked copy does not make the eligible one
    /// ambiguous.
    @MainActor
    func testFilteringBeforeAmbiguity() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData([Preset.easy: 3]),
                                     VisionSlotNames.infiniteFile, in: directory)
        let stale: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 2))
        let eligible: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 3))
        try VisionSlotFixtures.write(stale, "parked-slot-1-" + easyName, in: directory)
        try VisionSlotFixtures.write(eligible, "parked-slot-2-" + easyName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertEqual(launch.storage.prepared.restored, [easyName])
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), eligible)
        XCTAssertEqual(VisionSlotFixtures.read("parked-slot-1-" + easyName, in: directory), stale)
    }

    /// (10) Two distinct eligible candidates: nothing is restored and the stream is unavailable.
    @MainActor
    func testTwoEligibleCandidatesBlockTheStream() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let first: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1, elapsed: 100))
        let second: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1, elapsed: 200))
        try VisionSlotFixtures.write(first, "parked-slot-1-" + easyName, in: directory)
        try VisionSlotFixtures.write(second, "parked-slot-2-" + easyName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertTrue(launch.storage.prepared.restored.isEmpty)
        XCTAssertTrue(launch.storage.prepared.blockedPresets.contains(Preset.easy))
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused)
        XCTAssertEqual(VisionSlotFixtures.read("parked-slot-1-" + easyName, in: directory), first)
        XCTAssertEqual(VisionSlotFixtures.read("parked-slot-2-" + easyName, in: directory), second)
    }

    /// (16) The staging copy of a restore cannot be written: the candidate stays parked, no live file and no
    /// staging file appear, the stream is unavailable.
    @MainActor
    func testStageCopyFailureKeepsTheCandidate() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let data: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        try VisionSlotFixtures.write(data, "parked-slot-1-" + easyName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory, ops: VisionSlotFixtures.failingWrites)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertTrue(launch.storage.prepared.blockedPresets.contains(Preset.easy))
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.read("parked-slot-1-" + easyName, in: directory), data)
        XCTAssertFalse(VisionSlotFixtures.names(in: directory).contains(where: { (name: String) -> Bool in
            name.hasPrefix(VisionSlotNames.stagingPrefix)
        }))
    }

    /// (17) Another writer takes the live name between staging and publication: the exclusive rename fails, the
    /// competing file is preflighted (parked with its bytes) before the shared scan, the candidate stays.
    @MainActor
    func testRecoveryPublicationRace() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let candidate: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
        let competitor: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1, elapsed: 999))
        try VisionSlotFixtures.write(candidate, "parked-slot-1-" + easyName, in: directory)
        let live: String = easyName
        var ops: VisionFileOps = VisionFileOps.standard
        ops.renameExclusive = { (source: URL, target: URL) throws -> Void in
            if source.lastPathComponent.hasPrefix(VisionSlotNames.stagingPrefix) && target.lastPathComponent == live {
                try competitor.write(to: target)
            }
            try VisionFileOps.renameExclusiveItem(source, target)
        }
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory, ops: ops)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertTrue(launch.storage.prepared.restored.isEmpty)
        XCTAssertTrue(launch.storage.prepared.blockedPresets.contains(Preset.easy))
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        let parked: [Data] = VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.parkedPrefix,
                                                       in: directory).map { $0.1 }
        XCTAssertTrue(parked.contains(candidate))
        XCTAssertTrue(parked.contains(competitor))
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused)
    }

    // MARK: - Outcome files

    /// (11) `infinite.json` of a newer schema, with a non-integer cursor, or without its cursors: the directory is
    /// not opened and the file keeps its bytes.
    @MainActor
    func testInvalidProgressShapeOrFutureSchemaFallsBack() throws {
        let cases: [String] = [
            #"{"cursors":{},"schemaVersion":2,"stats":{}}"#,
            #"{"cursors":{"classic/easy":"3"},"schemaVersion":1,"stats":{}}"#,
            #"{"schemaVersion":1,"stats":{}}"#,
            #"{"cursors":{"classic/easy":0},"schemaVersion":1,"stats":{}}"#,
        ]
        for text in cases {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            let data: Data = Data(text.utf8)
            try VisionSlotFixtures.write(data, VisionSlotNames.infiniteFile, in: directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertTrue(launch.storage.prepared.isFallback, text)
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory), data, text)
            XCTAssertNil(VisionSlotFixtures.read(VisionSlotNames.infiniteFile + StoreMigration.unreadableSuffix,
                                                 in: directory), text)
        }
    }

    /// (12) `history.json` with an unreadable record, a newer schema or no schema: not opened, bytes kept.
    @MainActor
    func testUnsafeHistoryFallsBack() throws {
        let cases: [String] = [
            #"{"records":[{"bad":1}],"schemaVersion":1}"#,
            #"{"records":[],"schemaVersion":2}"#,
            #"{"records":[]}"#,
        ]
        for text in cases {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            let data: Data = Data(text.utf8)
            try VisionSlotFixtures.write(data, VisionSlotNames.historyFile, in: directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertTrue(launch.storage.prepared.isFallback, text)
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory), data, text)
        }
    }

    /// (30) A malformed stats map or bucket: not opened, bytes kept.
    @MainActor
    func testMalformedStatsMapOrBucketFallsBack() throws {
        let cases: [String] = [
            #"{"cursors":{},"schemaVersion":1,"stats":[]}"#,
            #"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":{"completed":"x"}}}"#,
            #"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":{"completed":-1}}}"#,
            #"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":7}}"#,
        ]
        for text in cases {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            let data: Data = Data(text.utf8)
            try VisionSlotFixtures.write(data, VisionSlotNames.infiniteFile, in: directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertTrue(launch.storage.prepared.isFallback, text)
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory), data, text)
        }
    }

    /// (36) A malformed `progress.json` beside an existing `progress.json.unreadable`, and a missing one with only
    /// the `.unreadable`: not opened (the shared quarantine would replace the older copy), both bytes kept.
    @MainActor
    func testMalformedProgressWithExistingUnreadableFallsBack() throws {
        let quarantined: Data = Data("older progress".utf8)
        for primary in [Data("{not json".utf8), nil] as [Data?] {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            if let bytes = primary {
                try VisionSlotFixtures.write(bytes, VisionSlotNames.progressFile, in: directory)
            }
            try VisionSlotFixtures.write(quarantined, VisionSlotNames.progressFile + StoreMigration.unreadableSuffix,
                                         in: directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertTrue(launch.storage.prepared.isFallback)
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory), primary)
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.progressFile + StoreMigration.unreadableSuffix,
                                                   in: directory), quarantined)
            // The first Start plays on the temporary store; the real files stay as they are.
            XCTAssertEqual(VisionPlayPolicy.play(launch.app, storage: launch.storage),
                           VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory), primary)
        }
    }

    // MARK: - Stream evidence

    /// (13) A completed history record at the cursor (the cursor did not move past it): the stream is unavailable.
    @MainActor
    func testEndedHistoryAtTheCursorBlocksTheStream() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData([Preset.easy: 4]),
                                     VisionSlotNames.infiniteFile, in: directory)
        try VisionSlotFixtures.write(VisionSlotFixtures.historyData([
            VisionSlotFixtures.ended(HistoryOutcome.completed, easy(4))]), VisionSlotNames.historyFile, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertTrue(launch.storage.prepared.blockedPresets.contains(Preset.easy))
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused)
        XCTAssertEqual(launch.storage.admitInfinite(Preset.medium, app: launch.app),
                       VisionAdmission.generate(VisionSlotNames.presetRequest(Preset.medium, index: 1)))
    }

    /// (14) No `infinite.json`, or one without the 简单 stream key: only #1 may be resumed, with compatible
    /// evidence.
    @MainActor
    func testAbsentStreamKeyAllowsACompatibleNumberOne() throws {
        for withMedium in [false, true] {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            if withMedium {
                try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData([Preset.medium: 4]),
                                             VisionSlotNames.infiniteFile, in: directory)
            }
            let save: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 1))
            try VisionSlotFixtures.write(save, easyName, in: directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), save)
            guard case .resume(let resumed, _) = launch.storage.admitInfinite(Preset.easy, app: launch.app) else {
                return XCTFail("#1 is resumed")
            }
            XCTAssertEqual(resumed.request, easy(1))
        }
    }

    /// (15) No stream key and later or ended evidence (a parked #3, an ended #1, non-zero stats): nothing of the
    /// stream is resumed or generated, even with a vacant live name.
    @MainActor
    func testAbsentStreamKeyWithLaterOrEndedEvidenceBlocks() throws {
        let parkedLater: VisionStreamFacts = VisionStreamFacts(cursor: nil, fileIndices: [3])
        XCTAssertTrue(parkedLater.isBlocked)
        for variant in 0..<3 {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            switch variant {
            case 0:
                try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 3)),
                                             "parked-slot-1-" + easyName, in: directory)
            case 1:
                try VisionSlotFixtures.write(VisionSlotFixtures.historyData([
                    VisionSlotFixtures.ended(HistoryOutcome.skipped, easy(1))]),
                                             VisionSlotNames.historyFile, in: directory)
            default:
                try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData(
                    [Preset.medium: 2], stats: [VisionSlotNames.bucketKey(Preset.easy): InfiniteStats(completed: 1)]),
                                             VisionSlotNames.infiniteFile, in: directory)
            }
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertFalse(launch.storage.prepared.isFallback)
            XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused,
                           String(variant))
            XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        }
    }

    /// (39) A valid 中等-only `infinite.json`, a vacant 简单 slot and an archived 简单 #13: 简单 #1 is refused while
    /// 中等 stays available.
    @MainActor
    func testMediumOnlyProgressWithArchivedEasyThirteenRefusesEasyOne() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData([Preset.medium: 4]),
                                     VisionSlotNames.infiniteFile, in: directory)
        let archived: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 13))
        try VisionSlotFixtures.write(archived, VisionSlotNames.originalPrefix + "1-abc-" + easyName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused)
        XCTAssertEqual(launch.storage.admitInfinite(Preset.medium, app: launch.app),
                       VisionAdmission.generate(VisionSlotNames.presetRequest(Preset.medium, index: 4)))
        XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.originalPrefix + "1-abc-" + easyName, in: directory),
                       archived)
    }

    // MARK: - Holds around the shared Skip and completion

    /// 简单 #5 live (cursor 5, a stats bucket), 中等 #1 live, and classic 简单 level 3 in the level slot.
    @MainActor
    private func seedThreeSaves(_ directory: URL, easyElapsed: Int = 300) throws -> (easy: Data, medium: Data,
                                                                                    level: Data) {
        let easyStats: InfiniteStats = InfiniteStats(completed: 4, currentStreak: 2, bestStreak: 3, bestSeconds: 200,
                                                     totalSeconds: 1000)
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData(
            [Preset.easy: 5], stats: [VisionSlotNames.bucketKey(Preset.easy): easyStats]),
                                     VisionSlotNames.infiniteFile, in: directory)
        let easyData: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 5, elapsed: easyElapsed))
        let mediumData: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.medium, 1))
        let levelData: Data = try SaveCodec.encode(VisionSlotFixtures.levelSave())
        try VisionSlotFixtures.write(easyData, easyName, in: directory)
        try VisionSlotFixtures.write(mediumData, mediumName, in: directory)
        try VisionSlotFixtures.write(levelData, main, in: directory)
        return (easy: easyData, medium: mediumData, level: levelData)
    }

    private enum EasyAction {
        case skip
        case complete(VisionCompletingAction)
    }

    @MainActor
    private func runEasy(_ action: EasyAction, _ launch: VisionLaunch) throws -> VisionOutcomeResult {
        let (game, lease) = try VisionSlotFixtures.resume(launch, Preset.easy)
        switch action {
        case .skip:
            return launch.storage.skipInfinite(game, lease: lease, app: launch.app)
        case .complete(let completing):
            return launch.storage.completeInfinite(game, lease: lease, app: launch.app, action: completing)
        }
    }

    /// The classic level of the level slot resumed in a real session.
    @MainActor
    private func openLevel(_ launch: VisionLaunch) throws -> (VisionSessionStore, VisionGameSession) {
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        launch.app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        return (store, session)
    }

    /// The winning bead on r9c1 (solution 9) of the `classic-almost` level.
    @MainActor
    private func winLevel(_ session: VisionGameSession) {
        session.tapCell(72)
        XCTAssertEqual(session.ringCell, 72)
        session.tapBead(9)
    }

    /// The classic level of the level slot resumed in a real session, and its winning bead.
    @MainActor
    private func completeLevel(_ launch: VisionLaunch) throws -> VisionGameSession {
        let (store, session) = try openLevel(launch)
        winLevel(session)
        XCTAssertTrue(store.current === session)
        return session
    }

    /// One-sided failures (18-21): the failed file is protected for the action. The other outcome reaches disk,
    /// the predecessor stays held with its `.tx`, and the successor is refused now and after a relaunch whose
    /// reconciliation still cannot write.
    @MainActor
    private func assertOneSidedFailure(_ action: EasyAction, failing: String) throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let seeded = try seedThreeSaves(directory)
        let infiniteBefore: Data? = VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        launch.storage.store.protectedNames.insert(failing)
        XCTAssertEqual(try runEasy(action, launch), VisionOutcomeResult.unverified)
        XCTAssertFalse(launch.storage.isOutcomeGateOpen)
        // The shared action reached the disk boundary: the other outcome is committed.
        if failing == VisionSlotNames.historyFile {
            XCTAssertNil(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))
            let disk: InfiniteProgress = try XCTUnwrap(InfiniteProgress.decode(
                XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory))))
            XCTAssertEqual(disk.cursor(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)), 6)
        } else {
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory), infiniteBefore)
            let log: HistoryLog = try XCTUnwrap(HistoryLog.decode(
                XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))))
            XCTAssertTrue(log.containsEnded(easy(5)))
        }
        let holds: [String] = VisionSlotFixtures.holds(of: easyName, in: directory)
        XCTAssertEqual(holds.count, 1)
        let hold: String = try XCTUnwrap(holds.first)
        XCTAssertEqual(VisionSlotFixtures.read(hold, in: directory), seeded.easy)
        XCTAssertNotNil(VisionSlotFixtures.read(hold + VisionSlotNames.txSuffix, in: directory))
        XCTAssertNil(VisionSlotFixtures.read(hold + VisionSlotNames.resolvedSuffix, in: directory))
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused)

        let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory, protect: [failing])
        XCTAssertEqual(relaunched.storage.prepared.pendingHolds, [hold])
        XCTAssertFalse(relaunched.storage.isOutcomeGateOpen)
        XCTAssertEqual(relaunched.storage.admitInfinite(Preset.easy, app: relaunched.app), VisionAdmission.refused)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        XCTAssertEqual(VisionSlotFixtures.read(hold, in: directory), seeded.easy)
    }

    /// (18)
    @MainActor
    func testSkipWithFailedHistoryWriteStaysHeld() throws {
        try assertOneSidedFailure(EasyAction.skip, failing: VisionSlotNames.historyFile)
    }

    /// (19)
    @MainActor
    func testSkipWithFailedProgressWriteStaysHeld() throws {
        try assertOneSidedFailure(EasyAction.skip, failing: VisionSlotNames.infiniteFile)
    }

    /// (20)
    @MainActor
    func testCompletionWithFailedHistoryWriteStaysHeld() throws {
        try assertOneSidedFailure(EasyAction.complete(VisionCompletingAction.entry(cell: 72, digit: 9)),
                                  failing: VisionSlotNames.historyFile)
    }

    /// (21)
    @MainActor
    func testCompletionWithFailedProgressWriteStaysHeld() throws {
        try assertOneSidedFailure(EasyAction.complete(VisionCompletingAction.entry(cell: 72, digit: 9)),
                                  failing: VisionSlotNames.infiniteFile)
    }

    /// (22) Both writes fail: on relaunch neither outcome advanced, so the held predecessor is copied back and
    /// resumed (`.resolved` = resumed). Also when the process stopped after that copy but before its sidecar.
    @MainActor
    func testBothWritesFailThenTheSameRequestResumes() throws {
        for interrupted in [false, true] {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            let seeded = try seedThreeSaves(directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            launch.storage.store.protectedNames.formUnion([VisionSlotNames.historyFile, VisionSlotNames.infiniteFile])
            XCTAssertEqual(try runEasy(EasyAction.skip, launch), VisionOutcomeResult.unverified)
            let hold: String = try XCTUnwrap(VisionSlotFixtures.holds(of: easyName, in: directory).first)
            if interrupted {
                try VisionSlotFixtures.write(seeded.easy, easyName, in: directory)
            }
            let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertTrue(relaunched.storage.prepared.pendingHolds.isEmpty)
            XCTAssertEqual(relaunched.storage.prepared.reconciliation.resumed, [easyName])
            XCTAssertTrue(relaunched.storage.isOutcomeGateOpen)
            let resolved: Data = try XCTUnwrap(VisionSlotFixtures.read(hold + VisionSlotNames.resolvedSuffix,
                                                                       in: directory))
            XCTAssertEqual(try JSONDecoder().decode(VisionHoldResolution.self, from: resolved).status,
                           VisionHoldResolution.resumed)
            XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), seeded.easy)
            XCTAssertEqual(VisionSlotFixtures.read(hold, in: directory), seeded.easy)
            guard case .resume(let save, let data) = relaunched.storage.admitInfinite(Preset.easy,
                                                                                    app: relaunched.app) else {
                return XCTFail("the same request is resumed")
            }
            XCTAssertEqual(save.request, easy(5))
            XCTAssertEqual(data, seeded.easy)
        }
    }

    /// (23) Both writes succeed, for Skip and for completion: the live name is vacant, the hold is `retired`, and
    /// the next index is admitted before and after a relaunch.
    @MainActor
    func testBothWritesSucceedAndTheSuccessorIsAdmitted() throws {
        let actions: [EasyAction] = [EasyAction.skip,
                                     EasyAction.complete(VisionCompletingAction.entry(cell: 72, digit: 9))]
        for action in actions {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            let seeded = try seedThreeSaves(directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertEqual(try runEasy(action, launch), VisionOutcomeResult.retired)
            XCTAssertTrue(launch.storage.isOutcomeGateOpen)
            XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
            let hold: String = try XCTUnwrap(VisionSlotFixtures.holds(of: easyName, in: directory).first)
            XCTAssertEqual(VisionSlotFixtures.read(hold, in: directory), seeded.easy)
            let resolved: Data = try XCTUnwrap(VisionSlotFixtures.read(hold + VisionSlotNames.resolvedSuffix,
                                                                       in: directory))
            XCTAssertEqual(try JSONDecoder().decode(VisionHoldResolution.self, from: resolved).status,
                           VisionHoldResolution.retired)
            XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.generate(easy(6)))
            let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertTrue(relaunched.storage.isOutcomeGateOpen)
            XCTAssertEqual(relaunched.storage.admitInfinite(Preset.easy, app: relaunched.app),
                           VisionAdmission.generate(easy(6)))
        }
    }

    /// (24) The hold cannot be made (the exclusive rename fails): the shared action is never called, nothing on
    /// disk changes, the game stays open.
    @MainActor
    func testHoldMoveFailureStopsTheAction() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let seeded = try seedThreeSaves(directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let before: [String: Data?] = VisionSlotFixtures.snapshot(directory)
        var ops: VisionFileOps = VisionFileOps.standard
        ops.renameExclusive = { (source: URL, target: URL) throws -> Void in
            if target.lastPathComponent.hasPrefix(VisionSlotNames.heldPrefix) {
                throw Refused()
            }
            try VisionFileOps.renameExclusiveItem(source, target)
        }
        launch.storage.ops = ops
        for action in [EasyAction.skip, EasyAction.complete(VisionCompletingAction.entry(cell: 72, digit: 9))] {
            let (game, lease) = try VisionSlotFixtures.resume(launch, Preset.easy)
            let result: VisionOutcomeResult
            switch action {
            case .skip:
                result = launch.storage.skipInfinite(game, lease: lease, app: launch.app)
            case .complete(let completing):
                result = launch.storage.completeInfinite(game, lease: lease, app: launch.app, action: completing)
            }
            XCTAssertEqual(result, VisionOutcomeResult.refused)
            XCTAssertFalse(game.isClosed)
            XCTAssertFalse(game.isCompleted)
        }
        XCTAssertEqual(VisionSlotFixtures.snapshot(directory), before)
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), seeded.easy)
        XCTAssertTrue(launch.app.history.log.records.isEmpty)
        XCTAssertEqual(launch.app.infinite.cursor(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)), 5)
    }

    /// (31) A verified outcome rewrites `infinite.json` with every other bucket and cursor kept (Killer, custom).
    @MainActor
    func testValidProgressWritesRetainUnrelatedStatsBuckets() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let killer: String = InfiniteProgress.bucketKey(mode: GameMode.killer, difficulty: Difficulty.preset(Preset.easy))
        let custom: String = "classic/custom"
        var progress: InfiniteProgress = InfiniteProgress()
        progress.cursors[VisionSlotNames.streamKey(Preset.easy)] = 2
        progress.cursors["killer/easy"] = 4
        progress.stats[killer] = InfiniteStats(completed: 3, currentStreak: 3, bestStreak: 3, bestSeconds: 400,
                                               totalSeconds: 1500)
        progress.stats[custom] = InfiniteStats(completed: 5, currentStreak: 1, bestStreak: 2, bestSeconds: 300,
                                               totalSeconds: 2000)
        try VisionSlotFixtures.write(XCTUnwrap(progress.encoded()), VisionSlotNames.infiniteFile, in: directory)
        try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 2)), easyName,
                                     in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertEqual(try runEasy(EasyAction.skip, launch), VisionOutcomeResult.retired)
        let disk: InfiniteProgress = try XCTUnwrap(InfiniteProgress.decode(
            XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory))))
        XCTAssertEqual(disk.stats[killer], progress.stats[killer])
        XCTAssertEqual(disk.stats[custom], progress.stats[custom])
        XCTAssertEqual(disk.cursors["killer/easy"], 4)
        XCTAssertEqual(disk.cursors[VisionSlotNames.streamKey(Preset.easy)], 3)
    }

    /// (34) The store-wide gate: after 简单's unverified outcome (history, then progress, failing), 中等's Skip and a
    /// classic level completion are refused before any shared call, in the same process and after a relaunch
    /// whose reconciliation still fails; both outcome files stay byte for byte.
    @MainActor
    func testOutcomeGateAfterEasyFailureAndFailedRelaunch() throws {
        for failing in [VisionSlotNames.historyFile, VisionSlotNames.infiniteFile] {
            for action in [EasyAction.skip, EasyAction.complete(VisionCompletingAction.entry(cell: 72, digit: 9))] {
                let directory: URL = VisionTestSupport.temporaryDirectory()
                let seeded = try seedThreeSaves(directory)
                let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
                // 中等 and the classic level are attached first: once 简单's outcome is unverified, memory and disk
                // disagree and no new admission is given in this process.
                let (medium, mediumLease) = try VisionSlotFixtures.resume(launch, Preset.medium)
                let (_, levelSession) = try openLevel(launch)
                launch.storage.store.protectedNames.insert(failing)
                XCTAssertEqual(try runEasy(action, launch), VisionOutcomeResult.unverified)
                launch.storage.store.protectedNames.remove(failing)
                let history: Data? = VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory)
                let infinite: Data? = VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory)
                let memory: [HistoryRecord] = launch.app.history.log.records
                XCTAssertFalse(launch.storage.isOutcomeGateOpen)
                XCTAssertEqual(launch.storage.admitInfinite(Preset.medium, app: launch.app), VisionAdmission.refused)
                XCTAssertEqual(launch.storage.skipInfinite(medium, lease: mediumLease, app: launch.app),
                               VisionOutcomeResult.refused)
                XCTAssertFalse(medium.isClosed)
                winLevel(levelSession)
                XCTAssertEqual(levelSession.game?.isCompleted, false)
                assertUntouched(directory, seeded: seeded, history: history, infinite: infinite)

                // A relaunch whose reconciliation still cannot write: the gate starts closed.
                let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory, protect: [failing])
                XCTAssertFalse(relaunched.storage.isOutcomeGateOpen)
                let (again, againLease) = try VisionSlotFixtures.resume(relaunched, Preset.medium)
                XCTAssertEqual(relaunched.storage.skipInfinite(again, lease: againLease, app: relaunched.app),
                               VisionOutcomeResult.refused)
                XCTAssertFalse(again.isClosed)
                let session: VisionGameSession = try completeLevel(relaunched)
                XCTAssertEqual(session.game?.isCompleted, false)
                assertUntouched(directory, seeded: seeded, history: history, infinite: infinite)
                XCTAssertEqual(launch.app.history.log.records, memory, "nothing was appended in memory either")
            }
        }
    }

    @MainActor
    private func assertUntouched(_ directory: URL, seeded: (easy: Data, medium: Data, level: Data), history: Data?,
                                 infinite: Data?, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(VisionSlotFixtures.read(mediumName, in: directory), seeded.medium, file: file, line: line)
        XCTAssertEqual(VisionSlotFixtures.read(main, in: directory), seeded.level, file: file, line: line)
        XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory), history,
                       file: file, line: line)
        XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory), infinite,
                       file: file, line: line)
        XCTAssertNil(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory), file: file, line: line)
        XCTAssertTrue(VisionSlotFixtures.holds(of: mediumName, in: directory).isEmpty, file: file, line: line)
    }

    // MARK: - Healthy relaunch after a one-sided failure (38)

    /// The one-sided failure, then a healthy relaunch: the missing side is retried exactly once, both files match
    /// the committed outcome, the hold and `.tx` keep their bytes with `.resolved` = retired, the live name is
    /// vacant, the gate is open, 简单 #6 is admitted, and 中等's Skip and a classic level completion then commit.
    @MainActor
    private func assertHealthyRelaunch(_ action: EasyAction, failing: String, easyElapsed: Int,
                                       check: (HistoryRecord, InfiniteStats) -> Void) throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        _ = try seedThreeSaves(directory, easyElapsed: easyElapsed)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        launch.storage.store.protectedNames.insert(failing)
        XCTAssertEqual(try runEasy(action, launch), VisionOutcomeResult.unverified)
        let hold: String = try XCTUnwrap(VisionSlotFixtures.holds(of: easyName, in: directory).first)
        let held: Data? = VisionSlotFixtures.read(hold, in: directory)
        let tx: Data? = VisionSlotFixtures.read(hold + VisionSlotNames.txSuffix, in: directory)
        XCTAssertNotNil(tx)

        let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory)
        let reconciliation: VisionReconciliation = relaunched.storage.prepared.reconciliation
        XCTAssertEqual(reconciliation.resolved, [hold])
        XCTAssertEqual(reconciliation.retried, [failing], "the missing side, exactly once")
        XCTAssertTrue(reconciliation.pending.isEmpty)
        XCTAssertTrue(relaunched.storage.isOutcomeGateOpen)
        XCTAssertEqual(VisionSlotFixtures.read(hold, in: directory), held)
        XCTAssertEqual(VisionSlotFixtures.read(hold + VisionSlotNames.txSuffix, in: directory), tx)
        let resolved: Data = try XCTUnwrap(VisionSlotFixtures.read(hold + VisionSlotNames.resolvedSuffix,
                                                                   in: directory))
        XCTAssertEqual(try JSONDecoder().decode(VisionHoldResolution.self, from: resolved).status,
                       VisionHoldResolution.retired)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        let log: HistoryLog = try XCTUnwrap(HistoryLog.decode(
            XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))))
        let disk: InfiniteProgress = try XCTUnwrap(InfiniteProgress.decode(
            XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: directory))))
        XCTAssertEqual(log.records, relaunched.app.history.log.records)
        XCTAssertEqual(disk, relaunched.app.infinite.progress)
        XCTAssertEqual(disk.cursor(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)), 6)
        let record: HistoryRecord = try XCTUnwrap(log.records.last(where: { (r: HistoryRecord) -> Bool in
            r.request == easy(5)
        }))
        check(record, disk.stats(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy)))
        XCTAssertEqual(relaunched.storage.admitInfinite(Preset.easy, app: relaunched.app),
                       VisionAdmission.generate(easy(6)))

        // Unrelated outcomes now commit.
        let (medium, lease) = try VisionSlotFixtures.resume(relaunched, Preset.medium)
        XCTAssertEqual(relaunched.storage.skipInfinite(medium, lease: lease, app: relaunched.app),
                       VisionOutcomeResult.retired)
        let session: VisionGameSession = try completeLevel(relaunched)
        XCTAssertEqual(session.game?.isCompleted, true)
        XCTAssertEqual(session.outcome, VisionOutcomeResult.retired)
        XCTAssertNil(VisionSlotFixtures.read(main, in: directory))
        let progress: LevelProgress = try XCTUnwrap(LevelProgress.decode(
            XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory))))
        XCTAssertEqual(progress.record(mode: GameMode.classic, preset: Preset.easy, level: 3)?.completed, true)
        let after: HistoryLog = try XCTUnwrap(HistoryLog.decode(
            XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))))
        XCTAssertTrue(after.containsEnded(VisionSlotNames.presetRequest(Preset.medium, index: 1),
                                          outcome: HistoryOutcome.skipped))
        XCTAssertTrue(after.records.contains(where: { (r: HistoryRecord) -> Bool in
            r.request == VisionSlotFixtures.levelThree && r.outcome == HistoryOutcome.completed
        }))
    }

    /// (38a) Skip, history failed: the history record is rebuilt from `.tx`.
    @MainActor
    func testHealthyRelaunchRebuildsAMissingSkipRecord() throws {
        try assertHealthyRelaunch(EasyAction.skip, failing: VisionSlotNames.historyFile, easyElapsed: 300) {
            (record: HistoryRecord, stats: InfiniteStats) -> Void in
            XCTAssertEqual(record.outcome, HistoryOutcome.skipped)
            XCTAssertEqual(record.seconds, 300)
            XCTAssertEqual(record.streak, 0)
            XCTAssertEqual(stats.currentStreak, 0)
            XCTAssertEqual(stats.completed, 4)
        }
    }

    /// (38b) Skip, progress failed: `infinite.json` is retried once.
    @MainActor
    func testHealthyRelaunchRetriesAMissingSkipProgress() throws {
        try assertHealthyRelaunch(EasyAction.skip, failing: VisionSlotNames.infiniteFile, easyElapsed: 300) {
            (record: HistoryRecord, stats: InfiniteStats) -> Void in
            XCTAssertEqual(record.outcome, HistoryOutcome.skipped)
            XCTAssertEqual(stats.currentStreak, 0)
            XCTAssertEqual(stats.completed, 4)
        }
    }

    /// (38c) A `0 s` completion through both one-sided cases: history keeps 0 s (Case 3), or is rebuilt with the
    /// stored minimum of 1 s (Case 4).
    @MainActor
    func testHealthyRelaunchReconcilesAZeroSecondCompletion() throws {
        let entry: EasyAction = EasyAction.complete(VisionCompletingAction.entry(cell: 72, digit: 9))
        try assertHealthyRelaunch(entry, failing: VisionSlotNames.infiniteFile, easyElapsed: 0) {
            (record: HistoryRecord, stats: InfiniteStats) -> Void in
            XCTAssertEqual(record.seconds, 0)
            XCTAssertEqual(stats.completed, 5)
            XCTAssertEqual(stats.totalSeconds, 1001)
            XCTAssertEqual(stats.currentStreak, 3)
            XCTAssertEqual(stats.bestSeconds, 1)
        }
        try assertHealthyRelaunch(entry, failing: VisionSlotNames.historyFile, easyElapsed: 0) {
            (record: HistoryRecord, stats: InfiniteStats) -> Void in
            XCTAssertEqual(record.seconds, 1)
            XCTAssertEqual(record.streak, 3)
            XCTAssertTrue(record.newBest)
            XCTAssertEqual(stats.totalSeconds, 1001)
        }
    }

    /// (38d) A completing pre-S6 `hint()` on an unassisted board: `assisted` turns true and the hints grow by one,
    /// in the rebuilt or committed record, and the streak resets.
    @MainActor
    func testHealthyRelaunchReconcilesACompletingHint() throws {
        let preHints: Int = UITestFixtures.classicAlmostState().hintsUsed
        for failing in [VisionSlotNames.infiniteFile, VisionSlotNames.historyFile] {
            try assertHealthyRelaunch(EasyAction.complete(VisionCompletingAction.hint), failing: failing,
                                      easyElapsed: 300) { (record: HistoryRecord, stats: InfiniteStats) -> Void in
                XCTAssertTrue(record.assisted)
                XCTAssertEqual(record.hints, preHints + 1)
                XCTAssertEqual(stats.currentStreak, 0)
                XCTAssertEqual(stats.bestStreak, 3)
                XCTAssertEqual(stats.completed, 5)
            }
        }
    }

    // MARK: - Numeric bounds

    /// (35) `Int.max` in a live index, a cursor, each stat field and a history sequence, with bytes preserved; no
    /// headroom at the cap refuses a completion before any hold; a just-inside value retires.
    @MainActor
    func testNumericBoundaries() throws {
        let cap: Int = VisionBounds.counterCap
        // A live index far out of range: parked, and the stream is blocked.
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let huge: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, Int.max))
        try VisionSlotFixtures.write(huge, easyName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertEqual(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [huge])
        XCTAssertEqual(launch.storage.admitInfinite(Preset.easy, app: launch.app), VisionAdmission.refused)

        // Out-of-range outcome files: not opened, bytes kept.
        var texts: [String] = [#"{"cursors":{"classic/easy":9223372036854775807},"schemaVersion":1,"stats":{}}"#]
        for field in ["completed", "currentStreak", "bestStreak", "bestSeconds", "totalSeconds"] {
            texts.append(#"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":{""# + field
                         + #"":9223372036854775807}}}"#)
        }
        for text in texts {
            let dir: URL = VisionTestSupport.temporaryDirectory()
            try VisionSlotFixtures.write(Data(text.utf8), VisionSlotNames.infiniteFile, in: dir)
            XCTAssertTrue(VisionSlotFixtures.launch(dir).storage.prepared.isFallback, text)
            XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.infiniteFile, in: dir), Data(text.utf8))
        }
        let historyDirectory: URL = VisionTestSupport.temporaryDirectory()
        let log: HistoryLog = HistoryLog(records: [VisionSlotFixtures.ended(HistoryOutcome.completed, easy(1),
                                                                            seq: Int.max)])
        let historyBytes: Data = try XCTUnwrap(log.encoded())
        try VisionSlotFixtures.write(historyBytes, VisionSlotNames.historyFile, in: historyDirectory)
        XCTAssertTrue(VisionSlotFixtures.launch(historyDirectory).storage.prepared.isFallback)
        XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: historyDirectory), historyBytes)
        // A classic save with an elapsed time beyond the cap is not adopted.
        let levelDirectory: URL = VisionTestSupport.temporaryDirectory()
        let longLevel: Data = try SaveCodec.encode(VisionSlotFixtures.levelSave(elapsed: cap + 1))
        try VisionSlotFixtures.write(longLevel, main, in: levelDirectory)
        let levelLaunch: VisionLaunch = VisionSlotFixtures.launch(levelDirectory)
        XCTAssertNil(VisionSlotFixtures.read(main, in: levelDirectory))
        XCTAssertEqual(VisionSlotFixtures.copies(of: main, prefix: VisionSlotNames.parkedPrefix,
                                                 in: levelDirectory).map { $0.1 }, [longLevel])
        XCTAssertEqual(VisionPlayPolicy.action(for: levelLaunch.app, storage: levelLaunch.storage),
                       VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))

        // No headroom: refused before any hold or shared call.
        let total: Int = VisionBounds.totalSecondsCap
        let refusing: [(InfiniteStats, Int)] = [
            (InfiniteStats(completed: cap, currentStreak: 0, bestStreak: 0, bestSeconds: 10, totalSeconds: 10), 5),
            (InfiniteStats(completed: 1, currentStreak: cap, bestStreak: cap, bestSeconds: 10, totalSeconds: 10), 5),
            (InfiniteStats(completed: 1, currentStreak: 0, bestStreak: 0, bestSeconds: 10,
                           totalSeconds: total - cap + 1), 5),
            (InfiniteStats(completed: 1, currentStreak: 0, bestStreak: 0, bestSeconds: 10, totalSeconds: 10), cap),
        ]
        for (stats, index) in refusing {
            let dir: URL = VisionTestSupport.temporaryDirectory()
            try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData(
                [Preset.easy: index], stats: [VisionSlotNames.bucketKey(Preset.easy): stats]),
                                         VisionSlotNames.infiniteFile, in: dir)
            let save: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, index))
            try VisionSlotFixtures.write(save, easyName, in: dir)
            let capped: VisionLaunch = VisionSlotFixtures.launch(dir)
            let before: [String: Data?] = VisionSlotFixtures.snapshot(dir)
            let (game, lease) = try VisionSlotFixtures.resume(capped, Preset.easy)
            XCTAssertEqual(capped.storage.completeInfinite(game, lease: lease, app: capped.app,
                                                           action: VisionCompletingAction.entry(cell: 72, digit: 9)),
                           VisionOutcomeResult.refused)
            XCTAssertFalse(game.isCompleted)
            XCTAssertTrue(VisionSlotFixtures.holds(of: easyName, in: dir).isEmpty)
            XCTAssertEqual(VisionSlotFixtures.snapshot(dir), before)
        }

        // Just inside: the completion retires and the counters reach the cap.
        let dir: URL = VisionTestSupport.temporaryDirectory()
        let inside: InfiniteStats = InfiniteStats(completed: cap - 1, currentStreak: cap - 1, bestStreak: cap - 1,
                                                  bestSeconds: 10, totalSeconds: total - cap)
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData(
            [Preset.easy: 5], stats: [VisionSlotNames.bucketKey(Preset.easy): inside]),
                                     VisionSlotNames.infiniteFile, in: dir)
        try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 5)), easyName,
                                     in: dir)
        let fits: VisionLaunch = VisionSlotFixtures.launch(dir)
        XCTAssertEqual(try runEasy(EasyAction.complete(VisionCompletingAction.entry(cell: 72, digit: 9)), fits),
                       VisionOutcomeResult.retired)
        let stats: InfiniteStats = fits.app.infinite.stats(mode: GameMode.classic,
                                                           difficulty: Difficulty.preset(Preset.easy))
        XCTAssertEqual(stats.completed, cap)
        XCTAssertEqual(stats.currentStreak, cap)
    }

    // MARK: - Classic level slot

    /// (25) A malformed classic main beside an existing quarantine, through launch and the first Start: the
    /// malformed bytes are parked, the existing `.unreadable` is never replaced, level 1 is published create-only.
    @MainActor
    func testMalformedClassicMainWithExistingQuarantineThroughFirstStart() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let garbage: Data = Data("{ not a save".utf8)
        let older: Data = Data("an older quarantine".utf8)
        try VisionSlotFixtures.write(garbage, main, in: directory)
        try VisionSlotFixtures.write(older, main + StoreMigration.unreadableSuffix, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertFalse(launch.storage.prepared.isFallback)
        XCTAssertEqual(VisionSlotFixtures.copies(of: main, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [garbage])
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        let levelOne: VisionLevelRef = VisionLevelRef(preset: Preset.easy, level: 1)
        XCTAssertEqual(store.playFromHub(launch.app), VisionPlayAction.start(levelOne))
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        _ = await session.loadTask?.value
        let game: GameModel = try XCTUnwrap(session.game)
        let published: Data = try XCTUnwrap(VisionSlotFixtures.read(main, in: directory))
        XCTAssertEqual(SaveCodec.decode(published)?.request, game.request)
        XCTAssertEqual(session.lease?.expected, published)
        XCTAssertEqual(VisionSlotFixtures.read(main + StoreMigration.unreadableSuffix, in: directory), older)
        XCTAssertEqual(VisionSlotFixtures.copies(of: main, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [garbage])
        XCTAssertNotNil(launch.app.progress.record(mode: GameMode.classic, preset: Preset.easy, level: 1),
                        "marked played under the progress guard")
        XCTAssertTrue(launch.app.history.log.records.isEmpty)
    }

    /// (26) A classic level save of a newer schema is parked with its bytes; the hub starts level 1.
    @MainActor
    func testFutureSchemaClassicMainIsParked() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let newer: Data = Data(#"{"schemaVersion":99,"request":{"mode":"classic","source":{"kind":"level","level":3}}}"#.utf8)
        try VisionSlotFixtures.write(newer, main, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertNil(VisionSlotFixtures.read(main, in: directory))
        XCTAssertEqual(VisionSlotFixtures.copies(of: main, prefix: VisionSlotNames.parkedPrefix,
                                                 in: directory).map { $0.1 }, [newer])
        XCTAssertNil(VisionSlotFixtures.read(main + StoreMigration.unreadableSuffix, in: directory))
        XCTAssertEqual(VisionPlayPolicy.action(for: launch.app, storage: launch.storage),
                       VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))
    }

    /// (27) An inherited level keeps its exact original (copied at launch) and its latest pre-completion bytes
    /// (moved out of the live name after the verified completion), through checkpoint and completion; then
    /// 「下一关」 is admitted into the vacant slot.
    @MainActor
    func testInheritedLevelKeepsOriginalAndLatestBytesThroughCompletion() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let original: Data = try SaveCodec.encode(VisionSlotFixtures.levelSave())
        try VisionSlotFixtures.write(original, main, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        XCTAssertEqual(VisionSlotFixtures.copies(of: main, prefix: VisionSlotNames.originalPrefix,
                                                 in: directory).map { $0.1 }, [original])
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertEqual(store.playFromHub(launch.app), VisionPlayAction.resume)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        session.setSceneActive(true)
        session.toggleNotes()
        XCTAssertTrue(session.checkpoint())
        session.toggleNotes()
        let latest: Data = try XCTUnwrap(VisionSlotFixtures.read(main, in: directory))
        XCTAssertEqual(session.lease?.expected, latest)
        session.tapCell(72)
        session.tapBead(9)
        XCTAssertEqual(session.game?.isCompleted, true)
        XCTAssertEqual(session.outcome, VisionOutcomeResult.retired)
        XCTAssertNil(VisionSlotFixtures.read(main, in: directory), "the live name is vacant")
        let archived: [Data] = VisionSlotFixtures.copies(of: main, prefix: VisionSlotNames.originalPrefix,
                                                         in: directory).map { $0.1 }
        XCTAssertTrue(archived.contains(original))
        XCTAssertTrue(archived.contains(latest))
        let progress: LevelProgress = try XCTUnwrap(LevelProgress.decode(
            XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory))))
        XCTAssertEqual(progress.record(mode: GameMode.classic, preset: Preset.easy, level: 3)?.completed, true)
        XCTAssertTrue(session.canPlayNext)
        XCTAssertTrue(store.playNext(app: launch.app, session: session))
        XCTAssertFalse(store.playNext(app: launch.app, session: session), "a second tap does nothing")
        let levelFour: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy,
                                                                 level: 4)
        XCTAssertEqual(launch.app.path, [Route.game(GameLaunch.generate(levelFour))])
        let next: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        _ = await next.loadTask?.value
        XCTAssertEqual(next.game?.request, levelFour)
        XCTAssertEqual(SaveCodec.decode(try XCTUnwrap(VisionSlotFixtures.read(main, in: directory)))?.request,
                       levelFour)
        store.boardClosed(app: launch.app)
    }

    /// (28) The verified copy of the level save cannot be made: the directory is not opened, and the first tap
    /// plays on the temporary store; the real directory stays byte for byte.
    @MainActor
    func testFailedMainArchiveFallsBackAndTheFirstTapLeavesTheRealStore() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.markMigrated(directory)
        try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.levelSave()), main, in: directory)
        let before: [String: Data?] = VisionSlotFixtures.snapshot(directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory, ops: VisionSlotFixtures.failingWrites)
        XCTAssertTrue(launch.storage.prepared.isFallback)
        launch.storage.ops = VisionFileOps.standard
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertEqual(store.playFromHub(launch.app),
                       VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        _ = await session.loadTask?.value
        XCTAssertNotNil(session.game)
        store.boardClosed(app: launch.app)
        XCTAssertEqual(VisionSlotFixtures.snapshot(directory), before)
    }

    /// (29) Another writer takes the level slot at the exclusive publication of a new level: no game, no shared
    /// slot write, no level marked played; the competing bytes stay.
    @MainActor
    func testLevelFirstSaveCollisionAtPublication() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.markMigrated(directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let competitor: Data = try SaveCodec.encode(VisionSlotFixtures.levelSave(elapsed: 1))
        let live: String = main
        var ops: VisionFileOps = VisionFileOps.standard
        ops.renameExclusive = { (source: URL, target: URL) throws -> Void in
            if source.lastPathComponent.hasPrefix(VisionSlotNames.stagingPrefix) && target.lastPathComponent == live {
                try competitor.write(to: target)
            }
            try VisionFileOps.renameExclusiveItem(source, target)
        }
        launch.storage.ops = ops
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        XCTAssertEqual(store.playFromHub(launch.app),
                       VisionPlayAction.start(VisionLevelRef(preset: Preset.easy, level: 1)))
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        _ = await session.loadTask?.value
        XCTAssertNil(session.game)
        XCTAssertTrue(launch.app.path.isEmpty)
        XCTAssertEqual(VisionSlotFixtures.read(main, in: directory), competitor)
        XCTAssertEqual(launch.storage.store.writeCounts[main] ?? 0, 0)
        XCTAssertNil(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory))
        XCTAssertFalse(VisionSlotFixtures.names(in: directory).contains(where: { (name: String) -> Bool in
            name.hasPrefix(VisionSlotNames.stagingPrefix)
        }))
    }

    // MARK: - Late replacements after attachment

    /// (32) A same-request replacement of each of the five live names after attachment, before a pause or a
    /// checkpoint: the replacement stays byte for byte, the session loses its write access, no later action saves.
    @MainActor
    func testSameRequestReplacementBeforePauseOrCheckpointOnEachLiveName() throws {
        for pauses in [true, false] {
            // The level slot, through the real session.
            let directory: URL = VisionTestSupport.temporaryDirectory()
            try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.levelSave()), main, in: directory)
            let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
            let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
            XCTAssertEqual(store.playFromHub(launch.app), VisionPlayAction.resume)
            let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
            session.setSceneActive(true)
            let replacement: Data = try SaveCodec.encode(VisionSlotFixtures.levelSave(elapsed: 5))
            try VisionSlotFixtures.write(replacement, main, in: directory)
            let writes: Int = launch.storage.store.writeCounts[main] ?? 0
            if pauses {
                session.setSceneActive(false)
            } else {
                XCTAssertFalse(session.checkpoint())
            }
            XCTAssertEqual(session.lease?.isWritable, false)
            XCTAssertEqual(session.game?.isClosed, true)
            XCTAssertTrue(launch.app.path.isEmpty, "the board goes back")
            session.toggleNotes()
            XCTAssertFalse(session.checkpoint())
            store.boardClosed(app: launch.app)
            XCTAssertEqual(VisionSlotFixtures.read(main, in: directory), replacement)
            XCTAssertEqual(launch.storage.store.writeCounts[main] ?? 0, writes)
            XCTAssertTrue(launch.storage.blockedNames.contains(main))

            // The four preset names, through the guard.
            for preset in Preset.allCases {
                let dir: URL = VisionTestSupport.temporaryDirectory()
                let name: String = VisionSlotNames.presetFileName(preset)
                try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.streamSave(preset, 1)), name, in: dir)
                let presetLaunch: VisionLaunch = VisionSlotFixtures.launch(dir)
                let (game, lease) = try VisionSlotFixtures.resume(presetLaunch, preset)
                let other: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(preset, 1, elapsed: 5))
                try VisionSlotFixtures.write(other, name, in: dir)
                let wrote: Bool = presetLaunch.storage.performWrite(lease, app: presetLaunch.app) { () -> Void in
                    if pauses {
                        game.pause()
                    } else {
                        game.save()
                    }
                }
                XCTAssertFalse(wrote, preset.rawValue)
                XCTAssertFalse(lease.isWritable)
                XCTAssertFalse(presetLaunch.storage.performWrite(lease, app: presetLaunch.app) { () -> Void in
                    game.save()
                })
                XCTAssertEqual(VisionSlotFixtures.read(name, in: dir), other, preset.rawValue)
                XCTAssertEqual(presetLaunch.storage.store.writeCounts[name] ?? 0, 0)
            }
        }
    }

    /// (33) A same-request replacement of the level slot before the winning move: the completion is refused before
    /// the shared mutation; no history, no progress, the replacement stays.
    @MainActor
    func testClassicCompletionAfterReplacementRefusesBeforeTheSharedMutation() throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.write(SaveCodec.encode(VisionSlotFixtures.levelSave()), main, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        launch.app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        let replacement: Data = try SaveCodec.encode(VisionSlotFixtures.levelSave(elapsed: 9))
        try VisionSlotFixtures.write(replacement, main, in: directory)
        session.tapCell(72)
        session.tapBead(9)
        XCTAssertEqual(session.game?.isCompleted, false)
        XCTAssertNil(session.outcome)
        XCTAssertFalse(session.canPlayNext)
        XCTAssertEqual(VisionSlotFixtures.read(main, in: directory), replacement)
        XCTAssertNil(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))
        XCTAssertNil(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory))
        XCTAssertTrue(launch.app.history.log.records.isEmpty)
        XCTAssertNil(launch.app.progress.record(mode: GameMode.classic, preset: Preset.easy, level: 3))
    }

    /// (37) A valid `progress.json` replaced between launch and a classic completion, and between Start and
    /// `markPlayed`: refused before the mutation, the replacement bytes stay, the gate closes.
    @MainActor
    func testProgressReplacementBeforeCompletionOrMarkPlayedRefuses() async throws {
        var seeded: LevelProgress = LevelProgress()
        seeded.markPlayed(mode: GameMode.classic, preset: Preset.easy, level: 3)
        var replaced: LevelProgress = seeded
        replaced.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 7, seconds: 90, hints: 0)
        let seededBytes: Data = try XCTUnwrap(seeded.encoded())
        let replacedBytes: Data = try XCTUnwrap(replaced.encoded())

        // Before the completion.
        let directory: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.write(seededBytes, VisionSlotNames.progressFile, in: directory)
        let level: Data = try SaveCodec.encode(VisionSlotFixtures.levelSave())
        try VisionSlotFixtures.write(level, main, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        launch.app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        try VisionSlotFixtures.write(replacedBytes, VisionSlotNames.progressFile, in: directory)
        session.tapCell(72)
        session.tapBead(9)
        XCTAssertEqual(session.game?.isCompleted, false)
        XCTAssertFalse(launch.storage.isOutcomeGateOpen)
        XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: directory), replacedBytes)
        XCTAssertEqual(VisionSlotFixtures.read(main, in: directory), level)
        XCTAssertNil(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))

        // Before `markPlayed` of a generated level.
        let fresh: URL = VisionTestSupport.temporaryDirectory()
        try VisionSlotFixtures.write(seededBytes, VisionSlotNames.progressFile, in: fresh)
        let second: VisionLaunch = VisionSlotFixtures.launch(fresh)
        let secondStore: VisionSessionStore = VisionSessionStore(storage: second.storage)
        let levelOne: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: 1)
        second.app.path = [Route.game(GameLaunch.generate(levelOne))]
        let generating: VisionGameSession = try XCTUnwrap(secondStore.attach(app: second.app))
        try VisionSlotFixtures.write(replacedBytes, VisionSlotNames.progressFile, in: fresh)
        _ = await generating.loadTask?.value
        XCTAssertNil(generating.game)
        XCTAssertTrue(second.app.path.isEmpty)
        XCTAssertFalse(second.storage.isOutcomeGateOpen)
        XCTAssertNil(VisionSlotFixtures.read(main, in: fresh))
        XCTAssertEqual(VisionSlotFixtures.read(VisionSlotNames.progressFile, in: fresh), replacedBytes)
    }
}
