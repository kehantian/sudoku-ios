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
        XCTAssertNil(timer.deadline)
        timer.setEligible(true, at: IdleHintTimerTests.at(200))
        XCTAssertNil(timer.deadline, "a repeated true is no new stretch")
        timer.activity(at: IdleHintTimerTests.at(300))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(420))
    }

    func testHoldEndsWhenEligibilityReturns() {
        var timer = IdleHintTimer()
        timer.setEligible(true, at: IdleHintTimerTests.at(0))
        timer.markShown()
        timer.setEligible(false, at: IdleHintTimerTests.at(150))
        timer.setEligible(true, at: IdleHintTimerTests.at(160))
        XCTAssertEqual(timer.deadline, IdleHintTimerTests.at(280))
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
