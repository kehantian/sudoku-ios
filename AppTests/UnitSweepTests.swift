import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Improvement plan slice I2 (A1-2): the unit sweep's model token, its timing, its three display modes and its
/// haptic. Hermetic `AppModel`, UI fixtures.
final class UnitSweepTests: XCTestCase {

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    // MARK: - Model token

    /// `classic-idle`: rows 1-4 are filled except r2c2 (index 10, solution 7), so the 7 finishes row 2 and box 1.
    @MainActor
    func testPlacementThatFinishesUnitsRaisesTheSweep() throws {
        let app: AppModel = UnitSweepTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertNil(game.unitSweep)
        XCTAssertEqual(game.unitSweepSerial, 0)
        game.select(10)
        let tick: Int = game.inputTick

        // A digit already in the row: the row is full with a repeat, no sweep.
        game.input(digit: 1)
        XCTAssertEqual(game.state.cells[10].value, 1)
        XCTAssertNil(game.unitSweep)
        XCTAssertEqual(game.unitSweepSerial, 0)
        // Toggled off again.
        game.input(digit: 1)
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertNil(game.unitSweep)

        let before: Date = Date()
        game.input(digit: 7)
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweep)
        XCTAssertEqual(game.unitSweepSerial, 1)
        XCTAssertEqual(sweep.serial, 1)
        XCTAssertEqual(sweep.cells, [0, 1, 2, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20])
        XCTAssertEqual(sweep.cells.count, sweep.steps.count)
        XCTAssertGreaterThanOrEqual(sweep.start.timeIntervalSince(before), 0)
        XCTAssertEqual(game.inputTick, tick &+ 3, "the entry count keeps its meaning")
        XCTAssertFalse(game.isCompleted)

        // Undo, erase and notes never raise one, and the old token stays as it was.
        game.undo()
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(game.unitSweepSerial, 1)
        game.toggleNotes()
        game.input(digit: 7)
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(game.unitSweepSerial, 1)
        game.toggleNotes()
        game.erase()
        XCTAssertEqual(game.unitSweepSerial, 1)
        XCTAssertEqual(game.unitSweep, sweep)

        // Placed again: a new sweep with the next serial.
        game.input(digit: 7)
        XCTAssertEqual(game.unitSweepSerial, 2)
        XCTAssertEqual(game.unitSweep?.serial, 2)

