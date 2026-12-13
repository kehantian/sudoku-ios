import XCTest
import UIKit
import SudokuCore
@testable import Sudoku

/// Home-screen quick actions (APP-14, PLAN-shortcuts §5): the published items in the three languages, the type
/// round trip, and `AppModel.perform` over save / open-game states on a hermetic model (`isUITest`: a fresh temporary
/// `FileStore`, nothing of the host app's own storage is touched). Routes are only set, never shown, so no game is
/// generated or loaded here.
final class QuickActionTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - Items

    @MainActor
    func testItemsWithoutSave() {
        L10n.use(language: "zh-Hans")
        let items: [UIApplicationShortcutItem] = QuickActionCatalog.items(recent: nil)
        XCTAssertEqual(items.map { (item: UIApplicationShortcutItem) -> String in item.type },
                       [QuickAction.classic.rawValue, QuickAction.killer.rawValue, QuickAction.learn.rawValue])
        XCTAssertEqual(items.map { (item: UIApplicationShortcutItem) -> String in item.localizedTitle },
                       ["经典数独", "杀手数独", "教学"])
        for item in items {
            XCTAssertNil(item.localizedSubtitle, item.type)
            XCTAssertNotNil(item.icon, item.type)
        }
    }

    @MainActor
    func testItemsWithSave() {
        L10n.use(language: "zh-Hans")
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.classic, level: 12), refreshRecent: true)
        guard let recent = app.recent else {
            XCTFail("no recent save after storeSave")
            return
        }
        let items: [UIApplicationShortcutItem] = QuickActionCatalog.items(recent: recent)
        XCTAssertEqual(items.map { (item: UIApplicationShortcutItem) -> String in item.type },
                       [QuickAction.resume.rawValue, QuickAction.classic.rawValue, QuickAction.killer.rawValue,
                        QuickAction.learn.rawValue])
        XCTAssertEqual(items[0].localizedTitle, "继续游戏")
        XCTAssertEqual(items[0].localizedSubtitle, S.heroLine(recent.request))
        XCTAssertEqual(items[0].localizedSubtitle, "经典 · 简单 · 12")
        XCTAssertNotNil(items[0].icon)
    }

    @MainActor
    func testItemTitlesInEveryLanguage() {
        let expected: [String: [String]] = [
            "zh-Hans": ["继续游戏", "经典数独", "杀手数独", "教学"],
            "zh-Hant": ["繼續遊戲", "經典數獨", "殺手數獨", "教學"],
            "en": ["Continue Game", "Classic Sudoku", "Killer Sudoku", "Learn"],
        ]
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.killer, level: 3), refreshRecent: true)
        for (language, titles) in expected {
            L10n.use(language: language)
            let items: [UIApplicationShortcutItem] = QuickActionCatalog.items(recent: app.recent)
            XCTAssertEqual(items.map { (item: UIApplicationShortcutItem) -> String in item.localizedTitle }, titles,
                           language)
            XCTAssertEqual(items.first?.localizedSubtitle, S.heroLine(GenerationRequest(
                mode: GameMode.killer, difficulty: Difficulty.preset(Preset.easy), source: SeedSource.level(3))),
                           language)
        }
    }

    @MainActor
    func testDialogStringsInEveryLanguage() {
        let expected: [String: [String]] = [
            "zh-Hans": ["重新开始这一局？", "已填的数字、笔记和用时都会清空，无法撤销。", "跳过这一题？",
                        "连胜会中断，这一题记为跳过。", "取消"],
            "zh-Hant": ["重新開始這一局？", "已填的數字、筆記和用時都會清除，無法復原。", "略過這一題？",
                        "連勝會中斷，這一題記為略過。", "取消"],
            "en": ["Restart this game?", "Filled digits, notes and time will be cleared. This can't be undone.",
                   "Skip this puzzle?", "Your streak will end and this puzzle counts as skipped.", "Cancel"],
        ]
        for (language, texts) in expected {
            L10n.use(language: language)
            let shown: [String] = [S.restartConfirmTitle, S.restartConfirmMessage, S.skipConfirmTitle,
                                   S.skipConfirmMessage, S.cancel]
            XCTAssertEqual(shown, texts, language)
        }
    }

    @MainActor
    func testActionTypeRoundTrip() {
        for action in QuickAction.allCases {
            let item = UIApplicationShortcutItem(type: action.rawValue, localizedTitle: "x")
            XCTAssertEqual(QuickActionCatalog.action(for: item), action)
            XCTAssertEqual(QuickAction.from(type: action.rawValue), action)
        }
        let unknown = UIApplicationShortcutItem(type: "com.kehantian.sudoku.unknown", localizedTitle: "x")
        XCTAssertNil(QuickActionCatalog.action(for: unknown))
        XCTAssertNil(QuickAction.from(type: ""))
    }

    /// The signature changes with the save (or its absence), not with ordinary moves.
    @MainActor
    func testSignatureFollowsRecent() {
        let app: AppModel = QuickActionTests.makeModel()
        let empty: String = QuickActionCatalog.signature(app.recent)
        let save: SaveGame = QuickActionTests.levelSave(mode: GameMode.classic, level: 12)
        app.storeSave(save, refreshRecent: true)
        let saved: String = QuickActionCatalog.signature(app.recent)
        XCTAssertNotEqual(empty, saved)
        var moved: SaveGame = save
        moved.elapsedSeconds += 30
        app.storeSave(moved, refreshRecent: false)
        XCTAssertEqual(QuickActionCatalog.signature(app.recent), saved)
        app.clearSave(for: save.request)
        XCTAssertEqual(QuickActionCatalog.signature(app.recent), empty)
    }

    // MARK: - Routing

    @MainActor
    func testResumeWithoutSaveShowsHome() {
        let app: AppModel = QuickActionTests.makeModel()
        app.selectedTab = AppTab.more
        app.path = [Route.levels(GameMode.classic, Preset.easy)]
        app.perform(QuickAction.resume)
        XCTAssertEqual(app.selectedTab, AppTab.play)
        XCTAssertEqual(app.path, [])
        XCTAssertEqual(app.quickActionToken, 1)
    }

    /// Minefield M6 removed the M5a guards: a minefield save is the home's Continue (its own `mine` slot, with the
    /// clues for the mini board), a restored minefield `lastMode` selects minefield, Resume opens the save, the level
    /// grid ring finds it, and its history rows are listed. The sudoku main slot is untouched.
    @MainActor
    func testMinefieldDataIsOnHomeAndHistory() {
        let store = FileStore.temporary()
        let app = QuickActionTests.makeModel(files: store)
        app.settings.setLastMode(.minefield)
        let board: MinefieldBoard = MineSamplePuzzles.fixture
        let request = GenerationRequest(mode: .minefield, difficulty: .preset(.medium), source: .level(1))
        let save = SaveGame(request: request, baseSeed: 1, state: GameState(puzzle: board.puzzle), elapsedSeconds: 1)
        app.storeSave(save, refreshRecent: true)
        XCTAssertEqual(app.recent?.slot, SaveSlot.mine)
        XCTAssertEqual(app.recent?.request, request)
        XCTAssertEqual(app.recent?.clues, board.clues)
        XCTAssertEqual(app.recent?.progress ?? -1, 0, accuracy: 1e-12)
        XCTAssertEqual(app.mineRequest, request)
        XCTAssertNil(app.mainRequest)
        XCTAssertTrue(app.isSavedLevel(mode: .minefield, preset: .medium, level: 1))
        XCTAssertFalse(app.isSavedLevel(mode: .classic, preset: .medium, level: 1))

        let reopened = QuickActionTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertEqual(reopened.settings.lastMode, .minefield)
        XCTAssertEqual(reopened.selectedMode, .minefield)
        XCTAssertEqual(reopened.heroStartRequest().mode, .minefield)
        XCTAssertEqual(reopened.recent?.slot, SaveSlot.mine)
        XCTAssertEqual(reopened.mineRequest, request)
        XCTAssertNil(reopened.mainRequest)
        reopened.perform(.resume)
        XCTAssertEqual(reopened.selectedTab, AppTab.play)
        XCTAssertEqual(reopened.path, [Route.game(GameLaunch.resume(SaveSlot.mine))])
        XCTAssertEqual(reopened.loadSave(SaveSlot.mine)?.request, request)

        let record = HistoryLog.skipped(from: save, endedAt: 100, errorHints: true)
        let date = Date(timeIntervalSince1970: 0)
        let day = HistoryDay(dayStart: date, records: [record])
        let sections: [HistoryListSection] = HistoryView.listSections(days: [day], now: date, calendar: .current)
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections.first?.items.count, 1)
        XCTAssertEqual(sections.first?.items.first?.record.request, request)
    }

    @MainActor
    func testResumeOpensRecentSave() {
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.killer, level: 3), refreshRecent: true)
        app.selectedTab = AppTab.history
        app.path = [Route.infinite(GameMode.classic)]
        app.perform(QuickAction.resume)
        XCTAssertEqual(app.selectedTab, AppTab.play)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.resume(SaveSlot.main))])
    }

    @MainActor
    func testResumeKeepsOpenGame() {
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.classic, level: 12), refreshRecent: true)
        let open: [Route] = [Route.levels(GameMode.classic, Preset.easy), Route.game(GameLaunch.resume(SaveSlot.main))]
        app.path = open
        app.perform(QuickAction.resume)
        XCTAssertEqual(app.path, open)
        XCTAssertEqual(app.quickActionToken, 1)
    }

    /// KT's one protective rule: with no classic save and an unfinished killer level in the shared main slot, a new
    /// classic level would replace that save, so the classic level grid opens and the save is untouched.
    @MainActor
    func testClassicWithKillerLevelInMainOpensLevelGrid() {
        let store: FileStore = FileStore.temporary()
        let app: AppModel = QuickActionTests.makeModel(files: store)
        let killer: SaveGame = QuickActionTests.levelSave(mode: GameMode.killer, level: 3)
        app.storeSave(killer, refreshRecent: true)
        app.perform(QuickAction.classic)
        XCTAssertEqual(app.selectedMode, GameMode.classic)
        XCTAssertEqual(app.selectedTab, AppTab.play)
        let next: GenerationRequest = app.heroStartRequest()
        guard case .level = next.source, let preset = next.difficulty.preset else {
            XCTFail("fresh progress: the hero should start a level, got \(next)")
            return
        }
        XCTAssertEqual(app.path, [Route.levels(GameMode.classic, preset)])
        XCTAssertEqual(app.mainRequest, killer.request)
        XCTAssertEqual(app.loadSave(SaveSlot.main)?.request, killer.request)
        // A relaunch reads the same store from disk (SaveCodec, not the in-memory cache): the killer save survived.
        let reopened: AppModel = QuickActionTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertEqual(reopened.mainRequest, killer.request)
        let onDisk: SaveGame? = reopened.loadSave(SaveSlot.main)
        XCTAssertEqual(onDisk?.request, killer.request)
        XCTAssertEqual(onDisk?.state.puzzle, killer.state.puzzle)
    }

    @MainActor
    func testClassicResumesClassicInfiniteSave() {
        let app: AppModel = QuickActionTests.makeModel()
        let killer: SaveGame = QuickActionTests.levelSave(mode: GameMode.killer, level: 3)
        app.storeSave(killer, refreshRecent: true)
        let infinite: SaveGame = QuickActionTests.infiniteSave(app, mode: GameMode.classic)
        app.storeSave(infinite, refreshRecent: true)
        app.perform(QuickAction.classic)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.resume(SaveSlot.key(for: infinite.request)))])
        XCTAssertEqual(app.mainRequest, killer.request)
    }

    @MainActor
    func testKillerResumesKillerLevel() {
        let app: AppModel = QuickActionTests.makeModel()
        app.selectMode(GameMode.classic)
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.killer, level: 3), refreshRecent: true)
        app.perform(QuickAction.killer)
        XCTAssertEqual(app.selectedMode, GameMode.killer)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.resume(SaveSlot.main))])
    }

    @MainActor
    func testClassicWithoutSavesStartsTheHeroGame() {
        let app: AppModel = QuickActionTests.makeModel()
        app.selectMode(GameMode.killer)
        app.selectedTab = AppTab.learn
        app.perform(QuickAction.classic)
        XCTAssertEqual(app.selectedMode, GameMode.classic)
        XCTAssertEqual(app.selectedTab, AppTab.play)
        let next: GenerationRequest = app.heroStartRequest()
        XCTAssertEqual(next.mode, GameMode.classic)
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(next))])
    }

    @MainActor
    func testOpenGameOfModeIsKept() {
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.classic, level: 12), refreshRecent: true)
        let open: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        app.path = open
        app.perform(QuickAction.classic)
        XCTAssertEqual(app.path, open)
        // The other mode leaves it (to that mode's level grid: the main slot holds the classic game).
        app.perform(QuickAction.killer)
        XCTAssertEqual(app.selectedMode, GameMode.killer)
        XCTAssertNotEqual(app.path, open)
        XCTAssertEqual(app.path.count, 1)
        if let first = app.path.first, case .levels(let mode, _) = first {
            XCTAssertEqual(mode, GameMode.killer)
        } else {
            XCTFail("expected the killer level grid, got \(app.path)")
        }
        XCTAssertEqual(app.quickActionToken, 2)
    }

    @MainActor
    func testLearnKeepsTheGameStack() {
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.classic, level: 12), refreshRecent: true)
        let open: [Route] = [Route.game(GameLaunch.resume(SaveSlot.main))]
        app.path = open
        app.learnPath = [LessonLink(lesson: LessonID.rules, card: 1)]
        app.perform(QuickAction.learn)
        XCTAssertEqual(app.selectedTab, AppTab.learn)
        XCTAssertEqual(app.learnPath, [])
        XCTAssertEqual(app.path, open)
        XCTAssertEqual(app.quickActionToken, 1)
    }

    // MARK: - Helpers

    @MainActor
    private static func makeModel() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    /// A model on `files`. A second one on the same directory reads it as a relaunch would: the slot files are
    /// decoded (SaveCodec), not taken from the first model's in-memory cache.
    @MainActor
    private static func makeModel(files: FileStore) -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config, files: files)
    }

    /// A level save whose puzzle matches its mode (SaveCodec rejects a killer request with a classic puzzle): the
    /// classic progress fixture, or the killer fixture's puzzle (no entries yet).
    @MainActor
    private static func levelSave(mode: GameMode, level: Int) -> SaveGame {
        let request: GenerationRequest = GenerationRequest(mode: mode, difficulty: Difficulty.preset(Preset.easy),
                                                           source: SeedSource.level(level))
        let state: GameState = mode == GameMode.killer ? GameState(puzzle: SamplePuzzles.killerFixture)
                                                       : UITestFixtures.classicProgressState()
        return SaveGame(request: request, baseSeed: 0, state: state,
                        elapsedSeconds: 312, noteMode: false, selectedCell: nil, assisted: false)
    }

    /// An in-progress puzzle at the stream's cursor (never stale).
    @MainActor
    private static func infiniteSave(_ app: AppModel, mode: GameMode) -> SaveGame {
        let difficulty: Difficulty = Difficulty.preset(Preset.medium)
        let index: Int = app.infinite.cursor(mode: mode, difficulty: difficulty)
        let request: GenerationRequest = GenerationRequest(mode: mode, difficulty: difficulty,
                                                           source: SeedSource.infinite(index))
        return SaveGame(request: request, baseSeed: 0, state: UITestFixtures.classicNotesState(),
                        elapsedSeconds: 128, noteMode: false, selectedCell: nil, assisted: false)
    }
}
