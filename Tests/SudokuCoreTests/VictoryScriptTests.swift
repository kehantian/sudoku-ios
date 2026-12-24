import Foundation
import XCTest
import SudokuCore

/// The victory screen's pure rules (APP-8, PLAN-app8 §7.4, KT Q3 of 2026-12-03): stars, record and streak rules,
/// beat order, the single success haptic, skip, and the confetti cap / determinism / end state.
final class VictoryScriptTests: XCTestCase {

    private func facts(hints: Int = 0, mistakes: Int = 0, newBest: Bool = false, hadBest: Bool = false,
                       streak: Int? = nil, newBestStreak: Bool = false, seconds: Int = 754) -> VictoryFacts {
        return VictoryFacts(seconds: seconds, hints: hints, mistakes: mistakes, isNewBestTime: newBest,
                            hadBestTime: hadBest, streak: streak, isNewBestStreak: newBestStreak)
    }

    /// Every combination of the inputs that change the script or the confetti.
    private func allFacts() -> [VictoryFacts] {
        var list: [VictoryFacts] = []
        let streaks: [Int?] = [nil, 0, 1, 5]
        for hints in [0, 2] {
            for mistakes in [0, 1] {
                for newBest in [false, true] {
                    for hadBest in [false, true] {
                        for streak in streaks {
                            for newBestStreak in [false, true] {
                                list.append(facts(hints: hints, mistakes: mistakes, newBest: newBest,
                                                  hadBest: hadBest, streak: streak, newBestStreak: newBestStreak,
                                                  seconds: 402 + hints * 7 + mistakes))
                            }
                        }
                    }
                }
            }
        }
        return list
    }

    func testStarsMapping() {
        // Drawn stars, earned first (KT Dec 9): one hint and no mistake is ★★☆, never ★☆★.
        XCTAssertEqual(facts(hints: 0, mistakes: 0).stars, [true, true, true])
        XCTAssertEqual(facts(hints: 1, mistakes: 0).stars, [true, true, false])
        XCTAssertEqual(facts(hints: 0, mistakes: 2).stars, [true, true, false])
        XCTAssertEqual(facts(hints: 3, mistakes: 4).stars, [true, false, false])
        XCTAssertEqual(facts(hints: 3, mistakes: 4).earnedStars, 1)
        XCTAssertEqual(facts(hints: 0, mistakes: 0).earnedStars, 3)
        // Which criterion was met stays available per criterion.
        XCTAssertEqual(facts(hints: 0, mistakes: 0).starCriteria, [true, true, true])
        XCTAssertEqual(facts(hints: 1, mistakes: 0).starCriteria, [true, false, true])
        XCTAssertEqual(facts(hints: 0, mistakes: 2).starCriteria, [true, true, false])
        XCTAssertEqual(facts(hints: 3, mistakes: 4).starCriteria, [true, false, false])
    }

    /// Every hint × mistake combination: the drawn stars are sorted (earned first) and as many as the criteria met.
    func testStarsAreEarnedFirstForEveryCombination() {
        for hints in 0...2 {
            for mistakes in 0...2 {
                let f: VictoryFacts = facts(hints: hints, mistakes: mistakes)
                let drawn: [Bool] = f.stars
                XCTAssertEqual(drawn.count, 3)
                XCTAssertEqual(drawn, drawn.sorted { (a: Bool, b: Bool) -> Bool in a && !b },
                               "hints \(hints) mistakes \(mistakes)")
                XCTAssertEqual(drawn.filter { (lit: Bool) -> Bool in lit }.count, f.earnedStars)
                XCTAssertEqual(f.starCriteria.filter { (met: Bool) -> Bool in met }.count, f.earnedStars)
                XCTAssertTrue(drawn[0], "the completion star is always earned")
            }
        }
    }

