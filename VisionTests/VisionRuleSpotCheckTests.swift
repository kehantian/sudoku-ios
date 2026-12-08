import XCTest
import SudokuCore
@testable import SudokuVision

/// Acceptance S7 (PLAN-visionos §11): the rules match iOS on a spot-check list, because the Vision board drives the
/// same shared model. Each check goes through the calls the ring and the ornaments make.
final class VisionRuleSpotCheckTests: XCTestCase {

    /// Mistakes are counted; a wrong digit is red only while 「错误提示」 is on (§5.5).
    @MainActor
    func testMistakesCountedAndRedOnlyWithErrorHints() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.state.mistakes, 1, "the fixture's wrong 5 at r5c2")
        let solution: Int = Int(game.state.puzzle.solution[10])
        XCTAssertEqual(solution, 7)
        let wrong: Int = solution == 1 ? 2 : 1

        session.tapCell(10)
        session.tapBead(wrong)
        XCTAssertEqual(game.state.cells[10].value, UInt8(wrong), "the ring never blocks a wrong digit")
        XCTAssertEqual(game.state.mistakes, 2)
        XCTAssertTrue(game.state.isWrong(10))
        XCTAssertTrue(game.displays(highlightErrors: true)[10].isError)
        XCTAssertTrue(game.displays(highlightErrors: true)[37].isError)
        XCTAssertFalse(game.displays(highlightErrors: false)[10].isError, "paper mode: nothing is red")
        XCTAssertFalse(game.displays(highlightErrors: false)[37].isError)
        // Givens are never errors, and the label gains 「错误」 only for a red digit.
        XCTAssertFalse(game.displays(highlightErrors: true)[39].isError)
        L10n.use(language: "zh-Hans")
        defer { L10n.use(language: nil) }
        let shown: CellDisplay = game.displays(highlightErrors: true)[10]
        let label: String = S.cellLabel(row: shown.row, col: shown.col, value: Int(shown.value),
                                        notes: shown.noteDigits, isError: shown.isError)
        XCTAssertTrue(label.contains(S.cellError), label)

        // Replacing it with the right digit counts no further mistake and clears the red.
        session.tapCell(10)
        session.tapBead(solution)
        XCTAssertEqual(game.state.cells[10].value, UInt8(solution))
        XCTAssertEqual(game.state.mistakes, 2)
        XCTAssertFalse(game.displays(highlightErrors: true)[10].isError)
    }

    /// Exhausted digits are disabled for entries and enabled for notes; the last digit completes the game and
    /// shows the completion card's data. Fixture `classic-almost`: only r9c1 (index 72, solution 9) is missing.
    @MainActor
    func testExhaustedDigitsAndCompletion() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-almost")
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.state.cells[72].value, 0)
        XCTAssertEqual(game.state.remaining(of: 1), 0)
        XCTAssertEqual(game.state.remaining(of: 9), 1)
        XCTAssertFalse(VisionRingRules.beadEnabled(remaining: game.state.remaining(of: 1), noteMode: false))
        XCTAssertTrue(VisionRingRules.beadEnabled(remaining: game.state.remaining(of: 1), noteMode: true))

        session.tapCell(72)
        XCTAssertEqual(session.ringCell, 72)
        // Entry mode: the exhausted bead does nothing.
        session.tapBead(1)
        XCTAssertEqual(game.state.cells[72].value, 0)
        XCTAssertEqual(game.state.mistakes, 0)
        XCTAssertEqual(session.ringCell, 72)
        // Note mode: the same bead toggles a mark.
        session.toggleNotes()
        session.tapBead(1)
        XCTAssertEqual(game.state.cells[72].notes, UInt16(1))
        session.tapBead(1)
        XCTAssertEqual(game.state.cells[72].notes, 0)
        session.toggleNotes()
        XCTAssertFalse(game.noteMode)

        // The last digit: completed, the ring closes, the summary is there for the card.
        XCTAssertFalse(game.isCompleted)
        session.tapBead(9)
        XCTAssertTrue(game.isCompleted)
        XCTAssertTrue(game.showsCompletion)
        XCTAssertNil(session.ringCell)
        let summary: CompletionSummary = try XCTUnwrap(game.summary)
        XCTAssertEqual(summary.hints, 1, "the fixture used one hint")
        XCTAssertEqual(summary.mistakes, 0)
        // A finished board takes no more input.
        session.tapCell(72)
        XCTAssertNil(session.ringCell)
        session.undo()
        XCTAssertEqual(game.state.cells[72].value, 9)
    }

    /// The same digit pinched again clears the cell; undo and erase behave as on iOS.
    @MainActor
    func testSameDigitToggleUndoAndErase() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)

        session.tapCell(10)
        session.tapBead(7)
        session.tapCell(10)
        session.tapBead(7)
        XCTAssertEqual(game.state.cells[10].value, 0, "same digit clears")
        session.undo()
        XCTAssertEqual(game.state.cells[10].value, 7, "undo brings the digit back")
        XCTAssertEqual(game.selected, 10)
        session.undo()
        XCTAssertEqual(game.state.cells[10].value, 0)

        // Erase clears a placed digit and is undoable; on an empty cell it does nothing.
        session.tapCell(10)
        session.tapBead(7)
        let depth: Int = game.state.undoStack.count
        session.erase()
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(game.state.undoStack.count, depth + 1)
        session.erase()
        XCTAssertEqual(game.state.undoStack.count, depth + 1, "nothing to erase")
        session.undo()
        XCTAssertEqual(game.state.cells[10].value, 7)
        // Erase never touches a given.
        session.tapCell(39)
        let givenValue: UInt8 = game.state.cells[39].value
        session.erase()
        XCTAssertEqual(game.state.cells[39].value, givenValue)
    }

    /// Placing a digit removes it from the notes of its peers, and undo restores them (acceptance S5).
    @MainActor
    func testPlacingClearsPeerNotesAndUndoRestoresThem() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        // Two empty editable cells of one row, found in the loaded state.
        var pair: (a: Int, b: Int)? = nil
        for row in 4..<9 where pair == nil {
            var empties: [Int] = []
            for col in 0..<9 {
                let i: Int = row * 9 + col
                if game.state.isEditable(i) && game.state.cells[i].value == 0 {
                    empties.append(i)
                }
            }
            if empties.count >= 2 {
                pair = (a: empties[0], b: empties[1])
            }
        }
        let cells: (a: Int, b: Int) = try XCTUnwrap(pair)
        let digit: Int = Int(game.state.puzzle.solution[cells.a])
        let bit: UInt16 = UInt16(1) << UInt16(digit - 1)
        let other: Int = digit == 9 ? 8 : digit + 1
        let otherBit: UInt16 = UInt16(1) << UInt16(other - 1)

        // Pencil `digit` and one more mark into b.
        session.toggleNotes()
        session.tapCell(cells.b)
        session.tapBead(digit)
        session.tapBead(other)
        XCTAssertEqual(game.state.cells[cells.b].notes, bit | otherBit)
        session.toggleNotes()

        // Place `digit` in a: b loses that mark and keeps the other.
        session.tapCell(cells.a)
        session.tapBead(digit)
        XCTAssertEqual(game.state.cells[cells.a].value, UInt8(digit))
        XCTAssertEqual(game.state.cells[cells.b].notes, otherBit)
        // Undo: the entry goes and the mark is back.
        session.undo()
        XCTAssertEqual(game.state.cells[cells.a].value, 0)
        XCTAssertEqual(game.state.cells[cells.b].notes, bit | otherBit)
    }

    /// 「提示」 opens 讲解 (S6, KT decision D-L7, learn-infinite plan v2 §5): on an owned board, 「提示」 closes the ring
    /// and opens 讲解 with the board and the hint count unchanged. From the mistake card one step forward makes cell 10
    /// the Apply target; 「填入」 then fills it with its solution digit, counts the hint, marks the game assisted and
    /// selects the cell. After 讲解 closes, Undo does not take the hint back and the hinted cell never gets a ring.
    @MainActor
    func testHintFillsTheSelectedCell() async throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        // The session reaches its board owner through a weak reference to the store.
        defer { withExtendedLifetime(store) {} }
        _ = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertFalse(game.assisted)
        let hints: Int = game.state.hintsUsed
        let before: GameState = game.state
        session.tapCell(10)
        XCTAssertEqual(session.ringCell, 10)
        session.hint()
        XCTAssertNil(session.ringCell, "a hint closes the ring")
        let explain: ExplainModel = try XCTUnwrap(game.explain, "「提示」 opens 讲解")
        XCTAssertEqual(game.state, before, "opening 讲解 changes no cell")
        XCTAssertEqual(game.state.hintsUsed, hints)
        await awaitExplainTask(session)
        XCTAssertTrue(explain.isMistakeCard)
        XCTAssertNil(game.explainApplyCell)
        session.explainGoForward()
        XCTAssertEqual(game.explainApplyCell, 10)
        session.explainApply()
        XCTAssertEqual(game.state.cells[10].value, game.state.puzzle.solution[10])
        XCTAssertTrue(game.state.cells[10].isHinted)
        XCTAssertEqual(game.state.hintsUsed, hints + 1)
        XCTAssertTrue(game.assisted)
        XCTAssertEqual(game.selected, 10)
        session.closeExplain()
        XCTAssertNil(game.explain)
        session.undo()
        XCTAssertEqual(game.state.cells[10].value, game.state.puzzle.solution[10])
        // A hinted cell never gets a ring.
        session.tapCell(10)
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(game.displays(highlightErrors: true)[10].style, DigitStyle.hinted)
    }

    /// 「错误提示」 off: a full but wrong board raises the 「还有错误」 notice and names no cell (§5.5).
    @MainActor
    func testFullButWrongBoardRaisesTheNotice() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-almost")
        app.settings.setHighlightErrors(false)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.noticeToken, 0)
        // Every digit but 9 is exhausted on this board, so no bead can place a wrong digit yet (the pad rule).
        XCTAssertFalse(VisionRingRules.beadEnabled(remaining: game.state.remaining(of: 1), noteMode: false))
        // Erase one digit the player placed; then that digit and 9 are both available, and swapping them fills
        // the board wrongly.
        var victim: Int? = nil
        for i in 0..<81 where game.state.isEditable(i) && game.state.cells[i].value != 0 && i != 72 {
            victim = i
            break
        }
        let cell: Int = try XCTUnwrap(victim)
        let right: Int = Int(game.state.cells[cell].value)
        session.tapCell(cell)
        session.erase()
        XCTAssertNotEqual(right, 9)
        session.tapCell(72)
        session.tapBead(right)
        XCTAssertEqual(game.noticeToken, 0, "the board is not full yet")
        session.tapCell(cell)
        session.tapBead(9)
        XCTAssertTrue(game.state.isFull)
        XCTAssertFalse(game.isCompleted)
        XCTAssertEqual(game.noticeToken, 1)
        XCTAssertFalse(game.displays(highlightErrors: app.settings.highlightErrors)[72].isError)
        XCTAssertEqual(game.state.mistakes, 2, "counted silently")
    }
}
