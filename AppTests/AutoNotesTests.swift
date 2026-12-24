import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Improvement plan slice I3: A2-1 (note mode on the number-pad keys) and A4-1 (⋯ → 「自动笔记」, K12: not help, so the
/// sticky `assisted` flag, the hint count and the mistakes are untouched). Hermetic `AppModel`, UI fixtures.
final class AutoNotesTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        config.idleHintSeconds = 3
        return AppModel(config: config)
    }

    // MARK: - A4-1 自动笔记

    /// One undo entry with every empty cell's candidates; `assisted`, hints, mistakes, selection and note mode stay;
    /// undo restores the board and selects the cell that was selected.
    @MainActor
    func testAutoNotesFillsCandidatesAndIsNotHelp() {
        let app: AppModel = AutoNotesTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        // r5c1 (index 36) is an empty cell of the fixture.
        game.select(36)
        XCTAssertEqual(game.state.cells[36].value, 0)
        XCTAssertTrue(game.canAutoNote)
        XCTAssertFalse(game.canUndo)
        let before: GameState = game.state
        let serial: Int = game.idleSerial

        game.autoNotes()

        XCTAssertGreaterThan(game.idleSerial, serial, "auto notes is activity")
        XCTAssertFalse(game.assisted, "auto notes is not help (K12)")
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertEqual(game.state.mistakes, before.mistakes)
        XCTAssertEqual(game.selected, 36)
        XCTAssertFalse(game.noteMode)
        XCTAssertFalse(game.isCompleted)
        XCTAssertEqual(game.state.undoStack.count, 1, "one undo entry")
        XCTAssertEqual(game.state.undoStack.last?.changes.first?.index, 36, "the selected cell is the primary cell")
        var empty: Int = 0
        for i in 0..<81 {
            XCTAssertEqual(game.state.cells[i].value, before.cells[i].value, "value of cell \(i)")
            if game.state.cells[i].value == 0 {
                empty += 1
                XCTAssertEqual(game.state.cells[i].notes, game.state.candidates(at: i), "notes of cell \(i)")
            } else {
                XCTAssertEqual(game.state.cells[i].notes, 0)
            }
        }
        XCTAssertGreaterThan(empty, 1)
        XCTAssertEqual(game.state.undoStack.last?.changes.count, empty)
        XCTAssertEqual(game.selectedNotes, game.state.candidates(at: 36))

        // A second tap changes nothing and adds no undo entry, but is activity.
        let again: Int = game.idleSerial
        game.autoNotes()
        XCTAssertGreaterThan(game.idleSerial, again)
        XCTAssertEqual(game.state.undoStack.count, 1)

        game.select(10)
        XCTAssertTrue(game.canUndo)
        game.undo()
        XCTAssertEqual(game.state, before, "one undo restores every note")
        XCTAssertEqual(game.selected, 36, "undo selects the cell that was selected")
        XCTAssertFalse(game.assisted)
    }

    /// The fixture's own notes (rows 4-6) are replaced by the candidates; the rest of the board is filled in too.
    @MainActor
    func testAutoNotesKeepsNoteModeAndReplacesNotes() {
        let app: AppModel = AutoNotesTests.makeApp()
        let game: GameModel = UITestFixtures.classicNotes(app: app)
        XCTAssertTrue(game.noteMode)
        XCTAssertEqual(game.selected, 40)
        // The player pencils a digit that is no candidate (r5c5, 1: column 5 has a 1).
        game.input(digit: 1)
        XCTAssertTrue(game.isNotedInSelection(1))
        XCTAssertEqual(game.state.candidates(at: 40) & 1, 0)
        game.autoNotes()
        XCTAssertTrue(game.noteMode)
        XCTAssertFalse(game.isNotedInSelection(1), "the notes are the candidates again")
        XCTAssertEqual(game.selectedNotes, game.state.candidates(at: 40))
        XCTAssertEqual(game.state.undoStack.count, 2)
        XCTAssertFalse(game.assisted)
        game.undo()
        XCTAssertTrue(game.isNotedInSelection(1), "undo brings the player's own mark back")
        XCTAssertEqual(game.selected, 40)
    }

    /// Killer: the cage rule is applied, and nothing counts as help.
    @MainActor
    func testAutoNotesKiller() {
        let app: AppModel = AutoNotesTests.makeApp()
        let game: GameModel = UITestFixtures.killerProgress(app: app)
        game.autoNotes()
        XCTAssertFalse(game.assisted)
        XCTAssertEqual(game.state.hintsUsed, 0)
        for i in 0..<81 where game.state.cells[i].value == 0 {
            XCTAssertEqual(game.state.cells[i].notes, game.state.candidates(at: i), "notes of cell \(i)")
        }
    }

    /// Explain mode shows its own board: 「自动笔记」 is closed there (and still activity). After ✕ it works again.
    @MainActor
    func testAutoNotesClosedInExplainMode() {
        let app: AppModel = AutoNotesTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        game.openExplain()
        XCTAssertNotNil(game.explain)
        XCTAssertFalse(game.canAutoNote)
        let before: GameState = game.state
        let serial: Int = game.idleSerial
        game.autoNotes()
        XCTAssertGreaterThan(game.idleSerial, serial)
        XCTAssertEqual(game.state, before)
        game.closeExplain()
        XCTAssertTrue(game.canAutoNote)
        game.autoNotes()
        XCTAssertEqual(game.state.undoStack.count, 1)
    }

    /// A finished game: nothing happens.
    @MainActor
    func testAutoNotesClosedAfterCompletion() {
        let app: AppModel = AutoNotesTests.makeApp()
        let game: GameModel = UITestFixtures.classicAlmost(app: app)
        game.select(72)
        game.input(digit: 9)
        XCTAssertTrue(game.isCompleted)
        XCTAssertFalse(game.canAutoNote)
        let before: GameState = game.state
        game.autoNotes()
        XCTAssertEqual(game.state, before)
    }

    // MARK: - A2-1 note mode on the keys

    @MainActor
    func testSelectedNotes() {
        let app: AppModel = AutoNotesTests.makeApp()
        let game: GameModel = UITestFixtures.classicNotes(app: app)
        // r5c5 (index 40) is selected and carries its candidates as notes.
        let mask: UInt16 = game.state.cells[40].notes
        XCTAssertNotEqual(mask, 0)
        XCTAssertEqual(game.selectedNotes, mask)
        for digit in 1...9 {
            XCTAssertEqual(game.isNotedInSelection(digit), mask & (UInt16(1) << UInt16(digit - 1)) != 0, "digit \(digit)")
        }
        XCTAssertFalse(game.isNotedInSelection(0))
        XCTAssertFalse(game.isNotedInSelection(10))
        // A cell that shows a digit (r5c4, a given 6) has no notes to show.
        game.select(39)
        XCTAssertEqual(game.selectedNotes, 0)
        // A digit placed over the notes clears them.
        game.select(40)
        game.toggleNotes()
        game.input(digit: 7)
        XCTAssertEqual(game.state.cells[40].value, 7)
        XCTAssertEqual(game.selectedNotes, 0)
        // No selection.
        game.restart()
        XCTAssertNil(game.selected)
        XCTAssertEqual(game.selectedNotes, 0)
    }

    func testPadKeyLook() {
        XCTAssertEqual(PadKeyLook.make(noteMode: false, noted: false), PadKeyLook.digit)
        XCTAssertEqual(PadKeyLook.make(noteMode: false, noted: true), PadKeyLook.digit,
                       "notes of the selected cell do not tint the keys while 笔记 is off")
        XCTAssertEqual(PadKeyLook.make(noteMode: true, noted: false), PadKeyLook.pencil)
        XCTAssertEqual(PadKeyLook.make(noteMode: true, noted: true), PadKeyLook.noted)
        XCTAssertEqual(PadKeyLook.digit.digitScale, 1)
        XCTAssertLessThan(PadKeyLook.pencil.digitScale, 1)
        XCTAssertEqual(PadKeyLook.noted.digitScale, PadKeyLook.pencil.digitScale)
    }

    /// The menu item in every language (catalog values).
    @MainActor
    func testMenuTitle() {
        let rows: [(String, String)] = [("zh-Hans", "自动笔记"), ("zh-Hant", "自動筆記"), ("en", "Auto Notes"),
                                        ("de", "Automatische Notizen"), ("fr", "Notes automatiques")]
        for (language, title) in rows {
            L10n.use(language: language)
            XCTAssertEqual(S.autoNotes, title, language)
        }
    }
}
