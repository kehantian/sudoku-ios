import XCTest
import SudokuCore

/// APP-18 (PLAN-idle-hint §2, §9.1): the idle-hint countdown. Wall-clock time is injected.
final class IdleHintTimerTests: XCTestCase {

    private static let t0: Date = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private static func at(_ seconds: TimeInterval) -> Date {
        return IdleHintTimerTests.t0.addingTimeInterval(seconds)
    }

    func testNoDeadlineWhileIneligible() {
        var timer = IdleHintTimer()
        XCTAssertEqual(IdleHintTimer.defaultDelay, 120)
        XCTAssertEqual(timer.delay, 120)
        XCTAssertNil(timer.deadline)
        XCTAssertFalse(timer.isDue(at: IdleHintTimerTests.at(10_000)))
        timer.activity(at: IdleHintTimerTests.at(5))
        XCTAssertNil(timer.deadline)
        XCTAssertNil(timer.quietSince)
    }

    func testDueExactlyAfterDelay() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(120))
        XCTAssertFalse(timer.isDue(at: IdleHintTimerTests.at(119.9)))
        XCTAssertTrue(timer.isDue(at: IdleHintTimerTests.at(120)))
        XCTAssertTrue(timer.isDue(at: IdleHintTimerTests.at(500)))
    }

    func testActivityRestartsTheCountdown() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.activity(at: IdleHintTimerTests.at(100))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(220))
        XCTAssertFalse(timer.isDue(at: IdleHintTimerTests.at(150)))
        XCTAssertTrue(timer.isDue(at: IdleHintTimerTests.at(220)))
    }

    func testRegainingEligibilityResetsNotFreezes() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.setEligible(false, at: IdleHintTimerTests.at(100))
        XCTAssertNil(timer.deadline)
        XCTAssertFalse(timer.isDue(at: IdleHintTimerTests.at(130)))
        timer.setEligible(true, at: IdleHintTimerTests.at(300))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(420))
    }

    func testRepeatedEligibleKeepsTheDeadline() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.setEligible(true, at: IdleHintTimerTests.at(50))
        timer.setEligible(true, at: IdleHintTimerTests.at(90))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(120))
    }

    func testShownHoldsUntilActivity() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.markShown()
        XCTAssertNil(timer.deadline)
        XCTAssertFalse(timer.isDue(at: IdleHintTimerTests.at(10_000)))
        timer.activity(at: IdleHintTimerTests.at(400))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(520))
    }

    func testSuppressHoldsUntilActivity() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.suppress()
        XCTAssertTrue(timer.isSuppressed)
        XCTAssertFalse(timer.isHeld)
        XCTAssertNil(timer.deadline)
        timer.setEligible(true, at: IdleHintTimerTests.at(200))
        XCTAssertNil(timer.deadline, "a repeated true is no new stretch")
        // APP-18 review B3: background and back (false -> true) is no activity; the same board is not traced again.
        timer.setEligible(false, at: IdleHintTimerTests.at(210))
        XCTAssertNil(timer.deadline)
        timer.setEligible(true, at: IdleHintTimerTests.at(220))
        XCTAssertNil(timer.deadline, "regaining eligibility does not end a suppression")
        XCTAssertFalse(timer.isDue(at: IdleHintTimerTests.at(10_000)))
        XCTAssertTrue(timer.isSuppressed)
        timer.activity(at: IdleHintTimerTests.at(300))
        XCTAssertFalse(timer.isSuppressed)
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(420))
    }

    /// Activity while not eligible still ends a suppression: the next gain of eligibility starts a fresh countdown.
    func testSuppressEndsWithActivityWhileIneligible() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.suppress()
        timer.setEligible(false, at: IdleHintTimerTests.at(50))
        timer.activity(at: IdleHintTimerTests.at(60))
        XCTAssertNil(timer.deadline)
        timer.setEligible(true, at: IdleHintTimerTests.at(70))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(190))
    }

    func testHoldEndsWhenEligibilityReturns() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.markShown()
        timer.setEligible(false, at: IdleHintTimerTests.at(150))
        timer.setEligible(true, at: IdleHintTimerTests.at(160))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(280))
        XCTAssertFalse(timer.isHeld)
        XCTAssertFalse(timer.isSuppressed, "a shown hint never suppresses")
    }

    func testCustomDelay() {
        var timer = IdleHintTimer(delay: 3)
        XCTAssertEqual(timer.delay, 3)
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        XCTAssertFalse(timer.isDue(at: IdleHintTimerTests.at(2.9)))
        XCTAssertTrue(timer.isDue(at: IdleHintTimerTests.at(3)))
        XCTAssertEqual(IdleHintTimer(delay: -5).delay, 0)
    }
}
