import Foundation
import XCTest
import SudokuCore

/// `PlayClock` (teach E4b, PLAN-e4 §8.2, §8.3, §8.4): the clock runs only while the scene is active, no lesson sheet
/// is open and the game is not stopped; it resumes exactly once when the sheet closes.
final class PlayClockTests: XCTestCase {

    /// Whole seconds since a fixed origin, so every elapsed value is exact.
    private func t(_ seconds: Int) -> Date {
        return Date(timeIntervalSince1970: 1_000_000 + TimeInterval(seconds))
    }

    private func assertGate(_ clock: PlayClock, file: StaticString = #filePath, line: UInt = #line) {
        let expected: Bool = clock.sceneActive && !clock.lessonOpen && !clock.isStopped
        XCTAssertEqual(clock.isRunning, expected, "gate invariant", file: file, line: line)
    }

    func testRunsOnlyWhenActiveAndNoLesson() {
        var clock = PlayClock(elapsedSeconds: 10, stopped: false)
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(clock.elapsed(at: t(100)), 10)
        clock.setScene(active: true, at: t(0))
        XCTAssertTrue(clock.isRunning)
        assertGate(clock)
        XCTAssertEqual(clock.elapsed(at: t(5)), 15)
        clock.setScene(active: false, at: t(7))
        XCTAssertFalse(clock.isRunning)
        assertGate(clock)
        XCTAssertEqual(clock.elapsed(at: t(50)), 17)
        clock.setLesson(open: true, at: t(50))
        clock.setScene(active: true, at: t(51))
        XCTAssertFalse(clock.isRunning)
        assertGate(clock)
        XCTAssertEqual(clock.elapsed(at: t(60)), 17)
    }

    func testLessonOpenFoldsAndFreezes() {
        var clock = PlayClock(elapsedSeconds: 312, stopped: false)
        clock.setScene(active: true, at: t(0))
        clock.setLesson(open: true, at: t(8))
        XCTAssertFalse(clock.isRunning)
        XCTAssertNil(clock.runningSince)
        XCTAssertEqual(clock.baseSeconds, 320)
        XCTAssertEqual(clock.elapsed(at: t(8)), 320)
        XCTAssertEqual(clock.elapsed(at: t(500)), 320)
        assertGate(clock)
    }

    func testBackgroundWhileLessonOpenStaysPaused() {
        var clock = PlayClock(elapsedSeconds: 0, stopped: false)
        clock.setScene(active: true, at: t(0))
        clock.setLesson(open: true, at: t(4))
        clock.setScene(active: false, at: t(10))
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(clock.elapsed(at: t(10)), 4)
        XCTAssertEqual(clock.elapsed(at: t(90)), 4)
        assertGate(clock)
    }

    func testForegroundWithLessonOpenStaysPaused() {
        var clock = PlayClock(elapsedSeconds: 0, stopped: false)
        clock.setScene(active: true, at: t(0))
        clock.setLesson(open: true, at: t(3))
        clock.setScene(active: false, at: t(5))
        clock.setScene(active: true, at: t(20))
        XCTAssertFalse(clock.isRunning)
        clock.setScene(active: true, at: t(25))
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(clock.elapsed(at: t(40)), 3)
        assertGate(clock)
    }

    func testLessonCloseResumesExactlyOnce() {
        var clock = PlayClock(elapsedSeconds: 0, stopped: false)
        clock.setScene(active: true, at: t(0))
        clock.setLesson(open: true, at: t(10))
        clock.setLesson(open: false, at: t(30))
        XCTAssertTrue(clock.isRunning)
        XCTAssertEqual(clock.runningSince, t(30))
        // Repeated close and active events are no-ops: the stretch still starts at 30.
        clock.setLesson(open: false, at: t(35))
        clock.setScene(active: true, at: t(36))
        XCTAssertEqual(clock.runningSince, t(30))
        XCTAssertEqual(clock.elapsed(at: t(40)), 20)
        assertGate(clock)
    }

    func testLessonCloseWhileInactiveWaitsForActive() {
        var clock = PlayClock(elapsedSeconds: 0, stopped: false)
        clock.setScene(active: true, at: t(0))
        clock.setLesson(open: true, at: t(5))
        clock.setScene(active: false, at: t(6))
        clock.setLesson(open: false, at: t(20))
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(clock.elapsed(at: t(30)), 5)
        clock.setScene(active: true, at: t(30))
        XCTAssertTrue(clock.isRunning)
        XCTAssertEqual(clock.elapsed(at: t(32)), 7)
        assertGate(clock)
    }

