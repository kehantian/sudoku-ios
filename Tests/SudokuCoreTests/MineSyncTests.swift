import XCTest
import Foundation
import SudokuCore

/// Minefield M5b (plan §6.3, §6.5, §7.1 `MineSyncTests`): the supported sync slots per mode (the `mine` level slot,
/// the minefield presets and custom parameter sets; never a killer custom on minefield, the regression of the old
/// `mode == .classic ? classic : killer` ternary), minefield saves, records and progress in sync documents, the
/// planner's level-slot rule for `mine`, the ended rule for a minefield level, the worst-case payload sizes with all
/// three modes, and the additive `SettingsData` fields. Sync document schema stays 1 (K-M9).
final class MineSyncTests: XCTestCase {

    // MARK: - Fixtures

    private let int32Max: Int = Int(Int32.max)

    /// A minefield save (the `MinePersistenceTests` N=1 board with marks, a wrong mark, a hint and undo entries).
    private func mineSave(_ source: SeedSource = .level(3), difficulty: Difficulty = .preset(.easy),
                          startedAt: Int? = 1_700_000_000, updatedAt: Int? = 1_700_000_500) -> SaveGame {
        let request = GenerationRequest(mode: .minefield, difficulty: difficulty, source: source)
        return SaveGame(request: request, baseSeed: 0x0123_4567_89AB_CDEF, state: MinePersistenceTests.playedState(),
                        elapsedSeconds: 312, noteMode: false, selectedCell: nil, assisted: false,
                        startedAt: startedAt, updatedAt: updatedAt)
    }

    /// The completed history row of `save`'s game.
    private func completedRow(_ save: SaveGame, endedAt: Int = 1_700_001_000) -> HistoryRecord {
        return HistoryRecord(seq: 0, outcome: .completed, request: save.request, baseSeedHex: save.baseSeedHex,
                             startedAt: save.startedAt, endedAt: endedAt, seconds: save.elapsedSeconds, mistakes: 0,
                             hints: 0, assisted: false, errorHints: true, newBest: false, streak: nil)
    }

    private func wire(_ save: SaveGame) -> SyncedSave {
        return SyncedSave(syncing: save, fallbackUpdatedAt: save.updatedAt ?? 0)
    }

    private func upload(_ plan: SyncPlan, _ key: String) -> SyncDocument? {
        return plan.uploads.first(where: { (u: SyncUpload) -> Bool in u.document.key == key })?.document
    }

    private func doc(_ content: SyncContent, tag text: String) throws -> SyncDocument {
        let payload = try XCTUnwrap(SyncDocuments.encode(content))
        return SyncDocument(key: content.key, payload: payload, schema: SyncDocuments.currentSchema,
                            tag: Data(text.utf8))
    }

    private func allMinefieldCustoms() -> [MinefieldCustom] {
        var result: [MinefieldCustom] = []
        for mines in MinefieldCustom.minesRange {
            for clues in MinefieldCustom.cluesRange(mines: mines) {
                for technique in MinefieldCustom.techniqueRange {
                    result.append(MinefieldCustom(mines: mines, clues: clues, maxTechnique: technique))
                }
            }
        }
        return result
    }

    private func infiniteSlot(_ mode: GameMode, _ difficulty: Difficulty) -> String {
        return SaveSlot.key(for: GenerationRequest(mode: mode, difficulty: difficulty, source: .infinite(1)))
    }

    // MARK: - Supported slots

