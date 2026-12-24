import XCTest
import SudokuCore
@testable import Sudoku

/// Minefield M8b (M8 plan §2.2, K-M5): ⋯ → 「自动标安全」 on the UI-test fixtures (`MineSamplePuzzles.fixture`, N = 2).
/// One tap marks safe every cell the marks already prove safe, as one undo entry with one sweep. It is not help
/// (`assisted` and the hint count stay), and a wrong safe mark counts as a mistake, as by hand.
///
/// The pinned cells and units come from a Python model of the rule (`MineRules.autoSafeCells`, `resolvedUnits`); they
/// must be confirmed by the first macOS run. Units are `Board.units` indices: rows 0-8, columns 9-17, boxes 18-26.
final class MineAutoSafeTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    /// `mine-progress`: the cells of a tap. Rows 1-3, column 9 and boxes 1-3 hold their two mines; the other cells are
    /// around the 0 clues r6c1 and r9c9.
    private static let progressCells: [Int] = [18, 19, 21, 23, 36, 37, 44, 46, 54, 55, 62, 71, 79]

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    /// A model on `files` whose fixtures are saved (`-uitest-record 1`). A second one on the same directory reads the
    /// slot files as a relaunch would.
    @MainActor
    private static func makeModel(files: FileStore) -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        config.recordFixtures = true
        return AppModel(config: config, files: files)
    }

    /// The cells whose value differs between two states, ascending.
    private static func changedCells(_ old: GameState, _ new: GameState) -> [Int] {
        return (0..<81).filter { (i: Int) -> Bool in old.cells[i].value != new.cells[i].value }
    }

    // MARK: - Marks, undo, sweep

    @MainActor
    func testMarksTheBatchWithOneUndoAndOneSweep() throws {
        let game: GameModel = UITestFixtures.mineProgress(app: MineAutoSafeTests.makeApp())
        XCTAssertEqual(game.selected, 37, "r5c2")
        XCTAssertTrue(game.canAutoSafe)
        let before: GameState = game.state
        let activity: Int = game.idleSerial
        let tool: MineMark = game.mineTool

        game.autoMarkSafe()

        XCTAssertGreaterThan(game.idleSerial, activity, "auto-mark safe is activity")
        XCTAssertEqual(MineAutoSafeTests.changedCells(before, game.state), MineAutoSafeTests.progressCells)
        for i in MineAutoSafeTests.progressCells {
            XCTAssertEqual(game.state.cells[i].value, MineRules.safeValue, "cell \(i)")
            XCTAssertFalse(game.state.cells[i].isHinted, "cell \(i)")
        }
        XCTAssertEqual(game.state.mistakes, 0)
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertFalse(game.assisted, "auto-mark safe is not help (K-M5)")
        XCTAssertFalse(game.isCompleted)
        XCTAssertEqual(game.selected, 37)
        XCTAssertEqual(game.mineTool, tool)
        XCTAssertFalse(game.mineLatch)
        XCTAssertEqual(game.mineMarkCount, 6)

        // One undo entry: the selected cell first, the rest ascending.
        XCTAssertEqual(game.state.undoStack.count, before.undoStack.count + 1)
        let entry: UndoEntry = try XCTUnwrap(game.state.undoStack.last)
        let rest: [Int] = MineAutoSafeTests.progressCells.filter { (i: Int) -> Bool in i != 37 }
        XCTAssertEqual(entry.changes.map { (change: CellChange) -> Int in change.index }, [37] + rest)

        // One sweep over everything the batch resolved: row 3, column 9, boxes 1 and 2.
        XCTAssertEqual(game.unitSweepSerial, 1)
        XCTAssertEqual(game.unitSweeps.count, 1)
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweeps.first)
        XCTAssertEqual(sweep, UnitSweep.make(serial: 1, units: [2, 17, 18, 19], start: sweep.start))

        // Nothing is left to mark: the item is disabled and a second call changes nothing.
        XCTAssertFalse(game.canAutoSafe)
        let after: GameState = game.state
        game.autoMarkSafe()
        XCTAssertEqual(game.state, after)
        XCTAssertEqual(game.unitSweepSerial, 1)

        game.select(80)
        game.undo()
        XCTAssertEqual(game.state, before, "one undo takes the whole batch back")
        XCTAssertEqual(game.selected, 37, "undo selects the cell that was selected")
        XCTAssertEqual(game.unitSweepSerial, 1, "undo raises no sweep")
        XCTAssertTrue(game.canAutoSafe)
    }

    /// `mine-errors`: r3c2 is wrongly marked a mine, so column 2 looks full and the mine at r4c2 is marked safe. That
    /// counts as one mistake, as by hand, and undo does not take it back.
    @MainActor
    func testAWrongMineMarkMakesItCountAMistake() throws {
        let game: GameModel = UITestFixtures.mineErrors(app: MineAutoSafeTests.makeApp())
        XCTAssertEqual(game.state.mistakes, 1)
        XCTAssertNil(game.selected)
        XCTAssertTrue(game.canAutoSafe)
        let before: GameState = game.state

        game.autoMarkSafe()

        XCTAssertEqual(MineAutoSafeTests.changedCells(before, game.state),
                       [18, 21, 23, 28, 36, 37, 44, 46, 54, 55, 62, 64, 71, 73, 79])
        XCTAssertEqual(game.state.cells[28].value, MineRules.safeValue)
        XCTAssertEqual(game.state.wrongMarks, [19, 28], "r3c2 (the player's) and r4c2")
        XCTAssertEqual(game.state.mistakes, 2)
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertFalse(game.assisted)
        // Column 2, column 9 and box 2: the sweep reads only the marks, like the rule.
        XCTAssertEqual(game.unitSweepSerial, 1)
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweeps.first)
        XCTAssertEqual(sweep, UnitSweep.make(serial: 1, units: [10, 17, 19], start: sweep.start))

        game.undo()
        XCTAssertEqual(game.state.cells, before.cells)
        XCTAssertEqual(game.state.mistakes, 2, "undo keeps the mistake count")
    }

    /// `mine-almost`: every safe cell is marked, which does not complete the game; the last mine then does, and
    /// resolves its row, column and box (the final sweep).
    @MainActor
    func testTheLastMineAfterAutoMarkSafeCompletesWithAFinalSweep() throws {
        let game: GameModel = UITestFixtures.mineAlmost(app: MineAutoSafeTests.makeApp())
        let before: GameState = game.state

        game.autoMarkSafe()

        XCTAssertEqual(MineAutoSafeTests.changedCells(before, game.state).count, 32)
        let undecided: [Int] = (0..<81).filter { (i: Int) -> Bool in game.state.cells[i].value == 0 }
        XCTAssertEqual(undecided, [78], "only r9c7 is left")
        XCTAssertEqual(game.state.mistakes, 0)
        XCTAssertFalse(game.isCompleted, "safe marks never complete the game")
        XCTAssertEqual(game.unitSweepSerial, 1, "one sweep for the batch, however many units it resolves")
        XCTAssertFalse(game.canAutoSafe)

        game.select(78)
        game.mark(MineMark.mine)

        XCTAssertTrue(game.isCompleted)
        XCTAssertTrue(game.showsCompletion)
        XCTAssertEqual(game.unitSweepSerial, 2)
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweeps.last)
        XCTAssertEqual(sweep, UnitSweep.make(serial: 2, units: [8, 15, 26], start: sweep.start))
        XCTAssertEqual(game.summary?.hints, 0)
        XCTAssertEqual(game.summary?.mistakes, 0)
        XCTAssertFalse(game.assisted)
    }

    // MARK: - The wave before the sweep (polish P8, B7)

    /// With motion on the board shows the 13 marks in a wave, and the one sweep starts when the wave has reached its
    /// last cell. The state, the undo entry and the sweep itself are those of a tap without motion.
    @MainActor
    func testTheSweepStartsAfterTheWaveOnlyWithMotion() throws {
        let app: AppModel = MineAutoSafeTests.makeApp()
        let still: GameModel = UITestFixtures.mineProgress(app: app)
        let first: Date = Date()
        still.autoMarkSafe(motion: false)
        XCTAssertNil(still.cascade)
        let atOnce: UnitSweep = try XCTUnwrap(still.unitSweeps.first)
        XCTAssertGreaterThanOrEqual(atOnce.start, first)
        XCTAssertLessThanOrEqual(atOnce.start, Date(), "motion off: the sweep does not wait")

        let game: GameModel = UITestFixtures.mineProgress(app: app)
        let before: Date = Date()
        game.autoMarkSafe(motion: true)
        let after: Date = Date()
        XCTAssertEqual(game.state, still.state)
        XCTAssertEqual(game.state.undoStack.count, still.state.undoStack.count)
        let wave: BoardCascade = try XCTUnwrap(game.cascade)
        XCTAssertEqual((0..<81).filter { (i: Int) -> Bool in wave.delay(of: i) != nil },
                       MineAutoSafeTests.progressCells)
        // From r3c1 (the third diagonal) to r8c9 and r9c8 (the sixteenth).
        XCTAssertEqual(wave.length, 13 * 0.015, accuracy: 1e-9)
        XCTAssertEqual(game.unitSweepSerial, 1)
        XCTAssertEqual(game.unitSweeps.count, 1, "one sweep for the batch")
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweeps.first)
        XCTAssertEqual(sweep.cells, atOnce.cells)
        XCTAssertEqual(sweep.steps, atOnce.steps, "the sweep keeps its own order")
        XCTAssertGreaterThanOrEqual(sweep.start, before.addingTimeInterval(wave.length))
        XCTAssertLessThanOrEqual(sweep.start, after.addingTimeInterval(wave.length))
        // Nothing is drawn while it waits; its 0.45 s count from its own start.
        XCTAssertEqual(UnitSweepMotion.level(elapsed: before.timeIntervalSince(sweep.start), step: 0, uniform: false), 0)
        XCTAssertEqual(UnitSweepMotion.remaining(start: sweep.start, now: sweep.start), UnitSweepMotion.total,
                       accuracy: 1e-6)
    }

    /// One undo takes the whole batch back with no wave, and with it the sweep that had not begun. A sweep that has
    /// begun runs to its end, as after every other undo.
    @MainActor
    func testUndoHasNoWaveAndDropsAWaitingSweep() {
        let app: AppModel = MineAutoSafeTests.makeApp()
        let game: GameModel = UITestFixtures.mineProgress(app: app)
        let before: GameState = game.state
        game.autoMarkSafe(motion: true)
        XCTAssertEqual(game.unitSweeps.count, 1)
        game.undo()
        XCTAssertEqual(game.state, before)
        XCTAssertNil(game.cascade)
        XCTAssertTrue(game.unitSweeps.isEmpty, "the sweep would run over marks that are gone")
        XCTAssertEqual(game.unitSweepSerial, 1)

        let still: GameModel = UITestFixtures.mineProgress(app: app)
        still.autoMarkSafe(motion: false)
        still.undo()
        XCTAssertEqual(still.unitSweeps.count, 1)
    }

    /// A mark by hand is never part of a wave, and ends the one before it. The sweep of the batch stays.
    @MainActor
    func testMarksByHandAreInstant() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineAutoSafeTests.makeApp())
        game.select(38)
        game.mark(MineMark.mine)
        XCTAssertNil(game.cascade)
        game.undo()
        game.autoMarkSafe(motion: true)
        XCTAssertNotNil(game.cascade)
        game.markCell(MineMark.mine, at: 38)
        XCTAssertNil(game.cascade)
        XCTAssertEqual(game.unitSweeps.map(\.serial), [1])
    }

    // MARK: - Availability

    /// Explain mode shows its own board: closed there (and still activity). After ✕ it works again.
    @MainActor
    func testClosedInExplainMode() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineAutoSafeTests.makeApp())
        game.openExplain()
        XCTAssertNotNil(game.mineExplain)
        XCTAssertFalse(game.canAutoSafe)
        let before: GameState = game.state
        let activity: Int = game.idleSerial
        game.autoMarkSafe()
        XCTAssertGreaterThan(game.idleSerial, activity)
        XCTAssertEqual(game.state, before)
        XCTAssertEqual(game.unitSweepSerial, 0)

        game.closeExplain()
        XCTAssertTrue(game.canAutoSafe)
        game.autoMarkSafe()
        XCTAssertEqual(MineAutoSafeTests.changedCells(before, game.state), MineAutoSafeTests.progressCells)
        XCTAssertTrue(game.assisted, "set by opening the explanation, and sticky")
        XCTAssertEqual(game.state.hintsUsed, 0)
    }

    /// A finished game: closed, although the board still has undecided safe cells.
    @MainActor
    func testClosedAfterCompletion() {
        let game: GameModel = UITestFixtures.mineAlmost(app: MineAutoSafeTests.makeApp())
        XCTAssertTrue(game.canAutoSafe)
        game.select(78)
        game.mark(MineMark.mine)
        XCTAssertTrue(game.isCompleted)
        XCTAssertEqual(game.state.cells[18].value, 0)
        XCTAssertFalse(game.canAutoSafe)
        let before: GameState = game.state
        let sweeps: Int = game.unitSweepSerial
        game.autoMarkSafe()
        XCTAssertEqual(game.state, before)
        XCTAssertEqual(game.unitSweepSerial, sweeps)
    }

    /// The sudoku modes keep 「自动笔记」; this one does nothing there.
    @MainActor
    func testClosedInTheSudokuModes() {
        let app: AppModel = MineAutoSafeTests.makeApp()
        for game in [UITestFixtures.classicIdle(app: app), UITestFixtures.killerProgress(app: app)] {
            XCTAssertFalse(game.canAutoSafe)
            XCTAssertTrue(game.canAutoNote)
            let before: GameState = game.state
            game.autoMarkSafe()
            XCTAssertEqual(game.state, before)
        }
    }

    // MARK: - Save

    /// The tap itself saves: after a relaunch the marks, the counters and the single undo entry are there.
    @MainActor
    func testMarksAreSavedAtOnceAndUndoneAfterReopening() throws {
        let store = FileStore.temporary()
        // Kept in a variable and used below: the game holds its app weakly, and without it nothing is saved.
        let app: AppModel = MineAutoSafeTests.makeModel(files: store)
        let game: GameModel = UITestFixtures.mineProgress(app: app)
        XCTAssertNil(app.recent)
        let before: GameState = game.state
        game.autoMarkSafe()
        XCTAssertEqual(app.recent?.slot, SaveSlot.mine)

        let reopened: AppModel = MineAutoSafeTests.makeModel(files: FileStore(directory: store.directory))
        let save: SaveGame = try XCTUnwrap(reopened.loadSave(SaveSlot.mine))
        XCTAssertEqual(save.state, game.state)
        XCTAssertFalse(save.isAssisted)
        let resumed: GameModel = GameModel.fromSave(save, app: reopened)
        XCTAssertEqual(MineAutoSafeTests.changedCells(before, resumed.state), MineAutoSafeTests.progressCells)
        XCTAssertEqual(resumed.state.mistakes, 0)
        XCTAssertEqual(resumed.state.hintsUsed, 0)
        XCTAssertFalse(resumed.assisted)
        XCTAssertFalse(resumed.canAutoSafe)
        resumed.undo()
        XCTAssertEqual(resumed.state, before)
        XCTAssertEqual(resumed.selected, 37)
        XCTAssertTrue(resumed.canAutoSafe)
    }

    // MARK: - Menu title

    @MainActor
    func testMenuTitle() {
        let rows: [(String, String)] = [("zh-Hans", "自动标安全"), ("zh-Hant", "自動標安全"), ("en", "Auto-Mark Safe"),
                                        ("de", "Sichere Zellen automatisch markieren"),
                                        ("fr", "Marquer automatiquement les cases sûres")]
        for (language, title) in rows {
            L10n.use(language: language)
            XCTAssertEqual(S.mineAutoSafe, title, language)
        }
    }
}
