import XCTest
import CoreGraphics
@testable import Sudoku

/// The home's latched bar-visible frame (APP-21 F2a, `HomeLayoutLatch`) and the `HomeMetrics` retune for the
/// system large title (APP-21 F1a). Pure value logic: no view is built. The frames are iPhone 17 class numbers from
/// the nav probe records (712 pt with the bottom tab bar, 763 pt without, CI 47116911620); the iPad top bar height is
/// an assumed 50 pt.
final class HomeLayoutLatchTests: XCTestCase {
    private let atRest = HomeFrame(width: 402, height: 712, minY: 160)

    // MARK: - Latch

    func testAtRestUsesTheLiveFrame() {
        let live = HomeFrame(width: 402, height: 712, minY: 160)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: true)
        XCTAssertEqual(viewport, HomeViewport(size: CGSize(width: 402, height: 712), top: 0, bottom: 0))
    }

    func testNoLatchUsesTheLiveFrame() {
        let live = HomeFrame(width: 402, height: 763, minY: 160)
        let viewport = HomeLayoutLatch.viewport(latched: nil, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport, HomeViewport(size: CGSize(width: 402, height: 763), top: 0, bottom: 0))
    }

    /// iPhone: the bottom bar is gone, the frame is 51 pt taller and starts at the same y. The page keeps 712 pt and
    /// the 51 pt below it stay clear.
    func testPhonePushedKeepsTheBarVisibleSizeAndClearsTheBottom() {
        let live = HomeFrame(width: 402, height: 763, minY: 160)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, CGSize(width: 402, height: 712))
        XCTAssertEqual(viewport.top, 0, accuracy: 0.001)
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// iPad: the top bar is gone, the frame starts 50 pt higher and is 50 pt taller. The page is pushed down by the
    /// 50 pt, so its content sits at the same window y as at rest.
    func testPadPushedPadsTheTopByTheMissingBar() {
        let rest = HomeFrame(width: 834, height: 1050, minY: 150)
        let live = HomeFrame(width: 834, height: 1100, minY: 100)
        let viewport = HomeLayoutLatch.viewport(latched: rest, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, CGSize(width: 834, height: 1050))
        XCTAssertEqual(viewport.top, 50, accuracy: 0.001)
        XCTAssertEqual(viewport.bottom, 0, accuracy: 0.001)
        XCTAssertEqual(live.minY + viewport.top, rest.minY, accuracy: 0.001)
        XCTAssertEqual(viewport.top + viewport.size.height + viewport.bottom, live.height, accuracy: 0.001)
    }

    func testWidthChangeFallsBackToTheLiveFrame() {
        let live = HomeFrame(width: 874, height: 402, minY: 100)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport, HomeViewport(size: CGSize(width: 874, height: 402), top: 0, bottom: 0))
    }

    func testSubPointWidthNoiseKeepsTheLatch() {
        let live = HomeFrame(width: 402.2, height: 763, minY: 160)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, atRest.size)
        XCTAssertEqual(viewport.bottom, 51, accuracy: 0.001)
    }

    /// A live frame shorter than the latched one (Stage Manager resize while pushed) cannot hold it.
    func testShorterLiveFrameFallsBack() {
        let live = HomeFrame(width: 402, height: 600, minY: 160)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport, HomeViewport(size: CGSize(width: 402, height: 600), top: 0, bottom: 0))
    }

    /// A much taller live frame is not a tab bar: the latch is dropped instead of leaving a huge clear strip.
    func testMuchTallerLiveFrameFallsBack() {
        let live = HomeFrame(width: 402, height: 712 + HomeLayoutLatch.maxBarSlack + 1, minY: 160)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport.size, live.size)
        XCTAssertEqual(viewport.bottom, 0, accuracy: 0.001)
    }

    func testLiveFrameStartingBelowTheLatchedOneFallsBack() {
        let live = HomeFrame(width: 402, height: 700, minY: 200)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: false)
        XCTAssertEqual(viewport, HomeViewport(size: live.size, top: 0, bottom: 0))
    }

    func testOnlyAnEmptyPathLatches() {
        XCTAssertTrue(HomeLayoutLatch.shouldLatch(pathIsEmpty: true))
        XCTAssertFalse(HomeLayoutLatch.shouldLatch(pathIsEmpty: false))
    }

    /// The point of the latch: metrics from the latched size are the ones at rest, whatever the live frame.
    func testMetricsWhilePushedEqualTheMetricsAtRest() {
        let live = HomeFrame(width: 402, height: 763, minY: 160)
        let rest = HomeMetrics(size: atRest.size, accessibilitySize: false, compactHero: false)
        let viewport = HomeLayoutLatch.viewport(latched: atRest, live: live, pathIsEmpty: false)
        let pushed = HomeMetrics(size: viewport.size, accessibilitySize: false, compactHero: false)
        XCTAssertEqual(pushed.heroHeight, rest.heroHeight)
        XCTAssertEqual(pushed.tileHeight, rest.tileHeight)
        XCTAssertEqual(pushed.sectionGap, rest.sectionGap)
        XCTAssertEqual(pushed.topInset, rest.topInset)
        let unlatched = HomeMetrics(size: live.size, accessibilitySize: false, compactHero: false)
        XCTAssertNotEqual(unlatched.heroHeight, rest.heroHeight, "the bar-less frame alone would resize the hero")
    }

    // MARK: - HomeMetrics after the large title (F1a)

    /// The size factors apply to `h + titleBarAllowance`: the hero of the viewport that is now 96 pt shorter is the
    /// 0.235 × 712 pt it was on the 712 pt viewport (iPhone 17 with the tab bar and no navigation bar).
    func testHeroKeepsItsSizeWithTheTitleBarTakenOut() {
        let after = HomeMetrics(size: CGSize(width: 402, height: 712 - HomeMetrics.titleBarAllowance),
                                accessibilitySize: false, compactHero: false)
        XCTAssertEqual(after.heroHeight, 712 * 0.235, accuracy: 0.01)
    }

    func testTallPageFitsTheViewportOnCommonSizes() {
        let sizes: [CGSize] = [CGSize(width: 402, height: 616), CGSize(width: 390, height: 618),
                               CGSize(width: 440, height: 715), CGSize(width: 834, height: 1004),
                               CGSize(width: 1032, height: 1184)]
        for size in sizes {
            for compact in [false, true] {
                let m = HomeMetrics(size: size, accessibilitySize: false, compactHero: compact)
                XCTAssertFalse(m.wide, "tall variant at " + String(describing: size))
                let used: CGFloat = m.topInset + m.heroHeight + m.switchHeight + 3 * m.tileHeight + 2 * m.rowGap
                    + 2 * m.sectionGap + m.bottomInset
                XCTAssertLessThanOrEqual(used, size.height + 0.001, "page fits " + String(describing: size))
                XCTAssertGreaterThanOrEqual(m.sectionGap, 12)
            }
        }
    }

    func testWidePanesHaveEqualHeightAndFit() {
        let m = HomeMetrics(size: CGSize(width: 1376, height: 844), accessibilitySize: false, compactHero: false)
        XCTAssertTrue(m.wide)
        XCTAssertEqual(m.heroHeight, m.paneHeight, "the left pane is the hero alone")
        let right: CGFloat = m.switchHeight + m.sectionGap + 3 * m.tileHeight + 2 * m.rowGap
        XCTAssertEqual(right, m.paneHeight, accuracy: 0.001, "the right pane is as high as the left one")
        XCTAssertLessThanOrEqual(m.topInset + m.paneHeight + m.bottomInset, 844 + 0.001)
    }

    /// An iPad mini sized landscape viewport stays two panes although the title bar shrank it below 600 pt.
    func testSmallLandscapeIPadKeepsTheWideVariant() {
        let m = HomeMetrics(size: CGSize(width: 1133, height: 554), accessibilitySize: false, compactHero: false)
        XCTAssertTrue(m.wide)
    }
}
