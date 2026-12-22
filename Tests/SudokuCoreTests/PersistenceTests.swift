import XCTest
import SudokuCore

/// Core persistence models and the v0.1 -> v0.2 migration (PLAN-v2 §8, §9.1).
final class PersistenceTests: XCTestCase {

    // MARK: - v0.1 literals (exact shapes v0.1 wrote)

    private static let v01Settings: String =
        #"{"classicCustom":{"clues":30,"maxTechnique":5},"highlightErrors":false,"killerCustom":{"givens":4,"maxCageSize":3},"lastMode":"killer"}"#

    private static let v01Progress: String =
        #"{"classic/easy/1":{"bestSeconds":185,"completed":true,"hints":0},"classic/easy/8":{"bestSeconds":0,"completed":false,"hints":0}}"#

    /// Schema-1 `current.json` (the same literal as `SaveCodecTests.v1Literal`).
    private static let v01Save: String = #"{"baseSeedHex":"0123456789ABCDEF","elapsedSeconds":312,"noteMode":true,"request":{"difficulty":{"preset":{"_0":"easy"}},"mode":"classic","source":{"kind":"level","level":3}},"schemaVersion":1,"selectedCell":12,"state":{"cells":[{"isGiven":true,"isHinted":false,"notes":0,"value":1},{"isGiven":false,"isHinted":false,"notes":0,"value":8},{"isGiven":false,"isHinted":false,"notes":0,"value":9},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":37,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":1},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":8},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":true,"isHinted":false,"notes":0,"value":8},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":9},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":7},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":1},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":9},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":1}],"hintsUsed":0,"mistakes":1,"puzzle":{"cages":[],"givens":[1,0,0,3,0,0,0,2,0,2,0,4,0,0,5,0,3,0,0,6,5,0,1,2,0,0,0,8,4,0,0,2,0,0,0,0,0,0,0,6,0,4,0,0,0,0,0,0,0,3,0,0,6,8,0,0,0,9,5,0,7,4,0,0,3,0,1,0,0,6,0,9,0,5,0,0,0,6,0,0,1],"mode":"classic","solution":[1,8,9,3,6,7,5,2,4,2,7,4,8,9,5,1,3,6,3,6,5,4,1,2,8,9,7,8,4,6,5,2,1,9,7,3,7,9,3,6,8,4,2,1,5,5,2,1,7,3,9,4,6,8,6,1,8,9,5,3,7,4,2,4,3,2,1,7,8,6,5,9,9,5,7,2,4,6,3,8,1]},"undoStack":[{"changes":[{"index":4,"oldNotes":0,"oldValue":0}]}]}}"#

    // MARK: - Settings

    func testV01SettingsLiteralDecodesWithDefaults() throws {
        let settings = try XCTUnwrap(SettingsData.decode(Data(PersistenceTests.v01Settings.utf8)))
        XCTAssertEqual(settings.classicCustom.clues, 30)
        XCTAssertEqual(settings.classicCustom.maxTechnique, 5)
        XCTAssertFalse(settings.highlightErrors)
        XCTAssertEqual(settings.killerCustom.givens, 4)
        XCTAssertEqual(settings.killerCustom.maxCageSize, 3)
        XCTAssertEqual(settings.lastMode, .killer)
        XCTAssertTrue(settings.showTimer)
        XCTAssertTrue(settings.haptics)
        XCTAssertEqual(settings.appearance, .system)
        XCTAssertTrue(settings.idleHint)
        XCTAssertEqual(settings.schemaVersion, 1)
    }

    func testSettingsBadFieldKeepsOthers() throws {
        let json = #"{"appearance":"sepia","classicCustom":{"clues":30},"haptics":"no","highlightErrors":"off","killerCustom":{"givens":4,"maxCageSize":3},"lastMode":"sudoku","showTimer":false}"#
        let settings = try XCTUnwrap(SettingsData.decode(Data(json.utf8)))
        let d = SettingsData.defaults
        XCTAssertEqual(settings.highlightErrors, d.highlightErrors)
        XCTAssertEqual(settings.lastMode, d.lastMode)
        XCTAssertEqual(settings.classicCustom, d.classicCustom)
        XCTAssertEqual(settings.haptics, d.haptics)
        XCTAssertEqual(settings.appearance, d.appearance)
        XCTAssertEqual(settings.killerCustom, KillerCustom(maxCageSize: 3, givens: 4))
        XCTAssertFalse(settings.showTimer)

        // An empty object is all defaults (written by nobody, but harmless).
        var empty = try XCTUnwrap(SettingsData.decode(Data("{}".utf8)))
        XCTAssertEqual(empty.schemaVersion, 1)
        empty.schemaVersion = SettingsData.currentVersion
        XCTAssertEqual(empty, SettingsData.defaults)
        // Not an object at all: unreadable.
        XCTAssertNil(SettingsData.decode(Data("[1,2]".utf8)))
        XCTAssertNil(SettingsData.decode(Data("garbage".utf8)))
    }

