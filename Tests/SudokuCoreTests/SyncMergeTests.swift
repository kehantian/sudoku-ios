import XCTest
import SudokuCore

/// Sync plan B2 / B3 (slice Y1): stamps, the derived history id, the pure merges and the synced size of a save.
final class SyncMergeTests: XCTestCase {

    private let rounds: Int = 400

    // MARK: - Fixtures and generators (tiny value ranges, so ties and duplicate ids are common)

    private let easy: Difficulty = Difficulty.preset(Preset.easy)

    private func baseSave(elapsed: Int = 312, noteMode: Bool = false, updatedAt: Int? = nil) -> SaveGame {
        let p = SamplePuzzles.classicFixture
        var s = GameState(puzzle: p)
        var empties: [Int] = []
        for i in 0..<81 where p.givens[i] == 0 { empties.append(i) }
        s.toggleNote(3, at: empties[0])
        s.setValue(p.solution[empties[1]], at: empties[1], countMistake: true)
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(3))
        return SaveGame(request: request, baseSeed: 0x0123_4567_89AB_CDEF, state: s, elapsedSeconds: elapsed,
                        noteMode: noteMode, selectedCell: nil, assisted: false, startedAt: 1_700_000_000,
                        updatedAt: updatedAt)
    }

    private func randomLevelRecord(_ rng: inout SplitMix64) -> LevelRecord {
        return LevelRecord(completed: rng.below(2) == 1, bestSeconds: rng.below(4) - 1, hints: rng.below(3))
    }

    private func randomLevelRecords(_ rng: inout SplitMix64) -> [String: LevelRecord] {
        var result: [String: LevelRecord] = [:]
        for key in ["classic/easy/1", "classic/easy/2", "killer/hard/7"] where rng.below(2) == 1 {
            result[key] = randomLevelRecord(&rng)
        }
        return result
    }

    private func randomStats(_ rng: inout SplitMix64) -> InfiniteStats {
        let stamp: Int? = rng.below(3) == 0 ? nil : rng.below(2)
        return InfiniteStats(completed: rng.below(3), currentStreak: rng.below(3), bestStreak: rng.below(3),
                             bestSeconds: rng.below(4) - 1, totalSeconds: rng.below(3), streakAt: stamp)
    }

    private func randomInfinite(_ rng: inout SplitMix64) -> InfiniteProgress {
        var p = InfiniteProgress()
        for key in ["classic/easy", "killer/custom"] where rng.below(2) == 1 {
            p.stats[key] = randomStats(&rng)
        }
        for key in ["classic/easy", "killer/custom-m4-g0"] where rng.below(2) == 1 {
            p.cursors[key] = rng.below(4)
        }
        return p
    }

    private func randomHistoryRecord(_ rng: inout SplitMix64) -> HistoryRecord {
        let outcome: HistoryOutcome = rng.below(2) == 0 ? HistoryOutcome.completed : HistoryOutcome.skipped
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(1 + rng.below(2)))
        // 16 possible ids; `hints` and `newBest` are outside the id, so equal ids with different fields occur.
        return HistoryRecord(seq: rng.below(9), outcome: outcome, request: request, baseSeedHex: "000000000000BEEF",
                             startedAt: 50, endedAt: 100 + rng.below(4), seconds: 10,
                             mistakes: 0, hints: rng.below(2), assisted: false, errorHints: true,
                             newBest: rng.below(2) == 1, streak: nil)
    }

    private func randomHistory(_ rng: inout SplitMix64) -> [HistoryRecord] {
        var result: [HistoryRecord] = []
        let n = rng.below(10)
        for _ in 0..<n {
            result.append(randomHistoryRecord(&rng))
        }
        return result
    }

    private func randomSyncedSave(_ rng: inout SplitMix64) -> SyncedSave {
        let stamp = rng.below(3)
        if rng.below(3) == 0 {
            return SyncedSave.tombstone(at: stamp)
        }
        let save = baseSave(elapsed: 10 * rng.below(2), noteMode: rng.below(2) == 1, updatedAt: stamp)
        return SyncedSave(updatedAt: stamp, save: save)
    }

    /// merge(a, a) == a, merge(a, b) == merge(b, a), merge(merge(a, b), c) == merge(a, merge(b, c)).
    private func checkLaws<T: Equatable>(seed: UInt64, _ name: String, generate: (inout SplitMix64) -> T,
                                         merge: (T, T) -> T, file: StaticString = #filePath, line: UInt = #line) {
        var rng = SplitMix64(seed: seed)
        var distinctPairs = 0
        for round in 0..<rounds {
            let a = generate(&rng)
            let b = generate(&rng)
            let c = generate(&rng)
            if a != b { distinctPairs += 1 }
            XCTAssertEqual(merge(a, a), a, "\(name) idempotent, round \(round)", file: file, line: line)
            XCTAssertEqual(merge(a, b), merge(b, a), "\(name) commutative, round \(round)", file: file, line: line)
            XCTAssertEqual(merge(merge(a, b), c), merge(a, merge(b, c)), "\(name) associative, round \(round)",
                           file: file, line: line)
            let m = merge(a, b)
            XCTAssertEqual(merge(m, a), m, "\(name) absorbs a, round \(round)", file: file, line: line)
            XCTAssertEqual(merge(m, b), m, "\(name) absorbs b, round \(round)", file: file, line: line)
        }
        XCTAssertGreaterThan(distinctPairs, rounds / 4, "\(name): the generator is too narrow", file: file, line: line)
    }

    // MARK: - Laws

    func testLevelRecordLaws() {
        checkLaws(seed: 0xA1, "levelRecord", generate: { self.randomLevelRecord(&$0) },
                  merge: { SyncMerge.levelRecord($0, $1) })
        checkLaws(seed: 0xA2, "levelRecords", generate: { self.randomLevelRecords(&$0) },
                  merge: { SyncMerge.levelRecords($0, $1) })
        checkLaws(seed: 0xA3, "levelProgress", generate: { LevelProgress(records: self.randomLevelRecords(&$0)) },
                  merge: { SyncMerge.levelProgress($0, $1) })
    }

    func testInfiniteLaws() {
        checkLaws(seed: 0xB1, "infiniteStats", generate: { self.randomStats(&$0) },
                  merge: { SyncMerge.infiniteStats($0, $1) })
        checkLaws(seed: 0xB2, "infinite", generate: { self.randomInfinite(&$0) },
                  merge: { SyncMerge.infinite($0, $1) })
    }

    func testSaveSlotLaws() {
        checkLaws(seed: 0xC1, "saveSlot", generate: { self.randomSyncedSave(&$0) },
                  merge: { SyncMerge.saveSlot($0, $1) })
    }

    /// Raw history lists are not normalised (any seq, any order, duplicates), so the laws are stated on merged
    /// values; `limit` 5 exercises the trimming, the default limit the plain union.
    func testHistoryLaws() {
        for limit in [5, HistoryLog.maxRecords] {
            var rng = SplitMix64(seed: 0xD1 &+ UInt64(limit))
            var trimmed = 0
            var duplicateIDs = 0
            for round in 0..<rounds {
                let a = randomHistory(&rng)
                let b = randomHistory(&rng)
                let c = randomHistory(&rng)
                let ab = SyncMerge.history(a, b, limit: limit)
                let note = "limit \(limit), round \(round)"
                XCTAssertEqual(SyncMerge.history(a, a, limit: limit), SyncMerge.history(a, [], limit: limit), note)
                XCTAssertEqual(SyncMerge.history(ab, ab, limit: limit), ab, note)
                XCTAssertEqual(SyncMerge.history(ab, [], limit: limit), ab, note)
                XCTAssertEqual(ab, SyncMerge.history(b, a, limit: limit), note)
                XCTAssertEqual(SyncMerge.history(ab, c, limit: limit),
                               SyncMerge.history(a, SyncMerge.history(b, c, limit: limit), limit: limit), note)
                XCTAssertEqual(SyncMerge.history(ab, a, limit: limit), ab, note)

                // Shape: at most `limit`, unique ids, ascending by id, seq 1...n.
                XCTAssertLessThanOrEqual(ab.count, limit, note)
                var ids: [HistorySyncID] = []
                for (k, record) in ab.enumerated() {
                    XCTAssertEqual(record.seq, k + 1, note)
                    ids.append(record.syncID)
                }
                XCTAssertEqual(ids, Array(Set(ids)).sorted(), note)
                let all = Set((a + b).map { $0.syncID })
                XCTAssertEqual(ab.count, min(limit, all.count), note)
                // The kept ids are the newest ones.
                XCTAssertEqual(ids, Array(all.sorted().suffix(limit)), note)
                if all.count > limit { trimmed += 1 }
                if all.count < a.count + b.count { duplicateIDs += 1 }
            }
            XCTAssertGreaterThan(duplicateIDs, rounds / 10, "the generator makes too few duplicate ids")
            if limit == 5 {
                XCTAssertGreaterThan(trimmed, rounds / 10, "the generator never exceeds the limit")
            }
        }
    }

    // MARK: - Level records (B3 row 1)

    func testLevelRecordRule() {
        let marker = LevelRecord(completed: false, bestSeconds: 0, hints: 0)
        let slow = LevelRecord(completed: true, bestSeconds: 300, hints: 0)
        let fast = LevelRecord(completed: true, bestSeconds: 200, hints: 2)
        let fastClean = LevelRecord(completed: true, bestSeconds: 200, hints: 1)

        XCTAssertEqual(SyncMerge.levelRecord(marker, marker), marker)                 // played-only survives
        XCTAssertEqual(SyncMerge.levelRecord(marker, slow), slow)
        XCTAssertEqual(SyncMerge.levelRecord(slow, marker), slow)
        XCTAssertEqual(SyncMerge.levelRecord(slow, fast), fast)                       // that run's hints
        XCTAssertEqual(SyncMerge.levelRecord(fast, fastClean), fastClean)             // tie: fewer hints
        XCTAssertEqual(SyncMerge.levelRecord(fastClean, fast), fastClean)

        // A completed record without a time never hides a real time.
        let untimed = LevelRecord(completed: true, bestSeconds: 0, hints: 0)
        XCTAssertEqual(SyncMerge.levelRecord(untimed, fast), fast)
    }

    func testLevelRecordsUnionKeepsEveryKey() {
        let a: [String: LevelRecord] = [
            "classic/easy/1": LevelRecord(completed: true, bestSeconds: 120, hints: 0),
            "classic/easy/2": LevelRecord(completed: false, bestSeconds: 0, hints: 0),
        ]
        let b: [String: LevelRecord] = [
            "classic/easy/2": LevelRecord(completed: true, bestSeconds: 90, hints: 1),
            "killer/hard/5": LevelRecord(completed: true, bestSeconds: 700, hints: 3),
        ]
        let merged = SyncMerge.levelRecords(a, b)
        XCTAssertEqual(merged.count, 3)
        XCTAssertEqual(merged["classic/easy/1"], a["classic/easy/1"])
        XCTAssertEqual(merged["classic/easy/2"], b["classic/easy/2"])
        XCTAssertEqual(merged["killer/hard/5"], b["killer/hard/5"])
        XCTAssertEqual(SyncMerge.levelProgress(LevelProgress(records: a), LevelProgress(records: b)).totalCompleted(), 3)
    }

    // MARK: - Infinite (B3 rows 2-4)

    func testInfiniteStatsRule() {
        let a = InfiniteStats(completed: 5, currentStreak: 4, bestStreak: 4, bestSeconds: 200, totalSeconds: 900,
                              streakAt: 1000)
        let b = InfiniteStats(completed: 7, currentStreak: 1, bestStreak: 6, bestSeconds: 150, totalSeconds: 800,
                              streakAt: 2000)
        let m = SyncMerge.infiniteStats(a, b)
        XCTAssertEqual(m, InfiniteStats(completed: 7, currentStreak: 1, bestStreak: 6, bestSeconds: 150,
                                        totalSeconds: 900, streakAt: 2000))

        // No best time on one side: the positive one.
        let none = InfiniteStats(completed: 1, currentStreak: 0, bestStreak: 0, bestSeconds: 0, totalSeconds: 0)
        XCTAssertEqual(SyncMerge.infiniteStats(none, a).bestSeconds, 200)
        XCTAssertEqual(SyncMerge.infiniteStats(a, none).bestSeconds, 200)

        // A stamped streak beats an unstamped one, even a lower one.
        let unstamped = InfiniteStats(completed: 5, currentStreak: 9, bestStreak: 9)
        let stamped = InfiniteStats(completed: 5, currentStreak: 0, bestStreak: 9, streakAt: 1)
        XCTAssertEqual(SyncMerge.infiniteStats(unstamped, stamped).currentStreak, 0)
        XCTAssertEqual(SyncMerge.infiniteStats(stamped, unstamped).streakAt, 1)

        // Equal stamps (or none on both sides): the lower streak.
        let tieHigh = InfiniteStats(currentStreak: 3, streakAt: 50)
        let tieLow = InfiniteStats(currentStreak: 2, streakAt: 50)
        XCTAssertEqual(SyncMerge.infiniteStats(tieHigh, tieLow).currentStreak, 2)
        XCTAssertEqual(SyncMerge.infiniteStats(tieLow, tieHigh).currentStreak, 2)
        XCTAssertEqual(SyncMerge.infiniteStats(InfiniteStats(currentStreak: 3), InfiniteStats(currentStreak: 2)),
                       InfiniteStats(currentStreak: 2))
    }

    func testInfiniteProgressRule() {
        var a = InfiniteProgress()
        a.cursors = ["classic/easy": 4, "killer/hard": 2]
        a.stats = ["classic/easy": InfiniteStats(completed: 3, currentStreak: 3, bestStreak: 3, bestSeconds: 120,
                                                 totalSeconds: 400)]
        var b = InfiniteProgress()
        b.cursors = ["classic/easy": 6, "classic/custom-c32-t3": 3]
        b.stats = ["killer/hard": InfiniteStats(completed: 1, currentStreak: 1, bestStreak: 1, bestSeconds: 500,
                                                totalSeconds: 500)]
        let m = SyncMerge.infinite(a, b)
        XCTAssertEqual(m.cursors, ["classic/easy": 6, "killer/hard": 2, "classic/custom-c32-t3": 3])
        // A bucket on one side only is kept as it is: the unstamped streak 3 is not zeroed by an empty bucket.
        XCTAssertEqual(m.stats["classic/easy"], a.stats["classic/easy"])
        XCTAssertEqual(m.stats["killer/hard"], b.stats["killer/hard"])
        XCTAssertEqual(m.schemaVersion, InfiniteProgress.currentVersion)
        XCTAssertEqual(SyncMerge.infinite(a, InfiniteProgress()), a)
    }

    // MARK: - Streak stamp (B2)

    func testRecordingWithoutNowWritesNoStamp() throws {
        var p = InfiniteProgress()
        p.recordCompleted(mode: .classic, difficulty: easy, index: 1, seconds: 300, assisted: false)
        p.recordSkipped(mode: .classic, difficulty: easy, index: 2)
        XCTAssertNil(p.stats(mode: .classic, difficulty: easy).streakAt)
        let json = String(decoding: try XCTUnwrap(p.encoded()), as: UTF8.self)
        XCTAssertFalse(json.contains("streakAt"))
    }

    func testRecordingWithNowStampsTheStreak() throws {
        var p = InfiniteProgress()
        p.recordCompleted(mode: .classic, difficulty: easy, index: 1, seconds: 300, assisted: false, now: 1000)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy),
                       InfiniteStats(completed: 1, currentStreak: 1, bestStreak: 1, bestSeconds: 300,
                                     totalSeconds: 300, streakAt: 1000))
        // A replayed (retired) index changes nothing, the stamp included.
        p.recordCompleted(mode: .classic, difficulty: easy, index: 1, seconds: 10, assisted: false, now: 5000)
        p.recordSkipped(mode: .classic, difficulty: easy, index: 1, now: 5000)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).streakAt, 1000)

        p.recordSkipped(mode: .classic, difficulty: easy, index: 2, now: 2000)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).currentStreak, 0)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).streakAt, 2000)

        // A clock set back never makes the stamp go backwards: one second after the previous stamp.
        p.recordCompleted(mode: .classic, difficulty: easy, index: 3, seconds: 100, assisted: false, now: 1500)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).currentStreak, 1)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).streakAt, 2001)
        // An unstamped call keeps the stamp.
        p.recordCompleted(mode: .classic, difficulty: easy, index: 4, seconds: 100, assisted: false)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).streakAt, 2001)

        // Round trip, and the stamp is in the file.
        let data = try XCTUnwrap(p.encoded())
        XCTAssertEqual(InfiniteProgress.decode(data), p)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"streakAt\":2001"))
    }

    /// Y2 redesign §6: a written streak stamp never leaves `0...SyncedSave.maxStamp`, whatever the clock says.
    func testStreakStampStaysWithinTheSyncRange() throws {
        var p = InfiniteProgress()
        let hard: Difficulty = Difficulty.preset(Preset.hard)
        p.recordCompleted(mode: .classic, difficulty: easy, index: 1, seconds: 100, assisted: false,
                          now: SyncedSave.maxStamp + 10)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).streakAt, SyncedSave.maxStamp)
        // At the ceiling "one second after the previous stamp" stays at the ceiling.
        p.recordCompleted(mode: .classic, difficulty: easy, index: 2, seconds: 100, assisted: false,
                          now: SyncedSave.maxStamp - 5)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).streakAt, SyncedSave.maxStamp)
        p.recordSkipped(mode: .classic, difficulty: easy, index: 3, now: Int.max)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).streakAt, SyncedSave.maxStamp)
        // A clock before 1970 writes 0.
        p.recordSkipped(mode: .classic, difficulty: hard, index: 1, now: -100)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: hard).streakAt, 0)
        p.recordSkipped(mode: .classic, difficulty: hard, index: 2, now: -50)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: hard).streakAt, 1)
        // So the document stays uploadable.
        XCTAssertNotNil(SyncDocuments.encode(.infinite(p)))
    }

    // MARK: - Old files (written before the optional fields existed)

    func testOldInfiniteFileDecodesAndReencodesUnchanged() throws {
        let old = #"{"cursors":{"classic/easy":4},"schemaVersion":1,"stats":{"classic/easy":{"bestSeconds":120,"bestStreak":3,"completed":3,"currentStreak":3,"totalSeconds":400}}}"#
        let p = try XCTUnwrap(InfiniteProgress.decode(Data(old.utf8)))
        XCTAssertNil(p.stats["classic/easy"]?.streakAt)
        XCTAssertEqual(p.stats["classic/easy"]?.currentStreak, 3)
        // `JSONEncoder` writes "/" as "\/" (no `.withoutEscapingSlashes` in `encoded()`); apart from that the file
        // is written back unchanged.
        let written = String(decoding: try XCTUnwrap(p.encoded()), as: UTF8.self)
        XCTAssertEqual(written.replacingOccurrences(of: "\\/", with: "/"), old)
        XCTAssertFalse(written.contains("streakAt"))
        XCTAssertEqual(InfiniteProgress.decode(Data(written.utf8)), p)

        // An unreadable stamp does not discard the bucket.
        let odd = #"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":{"completed":2,"streakAt":"soon"}}}"#
        let q = try XCTUnwrap(InfiniteProgress.decode(Data(odd.utf8)))
        XCTAssertEqual(q.stats["classic/easy"]?.completed, 2)
        XCTAssertNil(q.stats["classic/easy"]?.streakAt)
    }

    /// Y3a (§4 S3, §10): the strict local check. A file the tolerant reader takes in full is fully decodable; one it
    /// reads only in part (a malformed map silently emptied, a malformed field zeroed) or from a newer schema is not.
    func testInfiniteIsFullyDecodable() throws {
        let old = #"{"cursors":{"classic/easy":4},"schemaVersion":1,"stats":{"classic/easy":{"bestSeconds":120,"bestStreak":3,"completed":3,"currentStreak":3,"totalSeconds":400}}}"#
        XCTAssertTrue(InfiniteProgress.isFullyDecodable(Data(old.utf8)))
        var stamped = try XCTUnwrap(InfiniteProgress.decode(Data(old.utf8)))
        stamped.recordSkipped(mode: .classic, difficulty: .preset(.easy), index: 4, now: 1_700_000_000)
        XCTAssertTrue(InfiniteProgress.isFullyDecodable(try XCTUnwrap(stamped.encoded())))
        XCTAssertTrue(InfiniteProgress.isFullyDecodable(try XCTUnwrap(InfiniteProgress().encoded())))

        let partialMap = #"{"cursors":{"classic/easy":4},"schemaVersion":1,"stats":{"classic/easy":5}}"#
        XCTAssertNotNil(InfiniteProgress.decode(Data(partialMap.utf8)))
        XCTAssertFalse(InfiniteProgress.isFullyDecodable(Data(partialMap.utf8)))
        let oddStamp = #"{"cursors":{},"schemaVersion":1,"stats":{"classic/easy":{"completed":2,"streakAt":"soon"}}}"#
        XCTAssertFalse(InfiniteProgress.isFullyDecodable(Data(oddStamp.utf8)))
        let newer = #"{"cursors":{},"schemaVersion":2,"stats":{}}"#
        XCTAssertFalse(InfiniteProgress.isFullyDecodable(Data(newer.utf8)))
        XCTAssertFalse(InfiniteProgress.isFullyDecodable(Data("garbage".utf8)))
    }

    func testOldHistoryFileDecodesAndHasAnID() throws {
        let old = #"{"records":[{"assisted":false,"baseSeedHex":"0123456789ABCDEF","endedAt":1700000312,"errorHints":true,"hints":0,"mistakes":1,"newBest":true,"outcome":"completed","request":{"difficulty":{"preset":{"_0":"easy"}},"mode":"classic","source":{"kind":"level","level":3}},"seconds":312,"seq":1,"startedAt":1700000000}],"schemaVersion":1}"#
        let log = try XCTUnwrap(HistoryLog.decode(Data(old.utf8)))
        XCTAssertEqual(log.droppedOnDecode, 0)
        let record = try XCTUnwrap(log.records.first)
        XCTAssertEqual(record.syncID.text, "1700000312-A45F0881E29292AF")
        // No stored field was added: the file is written back byte for byte.
        XCTAssertEqual(String(decoding: try XCTUnwrap(log.encoded()), as: UTF8.self), old)
    }

    // MARK: - History id (B2)

    private func record(_ outcome: HistoryOutcome, _ request: GenerationRequest, seed: UInt64, startedAt: Int?,
                        endedAt: Int, seconds: Int, seq: Int = 0, hints: Int = 0, newBest: Bool = false) -> HistoryRecord {
        return HistoryRecord(seq: seq, outcome: outcome, request: request, baseSeedHex: SaveGame.hex(seed),
                             startedAt: startedAt, endedAt: endedAt, seconds: seconds, mistakes: 0, hints: hints,
                             assisted: hints > 0, errorHints: true, newBest: newBest, streak: nil)
    }

    /// Golden values: FNV-1a 64 of the canonical strings, computed outside Swift. They are the identity of
    /// uploaded records and must never change.
    func testHistoryIDGoldens() {
        let level = record(.completed, GenerationRequest(mode: .classic, difficulty: easy, source: .level(3)),
                           seed: 0x0123_4567_89AB_CDEF, startedAt: 1_700_000_000, endedAt: 1_700_000_312, seconds: 312)
        XCTAssertEqual(level.syncCanonical, "completed|classic|easy|level:3|0123456789ABCDEF|1700000000|312")
        XCTAssertEqual(level.syncID, HistorySyncID(endedAt: 1_700_000_312, hash: 0xA45F_0881_E292_92AF))
        XCTAssertEqual(level.syncID.text, "1700000312-A45F0881E29292AF")

        let killer = GenerationRequest(mode: .killer, difficulty: .customKiller(KillerCustom(maxCageSize: 4, givens: 0)),
                                       source: .infinite(12))
        let skipped = record(.skipped, killer, seed: 0xBEEF, startedAt: nil, endedAt: 1_700_000_900, seconds: 75)
        XCTAssertEqual(skipped.syncCanonical, "skipped|killer|custom-m4-g0|infinite:12|000000000000BEEF|-|75")
        XCTAssertEqual(skipped.syncID.hash, 0xFD22_B50A_0490_4DA1)

        let custom = GenerationRequest(mode: .classic, difficulty: .customClassic(ClassicCustom(clues: 32, maxTechnique: 3)),
                                       source: .random(UInt64.max))
        let abandoned = record(.abandoned, custom, seed: 42, startedAt: 1_699_999_000, endedAt: 1_699_999_100, seconds: 61)
        XCTAssertEqual(abandoned.syncCanonical,
                       "abandoned|classic|custom-c32-t3|random:FFFFFFFFFFFFFFFF|000000000000002A|1699999000|61")
        XCTAssertEqual(abandoned.syncID.hash, 0x77EC_B331_E9CE_9ABE)
    }

    func testHistoryIDIgnoresSeqAndOrdersByEndedAt() {
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(3))
        let a = record(.completed, request, seed: 1, startedAt: 10, endedAt: 100, seconds: 90, seq: 4)
        var b = a
        b.seq = 77
        b.hints = 2
        b.newBest = true
        XCTAssertEqual(a.syncID, b.syncID)                       // seq and counters are not identity
        var c = a
        c.seconds = 91
        XCTAssertNotEqual(a.syncID, c.syncID)
        var d = a
        d.endedAt = 101
        XCTAssertNotEqual(a.syncID, d.syncID)
        XCTAssertLessThan(a.syncID, d.syncID)
        XCTAssertLessThan(HistorySyncID(endedAt: 5, hash: UInt64.max), HistorySyncID(endedAt: 6, hash: 0))
        XCTAssertLessThan(HistorySyncID(endedAt: 5, hash: 1), HistorySyncID(endedAt: 5, hash: 2))
    }

    // MARK: - History merge (B3 row 5)

    func testHistoryUnionDedupesAndRenumbers() {
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(3))
        let r1 = record(.completed, request, seed: 1, startedAt: 10, endedAt: 100, seconds: 90, seq: 1)
        let r2 = record(.completed, request, seed: 1, startedAt: 110, endedAt: 200, seconds: 80, seq: 2)
        let r3 = record(.abandoned, request, seed: 1, startedAt: 210, endedAt: 300, seconds: 70, seq: 1)
        var r2OnB = r2
        r2OnB.seq = 9                                             // the same game, another device's list position
        let merged = SyncMerge.history([r1, r2], [r3, r2OnB])
        XCTAssertEqual(merged.map { $0.endedAt }, [100, 200, 300])
        XCTAssertEqual(merged.map { $0.seq }, [1, 2, 3])
        XCTAssertEqual(merged.map { $0.outcome }, [.completed, .completed, .abandoned])

        // `append` continues the renumbered list.
        var appended = HistoryLog(records: merged)
        appended.append(record(.completed, request, seed: 1, startedAt: 310, endedAt: 400, seconds: 60))
        XCTAssertEqual(appended.records.last?.seq, 4)
    }

    func testHistoryKeepsTheNewestRecords() {
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(1))
        var a: [HistoryRecord] = []
        var b: [HistoryRecord] = []
        for k in 0..<700 {
            a.append(record(.completed, request, seed: 1, startedAt: nil, endedAt: 1000 + 2 * k, seconds: 30, seq: k + 1))
            b.append(record(.completed, request, seed: 2, startedAt: nil, endedAt: 1001 + 2 * k, seconds: 30, seq: k + 1))
        }
        let merged = SyncMerge.history(a, b)
        XCTAssertEqual(merged.count, HistoryLog.maxRecords)
        XCTAssertEqual(merged.first?.endedAt, 1000 + 400)         // the oldest 400 of 1 400 are dropped
        XCTAssertEqual(merged.last?.endedAt, 1001 + 2 * 699)
        XCTAssertEqual(merged.first?.seq, 1)
        XCTAssertEqual(merged.last?.seq, HistoryLog.maxRecords)
        XCTAssertEqual(SyncMerge.history(a, b, limit: 0), [])
        XCTAssertEqual(SyncMerge.history(a, b, limit: -3), [])
    }

    /// One id, different counters: the same record wins whichever side it comes from.
    func testHistorySameIDDifferentFieldsIsDeterministic() {
        let request = GenerationRequest(mode: .classic, difficulty: easy, source: .level(3))
        let plain = record(.completed, request, seed: 1, startedAt: 10, endedAt: 100, seconds: 90)
        let best = record(.completed, request, seed: 1, startedAt: 10, endedAt: 100, seconds: 90, newBest: true)
        XCTAssertEqual(plain.syncID, best.syncID)
        let ab = SyncMerge.history([plain], [best])
        let ba = SyncMerge.history([best], [plain])
        XCTAssertEqual(ab.count, 1)
        XCTAssertEqual(ab, ba)
        XCTAssertEqual(SyncMerge.history([plain, best], []), ab)
        XCTAssertEqual(SyncMerge.history([best, plain], []), ab)
    }

    // MARK: - Save slot (B3 row 6)

    func testSaveSlotRule() {
        let older = SyncedSave(updatedAt: 100, save: baseSave(elapsed: 900, updatedAt: 100))
        let newer = SyncedSave(updatedAt: 200, save: baseSave(elapsed: 50, updatedAt: 200))
        XCTAssertEqual(SyncMerge.saveSlot(older, newer), newer)   // the later stamp wins as a whole
        XCTAssertEqual(SyncMerge.saveSlot(newer, older), newer)

        // A tombstone competes like a save.
        XCTAssertEqual(SyncMerge.saveSlot(older, SyncedSave.tombstone(at: 150)), SyncedSave.tombstone(at: 150))
        XCTAssertEqual(SyncMerge.saveSlot(SyncedSave.tombstone(at: 150), newer), newer)
        // Equal stamps: nothing is deleted.
        XCTAssertEqual(SyncMerge.saveSlot(SyncedSave.tombstone(at: 200), newer), newer)
        XCTAssertEqual(SyncMerge.saveSlot(newer, SyncedSave.tombstone(at: 200)), newer)

        // Equal stamps: the larger play time; then the bytes, the same winner from both sides.
        let longer = SyncedSave(updatedAt: 200, save: baseSave(elapsed: 60, updatedAt: 200))
        XCTAssertEqual(SyncMerge.saveSlot(newer, longer), longer)
        XCTAssertEqual(SyncMerge.saveSlot(longer, newer), longer)
        let twin = SyncedSave(updatedAt: 200, save: baseSave(elapsed: 60, noteMode: true, updatedAt: 200))
        XCTAssertNotEqual(twin, longer)
        let winner = SyncMerge.saveSlot(twin, longer)
        XCTAssertEqual(SyncMerge.saveSlot(longer, twin), winner)
        XCTAssertTrue(winner == twin || winner == longer)
    }

    func testSyncedSaveStampAndCoding() throws {
        // A save from before sync takes the fallback stamp (its file date); a stamped one keeps its own.
        let unstamped = SyncedSave(syncing: baseSave(), fallbackUpdatedAt: 1_700_000_400)
        XCTAssertEqual(unstamped.updatedAt, 1_700_000_400)
        XCTAssertEqual(unstamped.save?.updatedAt, 1_700_000_400)
        let stamped = SyncedSave(syncing: baseSave(updatedAt: 1_700_000_900), fallbackUpdatedAt: 5)
        XCTAssertEqual(stamped.updatedAt, 1_700_000_900)
        XCTAssertFalse(stamped.isTombstone)
        // A small save is not trimmed.
        XCTAssertEqual(stamped.save?.state, baseSave().state)

        let data = try XCTUnwrap(stamped.encoded())
        XCTAssertEqual(SyncedSave.decode(data), stamped)

        let tombstone = SyncedSave.tombstone(at: 77)
        XCTAssertTrue(tombstone.isTombstone)
        let tombData = try XCTUnwrap(tombstone.encoded())
        XCTAssertEqual(String(decoding: tombData, as: UTF8.self), #"{"save":null,"updatedAt":77}"#)
        XCTAssertEqual(SyncedSave.decode(tombData), tombstone)

        // Unreadable payloads are nil, never a tombstone.
        XCTAssertNil(SyncedSave.decode(Data("nope".utf8)))
        XCTAssertNil(SyncedSave.decode(Data(#"{"save":{"schemaVersion":2},"updatedAt":5}"#.utf8)))
        XCTAssertNil(SyncedSave.decode(Data(#"{"save":null}"#.utf8)))
        XCTAssertNil(SyncedSave.decode(Data(#"{"updatedAt":77}"#.utf8)))
        // A structurally invalid save (negative clock) is rejected like `SaveCodec.decode` does.
        let invalid = SyncedSave(updatedAt: 5, save: baseSave(elapsed: -1))
        XCTAssertNil(SyncedSave.decode(try XCTUnwrap(invalid.encoded())))
    }

    func testSyncedSaveRejectsBareStampedSave() throws {
        let save = baseSave(updatedAt: 200)
        let data = try SaveCodec.encode(save)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"updatedAt\":200"))
        XCTAssertEqual(SaveCodec.decode(data), save)
        XCTAssertNil(SyncedSave.decode(data))
    }

    func testSyncedSavePreservesEnvelopeStampAfterLocalRoundTrip() throws {
        let remote = SyncedSave(updatedAt: 200, save: baseSave(updatedAt: 100))
        let local = SyncedSave(syncing: baseSave(updatedAt: 150), fallbackUpdatedAt: 0)
        let remoteData = try XCTUnwrap(remote.encoded())
        let decoded = try XCTUnwrap(SyncedSave.decode(remoteData))
        let winner = SyncMerge.saveSlot(local, decoded)
        XCTAssertEqual(winner, decoded)
        XCTAssertEqual(winner.updatedAt, 200)
        let snapshot = try XCTUnwrap(winner.save)
        XCTAssertEqual(snapshot.updatedAt, 200)

        let localData = try SaveCodec.encode(snapshot)
        let reloaded = try XCTUnwrap(SaveCodec.decode(localData))
        let rewrapped = SyncedSave(syncing: reloaded, fallbackUpdatedAt: 0)
        XCTAssertEqual(rewrapped, winner)
        XCTAssertEqual(SyncMerge.saveSlot(rewrapped, SyncedSave.tombstone(at: 175)), winner)
    }

    // MARK: - Sizes (B1: measured, not estimated)

    /// A save whose undo stack holds `entries` entries of `changesPerEntry` changes, each with the longest JSON
    /// form (two-digit index, all nine notes, digit 9). Built through the JSON, as `undoStack` has no setter.
    private func heavySave(mode: GameMode, entries: Int, changesPerEntry: Int) throws -> SaveGame {
        let puzzle: Puzzle = mode == .killer ? SamplePuzzles.killerFixture : SamplePuzzles.classicFixture
        var state = GameState(puzzle: puzzle)
        for i in 0..<81 {
            state.setNotes(Board.allDigits, at: i)                // every empty cell carries all nine notes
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
        XCTAssertEqual(heavy.state.undoStack.first?.changes.count, changesPerEntry)
        return heavy
    }

    /// Today's largest undo entry: the cell, its 20 peers and up to 4 more cells of a 5-cell cage.
    func testWorstCaseSaveSizes() throws {
        for mode in [GameMode.classic, GameMode.killer] {
            let heavy = try heavySave(mode: mode, entries: GameState.undoLimit, changesPerEntry: 25)
            let local = try SaveCodec.encode(heavy)
            // The local file (plan B1 estimated about 0.5 MB): under the 1 MB a single record could hold.
            XCTAssertLessThan(local.count, 1_000_000, "\(mode) local \(local.count)")
            XCTAssertGreaterThan(local.count, SyncedSave.maxEncodedBytes, "the fixture is not heavy")

            let synced = SyncedSave(syncing: heavy, fallbackUpdatedAt: 0)
            let data = try XCTUnwrap(synced.encoded())
            XCTAssertLessThanOrEqual(data.count, SyncedSave.maxEncodedBytes, "\(mode) synced \(data.count)")
            let kept = try XCTUnwrap(synced.save)
            // The newest 100 entries fit without further trimming; everything else is untouched.
            XCTAssertEqual(kept.state.undoStack.count, SyncedSave.undoLimit)
            XCTAssertEqual(kept.state.undoStack, Array(heavy.state.undoStack.suffix(SyncedSave.undoLimit)))
            XCTAssertEqual(kept.state.cells, heavy.state.cells)
            XCTAssertEqual(kept.state.puzzle, heavy.state.puzzle)
            XCTAssertEqual(kept.elapsedSeconds, heavy.elapsedSeconds)
            XCTAssertEqual(kept.updatedAt, 1_700_086_399)
            XCTAssertEqual(synced.updatedAt, 1_700_086_399)
            XCTAssertEqual(SyncedSave.decode(data), synced)
            // The local save is not changed by making the copy.
            XCTAssertEqual(heavy.state.undoStack.count, GameState.undoLimit)
        }
    }

    /// Undo entries that touch all 81 cells (a future "fill all notes" action): the copy still fits, with fewer
    /// undo entries.
    func testSyncedSaveStaysUnderTheCapWithHugeUndoEntries() throws {
        let heavy = try heavySave(mode: .killer, entries: GameState.undoLimit, changesPerEntry: 81)
        let synced = SyncedSave(syncing: heavy, fallbackUpdatedAt: 0)
        let data = try XCTUnwrap(synced.encoded())
        XCTAssertLessThanOrEqual(data.count, SyncedSave.maxEncodedBytes, "synced \(data.count)")
        let kept = try XCTUnwrap(synced.save)
        XCTAssertLessThan(kept.state.undoStack.count, SyncedSave.undoLimit)
        XCTAssertGreaterThan(kept.state.undoStack.count, 0)
        XCTAssertEqual(kept.state.cells, heavy.state.cells)
        XCTAssertEqual(SyncedSave.decode(data), synced)
    }

    func testKeepingNewestUndo() {
        let p = SamplePuzzles.classicFixture
        var s = GameState(puzzle: p)
        var empties: [Int] = []
        for i in 0..<81 where p.givens[i] == 0 { empties.append(i) }
        for k in 0..<6 {
            s.toggleNote(UInt8(1 + k), at: empties[0])
        }
        XCTAssertEqual(s.undoStack.count, 6)
        XCTAssertEqual(s.keepingNewestUndo(10), s)
        XCTAssertEqual(s.keepingNewestUndo(6), s)
        let two = s.keepingNewestUndo(2)
        XCTAssertEqual(two.undoStack, Array(s.undoStack.suffix(2)))
        XCTAssertEqual(two.cells, s.cells)
        XCTAssertEqual(s.keepingNewestUndo(0).undoStack, [])
        XCTAssertEqual(s.keepingNewestUndo(-1).undoStack, [])
        // Undo on the trimmed copy reverts the same action as on the original.
        var original = s
        var copy = two
        XCTAssertEqual(copy.undo(), original.undo())
        XCTAssertEqual(copy.cells, original.cells)
    }

    /// Plan B1's other worst cases, measured: 2 400 level records and 1 000 history records. Y2 redesign §12 (T5):
    /// each file stays below the 700 KB document cap (`SyncDocumentsTests` checks the payloads themselves).
    func testWorstCaseProgressAndHistorySizes() throws {
        var progress = LevelProgress()
        // Sudoku modes here; the three-mode worst case (minefield included) is in MineSyncTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            for preset in Preset.allCases {
                for level in 1...LevelCatalog.levelCount {
                    progress.markCompleted(mode: mode, preset: preset, level: level, seconds: 35_999, hints: 99)
                }
            }
        }
        let progressData = try XCTUnwrap(progress.encoded())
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
        let merged = SyncMerge.history(records, [])
        XCTAssertEqual(merged.count, HistoryLog.maxRecords)
        let historyData = try XCTUnwrap(HistoryLog(records: merged).encoded())
        XCTAssertLessThan(historyData.count, SyncDocuments.maxPayloadBytes, "history \(historyData.count)")
    }
}
