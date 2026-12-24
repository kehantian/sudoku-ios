import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Minefield M6 (plan §1.4, §1.6, §5.4–§5.6): the game model's minefield input on the UI-test fixtures
/// (`MineSamplePuzzles.fixture`, N = 2): marks and their toggle, undo and mistakes, 连点, the tool keys' gate, the
/// cells' presentation, the unit counts, the 「还有错误」 notice, completion, and 提示 opening the
/// minefield explain mode (M7d) and the idle hint's gate (M7e).
@MainActor
final class MineInputTests: XCTestCase {

    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    func testMarksToggleUndoAndCountMistakes() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineInputTests.makeApp())
        XCTAssertTrue(game.isMinefield)
        XCTAssertEqual(game.minesPerUnit, 2)
        XCTAssertEqual(game.mineMarkCount, 6)
        XCTAssertEqual(game.minesRemaining, 12)
        XCTAssertEqual(game.state.mistakes, 0)

        game.select(38)  // r5c3, a mine
        game.mark(MineMark.mine)
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue)
        XCTAssertEqual(game.minesRemaining, 11)
        XCTAssertEqual(game.mineTool, MineMark.mine)
        game.mark(MineMark.mine)
        XCTAssertEqual(game.state.cells[38].value, 0, "the same mark again clears it")
        game.mark(MineMark.safe)
        XCTAssertEqual(game.state.cells[38].value, MineRules.safeValue)
        XCTAssertEqual(game.state.mistakes, 1, "a safe mark on a mine is a mistake")
        XCTAssertEqual(game.mineTool, MineMark.safe)
        game.undo()
        XCTAssertEqual(game.state.cells[38].value, 0)
        XCTAssertEqual(game.state.mistakes, 1, "undo keeps the mistake count")
        game.mark(MineMark.mine)
        game.erase()
        XCTAssertEqual(game.state.cells[38].value, 0)

        // An open cell takes no mark: the tool keys dim and do nothing.
        game.select(0)
        XCTAssertFalse(game.canMarkSelection)
        game.mark(MineMark.mine)
        XCTAssertEqual(game.state.cells[0].value, MineRules.safeValue)
        XCTAssertTrue(game.state.cells[0].isGiven)
        game.mark(MineMark.safe)
        XCTAssertEqual(game.mineTool, .mine, "a disabled tool must not change the next latched tap")
        // Notes do not exist in the minefield mode.
        game.toggleNotes()
        XCTAssertFalse(game.noteMode)
        XCTAssertFalse(game.canAutoNote)
    }

    func testLatchAppliesTheToolToUnknownCellsOnly() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineInputTests.makeApp())
        XCTAssertFalse(game.mineLatch, "连点 is off by default (K-M4)")
        game.toggleLatch()
        XCTAssertTrue(game.mineLatch)
        XCTAssertTrue(game.canMarkSelection)
        // With 连点 on, a tool key only chooses the tool: the selected r5c2 stays unknown.
        game.mark(MineMark.safe)
        XCTAssertEqual(game.mineTool, MineMark.safe)
        XCTAssertEqual(game.state.cells[37].value, 0)
        game.tapMineCell(46)  // r6c2, unknown
        XCTAssertEqual(game.selected, 46)
        XCTAssertEqual(game.state.cells[46].value, MineRules.safeValue)
        game.mark(MineMark.mine)
        game.tapMineCell(46)  // already marked: only selected
        XCTAssertEqual(game.state.cells[46].value, MineRules.safeValue)
        game.tapMineCell(0)  // open cell: only selected
        XCTAssertEqual(game.selected, 0)
        XCTAssertEqual(game.state.cells[0].value, MineRules.safeValue)
        game.toggleLatch()
        game.tapMineCell(36)  // off again: a tap only selects
        XCTAssertEqual(game.selected, 36)
        XCTAssertEqual(game.state.cells[36].value, 0)
    }

    func testRestartClearsMultiTapAndRestoresInitialTool() {
        let game = UITestFixtures.mineProgress(app: MineInputTests.makeApp())
        game.toggleLatch()
        game.mark(.safe)
        game.restart()
        XCTAssertFalse(game.mineLatch)
        XCTAssertEqual(game.mineTool, .mine)
        XCTAssertFalse(game.canUndo)
        XCTAssertEqual(game.mineMarkCount, 0)
        game.tapMineCell(38)
        XCTAssertEqual(game.state.cells[38].value, 0)
    }

    func testDisplaysAndUnitCounts() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineInputTests.makeApp())
        let shown: [MineCellDisplay] = game.mineDisplays(highlightErrors: true)
        XCTAssertEqual(shown.count, 81)
        XCTAssertEqual(shown[0].kind, MineCellKind.clue(1))
        XCTAssertEqual(shown[45].kind, MineCellKind.clue(0))
        XCTAssertEqual(shown[1].kind, MineCellKind.mine)
        XCTAssertEqual(shown[2].kind, MineCellKind.safe)
        XCTAssertEqual(shown[38].kind, MineCellKind.unknown)
        // r5c2 selected: its row, column and box are peers.
        XCTAssertTrue(shown[37].isSelected)
        XCTAssertEqual(shown[37].fill, CellFill.selected)
        XCTAssertEqual(shown[36].fill, CellFill.peer)
        XCTAssertEqual(shown[10].fill, CellFill.peer)
        XCTAssertEqual(shown[80].fill, CellFill.none)
        // A selected clue (r5c6, clue 3) lights its neighbours instead.
        game.select(41)
        let aroundClue: [MineCellDisplay] = game.mineDisplays(highlightErrors: true)
        XCTAssertEqual(aroundClue[31].fill, CellFill.peer)
        XCTAssertEqual(aroundClue[51].fill, CellFill.peer)
        XCTAssertEqual(aroundClue[36].fill, CellFill.none, "same row, not a neighbour")

        let counts: [MineUnitCount] = game.mineUnitCounts
        XCTAssertEqual(counts.count, 27)
        for u in [0, 1, 2, 18, 19, 20] {
            XCTAssertEqual(counts[u], MineUnitCount(marked: 2, n: 2), "unit \(u)")
        }
        XCTAssertEqual(counts[4], MineUnitCount(marked: 0, n: 2))
    }

    func testErrorsAreShownOnlyWithErrorHighlightAndCountsGoOver() {
        let game: GameModel = UITestFixtures.mineErrors(app: MineInputTests.makeApp())
        XCTAssertEqual(game.state.mistakes, 1)
        XCTAssertTrue(game.mineDisplays(highlightErrors: true)[19].isError)
        XCTAssertFalse(game.mineDisplays(highlightErrors: false)[19].isError, "paper mode shows nothing red")
        XCTAssertFalse(game.mineDisplays(highlightErrors: true)[22].isError)
        let counts: [MineUnitCount] = game.mineUnitCounts
        XCTAssertEqual(counts[2].over, 1, "row 3")
        XCTAssertEqual(counts[18].over, 1, "box 1")
        XCTAssertEqual(counts[10].over, 0, "column 2")
    }

    func testLastMineCompletesAndPaperModeNotice() {
        let app: AppModel = MineInputTests.makeApp()
        let done: GameModel = UITestFixtures.mineAlmost(app: app)
        XCTAssertEqual(done.mineMarkCount, 17)
        done.select(78)
        done.mark(MineMark.mine)
        XCTAssertTrue(done.isCompleted)
        XCTAssertEqual(done.state.mistakes, 0)

        // Paper mode: a wrong 18th mine mark raises 「还有错误」 (D9).
        app.settings.setHighlightErrors(false)
        let wrong: GameModel = UITestFixtures.mineAlmost(app: app)
        let before: Int = wrong.noticeToken
        wrong.select(36)
        wrong.mark(MineMark.mine)
        XCTAssertFalse(wrong.isCompleted)
        XCTAssertEqual(wrong.mineMarkCount, 18)
        XCTAssertEqual(wrong.noticeToken, before + 1)
        wrong.select(37)
        wrong.mark(.safe)
        XCTAssertEqual(wrong.noticeToken, before + 1, "unchanged mine count")
        wrong.mark(.mine)
        XCTAssertEqual(wrong.mineMarkCount, 19)
        XCTAssertEqual(wrong.minesRemaining, 0)
        XCTAssertEqual(wrong.noticeToken, before + 1)
        wrong.erase()
        XCTAssertEqual(wrong.mineMarkCount, 18)
        XCTAssertEqual(wrong.noticeToken, before + 2, "removing the excess still leaves an error")
        wrong.undo()
        wrong.undo()
        XCTAssertEqual(wrong.mineMarkCount, 18)
        XCTAssertEqual(wrong.noticeToken, before + 3, "undo restored a safe mark")
        wrong.mark(.mine)
        XCTAssertEqual(wrong.mineMarkCount, 19)
        wrong.mark(.safe)
        XCTAssertEqual(wrong.mineMarkCount, 18)
        XCTAssertEqual(wrong.noticeToken, before + 4, "replacing the excess mine with a safe mark")

        wrong.select(36)
        wrong.erase()
        wrong.select(78)
        wrong.mark(.mine)
        XCTAssertTrue(wrong.isCompleted)
        XCTAssertEqual(wrong.noticeToken, before + 4, "completion takes priority over the paper notice")
        XCTAssertFalse(app.settings.highlightErrors)
    }

    /// M7d: the 提示 key (`openExplain`) opens the minefield explain mode; it does nothing once the game is completed.
    /// M7e: the idle hint's gate has no mode parameter any more, so the minefield mode is eligible like the others.
    func testHintOpensTheMinefieldExplanation() {
        let app: AppModel = MineInputTests.makeApp()
        let game: GameModel = UITestFixtures.mineProgress(app: app)
        XCTAssertFalse(game.explainOpen)
        game.openExplain()
        XCTAssertNil(game.explain, "never the sudoku explanation")
        XCTAssertNotNil(game.mineExplain)
        XCTAssertTrue(game.explainOpen)
        XCTAssertTrue(game.assisted)
        XCTAssertEqual(game.state.hintsUsed, 0)
        game.closeExplain()
        XCTAssertNil(game.mineExplain)
        XCTAssertFalse(game.explainOpen)

        let done: GameModel = UITestFixtures.mineAlmost(app: app)
        done.select(78)
        done.mark(.mine)
        XCTAssertTrue(done.isCompleted)
        done.openExplain()
        XCTAssertNil(done.mineExplain)
        XCTAssertFalse(done.explainOpen)
        XCTAssertFalse(done.assisted)

        XCTAssertTrue(IdleHintGate.isEligible(setting: true, isUITest: false, uiTestSeconds: nil, sceneActive: true,
                                              visible: true, explainOpen: false, lessonOpen: false,
                                              dialogOpen: false, completed: false))
        XCTAssertFalse(IdleHintGate.isEligible(setting: true, isUITest: false, uiTestSeconds: nil, sceneActive: true,
                                               visible: true, explainOpen: true, lessonOpen: false,
                                               dialogOpen: false, completed: false),
                       "an open explanation (of either kind, `GameModel.explainOpen`) closes the gate")
    }
}