    func testSettingsRoundTrip() throws {
        let settings = SettingsData(highlightErrors: false, lastMode: .killer,
                                    classicCustom: ClassicCustom(clues: 40, maxTechnique: 6),
                                    killerCustom: KillerCustom(maxCageSize: 3, givens: 7),
                                    showTimer: false, haptics: false, appearance: .dark)
        XCTAssertEqual(settings.schemaVersion, 2)
        let data = try XCTUnwrap(settings.encoded())
        XCTAssertEqual(SettingsData.decode(data), settings)
        // The four v0.1 keys are still written, so their shape never changes.
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["highlightErrors", "lastMode", "classicCustom", "killerCustom"] {
            XCTAssertNotNil(root[key], key)
        }
        XCTAssertEqual(root["lastMode"] as? String, "killer")
        XCTAssertEqual(root["appearance"] as? String, "dark")
        for appearance in AppearanceSetting.allCases {
            var other = SettingsData.defaults
            other.appearance = appearance
            XCTAssertEqual(SettingsData.decode(try XCTUnwrap(other.encoded())), other)
        }
    }

    /// APP-18: 自动提示 is additive. Files without the key (every file written before APP-18) and files with an
    /// unreadable value decode as on; off survives a round trip; the schema version stays 2.
    func testSettingsIdleHintDefaultAndRoundTrip() throws {
        XCTAssertTrue(SettingsData.defaults.idleHint)
        XCTAssertEqual(SettingsData.currentVersion, 2)
        let v2 = #"{"appearance":"dark","classicCustom":{"clues":30},"haptics":false,"highlightErrors":true,"killerCustom":{"givens":4,"maxCageSize":3},"lastMode":"classic","schemaVersion":2,"showTimer":true}"#
        let old = try XCTUnwrap(SettingsData.decode(Data(v2.utf8)))
        XCTAssertTrue(old.idleHint)
        XCTAssertFalse(old.haptics)
        XCTAssertEqual(old.appearance, .dark)
        let bad = try XCTUnwrap(SettingsData.decode(Data(#"{"idleHint":"off","haptics":false}"#.utf8)))
        XCTAssertTrue(bad.idleHint)
        XCTAssertFalse(bad.haptics)

        var off = SettingsData.defaults
        off.idleHint = false
        let data = try XCTUnwrap(off.encoded())
        let decoded = try XCTUnwrap(SettingsData.decode(data))
        XCTAssertFalse(decoded.idleHint)
        XCTAssertEqual(decoded, off)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["idleHint"] as? Bool, false)
        XCTAssertEqual(root["schemaVersion"] as? Int, 2)
        XCTAssertEqual(SettingsData(idleHint: false).idleHint, false)
    }

    /// Sync plan B2 / B5 (Y3b): 「iCloud 同步」 is additive. Files without the key (every file written before it) and
    /// files with an unreadable value decode as on; off survives a round trip; the other fields are untouched and the
    /// schema version stays 2.
    func testSettingsICloudSyncDefaultAndRoundTrip() throws {
        XCTAssertTrue(SettingsData.defaults.iCloudSync)
        XCTAssertEqual(SettingsData.currentVersion, 2)
        let before = #"{"appearance":"dark","classicCustom":{"clues":30},"haptics":false,"highlightErrors":true,"idleHint":false,"killerCustom":{"givens":4,"maxCageSize":3},"lastMode":"classic","schemaVersion":2,"showTimer":true}"#
        let old = try XCTUnwrap(SettingsData.decode(Data(before.utf8)))
        XCTAssertTrue(old.iCloudSync)
        XCTAssertFalse(old.idleHint)
        XCTAssertFalse(old.haptics)
        XCTAssertTrue(try XCTUnwrap(SettingsData.decode(Data(PersistenceTests.v01Settings.utf8))).iCloudSync)
        let bad = try XCTUnwrap(SettingsData.decode(Data(#"{"iCloudSync":"off","haptics":false}"#.utf8)))
        XCTAssertTrue(bad.iCloudSync)
        XCTAssertFalse(bad.haptics)

        var off = SettingsData.defaults
        off.iCloudSync = false
        let data = try XCTUnwrap(off.encoded())
        let decoded = try XCTUnwrap(SettingsData.decode(data))
        XCTAssertFalse(decoded.iCloudSync)
        XCTAssertEqual(decoded, off)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["iCloudSync"] as? Bool, false)
        XCTAssertEqual(root["schemaVersion"] as? Int, 2)
        XCTAssertEqual(SettingsData(iCloudSync: false).iCloudSync, false)
    }

    // MARK: - Level progress

    func testV01ProgressLiteralDecodes() throws {
        let progress = try XCTUnwrap(LevelProgress.decode(Data(PersistenceTests.v01Progress.utf8)))
        XCTAssertEqual(progress.records.count, 2)
        XCTAssertEqual(progress.completedCount(mode: .classic, preset: .easy), 1)
        XCTAssertEqual(progress.completedCount(mode: .killer, preset: .easy), 0)
        XCTAssertEqual(progress.totalCompleted(), 1)
        XCTAssertEqual(progress.nextLevel(mode: .classic, preset: .easy), 2)
        XCTAssertEqual(progress.nextLevel(mode: .killer, preset: .easy), 1)
        XCTAssertEqual(progress.record(mode: .classic, preset: .easy, level: 1),
                       LevelRecord(completed: true, bestSeconds: 185, hints: 0))
        XCTAssertEqual(progress.record(mode: .classic, preset: .easy, level: 8),
                       LevelRecord(completed: false, bestSeconds: 0, hints: 0))
        XCTAssertNil(progress.record(mode: .classic, preset: .easy, level: 2))
        XCTAssertEqual(progress.fastestSeconds(mode: .classic, preset: .easy), 185)
        XCTAssertNil(progress.fastestSeconds(mode: .classic, preset: .medium))
        XCTAssertEqual(progress.sumBestSeconds(mode: .classic, preset: .easy), 185)
        XCTAssertEqual(LevelProgress.key(mode: .classic, preset: .easy, level: 1), "classic/easy/1")

        // Missing optional fields default to 0; `completed` is required.
        let lenient = try XCTUnwrap(LevelProgress.decode(Data(#"{"killer/hard/4":{"completed":true}}"#.utf8)))
        XCTAssertEqual(lenient.record(mode: .killer, preset: .hard, level: 4),
                       LevelRecord(completed: true, bestSeconds: 0, hints: 0))
        XCTAssertNil(LevelProgress.decode(Data(#"{"killer/hard/4":{"bestSeconds":3}}"#.utf8)))
        XCTAssertNil(LevelProgress.decode(Data("[1]".utf8)))
    }

    func testProgressEncodingIsBareDictionary() throws {
        var progress = LevelProgress()
        progress.markPlayed(mode: .classic, preset: .easy, level: 8)
        progress.markCompleted(mode: .classic, preset: .easy, level: 1, seconds: 185, hints: 0)
        progress.markCompleted(mode: .killer, preset: .expert, level: 300, seconds: 2000, hints: 2)
        let data = try XCTUnwrap(progress.encoded())
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(root.keys), Set(["classic/easy/1", "classic/easy/8", "killer/expert/300"]))
        let first = try XCTUnwrap(root["classic/easy/1"] as? [String: Any])
        XCTAssertEqual(Set(first.keys), Set(["completed", "bestSeconds", "hints"]))
        XCTAssertEqual(first["bestSeconds"] as? Int, 185)
        XCTAssertEqual(LevelProgress.decode(data), progress)
        // Same structure as the v0.1 literal after decoding it and encoding it again.
        let v01 = try XCTUnwrap(LevelProgress.decode(Data(PersistenceTests.v01Progress.utf8)))
        let reencoded = try XCTUnwrap(v01.encoded())
        let a = try XCTUnwrap(try JSONSerialization.jsonObject(with: reencoded) as? NSDictionary)
        let b = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(PersistenceTests.v01Progress.utf8)) as? NSDictionary)
        XCTAssertEqual(a, b)
    }

    func testMarkCompletedKeepsBestTime() {
        var p = LevelProgress()
        XCTAssertTrue(p.markPlayed(mode: .classic, preset: .medium, level: 3))
        XCTAssertFalse(p.markPlayed(mode: .classic, preset: .medium, level: 3))
        XCTAssertTrue(p.markCompleted(mode: .classic, preset: .medium, level: 3, seconds: 200, hints: 1))
        XCTAssertEqual(p.record(mode: .classic, preset: .medium, level: 3),
                       LevelRecord(completed: true, bestSeconds: 200, hints: 1))
        XCTAssertFalse(p.markCompleted(mode: .classic, preset: .medium, level: 3, seconds: 250, hints: 0))
        XCTAssertEqual(p.record(mode: .classic, preset: .medium, level: 3),
                       LevelRecord(completed: true, bestSeconds: 200, hints: 1))
        XCTAssertFalse(p.markCompleted(mode: .classic, preset: .medium, level: 3, seconds: 200, hints: 0))
        XCTAssertTrue(p.markCompleted(mode: .classic, preset: .medium, level: 3, seconds: 150, hints: 0))
        XCTAssertEqual(p.record(mode: .classic, preset: .medium, level: 3),
                       LevelRecord(completed: true, bestSeconds: 150, hints: 0))
        // Times are at least 1 s.
        XCTAssertTrue(p.markCompleted(mode: .classic, preset: .medium, level: 4, seconds: 0, hints: 0))
        XCTAssertEqual(p.record(mode: .classic, preset: .medium, level: 4)?.bestSeconds, 1)
        // Playing a completed level again does not reset it.
        XCTAssertFalse(p.markPlayed(mode: .classic, preset: .medium, level: 3))
        XCTAssertEqual(p.record(mode: .classic, preset: .medium, level: 3)?.completed, true)
        XCTAssertEqual(p.completedCount(mode: .classic, preset: .medium), 2)
        XCTAssertEqual(p.fastestSeconds(mode: .classic, preset: .medium), 1)
        XCTAssertEqual(p.sumBestSeconds(mode: .classic, preset: .medium), 151)
        XCTAssertEqual(p.nextLevel(mode: .classic, preset: .medium), 1)
    }

    // MARK: - Infinite progress

    func testInfiniteStreakRules() {
        var p = InfiniteProgress()
        let easy = Difficulty.preset(.easy)
        var r = p.recordCompleted(mode: .classic, difficulty: easy, index: 1, seconds: 300, assisted: false)
        XCTAssertEqual(r.streak, 1)
        XCTAssertTrue(r.newBestStreak)
        XCTAssertTrue(r.newBestTime)
        r = p.recordCompleted(mode: .classic, difficulty: easy, index: 2, seconds: 200, assisted: false)
        XCTAssertEqual(r.streak, 2)
        XCTAssertTrue(r.newBestStreak)
        XCTAssertTrue(r.newBestTime)
        r = p.recordCompleted(mode: .classic, difficulty: easy, index: 3, seconds: 250, assisted: true)
        XCTAssertEqual(r.streak, 0)
        XCTAssertFalse(r.newBestStreak)
        XCTAssertFalse(r.newBestTime)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).bestStreak, 2)
        r = p.recordCompleted(mode: .classic, difficulty: easy, index: 4, seconds: 0, assisted: false)
        XCTAssertEqual(r.streak, 1)
        XCTAssertFalse(r.newBestStreak)
        XCTAssertTrue(r.newBestTime)
        p.recordSkipped(mode: .classic, difficulty: easy, index: 5)
        let s = p.stats(mode: .classic, difficulty: easy)
        XCTAssertEqual(s, InfiniteStats(completed: 4, currentStreak: 0, bestStreak: 2, bestSeconds: 1, totalSeconds: 751))
        XCTAssertEqual(p.cursor(mode: .classic, difficulty: easy), 6)
        // Other buckets are untouched.
        XCTAssertEqual(p.stats(mode: .classic, difficulty: .preset(.medium)), InfiniteStats())
        XCTAssertEqual(p.stats(mode: .killer, difficulty: easy), InfiniteStats())
        XCTAssertEqual(p.buckets(mode: .classic).count, 1)
        XCTAssertEqual(p.buckets(mode: .killer).count, 0)
    }

    func testInfiniteCursorAdvances() {
        var p = InfiniteProgress()
        let medium = Difficulty.preset(.medium)
        XCTAssertEqual(p.cursor(mode: .killer, difficulty: medium), 1)
        p.recordCompleted(mode: .killer, difficulty: medium, index: 1, seconds: 90, assisted: false)
        XCTAssertEqual(p.cursor(mode: .killer, difficulty: medium), 2)
        p.recordSkipped(mode: .killer, difficulty: medium, index: 2)
        XCTAssertEqual(p.cursor(mode: .killer, difficulty: medium), 3)
        // Completing an old index never lowers the cursor.
        p.recordCompleted(mode: .killer, difficulty: medium, index: 1, seconds: 80, assisted: false)
        XCTAssertEqual(p.cursor(mode: .killer, difficulty: medium), 3)
        p.recordCompleted(mode: .killer, difficulty: medium, index: 7, seconds: 80, assisted: false)
        XCTAssertEqual(p.cursor(mode: .killer, difficulty: medium), 8)
        XCTAssertEqual(p.cursors["killer/medium"], 8)
        XCTAssertEqual(p.cursor(mode: .classic, difficulty: medium), 1)
        XCTAssertEqual(p.cursor(mode: .killer, difficulty: .preset(.hard)), 1)
        // A stored cursor below 1 reads as 1.
        p.cursors["killer/hard"] = 0
        XCTAssertEqual(p.cursor(mode: .killer, difficulty: .preset(.hard)), 1)
    }

    func testCustomBucketSharedAcrossParameters() {
        var p = InfiniteProgress()
        let a = Difficulty.customClassic(ClassicCustom(clues: 32, maxTechnique: 3))
        let b = Difficulty.customClassic(ClassicCustom(clues: 33, maxTechnique: 3))
        XCTAssertEqual(InfiniteProgress.bucketKey(mode: .classic, difficulty: a), "classic/custom")
        XCTAssertEqual(InfiniteProgress.bucketKey(mode: .classic, difficulty: b), "classic/custom")
        XCTAssertEqual(InfiniteProgress.bucketKey(mode: .classic, difficulty: .preset(.easy)), "classic/easy")
        XCTAssertEqual(InfiniteProgress.bucketKey(mode: .killer, difficulty: .customKiller(KillerCustom())), "killer/custom")
        XCTAssertEqual(InfiniteProgress.streamKey(mode: .classic, difficulty: a), "classic/custom-c32-t3")
        XCTAssertEqual(InfiniteProgress.streamKey(mode: .classic, difficulty: b), "classic/custom-c33-t3")
        p.recordCompleted(mode: .classic, difficulty: a, index: 1, seconds: 100, assisted: false)
        p.recordCompleted(mode: .classic, difficulty: b, index: 1, seconds: 120, assisted: false)
        p.recordCompleted(mode: .classic, difficulty: b, index: 2, seconds: 110, assisted: false)
        XCTAssertEqual(p.cursor(mode: .classic, difficulty: a), 2)
        XCTAssertEqual(p.cursor(mode: .classic, difficulty: b), 3)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: a), p.stats(mode: .classic, difficulty: b))
        XCTAssertEqual(p.stats(mode: .classic, difficulty: a).completed, 3)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: a).currentStreak, 3)
        XCTAssertEqual(p.stats.count, 1)
        XCTAssertEqual(p.stats(mode: .killer, difficulty: .customKiller(KillerCustom())), InfiniteStats())
    }

    func testInfiniteProgressRoundTripAndFutureVersionIsNil() throws {
        var p = InfiniteProgress()
        p.recordCompleted(mode: .classic, difficulty: .preset(.hard), index: 4, seconds: 500, assisted: false)
        p.recordSkipped(mode: .killer, difficulty: .customKiller(KillerCustom(maxCageSize: 3, givens: 2)), index: 1)
        let data = try XCTUnwrap(p.encoded())
        XCTAssertEqual(InfiniteProgress.decode(data), p)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["schemaVersion"] as? Int, 1)

        XCTAssertNil(InfiniteProgress.decode(Data(#"{"schemaVersion":2,"stats":{},"cursors":{}}"#.utf8)))
        XCTAssertNil(InfiniteProgress.decode(Data("garbage".utf8)))
        XCTAssertEqual(InfiniteProgress.decode(Data("{}".utf8)), InfiniteProgress())
        let partial = #"{"schemaVersion":1,"stats":{"classic/easy":{"completed":3}},"cursors":{"classic/easy":4}}"#
        let decoded = try XCTUnwrap(InfiniteProgress.decode(Data(partial.utf8)))
        XCTAssertEqual(decoded.stats(mode: .classic, difficulty: .preset(.easy)), InfiniteStats(completed: 3))
        XCTAssertEqual(decoded.cursor(mode: .classic, difficulty: .preset(.easy)), 4)
    }

    // MARK: - Fix-review H2: infinite completions apply once

    /// Fix-review H2: recording the same (stream, index) completion twice (a completion replayed after the app was
    /// interrupted between writing progress and deleting the slot) changes nothing the second time; before the fix
    /// totals, total time and streak were counted again. A replayed skip of a retired index does not break the streak.
    func testInfiniteCompletionAppliesOnce() {
        var p = InfiniteProgress()
        let easy = Difficulty.preset(.easy)
        p.recordCompleted(mode: .classic, difficulty: easy, index: 1, seconds: 300, assisted: false)
        let r = p.recordCompleted(mode: .classic, difficulty: easy, index: 2, seconds: 200, assisted: false)
        XCTAssertEqual(r.streak, 2)
        let once: InfiniteProgress = p
        let again = p.recordCompleted(mode: .classic, difficulty: easy, index: 2, seconds: 150, assisted: false)
        XCTAssertEqual(p, once, "a second completion of index 2 must be a no-op")
        XCTAssertEqual(again.streak, 2)
        XCTAssertFalse(again.newBestStreak)
        XCTAssertFalse(again.newBestTime)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy),
                       InfiniteStats(completed: 2, currentStreak: 2, bestStreak: 2, bestSeconds: 200, totalSeconds: 500))
        p.recordSkipped(mode: .classic, difficulty: easy, index: 1)
        XCTAssertEqual(p, once, "a replayed skip of a retired index must be a no-op")
        // The next index still counts normally.
        let next = p.recordCompleted(mode: .classic, difficulty: easy, index: 3, seconds: 100, assisted: false)
        XCTAssertEqual(next.streak, 3)
        XCTAssertEqual(p.stats(mode: .classic, difficulty: easy).completed, 3)
        XCTAssertEqual(p.cursor(mode: .classic, difficulty: easy), 4)
    }

    /// Fix-review H2: a file written before the rule (no new field: the committed cursor is the record) decodes, and
    /// its cursor already retires the indices below it; re-encoding keeps the same three keys.
    func testInfiniteProgressOldFormatRetiresBelowCursor() throws {
        let old = #"{"cursors":{"classic/easy":4},"schemaVersion":1,"stats":{"classic/easy":{"bestSeconds":120,"bestStreak":3,"completed":3,"currentStreak":3,"totalSeconds":400}}}"#
        var p = try XCTUnwrap(InfiniteProgress.decode(Data(old.utf8)))
        let easy = Difficulty.preset(.easy)
        XCTAssertTrue(p.isRetired(mode: .classic, difficulty: easy, index: 3))
        XCTAssertFalse(p.isRetired(mode: .classic, difficulty: easy, index: 4))
        let before: InfiniteProgress = p
        p.recordCompleted(mode: .classic, difficulty: easy, index: 3, seconds: 90, assisted: false)
        XCTAssertEqual(p, before, "index 3 of an old file is already committed")
        let data = try XCTUnwrap(p.encoded())
        XCTAssertEqual(InfiniteProgress.decode(data), before)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root.keys.sorted(), ["cursors", "schemaVersion", "stats"], "the file format is unchanged")
    }