    /// KT Q3: the first clear is a record; later only a beaten best; legacy random (never a new best time) never.
    func testRecordRule() {
        let firstClear: VictoryFacts = facts(newBest: true, hadBest: false)
        XCTAssertEqual(firstClear.record, VictoryRecord.firstClear)
        XCTAssertTrue(firstClear.celebratesRecord)
        let beaten: VictoryFacts = facts(newBest: true, hadBest: true)
        XCTAssertEqual(beaten.record, VictoryRecord.beatBest)
        XCTAssertTrue(beaten.celebratesRecord)
        let notBeaten: VictoryFacts = facts(newBest: false, hadBest: true)
        XCTAssertEqual(notBeaten.record, VictoryRecord.noRecord)
        XCTAssertFalse(notBeaten.celebratesRecord)
        let random: VictoryFacts = facts(newBest: false, hadBest: false)
        XCTAssertEqual(random.record, VictoryRecord.noRecord)
        XCTAssertFalse(random.celebratesRecord)
    }

    func testStreakRule() {
        XCTAssertFalse(facts(streak: 1, newBestStreak: true).celebratesStreak)
        XCTAssertTrue(facts(streak: 5, newBestStreak: true).celebratesStreak)
        XCTAssertFalse(facts(streak: 5, newBestStreak: false).celebratesStreak)
        XCTAssertFalse(facts(streak: 0).celebratesStreak)
        XCTAssertFalse(facts(streak: nil, newBestStreak: true).celebratesStreak)
    }

    func testScriptOrderAndSingleSuccess() {
        for f in allFacts() {
            for motion in [false, true] {
                let script: VictoryScript = VictoryScript.make(f, motion: motion)
                let times: [Int] = script.beats.map { (b: VictoryBeat) -> Int in b.ms }
                XCTAssertEqual(times, times.sorted())
                let stages: [Int] = script.beats.map { (b: VictoryBeat) -> Int in b.stage.rawValue }
                XCTAssertEqual(stages, stages.sorted())
                XCTAssertEqual(Set(stages).count, stages.count)
                XCTAssertEqual(script.beats.last?.stage, VictoryStage.settled)
                XCTAssertEqual(script.beats.last?.ms, script.settleMs)
                let successes: Int = script.beats.filter { (b: VictoryBeat) -> Bool in
                    b.haptic == VictoryHaptic.success
                }.count
                XCTAssertEqual(successes, 1)
                var bound: Int = 3000
                if f.celebratesRecord { bound += VictoryScript.recordShiftMs }
                if f.celebratesStreak { bound += VictoryScript.streakShiftMs }
                XCTAssertLessThanOrEqual(script.settleMs, bound)
                if motion {
                    let hasRecord: Bool = script.beats.contains { (b: VictoryBeat) -> Bool in
                        b.stage == VictoryStage.record
                    }
                    XCTAssertEqual(hasRecord, f.celebratesRecord)
                    // Earned stars only have a haptic; they are drawn (and pop) first.
                    XCTAssertEqual(script.haptic(at: VictoryStage.star2) != nil, f.earnedStars >= 2)
                    XCTAssertEqual(script.haptic(at: VictoryStage.star3) != nil, f.earnedStars == 3)
                }
            }
        }
    }

    func testMotionOffIsFinalFrame() {
        let script: VictoryScript = VictoryScript.make(facts(newBest: true, hadBest: true), motion: false)
        XCTAssertEqual(script.beats, [VictoryBeat(ms: 0, stage: VictoryStage.settled, haptic: VictoryHaptic.success)])
        XCTAssertEqual(script.settleMs, 0)
        XCTAssertFalse(script.motion)
    }

    func testSkipHaptic() {
        let script: VictoryScript = VictoryScript.make(facts(), motion: true)
        XCTAssertEqual(script.skipHaptic(firedUpTo: -1), VictoryHaptic.success)
        XCTAssertEqual(script.skipHaptic(firedUpTo: 1849), VictoryHaptic.success)
        XCTAssertNil(script.skipHaptic(firedUpTo: 1850))
        XCTAssertNil(script.skipHaptic(firedUpTo: script.settleMs))
    }

