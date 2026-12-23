import XCTest
import SudokuCore
@testable import Sudoku

/// Polish P5 (C3): `GameModel.displays` sets `CellDisplay.accentDigit` only on a cell that shows the selected digit as
/// a note. Every other cell keeps 0, so selecting another digit leaves its display equal and the cell is not redrawn.
/// Polish P10 (A14): which digits are underlined with 「不以颜色区分」.
final class CellDisplayTests: XCTestCase {

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    /// Rows 1-2 filled, rows 4-6 carry their candidates as notes, rows 3 and 7-9 have empty cells without notes.
    @MainActor
    private static func makeGame(selected: Int?) -> GameModel {
        let request: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: 3)
        return GameModel(state: UITestFixtures.classicNotesState(), request: request, baseSeed: 0, startedAt: nil,
                         elapsedSeconds: 0, noteMode: false, selected: selected, frozenClock: true, persists: false,
                         assisted: false, app: CellDisplayTests.makeApp())
    }

    private static func hasNote(_ cell: CellState, _ digit: UInt8) -> Bool {
        guard digit >= 1 && digit <= 9 else { return false }
        return cell.value == 0 && cell.notes & (UInt16(1) << UInt16(digit - 1)) != 0
    }

    /// A filled cell whose digit is a note somewhere and is missing from the notes of another noted cell.
    @MainActor
    private static func digitCell(_ game: GameModel) -> Int? {
        let cells: [CellState] = game.state.cells
        for i in 0..<cells.count where cells[i].value != 0 {
            let digit: UInt8 = cells[i].value
            let with: Bool = cells.contains { (c: CellState) -> Bool in hasNote(c, digit) }
            let without: Bool = cells.contains { (c: CellState) -> Bool in
                c.value == 0 && c.notes != 0 && !hasNote(c, digit)
            }
            if with && without { return i }
        }
        return nil
    }

    @MainActor
    func testAccentDigitOnlyOnCellsWithThatNote() throws {
        let game: GameModel = CellDisplayTests.makeGame(selected: nil)
        let pick: Int = try XCTUnwrap(CellDisplayTests.digitCell(game), "the fixture has no usable digit")
        game.select(pick)
        XCTAssertEqual(game.selected, pick)
        let cells: [CellState] = game.state.cells
        let digit: UInt8 = cells[pick].value
        let shown: [CellDisplay] = game.displays(highlightErrors: true)
        XCTAssertEqual(shown.count, 81)

        var accented: Int = 0
        var emptyWithout: Int = 0
        var otherNotes: Int = 0
        var filled: Int = 0
        for i in 0..<81 {
            let cell: CellState = cells[i]
            let label: String = "cell " + String(i)
            if CellDisplayTests.hasNote(cell, digit) {
                XCTAssertEqual(shown[i].accentDigit, digit, label)
                accented += 1
            } else {
                XCTAssertEqual(shown[i].accentDigit, 0, label)
                if cell.value != 0 {
                    filled += 1
                } else if cell.notes == 0 {
                    emptyWithout += 1
                } else {
                    otherNotes += 1
                }
            }
            // Nothing else about the display depends on the change.
            XCTAssertEqual(shown[i].notes, cell.notes, label)
            XCTAssertEqual(shown[i].value, cell.value, label)
        }
        // The fixture covers all four kinds of cell.
        XCTAssertGreaterThan(accented, 0)
        XCTAssertGreaterThan(emptyWithout, 0)
        XCTAssertGreaterThan(otherNotes, 0)
        XCTAssertGreaterThan(filled, 0)
        XCTAssertEqual(shown[pick].accentDigit, 0, "the selected, filled cell itself")
        // The same-digit fill of filled cells is not the accent's job and stays.
        XCTAssertTrue(shown.contains { (d: CellDisplay) -> Bool in d.fill == CellFill.sameDigit })
    }

    /// 「不以颜色区分」 underlines exactly the digits that are red: none while 错误提示 is off, and none without the
    /// system setting.
    @MainActor
    func testOnlyWrongDigitsAreUnderlinedWithoutColor() throws {
        let game: GameModel = CellDisplayTests.makeGame(selected: nil)
        let empty: Int = try XCTUnwrap(game.state.cells.firstIndex { (c: CellState) -> Bool in c.value == 0 })
        let right: Int = Int(game.state.puzzle.solution[empty])
        game.select(empty)
        game.input(digit: right % 9 + 1)
        for highlight in [true, false] {
            for display in game.displays(highlightErrors: highlight) {
                let label: String = "cell " + String(display.index) + ", 错误提示 " + String(highlight)
                XCTAssertEqual(CellView.underlines(display, differentiate: true), highlight && display.index == empty,
                               label)
                XCTAssertFalse(CellView.underlines(display, differentiate: false), label)
            }
        }
    }

    /// No selection, or an empty selected cell: no digit is selected, so no cell is accented.
    @MainActor
    func testNoAccentWithoutASelectedDigit() throws {
        let game: GameModel = CellDisplayTests.makeGame(selected: nil)
        for display in game.displays(highlightErrors: true) {
            XCTAssertEqual(display.accentDigit, 0)
        }
        let empty: Int = try XCTUnwrap(game.state.cells.firstIndex { (c: CellState) -> Bool in
            c.value == 0 && c.notes != 0
        })
        game.select(empty)
        for display in game.displays(highlightErrors: true) {
            XCTAssertEqual(display.accentDigit, 0)
        }
    }

    /// Selecting another digit changes only the displays of cells that hold a note of the old or the new digit
    /// (and cells whose fill changes): an empty cell with neither note and no fill change stays equal.
    @MainActor
    func testChangingTheDigitLeavesUnrelatedNoteCellsEqual() throws {
        let game: GameModel = CellDisplayTests.makeGame(selected: nil)
        let cells: [CellState] = game.state.cells
        let first: Int = try XCTUnwrap(CellDisplayTests.digitCell(game))
        let a: UInt8 = cells[first].value
        game.select(first)
        let before: [CellDisplay] = game.displays(highlightErrors: true)
        let second: Int = try XCTUnwrap((0..<81).first { (i: Int) -> Bool in
            cells[i].value != 0 && cells[i].value != a
        })
        let b: UInt8 = cells[second].value
        game.select(second)
        let after: [CellDisplay] = game.displays(highlightErrors: true)
        for i in 0..<81 where cells[i].value == 0 && cells[i].notes != 0 {
            let touched: Bool = CellDisplayTests.hasNote(cells[i], a) || CellDisplayTests.hasNote(cells[i], b)
            if !touched && before[i].fill == after[i].fill {
                XCTAssertEqual(before[i], after[i], "cell " + String(i))
            }
        }
    }
}