    func testStoppedNeverRunsAgain() {
        var frozen = PlayClock(elapsedSeconds: 312, stopped: true)
        frozen.setScene(active: true, at: t(0))
        frozen.setLesson(open: true, at: t(1))
        frozen.setLesson(open: false, at: t(2))
        XCTAssertFalse(frozen.isRunning)
        XCTAssertEqual(frozen.elapsed(at: t(100)), 312)
        assertGate(frozen)

        var clock = PlayClock(elapsedSeconds: 0, stopped: false)
        clock.setScene(active: true, at: t(0))
        clock.stop(at: t(12))
        XCTAssertTrue(clock.isStopped)
        XCTAssertEqual(clock.elapsed(at: t(12)), 12)
        clock.setScene(active: false, at: t(13))
        clock.setScene(active: true, at: t(14))
        clock.setLesson(open: false, at: t(15))
        clock.restart(at: t(16))
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(clock.elapsed(at: t(99)), 0)
        assertGate(clock)
    }

    func testRestartKeepsGate() {
        var running = PlayClock(elapsedSeconds: 50, stopped: false)
        running.setScene(active: true, at: t(0))
        running.restart(at: t(10))
        XCTAssertTrue(running.isRunning)
        XCTAssertEqual(running.elapsed(at: t(10)), 0)
        XCTAssertEqual(running.elapsed(at: t(13)), 3)
        assertGate(running)

        var paused = PlayClock(elapsedSeconds: 50, stopped: false)
        paused.setScene(active: true, at: t(0))
        paused.setLesson(open: true, at: t(2))
        paused.restart(at: t(10))
        XCTAssertFalse(paused.isRunning)
        XCTAssertEqual(paused.elapsed(at: t(20)), 0)
        paused.setLesson(open: false, at: t(20))
        XCTAssertTrue(paused.isRunning)
        XCTAssertEqual(paused.elapsed(at: t(25)), 5)
        assertGate(paused)
    }

    /// Seeded random event sequences against a tiny reference model that integrates time while the gate is open;
    /// the elapsed value never decreases between events.
    func testRandomEventOrderMatchesReference() {
        var rng = SplitMix64(seed: 0xC10C_4B)
        for _ in 0..<200 {
            let start: Int = rng.below(600)
            let frozen: Bool = rng.below(8) == 0
            var clock = PlayClock(elapsedSeconds: start, stopped: frozen)
            var refElapsed: Int = start
            var refActive: Bool = false
            var refLesson: Bool = false
            var refStopped: Bool = frozen
            var now: Int = 0
            var previous: Int = clock.elapsed(at: t(now))
            for _ in 0..<40 {
                let delta: Int = rng.below(20)
                if refActive && !refLesson && !refStopped {
                    refElapsed += delta
                }
                now += delta
                let date: Date = t(now)
                let event: Int = rng.below(10)
                switch event {
                case 0, 1:
                    clock.setScene(active: true, at: date)
                    refActive = true
                case 2, 3:
                    clock.setScene(active: false, at: date)
                    refActive = false
                case 4, 5:
                    clock.setLesson(open: true, at: date)
                    refLesson = true
                case 6, 7:
                    clock.setLesson(open: false, at: date)
                    refLesson = false
                case 8:
                    let wasRunning: Bool = refActive && !refLesson && !refStopped
                    clock.restart(at: date)
                    refElapsed = 0
                    XCTAssertEqual(clock.isRunning, wasRunning)
                    previous = 0
                default:
                    if rng.below(4) == 0 {
                        clock.stop(at: date)
                        refStopped = true
                    }
                }
                let value: Int = clock.elapsed(at: date)
                XCTAssertEqual(value, refElapsed)
                XCTAssertGreaterThanOrEqual(value, previous)
                XCTAssertEqual(clock.isRunning, refActive && !refLesson && !refStopped)
                XCTAssertEqual(clock.sceneActive, refActive)
                XCTAssertEqual(clock.lessonOpen, refLesson)
                XCTAssertEqual(clock.isStopped, refStopped)
                previous = value
            }
        }
    }
}
