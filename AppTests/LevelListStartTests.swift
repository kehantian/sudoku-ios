import XCTest
import CoreGraphics
import SudokuCore
@testable import Sudoku

/// Polish P4 (A8): where the level list opens (`LevelListStart`): at the top while the next level is on the first
/// screen, else at the next level; at the top when every level is done. Also the `-uitest-progress far` seed.
final class LevelListStartTests: XCTestCase {

    /// The list between the navigation bar and the docked 下一关 (about 78 pt) on the CI devices, in points, with the
    /// tiles per row seen on their screenshots.
    private static let phone17e = CGSize(width: 390, height: 664)
    private static let phone17 = CGSize(width: 402, height: 680)
    private static let proMax = CGSize(width: 440, height: 762)
    private static let padPortrait = CGSize(width: 1032, height: 1212)
    private static let padLandscape = CGSize(width: 1376, height: 868)
    private static let viewports: [CGSize] = [phone17e, phone17, proMax, padPortrait, padLandscape]

    func testTilesPerRow() {
        XCTAssertEqual(LevelListStart.columns(viewportWidth: LevelListStartTests.phone17e.width), 4)
        XCTAssertEqual(LevelListStart.columns(viewportWidth: LevelListStartTests.phone17.width), 5)
        XCTAssertEqual(LevelListStart.columns(viewportWidth: LevelListStartTests.proMax.width), 5)
        // The grid is at most 900 pt wide, whatever the iPad's width.
        XCTAssertEqual(LevelListStart.columns(viewportWidth: LevelListStartTests.padPortrait.width), 11)
        XCTAssertEqual(LevelListStart.columns(viewportWidth: LevelListStartTests.padLandscape.width), 11)
        // Never zero, even before the first layout.
        XCTAssertEqual(LevelListStart.columns(viewportWidth: 0), 1)
    }

    /// Near: levels 1 and 8 (the seeded shots) leave the list at the top, so `level_1` stays on the first screen.
    func testNearLevelsOpenAtTheTop() {
        for viewport in LevelListStartTests.viewports {
            for next in [1, 8] {
                XCTAssertNil(LevelListStart.target(next: next, viewport: viewport), "level \(next) in \(viewport)")
            }
        }
    }

    /// Far: the list opens at the next level.
    func testFarLevelsOpenAtTheNextLevel() {
        for viewport in LevelListStartTests.viewports {
            for next in [187, 300] {
                XCTAssertEqual(LevelListStart.target(next: next, viewport: viewport), next, "\(viewport)")
            }
        }
        for viewport in [LevelListStartTests.phone17e, LevelListStartTests.phone17, LevelListStartTests.proMax,
                         LevelListStartTests.padLandscape] {
            XCTAssertEqual(LevelListStart.target(next: 141, viewport: viewport), 141, "\(viewport)")
        }
        // A 13-inch iPad in portrait shows 141 on its first screen (row 13 of 11 tiles): nothing to scroll.
        XCTAssertNil(LevelListStart.target(next: 141, viewport: LevelListStartTests.padPortrait))
    }

    /// All 300 levels done: no next level, the list opens at the top.
    func testNoNextLevelOpensAtTheTop() {
        var progress = LevelProgress()
        for level in 1...LevelCatalog.levelCount {
            progress.markCompleted(mode: GameMode.classic, preset: Preset.easy, level: level, seconds: 100, hints: 0)
        }
        let next: Int? = progress.nextLevel(mode: GameMode.classic, preset: Preset.easy)
        XCTAssertNil(next)
        for viewport in LevelListStartTests.viewports {
            XCTAssertNil(LevelListStart.target(next: next, viewport: viewport))
        }
    }

    /// The first level that scrolls is the first whose tile is not whole above the fade: on the 17e rows 1-7 (levels
    /// 1-28) end at 608 pt of 648, row 8 at 682.
    func testTheFirstScreenEndsAboveTheFade() {
        let viewport: CGSize = LevelListStartTests.phone17e
        XCTAssertNil(LevelListStart.target(next: 28, viewport: viewport))
        XCTAssertEqual(LevelListStart.target(next: 29, viewport: viewport), 29)
        // Row 7 ends at 608: it needs 16 pt of fade below it.
        XCTAssertNil(LevelListStart.target(next: 28, viewport: CGSize(width: 390, height: 624)))
        XCTAssertEqual(LevelListStart.target(next: 28, viewport: CGSize(width: 390, height: 623)), 28)
    }

    /// Larger text makes taller tiles, so fewer rows are on the first screen.
    func testTallerTilesScrollEarlier() {
        let viewport: CGSize = LevelListStartTests.phone17e
        XCTAssertNil(LevelListStart.target(next: 20, viewport: viewport))
        XCTAssertEqual(LevelListStart.target(next: 20, viewport: viewport, tileHeight: 110), 20)
        XCTAssertNil(LevelListStart.target(next: 8, viewport: viewport, tileHeight: 110))
    }

    /// Polish P10 (A14): at the accessibility text sizes the header stacks its three figures and is taller, so fewer
    /// rows are on the first screen; at every other size it keeps its 72 pt.
    @MainActor
    func testStackedHeaderScrollsEarlier() {
        XCTAssertEqual(LevelsHeader.height(stacked: false, line: 22), LevelListStart.headerHeight)
        XCTAssertEqual(LevelsHeader.height(stacked: false, line: 52), LevelListStart.headerHeight)
        let header: CGFloat = LevelsHeader.height(stacked: true, line: 52)
        XCTAssertGreaterThan(header, 3 * 52)
        let viewport: CGSize = LevelListStartTests.phone17e
        XCTAssertNil(LevelListStart.target(next: 24, viewport: viewport))
        XCTAssertEqual(LevelListStart.target(next: 24, viewport: viewport, headerHeight: header), 24)
        XCTAssertNil(LevelListStart.target(next: 8, viewport: viewport, headerHeight: header))
    }

    // MARK: - UI-test seed

    /// `-uitest-progress far`: 141 is the next classic 简单 level; `1` keeps its own seed (next level 8).
    @MainActor
    func testFarProgressSeed() {
        let far = UITestConfig(arguments: ["-uitest", "1", "-uitest-progress", "far"])
        XCTAssertTrue(far.seedFarProgress)
        XCTAssertFalse(far.seedProgress)
        let app = AppModel(config: far)
        XCTAssertEqual(app.progress.nextLevel(mode: GameMode.classic, preset: Preset.easy), 141)
        XCTAssertEqual(app.progress.completedCount(mode: GameMode.classic, preset: Preset.easy), 140)
        XCTAssertEqual(app.progress.nextLevel(mode: GameMode.killer, preset: Preset.easy), 1)

        let near = UITestConfig(arguments: ["-uitest", "1", "-uitest-progress", "1"])
        XCTAssertTrue(near.seedProgress)
        XCTAssertFalse(near.seedFarProgress)
        let nearApp = AppModel(config: near)
        XCTAssertEqual(nearApp.progress.nextLevel(mode: GameMode.classic, preset: Preset.easy), 8)
    }
}
