import XCTest
import UIKit
import SudokuCore
@testable import Sudoku

/// Home-screen quick actions (APP-14, PLAN-shortcuts §5): the published items in every language, the type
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
                       [QuickAction.classic.rawValue, QuickAction.killer.rawValue, QuickAction.minefield.rawValue,
                        QuickAction.learn.rawValue])
        XCTAssertEqual(items.map { (item: UIApplicationShortcutItem) -> String in item.localizedTitle },
                       ["经典数独", "杀手数独", "雷区数独", "教学"])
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
                        QuickAction.minefield.rawValue])
        XCTAssertEqual(items.first?.localizedTitle, "继续游戏")
        XCTAssertEqual(items.first?.localizedSubtitle, S.heroLine(recent.request))
        XCTAssertEqual(items.first?.localizedSubtitle, "经典 · 简单 · 12")
        for item in items {
            XCTAssertNotNil(item.icon, item.type)
        }
        for item in items.dropFirst() {
            XCTAssertNil(item.localizedSubtitle, item.type)
        }
    }

    /// A minefield save is listed like any other: 继续 names it, and the four items stay the same.
    @MainActor
    func testItemsWithMinefieldSave() {
        L10n.use(language: "zh-Hans")
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.mineSave(level: 1), refreshRecent: true)
        let items: [UIApplicationShortcutItem] = QuickActionCatalog.items(recent: app.recent)
        XCTAssertEqual(items.map { (item: UIApplicationShortcutItem) -> String in item.type },
                       [QuickAction.resume.rawValue, QuickAction.classic.rawValue, QuickAction.killer.rawValue,
                        QuickAction.minefield.rawValue])
        XCTAssertEqual(items.first?.localizedSubtitle, "雷区数独 · 中等 · 1")
    }

    /// The home screen shows four items at most (K-M10), and every listed item has an existing SF Symbol: a missing
    /// one would leave the item without an icon silently.
    @MainActor
    func testItemCountAndSymbols() {
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.levelSave(mode: GameMode.classic, level: 12), refreshRecent: true)
        XCTAssertNotNil(app.recent)
        let recents: [SaveSummary?] = [nil, app.recent]
        var listed: Set<QuickAction> = []
        for recent in recents {
            let items: [UIApplicationShortcutItem] = QuickActionCatalog.items(recent: recent)
            XCTAssertLessThanOrEqual(items.count, 4)
            for item in items {
                guard let action = QuickActionCatalog.action(for: item) else {
                    XCTFail("unknown type \(item.type)")
                    continue
                }
                listed.insert(action)
                let symbol: String = QuickActionCatalog.symbol(for: action)
                XCTAssertNotNil(UIImage(systemName: symbol), symbol)
            }
        }
        XCTAssertEqual(listed, Set(QuickAction.allCases))
        XCTAssertEqual(QuickActionCatalog.symbol(for: QuickAction.minefield), "circle.grid.3x3.fill")
    }

    @MainActor
    func testItemTitlesInEveryLanguage() {
        let expected: [String: [String]] = [
            "zh-Hans": ["继续游戏", "经典数独", "杀手数独", "雷区数独"],
            "zh-Hant": ["繼續遊戲", "經典數獨", "殺手數獨", "雷區數獨"],
            "en": ["Continue Game", "Classic Sudoku", "Killer Sudoku", "Minefield Sudoku"],
            "de": ["Spiel fortsetzen", "Klassisches Sudoku", "Killer-Sudoku", "Minen-Sudoku"],
            "fr": ["Continuer la partie", "Sudoku classique", "Sudoku Killer", "Sudoku Mines"],
        ]
        let learn: [String: String] = ["zh-Hans": "教学", "zh-Hant": "教學", "en": "Learn", "de": "Lernen",
                                       "fr": "Apprendre"]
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
            // Without a save: the same mode titles, then 教学.
            let fresh: [UIApplicationShortcutItem] = QuickActionCatalog.items(recent: nil)
            XCTAssertEqual(fresh.map { (item: UIApplicationShortcutItem) -> String in item.localizedTitle },
                           Array(titles.dropFirst()) + [learn[language] ?? ""], language)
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
            "de": ["Dieses Spiel neu starten?",
                   "Eingetragene Zahlen, Notizen und Zeit werden gelöscht. Das lässt sich nicht rückgängig machen.",
                   "Dieses Rätsel überspringen?", "Deine Serie endet, und dieses Rätsel zählt als übersprungen.",
                   "Abbrechen"],
            "fr": ["Recommencer cette partie\u{00A0}?",
                   "Les chiffres saisis, les notes et le temps seront effacés. Cette action est irréversible.",
                   "Passer cette grille\u{00A0}?", "Votre série prendra fin et la grille sera marquée comme ignorée.",
                   "Annuler"],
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

    /// 「雷区数独」 resumes the minefield level in its own slot, although a classic or killer level in the main slot is
    /// the more recent save. That save stays as it is.
    @MainActor
    func testMinefieldResumesItsSave() {
        for mode in [GameMode.classic, GameMode.killer] {
            let store: FileStore = FileStore.temporary()
            let app: AppModel = QuickActionTests.makeModel(files: store)
            let mine: SaveGame = QuickActionTests.mineSave(level: 1)
            let sudoku: SaveGame = QuickActionTests.levelSave(mode: mode, level: 3)
            app.storeSave(mine, refreshRecent: true)
            app.storeSave(sudoku, refreshRecent: true)
            app.selectMode(mode)
            app.selectedTab = AppTab.history
            XCTAssertEqual(app.recent?.slot, SaveSlot.main, mode.rawValue)
            let before: Data? = store.read(SaveSlot.mainFileName)
            XCTAssertNotNil(before, mode.rawValue)

            app.perform(QuickAction.minefield)
            XCTAssertEqual(app.selectedMode, GameMode.minefield, mode.rawValue)
            XCTAssertEqual(app.selectedTab, AppTab.play, mode.rawValue)
            XCTAssertEqual(app.path, [Route.game(GameLaunch.resume(SaveSlot.mine))], mode.rawValue)
            XCTAssertEqual(app.quickActionToken, 1, mode.rawValue)
            XCTAssertEqual(app.loadSave(SaveSlot.mine)?.state, mine.state, mode.rawValue)
            QuickActionTests.assertMainSave(sudoku, before: before, app: app, store: store)
        }
    }

    /// Without a minefield save 「雷区数独」 starts the hero's minefield level at once. A classic or killer level in the
    /// main slot does not send it to the level grid (compare `testClassicWithKillerLevelInMainOpensLevelGrid`): the new
    /// game is saved in the `mine` slot, so that save is never replaced.
    @MainActor
    func testMinefieldWithoutItsSaveStartsANewGame() {
        let first: GenerationRequest = GenerationRequest(mode: GameMode.minefield,
                                                         difficulty: Difficulty.preset(Preset.easy),
                                                         source: SeedSource.level(1))
        XCTAssertEqual(SaveSlot.key(for: first), SaveSlot.mine)

        let empty: AppModel = QuickActionTests.makeModel()
        empty.selectedTab = AppTab.learn
        empty.perform(QuickAction.minefield)
        XCTAssertEqual(empty.selectedMode, GameMode.minefield)
        XCTAssertEqual(empty.selectedTab, AppTab.play)
        XCTAssertEqual(empty.heroStartRequest(), first)
        XCTAssertEqual(empty.path, [Route.game(GameLaunch.generate(first))])

        for mode in [GameMode.classic, GameMode.killer] {
            let store: FileStore = FileStore.temporary()
            let app: AppModel = QuickActionTests.makeModel(files: store)
            let sudoku: SaveGame = QuickActionTests.levelSave(mode: mode, level: 3)
            app.storeSave(sudoku, refreshRecent: true)
            let before: Data? = store.read(SaveSlot.mainFileName)
            XCTAssertNotNil(before, mode.rawValue)
            // The sudoku game is open: the action leaves it.
            app.path = [Route.game(GameLaunch.resume(SaveSlot.main))]

            app.perform(QuickAction.minefield)
            XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(first))], mode.rawValue)
            QuickActionTests.assertMainSave(sudoku, before: before, app: app, store: store)

            // The new game's first save goes to its own slot and leaves the main slot alone as well.
            app.storeSave(QuickActionTests.mineSave(level: 1), refreshRecent: true)
            XCTAssertEqual(app.recent?.slot, SaveSlot.mine, mode.rawValue)
            QuickActionTests.assertMainSave(sudoku, before: before, app: app, store: store)
        }
    }

    @MainActor
    func testOpenMinefieldGameIsKept() {
        let app: AppModel = QuickActionTests.makeModel()
        app.storeSave(QuickActionTests.mineSave(level: 1), refreshRecent: true)
        let open: [Route] = [Route.levels(GameMode.minefield, Preset.medium),
                             Route.game(GameLaunch.resume(SaveSlot.mine))]
        app.path = open
        app.perform(QuickAction.minefield)
        XCTAssertEqual(app.path, open)
        XCTAssertEqual(app.quickActionToken, 1)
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

    /// A minefield 中等 level save (the N = 2 preset, as the UI-test fixtures) with some marks.
    @MainActor
    private static func mineSave(level: Int) -> SaveGame {
        let request: GenerationRequest = GenerationRequest(mode: GameMode.minefield,
                                                           difficulty: Difficulty.preset(Preset.medium),
                                                           source: SeedSource.level(level))
        return SaveGame(request: request, baseSeed: 0, state: UITestFixtures.mineProgressState(),
                        elapsedSeconds: 186, noteMode: false, selectedCell: nil, assisted: false)
    }

    /// The main slot still holds `save`: in `app`, byte for byte on disk (`before`), and after a relaunch.
    @MainActor
    private static func assertMainSave(_ save: SaveGame, before: Data?, app: AppModel, store: FileStore,
                                       file: StaticString = #filePath, line: UInt = #line) {
        let mode: String = save.request.mode.rawValue
        XCTAssertEqual(app.mainRequest, save.request, mode, file: file, line: line)
        XCTAssertEqual(app.loadSave(SaveSlot.main)?.state, save.state, mode, file: file, line: line)
        XCTAssertEqual(store.read(SaveSlot.mainFileName), before, mode, file: file, line: line)
        let reopened: AppModel = QuickActionTests.makeModel(files: FileStore(directory: store.directory))
        XCTAssertEqual(reopened.mainRequest, save.request, mode, file: file, line: line)
        XCTAssertEqual(reopened.loadSave(SaveSlot.main)?.state.puzzle, save.state.puzzle, mode, file: file, line: line)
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
