import XCTest
import SudokuCore

/// Y2 redesign, slice Y2b: `SyncPlanner.plan` (plan §3.1 step C, §3.3 rule table, §3.4 save slots), one test group
/// per invariant of §12: T1 (S1), T2 (S2), T3 (S3), T4 (S4), T5 (S5), T7 (blocker 2), T8 (§6).
/// No call counts (N6); no clock: the planner takes none.
final class SyncPlannerTests: XCTestCase {

    // MARK: - Fixtures

    private let easy: Difficulty = Difficulty.preset(Preset.easy)
    private let int32Max: Int = Int(Int32.max)
    private let main: String = SaveSlot.main
    private let infEasy: String = "inf-classic-easy"

    private func save(_ source: SeedSource = .level(3), mode: GameMode = .classic, difficulty: Difficulty? = nil,
                      seed: UInt64 = 0x0123_4567_89AB_CDEF, startedAt: Int? = 1_700_000_000,
                      updatedAt: Int? = 1_700_000_500, elapsed: Int = 312) -> SaveGame {
        let p = mode == .killer ? SamplePuzzles.killerFixture : SamplePuzzles.classicFixture
        var s = GameState(puzzle: p)
        var empties: [Int] = []
        for i in 0..<81 where p.givens[i] == 0 { empties.append(i) }
        _ = s.toggleNote(3, at: empties[0])
        _ = s.setValue(p.solution[empties[1]], at: empties[1], countMistake: true)
        let request = GenerationRequest(mode: mode, difficulty: difficulty ?? easy, source: source)
        return SaveGame(request: request, baseSeed: seed, state: s, elapsedSeconds: elapsed, noteMode: false,
                        selectedCell: nil, assisted: false, startedAt: startedAt, updatedAt: updatedAt)
    }

    /// The history row of `save`'s game ending with `outcome`.
    private func row(_ save: SaveGame, _ outcome: HistoryOutcome = .completed,
                     endedAt: Int = 1_700_001_000) -> HistoryRecord {
        return HistoryRecord(seq: 0, outcome: outcome, request: save.request, baseSeedHex: save.baseSeedHex,
                             startedAt: save.startedAt, endedAt: endedAt, seconds: save.elapsedSeconds, mistakes: 0,
                             hints: 0, assisted: false, errorHints: true, newBest: false, streak: nil)
    }