    func testSupportedSlotsPerMode() {
        XCTAssertEqual(SyncDocuments.currentSchema, 1, "K-M9: no schema bump")
        XCTAssertTrue(SyncDocuments.isSupportedSlot(SaveSlot.main))
        XCTAssertTrue(SyncDocuments.isSupportedSlot(SaveSlot.mine))
        XCTAssertEqual(SyncDocuments.saveKey(slot: SaveSlot.mine), "save-mine")
        XCTAssertEqual(SyncDocuments.kind(of: "save-mine"), .save(slot: "mine"))

        for mode in GameMode.allCases {
            for preset in Preset.allCases {
                XCTAssertTrue(SyncDocuments.isSupportedSlot(infiniteSlot(mode, .preset(preset))),
                              "\(mode.rawValue)/\(preset.rawValue)")
            }
        }
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-minefield-easy"))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-minefield-expert"))

        // Every minefield custom parameter set (K-M12 ranges), and only on minefield.
        let customs = allMinefieldCustoms()
        // N=1: clues 12...40 (29), N=2: 14...44 (31), N=3: 16...44 (29); techniques 1...5.
        XCTAssertEqual(customs.count, (29 + 31 + 29) * 5)
        XCTAssertEqual(Set(customs.map { infiniteSlot(.minefield, .customMinefield($0)) }).count, customs.count)
        for custom in customs {
            let difficulty = Difficulty.customMinefield(custom)
            XCTAssertTrue(SyncDocuments.isSupportedSlot(infiniteSlot(.minefield, difficulty)), difficulty.key)
            XCTAssertFalse(SyncDocuments.isSupportedSlot(infiniteSlot(.classic, difficulty)), difficulty.key)
            XCTAssertFalse(SyncDocuments.isSupportedSlot(infiniteSlot(.killer, difficulty)), difficulty.key)
        }
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-minefield-custom-n1-c12-t1"))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-minefield-custom-n3-c44-t5"))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-minefield-custom-n2-c24-t3"))

        // Regression of the ternary: no killer (or classic) custom slot on minefield.
        for cageSize in KillerCustom.cageRange {
            for givens in KillerCustom.givensRange {
                let killer = Difficulty.customKiller(KillerCustom(maxCageSize: cageSize, givens: givens))
                XCTAssertFalse(SyncDocuments.isSupportedSlot(infiniteSlot(.minefield, killer)), killer.key)
                XCTAssertTrue(SyncDocuments.isSupportedSlot(infiniteSlot(.killer, killer)), killer.key)
            }
        }
        XCTAssertFalse(SyncDocuments.isSupportedSlot("inf-minefield-custom-m4-g0"))
        XCTAssertFalse(SyncDocuments.isSupportedSlot("inf-minefield-custom-c32-t3"))
        // Outside the K-M12 ranges.
        for key in ["inf-minefield-custom-n4-c20-t3", "inf-minefield-custom-n1-c41-t3", "inf-minefield-custom-n1-c11-t3",
                    "inf-minefield-custom-n2-c13-t3", "inf-minefield-custom-n2-c45-t3", "inf-minefield-custom-n3-c15-t3",
                    "inf-minefield-custom-n2-c24-t6", "inf-minefield-custom-n2-c24-t0", "inf-minefield-bogus",
                    "minefield", "mf-mine"] {
            XCTAssertFalse(SyncDocuments.isSupportedSlot(key), key)
        }

        // Classic and killer slots as before.
        for clues in ClassicCustom.cluesRange {
            for technique in ClassicCustom.techniqueRange {
                let classic = Difficulty.customClassic(ClassicCustom(clues: clues, maxTechnique: technique))
                XCTAssertTrue(SyncDocuments.isSupportedSlot(infiniteSlot(.classic, classic)), classic.key)
                XCTAssertFalse(SyncDocuments.isSupportedSlot(infiniteSlot(.killer, classic)), classic.key)
                XCTAssertFalse(SyncDocuments.isSupportedSlot(infiniteSlot(.minefield, classic)), classic.key)
            }
        }
    }

    // MARK: - Documents

    func testMinefieldSaveDocumentsRoundTrip() throws {
        let level = mineSave(.level(3))
        XCTAssertEqual(SaveSlot.key(for: level.request), SaveSlot.mine)
        let entry = wire(level)
        XCTAssertTrue(SyncDocuments.isValid(.save(slot: SaveSlot.mine, entry)))
        let payload = try XCTUnwrap(SyncDocuments.encode(.save(slot: SaveSlot.mine, entry)))
        XCTAssertEqual(SyncDocuments.decode(.save(slot: SaveSlot.mine), payload: payload),
                       .save(slot: SaveSlot.mine, entry))
        let document = SyncDocument(key: "save-mine", payload: payload, schema: 1, tag: nil)
        XCTAssertEqual(SyncDocuments.decode(document), .save(slot: SaveSlot.mine, entry))
        // The same save under the sudoku level slot belongs to another slot: refused both ways.
        XCTAssertFalse(SyncDocuments.isValid(.save(slot: SaveSlot.main, entry)))
        XCTAssertNil(SyncDocuments.encode(.save(slot: SaveSlot.main, entry)))
        XCTAssertNil(SyncDocuments.decode(.save(slot: SaveSlot.main), payload: payload))
        // A tombstone in the mine slot.
        XCTAssertTrue(SyncDocuments.isValid(.save(slot: SaveSlot.mine, SyncedSave.tombstone(at: 1_700_000_600))))

        // Infinite: preset and custom streams.
        let custom = Difficulty.customMinefield(MinefieldCustom(mines: 3, clues: 44, maxTechnique: 5))
        for difficulty in [Difficulty.preset(.hard), custom] {
            let save = mineSave(.infinite(123_456), difficulty: difficulty)
            let slot = SaveSlot.key(for: save.request)
            XCTAssertTrue(slot.hasPrefix("inf-minefield-"), slot)
            let infiniteEntry = wire(save)
            let data = try XCTUnwrap(SyncDocuments.encode(.save(slot: slot, infiniteEntry)), slot)
            XCTAssertEqual(SyncDocuments.decode(.save(slot: slot), payload: data), .save(slot: slot, infiniteEntry))
        }

        // A minefield save with a killer custom difficulty maps to an unsupported slot: never synced.
        let crossed = mineSave(.infinite(2), difficulty: .customKiller(KillerCustom()))
        let crossedSlot = SaveSlot.key(for: crossed.request)
        XCTAssertEqual(crossedSlot, "inf-minefield-custom-m4-g0")
        let crossedEntry = wire(crossed)
        XCTAssertFalse(SyncDocuments.isValid(.save(slot: crossedSlot, crossedEntry)))
        XCTAssertNil(SyncDocuments.encode(.save(slot: crossedSlot, crossedEntry)))
        let raw = try XCTUnwrap(crossedEntry.encoded())
        XCTAssertNil(SyncDocuments.decode(.save(slot: crossedSlot), payload: raw))
    }

    func testMinefieldProgressInfiniteAndHistoryDocumentsRoundTrip() throws {
        var progress = LevelProgress()
        progress.markCompleted(mode: .minefield, preset: .expert, level: 300, seconds: 600, hints: 1)
        progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 100, hints: 0)
        let progressData = try XCTUnwrap(SyncDocuments.encode(.progress(progress)))
        XCTAssertEqual(SyncDocuments.decode(.progress, payload: progressData), .progress(progress))
        XCTAssertTrue(String(decoding: progressData, as: UTF8.self).contains("minefield"))

        let custom = Difficulty.customMinefield(MinefieldCustom(mines: 1, clues: 30, maxTechnique: 2))
        var infinite = InfiniteProgress()
        infinite.cursors[InfiniteProgress.streamKey(mode: .minefield, difficulty: custom)] = 12
        infinite.cursors[InfiniteProgress.streamKey(mode: .minefield, difficulty: .preset(.easy))] = 3
        infinite.stats[InfiniteProgress.bucketKey(mode: .minefield, difficulty: custom)] =
            InfiniteStats(completed: 11, currentStreak: 2, bestStreak: 5, bestSeconds: 80, totalSeconds: 990,
                          streakAt: 1_700_000_000)
        let infiniteData = try XCTUnwrap(SyncDocuments.encode(.infinite(infinite)))
        XCTAssertEqual(SyncDocuments.decode(.infinite, payload: infiniteData), .infinite(infinite))

        let records: [HistoryRecord] = [completedRow(mineSave(.level(3)), endedAt: 1_700_001_000),
                                        completedRow(mineSave(.infinite(7), difficulty: custom),
                                                     endedAt: 1_700_002_000)]
        let historyData = try XCTUnwrap(SyncDocuments.encode(.history(records)))
        XCTAssertEqual(SyncDocuments.decode(.history, payload: historyData),
                       .history(SyncDocuments.canonicalHistory(records)))
    }

    /// Plan §12 T5 with all three modes (the sudoku-only versions are in `SyncDocumentsTests` and `SyncMergeTests`):
    /// every level of every mode completed, every infinite stream and bucket of every mode at its maximum, and 1,000
    /// history rows with the longest request (a minefield custom), each below the 700 KB cap and accepted.
    func testWorstCaseDocumentsWithMinefieldFitTheirCaps() throws {
        var progress = LevelProgress()
        for mode in GameMode.allCases {
            for preset in Preset.allCases {
                for level in 1...LevelCatalog.levelCount {
                    progress.markCompleted(mode: mode, preset: preset, level: level, seconds: 35_999, hints: 99)
                }
            }
        }
        let progressData = try XCTUnwrap(SyncDocuments.encode(.progress(progress)))
        XCTAssertLessThan(progressData.count, SyncDocuments.maxPayloadBytes, "progress \(progressData.count)")
        let localProgress = try XCTUnwrap(progress.encoded())
        XCTAssertLessThan(localProgress.count, SyncDocuments.maxPayloadBytes, "progress.json \(localProgress.count)")

        let request = GenerationRequest(mode: .minefield,
                                        difficulty: .customMinefield(MinefieldCustom(mines: 3, clues: 44,
                                                                                     maxTechnique: 5)),
                                        source: .infinite(123_456))
        var records: [HistoryRecord] = []
        for k in 0..<HistoryLog.maxRecords {
            records.append(HistoryRecord(seq: 0, outcome: .completed, request: request, baseSeedHex: "FFFFFFFFFFFFFFFF",
                                         startedAt: 1_700_000_000 + k, endedAt: 1_800_000_000 + k, seconds: 35_999,
                                         mistakes: 999, hints: 999, assisted: false, errorHints: false, newBest: false,
                                         streak: 12_345))
        }
        let historyData = try XCTUnwrap(SyncDocuments.encode(.history(records)))
        XCTAssertLessThan(historyData.count, SyncDocuments.maxPayloadBytes, "history \(historyData.count)")

        // Preserve the original size fixture's classic and killer custom cursor keys under every mode.
        // InfiniteProgress retains arbitrary string keys even when there is no corresponding save slot.
        var difficulties: [Difficulty] = Preset.allCases.map { Difficulty.preset($0) }
        for clues in ClassicCustom.cluesRange {
            for technique in ClassicCustom.techniqueRange {
                difficulties.append(.customClassic(ClassicCustom(clues: clues, maxTechnique: technique)))
            }
        }
        for cageSize in KillerCustom.cageRange {
            for givens in KillerCustom.givensRange {
                difficulties.append(.customKiller(KillerCustom(maxCageSize: cageSize, givens: givens)))
            }
        }
        let minefield = difficulties + allMinefieldCustoms().map { Difficulty.customMinefield($0) }
        let full = InfiniteStats(completed: int32Max, currentStreak: int32Max, bestStreak: int32Max,
                                 bestSeconds: int32Max, totalSeconds: int32Max, streakAt: SyncedSave.maxStamp)
        var infinite = InfiniteProgress()
        for mode in GameMode.allCases {
            let streams = mode == .minefield ? minefield : difficulties
            for difficulty in streams {
                infinite.cursors[InfiniteProgress.streamKey(mode: mode, difficulty: difficulty)] = int32Max
                infinite.stats[InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)] = full
            }
        }
        XCTAssertEqual(infinite.cursors.count, 3 * difficulties.count + 445)
        let infiniteData = try XCTUnwrap(SyncDocuments.encode(.infinite(infinite)))
        XCTAssertLessThan(infiniteData.count, SyncDocuments.maxPayloadBytes, "infinite \(infiniteData.count)")
        print("[size] three-mode worst case: progress \(progressData.count), history \(historyData.count), "
              + "infinite \(infiniteData.count) bytes")
    }

    // MARK: - Planner

    /// `mine` is a level slot (plan §6.3 `SyncPlanner`): it waits for `progress` and `history` like `main`, and not
    /// for `infinite`; a minefield infinite slot waits for `infinite` only.
    func testPlannerTreatsMineAsALevelSlot() throws {
        let level = mineSave(.level(3))
        let stream = mineSave(.infinite(4), updatedAt: 1_700_000_600)
        let streamSlot = SaveSlot.key(for: stream.request)
        XCTAssertEqual(streamSlot, "inf-minefield-easy")
        XCTAssertTrue(SaveSlot.isLevelSlot(SaveSlot.mine))
        XCTAssertFalse(SaveSlot.isLevelSlot(streamSlot))
        let local = SyncLocal(saves: [SaveSlot.mine: .value(level), streamSlot: .value(stream)])
        let garbage = Data("garbage".utf8)

        // Control: everything readable, both saves are live and uploaded.
        let control = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
        XCTAssertEqual(control.skipped, [:])
        let sentLevel = try XCTUnwrap(upload(control, "save-mine"))
        XCTAssertEqual(SyncDocuments.decode(sentLevel), .save(slot: SaveSlot.mine, wire(level)))
        XCTAssertNotNil(upload(control, "save-inf-minefield-easy"))

        for key in ["progress", "history"] {
            let bad = SyncDocument(key: key, payload: garbage, schema: 1, tag: Data("x".utf8))
            let plan = SyncPlanner.plan(local: local, server: [bad], pinnedSlots: [])
            XCTAssertEqual(plan.skipped[key], .unreadableServer, key)
            XCTAssertEqual(plan.skipped["save-mine"], .prerequisiteSkipped, key)
            XCTAssertNil(upload(plan, "save-mine"), key)
            XCTAssertNil(plan.skipped["save-inf-minefield-easy"], key)
            XCTAssertNotNil(upload(plan, "save-inf-minefield-easy"), key)
        }
        let unreadableHistory = SyncLocal(history: .unreadable, saves: local.saves)
        let localPlan = SyncPlanner.plan(local: unreadableHistory, server: [], pinnedSlots: [])
        XCTAssertEqual(localPlan.skipped["save-mine"], .prerequisiteSkipped)

        let badInfinite = SyncDocument(key: "infinite", payload: garbage, schema: 1, tag: Data("x".utf8))
        let plan = SyncPlanner.plan(local: local, server: [badInfinite], pinnedSlots: [])
        XCTAssertEqual(plan.skipped["infinite"], .unreadableServer)
        XCTAssertEqual(plan.skipped["save-inf-minefield-easy"], .prerequisiteSkipped)
        XCTAssertNil(plan.skipped["save-mine"])
        XCTAssertNotNil(upload(plan, "save-mine"))
    }

    /// The ended rule reads minefield progress and history like the sudoku ones: a completed minefield level save is
    /// retired; the sudoku slot is never touched by it.
    func testEndedMinefieldLevelSaveIsRetired() throws {
        let done = mineSave(.level(3))
        var progress = LevelProgress()
        progress.markCompleted(mode: .minefield, preset: .easy, level: 3, seconds: done.elapsedSeconds, hints: 0)
        let history: [HistoryRecord] = [completedRow(done)]
        let local = SyncLocal(progress: .value(progress), history: .value(history),
                              saves: [SaveSlot.mine: .value(done)])
        let server: [SyncDocument] = [try doc(.progress(progress), tag: "p"), try doc(.history(history), tag: "h")]
        let plan = SyncPlanner.plan(local: local, server: server, pinnedSlots: [])
        XCTAssertEqual(plan.retireSlots, [SaveSlot.mine])
        XCTAssertEqual(plan.backUpSlots, [SaveSlot.mine])
        XCTAssertEqual(plan.writeSaves, [:])
        XCTAssertNil(upload(plan, "save-main"))
        XCTAssertNil(upload(plan, "save-mine"))

        // The same level of classic completed does not end the minefield game.
        var classicOnly = LevelProgress()
        classicOnly.markCompleted(mode: .classic, preset: .easy, level: 3, seconds: 100, hints: 0)
        let live = SyncLocal(progress: .value(classicOnly), history: .value([]), saves: [SaveSlot.mine: .value(done)])
        let livePlan = SyncPlanner.plan(local: live, server: [], pinnedSlots: [])
        XCTAssertEqual(livePlan.retireSlots, [])
        XCTAssertNotNil(upload(livePlan, "save-mine"))

        // Isolate the mode check from the separate requirement for a matching history row.
        var wrongMode = live
        wrongMode.history = .value(history)
        let wrongModePlan = SyncPlanner.plan(local: wrongMode, server: [])
        XCTAssertEqual(wrongModePlan.retireSlots, [])
        XCTAssertNotNil(upload(wrongModePlan, "save-mine"))

        // Pinned: left alone.
        let pinned = SyncPlanner.plan(local: local, server: server, pinnedSlots: [SaveSlot.mine])
        XCTAssertEqual(pinned.retireSlots, [])
        XCTAssertNil(upload(pinned, "save-mine"))
    }

    // MARK: - Old documents unchanged

    /// Simulate a reader that does not recognize the mode of one record (plan §6.5).
    func testUnknownHistoryModeIsSkippedLocallyAndBlocksLevelSync() throws {
        let save = mineSave()
        let row = completedRow(save)
        var known = row
        known.request.mode = .classic
        let records = [known, row]
        let payload = try XCTUnwrap(SyncDocuments.encode(.history(records)))
        let text = String(decoding: payload, as: UTF8.self)
        let future = text.replacingOccurrences(of: #""mode":"minefield""#, with: #""mode":"future""#)
        XCTAssertNotEqual(text, future)

        let file = Data(#"{"records":\#(future),"schemaVersion":1}"#.utf8)
        let log = try XCTUnwrap(HistoryLog.decode(file))
        XCTAssertEqual(log.records, [known])
        XCTAssertEqual(log.droppedOnDecode, 1)

        let server = SyncDocument(key: "history", payload: Data(future.utf8), schema: 1, tag: nil)
        XCTAssertNil(SyncDocuments.decode(server))
        let local = SyncLocal(history: .value([known]), saves: [SaveSlot.mine: .value(save)])
        let plan = SyncPlanner.plan(local: local, server: [server])
        XCTAssertEqual(plan.skipped["history"], .unreadableServer)
        XCTAssertEqual(plan.skipped["save-mine"], .prerequisiteSkipped)
        XCTAssertNil(plan.history)
        XCTAssertNil(upload(plan, "history"))
        XCTAssertNil(upload(plan, "save-mine"))
    }

    /// A sudoku document set written before minefield existed decodes, validates and plans exactly as before.
    func testSudokuDocumentsAreUnchanged() throws {
        var progress = LevelProgress()
        progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 95, hints: 0)
        let literal = #"{"classic/easy/1":{"bestSeconds":95,"completed":true,"hints":0}}"#
        XCTAssertEqual(SyncDocuments.decode(.progress, payload: Data(literal.utf8)), .progress(progress))
        let reencoded = try XCTUnwrap(SyncDocuments.encode(.progress(progress)))
        XCTAssertEqual(SyncDocuments.decode(.progress, payload: reencoded), .progress(progress))
        let infiniteLiteral = #"{"cursors":{"killer/custom-m4-g0":3},"schemaVersion":1,"stats":{}}"#
        var infinite = InfiniteProgress()
        infinite.cursors["killer/custom-m4-g0"] = 3
        XCTAssertEqual(SyncDocuments.decode(.infinite, payload: Data(infiniteLiteral.utf8)), .infinite(infinite))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-killer-custom-m4-g0"))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-classic-custom-c32-t3"))

        // Matching local values must leave both legacy documents untouched.
        let local = SyncLocal(progress: .value(progress), infinite: .value(infinite))
        let server = [
            SyncDocument(key: "progress", payload: Data(literal.utf8), schema: 1, tag: nil),
            SyncDocument(key: "infinite", payload: Data(infiniteLiteral.utf8), schema: 1, tag: nil)
        ]
        XCTAssertEqual(SyncPlanner.plan(local: local, server: server), SyncPlan())
    }

    // MARK: - Settings

    func testSettingsMinefieldFieldsAreAdditive() throws {
        XCTAssertEqual(SettingsData.currentVersion, 2, "K-M9: no schema bump")
        XCTAssertEqual(SettingsData.defaults.minefieldCustom, MinefieldCustom())
        XCTAssertFalse(SettingsData.defaults.minefieldIntroSeen)

        // A file written before M5b: every old field as before, the new ones at their defaults.
        let before = #"{"appearance":"dark","classicCustom":{"clues":30,"maxTechnique":5},"haptics":false,"highlightErrors":true,"iCloudSync":false,"idleHint":false,"killerCustom":{"givens":4,"maxCageSize":3},"lastMode":"killer","schemaVersion":2,"showTimer":true}"#
        let old = try XCTUnwrap(SettingsData.decode(Data(before.utf8)))
        let expected = SettingsData(schemaVersion: 2, highlightErrors: true, lastMode: .killer,
                                    classicCustom: ClassicCustom(clues: 30, maxTechnique: 5),
                                    killerCustom: KillerCustom(maxCageSize: 3, givens: 4),
                                    showTimer: true, haptics: false, appearance: .dark, idleHint: false,
                                    iCloudSync: false)
        XCTAssertEqual(old, expected)
        XCTAssertEqual(old.minefieldCustom, MinefieldCustom())
        XCTAssertFalse(old.minefieldIntroSeen)

        // Round trip with the new fields and lastMode = minefield.
        let custom = MinefieldCustom(mines: 3, clues: 30, maxTechnique: 5)
        let settings = SettingsData(lastMode: .minefield, minefieldCustom: custom, minefieldIntroSeen: true)
        let data = try XCTUnwrap(settings.encoded())
        XCTAssertEqual(SettingsData.decode(data), settings)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["lastMode"] as? String, "minefield")
        XCTAssertEqual(root["minefieldIntroSeen"] as? Bool, true)
        let customObject = try XCTUnwrap(root["minefieldCustom"] as? [String: Any])
        XCTAssertEqual(customObject["mines"] as? Int, 3)
        XCTAssertEqual(customObject["clues"] as? Int, 30)
        XCTAssertEqual(customObject["maxTechnique"] as? Int, 5)
        XCTAssertEqual(root["schemaVersion"] as? Int, 2)
        // The old keys are still written.
        for key in ["highlightErrors", "lastMode", "classicCustom", "killerCustom", "idleHint", "iCloudSync"] {
            XCTAssertNotNil(root[key], key)
        }

        // Unreadable values take their defaults and never discard the other fields.
        let bad = #"{"haptics":false,"minefieldCustom":"x","minefieldIntroSeen":"yes"}"#
        let decodedBad = try XCTUnwrap(SettingsData.decode(Data(bad.utf8)))
        XCTAssertEqual(decodedBad.minefieldCustom, MinefieldCustom())
        XCTAssertFalse(decodedBad.minefieldIntroSeen)
        XCTAssertFalse(decodedBad.haptics)

        // An unknown mode (what an older build sees in place of "minefield") falls back to classic.
        let future = try XCTUnwrap(SettingsData.decode(Data(#"{"lastMode":"future","haptics":false}"#.utf8)))
        XCTAssertEqual(future.lastMode, .classic)
        XCTAssertFalse(future.haptics)
        let minefield = try XCTUnwrap(SettingsData.decode(Data(#"{"lastMode":"minefield"}"#.utf8)))
        XCTAssertEqual(minefield.lastMode, .minefield)
    }
}
