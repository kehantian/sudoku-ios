import XCTest
import CoreGraphics
@testable import Sudoku

/// The home's latched bar-visible frame (APP-21 F2a, `HomeLatchState`), and the `HomeMetrics` below the system large
/// title (APP-21 F1a) with their vertical balance. Pure value logic: no view is built.
///
/// The latch rules do not depend on the numbers: their frames are iPhone 17 class samples from early nav probe records
/// (712 pt with the bottom tab bar, 763 pt without, CI 47116911620) and an assumed 50 pt iPad top bar.
/// `testThePhonesTopEdgeNeverMovesThroughAPushAndPop` uses today's frame. The `HomeMetrics` tests use the viewports of
/// the CI devices (`Screen`).
final class HomeLayoutLatchTests: XCTestCase {
    private let atRest = HomeFrame(width: 402, height: 712, minY: 160)
    private let phonePushed = HomeFrame(width: 402, height: 763, minY: 160)
    private let padRest = HomeFrame(width: 834, height: 1050, minY: 150)
    private let padPushed = HomeFrame(width: 834, height: 1100, minY: 100)

    /// The state of a home that was at rest with `rest`, then had a screen pushed (bar-less `pushed` reported).
    private func pushedState(rest: HomeFrame, pushed: HomeFrame) -> HomeLatchState {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: true)
        state.record(rest, pathIsEmpty: true)
        state.navigate(pathIsEmpty: false)
        state.record(pushed, pathIsEmpty: false)
        return state
    }

    // MARK: - Latch

    /// At rest the live frame is used even when the latch holds a different, valid frame (a genuine resize).
    func testAtRestUsesTheLiveFrameNotTheLatch() {
        var state = HomeLatchState()
        state.record(atRest, pathIsEmpty: true)
        let live = HomeFrame(width: 402, height: 740, minY: 160)
        let viewport = state.viewport(live: live, pathIsEmpty: true)
        XCTAssertEqual(viewport, HomeViewport(size: live.size, top: 0, bottom: 0))
    }

    func testNoLatchUsesTheLiveFrame() {
        let state = HomeLatchState()
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: false)
        XCTAssertEqual(viewport, HomeViewport(size: phonePushed.size, top: 0, bottom: 0))
    }

    /// iPhone: the bottom bar is gone, the frame is 51 pt taller and starts at the same y. The page keeps 712 pt and
    /// the 51 pt below it stay clear.
    func testPhonePushedKeepsTheBarVisibleSizeAndClearsTheBottom() {
        let state = pushedState(rest: atRest, pushed: phonePushed)
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, CGSize(width: 402, height: 712))
        XCTAssertEqual(viewport.top, 0, accuracy: 0.001)
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// iPad: the top bar is gone, the frame starts 50 pt higher and is 50 pt taller. The page is pushed down by the
    /// 50 pt, so its content sits at the same window y as at rest.
    func testPadPushedPadsTheTopByTheMissingBar() {
        let state = pushedState(rest: padRest, pushed: padPushed)
        let viewport = state.viewport(live: padPushed, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, CGSize(width: 834, height: 1050))
        XCTAssertEqual(viewport.top, 50, accuracy: 0.001)
        XCTAssertEqual(viewport.bottom, 0, accuracy: 0.001)
        XCTAssertEqual(padPushed.minY + viewport.top, padRest.minY, accuracy: 0.001)
        XCTAssertEqual(viewport.top + viewport.size.height + viewport.bottom, padPushed.height, accuracy: 0.001)
    }

    /// Review blocker 1. The old view mixed the height of the current pass (1100) with the top edge of the previous
    /// callback (150, the at-rest edge): all 50 pt of clear space went below the page and the content began 50 pt too
    /// high. The viewport is a function of ONE live frame, so the coherent frame gives the 50 pt on top; the mixed one
    /// is what the view must never build (it is read from `geo` in the same pass; this test pins the difference).
    func testStaleTopEdgeWouldPadTheBottomInsteadOfTheTop() {
        let state = pushedState(rest: padRest, pushed: padPushed)
        let coherent = state.viewport(live: HomeFrame(size: padPushed.size, minY: padPushed.minY), pathIsEmpty: false)
        XCTAssertEqual(coherent.top, 50, accuracy: 0.001)
        XCTAssertEqual(coherent.bottom, 0, accuracy: 0.001)
        let mixed = state.viewport(live: HomeFrame(size: padPushed.size, minY: padRest.minY), pathIsEmpty: false)
        XCTAssertEqual(mixed.top, 0, accuracy: 0.001, "a one-pass-old top edge puts the slack at the bottom")
        XCTAssertEqual(mixed.bottom, 50, accuracy: 0.001)
        XCTAssertNotEqual(coherent, mixed)
    }

    /// The iPhone 17 with the title in the bar row, the row the pushed screens use too: the top edge stays at y = 116
    /// from the push to the end, so the page keeps its place and only the 49 pt of the tab bar come and go below it.
    func testThePhonesTopEdgeNeverMovesThroughAPushAndPop() {
        let rest = HomeFrame(width: 402, height: 675, minY: 116)
        let pushed = HomeFrame(width: 402, height: 724, minY: 116)
        let held = HomeViewport(size: rest.size, top: 0, bottom: 49)
        var state = pushedState(rest: rest, pushed: pushed)
        XCTAssertEqual(state.viewport(live: pushed, pathIsEmpty: false), held)
        state.navigate(pathIsEmpty: true)
        XCTAssertEqual(state.viewport(live: pushed, pathIsEmpty: true), held)
        state.record(rest, pathIsEmpty: true)
        XCTAssertEqual(state.viewport(live: rest, pathIsEmpty: true), HomeViewport(size: rest.size, top: 0, bottom: 0))
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, rest)
    }

    func testWidthChangeFallsBackToTheLiveFrame() {
        let state = pushedState(rest: atRest, pushed: phonePushed)
        let live = HomeFrame(width: 874, height: 402, minY: 100)
        let viewport = state.viewport(live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport, HomeViewport(size: CGSize(width: 874, height: 402), top: 0, bottom: 0))
    }

    func testSubPointWidthNoiseKeepsTheLatch() {
        let state = pushedState(rest: atRest, pushed: phonePushed)
        let live = HomeFrame(width: 402.2, height: 763, minY: 160)
        let viewport = state.viewport(live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, atRest.size)
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// A live frame shorter than the latched one (Stage Manager resize while pushed) cannot hold it.
    func testShorterLiveFrameFallsBack() {
        let state = pushedState(rest: atRest, pushed: phonePushed)
        let live = HomeFrame(width: 402, height: 600, minY: 160)
        XCTAssertEqual(state.viewport(live: live, pathIsEmpty: false),
                       HomeViewport(size: live.size, top: 0, bottom: 0))
    }

    /// A much taller live frame is not a tab bar: the latch is dropped instead of leaving a huge clear strip.
    func testMuchTallerLiveFrameFallsBack() {
        let state = pushedState(rest: atRest, pushed: phonePushed)
        let live = HomeFrame(width: 402, height: 712 + HomeLayoutLatch.maxBarSlack + 1, minY: 160)
        let viewport = state.viewport(live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, live.size)
        XCTAssertEqual(viewport.bottom, 0, accuracy: 0.001)
    }

    func testLiveFrameStartingBelowTheLatchedOneFallsBack() {
        let state = pushedState(rest: atRest, pushed: phonePushed)
        let live = HomeFrame(width: 402, height: 700, minY: 200)
        XCTAssertEqual(state.viewport(live: live, pathIsEmpty: false), HomeViewport(size: live.size, top: 0, bottom: 0))
    }

    // MARK: - Latch release (review blocker 2)

    /// A pushed frame never replaces the latch, however often it is reported.
    func testPushedFramesDoNotTouchTheLatch() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.record(phonePushed, pathIsEmpty: false)
        XCTAssertEqual(state.latched, atRest)
    }

    /// Commit, first update: the path is empty but the frame is still the bar-less one. The latch is kept and the page
    /// is still laid out in it: no jump at commit, and the transitional frame is not adopted.
    func testEmptyPathWithTheBarLessFrameKeepsTheLatchAndTheLayout() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.record(phonePushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: true)
        XCTAssertEqual(viewport.size, atRest.size)
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// Commit, animated bar: an intermediate frame (here 20 pt taller than at rest) is neither adopted nor allowed to
    /// move the page: it is laid out in the latch with the clear strip, and the strip ends at the settled frame.
    func testAnIntermediateFrameAfterTheCommitIsNeitherAdoptedNorMovesThePage() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        let viewport = state.viewport(live: middle, pathIsEmpty: true)
        XCTAssertEqual(viewport.size, atRest.size)
        XCTAssertEqual(viewport.bottom, 20, accuracy: 0.001)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.viewport(live: atRest, pathIsEmpty: true),
                       HomeViewport(size: atRest.size, top: 0, bottom: 0))
    }

    /// Commit, in the other order: the bar-visible frame is the first report. The page is already in it and the
    /// latch keeps the same frame after `settle`.
    func testBarVisibleFrameFirstAfterTheCommit() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.viewport(live: atRest, pathIsEmpty: true),
                       HomeViewport(size: atRest.size, top: 0, bottom: 0))
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertFalse(state.holding)
    }

    /// The settled frame replaces the latch only at `settle`; afterwards an empty path uses the live frame again.
    func testSettleAdoptsTheLastFrameAndEndsTheHold() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        let resized = HomeFrame(width: 402, height: 690, minY: 160)
        state.record(resized, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest, "not adopted during the hold")
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertEqual(state.latched, resized)
        XCTAssertEqual(state.viewport(live: resized, pathIsEmpty: true),
                       HomeViewport(size: resized.size, top: 0, bottom: 0))
    }

    /// R2 (N2): a bar that never comes back. The quiet wait does not adopt the bar-less frame (it is "latch + clear
    /// strip", which a late bar frame would turn back into the latch); the cap does, and then it is laid out without a
    /// clear strip.
    func testABarThatNeverReturnsIsAdoptedAtTheCapNotAtTheQuietWait() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.record(phonePushed, pathIsEmpty: true)
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertTrue(state.holding, "quiet is not settled while the strip is there")
        XCTAssertEqual(state.latched, atRest)
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, phonePushed)
        XCTAssertEqual(state.viewport(live: phonePushed, pathIsEmpty: true),
                       HomeViewport(size: phonePushed.size, top: 0, bottom: 0))
    }

    /// Rapid re-push while the commit settles: the latch is still the rest frame and the new push uses it.
    func testRePushDuringTheHoldKeepsTheRestLatch() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.record(phonePushed, pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: false)
        XCTAssertEqual(state.latched, atRest)
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, atRest.size)
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// A fixture launch that starts pushed has no latch; the first frame after the pop is adopted at once.
    func testLaunchPushedThenPopAdoptsTheFirstFrame() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        XCTAssertNil(state.latched)
        XCTAssertEqual(state.viewport(live: phonePushed, pathIsEmpty: false),
                       HomeViewport(size: phonePushed.size, top: 0, bottom: 0))
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, phonePushed)
        state.record(atRest, pathIsEmpty: true)
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
    }

    // MARK: - Hold and settle (N1, N2, N3)

    /// N1: a push and a pop with no frame reported while pushed. The hold is armed by the navigation, so the first
    /// bar-less frame after the commit is neither adopted nor laid out unlatched.
    func testPushPopWithoutAnyPushedFrameStillHolds() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        state.navigate(pathIsEmpty: false)
        XCTAssertTrue(state.holding)
        state.navigate(pathIsEmpty: true)
        XCTAssertTrue(state.holding)
        // The home lays out in the latch at the commit (no frame reported yet, the live frame is still the rest one).
        XCTAssertEqual(state.viewport(live: atRest, pathIsEmpty: true),
                       HomeViewport(size: atRest.size, top: 0, bottom: 0))
        // The first report is the bar-less frame, after the path emptied.
        state.record(phonePushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest, "the bar-less frame must not become the latch")
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: true)
        XCTAssertEqual(viewport.size, atRest.size)
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// N1, iPad: the same push and pop without a pushed frame; the top bar is missing in the first frame after commit.
    func testPadPushPopWithoutAnyPushedFrameStillHolds() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: true)
        state.record(padRest, pathIsEmpty: true)
        state.navigate(pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(padPushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, padRest)
        let viewport = state.viewport(live: padPushed, pathIsEmpty: true)
        XCTAssertEqual(viewport.size, padRest.size)
        XCTAssertEqual(viewport.top, 50, accuracy: 0.001)
    }

    /// N1: a navigation that reports no frame at all arms nothing at rest: an empty path never holds by itself.
    func testNavigationToEmptyAloneDoesNotHold() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, atRest)
    }

    /// N2: a late sample. The wait started for revision r; a frame arrives before it ends. The wait must not adopt.
    func testSettleOfAStaleRevisionIsIgnored() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        let waiting = state.revision
        // A late sample arrives; the wait that started at `waiting` runs out anyway (cancelled or not).
        state.record(atRest, pathIsEmpty: true)
        state.settle(revision: waiting, pathIsEmpty: true)
        XCTAssertTrue(state.holding, "a stale wait ends nothing")
        XCTAssertEqual(state.latched, atRest, "the 732 frame is not adopted")
        // The wait for the current revision adopts the frame that was quiet.
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, atRest)
    }

    /// N2: the effective height sequence 712 → 732 → 712 is not produced: a 732 frame followed by 712 inside the quiet
    /// period never becomes the latch, and the page stays at 712 throughout.
    func testNoHeightFlickerWhenTheLateFrameFollowsAnIntermediateOne() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        let staleWait = state.revision
        XCTAssertEqual(state.viewport(live: middle, pathIsEmpty: true).size.height, 712)
        state.settle(revision: staleWait - 1, pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        state.settle(revision: staleWait, pathIsEmpty: true)
        XCTAssertEqual(state.viewport(live: atRest, pathIsEmpty: true).size.height, 712)
        XCTAssertEqual(state.latched, atRest)
    }

    /// N2: re-push at the task boundary. The wait started after the pop; the re-push makes a new revision and a
    /// non-empty path, so even a wait that was not cancelled adopts nothing, and the next hold has the rest frame.
    func testSettleAfterARePushIsIgnored() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        let waiting = state.revision
        state.navigate(pathIsEmpty: false)
        state.settle(revision: waiting, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertTrue(state.holding)
        // Even with the current revision, a non-empty path never settles.
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertTrue(state.holding)
    }

    /// N2 / R2: the quiet wait for the current revision on the bar-less frame keeps the hold (latch + strip); the
    /// cap adopts the last frame (a bar that never returns).
    func testQuietWaitOnTheBarLessFrameKeepsTheHold() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertTrue(state.holding)
        XCTAssertEqual(state.latched, atRest)
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        XCTAssertEqual(state.latched, phonePushed, "the last frame is the bar-less one: that is what the home has")
        XCTAssertFalse(state.holding)
    }

    /// N2 / R2: the bar frame comes after the quiet wait ran on the bar-less frame (CI: 410 ms after the commit on a
    /// loaded iPhone 17e). The wait did not adopt the bar-less frame, so the late bar frame causes no relayout: the
    /// page is 712 pt throughout, and the next quiet wait ends the hold on the latch.
    func testLateBarFrameAfterTheQuietWaitCausesNoRelayout() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertTrue(state.holding)
        let during = state.viewport(live: phonePushed, pathIsEmpty: true)
        XCTAssertEqual(during.size, atRest.size)
        XCTAssertEqual(during.bottom, 51, accuracy: 0.001)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.viewport(live: atRest, pathIsEmpty: true),
                       HomeViewport(size: atRest.size, top: 0, bottom: 0))
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertTrue(state.latchedIsRest)
    }

    /// N3: launched already pushed, popped, first frame is the bar-less 763, then the bar-visible 712 is reported, then
    /// a rapid re-push before the settle: the latch is the 712 the home displayed, not 763.
    func testPushedLaunchPopRePushCarriesTheDisplayedFrame() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, phonePushed)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest, "a latch that was never a rest frame follows the displayed frame")
        let waiting = state.revision
        state.navigate(pathIsEmpty: false)
        state.settle(revision: waiting, pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: false)
        XCTAssertEqual(state.latched, atRest)
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, atRest.size, "the second push is laid out at 712, not 763")
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// N3: after the pushed-launch settle the latch is a rest frame: the following pop holds like any other.
    func testPushedLaunchLatchBecomesARestFrameAtSettle() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertTrue(state.latchedIsRest)
        XCTAssertFalse(state.holding)
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
    }

    // MARK: - Round 3 (B3-1 resize cannot stay stuck, B3-2 provisional latch does not jitter)

    /// B3-1: a same-width iPad resize 1050 → 1120 while the hold is on: reports alternate 1120 / 1120.25 every 200 ms,
    /// so the quiet wait (revision) never ends and the page stays at 1050 with a growing strip. That is what the
    /// debounce alone does (pinned here); the hold's upper bound releases it.
    func testContinuousResizeReportsKeepTheDebounceBusyButTheHoldExpires() {
        var state = pushedState(rest: padRest, pushed: padPushed)
        state.navigate(pathIsEmpty: true)
        let generation = state.capToken
        let a = HomeFrame(width: 834, height: 1120, minY: 150)
        let b = HomeFrame(width: 834, height: 1120.25, minY: 150)
        var waits: [Int] = []
        for i in 0..<10 {
            state.record(i % 2 == 0 ? a : b, pathIsEmpty: true)
            waits.append(state.revision)
        }
        for stale in waits.dropLast() {
            state.settle(revision: stale, pathIsEmpty: true)
        }
        XCTAssertTrue(state.holding, "every report restarted the quiet wait: none of the earlier ones may adopt")
        XCTAssertEqual(state.capToken, generation, "reports that are not the latch frame do not restart the cap")
        let during = state.viewport(live: b, pathIsEmpty: true)
        XCTAssertEqual(during.size.height, 1050)
        XCTAssertEqual(during.bottom, 70.25, accuracy: 0.001, "the old viewport with a clear strip")
        state.expire(capToken: generation, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, b)
        XCTAssertTrue(state.latchedIsRest)
        XCTAssertEqual(state.viewport(live: b, pathIsEmpty: true), HomeViewport(size: b.size, top: 0, bottom: 0))
    }

    /// B3-1: frames that keep coming after the expiry are at-rest frames and are adopted at once.
    func testFramesAfterTheExpiryAreAdoptedAtOnce() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        let next = HomeFrame(width: 402, height: 740, minY: 160)
        state.record(next, pathIsEmpty: true)
        XCTAssertEqual(state.latched, next)
        XCTAssertFalse(state.holding)
    }

    /// B3-1: the expiry of an older commit, or after a re-push, or without a hold, changes nothing.
    func testExpireOfAStaleCommitOrAfterARePushIsIgnored() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        let first = state.capToken
        state.record(phonePushed, pathIsEmpty: true)
        state.navigate(pathIsEmpty: false)
        state.expire(capToken: first, pathIsEmpty: true)
        XCTAssertTrue(state.holding, "path is non-empty: the re-push is still pushed")
        XCTAssertEqual(state.latched, atRest)
        state.navigate(pathIsEmpty: true)
        XCTAssertEqual(state.capToken, first + 1)
        state.expire(capToken: first, pathIsEmpty: true)
        XCTAssertTrue(state.holding, "the first commit's wait must not end the second hold")
        XCTAssertEqual(state.latched, atRest)
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        let ended = state
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        XCTAssertEqual(state, ended, "an ended hold ignores a second expiry")
    }

    /// B3-1: at rest nothing ever starts a commit generation.
    func testNoCommitGenerationAtRest() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        state.record(HomeFrame(width: 402, height: 740, minY: 160), pathIsEmpty: true)
        XCTAssertEqual(state.commitGeneration, 0)
    }

    /// B3-1: the commit is counted once whether the navigation callback or the frame report sees it first.
    func testCommitGenerationIsCountedOnceWhicheverEdgeComesFirst() {
        var navigationFirst = pushedState(rest: atRest, pushed: phonePushed)
        navigationFirst.navigate(pathIsEmpty: true)
        navigationFirst.record(phonePushed, pathIsEmpty: true)
        var frameFirst = pushedState(rest: atRest, pushed: phonePushed)
        frameFirst.record(phonePushed, pathIsEmpty: true)
        frameFirst.navigate(pathIsEmpty: true)
        XCTAssertEqual(navigationFirst.commitGeneration, 1)
        XCTAssertEqual(frameFirst.commitGeneration, 1)
    }

    /// B3-2: pushed launch → pop → the first report is the bar-visible 712 → a transient 732 → 712 again, all before the
    /// settle. The provisional latch stays 712 and the page never goes through 732.
    func testPushedLaunchPopFirstBarVisibleThenTransientLargerFrameKeepsTheFirstLatch() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest, "a taller transient that the latch fits is not adopted")
        XCTAssertEqual(state.viewport(live: middle, pathIsEmpty: true).size.height, 712)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertEqual(state.viewport(live: atRest, pathIsEmpty: true).size.height, 712)
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertTrue(state.latchedIsRest)
    }

    /// B3-2: the bar-less frame first, then the animated 732, then 712: each frame the provisional latch cannot fit
    /// replaces it, so the latch ends at 712 (it follows the displayed frame down, as in N3).
    func testPushedLaunchPopBarLessThenAnimatedFramesFollowsDownToTheBarVisibleOne() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(phonePushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, phonePushed)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        XCTAssertEqual(state.latched, middle)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        state.record(middle, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest, "and then a transient taller frame does not move it back up")
    }

    /// B3-2, iPad: the same rule with the top edge: the bar-visible frame starts lower; the bar-less one (starts higher,
    /// taller) after it is not adopted, and a bar-less frame before it is replaced.
    func testPadPushedLaunchProvisionalLatchPrefersTheBarVisibleFrame() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(padPushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(padRest, pathIsEmpty: true)
        state.record(padPushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, padRest)
        var other = HomeLatchState()
        other.navigate(pathIsEmpty: false)
        other.navigate(pathIsEmpty: true)
        other.record(padPushed, pathIsEmpty: true)
        other.record(padRest, pathIsEmpty: true)
        XCTAssertEqual(other.latched, padRest)
    }

    // MARK: - Rounds 4 and 5 (bounded cap restart, live path, provisional recovery)

    /// B4-1: rest 712 held, the commit, then 712 → 732 → 712 with the cap firing in the middle. The cap that was
    /// started before the first latch sighting is stale. The latch and viewport stay 712 through that expiry and
    /// the quiet wait adopts 712 if the stream settles during the extension.
    func testFirstLatchSightingExtendsTheCapThroughABriefTallerFrame() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        let commitCap = state.capToken
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.capToken, commitCap + 1)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        state.expire(capToken: commitCap, pathIsEmpty: true)
        XCTAssertTrue(state.holding, "the wait started at the commit is stale")
        XCTAssertEqual(state.latched, atRest)
        XCTAssertEqual(state.viewport(live: middle, pathIsEmpty: true).size.height, 712)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.viewport(live: atRest, pathIsEmpty: true).size.height, 712)
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, atRest)
    }

    /// B5-1: 1050 / 1120 reports every 200 ms keep the debounce busy. The first match extends the cap, and the
    /// extended expiry remains valid through the rest of the stream.
    func testAlternatingResizeAndLatchReportsCanExtendTheCapOnlyOnce() {
        var state = pushedState(rest: padRest, pushed: padPushed)
        state.navigate(pathIsEmpty: true)
        let commitCap = state.capToken
        let resized = HomeFrame(width: 834, height: 1120, minY: 150)
        state.record(padRest, pathIsEmpty: true) // 0.2 s
        let extendedCap = state.capToken
        XCTAssertEqual(extendedCap, commitCap + 1)
        for report in 2...8 { // 0.4 s through 1.6 s
            let previousRevision = state.revision
            state.record(report.isMultiple(of: 2) ? resized : padRest, pathIsEmpty: true)
            state.settle(revision: previousRevision, pathIsEmpty: true)
            XCTAssertEqual(state.capToken, extendedCap)
        }
        state.expire(capToken: commitCap, pathIsEmpty: true)
        XCTAssertTrue(state.holding)
        XCTAssertEqual(state.viewport(live: resized, pathIsEmpty: true).bottom, 70, accuracy: 0.001)
        state.expire(capToken: extendedCap, pathIsEmpty: true) // 1.7 s
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, resized)
        XCTAssertEqual(state.viewport(live: resized, pathIsEmpty: true),
                       HomeViewport(size: resized.size, top: 0, bottom: 0))
        state.record(padRest, pathIsEmpty: true)
        state.record(resized, pathIsEmpty: true)
        XCTAssertEqual(state.latched, resized)
        XCTAssertFalse(state.holding)

        state.navigate(pathIsEmpty: false)
        state.record(padPushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        let nextCommitCap = state.capToken
        state.record(resized, pathIsEmpty: true)
        XCTAssertEqual(state.capToken, nextCommitCap + 1, "a new pop has its own extension")
    }

    /// B4-1, still open: when nothing equal to the latch is reported for the whole window, the transient reported
    /// just before the cap is adopted (a transient cannot be told from a resize by a bound). Pinned, not hidden.
    func testCapStillAdoptsATransientWhenTheLatchFrameWasNotSeenInTheWindow() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, middle)
    }

    /// B4-2: the model re-pushed but neither observer delivered it yet: the stored path is still empty, the live
    /// path is not. Neither expiry nor the quiet wait may touch the 712 latch, and the later push keeps it.
    func testExpireAndSettleIgnoreARePushThatNoObserverDeliveredYet() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        state.navigate(pathIsEmpty: true)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(middle, pathIsEmpty: true)
        state.expire(capToken: state.capToken, pathIsEmpty: false)
        state.settle(revision: state.revision, pathIsEmpty: false)
        XCTAssertTrue(state.holding)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertTrue(state.latchedIsRest)
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        XCTAssertEqual(state.latched, atRest)
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: false)
        XCTAssertEqual(viewport.size.height, 712)
    }

    /// B4-3 / R1: pushed launch, same-width iPad frames 1050 pt at y=150 → 1010 pt at y=190 → 1050 pt at y=150. The
    /// provisional latch keeps the frame with the most chrome (1010) and never grows back; the quiet wait does not end
    /// the hold on the 1050 frame (it is "latch + 40 pt strip"), the cap adopts it: at most one relayout, and only if
    /// such a sub-rest frame exists (CI invariant A3 shows none does).
    func testProvisionalLatchKeepsTheMostChromeFrameUntilTheCap() {
        let first = HomeFrame(width: 834, height: 1050, minY: 150)
        let smaller = HomeFrame(width: 834, height: 1010, minY: 190)
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(padPushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(first, pathIsEmpty: true)
        state.record(smaller, pathIsEmpty: true)
        XCTAssertEqual(state.latched, smaller, "a frame the latch cannot fit still replaces it")
        let capBefore = state.capToken
        state.record(first, pathIsEmpty: true)
        XCTAssertEqual(state.latched, smaller, "a frame the latch fits has less chrome: not adopted")
        XCTAssertEqual(state.capToken, capBefore)
        let held = state.viewport(live: first, pathIsEmpty: true)
        XCTAssertEqual(held, HomeViewport(size: smaller.size, top: 40, bottom: 0))
        state.settle(revision: state.revision, pathIsEmpty: true)
        XCTAssertTrue(state.holding, "a 40 pt top strip is not settled")
        XCTAssertEqual(state.latched, smaller)
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, first)
        XCTAssertTrue(state.latchedIsRest)
    }

    /// B4-3 does not re-break B3-2: 712 → 732 → 712 stays 712, and the bar-less frame seen while pushed (the first
    /// frame after the pop too) is never recovered to after the bar-visible one replaced it.
    func testRecoveryDoesNotGrowTheLatchToATransientOrTheBarLessFrame() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        state.record(atRest, pathIsEmpty: true)
        state.record(middle, pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        var barLess = HomeLatchState()
        barLess.navigate(pathIsEmpty: false)
        barLess.record(phonePushed, pathIsEmpty: false)
        barLess.navigate(pathIsEmpty: true)
        barLess.record(phonePushed, pathIsEmpty: true)
        barLess.record(atRest, pathIsEmpty: true)
        barLess.record(phonePushed, pathIsEmpty: true)
        XCTAssertEqual(barLess.latched, atRest, "the frame seen while pushed is the bar-less one")
    }

    /// B5-2: after the 732 pt first report descends to 712 pt, the same-top 732 pt frame returning leaves 712 pt
    /// displayed (R1: nothing the latch fits grows it back), and the second pop keeps displaying 712 pt.
    func testRecoveryKeepsTheSmallerLatchWhenTheTallerOriginReturnsOnEitherPop() {
        let middle = HomeFrame(width: 402, height: 732, minY: 160)
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(middle, pathIsEmpty: true)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        state.record(middle, pathIsEmpty: true)
        let heldViewport = HomeViewport(size: atRest.size, top: 0, bottom: 20)
        XCTAssertTrue(state.holding)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertEqual(state.viewport(live: middle, pathIsEmpty: true), heldViewport)

        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(middle, pathIsEmpty: true)
        XCTAssertTrue(state.holding)
        XCTAssertEqual(state.latched, atRest)
        XCTAssertEqual(state.viewport(live: middle, pathIsEmpty: true), heldViewport)
    }

    /// B4-3 / R1: a later descent keeps the frame with the most chrome (1100 → 1050 → 1010 → 1050 keeps 1010) until the
    /// cap, which adopts the last frame (1050).
    func testLaterDescentKeepsTheMostChromeFrame() {
        let first = HomeFrame(width: 834, height: 1100, minY: 100)
        let second = HomeFrame(width: 834, height: 1050, minY: 150)
        let third = HomeFrame(width: 834, height: 1010, minY: 190)
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(first, pathIsEmpty: true)
        state.record(second, pathIsEmpty: true)
        state.record(third, pathIsEmpty: true)
        state.record(second, pathIsEmpty: true)
        XCTAssertEqual(state.latched, third)
        state.expire(capToken: state.capToken, pathIsEmpty: true)
        XCTAssertFalse(state.holding)
        XCTAssertEqual(state.latched, second)
    }

    // MARK: - Y3c: max chrome (R1), cap hygiene (R3)

    /// R1, review trace A (B5-2): pushed launch on iPad, 1075 @ 125 (mid-animation) → 1050 @ 150 (rest) → 1075 @ 125
    /// again. The rest frame is kept: the returning mid-animation frame is laid out as 1050 with a 25 pt top strip.
    func testPadMidAnimationFrameReturningAfterTheRestFrameIsNotRestored() {
        let middle = HomeFrame(width: 834, height: 1075, minY: 125)
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(padPushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(middle, pathIsEmpty: true)
        XCTAssertEqual(state.latched, middle)
        state.record(padRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, padRest)
        state.record(middle, pathIsEmpty: true)
        XCTAssertEqual(state.latched, padRest, "the mid-animation frame is not restored")
        XCTAssertEqual(state.viewport(live: middle, pathIsEmpty: true),
                       HomeViewport(size: padRest.size, top: 25, bottom: 0))
    }

    /// R1, review trace B (B5-2 without a pushed report): pushed launch on iPad that reported no frame while pushed,
    /// 1100 @ 100 (bar-less) → 1050 @ 150 → 1100 @ 100: the latch stays 1050.
    func testPadBarLessFrameWithoutAPushedReportIsNotRestored() {
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(padPushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, padPushed)
        state.record(padRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, padRest)
        state.record(padPushed, pathIsEmpty: true)
        XCTAssertEqual(state.latched, padRest, "the bar-less first frame is not restored")
        XCTAssertEqual(state.viewport(live: padPushed, pathIsEmpty: true),
                       HomeViewport(size: padRest.size, top: 50, bottom: 0))
    }

    /// R1, review trace C: pushed launch on iPhone, the inline-title frame 764 @ 108 → the large-title rest frame
    /// 712 @ 160 → 764 @ 108 again: the latch stays 712 (the inline frame is laid out as 712 with a 52 pt top strip).
    func testPhoneInlineTitleFrameReturningIsNotRestored() {
        let inline = HomeFrame(width: 402, height: 764, minY: 108)
        var state = HomeLatchState()
        state.navigate(pathIsEmpty: false)
        state.record(phonePushed, pathIsEmpty: false)
        state.navigate(pathIsEmpty: true)
        state.record(inline, pathIsEmpty: true)
        XCTAssertEqual(state.latched, inline)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest)
        state.record(inline, pathIsEmpty: true)
        XCTAssertEqual(state.latched, atRest, "the inline-title frame is not restored")
        XCTAssertEqual(state.viewport(live: inline, pathIsEmpty: true),
                       HomeViewport(size: atRest.size, top: 52, bottom: 0))
    }

    /// R3 (review nit 1): the frame report that empties the path and already matches the latch (frame-first commit)
    /// bumps the cap once (the commit), not twice; the extension stays available for the next matching report.
    func testFrameFirstCommitDoesNotSpendTheCapExtension() {
        var state = pushedState(rest: atRest, pushed: phonePushed)
        let before = state.capToken
        state.record(atRest, pathIsEmpty: true)
        state.navigate(pathIsEmpty: true)
        XCTAssertEqual(state.commitGeneration, 1)
        XCTAssertEqual(state.capToken, before + 1, "the commit only")
        XCTAssertFalse(state.didExtendCap)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.capToken, before + 2, "the one extension")
        XCTAssertTrue(state.didExtendCap)
        state.record(atRest, pathIsEmpty: true)
        XCTAssertEqual(state.capToken, before + 2)
    }

    /// R3 (review nit 3): the end of a hold resets the cap extension, so a home after a hold compares like a fresh one.
    func testEndHoldResetsTheCapExtension() {
        var settled = pushedState(rest: atRest, pushed: phonePushed)
        settled.navigate(pathIsEmpty: true)
        settled.record(atRest, pathIsEmpty: true)
        XCTAssertTrue(settled.didExtendCap)
        settled.settle(revision: settled.revision, pathIsEmpty: true)
        XCTAssertFalse(settled.holding)
        XCTAssertFalse(settled.didExtendCap)
        var expired = pushedState(rest: atRest, pushed: phonePushed)
        expired.navigate(pathIsEmpty: true)
        expired.record(atRest, pathIsEmpty: true)
        expired.expire(capToken: expired.capToken, pathIsEmpty: true)
        XCTAssertFalse(expired.holding)
        XCTAssertFalse(expired.didExtendCap)
        XCTAssertEqual(expired, settled, "same reports, same end state whichever wait ended the hold")
    }

    /// Without any pushed frame the hold never starts: an empty path takes every frame as it is (an at-rest resize).
    func testAtRestResizeIsAdoptedAtOnce() {
        var state = HomeLatchState()
        state.record(atRest, pathIsEmpty: true)
        let bigger = HomeFrame(width: 402, height: 780, minY: 160)
        state.record(bigger, pathIsEmpty: true)
        XCTAssertEqual(state.latched, bigger)
        XCTAssertFalse(state.holding)
    }

    /// The point of the latch: metrics from the latched size are the ones at rest, whatever the live frame.
    func testMetricsWhilePushedEqualTheMetricsAtRest() {
        let state = pushedState(rest: atRest, pushed: phonePushed)
        let rest = HomeMetrics(size: atRest.size, accessibilitySize: false, compactHero: false)
        let viewport = state.viewport(live: phonePushed, pathIsEmpty: false)
        let pushed = HomeMetrics(size: viewport.size, accessibilitySize: false, compactHero: false)
        XCTAssertEqual(pushed.heroHeight, rest.heroHeight)
        XCTAssertEqual(pushed.tileHeight, rest.tileHeight)
        XCTAssertEqual(pushed.sectionGap, rest.sectionGap)
        XCTAssertEqual(pushed.topInset, rest.topInset)
        let unlatched = HomeMetrics(size: phonePushed.size, accessibilitySize: false, compactHero: false)
        XCTAssertNotEqual(unlatched.heroHeight, rest.heroHeight, "the bar-less frame alone would resize the hero")
    }

    // MARK: - Title row and allowance (F1a; 54 compact, 106 compact large text, 96 regular KT choice in Y3d)

    /// The title stands in the bar row only where that row would be empty: not on iPad, where the tab bar is in it, and
    /// not at accessibility type sizes, where the title needs a row that grows.
    func testTheTitleStandsInTheBarRowOnlyWhereThatRowIsEmpty() {
        XCTAssertTrue(HomeMetrics.titleInBarRow(regularWidth: false, accessibilitySize: false))
        XCTAssertFalse(HomeMetrics.titleInBarRow(regularWidth: false, accessibilitySize: true))
        XCTAssertFalse(HomeMetrics.titleInBarRow(regularWidth: true, accessibilitySize: false))
        XCTAssertFalse(HomeMetrics.titleInBarRow(regularWidth: true, accessibilitySize: true))
    }

    /// The freezing mechanism: for ANY allowance `a`, the viewport `712 - a` yields the hero of the 712 pt reference
    /// viewport (0.235 × 712), because the factors apply to `h + a`. It says nothing about the value of the allowance
    /// (substituted on both sides); the real compact allowance is verified in CI by `test24_HomeLayoutProbe`.
    func testAllowanceIsAReferenceFactor() {
        for allowance: CGFloat in [38, 54, 80, 96, 106, 120] {
            let m = HomeMetrics(size: CGSize(width: 402, height: 712 - allowance), accessibilitySize: false,
                                compactHero: false, titleBarAllowance: allowance)
            XCTAssertEqual(m.heroHeight, 712 * 0.235, accuracy: 0.01, "allowance " + String(describing: allowance))
        }
    }

    /// The other side: for the SAME post-title viewport the allowance does change the sizes, so a wrong value is not
    /// harmless (here 616 pt: 106 → hero 169.7, 80 → 163.6).
    func testTheAllowanceChangesTheSizesForTheSameViewport() {
        let size = CGSize(width: 402, height: 616)
        let a106 = HomeMetrics(size: size, accessibilitySize: false, compactHero: false, titleBarAllowance: 106)
        let a80 = HomeMetrics(size: size, accessibilitySize: false, compactHero: false, titleBarAllowance: 80)
        XCTAssertEqual(a106.heroHeight, 722 * 0.235, accuracy: 0.01)
        XCTAssertEqual(a80.heroHeight, 696 * 0.235, accuracy: 0.01)
        XCTAssertNotEqual(a106.heroHeight, a80.heroHeight)
    }

    /// The configured constants (54 compact: the bar row; 106 compact at accessibility type sizes: the bar row and the
    /// title's own, measured in Y3c; 96 regular: KT design choice in Y3d), and the default without an explicit
    /// allowance: the width class of the size (`W >= 700` regular). `HomeView` passes the one of its horizontal size
    /// class.
    func testDefaultAllowanceFollowsTheWidthClass() {
        XCTAssertEqual(HomeMetrics.titleBarAllowance(regularWidth: false, accessibilitySize: false), 54)
        XCTAssertEqual(HomeMetrics.titleBarAllowance(regularWidth: false, accessibilitySize: true), 106)
        XCTAssertEqual(HomeMetrics.titleBarAllowance(regularWidth: true, accessibilitySize: false), 96)
        XCTAssertEqual(HomeMetrics.titleBarAllowance(regularWidth: true, accessibilitySize: true), 96)
        let phone = CGSize(width: 402, height: 675)
        for largeText in [false, true] {
            let phoneDefault = HomeMetrics(size: phone, accessibilitySize: largeText, compactHero: false)
            let phoneExplicit = HomeMetrics(size: phone, accessibilitySize: largeText, compactHero: false,
                                            titleBarAllowance: largeText ? 106 : 54)
            XCTAssertEqual(phoneDefault.heroHeight, phoneExplicit.heroHeight)
            XCTAssertEqual(phoneDefault.tileHeight, phoneExplicit.tileHeight)
        }
        let pad = CGSize(width: 1032, height: 1218)
        let padDefault = HomeMetrics(size: pad, accessibilitySize: false, compactHero: false)
        let padExplicit = HomeMetrics(size: pad, accessibilitySize: false, compactHero: false, titleBarAllowance: 96)
        XCTAssertEqual(padDefault.heroHeight, padExplicit.heroHeight)
        XCTAssertEqual(padDefault.tileHeight, padExplicit.tileHeight)
    }

    /// The tall layout (gaps, insets) comes from the real viewport and fits it for any allowance in a plausible range,
    /// including the viewports of the CI devices (iPhone 17e 390 × 660, iPhone 17 402 × 675, iPhone 17 Pro Max
    /// 440 × 757, iPad Pro 13 portrait 1032 × 1218 / 1219).
    func testTallPageFitsTheViewportForPlausibleAllowances() {
        let sizes: [CGSize] = [CGSize(width: 402, height: 616), CGSize(width: 390, height: 618),
                               CGSize(width: 440, height: 715), CGSize(width: 834, height: 1004),
                               CGSize(width: 1032, height: 1184), CGSize(width: 390, height: 660),
                               CGSize(width: 402, height: 675), CGSize(width: 440, height: 757),
                               CGSize(width: 1032, height: 1218), CGSize(width: 1032, height: 1219)]
        for allowance: CGFloat in [30, 38, 54, 80, 96, 106, 120] {
            for size in sizes {
                for compact in [false, true] {
                    let m = HomeMetrics(size: size, accessibilitySize: false, compactHero: compact,
                                        titleBarAllowance: allowance)
                    XCTAssertFalse(m.wide, "tall variant at " + String(describing: size))
                    let used: CGFloat = m.topInset + m.heroHeight + m.switchHeight + 3 * m.tileHeight + 2 * m.rowGap
                        + 2 * m.sectionGap + m.bottomInset
                    XCTAssertLessThanOrEqual(used, size.height + 0.001,
                                             "page fits " + String(describing: size) + " allowance "
                                                 + String(describing: allowance))
                    XCTAssertGreaterThanOrEqual(m.sectionGap, 12)
                }
            }
        }
    }

    /// The CI viewports keep their variant with the configured allowances (54 compact, 96 regular): iPad Pro 13
    /// landscape (1376 × 874 / 878) stays two panes, iPad portrait (1032 × 1218 / 1219) and the iPhones stay one column.
    func testCIViewportsKeepTheirVariant() {
        for size in [CGSize(width: 1376, height: 878), CGSize(width: 1376, height: 874)] {
            let wide = HomeMetrics(size: size, accessibilitySize: false, compactHero: false)
            XCTAssertTrue(wide.wide, String(describing: size))
        }
        for size in [CGSize(width: 1032, height: 1218), CGSize(width: 1032, height: 1219),
                     CGSize(width: 402, height: 675), CGSize(width: 390, height: 660),
                     CGSize(width: 440, height: 757)] {
            let m = HomeMetrics(size: size, accessibilitySize: false, compactHero: false)
            XCTAssertFalse(m.wide, String(describing: size))
        }
    }

    /// The wide panes come from the real viewport: equal height, fitting. The hero = pane height is a design choice
    /// (not a measured size), so this checks the relation only.
    func testWidePanesHaveEqualHeightAndFit() {
        let m = HomeMetrics(size: CGSize(width: 1376, height: 844), accessibilitySize: false, compactHero: false)
        XCTAssertTrue(m.wide)
        XCTAssertEqual(m.heroHeight, m.paneHeight, "the left pane is the hero alone")
        let right: CGFloat = m.switchHeight + m.sectionGap + 3 * m.tileHeight + 2 * m.rowGap
        XCTAssertEqual(right, m.paneHeight, accuracy: 0.001, "the right pane is as high as the left one")
        XCTAssertLessThanOrEqual(m.topInset + m.paneHeight + m.bottomInset, 844 + 0.001)
    }

    /// Blocker 3b: the wide hero fills its pane; its content fits the card. The mini board is bounded by the pane width
    /// (`left − 48`) and by the card height (`hero − 168`: padding, spacing, text block, 48 kept free), never below 60,
    /// and the panes fit the viewport. iPad Pro 13 landscape (CI), a short landscape window, 12.9" and 11" landscape
    /// (screen height − 134 pt of bars − 20).
    func testWideHeroContentFitsItsCard() {
        let sizes: [CGSize] = [CGSize(width: 1376, height: 878), CGSize(width: 1133, height: 590),
                               CGSize(width: 1366, height: 1024 - 134 - 20), CGSize(width: 1194, height: 834 - 134 - 20)]
        for size in sizes {
            let m = HomeMetrics(size: size, accessibilitySize: false, compactHero: false)
            let shown: String = String(describing: size)
            XCTAssertTrue(m.wide, shown)
            XCTAssertEqual(m.heroHeight, m.paneHeight, shown)
            XCTAssertLessThanOrEqual(m.miniBoardSide, m.leftPaneWidth - 48 + 0.001, shown)
            XCTAssertLessThanOrEqual(m.miniBoardSide + 120 + 48, m.heroHeight + 0.001, shown)
            XCTAssertGreaterThanOrEqual(m.miniBoardSide, 60, shown)
            XCTAssertLessThanOrEqual(m.topInset + m.paneHeight + m.bottomInset, size.height + 0.001, shown)
        }
        // The numbers of the comment in `HomeMetrics`: width-bound on a 13" iPad, height-bound in a short window.
        let big = HomeMetrics(size: CGSize(width: 1376, height: 878), accessibilitySize: false, compactHero: false)
        XCTAssertEqual(big.heroHeight, 760, accuracy: 0.001)
        XCTAssertEqual(big.miniBoardSide, big.leftPaneWidth - 48, accuracy: 0.001)
        let short = HomeMetrics(size: CGSize(width: 1133, height: 590), accessibilitySize: false, compactHero: false)
        XCTAssertEqual(short.heroHeight, 542, accuracy: 0.001)
        XCTAssertEqual(short.miniBoardSide, 542 - 168, accuracy: 0.001)
    }

    /// An iPad mini sized landscape viewport stays two panes. With the regular allowance (96) a 1133 × 590 post-title
    /// viewport gives `ref = 590 + 96 = 686` (`686 >= 600` and `1133 > 686 * 1.1 = 754.6`): wide.
    func testSmallLandscapeIPadKeepsTheWideVariant() {
        let m = HomeMetrics(size: CGSize(width: 1133, height: 590), accessibilitySize: false, compactHero: false)
        XCTAssertTrue(m.wide)
    }

    /// The wide decision is taken on the reference viewport, aspect ratio and minimum height alike (review nit): a
    /// 950 × 850 post-title viewport has reference `950 × 946` (regular allowance 96), where `950 <= 946 * 1.1`, so it
    /// was one pane, and stays one.
    func testWideDecisionUsesTheReferenceViewportConsistently() {
        let m = HomeMetrics(size: CGSize(width: 950, height: 850), accessibilitySize: false, compactHero: false)
        XCTAssertFalse(m.wide)
    }

    // MARK: - Vertical balance (KT: 「首页界面格局…现在有点偏下」)

    /// The window of a CI device and the edges of the home's viewport in it: `top` is the bottom edge of the title bar,
    /// `bottom` the top edge of the tab bar (iPhone) or of the home indicator's inset (iPad). iPhone: status bar 47 or
    /// 62 + bar row 54, tab bar 83. iPad: the `HOME-PROBE` records of `test24` (1218@138 and 874@138).
    private struct Screen {
        let name: String
        let size: CGSize
        let top: CGFloat
        let bottom: CGFloat

        var viewport: CGSize {
            return CGSize(width: size.width, height: bottom - top)
        }

        /// How far the middle of the cards lies below the middle of the screen (negative: above it).
        func offset(_ m: HomeMetrics) -> CGFloat {
            return (top + m.topInset + bottom - m.bottomInset) / 2 - size.height / 2
        }

        /// iPhone: the middle of 「数独」. The system centres a title on the upper 44 pt of the bar row, the height of its
        /// buttons; `HomeTitle` stands `titleDrop` lower.
        var titleMiddle: CGFloat {
            return top - HomeMetrics.compactTitleBarAllowance + 44 / 2 + HomeMetrics.titleDrop
        }
    }

    private let phone17e = Screen(name: "17e", size: CGSize(width: 390, height: 844), top: 101, bottom: 761)
    private let phone17 = Screen(name: "17", size: CGSize(width: 402, height: 874), top: 116, bottom: 791)
    private let phoneMax = Screen(name: "Pro Max", size: CGSize(width: 440, height: 956), top: 116, bottom: 873)
    private let padTall = Screen(name: "iPad tall", size: CGSize(width: 1032, height: 1376), top: 138, bottom: 1356)
    private let padWide = Screen(name: "iPad wide", size: CGSize(width: 1376, height: 1032), top: 138, bottom: 1012)

    /// The metrics of a screen, for the start card (`start`) or the continue card.
    private func metrics(_ screen: Screen, start: Bool) -> HomeMetrics {
        return HomeMetrics(size: screen.viewport, accessibilitySize: false, compactHero: start)
    }

    /// The cards rest around the middle of an iPhone's screen (at most 5 pt below it; on the tall Pro Max above it).
    /// They used to lie 35 pt (17e), 42.5 pt (17) and 11 to 17 pt (Pro Max) below it, and 59 pt on an iPad.
    func testTheCardsNoLongerSitLow() {
        for screen in [phone17e, phone17, phoneMax] {
            for start in [true, false] {
                let offset: CGFloat = screen.offset(metrics(screen, start: start))
                XCTAssertLessThanOrEqual(offset, 5, screen.name)
                XCTAssertGreaterThanOrEqual(offset, -20, screen.name)
            }
        }
        for start in [true, false] {
            XCTAssertLessThanOrEqual(padTall.offset(metrics(padTall, start: start)), 25)
            XCTAssertLessThanOrEqual(padWide.offset(metrics(padWide, start: start)), 48.001)
        }
    }

    /// The page as laid out on the CI devices: space above the hero, section gap, space below the grid.
    func testTheSpacingOnTheCIDevices() {
        let expected: [(screen: Screen, start: Bool, top: CGFloat, gap: CGFloat, bottom: CGFloat)] = [
            (screen: phone17e, start: true, top: 14.0, gap: 30.0, bottom: 39.8),
            (screen: phone17e, start: false, top: 13.4, gap: 29.4, bottom: 36.1),
            (screen: phone17, start: true, top: 15.4, gap: 31.4, bottom: 48.2),
            (screen: phone17, start: false, top: 14.6, gap: 30.6, bottom: 43.8),
            (screen: phoneMax, start: true, top: 23.0, gap: 39.0, bottom: 94.2),
            (screen: phoneMax, start: false, top: 21.6, gap: 37.6, bottom: 85.6),
            (screen: padTall, start: true, top: 97.8, gap: 28.0, bottom: 183.7),
            (screen: padTall, start: false, top: 80.7, gap: 28.0, bottom: 149.3),
            (screen: padWide, start: true, top: 46.0, gap: 24.0, bottom: 68.0),
            (screen: padWide, start: false, top: 46.0, gap: 24.0, bottom: 68.0),
        ]
        for row in expected {
            let m = metrics(row.screen, start: row.start)
            let what: String = row.screen.name + (row.start ? " start" : " continue")
            XCTAssertEqual(m.topInset, row.top, accuracy: 0.06, what)
            XCTAssertEqual(m.sectionGap, row.gap, accuracy: 0.06, what)
            XCTAssertEqual(m.bottomInset, row.bottom, accuracy: 0.06, what)
        }
    }

    /// Moving the title resized no hero: the reference viewport is the one it was with the title in a row of its own
    /// (608 + 106 = 660 + 54 on the 17e). The tiles reach their full height on every iPhone of the matrix.
    func testTheCardsKeepTheirSizes() {
        let heroes: [(screen: Screen, start: CGFloat, resume: CGFloat)] = [
            (screen: phone17e, start: 114.2, resume: 167.8),
            (screen: phone17, start: 116.6, resume: 171.3),
            (screen: phoneMax, start: 129.8, resume: 190.6),
        ]
        for row in heroes {
            let start = metrics(row.screen, start: true)
            let resume = metrics(row.screen, start: false)
            XCTAssertEqual(start.heroHeight, row.start, accuracy: 0.06, row.screen.name)
            XCTAssertEqual(resume.heroHeight, row.resume, accuracy: 0.06, row.screen.name)
            XCTAssertEqual(start.tileHeight, 120, accuracy: 0.001, row.screen.name)
            XCTAssertEqual(resume.tileHeight, 104, accuracy: 0.001, row.screen.name)
        }
        let padStart = metrics(padTall, start: true)
        XCTAssertEqual(padStart.heroHeight, 236.5, accuracy: 0.06)
        XCTAssertEqual(padStart.tileHeight, 184, accuracy: 0.001)
        let padResume = metrics(padTall, start: false)
        XCTAssertEqual(padResume.heroHeight, 360, accuracy: 0.001)
        XCTAssertEqual(padResume.tileHeight, 160, accuracy: 0.001)
    }

    /// The floating tab bar gets at least a section gap, so it does not read as one more row of tiles (12 pt apart).
    /// The gap comes before the tiles grow, so it is there on every iPhone height from the SE to the Pro Max.
    func testTheTabBarStandsClearOfTheTiles() {
        for height in stride(from: CGFloat(510), through: 760, by: 5) {
            for start in [true, false] {
                let size = CGSize(width: 390, height: height)
                let m = HomeMetrics(size: size, accessibilitySize: false, compactHero: start)
                let what: String = String(describing: height) + (start ? " start" : " continue")
                XCTAssertGreaterThanOrEqual(m.bottomInset, m.sectionGap - 0.001, what)
                XCTAssertGreaterThanOrEqual(m.bottomInset, 2 * m.rowGap, what)
                XCTAssertGreaterThanOrEqual(m.topInset, 12, what)
            }
        }
    }

    /// Of the height left once the tiles are full, a third goes above the grid and two thirds below it. iPhone: the
    /// third is shared by the three gaps above the grid. iPad: it lifts the page or the two panes.
    func testAThirdOfTheSpareHeightGoesAboveTheGrid() {
        for start in [true, false] {
            for screen in [phone17e, phone17, phoneMax] {
                let m = metrics(screen, start: start)
                let above: CGFloat = m.topInset - 12 + 2 * (m.sectionGap - 28)
                XCTAssertGreaterThan(above, 0, screen.name)
                XCTAssertEqual(m.topInset - 12, m.sectionGap - 28, accuracy: 0.001, screen.name)
                XCTAssertEqual(m.bottomInset - 28, 2 * above, accuracy: 0.001, screen.name)
            }
            let pad = metrics(padTall, start: start)
            XCTAssertGreaterThan(pad.topInset, 12)
            XCTAssertEqual(pad.bottomInset - 12, 2 * (pad.topInset - 12), accuracy: 0.001)
            let panes = metrics(padWide, start: start)
            XCTAssertGreaterThan(panes.topInset, 24)
            XCTAssertEqual(panes.bottomInset - 24, 2 * (panes.topInset - 24), accuracy: 0.001)
        }
        // A short landscape window has no height to spare: 24 pt above and below the panes.
        let short = HomeMetrics(size: CGSize(width: 1133, height: 590), accessibilitySize: false, compactHero: false)
        XCTAssertEqual(short.topInset, 24, accuracy: 0.001)
        XCTAssertEqual(short.bottomInset, 24, accuracy: 0.001)
    }

    /// Accessibility type sizes on the iPhone 17 (title in its own row: 623 pt): one tile per row, the smallest gaps,
    /// and a page taller than the screen that scrolls from right below the title.
    func testAccessibilitySizesScrollFromTheTop() {
        for start in [true, false] {
            let m = HomeMetrics(size: CGSize(width: 402, height: 623), accessibilitySize: true, compactHero: start)
            XCTAssertTrue(m.singleColumn)
            XCTAssertEqual(m.heroHeight, 729 * (start ? 0.16 : 0.235), accuracy: 0.001)
            let blocks: CGFloat = m.heroHeight + m.switchHeight + 6 * m.tileHeight + 5 * m.rowGap + 2 * m.sectionGap
            XCTAssertGreaterThan(m.topInset + blocks + m.bottomInset, 623)
            XCTAssertEqual(m.topInset, 12, accuracy: 0.001)
            XCTAssertEqual(m.sectionGap, 12, accuracy: 0.001)
            XCTAssertEqual(m.bottomInset, 12, accuracy: 0.001)
        }
    }

    // MARK: - The title's height (KT: 「"数独"需要在略微往下一点」)

    /// "A little lower": 10 to 18 pt. The title's middle is 34 pt under the status bar (22 where the system puts it),
    /// as in the layout KT had approved in tab T5. `checkHomeTitle` in the UI tests reads it from the pixels.
    func testTheTitleStandsALittleLower() {
        XCTAssertGreaterThanOrEqual(HomeMetrics.titleDrop, 10)
        XCTAssertLessThanOrEqual(HomeMetrics.titleDrop, 18)
        XCTAssertEqual(phone17e.titleMiddle, 81, accuracy: 0.001)
        XCTAssertEqual(phone17.titleMiddle, 96, accuracy: 0.001)
        XCTAssertEqual(phoneMax.titleMiddle, 96, accuracy: 0.001)
    }

    /// Lowered, the title still ends inside the bar row and clear of the hero, on every iPhone height from the SE to
    /// the Pro Max: by 16 pt at the default text size (34 pt), and by the 12 pt between two tiles at the largest size
    /// that keeps the title in the bar row (`.xxxLarge`, 40 pt).
    func testTheLoweredTitleKeepsClearOfTheHero() {
        // 数独 reaches 15.7 pt below its middle at 34 pt (read off the iPhone 17 screenshots).
        let reach: CGFloat = 15.7 / 34
        let titles: [(points: CGFloat, clear: CGFloat)] = [(points: 34, clear: 16), (points: 40, clear: 12)]
        for title in titles {
            let what: String = String(describing: title.points) + " pt title"
            // The lower edge of its glyphs, measured from the page's top edge (negative: inside the bar row).
            let middle: CGFloat = 44 / 2 + HomeMetrics.titleDrop
            let edge: CGFloat = middle + reach * title.points - HomeMetrics.compactTitleBarAllowance
            XCTAssertLessThanOrEqual(edge, 0, what + " leaves the bar row")
            for height in stride(from: CGFloat(510), through: 760, by: 5) {
                for start in [true, false] {
                    let m = HomeMetrics(size: CGSize(width: 390, height: height), accessibilitySize: false,
                                        compactHero: start)
                    XCTAssertGreaterThanOrEqual(m.topInset - edge, title.clear,
                                                what + " above the hero at " + String(describing: height))
                }
            }
        }
    }
}
