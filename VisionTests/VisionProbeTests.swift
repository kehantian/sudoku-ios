import XCTest
import SudokuCore
@testable import SudokuVision

/// Phase 0 probe (PLAN-visionos §10.2): the shared code runs on visionOS. Hosted in SudokuVision.app, so
/// `Bundle.main` is the app with the shared String Catalog compiled in. Every model here is hermetic (`isUITest`:
/// a fresh temporary `FileStore`), and no game is generated through the app (routes are only set, never shown).
final class VisionProbeTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - SudokuCore

    /// The engine generates classic 简单 level 1 on visionOS, valid and the same on every call (levels are
    /// deterministic, §7.1).
    func testCoreGeneratesClassicLevelOne() throws {
        let request: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                           difficulty: Difficulty.preset(Preset.easy),
                                                           source: SeedSource.level(1))
        let first: GeneratedPuzzle = try XCTUnwrap(PuzzleGenerator.generate(request))
        XCTAssertEqual(first.request, request)
        XCTAssertEqual(first.puzzle.mode, GameMode.classic)
        XCTAssertEqual(first.puzzle.givens.count, 81)
        XCTAssertEqual(first.puzzle.solution.count, 81)
        XCTAssertTrue(first.puzzle.validate())
        XCTAssertTrue(Puzzle.isValidSolution(first.puzzle.solution))
        let second: GeneratedPuzzle = try XCTUnwrap(PuzzleGenerator.generate(request))
        XCTAssertEqual(second.puzzle, first.puzzle)
        XCTAssertEqual(second.baseSeed, first.baseSeed)
    }

    // MARK: - Shared resources

    /// The shared catalog is compiled into the visionOS app in the three languages, and `S` reads it.
    func testSharedCatalogInEveryLanguage() {
        let supported: [String] = L10n.supported
        XCTAssertEqual(supported.first, "zh-Hans")
        XCTAssertTrue(supported.contains("zh-Hant"), supported.joined(separator: ","))
        XCTAssertTrue(supported.contains("en"), supported.joined(separator: ","))
        let expected: [String: [String]] = [
            "zh-Hans": ["数独", "游戏", "笔记"],
            "zh-Hant": ["數獨", "遊戲", "筆記"],
            "en": ["Sudoku", "Play", "Notes"],
        ]
        for (language, texts) in expected {
            L10n.use(language: language)
            XCTAssertEqual(L10n.language, language)
            XCTAssertEqual([S.appTitle, S.tabPlay, S.notes], texts, language)
        }
    }

    /// The bundle ID of KT decision D1 and the shared privacy manifest at the root of the app.
    func testBundleIdentityAndPrivacyManifest() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.kehantian.sudoku")
        XCTAssertNotNil(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let value: Any? = Bundle.main.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption")
        XCTAssertEqual(value as? Bool, false)
    }

    // MARK: - Shared models

    /// The shared model on an empty store: `playMode(.classic)` sets the route of classic 简单 level 1. (The Vision
    /// hub decides through `VisionPlayPolicy`, which starts the same level here; see `VisionPlayPolicyTests`.)
    @MainActor
    func testPlayModeClassicStartsLevelOne() {
        L10n.use(language: "zh-Hans")
        let app: AppModel = VisionProbeTests.makeModel()
        XCTAssertTrue(app.path.isEmpty)
        XCTAssertNil(app.recent)
        let next: GenerationRequest = app.heroStartRequest()
        XCTAssertEqual(next, AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: 1))
        XCTAssertEqual(S.heroLine(next), "经典 · 简单 · 1")
        app.playMode(GameMode.classic)
        XCTAssertEqual(app.selectedMode, GameMode.classic)
        XCTAssertEqual(app.selectedTab, AppTab.play)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(next))])
    }

    /// The shared `GameModel` on a fixture: entry, same-digit toggle, undo and note mode, the calls the digit ring
    /// will make (§5.3, §5.4).
    @MainActor
    func testGameModelEntryUndoAndNotes() {
        L10n.use(language: "zh-Hans")
        let app: AppModel = VisionProbeTests.makeModel()
        let game: GameModel = UITestFixtures.classicProgress(app: app)
        XCTAssertFalse(game.isKiller)
        XCTAssertFalse(game.isCompleted)
        XCTAssertFalse(game.noteMode)
        XCTAssertEqual(game.displays(highlightErrors: true).count, 81)

        // r2c2, the one empty cell of rows 1-4 in the fixture.
        let cell: Int = 10
        XCTAssertEqual(game.state.cells[cell].value, 0)
        XCTAssertTrue(game.state.isEditable(cell))
        game.select(cell)
        XCTAssertEqual(game.selected, cell)

        game.input(digit: 7)
        XCTAssertEqual(game.state.cells[cell].value, 7)
        XCTAssertTrue(game.displays(highlightErrors: true)[cell].isSelected)
        game.input(digit: 7)
        XCTAssertEqual(game.state.cells[cell].value, 0, "the same digit clears the cell")
        game.undo()
        XCTAssertEqual(game.state.cells[cell].value, 7)
        game.undo()
        XCTAssertEqual(game.state.cells[cell].value, 0)

        game.toggleNotes()
        XCTAssertTrue(game.noteMode)
        game.select(cell)
        game.input(digit: 3)
        XCTAssertEqual(game.state.cells[cell].value, 0)
        XCTAssertNotEqual(game.state.cells[cell].notes, 0)
        game.input(digit: 3)
        XCTAssertEqual(game.state.cells[cell].notes, 0)
    }

    /// `AppModel.perform` and `QuickAction` (the §7.2 probe item) work on visionOS.
    @MainActor
    func testQuickActionTypesAndPerform() {
        for action in QuickAction.allCases {
            XCTAssertEqual(QuickAction.from(type: action.rawValue), action)
        }
        XCTAssertNil(QuickAction.from(type: "com.kehantian.sudoku.unknown"))
        let app: AppModel = VisionProbeTests.makeModel()
        app.perform(QuickAction.learn)
        XCTAssertEqual(app.selectedTab, AppTab.learn)
        XCTAssertTrue(app.learnPath.isEmpty)
    }

    /// The Phase 0 app's own model never uses the standard store.
    func testProbeConfigIsHermetic() {
        XCTAssertTrue(VisionProbe.hermeticConfig().isUITest)
    }

    // MARK: - Helpers

    @MainActor
    private static func makeModel() -> AppModel {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }
}
