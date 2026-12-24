import XCTest
import SudokuCore
@testable import Sudoku

/// Polish P6 (B4): when the home comes on screen (`AppModel.refreshRecentFromMemory`, also at the start of an
/// interactive swipe-back) its 「继续」 card equals the latest save in memory, and no file is written, moved or deleted.
final class RecentRefreshTests: XCTestCase {

    /// r2c2, empty in `classicIdleState`; its digit is 7.
    private static let emptyCell: Int = 10
    /// r5c2, empty in `classicIdleState`.
    private static let otherCell: Int = 37

    @MainActor
    private static func makeApp(_ store: FileStore) -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config, files: store)
    }

    private func makeStore() -> FileStore {
        let store: FileStore = FileStore.temporary()
        let directory: URL = store.directory
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return store
    }

    private static let levelRequest: GenerationRequest = GenerationRequest(
        mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy), source: SeedSource.level(12))
    private static let infiniteRequest: GenerationRequest = GenerationRequest(
        mode: GameMode.classic, difficulty: Difficulty.preset(Preset.medium), source: SeedSource.infinite(1))

    @MainActor
    private static func save(_ request: GenerationRequest) -> SaveGame {
        return SaveGame(request: request, baseSeed: 0, state: UITestFixtures.classicIdleState(), elapsedSeconds: 312,
                        noteMode: false, selectedCell: nil, assisted: false)
    }

    /// The summary of what `slot` holds in memory now.
    @MainActor
    private static func latest(_ app: AppModel, _ slot: String) throws -> SaveSummary {
        return SaveSummary(slot: slot, save: try XCTUnwrap(app.loadSave(slot), slot))
    }

    /// `body` writes, deletes and moves nothing in `store`.
    @MainActor
    private func assertNoFileWork(_ store: FileStore, _ what: String, file: StaticString = #filePath,
                                  line: UInt = #line, _ body: () -> Void) {
        let writes: [String: Int] = store.writeCounts
        let files: [String] = store.list().sorted()
        store.logsOperations = true
        let operations: Int = store.operationLog.count
        body()
        XCTAssertEqual(store.writeCounts, writes, what, file: file, line: line)
        XCTAssertEqual(store.operationLog.count, operations, what, file: file, line: line)
        XCTAssertEqual(store.list().sorted(), files, what, file: file, line: line)
    }

    /// A completed swipe-back: the card shows the last move while the game is still on the stack, and the pause that
    /// follows the pop changes nothing more (the clock did not run here).
    @MainActor
    func testTheCardShowsTheGameBeingLeft() throws {
        let store: FileStore = makeStore()
        let app: AppModel = RecentRefreshTests.makeApp(store)
        app.storeSave(RecentRefreshTests.save(RecentRefreshTests.levelRequest), refreshRecent: true)
        XCTAssertTrue(app.resumeRecent())
        let game: GameModel = GameModel.fromSave(try XCTUnwrap(app.loadSave(SaveSlot.main)), app: app)
        game.select(RecentRefreshTests.emptyCell)
        game.input(digit: 7)
        XCTAssertEqual(app.recent?.values[RecentRefreshTests.emptyCell], 0, "moves alone do not refresh the card")

        assertNoFileWork(store, "the home appears") {
            app.refreshRecentFromMemory()
        }
        let shown: SaveSummary = try XCTUnwrap(app.recent)
        XCTAssertEqual(shown, try RecentRefreshTests.latest(app, SaveSlot.main))
        XCTAssertEqual(shown.values[RecentRefreshTests.emptyCell], 7)
        XCTAssertEqual(shown.elapsedSeconds, 312)

        app.leaveGame()
        game.pause()
        XCTAssertEqual(app.recent, shown, "the card jumped after the game screen had gone")
    }

    /// A cancelled swipe-back leaves the game as it was; the next one shows the moves made since.
    @MainActor
    func testACancelledSwipeThenMoreMoves() throws {
        let store: FileStore = makeStore()
        let app: AppModel = RecentRefreshTests.makeApp(store)
        app.storeSave(RecentRefreshTests.save(RecentRefreshTests.levelRequest), refreshRecent: true)
        XCTAssertTrue(app.resumeRecent())
        let path: [Route] = app.path
        let game: GameModel = GameModel.fromSave(try XCTUnwrap(app.loadSave(SaveSlot.main)), app: app)
        game.select(RecentRefreshTests.emptyCell)
        game.input(digit: 7)
        let state: GameState = game.state

        assertNoFileWork(store, "the first swipe") {
            app.refreshRecentFromMemory()
        }
        XCTAssertEqual(app.path, path)
        XCTAssertEqual(game.state, state)

        game.select(RecentRefreshTests.otherCell)
        game.input(digit: 5)
        assertNoFileWork(store, "the second swipe") {
            app.refreshRecentFromMemory()
        }
        let shown: SaveSummary = try XCTUnwrap(app.recent)
        XCTAssertEqual(shown, try RecentRefreshTests.latest(app, SaveSlot.main))
        XCTAssertEqual(shown.values[RecentRefreshTests.otherCell], 5)

        // Nothing changed since: the same card.
        app.refreshRecentFromMemory()
        XCTAssertEqual(app.recent, shown)
    }

    /// The game on screen was resumed from another slot than the card's and not touched yet: leaving it makes it the
    /// card (its pause writes it), so it is the card from the start of the swipe.
    @MainActor
    func testTheGameOnTopOfTheStackIsTheCard() throws {
        let store: FileStore = makeStore()
        let app: AppModel = RecentRefreshTests.makeApp(store)
        app.storeSave(RecentRefreshTests.save(RecentRefreshTests.infiniteRequest), refreshRecent: true)
        app.storeSave(RecentRefreshTests.save(RecentRefreshTests.levelRequest), refreshRecent: true)
        let slot: String = SaveSlot.key(for: RecentRefreshTests.infiniteRequest)
        XCTAssertEqual(app.recent?.slot, SaveSlot.main)

        assertNoFileWork(store, "the home at rest") {
            app.refreshRecentFromMemory()
        }
        XCTAssertEqual(app.recent?.slot, SaveSlot.main, "no game open: the card stays")

        app.path = [Route.game(GameLaunch.resume(slot))]
        assertNoFileWork(store, "leaving the other game") {
            app.refreshRecentFromMemory()
        }
        XCTAssertEqual(app.recent, try RecentRefreshTests.latest(app, slot))
    }

    /// Without a save there is no card, and none appears: the home's sizes depend only on whether there is one.
    @MainActor
    func testNoCardAppears() {
        let store: FileStore = makeStore()
        let app: AppModel = RecentRefreshTests.makeApp(store)
        XCTAssertNil(app.recent)
        app.path = [Route.game(GameLaunch.generate(RecentRefreshTests.levelRequest))]
        assertNoFileWork(store, "no save") {
            app.refreshRecentFromMemory()
        }
        XCTAssertNil(app.recent)
    }

    /// An infinite save whose puzzle is already committed is retired by the next real read, not by the home appearing.
    @MainActor
    func testAStaleSaveIsLeftAlone() throws {
        let store: FileStore = makeStore()
        let app: AppModel = RecentRefreshTests.makeApp(store)
        app.storeSave(RecentRefreshTests.save(RecentRefreshTests.infiniteRequest), refreshRecent: true)
        let shown: SaveSummary = try XCTUnwrap(app.recent)
        app.infinite.recordSkipped(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.medium), index: 1)
        XCTAssertTrue(app.infinite.isStale(RecentRefreshTests.infiniteRequest))
        assertNoFileWork(store, "a stale save") {
            app.refreshRecentFromMemory()
        }
        XCTAssertEqual(app.recent, shown)
        XCTAssertTrue(store.exists(SaveSlot.fileName(shown.slot)))
    }
}