    /// Fix-review H2: the stale-save rule every resume path uses (`AppModel.readSlot`): an infinite save whose index is
    /// below its stream's committed cursor is stale; the in-progress index (= cursor), other streams, levels and
    /// random games are not. History dedupe: an infinite puzzle with a completed or skipped record is ended.
    func testStaleInfiniteSaveIsRejected() {
        var p = InfiniteProgress()
        let medium = Difficulty.preset(.medium)
        p.cursors[InfiniteProgress.streamKey(mode: .classic, difficulty: medium)] = 5
        let stale = GenerationRequest(mode: .classic, difficulty: medium, source: .infinite(4))
        let current = GenerationRequest(mode: .classic, difficulty: medium, source: .infinite(5))
        let otherStream = GenerationRequest(mode: .killer, difficulty: medium, source: .infinite(4))
        let custom = GenerationRequest(mode: .classic, difficulty: .customClassic(ClassicCustom()), source: .infinite(1))
        let level = GenerationRequest(mode: .classic, difficulty: medium, source: .level(1))
        let random = GenerationRequest(mode: .classic, difficulty: medium, source: .random(9))
        XCTAssertTrue(p.isStale(stale))
        XCTAssertFalse(p.isStale(current))
        XCTAssertFalse(p.isStale(otherStream))
        XCTAssertFalse(p.isStale(custom))
        XCTAssertFalse(p.isStale(level))
        XCTAssertFalse(p.isStale(random))
        // Completing the in-progress index retires it.
        p.recordCompleted(mode: .classic, difficulty: medium, index: 5, seconds: 60, assisted: false)
        XCTAssertTrue(p.isStale(current))

        var log = HistoryLog()
        func record(_ outcome: HistoryOutcome, _ request: GenerationRequest) -> HistoryRecord {
            return HistoryRecord(outcome: outcome, request: request, baseSeedHex: SaveGame.hex(1), startedAt: nil,
                                 endedAt: 1_000, seconds: 60, mistakes: 0, hints: 0, assisted: false,
                                 errorHints: true, newBest: false, streak: 1)
        }
        XCTAssertFalse(log.containsEnded(current))
        log.append(record(.abandoned, current))
        XCTAssertFalse(log.containsEnded(current), "abandoned is not an ending of the puzzle")
        log.append(record(.completed, current))
        XCTAssertTrue(log.containsEnded(current))
        XCTAssertFalse(log.containsEnded(stale))
        log.append(record(.skipped, stale))
        XCTAssertTrue(log.containsEnded(stale))
        XCTAssertTrue(log.containsEnded(stale, outcome: .skipped))
        XCTAssertFalse(log.containsEnded(stale, outcome: .completed), "a skip is not a completion")
        XCTAssertTrue(log.containsEnded(current, outcome: .completed))
        log.append(record(.completed, level))
        XCTAssertFalse(log.containsEnded(level), "levels can be completed again")
    }