        // 「重新开始」 clears the token; the serial never goes back.
        game.restart()
        XCTAssertNil(game.unitSweep)
        XCTAssertEqual(game.unitSweepSerial, 2)
    }

    /// A placement that finishes no unit raises nothing.
    @MainActor
    func testPlacementThatFinishesNothing() {
        let app: AppModel = UnitSweepTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        // r5c1 (index 36) is empty; rows 5-9 hold only givens.
        game.select(36)
        XCTAssertEqual(game.state.cells[36].value, 0)
        game.input(digit: Int(game.state.puzzle.solution[36]))
        XCTAssertNotEqual(game.state.cells[36].value, 0)
        XCTAssertNil(game.unitSweep)
        XCTAssertEqual(game.unitSweepSerial, 0)
    }

    /// The digit that finishes the game raises no sweep: the victory screen owns that moment.
    @MainActor
    func testLastDigitRaisesNoSweep() {
        let app: AppModel = UnitSweepTests.makeApp()
        let game: GameModel = UITestFixtures.classicAlmost(app: app)
        // r9c1 (index 72, solution 9) is the only empty cell.
        game.select(72)
        game.input(digit: 9)
        XCTAssertTrue(game.isCompleted)
        XCTAssertNil(game.unitSweep)
        XCTAssertEqual(game.unitSweepSerial, 0)
    }

    // MARK: - The wave

    func testMakeOrdersTheCells() {
        let start: Date = Date(timeIntervalSince1970: 1000)
        let row: UnitSweep = UnitSweep.make(serial: 3, units: [1], start: start)
        XCTAssertEqual(row.serial, 3)
        XCTAssertEqual(row.cells, [9, 10, 11, 12, 13, 14, 15, 16, 17])
        XCTAssertEqual(row.steps, [0, 1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(row.start, start)
        let column: UnitSweep = UnitSweep.make(serial: 1, units: [9], start: start)
        XCTAssertEqual(column.cells, [0, 9, 18, 27, 36, 45, 54, 63, 72])
        XCTAssertEqual(column.steps, [0, 1, 2, 3, 4, 5, 6, 7, 8])
        let box: UnitSweep = UnitSweep.make(serial: 1, units: [18], start: start)
        XCTAssertEqual(box.cells, [0, 1, 2, 9, 10, 11, 18, 19, 20])
        XCTAssertEqual(box.steps, [0, 1, 2, 3, 4, 5, 6, 7, 8])
        // Row 2 and box 1 share r2c1...r2c3: each cell once, with the earlier place.
        let both: UnitSweep = UnitSweep.make(serial: 1, units: [1, 18], start: start)
        XCTAssertEqual(both.cells, [0, 1, 2, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20])
        XCTAssertEqual(both.steps, [0, 1, 2, 0, 1, 2, 3, 4, 5, 6, 7, 8, 6, 7, 8])
        // Unknown units are ignored.
        XCTAssertEqual(UnitSweep.make(serial: 1, units: [-1, 27], start: start).cells, [])
    }

    func testLevelTimeline() {
        XCTAssertEqual(UnitSweepMotion.total, 0.45, accuracy: 1e-9)
        XCTAssertEqual(UnitSweepMotion.stagger, 0.025, accuracy: 1e-9)
        // Travel: nothing before a cell's turn, the peak in the middle of it, nothing after.
        XCTAssertEqual(UnitSweepMotion.level(elapsed: 0, step: 0, uniform: false), 0)
        XCTAssertEqual(UnitSweepMotion.level(elapsed: -1, step: 0, uniform: false), 0)
        XCTAssertEqual(UnitSweepMotion.level(elapsed: 0.125, step: 0, uniform: false), UnitSweepMotion.peak,
                       accuracy: 1e-9)
        XCTAssertEqual(UnitSweepMotion.level(elapsed: 0.25, step: 0, uniform: false), 0, accuracy: 1e-9)
        XCTAssertEqual(UnitSweepMotion.level(elapsed: 0.19, step: 8, uniform: false), 0, "the last cell waits 0.2 s")
        XCTAssertEqual(UnitSweepMotion.level(elapsed: 0.325, step: 8, uniform: false), UnitSweepMotion.peak,
                       accuracy: 1e-9)
        XCTAssertGreaterThan(UnitSweepMotion.level(elapsed: 0.44, step: 8, uniform: false), 0)
        for step in 0...8 {
            XCTAssertEqual(UnitSweepMotion.level(elapsed: UnitSweepMotion.total, step: step, uniform: false), 0,
                           accuracy: 1e-9)
            XCTAssertEqual(UnitSweepMotion.level(elapsed: UnitSweepMotion.total, step: step, uniform: true), 0,
                           accuracy: 1e-9)
        }
        // Reduce Motion: every cell the same at every moment.
        var t: Double = 0.01
        while t < UnitSweepMotion.total {
            let first: Double = UnitSweepMotion.level(elapsed: t, step: 0, uniform: true)
            XCTAssertGreaterThan(first, 0)
            XCTAssertLessThanOrEqual(first, UnitSweepMotion.peak)
            for step in 1...8 {
                XCTAssertEqual(UnitSweepMotion.level(elapsed: t, step: step, uniform: true), first)
            }
            t += 0.02
        }
        // The layer's remaining time.
        let start: Date = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(UnitSweepMotion.remaining(start: start, now: start), UnitSweepMotion.total, accuracy: 1e-9)
        XCTAssertLessThan(UnitSweepMotion.remaining(start: start, now: start.addingTimeInterval(1)), 0)
    }

    // MARK: - Modes and haptic

    @MainActor
    func testModes() {
        var config = UITestConfig()
        XCTAssertEqual(UnitSweepMode.make(reduceMotion: false, config: config), UnitSweepMode.travel)
        XCTAssertEqual(UnitSweepMode.make(reduceMotion: true, config: config), UnitSweepMode.fade)
        config.isUITest = true
        XCTAssertEqual(UnitSweepMode.make(reduceMotion: false, config: config), UnitSweepMode.off,
                       "UI tests without -uitest-motion 1 show nothing")
        XCTAssertEqual(UnitSweepMode.make(reduceMotion: true, config: config), UnitSweepMode.off)
        config.motion = true
        XCTAssertEqual(UnitSweepMode.make(reduceMotion: false, config: config), UnitSweepMode.travel)
        XCTAssertEqual(UnitSweepMode.make(reduceMotion: true, config: config), UnitSweepMode.fade)
    }

    func testHapticKind() {
        let base = GameHapticKey(inputTick: 4, sweepSerial: 1)
        XCTAssertNil(GameHapticKind.make(old: base, new: base))
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 5, sweepSerial: 1)),
                       GameHapticKind.selection)
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 5, sweepSerial: 2)),
                       GameHapticKind.unitComplete, "one haptic for the entry, not two")
    }
}
