import XCTest
import SudokuCore

/// Y2 redesign, slice Y2a: the document codec (keys, strict decode, §6 ranges, byte caps; plan §12 T2 decode half
/// and T5), the 4-field `SyncState`, and the `InMemorySyncStore` seam.
final class SyncDocumentsTests: XCTestCase {

    // MARK: - Fixtures

    private let easy: Difficulty = Difficulty.preset(Preset.easy)
    private let int32Max: Int = Int(Int32.max)

    private func save(source: SeedSource = .level(3), updatedAt: Int? = 1_700_000_500) -> SaveGame {
        let p = SamplePuzzles.classicFixture
        var s = GameState(puzzle: p)
        var empties: [Int] = []
        for i in 0..<81 where p.givens[i] == 0 { empties.append(i) }
        _ = s.toggleNote(3, at: empties[0])
        _ = s.setValue(p.solution[empties[1]], at: empties[1], countMistake: true)
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: source)
        return SaveGame(request: request, baseSeed: 0x0123_4567_89AB_CDEF, state: s, elapsedSeconds: 312,
                        noteMode: false, selectedCell: nil, assisted: false, startedAt: 1_700_000_000,
                        updatedAt: updatedAt)
    }

    private func record(endedAt: Int = 1_700_000_312, source: SeedSource = .level(3),
                        seconds: Int = 312, streak: Int? = nil) -> HistoryRecord {
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: source)
        return HistoryRecord(seq: 0, outcome: .completed, request: request, baseSeedHex: "0123456789ABCDEF",
                             startedAt: 1_700_000_000, endedAt: endedAt, seconds: seconds, mistakes: 1, hints: 0,
                             assisted: false, errorHints: true, newBest: true, streak: streak)
    }

    private func progress() -> LevelProgress {
        var p = LevelProgress()
        p.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 95, hints: 0)
        p.markCompleted(mode: .killer, preset: .hard, level: 7, seconds: 640, hints: 2)
        return p
    }

    private func infinite() -> InfiniteProgress {
        var p = InfiniteProgress()
        p.recordCompleted(mode: .classic, difficulty: easy, index: 1, seconds: 300, assisted: false, now: 1_000)
        p.recordSkipped(mode: .killer, difficulty: .customKiller(KillerCustom(maxCageSize: 4, givens: 0)), index: 4)
        return p
    }

    /// Sorted-keys JSON straight from the encoder, bypassing the codec's checks (what a careless writer might send).
    private func rawJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private func replacing(_ data: Data, _ old: String, with new: String) throws -> Data {
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains(old), "fixture does not contain \(old)")
        return Data(text.replacingOccurrences(of: old, with: new).utf8)
    }

    /// A save whose undo stack holds `entries` entries of `changesPerEntry` changes, each with the longest JSON form.
    /// Built through the JSON, as `undoStack` has no setter (same fixture as `SyncMergeTests`).
    private func heavySave(mode: GameMode, entries: Int, changesPerEntry: Int) throws -> SaveGame {
        let puzzle: Puzzle = mode == .killer ? SamplePuzzles.killerFixture : SamplePuzzles.classicFixture
        var state = GameState(puzzle: puzzle)
        for i in 0..<81 {
            state.setNotes(Board.allDigits, at: i)
        }
        let request = GenerationRequest(mode: mode, difficulty: .preset(.expert), source: .infinite(123_456))
        let light = SaveGame(request: request, baseSeed: UInt64.max, state: state, elapsedSeconds: 86_399,
                             noteMode: true, selectedCell: 80, assisted: true, startedAt: 1_700_000_000,
                             updatedAt: 1_700_086_399)
        let lightData = try SaveCodec.encode(light)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: lightData) as? [String: Any])
        var stateObject = try XCTUnwrap(root["state"] as? [String: Any])
        var changes: [[String: Any]] = []
        for k in 0..<changesPerEntry {
            changes.append(["index": 10 + (k % 71), "oldValue": 9, "oldNotes": 511])
        }
        let entry: [String: Any] = ["changes": changes]
        stateObject["undoStack"] = [[String: Any]](repeating: entry, count: entries)
        root["state"] = stateObject
        let heavyData = try JSONSerialization.data(withJSONObject: root)
        let heavy = try XCTUnwrap(SaveCodec.decode(heavyData))
        XCTAssertEqual(heavy.state.undoStack.count, entries)
        return heavy
    }

    /// `encode`, then `decode` of a document with that payload; the value comes back unchanged.
    private func assertRoundTrip(_ content: SyncContent, file: StaticString = #filePath, line: UInt = #line) throws {
        let payload = try XCTUnwrap(SyncDocuments.encode(content), file: file, line: line)
        let document = SyncDocument(key: content.key, payload: payload, schema: SyncDocuments.currentSchema)
        let decoded = try XCTUnwrap(SyncDocuments.decode(document), file: file, line: line)
        XCTAssertEqual(decoded, content, file: file, line: line)
        // Wire idempotence: this build's encoding of what it decoded is the same bytes.
        XCTAssertEqual(SyncDocuments.encode(decoded), payload, file: file, line: line)
    }

    // MARK: - Keys

    func testKeys() {
        XCTAssertEqual(SyncDocuments.kind(of: "progress"), .progress)
        XCTAssertEqual(SyncDocuments.kind(of: "infinite"), .infinite)
        XCTAssertEqual(SyncDocuments.kind(of: "history"), .history)
        XCTAssertEqual(SyncDocuments.kind(of: "save-main"), .save(slot: "main"))
        XCTAssertEqual(SyncDocuments.kind(of: "save-inf-classic-easy"), .save(slot: "inf-classic-easy"))
        // Unknown types (including the old per-mode and per-month keys) are left alone.
        XCTAssertNil(SyncDocuments.kind(of: "progress-classic-easy"))
        XCTAssertNil(SyncDocuments.kind(of: "history-202612"))
        XCTAssertNil(SyncDocuments.kind(of: "settings"))
        XCTAssertNil(SyncDocuments.kind(of: ""))

        for kind: SyncDocumentKind in [.progress, .infinite, .history, .save(slot: "main")] {
            XCTAssertEqual(SyncDocuments.kind(of: SyncDocuments.key(of: kind)), kind)
        }
        XCTAssertEqual(SyncDocuments.saveKey(slot: SaveSlot.main), "save-main")
        XCTAssertEqual(SyncContent.save(slot: "main", SyncedSave.tombstone(at: 5)).key, "save-main")

        XCTAssertTrue(SyncDocuments.isSupportedSlot(SaveSlot.main))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-classic-expert"))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-classic-custom-c50-t7"))
        XCTAssertTrue(SyncDocuments.isSupportedSlot("inf-killer-custom-m5-g20"))
        XCTAssertFalse(SyncDocuments.isSupportedSlot("inf-classic-custom-c51-t7"))
        XCTAssertFalse(SyncDocuments.isSupportedSlot("inf-killer-custom-c32-t3"))
        XCTAssertFalse(SyncDocuments.isSupportedSlot("bogus"))

        XCTAssertEqual(SyncDocuments.maxBytes(of: .save(slot: "main")), SyncedSave.maxEncodedBytes)
        XCTAssertEqual(SyncDocuments.maxBytes(of: .history), SyncDocuments.maxPayloadBytes)
    }

    // MARK: - Round trips and wire idempotence (T5)

    func testEveryKindRoundTrips() throws {
        try assertRoundTrip(.progress(progress()))
        try assertRoundTrip(.progress(LevelProgress()))
        try assertRoundTrip(.infinite(infinite()))
        try assertRoundTrip(.infinite(InfiniteProgress()))
        try assertRoundTrip(.history(SyncDocuments.canonicalHistory([record(endedAt: 20), record(endedAt: 10)])))
        try assertRoundTrip(.history([]))
        let live = SyncedSave(syncing: save(), fallbackUpdatedAt: 0)
        try assertRoundTrip(.save(slot: SaveSlot.main, live))
        try assertRoundTrip(.save(slot: SaveSlot.main, SyncedSave.tombstone(at: 1_700_000_900)))
        let infiniteSave = save(source: .infinite(int32Max))
        let slot = SaveSlot.key(for: infiniteSave.request)
        try assertRoundTrip(.save(slot: slot, SyncedSave(syncing: infiniteSave, fallbackUpdatedAt: 0)))
    }

    func testProgressPayloadIsTheProgressFileShape() throws {
        let p = progress()
        XCTAssertEqual(SyncDocuments.encode(.progress(p)), p.encoded())
    }

    func testHistoryIsEncodedInItsCanonicalForm() throws {
        var a = record(endedAt: 30)
        a.seq = 7
        var b = record(endedAt: 10)
        b.seq = 2
        let c = record(endedAt: 20, seconds: 99)
        let payload = try XCTUnwrap(SyncDocuments.encode(.history([a, b, c, a])))
        guard case .history(let decoded)? = SyncDocuments.decode(.history, payload: payload) else {
            return XCTFail("history does not decode")
        }
        XCTAssertEqual(decoded.map(\.endedAt), [10, 20, 30])
        XCTAssertEqual(decoded.map(\.seq), [0, 0, 0])
        XCTAssertEqual(decoded, SyncDocuments.canonicalHistory([b, c, a]))

        // Any order and any seq in a payload decode to the canonical form; the bytes this build writes are fixed.
        let shuffled = try rawJSON([a, c, b])
        guard case .history(let fromShuffled)? = SyncDocuments.decode(.history, payload: shuffled) else {
            return XCTFail("shuffled history does not decode")
        }
        XCTAssertEqual(fromShuffled, decoded)
        XCTAssertEqual(SyncDocuments.encode(.history(fromShuffled)), payload)

        // More than the cap: encode keeps the newest `HistoryLog.maxRecords`.
        var many: [HistoryRecord] = []
        for k in 0...HistoryLog.maxRecords {
            many.append(record(endedAt: 1_000 + k))
        }
        let capped = try XCTUnwrap(SyncDocuments.encode(.history(many)))
        guard case .history(let kept)? = SyncDocuments.decode(.history, payload: capped) else {
            return XCTFail("capped history does not decode")
        }
        XCTAssertEqual(kept.count, HistoryLog.maxRecords)
        XCTAssertEqual(kept.first?.endedAt, 1_001)
    }

    /// Plan §5 blocker 3: wire(wire(x)) == wire(x) byte for byte, otherwise two devices would upload at each other.
    func testWireIsIdempotentByteForByte() throws {
        let heavyClassic = try heavySave(mode: .classic, entries: GameState.undoLimit, changesPerEntry: 25)
        // Undo entries that touch all 81 cells: `SyncedSave(syncing:)` halves the kept entries until the copy fits.
        let heavyKiller = try heavySave(mode: .killer, entries: GameState.undoLimit, changesPerEntry: 81)
        let cases: [SaveGame] = [save(), save(updatedAt: nil), heavyClassic, heavyKiller]
        for local in cases {
            let wire = SyncedSave(syncing: local, fallbackUpdatedAt: 1_234)
            let wireSave = try XCTUnwrap(wire.save)
            let again = SyncedSave(syncing: wireSave, fallbackUpdatedAt: 9_999)
            let bytes = try XCTUnwrap(wire.encoded())
            XCTAssertEqual(try XCTUnwrap(again.encoded()), bytes)
            XCTAssertEqual(again, wire)
            XCTAssertEqual(wire.updatedAt, local.updatedAt ?? 1_234)

            // T5: at most 100 undo entries and within the cap, so the codec takes it.
            XCTAssertLessThanOrEqual(wireSave.state.undoStack.count, SyncedSave.undoLimit)
            XCTAssertLessThanOrEqual(bytes.count, SyncedSave.maxEncodedBytes)
            let slot = SaveSlot.key(for: local.request)
            let payload = try XCTUnwrap(SyncDocuments.encode(.save(slot: slot, wire)))
            XCTAssertEqual(payload, bytes)

            // Through the server and back: decoded, re-derived, the same bytes.
            guard case .save(_, let decoded)? = SyncDocuments.decode(.save(slot: slot), payload: payload),
                  let decodedSave = decoded.save else {
                return XCTFail("save does not decode")
            }
            XCTAssertEqual(decoded, wire)
            let rederived = SyncedSave(syncing: decodedSave, fallbackUpdatedAt: 0)
            XCTAssertEqual(SyncDocuments.encode(.save(slot: slot, rederived)), payload)
        }
    }

    // MARK: - Strict decode (T2, decode half)

    func testNewerOrInvalidSchemaIsUnreadable() throws {
        let payload = try XCTUnwrap(SyncDocuments.encode(.progress(progress())))
        XCTAssertNotNil(SyncDocuments.decode(SyncDocument(key: "progress", payload: payload, schema: 1)))
        XCTAssertNil(SyncDocuments.decode(SyncDocument(key: "progress", payload: payload,
                                                       schema: SyncDocuments.currentSchema + 1)))
        XCTAssertNil(SyncDocuments.decode(SyncDocument(key: "progress", payload: payload, schema: 0)))
        // An unknown key is not a document this build reads.
        XCTAssertNil(SyncDocuments.decode(SyncDocument(key: "progress-classic-easy", payload: payload, schema: 1)))
    }

    func testGarbageIsUnreadable() {
        let garbage = Data("not json".utf8)
        for kind: SyncDocumentKind in [.progress, .infinite, .history, .save(slot: "main")] {
            XCTAssertNil(SyncDocuments.decode(kind, payload: garbage), "\(kind)")
            XCTAssertNil(SyncDocuments.decode(kind, payload: Data()), "\(kind)")
        }
        XCTAssertNil(SyncDocuments.decode(.progress, payload: Data("[]".utf8)))
        XCTAssertNil(SyncDocuments.decode(.history, payload: Data("{}".utf8)))
        XCTAssertNil(SyncDocuments.decode(.infinite, payload: Data("[]".utf8)))
        // The history *file* shape is not the history document.
        let file = HistoryLog(records: [record()]).encoded() ?? Data()
        XCTAssertNil(SyncDocuments.decode(.history, payload: file))
        // A save envelope needs an explicit `save` (null for an empty slot).
        XCTAssertNil(SyncDocuments.decode(.save(slot: "main"), payload: Data(#"{"updatedAt":5}"#.utf8)))
        XCTAssertEqual(SyncDocuments.decode(.save(slot: "main"), payload: Data(#"{"save":null,"updatedAt":5}"#.utf8)),
                       .save(slot: "main", SyncedSave.tombstone(at: 5)))
    }

    func testOneBadRecordMakesTheDocumentUnreadable() throws {
        // Progress: every field is required (the local reader would default the missing `hints`).
        let progressMissing = Data(#"{"classic/easy/1":{"bestSeconds":95,"completed":true,"hints":0},"classic/easy/2":{"bestSeconds":30,"completed":true}}"#.utf8)
        XCTAssertNotNil(LevelProgress.decode(progressMissing))
        XCTAssertNil(SyncDocuments.decode(.progress, payload: progressMissing))
        let progressWrongType = Data(#"{"classic/easy/1":{"bestSeconds":"95","completed":true,"hints":0}}"#.utf8)
        XCTAssertNil(SyncDocuments.decode(.progress, payload: progressWrongType))

        // Infinite: a bad stamp, a missing field or a missing map is unreadable (the local reader tolerates all).
        let badStamp = Data(#"{"cursors":{"classic/easy":2},"schemaVersion":1,"stats":{"classic/easy":{"bestSeconds":300,"bestStreak":1,"completed":1,"currentStreak":1,"streakAt":"soon","totalSeconds":300}}}"#.utf8)
        XCTAssertNotNil(InfiniteProgress.decode(badStamp))
        XCTAssertNil(SyncDocuments.decode(.infinite, payload: badStamp))
        let missingField = Data(#"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":{"bestSeconds":300,"bestStreak":1,"completed":1,"totalSeconds":300}}}"#.utf8)
        XCTAssertNil(SyncDocuments.decode(.infinite, payload: missingField))
        let missingCursors = Data(#"{"schemaVersion":1,"stats":{}}"#.utf8)
        XCTAssertNil(SyncDocuments.decode(.infinite, payload: missingCursors))
        let badCursor = Data(#"{"cursors":{"classic/easy":"two"},"schemaVersion":1,"stats":{}}"#.utf8)
        XCTAssertNil(SyncDocuments.decode(.infinite, payload: badCursor))
        let newerInfinite = Data(#"{"cursors":{},"schemaVersion":2,"stats":{}}"#.utf8)
        XCTAssertNil(SyncDocuments.decode(.infinite, payload: newerInfinite))
        // Without a stamp is fine (streakAt is optional in the file).
        let unstamped = Data(#"{"cursors":{"classic/easy":2},"schemaVersion":1,"stats":{"classic/easy":{"bestSeconds":300,"bestStreak":1,"completed":1,"currentStreak":1,"totalSeconds":300}}}"#.utf8)
        XCTAssertNotNil(SyncDocuments.decode(.infinite, payload: unstamped))

        // History: one record of two with a number written as a string, or with an unknown outcome.
        let good = try rawJSON([record(endedAt: 10), record(endedAt: 20, seconds: 77)])
        XCTAssertNotNil(SyncDocuments.decode(.history, payload: good))
        let badNumber = try replacing(good, #""seconds":77,"#, with: #""seconds":"77","#)
        XCTAssertNil(SyncDocuments.decode(.history, payload: badNumber))
        let badOutcome = try replacing(try rawJSON([record(endedAt: 10)]), #""outcome":"completed""#,
                                       with: #""outcome":"won""#)
        XCTAssertNil(SyncDocuments.decode(.history, payload: badOutcome))

        // Save: an invalid board.
        let wire = SyncedSave(syncing: save(), fallbackUpdatedAt: 0)
        let wirePayload = try XCTUnwrap(wire.encoded())
        let badSave = try replacing(wirePayload, #""elapsedSeconds":312"#, with: #""elapsedSeconds":-1"#)
        XCTAssertNil(SyncDocuments.decode(.save(slot: "main"), payload: badSave))
    }

    func testHistoryWithRepeatedIDsOrAboveTheCapIsUnreadable() throws {
        let one = record(endedAt: 10)
        var sameID = one
        sameID.hints = 3                                   // outside the id: same game, different fields
        XCTAssertEqual(one.syncID, sameID.syncID)
        XCTAssertNil(SyncDocuments.decode(.history, payload: try rawJSON([one, sameID])))
        XCTAssertNil(SyncDocuments.decode(.history, payload: try rawJSON([one, one])))

        var full: [HistoryRecord] = []
        for k in 0..<HistoryLog.maxRecords {
            full.append(record(endedAt: 1_000 + k))
        }
        XCTAssertNotNil(SyncDocuments.decode(.history, payload: try rawJSON(full)))
        full.append(record(endedAt: 999_999))
        XCTAssertNil(SyncDocuments.decode(.history, payload: try rawJSON(full)))
    }

    func testUnknownSlotAndSlotMismatchAreUnreadable() throws {
        let levelWire = SyncedSave(syncing: save(), fallbackUpdatedAt: 0)
        let payload = try XCTUnwrap(levelWire.encoded())
        XCTAssertNotNil(SyncDocuments.decode(SyncDocument(key: "save-main", payload: payload, schema: 1)))
        // A level save under an infinite slot's key.
        XCTAssertNil(SyncDocuments.decode(SyncDocument(key: "save-inf-classic-easy", payload: payload, schema: 1)))
        XCTAssertNil(SyncDocuments.encode(.save(slot: "inf-classic-easy", levelWire)))
        // An infinite save under another stream's key.
        let infiniteWire = SyncedSave(syncing: save(source: .infinite(4)), fallbackUpdatedAt: 0)
        let infinitePayload = try XCTUnwrap(infiniteWire.encoded())
        XCTAssertNotNil(SyncDocuments.decode(.save(slot: "inf-classic-easy"), payload: infinitePayload))
        XCTAssertNil(SyncDocuments.decode(.save(slot: "inf-classic-hard"), payload: infinitePayload))
        XCTAssertNil(SyncDocuments.decode(.save(slot: "main"), payload: infinitePayload))
        // A slot this build does not know, even for an empty slot.
        let empty = Data(#"{"save":null,"updatedAt":5}"#.utf8)
        XCTAssertNil(SyncDocuments.decode(SyncDocument(key: "save-bogus", payload: empty, schema: 1)))
        XCTAssertNil(SyncDocuments.decode(SyncDocument(key: "save-", payload: empty, schema: 1)))
        XCTAssertNil(SyncDocuments.encode(.save(slot: "bogus", SyncedSave.tombstone(at: 5))))
    }

    // MARK: - §6 ranges: unreadable on the server, invalid locally

    /// Each value is out of range: its raw JSON does not decode, and the codec refuses to encode it.
    private func assertOutOfRange(_ content: SyncContent, raw: Data, _ message: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(SyncDocuments.isValid(content), message, file: file, line: line)
        XCTAssertNil(SyncDocuments.encode(content), message, file: file, line: line)
        XCTAssertNil(SyncDocuments.decode(content.kind, payload: raw), message, file: file, line: line)
    }

    func testProgressRanges() throws {
        for (bestSeconds, hints) in [(-1, 0), (int32Max + 1, 0), (95, -1), (95, int32Max + 1)] {
            let p = LevelProgress(records: ["classic/easy/1": LevelRecord(completed: true, bestSeconds: bestSeconds,
                                                                           hints: hints)])
            assertOutOfRange(.progress(p), raw: try XCTUnwrap(p.encoded()), "progress \(bestSeconds) \(hints)")
        }
        let edge = LevelProgress(records: ["classic/easy/1": LevelRecord(completed: true, bestSeconds: int32Max,
                                                                          hints: int32Max)])
        try assertRoundTrip(.progress(edge))
    }

    func testInfiniteRanges() throws {
        let base = infinite()
        var cases: [(InfiniteProgress, String)] = []
        for cursor in [0, -3, int32Max + 1] {
            var p = base
            p.cursors["classic/easy"] = cursor
            cases.append((p, "cursor \(cursor)"))
        }
        let statsCases: [(InfiniteStats, String)] = [
            (InfiniteStats(completed: -1), "completed"),
            (InfiniteStats(currentStreak: int32Max + 1), "currentStreak"),
            (InfiniteStats(bestStreak: -1), "bestStreak"),
            (InfiniteStats(bestSeconds: int32Max + 1), "bestSeconds"),
            (InfiniteStats(totalSeconds: int32Max + 1), "totalSeconds"),
            (InfiniteStats(streakAt: -1), "streakAt -1"),
            (InfiniteStats(streakAt: SyncedSave.maxStamp + 1), "streakAt max+1"),
        ]
        for (stats, name) in statsCases {
            var p = base
            p.stats["classic/easy"] = stats
            cases.append((p, name))
        }
        for (p, name) in cases {
            assertOutOfRange(.infinite(p), raw: try XCTUnwrap(p.encoded()), name)
        }
        // A local file of another schema version is not uploaded.
        var older = base
        older.schemaVersion = 0
        XCTAssertNil(SyncDocuments.encode(.infinite(older)))

        var edge = base
        edge.cursors["classic/easy"] = int32Max
        edge.stats["classic/easy"] = InfiniteStats(completed: int32Max, currentStreak: int32Max, bestStreak: int32Max,
                                                   bestSeconds: int32Max, totalSeconds: int32Max,
                                                   streakAt: SyncedSave.maxStamp)
        try assertRoundTrip(.infinite(edge))
    }

    func testHistoryRanges() throws {
        var cases: [(HistoryRecord, String)] = [
            (record(endedAt: -1), "endedAt -1"),
            (record(endedAt: SyncedSave.maxStamp + 1), "endedAt max+1"),
            (record(seconds: int32Max + 1), "seconds"),
            (record(streak: -1), "streak"),
            // Review-2 #6: the index inside the request is bounded like cursors and saves.
            (record(source: .infinite(0)), "infinite index 0"),
            (record(source: .infinite(int32Max + 1)), "infinite index above Int32.max"),
            (record(source: .level(0)), "level 0"),
        ]
        var started = record()
        started.startedAt = SyncedSave.maxStamp + 1
        cases.append((started, "startedAt"))
        var mistakes = record()
        mistakes.mistakes = -1
        cases.append((mistakes, "mistakes"))
        var hints = record()
        hints.hints = int32Max + 1
        cases.append((hints, "hints"))
        for (bad, name) in cases {
            let list = [record(endedAt: 5), bad]
            assertOutOfRange(.history(list), raw: try rawJSON(list), name)
        }
        try assertRoundTrip(.history([record(endedAt: SyncedSave.maxStamp, source: .infinite(int32Max),
                                             seconds: int32Max, streak: int32Max)]))
        try assertRoundTrip(.history([record(endedAt: 0, source: .random(UInt64.max))]))
    }

    func testSaveRanges() throws {
        let stamp = 1_700_000_500
        var elapsed = save(updatedAt: stamp)
        elapsed.elapsedSeconds = int32Max + 1
        var startedEarly = save(updatedAt: stamp)
        startedEarly.startedAt = -1
        var startedLate = save(updatedAt: stamp)
        startedLate.startedAt = SyncedSave.maxStamp + 1
        let late = SyncedSave.maxStamp + 1
        let cases: [(SyncedSave, String)] = [
            (SyncedSave(updatedAt: stamp, save: elapsed), "elapsedSeconds"),
            (SyncedSave(updatedAt: stamp, save: startedEarly), "startedAt -1"),
            (SyncedSave(updatedAt: stamp, save: startedLate), "startedAt max+1"),
            (SyncedSave(updatedAt: stamp, save: save(source: .infinite(int32Max + 1), updatedAt: stamp)), "infinite index"),
            (SyncedSave(updatedAt: stamp, save: save(source: .level(0), updatedAt: stamp)), "level 0"),
            (SyncedSave(updatedAt: late, save: save(updatedAt: late)), "updatedAt"),
        ]
        for (entry, name) in cases {
            let slot = SaveSlot.key(for: try XCTUnwrap(entry.save).request)
            assertOutOfRange(.save(slot: slot, entry), raw: try rawJSON(entry), name)
        }
        // Not the envelope form of `SyncedSave(syncing:)`: refused locally (S5, one wire derivation).
        let mismatched = SyncedSave(updatedAt: 5, save: save(updatedAt: 6))
        XCTAssertFalse(SyncDocuments.isValid(.save(slot: SaveSlot.main, mismatched)))
        XCTAssertNil(SyncDocuments.encode(.save(slot: SaveSlot.main, mismatched)))
        XCTAssertNil(SyncDocuments.encode(.save(slot: SaveSlot.main, SyncedSave.tombstone(at: -1))))
    }

    // MARK: - Byte caps (T5)

    /// Plan §12 T5: the worst cases of `progress` and `history`, measured, each below 700 KB and accepted.
    func testWorstCaseDocumentsFitTheirCaps() throws {
        XCTAssertLessThanOrEqual(SyncDocuments.maxPayloadBytes, 700_000)

        var progress = LevelProgress()
        // Sudoku modes here; the three-mode worst case (minefield included) is in MineSyncTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            for preset in Preset.allCases {
                for level in 1...LevelCatalog.levelCount {
                    progress.markCompleted(mode: mode, preset: preset, level: level, seconds: 35_999, hints: 99)
                }
            }
        }
        let progressData = try XCTUnwrap(SyncDocuments.encode(.progress(progress)))
        XCTAssertLessThan(progressData.count, SyncDocuments.maxPayloadBytes, "progress \(progressData.count)")

        let request = GenerationRequest(mode: .killer, difficulty: .customKiller(KillerCustom(maxCageSize: 5, givens: 20)),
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

        // Infinite: every stream and every bucket, every number at its maximum.
        var infinite = InfiniteProgress()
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
        let full = InfiniteStats(completed: int32Max, currentStreak: int32Max, bestStreak: int32Max,
                                 bestSeconds: int32Max, totalSeconds: int32Max, streakAt: SyncedSave.maxStamp)
        // Sudoku modes here; the three-mode worst case (minefield included) is in MineSyncTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            for difficulty in difficulties {
                infinite.cursors[InfiniteProgress.streamKey(mode: mode, difficulty: difficulty)] = int32Max
                infinite.stats[InfiniteProgress.bucketKey(mode: mode, difficulty: difficulty)] = full
            }
        }
        let infiniteData = try XCTUnwrap(SyncDocuments.encode(.infinite(infinite)))
        XCTAssertLessThan(infiniteData.count, SyncDocuments.maxPayloadBytes, "infinite \(infiniteData.count)")
    }

    func testPayloadsAboveTheCapAreRefused() throws {
        // A save that did not go through `SyncedSave(syncing:)` keeps all 500 undo entries: too large to upload,
        // and too large to read.
        let heavy = try heavySave(mode: .classic, entries: GameState.undoLimit, changesPerEntry: 25)
        let untrimmed = SyncedSave(updatedAt: try XCTUnwrap(heavy.updatedAt), save: heavy)
        let slot = SaveSlot.key(for: heavy.request)
        XCTAssertTrue(SyncDocuments.isValid(.save(slot: slot, untrimmed)))
        XCTAssertNil(SyncDocuments.encode(.save(slot: slot, untrimmed)))
        let raw = try XCTUnwrap(untrimmed.encoded())
        XCTAssertGreaterThan(raw.count, SyncedSave.maxEncodedBytes)
        XCTAssertNil(SyncDocuments.decode(.save(slot: slot), payload: raw))

        // Progress above 700 KB (far more records than the levels can make).
        var records: [String: LevelRecord] = [:]
        for k in 0..<20_000 {
            records["classic/easy/\(100_000 + k)"] = LevelRecord(completed: true, bestSeconds: 35_999, hints: 99)
        }
        let big = LevelProgress(records: records)
        XCTAssertTrue(SyncDocuments.isValid(.progress(big)))
        XCTAssertNil(SyncDocuments.encode(.progress(big)))
        let bigRaw = try XCTUnwrap(big.encoded())
        XCTAssertGreaterThan(bigRaw.count, SyncDocuments.maxPayloadBytes)
        XCTAssertNil(SyncDocuments.decode(.progress, payload: bigRaw))
    }

    // MARK: - Local side

    func testLocalDocs() {
        let local = SyncLocal()
        XCTAssertEqual(local.progress, .value(LevelProgress()))
        XCTAssertEqual(local.infinite.readable, InfiniteProgress())
        XCTAssertEqual(local.history.readable?.isEmpty, true)
        XCTAssertTrue(local.saves.isEmpty)
        let unreadable = SyncLocal(progress: .unreadable, saves: [SaveSlot.main: .unreadable,
                                                                  "inf-classic-easy": .value(save(source: .infinite(2)))])
        XCTAssertNil(unreadable.progress.readable)
        XCTAssertNotEqual(unreadable, local)
        XCTAssertNil(unreadable.saves[SaveSlot.main]?.readable)
        XCTAssertNotNil(unreadable.saves["inf-classic-easy"]?.readable)

        let result = SyncExchangeResult(skipped: ["history": .unreadableLocal, "save-main": .prerequisiteSkipped])
        XCTAssertTrue(result.uploads.isEmpty)
        XCTAssertEqual(result.skipped["history"], .unreadableLocal)
    }

    // MARK: - SyncState coding

    func testStateCoding() throws {
        let fresh = SyncState()
        XCTAssertEqual(fresh.schemaVersion, SyncState.currentVersion)
        XCTAssertNil(fresh.userHash)
        XCTAssertFalse(fresh.hasSynced)
        XCTAssertNil(fresh.halt)
        XCTAssertEqual(String(decoding: try XCTUnwrap(fresh.encoded()), as: UTF8.self),
                       #"{"hasSynced":false,"schemaVersion":1}"#)

        let full = SyncState(userHash: "abc", hasSynced: true, halt: .zoneDeleted)
        let data = try XCTUnwrap(full.encoded())
        XCTAssertEqual(String(decoding: data, as: UTF8.self),
                       #"{"halt":"zoneDeleted","hasSynced":true,"schemaVersion":1,"userHash":"abc"}"#)
        XCTAssertEqual(SyncState.decode(data), full)

        // Missing keys default; keys of other builds (the old 21-field state) are ignored.
        XCTAssertEqual(SyncState.decode(Data("{}".utf8)), fresh)
        let old = #"{"hasFetchedZone":true,"known":{},"schemaVersion":1,"token":"AAAA","userHash":"u"}"#
        XCTAssertEqual(SyncState.decode(Data(old.utf8)), SyncState(userHash: "u"))

        // Unreadable or newer: nil (the app does not sync that session).
        XCTAssertNil(SyncState.decode(Data("garbage".utf8)))
        XCTAssertNil(SyncState.decode(Data(#"{"hasSynced":"yes"}"#.utf8)))
        XCTAssertNil(SyncState.decode(Data(#"{"halt":"bored"}"#.utf8)))
        XCTAssertNil(SyncState.decode(Data(#"{"schemaVersion":2}"#.utf8)))
        XCTAssertNotNil(SyncState.decode(Data(#"{"halt":"accountChanged","schemaVersion":1}"#.utf8)))

        var reset = full
        reset.resetForEnable()
        XCTAssertEqual(reset, fresh)
    }

    // MARK: - InMemorySyncStore (the seam)

    private func thrown(_ body: () async throws -> Void) async -> SyncStoreError? {
        do {
            try await body()
            return nil
        } catch let failure as SyncStoreError {
            return failure
        } catch {
            return SyncStoreError.failed
        }
    }

    private func tag(of result: SyncSaveResult) -> Data? {
        if case .saved(let tag) = result { return tag }
        return nil
    }

    func testStoreZoneAndInsertOnlySaves() async throws {
        let store = InMemorySyncStore()
        let missing = await thrown { _ = try await store.fetchAll(createZone: false) }
        XCTAssertEqual(missing, .zoneMissing)
        let unsaved = await thrown { _ = try await store.save(SyncDocument(key: "progress", payload: Data(), schema: 1)) }
        XCTAssertEqual(unsaved, .zoneMissing)
        let empty = try await store.fetchAll(createZone: true)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertTrue(store.zoneExists)

        // nil tag: insert-only.
        let first = try await store.save(SyncDocument(key: "progress", payload: Data("1".utf8), schema: 1))
        let firstTag = try XCTUnwrap(tag(of: first))
        let again = try await store.save(SyncDocument(key: "progress", payload: Data("2".utf8), schema: 1))
        guard case .conflict(let server) = again else { return XCTFail("insert over an existing copy") }
        XCTAssertEqual(server.payload, Data("1".utf8))
        XCTAssertEqual(server.tag, firstTag)

        // The current tag writes; a stale tag conflicts.
        let second = try await store.save(SyncDocument(key: "progress", payload: Data("2".utf8), schema: 1,
                                                       tag: firstTag))
        let secondTag = try XCTUnwrap(tag(of: second))
        XCTAssertNotEqual(secondTag, firstTag)
        let stale = try await store.save(SyncDocument(key: "progress", payload: Data("3".utf8), schema: 1,
                                                      tag: firstTag))
        guard case .conflict = stale else { return XCTFail("stale tag wrote") }
        XCTAssertEqual(store.document("progress")?.payload, Data("2".utf8))

        // Another device writes between fetch and save.
        store.writeBeforeNextSave(SyncDocument(key: "progress", payload: Data("other".utf8), schema: 1))
        let raced = try await store.save(SyncDocument(key: "progress", payload: Data("4".utf8), schema: 1,
                                                      tag: secondTag))
        guard case .conflict(let winner) = raced else { return XCTFail("interleaved write not seen") }
        XCTAssertEqual(winner.payload, Data("other".utf8))

        let all = try await store.fetchAll(createZone: false)
        XCTAssertEqual(all.map(\.key), ["progress"])
        XCTAssertEqual(all.first, store.document("progress"))

        // The user deletes the app's iCloud data.
        store.deleteZone()
        XCTAssertTrue(store.keys.isEmpty)
        let gone = await thrown { _ = try await store.fetchAll(createZone: false) }
        XCTAssertEqual(gone, .zoneMissing)
        let recreated = try await store.fetchAll(createZone: true)
        XCTAssertTrue(recreated.isEmpty)
        // A tag from before the deletion does not write.
        let orphan = await thrown {
            _ = try await store.save(SyncDocument(key: "progress", payload: Data(), schema: 1, tag: secondTag))
        }
        XCTAssertEqual(orphan, .failed)
    }

    func testStoreInstanceServesOneAccount() async throws {
        let deviceA = InMemorySyncStore()
        let deviceB = InMemorySyncStore(sharingServerWith: deviceA)
        _ = try await deviceA.fetchAll(createZone: true)
        _ = try await deviceA.save(SyncDocument(key: "history", payload: Data("[]".utf8), schema: 1))
        let seen = try await deviceB.fetchAll(createZone: false)
        XCTAssertEqual(seen.map(\.key), ["history"])
        XCTAssertEqual(deviceA.savedKeys, ["history"])
        XCTAssertTrue(deviceB.savedKeys.isEmpty)
        XCTAssertEqual(deviceB.callCount(.save), 0)

        deviceA.setAccount(.available(userHash: "user-2"))
        let availability = await deviceA.availability()
        guard case .available(let hash) = availability else { return XCTFail("account unavailable") }
        XCTAssertEqual(hash, "user-2")
        let switched = await thrown { _ = try await deviceA.fetchAll(createZone: false) }
        XCTAssertEqual(switched, .accountChanged)
        let switchedSave = await thrown { _ = try await deviceB.save(SyncDocument(key: "x", payload: Data(), schema: 1)) }
        XCTAssertEqual(switchedSave, .accountChanged)
        // Switching back does not revive the instance; a new instance serves the account it finds.
        deviceA.setAccount(.available(userHash: "user-1"))
        let stillSwitched = await thrown { _ = try await deviceA.fetchAll(createZone: false) }
        XCTAssertEqual(stillSwitched, .accountChanged)
        let recreated = InMemorySyncStore(sharingServerWith: deviceA)
        let again = try await recreated.fetchAll(createZone: false)
        XCTAssertEqual(again.map(\.key), ["history"])

        // Signed out: the throwing calls fail like a network error; `availability` says so.
        recreated.setAccount(.unavailable)
        let signedOut = await recreated.availability()
        guard case .unavailable = signedOut else { return XCTFail("still available") }
        let offline = await thrown { _ = try await recreated.fetchAll(createZone: false) }
        XCTAssertEqual(offline, .offline(retryAfter: nil))
    }

    func testStoreScriptedFailures() async throws {
        let store = InMemorySyncStore()
        _ = try await store.fetchAll(createZone: true)

        store.setOffline(true, retryAfter: 30)
        let offline = await thrown { _ = try await store.fetchAll(createZone: false) }
        XCTAssertEqual(offline, .offline(retryAfter: 30))
        store.setOffline(false)

        store.setQuotaFull(true)
        let full = await thrown { _ = try await store.save(SyncDocument(key: "progress", payload: Data(), schema: 1)) }
        XCTAssertEqual(full, .quotaExceeded)
        _ = try await store.fetchAll(createZone: false)    // downloads still work
        store.setQuotaFull(false)

        store.failNext(.save, with: .failed)
        let failed = await thrown { _ = try await store.save(SyncDocument(key: "progress", payload: Data(), schema: 1)) }
        XCTAssertEqual(failed, .failed)
        let saved = try await store.save(SyncDocument(key: "progress", payload: Data(), schema: 1))
        XCTAssertNotNil(tag(of: saved))
        XCTAssertEqual(store.savedKeys, ["progress", "progress", "progress"])

        // `put` writes as another device would, whatever is there, and creates the zone.
        let other = InMemorySyncStore()
        let putTag = other.put(key: "infinite", payload: Data("{}".utf8), schema: 2)
        XCTAssertEqual(other.document("infinite")?.tag, putTag)
        XCTAssertEqual(other.document("infinite")?.schema, 2)
        let fetched = try await other.fetchAll(createZone: false)
        XCTAssertEqual(fetched.map(\.key), ["infinite"])
    }
}