    // MARK: - Save slots

    func testSaveSlotKeys() {
        let level = GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(12))
        let random = GenerationRequest(mode: .killer, difficulty: .customKiller(KillerCustom()), source: .random(7))
        XCTAssertEqual(SaveSlot.key(for: level), SaveSlot.main)
        XCTAssertEqual(SaveSlot.key(for: random), "main")
        XCTAssertEqual(SaveSlot.fileName(SaveSlot.main), "current.json")

        let preset = GenerationRequest(mode: .classic, difficulty: .preset(.medium), source: .infinite(4))
        let custom = GenerationRequest(mode: .killer, difficulty: .customKiller(KillerCustom(maxCageSize: 4, givens: 0)),
                                       source: .infinite(1))
        let presetKey = SaveSlot.key(for: preset)
        let customKey = SaveSlot.key(for: custom)
        XCTAssertEqual(presetKey, "inf-classic-medium")
        XCTAssertEqual(customKey, "inf-killer-custom-m4-g0")
        // The index is not part of the slot: one slot per stream.
        let later = GenerationRequest(mode: .classic, difficulty: .preset(.medium), source: .infinite(9))
        XCTAssertEqual(SaveSlot.key(for: later), presetKey)
        XCTAssertEqual(SaveSlot.fileName(presetKey), "save-inf-classic-medium.json")
        XCTAssertEqual(SaveSlot.fileName(customKey), "save-inf-killer-custom-m4-g0.json")