    /// A tap belongs to the skip or to the buttons, never to both and never to neither, and it changes hands once, at
    /// the beat that shows the buttons. By then a skip could no longer change anything: every confetti piece is in the
    /// air and no haptic is left. The buttons have the taps for themselves well before the screen settles, which is when
    /// VoiceOver and the UI tests first find them; without motion from the start.
    func testTapGoesToTheSkipOrToTheButtons() {
        XCTAssertEqual(VictoryStage.allCases.filter { (s: VictoryStage) -> Bool in !s.tapSkips },
                       [VictoryStage.buttons, VictoryStage.settled])
        for f in allFacts() {
            let script: VictoryScript = VictoryScript.make(f, motion: true)
            let owners: [Bool] = script.beats.map { (b: VictoryBeat) -> Bool in b.stage.tapSkips }
            let changes: Int = zip(owners, owners.dropFirst()).filter { (a: Bool, b: Bool) -> Bool in a != b }.count
            XCTAssertEqual(owners.first, true)
            XCTAssertEqual(owners.last, false)
            XCTAssertEqual(changes, 1)
            guard let handover = script.beats.first(where: { (b: VictoryBeat) -> Bool in !b.stage.tapSkips }) else {
                return XCTFail("no beat gives the taps to the buttons")
            }
            XCTAssertEqual(handover.stage, VictoryStage.buttons)
            XCTAssertGreaterThanOrEqual(script.settleMs - handover.ms, VictoryScript.settleAfterButtonsMs)
            XCTAssertFalse(script.beats.contains { (b: VictoryBeat) -> Bool in b.ms >= handover.ms && b.haptic != nil })
            for piece in Confetti.pieces(f, skippedAtMs: nil) {
                XCTAssertLessThan(piece.delay * 1000, Double(handover.ms))
            }
            XCTAssertFalse(VictoryScript.make(f, motion: false).beats.contains { (b: VictoryBeat) -> Bool in
                b.stage.tapSkips
            })
        }
    }

    func testConfettiNeverExceedsCap() {
        for f in allFacts() {
            let pieces: [ConfettiPiece] = Confetti.plan(f, seed: Confetti.seed(f))
            XCTAssertLessThanOrEqual(pieces.count, Confetti.maxPieces)
            let cannons: Int = pieces.filter { (p: ConfettiPiece) -> Bool in p.burst == ConfettiBurst.cannons }.count
            XCTAssertEqual(cannons, 72)
            let shower: Int = pieces.filter { (p: ConfettiPiece) -> Bool in
                p.burst == ConfettiBurst.recordShower
            }.count
            XCTAssertEqual(shower, f.celebratesRecord ? 36 : 0)
        }
        let both: VictoryFacts = facts(newBest: true, hadBest: true, streak: 5, newBestStreak: true)
        XCTAssertEqual(Confetti.plan(both, seed: 7).count, Confetti.maxPieces)
    }

    func testConfettiDeterministic() {
        let f: VictoryFacts = facts(newBest: true, hadBest: true, streak: 5, newBestStreak: true)
        XCTAssertEqual(Confetti.plan(f, seed: 42), Confetti.plan(f, seed: 42))
        XCTAssertNotEqual(Confetti.plan(f, seed: 42), Confetti.plan(f, seed: 43))
        XCTAssertEqual(Confetti.seed(f), Confetti.seed(f))
    }

    /// Every piece is invisible at its lifetime end, and (with motion) gone before the settled beat.
    func testConfettiEndsInvisible() {
        for f in allFacts() {
            let pieces: [ConfettiPiece] = Confetti.plan(f, seed: Confetti.seed(f))
            let settle: Int = VictoryScript.make(f, motion: true).settleMs
            XCTAssertLessThanOrEqual(Confetti.endMs(pieces), settle)
            for p in pieces {
                let end: ConfettiState = Confetti.state(p, at: p.delay + p.lifetime)
                XCTAssertTrue(end.y > 1.1 || end.alpha == 0)
                XCTAssertEqual(Confetti.state(p, at: p.delay - 0.01).alpha, 0)
            }
        }
    }