    /// A completed level-9 row (no save fixture plays level 9, so it never ends one by accident).
    private func record(endedAt: Int, level: Int = 9, seconds: Int = 312) -> HistoryRecord {
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(level))
        return HistoryRecord(seq: 0, outcome: .completed, request: request, baseSeedHex: "0123456789ABCDEF",
                             startedAt: 1_700_000_000, endedAt: endedAt, seconds: seconds, mistakes: 1, hints: 0,
                             assisted: false, errorHints: true, newBest: true, streak: nil)
    }

    private func levels(_ numbers: [Int], seconds: Int = 100) -> LevelProgress {
        var p = LevelProgress()
        for n in numbers {
            p.markCompleted(mode: .classic, preset: .easy, level: n, seconds: seconds + n, hints: 0)
        }
        return p
    }

    private func infiniteProgress(cursor: Int, stream: String = "classic/easy") -> InfiniteProgress {
        var p = InfiniteProgress()
        p.cursors[stream] = cursor
        p.stats["classic/easy"] = InfiniteStats(completed: cursor - 1, currentStreak: 1, bestStreak: 2,
                                                bestSeconds: 200, totalSeconds: 900, streakAt: 1_700_000_000)
        return p
    }

    /// Progress and history that make `save`'s game (a preset level) ended.
    private func finished(_ save: SaveGame) -> (LevelProgress, [HistoryRecord]) {
        var p = LevelProgress()
        if case .level(let n) = save.request.source, let preset = save.request.difficulty.preset {
            p.markCompleted(mode: save.request.mode, preset: preset, level: n, seconds: save.elapsedSeconds, hints: 0)
        }
        return (p, [row(save)])
    }

    private func wire(_ save: SaveGame) -> SyncedSave {
        return SyncedSave(syncing: save, fallbackUpdatedAt: save.updatedAt ?? 0)
    }

    private func tag(_ text: String) -> Data {
        return Data(text.utf8)
    }

    private func doc(_ content: SyncContent, tag text: String) throws -> SyncDocument {
        let payload = try XCTUnwrap(SyncDocuments.encode(content))
        return SyncDocument(key: content.key, payload: payload, schema: SyncDocuments.currentSchema, tag: tag(text))
    }

    private func saveDoc(_ entry: SyncedSave, slot: String? = nil, tag text: String) throws -> SyncDocument {
        let key: String = slot ?? entry.save.map { SaveSlot.key(for: $0.request) } ?? main
        return try doc(.save(slot: key, entry), tag: text)
    }

    private func upload(_ plan: SyncPlan, _ key: String) -> SyncDocument? {
        return plan.uploads.first(where: { $0.document.key == key })?.document
    }

    private func uploaded(_ plan: SyncPlan, _ key: String) -> SyncContent? {
        guard let document = upload(plan, key) else { return nil }
        return SyncDocuments.decode(document)
    }

    private func replacing(_ data: Data, _ old: String, with new: String) -> Data {
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains(old), "fixture does not contain \(old)")
        return Data(text.replacingOccurrences(of: old, with: new).utf8)
    }

    /// A save whose undo stack holds `entries` entries of `changesPerEntry` changes (same fixture as
    /// `SyncDocumentsTests`): built through the JSON, as `undoStack` has no setter.
    private func heavySave(entries: Int, changesPerEntry: Int) throws -> SaveGame {
        var state = GameState(puzzle: SamplePuzzles.classicFixture)
        for i in 0..<81 {
            state.setNotes(Board.allDigits, at: i)
        }
        let request = GenerationRequest(mode: .classic, difficulty: .preset(.expert), source: .infinite(123_456))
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

    /// The local data after step C applied `plan` (what Y3a's `apply` does to the files).
    private func applying(_ plan: SyncPlan, to local: SyncLocal) -> SyncLocal {
        var result = local
        if let progress = plan.progress { result.progress = .value(progress) }
        if let infinite = plan.infinite { result.infinite = .value(infinite) }
        if let history = plan.history { result.history = .value(history) }
        for slot in plan.retireSlots {
            result.saves[slot] = nil
        }
        for (slot, save) in plan.writeSaves {
            result.saves[slot] = .value(save)
        }
        return result
    }

    /// A server as the store contract describes it: a write succeeds only with the current copy's tag (nil: only
    /// when there is no copy), and gets a fresh tag.
    private struct TestServer {
        private(set) var documents: [String: SyncDocument] = [:]
        private var counter: Int = 0

        var all: [SyncDocument] {
            return documents.keys.sorted().compactMap { documents[$0] }
        }

        mutating func put(_ content: SyncContent) {
            guard let payload = SyncDocuments.encode(content) else {
                return XCTFail("fixture does not encode: \(content.key)")
            }
            counter += 1
            documents[content.key] = SyncDocument(key: content.key, payload: payload,
                                                  schema: SyncDocuments.currentSchema,
                                                  tag: Data("s\(counter)".utf8))
        }

        /// Returns the keys that conflicted.
        mutating func apply(_ uploads: [SyncUpload]) -> [String] {
            var conflicts: [String] = []
            for upload in uploads {
                let document = upload.document
                if documents[document.key]?.tag != document.tag {
                    conflicts.append(document.key)
                    continue
                }
                counter += 1
                documents[document.key] = SyncDocument(key: document.key, payload: document.payload,
                                                       schema: document.schema, tag: Data("s\(counter)".utf8))
            }
            return conflicts
        }

        func content(_ key: String) -> SyncContent? {
            guard let document = documents[key] else { return nil }
            return SyncDocuments.decode(document)
        }
    }

    /// One pass of one device: plan, apply locally, upload. No conflict is expected.
    @discardableResult
    private func pass(_ local: inout SyncLocal, _ server: inout TestServer, pinned: Set<String> = [],
                      file: StaticString = #filePath, line: UInt = #line) -> SyncPlan {
        let plan = SyncPlanner.plan(local: local, server: server.all, pinnedSlots: pinned)
        local = applying(plan, to: local)
        let conflicts: [String] = server.apply(plan.uploads)
        XCTAssertEqual(conflicts, [], "conflict", file: file, line: line)
        return plan
    }

    /// Quiescence (§12): one more pass writes nothing, uploads nothing, skips nothing.
    private func assertQuiet(_ local: SyncLocal, _ server: TestServer, pinned: Set<String> = [],
                             file: StaticString = #filePath, line: UInt = #line) {
        let plan = SyncPlanner.plan(local: local, server: server.all, pinnedSlots: pinned)
        XCTAssertFalse(plan.changesLocalData, "local change: \(plan)", file: file, line: line)
        XCTAssertEqual(plan.uploads.map { $0.document.key }, [], file: file, line: line)
        XCTAssertEqual(plan.skipped, [:], file: file, line: line)
    }

    private func assertUntouched(_ plan: SyncPlan, _ key: String, _ reason: SyncSkip,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(plan.skipped[key], reason, key, file: file, line: line)
        XCTAssertNil(upload(plan, key), key, file: file, line: line)
        switch SyncDocuments.kind(of: key) {
        case .progress?:
            XCTAssertNil(plan.progress, key, file: file, line: line)
        case .infinite?:
            XCTAssertNil(plan.infinite, key, file: file, line: line)
        case .history?:
            XCTAssertNil(plan.history, key, file: file, line: line)
        case .save(let slot)?:
            XCTAssertNil(plan.writeSaves[slot], key, file: file, line: line)
            XCTAssertFalse(plan.backUpSlots.contains(slot), key, file: file, line: line)
            XCTAssertFalse(plan.retireSlots.contains(slot), key, file: file, line: line)
        case nil:
            XCTFail("unknown key \(key)", file: file, line: line)
        }
    }

    // MARK: - Basics

    func testEmptyDataMakesNoDocument() {
        let plan = SyncPlanner.plan(local: SyncLocal(), server: [], pinnedSlots: [])
        XCTAssertEqual(plan, SyncPlan())
        XCTAssertFalse(plan.changesLocalData)
        XCTAssertEqual(plan.exchangeResult, SyncExchangeResult())
    }

    func testLocalOnlyDataIsInsertedWithoutTag() throws {
        let history = [record(endedAt: 20), record(endedAt: 10)]
        let local = SyncLocal(progress: .value(levels([1, 2])), infinite: .value(infiniteProgress(cursor: 4)),
                              history: .value(history), saves: [main: .value(save())])
        let plan = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
        XCTAssertEqual(plan.uploads.map { $0.document.key }, ["history", "infinite", "progress", "save-main"])
        for upload in plan.uploads {
            XCTAssertNil(upload.document.tag, upload.document.key)
            XCTAssertEqual(upload.document.schema, SyncDocuments.currentSchema)
        }
        XCTAssertFalse(plan.changesLocalData)
        XCTAssertEqual(uploaded(plan, "progress"), .progress(levels([1, 2])))
        XCTAssertEqual(uploaded(plan, "history"), .history(SyncDocuments.canonicalHistory(history)))
        XCTAssertEqual(uploaded(plan, "save-main"), .save(slot: main, wire(save())))
        XCTAssertEqual(plan.exchangeResult.uploads, plan.uploads)
    }

    func testServerOnlyDataIsWrittenLocallyAndNotUploaded() throws {
        let remoteSave = save(updatedAt: 1_700_000_900)
        let server = [try doc(.progress(levels([1, 2])), tag: "p"),
                      try doc(.infinite(infiniteProgress(cursor: 4)), tag: "i"),
                      try doc(.history([record(endedAt: 10)]), tag: "h"),
                      try saveDoc(wire(remoteSave), tag: "s")]
        let plan = SyncPlanner.plan(local: SyncLocal(), server: server, pinnedSlots: [])
        XCTAssertEqual(plan.uploads, [])
        XCTAssertEqual(plan.skipped, [:])
        XCTAssertEqual(plan.progress, levels([1, 2]))
        XCTAssertEqual(plan.infinite, infiniteProgress(cursor: 4))
        XCTAssertEqual(plan.history?.map { $0.seq }, [1])
        XCTAssertEqual(plan.writeSaves, [main: try XCTUnwrap(wire(remoteSave).save)])
        XCTAssertEqual(plan.backUpSlots, [])
        XCTAssertEqual(plan.retireSlots, [])
    }

    func testUnknownKeysAreIgnoredAndDuplicateKeysAreUnreadable() throws {
        let local = SyncLocal(progress: .value(levels([1])))
        let unknown = SyncDocument(key: "settings", payload: Data("{}".utf8), schema: 1, tag: tag("x"))
        let oldMonth = SyncDocument(key: "history-202612", payload: Data("[]".utf8), schema: 1, tag: tag("y"))
        let plan = SyncPlanner.plan(local: local, server: [unknown, oldMonth], pinnedSlots: [])
        XCTAssertEqual(plan.skipped, [:])
        XCTAssertEqual(plan.uploads.map { $0.document.key }, ["progress"])

        let twice = SyncPlanner.plan(local: local, server: [try doc(.progress(levels([2])), tag: "a"),
                                                            try doc(.progress(levels([3])), tag: "b")],
                                     pinnedSlots: [])
        assertUntouched(twice, "progress", .unreadableServer)
    }

    // MARK: - T1 (S1, blocker 1): no write shrinks a server document

    func testProgressMergesWithTheServerCopyAndCarriesItsTag() throws {
        let remote = levels([1, 2, 3, 4, 5])
        var mine = levels([1, 2], seconds: 50)  // an older file, with faster times on 1 and 2
        mine.markCompleted(mode: .classic, preset: .easy, level: 6, seconds: 70, hints: 1)
        var local = SyncLocal(progress: .value(mine))
        var server = TestServer()
        server.put(.progress(remote))
        let serverTag = server.documents["progress"]?.tag

        let plan = pass(&local, &server)
        let expected = SyncMerge.levelProgress(mine, remote)
        XCTAssertEqual(Set(expected.records.keys), Set((1...6).map { "classic/easy/\($0)" }))
        XCTAssertEqual(plan.progress, expected)
        XCTAssertEqual(upload(plan, "progress")?.tag, serverTag)
        XCTAssertEqual(uploaded(plan, "progress"), .progress(expected))
        XCTAssertEqual(expected.records["classic/easy/1"]?.bestSeconds, 51)
        XCTAssertEqual(server.content("progress"), .progress(expected))
        assertQuiet(local, server)
    }

    func testInfiniteKeepsServerOnlyCursorsAndBuckets() throws {
        var remote = InfiniteProgress()
        remote.recordCompleted(mode: .killer, difficulty: .preset(.hard), index: 4, seconds: 500, assisted: false,
                               now: 1_700_000_100)
        var mine = InfiniteProgress()
        mine.recordCompleted(mode: .classic, difficulty: easy, index: 2, seconds: 300, assisted: false,
                             now: 1_700_000_200)
        var local = SyncLocal(infinite: .value(mine))
        var server = TestServer()
        server.put(.infinite(remote))
        let serverTag = server.documents["infinite"]?.tag

        let plan = pass(&local, &server)
        let merged = try XCTUnwrap(plan.infinite)
        XCTAssertEqual(merged, SyncMerge.infinite(mine, remote))
        XCTAssertEqual(merged.cursors["killer/hard"], 5)
        XCTAssertEqual(merged.cursors["classic/easy"], 3)
        XCTAssertEqual(merged.stats["killer/hard"]?.completed, 1)
        XCTAssertEqual(merged.stats["classic/easy"]?.completed, 1)
        XCTAssertEqual(upload(plan, "infinite")?.tag, serverTag)
        XCTAssertEqual(uploaded(plan, "infinite"), .infinite(merged))
        assertQuiet(local, server)
    }

    func testHistoryKeepsServerOnlyRows() throws {
        let remote = [record(endedAt: 10), record(endedAt: 30)]
        let mine = [record(endedAt: 20)]
        var local = SyncLocal(history: .value(mine))
        var server = TestServer()
        server.put(.history(remote))
        let serverTag = server.documents["history"]?.tag

        let plan = pass(&local, &server)
        let written = try XCTUnwrap(plan.history)
        XCTAssertEqual(written.map { $0.endedAt }, [10, 20, 30])
        XCTAssertEqual(written.map { $0.seq }, [1, 2, 3])
        XCTAssertEqual(upload(plan, "history")?.tag, serverTag)
        guard case .history(let sent)? = uploaded(plan, "history") else {
            return XCTFail("no history upload")
        }
        XCTAssertEqual(sent.map { $0.endedAt }, [10, 20, 30])
        XCTAssertEqual(sent.map { $0.seq }, [0, 0, 0])
        assertQuiet(local, server)
    }

    func testLocalSubsetOfTheServerIsNotUploaded() throws {
        // The local file is older than the server copy: it is repaired, the server is not written.
        var local = SyncLocal(progress: .value(levels([1])), history: .value([record(endedAt: 10)]))
        var server = TestServer()
        server.put(.progress(levels([1, 2])))
        server.put(.history([record(endedAt: 10), record(endedAt: 20)]))
        let plan = pass(&local, &server)
        XCTAssertEqual(plan.uploads, [])
        XCTAssertEqual(plan.progress, levels([1, 2]))
        XCTAssertEqual(plan.history?.count, 2)
        assertQuiet(local, server)
    }

    // MARK: - T2 (S2): never overwrite what could not be read (server)

    /// A local side with something to say about every document type.
    private func busyLocal() -> SyncLocal {
        return SyncLocal(progress: .value(levels([1])), infinite: .value(infiniteProgress(cursor: 3)),
                         history: .value([record(endedAt: 10)]))
    }

    private func assertOthersSync(_ plan: SyncPlan, except key: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        for other in ["progress", "infinite", "history"] where other != key {
            XCTAssertNotNil(upload(plan, other), "\(other) should still sync", file: file, line: line)
            XCTAssertNil(plan.skipped[other], other, file: file, line: line)
        }
    }

    func testUnreadableServerProgressIsSkipped() throws {
        let valid = try XCTUnwrap(SyncDocuments.encode(.progress(levels([2]))))
        let good = #""classic/easy/1":{"bestSeconds":95,"completed":true,"hints":0}"#
        let payloads: [(String, Data, Int)] = [
            ("newer schema", valid, SyncDocuments.currentSchema + 1),
            ("garbage", Data("not json".utf8), 1),
            ("one bad record", Data(("{" + good + #","classic/easy/2":{"completed":true}}"#).utf8), 1),
            ("out of range",
             Data(#"{"classic/easy/1":{"bestSeconds":2147483648,"completed":true,"hints":0}}"#.utf8), 1),
        ]
        for (name, payload, schema) in payloads {
            let bad = SyncDocument(key: "progress", payload: payload, schema: schema, tag: tag("p"))
            let plan = SyncPlanner.plan(local: busyLocal(), server: [bad], pinnedSlots: [])
            assertUntouched(plan, "progress", .unreadableServer)
            assertOthersSync(plan, except: "progress")
            XCTAssertEqual(plan.skipped.count, 1, name)
        }
    }

    func testUnreadableServerInfiniteIsSkipped() throws {
        let payloads: [(String, Data, Int)] = [
            ("newer schema", try XCTUnwrap(SyncDocuments.encode(.infinite(infiniteProgress(cursor: 9)))), 2),
            ("garbage", Data("[1,2".utf8), 1),
            ("newer payload schema", Data(#"{"cursors":{},"schemaVersion":2,"stats":{}}"#.utf8), 1),
            ("one bad record",
             Data(#"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":{"completed":1}}}"#.utf8), 1),
            ("out of range", Data(#"{"cursors":{"classic/easy":0},"schemaVersion":1,"stats":{}}"#.utf8), 1),
        ]
        for (name, payload, schema) in payloads {
            let bad = SyncDocument(key: "infinite", payload: payload, schema: schema, tag: tag("i"))
            let plan = SyncPlanner.plan(local: busyLocal(), server: [bad], pinnedSlots: [])
            assertUntouched(plan, "infinite", .unreadableServer)
            assertOthersSync(plan, except: "infinite")
            XCTAssertEqual(plan.skipped.count, 1, name)
        }
    }

    func testUnreadableServerHistoryIsSkipped() throws {
        let valid = try XCTUnwrap(SyncDocuments.encode(.history([record(endedAt: 5), record(endedAt: 6)])))
        let payloads: [(String, Data, Int)] = [
            ("newer schema", valid, 2),
            ("garbage", Data("{}".utf8), 1),
            ("one bad record", replacing(valid, #""outcome":"completed""#, with: #""outcome":"won""#), 1),
            ("out of range", replacing(valid, #""seconds":312,"#, with: #""seconds":2147483648,"#), 1),
        ]
        for (name, payload, schema) in payloads {
            let bad = SyncDocument(key: "history", payload: payload, schema: schema, tag: tag("h"))
            let plan = SyncPlanner.plan(local: busyLocal(), server: [bad], pinnedSlots: [])
            assertUntouched(plan, "history", .unreadableServer)
            assertOthersSync(plan, except: "history")
            XCTAssertEqual(plan.skipped.count, 1, name)
        }
    }

    func testUnreadableServerSavesAreSkipped() throws {
        let mine = save(updatedAt: 1_700_000_100)
        let remote = save(.level(4), updatedAt: 1_700_000_900)  // newer: would replace the local file if readable
        let valid = try XCTUnwrap(SyncDocuments.encode(.save(slot: main, wire(remote))))
        let infiniteSave = save(.infinite(7), updatedAt: 1_700_000_900)
        let validInfinite = try XCTUnwrap(SyncDocuments.encode(.save(slot: infEasy, wire(infiniteSave))))
        let bad: [SyncDocument] = [
            SyncDocument(key: "save-main", payload: replacing(valid, #""elapsedSeconds":312"#,
                                                               with: #""elapsedSeconds":2147483648"#),
                         schema: 1, tag: tag("m")),
            // Unknown slot, and a request that belongs to another slot.
            SyncDocument(key: "save-bogus", payload: valid, schema: 1, tag: tag("b")),
            SyncDocument(key: "save-inf-classic-medium", payload: validInfinite, schema: 1, tag: tag("x")),
            // Newer schema.
            SyncDocument(key: "save-inf-classic-easy", payload: validInfinite, schema: 2, tag: tag("e")),
        ]
        var local = busyLocal()
        local.saves = [main: .value(mine)]
        let plan = SyncPlanner.plan(local: local, server: bad, pinnedSlots: [])
        for key in ["save-main", "save-bogus", "save-inf-classic-medium", "save-inf-classic-easy"] {
            assertUntouched(plan, key, .unreadableServer)
        }
        assertOthersSync(plan, except: "")
        XCTAssertEqual(plan.writeSaves, [:])
        XCTAssertEqual(plan.backUpSlots, [])

        // The same main-slot document, readable, would have replaced the local save.
        let readable = SyncDocument(key: "save-main", payload: valid, schema: 1, tag: tag("m"))
        let control = SyncPlanner.plan(local: local, server: [readable], pinnedSlots: [])
        XCTAssertEqual(control.writeSaves[main], wire(remote).save)
    }

    // MARK: - T3 (S3): never overwrite what could not be read (local), never upload from it

    func testUnreadableLocalDocumentsAreSkipped() throws {
        var server = TestServer()
        server.put(.progress(levels([1, 2])))
        server.put(.infinite(infiniteProgress(cursor: 5)))
        server.put(.history([record(endedAt: 10)]))
        let remoteInfinite = save(.infinite(7), updatedAt: 1_700_000_900)
        server.put(.save(slot: infEasy, wire(remoteInfinite)))

        let cases: [(String, SyncLocal)] = [
            ("progress", SyncLocal(progress: .unreadable, infinite: .value(InfiniteProgress()),
                                   history: .value([]))),
            ("infinite", SyncLocal(progress: .value(LevelProgress()), infinite: .unreadable,
                                   history: .value([]))),
            ("history", SyncLocal(progress: .value(LevelProgress()), infinite: .value(InfiniteProgress()),
                                  history: .unreadable)),
            ("save-inf-classic-easy", SyncLocal(saves: [infEasy: .unreadable])),
        ]
        for (key, local) in cases {
            let plan = SyncPlanner.plan(local: local, server: server.all, pinnedSlots: [])
            assertUntouched(plan, key, .unreadableLocal)
            for other in ["progress", "infinite", "history"] where other != key {
                XCTAssertNil(plan.skipped[other], "\(key): \(other)")
            }
            // The server is never written from an unreadable side: everything else here is server-only data.
            XCTAssertEqual(plan.uploads, [], key)
        }

        // An unreadable main slot with a live server save: neither replaced nor uploaded, pinned or not.
        server.put(.save(slot: main, wire(save(updatedAt: 1_700_000_900))))
        for pinned: Set<String> in [[], [main]] {
            let plan = SyncPlanner.plan(local: SyncLocal(saves: [main: .unreadable]), server: server.all,
                                        pinnedSlots: pinned)
            assertUntouched(plan, "save-main", .unreadableLocal)
        }
    }

    // MARK: - T4 (S4): the slot table of §3.4

    func testLiveLocalOverAbsentEmptyOrEndedServer() throws {
        let mine = save(.level(4), startedAt: 1_700_000_300, updatedAt: 1_700_000_400)
        let endedRemote = save(.level(3), updatedAt: 1_700_009_999)  // newer stamp, but its game ended
        let (endedProgress, endedHistory) = finished(endedRemote)
        let servers: [(String, [SyncDocument])] = [
            ("absent", []),
            ("empty", [try saveDoc(SyncedSave.tombstone(at: 1_700_009_999), slot: main, tag: "r")]),
            ("ended", [try saveDoc(wire(endedRemote), tag: "r")]),
        ]
        for (name, server) in servers {
            for pinned: Set<String> in [[], [main]] {
                let local = SyncLocal(progress: .value(endedProgress), history: .value(endedHistory),
                                      saves: [main: .value(mine)])
                let plan = SyncPlanner.plan(local: local, server: server, pinnedSlots: pinned)
                let sent = try XCTUnwrap(upload(plan, "save-main"), name)
                XCTAssertEqual(sent.tag, server.isEmpty ? nil : tag("r"), name)
                XCTAssertEqual(SyncDocuments.decode(sent), .save(slot: main, wire(mine)), name)
                XCTAssertEqual(plan.writeSaves, [:], name)
                XCTAssertEqual(plan.backUpSlots, [], name)
                XCTAssertEqual(plan.retireSlots, [], name)
            }
        }
    }

    func testLiveLocalAgainstLiveServer() throws {
        let older = save(.level(4), updatedAt: 1_700_000_100)
        let newer = save(.level(5), startedAt: 1_700_000_600, updatedAt: 1_700_000_900)

        // Local newer: uploaded with R's tag, pinned or not.
        for pinned: Set<String> in [[], [main]] {
            let plan = SyncPlanner.plan(local: SyncLocal(saves: [main: .value(newer)]),
                                        server: [try saveDoc(wire(older), tag: "r")], pinnedSlots: pinned)
            XCTAssertEqual(upload(plan, "save-main")?.tag, tag("r"))
            XCTAssertEqual(uploaded(plan, "save-main"), .save(slot: main, wire(newer)))
            XCTAssertFalse(plan.changesLocalData)
        }

        // Server newer, not pinned: back up the local file, then write R's save. Nothing is uploaded.
        let replaced = SyncPlanner.plan(local: SyncLocal(saves: [main: .value(older)]),
                                        server: [try saveDoc(wire(newer), tag: "r")], pinnedSlots: [])
        XCTAssertEqual(replaced.writeSaves, [main: try XCTUnwrap(wire(newer).save)])
        XCTAssertEqual(replaced.backUpSlots, [main])
        XCTAssertEqual(replaced.retireSlots, [])
        XCTAssertEqual(replaced.uploads, [])

        // Server newer, pinned: nothing (the next pass decides again).
        let held = SyncPlanner.plan(local: SyncLocal(saves: [main: .value(older)]),
                                    server: [try saveDoc(wire(newer), tag: "r")], pinnedSlots: [main])
        XCTAssertEqual(held, SyncPlan())
    }

    func testEqualWireLeavesTheLocalFileAlone() throws {
        // A local save with 500 undo entries whose wire form is the server copy: nothing to do, the full undo stack
        // stays on disk (T5, §5 blocker 3).
        let heavy = try heavySave(entries: GameState.undoLimit, changesPerEntry: 25)
        let slot = SaveSlot.key(for: heavy.request)
        for pinned: Set<String> in [[], [slot]] {
            let plan = SyncPlanner.plan(local: SyncLocal(saves: [slot: .value(heavy)]),
                                        server: [try saveDoc(wire(heavy), tag: "r")], pinnedSlots: pinned)
            XCTAssertEqual(plan, SyncPlan())
        }
    }

    func testNoLocalSave() throws {
        let remote = save(updatedAt: 1_700_000_900)
        let (progress, history) = finished(remote)

        // none | live → write R's save (no backup: there is no local file); pinned: nothing.
        let written = SyncPlanner.plan(local: SyncLocal(), server: [try saveDoc(wire(remote), tag: "r")],
                                       pinnedSlots: [])
        XCTAssertEqual(written.writeSaves, [main: try XCTUnwrap(wire(remote).save)])
        XCTAssertEqual(written.backUpSlots, [])
        XCTAssertEqual(written.uploads, [])
        XCTAssertEqual(SyncPlanner.plan(local: SyncLocal(), server: [try saveDoc(wire(remote), tag: "r")],
                                        pinnedSlots: [main]), SyncPlan())

        // none | ended → upload `empty` with R's stamp and tag; pinned: nothing.
        let local = SyncLocal(progress: .value(progress), history: .value(history))
        var server = TestServer()
        server.put(.progress(progress))
        server.put(.history(history))
        server.put(.save(slot: main, wire(remote)))
        let held = SyncPlanner.plan(local: local, server: server.all, pinnedSlots: [main])
        XCTAssertEqual(held, SyncPlan())
        let serverTag = server.documents["save-main"]?.tag
        var device = local
        let emptied = pass(&device, &server)
        XCTAssertEqual(emptied.uploads.map { $0.document.key }, ["save-main"])
        XCTAssertEqual(upload(emptied, "save-main")?.tag, serverTag)
        XCTAssertEqual(uploaded(emptied, "save-main"), .save(slot: main, SyncedSave.tombstone(at: 1_700_000_900)))
        XCTAssertFalse(emptied.changesLocalData)
        // Two devices write identical bytes.
        let other = SyncPlanner.plan(local: local, server: [try saveDoc(wire(remote), tag: "r2"),
                                                           try doc(.progress(progress), tag: "p"),
                                                           try doc(.history(history), tag: "h")],
                                     pinnedSlots: [])
        XCTAssertEqual(upload(other, "save-main")?.payload, upload(emptied, "save-main")?.payload)
        assertQuiet(device, server)

        // none | empty, none | absent → nothing, pinned or not.
        for pinned: Set<String> in [[], [main]] {
            let plan = SyncPlanner.plan(local: SyncLocal(),
                                        server: [try saveDoc(SyncedSave.tombstone(at: 5), slot: main, tag: "r")],
                                        pinnedSlots: pinned)
            XCTAssertEqual(plan, SyncPlan())
            XCTAssertEqual(SyncPlanner.plan(local: SyncLocal(), server: [], pinnedSlots: pinned), SyncPlan())
        }
    }

    func testEndedLocalSaveIsRetiredFirst() throws {
        let done = save(.level(3), updatedAt: 1_700_000_500)
        let (progress, history) = finished(done)
        let local = SyncLocal(progress: .value(progress), history: .value(history), saves: [main: .value(done)])
        let base: [SyncDocument] = [try doc(.progress(progress), tag: "p"), try doc(.history(history), tag: "h")]

        // … then "none | absent": retired, nothing uploaded.
        let alone = SyncPlanner.plan(local: local, server: base, pinnedSlots: [])
        XCTAssertEqual(alone.retireSlots, [main])
        XCTAssertEqual(alone.backUpSlots, [main])
        XCTAssertEqual(alone.writeSaves, [:])
        XCTAssertEqual(alone.uploads, [])

        // … then "none | ended" (the same game on the server): retired, `empty` uploaded with R's stamp.
        let sameGame = SyncPlanner.plan(local: local, server: base + [try saveDoc(wire(done), tag: "r")],
                                        pinnedSlots: [])
        XCTAssertEqual(sameGame.retireSlots, [main])
        XCTAssertEqual(sameGame.backUpSlots, [main])
        XCTAssertEqual(upload(sameGame, "save-main")?.tag, tag("r"))
        XCTAssertEqual(uploaded(sameGame, "save-main"), .save(slot: main, SyncedSave.tombstone(at: 1_700_000_500)))

        // … then "none | live" (another game, even an older one): the server's save replaces it.
        let other = save(.level(4), updatedAt: 1_700_000_100)
        let replaced = SyncPlanner.plan(local: local, server: base + [try saveDoc(wire(other), tag: "r")],
                                        pinnedSlots: [])
        XCTAssertEqual(replaced.writeSaves, [main: try XCTUnwrap(wire(other).save)])
        XCTAssertEqual(replaced.backUpSlots, [main])
        XCTAssertEqual(replaced.retireSlots, [])
        XCTAssertEqual(replaced.uploads, [])

        // Pinned: left alone entirely, whatever the server holds.
        let extras: [[SyncDocument]] = [[], [try saveDoc(wire(done), tag: "r")], [try saveDoc(wire(other), tag: "r")]]
        for extra in extras {
            let plan = SyncPlanner.plan(local: local, server: base + extra, pinnedSlots: [main])
            XCTAssertEqual(plan, SyncPlan())
        }
    }

    func testEndedIsPerGameInstance() throws {
        let done = save(.level(3))
        let (progress, history) = finished(done)
        // The same level started at another time, or with another seed, is another game: live.
        let others: [SaveGame] = [save(.level(3), startedAt: 1_700_000_001), save(.level(3), startedAt: nil),
                                  save(.level(3), seed: 42)]
        for other in others {
            let local = SyncLocal(progress: .value(progress), history: .value(history), saves: [main: .value(other)])
            let plan = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
            XCTAssertEqual(plan.retireSlots, [])
            XCTAssertEqual(uploaded(plan, "save-main"), .save(slot: main, wire(other)))
        }
        // `startedAt` nil equals nil; the seed is compared in its normalized form.
        let legacy = save(.level(3), seed: 0xABC, startedAt: nil)
        var legacyRow = row(legacy)
        legacyRow.baseSeedHex = "abc"
        let local = SyncLocal(progress: .value(progress), history: .value([legacyRow]),
                              saves: [main: .value(legacy)])
        XCTAssertEqual(SyncPlanner.plan(local: local, server: [], pinnedSlots: []).retireSlots, [main])
    }

    func testOnlyCompletedRowsEndAGame() throws {
        let game = save(.random(0xFEED))
        for outcome: HistoryOutcome in [.abandoned, .skipped] {
            let local = SyncLocal(history: .value([row(game, outcome)]), saves: [main: .value(game)])
            let plan = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
            XCTAssertEqual(plan.retireSlots, [], outcome.rawValue)
            XCTAssertNotNil(upload(plan, "save-main"), outcome.rawValue)
        }
    }

    func testRandomAndPresetlessLevelGamesEndByTheirHistoryRowAlone() throws {
        let random = save(.random(0xFEED))
        let custom = save(.level(3), difficulty: .customClassic(ClassicCustom(clues: 30, maxTechnique: 2)))
        for game in [random, custom] {
            let local = SyncLocal(history: .value([row(game)]), saves: [main: .value(game)])
            let plan = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
            XCTAssertEqual(plan.retireSlots, [main])
            XCTAssertNil(upload(plan, "save-main"))
        }
    }

    /// §3.4: `recordCompleted` wrote the history row but the progress write failed, so the level record is not
    /// completed. That save is live: sync leaves it in place and uploads it.
    func testFailedProgressWriteSaveIsLive() throws {
        let game = save(.level(3))
        var played = LevelProgress()
        played.markPlayed(mode: .classic, preset: .easy, level: 3)
        let local = SyncLocal(progress: .value(played), history: .value([row(game)]), saves: [main: .value(game)])
        let plan = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
        XCTAssertEqual(plan.retireSlots, [])
        XCTAssertEqual(plan.backUpSlots, [])
        XCTAssertEqual(uploaded(plan, "save-main"), .save(slot: main, wire(game)))

        // The completion arrives from another device: now it has ended.
        let (progress, _) = finished(game)
        let merged = SyncPlanner.plan(local: local, server: [try doc(.progress(progress), tag: "p")],
                                      pinnedSlots: [])
        XCTAssertEqual(merged.retireSlots, [main])
    }

    func testInfiniteSlotIsRetiredByTheMergedCursor() throws {
        let puzzle = save(.infinite(4), updatedAt: 1_700_000_500)
        let local = SyncLocal(infinite: .value(infiniteProgress(cursor: 4)), saves: [infEasy: .value(puzzle)])
        let server = [try doc(.infinite(infiniteProgress(cursor: 5)), tag: "i")]

        let plan = SyncPlanner.plan(local: local, server: server, pinnedSlots: [])
        XCTAssertEqual(plan.infinite?.cursors["classic/easy"], 5)
        XCTAssertEqual(plan.retireSlots, [infEasy])
        XCTAssertEqual(plan.backUpSlots, [infEasy])
        XCTAssertNil(upload(plan, "save-inf-classic-easy"))

        let pinned = SyncPlanner.plan(local: local, server: server, pinnedSlots: [infEasy])
        XCTAssertEqual(pinned.retireSlots, [])
        XCTAssertEqual(pinned.backUpSlots, [])
        XCTAssertNil(upload(pinned, "save-inf-classic-easy"))
        XCTAssertEqual(pinned.infinite?.cursors["classic/easy"], 5)

        // Without the server's cursor the puzzle is live.
        let alone = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
        XCTAssertEqual(alone.retireSlots, [])
        XCTAssertNotNil(upload(alone, "save-inf-classic-easy"))
    }

    func testPrerequisiteRule() throws {
        let done = save(.level(3))
        let (progress, history) = finished(done)
        let puzzle = save(.infinite(4))
        let garbage = Data("garbage".utf8)
        var local = SyncLocal(progress: .value(progress), infinite: .value(infiniteProgress(cursor: 5)),
                              history: .value(history), saves: [main: .value(done), infEasy: .value(puzzle)])

        // `progress` or `history` skipped → the main slot is skipped (its ended save is not retired); infinite
        // slots go on.
        for key in ["progress", "history"] {
            let bad = SyncDocument(key: key, payload: garbage, schema: 1, tag: tag("x"))
            let plan = SyncPlanner.plan(local: local, server: [bad], pinnedSlots: [])
            assertUntouched(plan, key, .unreadableServer)
            assertUntouched(plan, "save-main", .prerequisiteSkipped)
            XCTAssertEqual(plan.retireSlots, [infEasy], key)
        }
        local.history = .unreadable
        assertUntouched(SyncPlanner.plan(local: local, server: [], pinnedSlots: []), "save-main",
                        .prerequisiteSkipped)
        local.history = .value(history)

        // `infinite` skipped → every infinite slot is skipped; the main slot goes on.
        let infinitePuzzle2 = save(.infinite(2), difficulty: .preset(.hard))
        local.saves["inf-classic-hard"] = .value(infinitePuzzle2)
        let bad = SyncDocument(key: "infinite", payload: garbage, schema: 1, tag: tag("x"))
        let remoteHard = save(.infinite(3), difficulty: .preset(.hard), updatedAt: 1_700_009_000)
        let plan = SyncPlanner.plan(local: local, server: [bad, try saveDoc(wire(remoteHard), tag: "h")],
                                    pinnedSlots: [])
        assertUntouched(plan, "infinite", .unreadableServer)
        assertUntouched(plan, "save-inf-classic-easy", .prerequisiteSkipped)
        assertUntouched(plan, "save-inf-classic-hard", .prerequisiteSkipped)
        XCTAssertEqual(plan.retireSlots, [main])
    }

    func testBackUpSlotsListExactlyTheReplacedAndRetiredFiles() throws {
        let mainOld = save(.level(4), updatedAt: 1_700_000_100)
        let mainNew = save(.level(5), updatedAt: 1_700_000_900)
        let retiredPuzzle = save(.infinite(4), updatedAt: 1_700_000_100)
        let uploadedPuzzle = save(.infinite(2), difficulty: .preset(.hard), updatedAt: 1_700_000_100)
        let downloadedPuzzle = save(.infinite(6), difficulty: .preset(.medium), updatedAt: 1_700_000_100)
        let local = SyncLocal(infinite: .value(infiniteProgress(cursor: 5)),
                              saves: [main: .value(mainOld), infEasy: .value(retiredPuzzle),
                                      "inf-classic-hard": .value(uploadedPuzzle)])
        let server = [try saveDoc(wire(mainNew), tag: "m"), try saveDoc(wire(downloadedPuzzle), tag: "d")]
        let plan = SyncPlanner.plan(local: local, server: server, pinnedSlots: [])
        XCTAssertEqual(plan.backUpSlots, [infEasy, main])
        XCTAssertEqual(plan.retireSlots, [infEasy])
        XCTAssertEqual(Set(plan.writeSaves.keys), [main, "inf-classic-medium"])
        XCTAssertEqual(plan.uploads.map { $0.document.key }, ["infinite", "save-inf-classic-hard"])
        XCTAssertEqual(plan.skipped, [:])
    }

    func testFinishedGameDoesNotReturnOnTheOtherDevice() throws {
        // A and B share the main-slot game; A finishes it while B still holds the save.
        let game = save(.level(3), updatedAt: 1_700_000_500)
        var server = TestServer()
        var deviceA = SyncLocal(saves: [main: .value(game)])
        var deviceB = deviceA
        pass(&deviceA, &server)
        pass(&deviceB, &server)

        let (progress, history) = finished(game)
        deviceA = SyncLocal(progress: .value(progress), history: .value(history))  // `retireSave` emptied the slot
        let planA = pass(&deviceA, &server)
        // none | ended: A clears the server's copy of the finished game (with that copy's stamp).
        XCTAssertEqual(uploaded(planA, "save-main"), .save(slot: main, SyncedSave.tombstone(at: 1_700_000_500)))
        XCTAssertEqual(server.content("save-main"), .save(slot: main, SyncedSave.tombstone(at: 1_700_000_500)))

        // B learns the completion from the merged progress and history and retires its copy.
        let planB = pass(&deviceB, &server)
        XCTAssertEqual(planB.retireSlots, [main])
        XCTAssertEqual(planB.backUpSlots, [main])
        XCTAssertEqual(planB.uploads, [])
        XCTAssertNil(deviceB.saves[main])
        assertQuiet(deviceA, server)
        assertQuiet(deviceB, server)
        XCTAssertEqual(deviceA.progress, deviceB.progress)
        XCTAssertEqual(deviceA.saves, deviceB.saves)
        XCTAssertEqual(SyncDocuments.canonicalHistory(try XCTUnwrap(deviceA.history.readable)),
                       SyncDocuments.canonicalHistory(try XCTUnwrap(deviceB.history.readable)))
    }

    // MARK: - T5 (S5, blocker 3): one wire derivation, one size cap

    func testHeavyLocalSaveUploadsItsTrimmedWire() throws {
        let heavy = try heavySave(entries: GameState.undoLimit, changesPerEntry: 25)
        let slot = SaveSlot.key(for: heavy.request)
        var local = SyncLocal(saves: [slot: .value(heavy)])
        var server = TestServer()
        let plan = pass(&local, &server)
        let sent = try XCTUnwrap(upload(plan, SyncDocuments.saveKey(slot: slot)))
        XCTAssertLessThanOrEqual(sent.payload.count, SyncedSave.maxEncodedBytes)
        guard case .save(_, let entry)? = SyncDocuments.decode(sent), let synced = entry.save else {
            return XCTFail("upload does not decode")
        }
        XCTAssertLessThanOrEqual(synced.state.undoStack.count, SyncedSave.undoLimit)
        XCTAssertEqual(entry, wire(heavy))
        // wire(wire(x)) = wire(x), byte for byte.
        XCTAssertEqual(wire(synced).encoded(), wire(heavy).encoded())
        // It ties the server copy now: nothing is written, the local file keeps its 500 entries.
        XCTAssertEqual(local.saves[slot], .value(heavy))
        assertQuiet(local, server)
    }

    func testInvalidLocalIsSkipped() throws {
        var server = TestServer()
        server.put(.progress(levels([1])))
        server.put(.infinite(infiniteProgress(cursor: 3)))
        server.put(.history([record(endedAt: 10)]))

        var badProgress = levels([2])
        badProgress.records["classic/easy/2"]?.bestSeconds = int32Max + 1
        var badInfinite = infiniteProgress(cursor: 2)
        badInfinite.cursors["killer/easy"] = 0
        let badHistory = [record(endedAt: 20, seconds: int32Max + 1)]
        var huge: [String: LevelRecord] = [:]
        for k in 0..<20_000 {
            huge["classic/easy/\(100_000 + k)"] = LevelRecord(completed: true, bestSeconds: 35_999, hints: 99)
        }
        let cases: [(String, SyncLocal)] = [
            ("progress", SyncLocal(progress: .value(badProgress))),
            ("progress", SyncLocal(progress: .value(LevelProgress(records: huge)))),
            ("infinite", SyncLocal(infinite: .value(badInfinite))),
            ("history", SyncLocal(history: .value(badHistory))),
        ]
        for (key, local) in cases {
            let plan = SyncPlanner.plan(local: local, server: server.all, pinnedSlots: [])
            assertUntouched(plan, key, .invalidLocal)
            XCTAssertEqual(plan.exchangeResult.skipped[key], .invalidLocal)
        }

        // Saves: a number outside §6, and a save in a slot its request does not map to (an ended one is not
        // retired either).
        let outOfRange = save(elapsed: int32Max + 1)
        let misplaced = save(.level(3))
        let (progress, history) = finished(misplaced)
        let savesCases: [(String, SyncLocal)] = [
            ("save-main", SyncLocal(saves: [main: .value(outOfRange)])),
            ("save-inf-classic-easy", SyncLocal(progress: .value(progress), history: .value(history),
                                                saves: [infEasy: .value(misplaced)])),
        ]
        for (key, local) in savesCases {
            let plan = SyncPlanner.plan(local: local, server: [], pinnedSlots: [])
            assertUntouched(plan, key, .invalidLocal)
        }
    }

    // MARK: - T7 (blocker 2): one history document, one cap

    func testDuplicateAppendDoesNotLoseARowAcrossDevices() throws {
        let november = record(endedAt: 1_762_000_000, level: 1)
        var rows: [HistoryRecord] = [november]
        for k in 0..<(HistoryLog.maxRecords - 1) {
            rows.append(record(endedAt: 1_764_600_000 + 60 * k, level: 2))
        }
        var full = HistoryLog()
        for r in rows {
            full.append(r)
        }
        XCTAssertEqual(full.records.count, HistoryLog.maxRecords)

        var server = TestServer()
        server.put(.history(rows))
        var deviceB = SyncLocal(history: .value(full.records))

        // Device A appends a record whose sync id it already holds (a replayed completion): November is evicted.
        var logA = full
        logA.append(rows[500])
        XCTAssertEqual(logA.records.count, HistoryLog.maxRecords)
        XCTAssertNotEqual(logA.records.first?.endedAt, november.endedAt)
        var deviceA = SyncLocal(history: .value(logA.records))

        let planA = pass(&deviceA, &server)
        XCTAssertNotNil(planA.history)  // November comes back
        XCTAssertNil(upload(planA, "history"))  // the server already holds the right 1 000 rows
        let expected = SyncDocuments.canonicalHistory(rows)
        XCTAssertEqual(expected.count, HistoryLog.maxRecords)
        XCTAssertEqual(SyncDocuments.canonicalHistory(try XCTUnwrap(deviceA.history.readable)), expected)
        XCTAssertEqual(server.content("history"), .history(expected))

        let planB = pass(&deviceB, &server)
        XCTAssertNil(planB.history)
        XCTAssertEqual(planB.uploads, [])
        XCTAssertEqual(SyncDocuments.canonicalHistory(try XCTUnwrap(deviceB.history.readable)), expected)
        assertQuiet(deviceA, server)
        assertQuiet(deviceB, server)
    }

    // MARK: - T8 (§6): stamps

    /// The rule a device writes stamps with (§6; for saves it is one line in `AppModel.storeSave`, Y3a; for streaks
    /// `InfiniteStats.nextStreakStamp`): `min(maxStamp, max(now, previous + 1))`.
    private func nextStamp(previous: Int, now: Int) -> Int {
        return min(SyncedSave.maxStamp, max(now, previous + 1))
    }

    func testContinuedSaveWithTheClockSetBackWinsOverItsSource() throws {
        let fastClock = 2_000_000_000
        let now = 1_700_000_000
        let source = save(.level(3), updatedAt: fastClock, elapsed: 300)
        var server = TestServer()
        server.put(.save(slot: main, wire(source)))

        // This device took the save over and played on; its clock is behind the stamp it continues.
        var continued = try XCTUnwrap(wire(source).save)
        continued.elapsedSeconds = 360
        continued.updatedAt = nextStamp(previous: fastClock, now: now)
        XCTAssertGreaterThan(try XCTUnwrap(continued.updatedAt), fastClock)
        var local = SyncLocal(saves: [main: .value(continued)])
        let plan = pass(&local, &server)
        XCTAssertEqual(uploaded(plan, "save-main"), .save(slot: main, wire(continued)))
        XCTAssertEqual(plan.writeSaves, [:])
        assertQuiet(local, server)

        // At the ceiling the stamp stays in range and the tie-break (longer play) decides.
        let ceiling = save(.level(3), updatedAt: SyncedSave.maxStamp, elapsed: 300)
        var atCeiling = ceiling
        atCeiling.elapsedSeconds = 420
        atCeiling.updatedAt = nextStamp(previous: SyncedSave.maxStamp, now: now)
        XCTAssertEqual(atCeiling.updatedAt, SyncedSave.maxStamp)
        let tie = SyncPlanner.plan(local: SyncLocal(saves: [main: .value(atCeiling)]),
                                   server: [try saveDoc(wire(ceiling), tag: "r")], pinnedSlots: [])
        XCTAssertEqual(uploaded(tie, "save-main"), .save(slot: main, wire(atCeiling)))
    }

    func testContinuedStreakWithTheClockSetBackWins() throws {
        let fastClock = 2_000_000_000
        var remote = InfiniteProgress()
        for index in 1...5 {
            remote.recordCompleted(mode: .classic, difficulty: easy, index: index, seconds: 200, assisted: false,
                                   now: fastClock + index)
        }
        var server = TestServer()
        server.put(.infinite(remote))
        var mine = remote
        mine.recordCompleted(mode: .classic, difficulty: easy, index: 6, seconds: 200, assisted: true,
                             now: 1_700_000_000)
        XCTAssertEqual(mine.stats["classic/easy"]?.streakAt, fastClock + 6)
        var local = SyncLocal(infinite: .value(mine))
        let plan = pass(&local, &server)
        guard case .infinite(let sent)? = uploaded(plan, "infinite") else {
            return XCTFail("no infinite upload")
        }
        XCTAssertEqual(sent.stats["classic/easy"]?.currentStreak, 0)  // the assisted puzzle reset it
        XCTAssertEqual(sent.cursors["classic/easy"], 7)
        assertQuiet(local, server)
    }

    func testStampsAreNeverComparedWithTheClock() throws {
        // A stamp at the end of the range is taken as it is: no deferral, no plausibility window.
        let future = save(.level(5), updatedAt: SyncedSave.maxStamp)
        let present = save(.level(4), updatedAt: 1_700_000_000)
        let written = SyncPlanner.plan(local: SyncLocal(saves: [main: .value(present)]),
                                       server: [try saveDoc(wire(future), tag: "r")], pinnedSlots: [])
        XCTAssertEqual(written.writeSaves, [main: try XCTUnwrap(wire(future).save)])
        XCTAssertEqual(written.backUpSlots, [main])

        var stats = infiniteProgress(cursor: 3)
        stats.stats["classic/easy"]?.streakAt = SyncedSave.maxStamp
        let merged = SyncPlanner.plan(local: SyncLocal(), server: [try doc(.infinite(stats), tag: "i")],
                                      pinnedSlots: [])
        XCTAssertEqual(merged.infinite, stats)
        XCTAssertEqual(merged.skipped, [:])
    }

    // MARK: - Determinism

    func testPlanIsAPureFunctionOfItsInputs() throws {
        let local = SyncLocal(progress: .value(levels([1, 6])), infinite: .value(infiniteProgress(cursor: 2)),
                              history: .value([record(endedAt: 20)]),
                              saves: [main: .value(save(updatedAt: 1_700_000_100)),
                                      infEasy: .value(save(.infinite(4)))])
        let server = [try doc(.progress(levels([1, 2])), tag: "p"),
                      try doc(.infinite(infiniteProgress(cursor: 5)), tag: "i"),
                      try doc(.history([record(endedAt: 10)]), tag: "h"),
                      try saveDoc(wire(save(.level(4), updatedAt: 1_700_000_900)), tag: "m")]
        let first = SyncPlanner.plan(local: local, server: server, pinnedSlots: [])
        XCTAssertEqual(SyncPlanner.plan(local: local, server: Array(server.reversed()), pinnedSlots: []), first)
        XCTAssertEqual(first.uploads.map { $0.document.key }, first.uploads.map { $0.document.key }.sorted())
    }
}