        XCTAssertEqual(SaveSlot.key(fromFileName: "current.json"), SaveSlot.main)
        XCTAssertEqual(SaveSlot.key(fromFileName: "save-inf-classic-medium.json"), presetKey)
        XCTAssertEqual(SaveSlot.key(fromFileName: "save-inf-killer-custom-m4-g0.json"), customKey)
        for name in ["progress.json", "settings.json", "infinite.json", "store.json", "backup-v1",
                     "current.json.unreadable", "save-inf-classic-medium.json.unreadable", "save-.json",
                     "save-main.json", "save-inf-classic-medium.txt", ".DS_Store"] {
            XCTAssertNil(SaveSlot.key(fromFileName: name), name)
        }
    }

    // MARK: - Migration (temporary directories)

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sudoku-persistence-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func removeDirectory(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private func write(_ text: String, _ name: String, in directory: URL) throws {
        try Data(text.utf8).write(to: directory.appendingPathComponent(name, isDirectory: false))
    }

    private func read(_ name: String, in directory: URL) -> Data? {
        return try? Data(contentsOf: directory.appendingPathComponent(name, isDirectory: false))
    }

    private func exists(_ name: String, in directory: URL) -> Bool {
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(name, isDirectory: false).path)
    }

    private func seedV01(in directory: URL) throws {
        try write(PersistenceTests.v01Save, "current.json", in: directory)
        try write(PersistenceTests.v01Progress, "progress.json", in: directory)
        try write(PersistenceTests.v01Settings, "settings.json", in: directory)
    }

    private func originals() -> [String: Data] {
        return ["current.json": Data(PersistenceTests.v01Save.utf8),
                "progress.json": Data(PersistenceTests.v01Progress.utf8),
                "settings.json": Data(PersistenceTests.v01Settings.utf8)]
    }

    func testMigrationBacksUpAndLeavesFilesUntouched() throws {
        let dir = try makeDirectory()
        defer { removeDirectory(dir) }
        try seedV01(in: dir)
        let info = StoreMigration.run(directory: dir)
        XCTAssertEqual(info, StoreInfo(dataVersion: 2, migratedFrom: 1))
        let backup = dir.appendingPathComponent("backup-v1", isDirectory: true)
        for (name, bytes) in originals() {
            XCTAssertEqual(read(name, in: dir), bytes, name)
            XCTAssertEqual(read(name, in: backup), bytes, "backup-v1/" + name)
        }
        let stored = try XCTUnwrap(read("store.json", in: dir))
        XCTAssertEqual(try JSONDecoder().decode(StoreInfo.self, from: stored), StoreInfo(dataVersion: 2, migratedFrom: 1))
        // The untouched v0.1 files still decode with the v0.2 decoders.
        XCTAssertNotNil(SaveCodec.decode(try XCTUnwrap(read("current.json", in: dir))))
        XCTAssertNotNil(LevelProgress.decode(try XCTUnwrap(read("progress.json", in: dir))))
        XCTAssertEqual(SettingsData.decode(try XCTUnwrap(read("settings.json", in: dir)))?.lastMode, .killer)
    }

    func testMigrationIsIdempotent() throws {
        let dir = try makeDirectory()
        defer { removeDirectory(dir) }
        // Only two of the three v0.1 files exist.
        try write(PersistenceTests.v01Progress, "progress.json", in: dir)
        try write(PersistenceTests.v01Settings, "settings.json", in: dir)
        StoreMigration.run(directory: dir)
        let storeAfterFirst = try XCTUnwrap(read("store.json", in: dir))
        let backup = dir.appendingPathComponent("backup-v1", isDirectory: true)
        XCTAssertFalse(exists("current.json", in: backup))

        // The app writes new data afterwards.
        try write(#"{"classic/easy/2":{"bestSeconds":99,"completed":true,"hints":0}}"#, "progress.json", in: dir)
        try write(PersistenceTests.v01Save, "current.json", in: dir)
        let second = StoreMigration.run(directory: dir)
        XCTAssertEqual(second, StoreInfo(dataVersion: 2, migratedFrom: 1))
        XCTAssertEqual(read("store.json", in: dir), storeAfterFirst)
        XCTAssertEqual(read("progress.json", in: backup), Data(PersistenceTests.v01Progress.utf8))
        XCTAssertEqual(read("settings.json", in: backup), Data(PersistenceTests.v01Settings.utf8))
        XCTAssertFalse(exists("current.json", in: backup))
        XCTAssertEqual(read("progress.json", in: dir),
                       Data(#"{"classic/easy/2":{"bestSeconds":99,"completed":true,"hints":0}}"#.utf8))

        // A lost store.json re-runs the step, but the first backup copies are kept.
        try FileManager.default.removeItem(at: dir.appendingPathComponent("store.json", isDirectory: false))
        StoreMigration.run(directory: dir)
        XCTAssertEqual(read("progress.json", in: backup), Data(PersistenceTests.v01Progress.utf8))
        XCTAssertEqual(read("current.json", in: backup), Data(PersistenceTests.v01Save.utf8))
    }

    func testMigrationFreshInstall() throws {
        let dir = try makeDirectory()
        defer { removeDirectory(dir) }
        let info = StoreMigration.run(directory: dir)
        XCTAssertEqual(info, StoreInfo(dataVersion: 2))
        XCTAssertNil(info.migratedFrom)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(names, ["store.json"])
        XCTAssertFalse(exists("backup-v1", in: dir))
        let stored = try XCTUnwrap(read("store.json", in: dir))
        XCTAssertEqual(String(decoding: stored, as: UTF8.self), #"{"dataVersion":2}"#)
        // A directory that does not exist yet is created.
        let nested = dir.appendingPathComponent("Sudoku", isDirectory: true)
        XCTAssertEqual(StoreMigration.run(directory: nested), StoreInfo(dataVersion: 2))
        XCTAssertTrue(exists("store.json", in: nested))
    }

    func testMigrationLeavesFutureVersionAlone() throws {
        let dir = try makeDirectory()
        defer { removeDirectory(dir) }
        let future = #"{"dataVersion":3,"migratedFrom":2}"#
        try write(future, "store.json", in: dir)
        try seedV01(in: dir)
        let info = StoreMigration.run(directory: dir)
        XCTAssertEqual(info, StoreInfo(dataVersion: 3, migratedFrom: 2))
        XCTAssertEqual(read("store.json", in: dir), Data(future.utf8))
        XCTAssertFalse(exists("backup-v1", in: dir))
        for (name, bytes) in originals() {
            XCTAssertEqual(read(name, in: dir), bytes, name)
        }
    }

    /// Fix-review M3: `backup-v1` is an ordinary file, so the backup copies cannot be made. Before the fix the
    /// failures were ignored and `store.json` was written, so the migration never ran again and the only legacy copies
    /// could later be overwritten. Now: no marker, failures reported, originals and the obstruction untouched; once the
    /// obstruction is gone the next run completes.
    func testMigrationBackupFailureIsRetried() throws {
        let dir = try makeDirectory()
        defer { removeDirectory(dir) }
        try seedV01(in: dir)
        try write("not a directory", "backup-v1", in: dir)
        let failed: StoreMigrationResult = StoreMigration.migrate(directory: dir)
        XCTAssertTrue(failed.isIncomplete)
        XCTAssertFalse(failed.failures.isEmpty)
        XCTAssertFalse(failed.markerWritten)
        XCTAssertEqual(failed.legacyFiles.sorted(), ["current.json", "progress.json", "settings.json"])
        XCTAssertFalse(exists("store.json", in: dir), "no marker after a failed backup")
        XCTAssertEqual(read("backup-v1", in: dir), Data("not a directory".utf8), "the obstruction is not touched")
        for (name, bytes) in originals() {
            XCTAssertEqual(read(name, in: dir), bytes, name)
        }
        // `run` (the old entry point) fails the same way and still writes nothing.
        XCTAssertEqual(StoreMigration.run(directory: dir), StoreInfo(dataVersion: 2, migratedFrom: 1))
        XCTAssertFalse(exists("store.json", in: dir))

        // The obstruction is removed: the next launch completes the migration.
        try FileManager.default.removeItem(at: dir.appendingPathComponent("backup-v1", isDirectory: false))
        let done: StoreMigrationResult = StoreMigration.migrate(directory: dir)
        XCTAssertFalse(done.isIncomplete, done.failures.joined(separator: "; "))
        XCTAssertTrue(done.markerWritten)
        XCTAssertEqual(done.info, StoreInfo(dataVersion: 2, migratedFrom: 1))
        let backup = dir.appendingPathComponent("backup-v1", isDirectory: true)
        for (name, bytes) in originals() {
            XCTAssertEqual(read(name, in: dir), bytes, name)
            XCTAssertEqual(read(name, in: backup), bytes, "backup-v1/" + name)
        }
        let stored = try XCTUnwrap(read("store.json", in: dir))
        XCTAssertEqual(try JSONDecoder().decode(StoreInfo.self, from: stored), StoreInfo(dataVersion: 2, migratedFrom: 1))
        // A third run sees the marker and does nothing.
        let third: StoreMigrationResult = StoreMigration.migrate(directory: dir)
        XCTAssertFalse(third.markerWritten)
        XCTAssertTrue(third.failures.isEmpty)
    }

    func testQuarantineRenamesUnreadableFile() throws {
        let dir = try makeDirectory()
        defer { removeDirectory(dir) }
        try write("garbage-1", "progress.json", in: dir)
        XCTAssertNil(LevelProgress.decode(try XCTUnwrap(read("progress.json", in: dir))))
        XCTAssertTrue(StoreMigration.quarantine("progress.json", in: dir))
        XCTAssertFalse(exists("progress.json", in: dir))
        XCTAssertEqual(read("progress.json.unreadable", in: dir), Data("garbage-1".utf8))
        // A newer unreadable file replaces the older one.
        try write("garbage-2", "progress.json", in: dir)
        XCTAssertTrue(StoreMigration.quarantine("progress.json", in: dir))
        XCTAssertEqual(read("progress.json.unreadable", in: dir), Data("garbage-2".utf8))
        XCTAssertFalse(exists("progress.json", in: dir))
        // Missing and empty files are left alone.
        XCTAssertFalse(StoreMigration.quarantine("settings.json", in: dir))
        try write("", "infinite.json", in: dir)
        XCTAssertFalse(StoreMigration.quarantine("infinite.json", in: dir))
        XCTAssertTrue(exists("infinite.json", in: dir))
        XCTAssertFalse(exists("infinite.json.unreadable", in: dir))
    }
}