    /// The layer ends at its last piece's expiry, by 3.0 s (3.3 s with a record) in every case, also when a new best
    /// streak moves the settled beat later; a skip keeps only pieces in flight (APP-8 review fixes).
    func testConfettiRemovalBound() {
        let skips: [Int] = [0, 50, 150, 500, 1000, 1999, 2049, 2050, 2100, 2500, 2999, 3299, 3500]
        for f in allFacts() {
            let bound: Int = Confetti.boundMs(f)
            XCTAssertEqual(bound, f.celebratesRecord ? 3300 : 3000)
            let all: [ConfettiPiece] = Confetti.pieces(f, skippedAtMs: nil)
            XCTAssertEqual(all, Confetti.plan(f, seed: Confetti.seed(f)))
            XCTAssertLessThanOrEqual(Confetti.endMs(all), bound)
            for skip in skips {
                let kept: [ConfettiPiece] = Confetti.pieces(f, skippedAtMs: skip)
                let end: Int = Confetti.endMs(kept)
                XCTAssertLessThanOrEqual(end, bound)
                XCTAssertTrue(end == 0 || end > skip)
                for p in kept {
                    XCTAssertLessThanOrEqual(p.delay, Double(skip) / 1000.0)
                    XCTAssertGreaterThan(p.delay + p.lifetime, Double(skip) / 1000.0)
                }
                if skip < 2050 {
                    let shower: Bool = kept.contains { (p: ConfettiPiece) -> Bool in
                        p.burst == ConfettiBurst.recordShower
                    }
                    XCTAssertFalse(shower)
                }
            }
        }
        // Record + new best streak: the buttons settle at 3.45 s, the layer still ends by 3.3 s.
        let both: VictoryFacts = facts(newBest: true, hadBest: true, streak: 5, newBestStreak: true)
        XCTAssertEqual(VictoryScript.make(both, motion: true).settleMs, 3450)
        XCTAssertLessThanOrEqual(Confetti.endMs(Confetti.pieces(both, skippedAtMs: nil)), 3300)
        // Streak only: settled at 3.15 s, the layer ends by 3.0 s.
        let streak: VictoryFacts = facts(streak: 5, newBestStreak: true)
        XCTAssertEqual(VictoryScript.make(streak, motion: true).settleMs, 3150)
        XCTAssertLessThanOrEqual(Confetti.endMs(Confetti.pieces(streak, skippedAtMs: nil)), 3000)
        // A skip before the first piece starts leaves nothing to draw.
        XCTAssertTrue(Confetti.pieces(both, skippedAtMs: 0).isEmpty)
    }

    func testConfettiFrameCost() {
        let f: VictoryFacts = facts(newBest: true, hadBest: true, streak: 5, newBestStreak: true)
        let pieces: [ConfettiPiece] = Confetti.plan(f, seed: Confetti.seed(f))
        let t0: Date = Date()
        var sum: Double = 0
        for frame in 0..<180 {
            let t: Double = Double(frame) / 60.0
            for p in pieces {
                sum += Confetti.state(p, at: t).alpha
            }
        }
        let ms: Double = Date().timeIntervalSince(t0) * 1000
        let perFrame: Double = ms * 1000 / 180
        print("[perf] victory confetti \(pieces.count)x180: \(String(format: "%.2f", ms)) ms (\(String(format: "%.1f", perFrame)) µs/frame)")
        XCTAssertGreaterThan(sum, 0)
        XCTAssertLessThan(ms, 200)
    }

    /// The "had a best before this run" checks (read before the progress write).
    func testHadBestTimeHelpers() {
        var levels = LevelProgress()
        XCTAssertFalse(levels.hasBestTime(mode: GameMode.classic, preset: Preset.easy, level: 3))
        levels.markPlayed(mode: GameMode.classic, preset: Preset.easy, level: 3)
        XCTAssertFalse(levels.hasBestTime(mode: GameMode.classic, preset: Preset.easy, level: 3))
        XCTAssertTrue(levels.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 3, seconds: 500,
                                           hints: 0))
        XCTAssertTrue(levels.hasBestTime(mode: GameMode.classic, preset: Preset.easy, level: 3))
        XCTAssertFalse(levels.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 3, seconds: 600,
                                            hints: 0))
        XCTAssertTrue(levels.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: 3, seconds: 400,
                                           hints: 0))

        var infinite = InfiniteProgress()
        let easy: Difficulty = Difficulty.preset(Preset.easy)
        XCTAssertFalse(infinite.hasBestTime(mode: GameMode.classic, difficulty: easy))
        let first: (streak: Int, newBestStreak: Bool, newBestTime: Bool) =
            infinite.recordCompleted(mode: GameMode.classic, difficulty: easy, index: 1, seconds: 300, assisted: false)
        XCTAssertTrue(first.newBestTime)
        XCTAssertTrue(infinite.hasBestTime(mode: GameMode.classic, difficulty: easy))
        XCTAssertFalse(infinite.hasBestTime(mode: GameMode.killer, difficulty: easy))
    }
}
