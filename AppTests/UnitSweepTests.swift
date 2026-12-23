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
        XCTAssertTrue(game.unitSweeps.isEmpty)
        XCTAssertEqual(game.unitSweepSerial, 0)
        game.select(10)
        let tick: Int = game.inputTick

        // A digit already in the row: the row is full with a repeat, no sweep.
        game.input(digit: 1)
        XCTAssertEqual(game.state.cells[10].value, 1)
        XCTAssertTrue(game.unitSweeps.isEmpty)
        XCTAssertEqual(game.unitSweepSerial, 0)
        // Toggled off again.
        game.input(digit: 1)
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertTrue(game.unitSweeps.isEmpty)

        let before: Date = Date()
        game.input(digit: 7)
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweeps.first)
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
        XCTAssertEqual(game.unitSweeps, [sweep])

        // Placed again before expiry: both sweeps stay active until their own deadlines.
        game.input(digit: 7)
        XCTAssertEqual(game.unitSweepSerial, 2)
        XCTAssertEqual(game.unitSweeps.map(\.serial), [1, 2])
        game.endUnitSweep(sweep)
        XCTAssertEqual(game.unitSweeps.map(\.serial), [2])

        // 「重新开始」 clears the other sweep; the serial never goes back.
        game.restart()
        XCTAssertTrue(game.unitSweeps.isEmpty)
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
        XCTAssertTrue(game.unitSweeps.isEmpty)
        XCTAssertEqual(game.unitSweepSerial, 0)
    }

    @MainActor
    func testExplainFillRaisesTheSweep() async throws {
        let app: AppModel = UnitSweepTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        game.openExplain()
        let explain: ExplainModel = try XCTUnwrap(game.explain)
        await explain.load()
        XCTAssertEqual(game.explainApplyCell, 10)
        let tick: Int = game.inputTick

        game.applyExplainedStep()

        XCTAssertEqual(game.state.cells[10].value, 7)
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertNotNil(game.explain)
        XCTAssertEqual(game.inputTick, tick)
        XCTAssertEqual(game.unitSweepSerial, 1)
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweeps.first)
        XCTAssertEqual(sweep, UnitSweep.make(serial: 1, units: [1, 18], start: sweep.start))
    }

    @MainActor
    func testLastDigitRaisesSweepAndCompletesGame() throws {
        let app: AppModel = UnitSweepTests.makeApp()
        let game: GameModel = UITestFixtures.classicAlmost(app: app)
        // r9c1 (index 72, solution 9) is the only empty cell.
        game.select(72)
        game.input(digit: 9)
        XCTAssertTrue(game.isCompleted)
        XCTAssertTrue(game.showsCompletion)
        XCTAssertEqual(game.completionTick, 1)
        XCTAssertEqual(game.unitSweepSerial, 1)
        let sweep: UnitSweep = try XCTUnwrap(game.unitSweeps.first)
        XCTAssertEqual(sweep, UnitSweep.make(serial: 1, units: [8, 9, 24], start: sweep.start))
    }

    /// Follow-up F1: a tap during the final sweep ends it (`VictoryHost`); a sweep during play is never cut short.
    @MainActor
    func testSkipEndsOnlyTheFinalSweep() {
        let app: AppModel = UnitSweepTests.makeApp()
        let playing: GameModel = UITestFixtures.classicIdle(app: app)
        playing.select(10)
        playing.input(digit: 7)
        XCTAssertEqual(playing.unitSweeps.count, 1)
        playing.skipUnitSweeps()
        XCTAssertEqual(playing.unitSweeps.count, 1, "the game is not completed")

        let game: GameModel = UITestFixtures.classicAlmost(app: app)
        game.select(72)
        game.input(digit: 9)
        XCTAssertTrue(game.isCompleted)
        XCTAssertEqual(game.unitSweeps.count, 1)
        game.skipUnitSweeps()
        XCTAssertTrue(game.unitSweeps.isEmpty)
        XCTAssertEqual(game.unitSweepSerial, 1, "the serial (the haptic key) is untouched")
        XCTAssertTrue(game.showsCompletion)
        game.skipUnitSweeps()
        XCTAssertTrue(game.unitSweeps.isEmpty)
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

    func testVictoryPresentationWithFinalSweep() {
        var config = UITestConfig()
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: true, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .waitingForSweep)
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: false, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .animated)
        config.isUITest = true
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: true, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .settled)
        config.motion = true
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: true, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .waitingForSweep)
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: true, reduceMotion: true,
                                                voiceOverEnabled: false, config: config), .settled)
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: true, reduceMotion: false,
                                                voiceOverEnabled: true, config: config), .settled)
    }

    /// Follow-up F1: a tap during the final sweep gives the settled screen, during the sweep and after it has gone
    /// (the choreography must not start late).
    func testVictoryPresentationAfterSkippedSweep() {
        var config = UITestConfig()
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: true, sweepSkipped: false, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .waitingForSweep)
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: true, sweepSkipped: true, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .settled)
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: false, sweepSkipped: true, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .settled)
        config.isUITest = true
        config.motion = true
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: false, sweepSkipped: true, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .settled)
        XCTAssertEqual(VictoryPresentation.make(hasActiveSweep: false, sweepSkipped: false, reduceMotion: false,
                                                voiceOverEnabled: false, config: config), .animated)
    }

    func testHapticKind() {
        let base = GameHapticKey(inputTick: 4, sweepSerial: 1, noticeToken: 0)
        XCTAssertNil(GameHapticKind.make(old: base, new: base))
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 5, sweepSerial: 1, noticeToken: 0)),
                       GameHapticKind.selection)
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 5, sweepSerial: 2, noticeToken: 0)),
                       GameHapticKind.unitComplete, "one haptic for the entry, not two")
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 4, sweepSerial: 2, noticeToken: 0)),
                       GameHapticKind.unitComplete, "an explain fill plays the soft impact without an entry tick")
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 5, sweepSerial: 1, noticeToken: 1)),
                       GameHapticKind.warning)
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 5, sweepSerial: 2, noticeToken: 1)),
                       GameHapticKind.warning, "a warning takes priority when the same tap also completes a unit")

        // Polish P11 (B13): the actions have a counter of their own and the same selection tick.
        var action: GameHapticKey = base
        action.actionTick = 1
        XCTAssertEqual(GameHapticKind.make(old: base, new: action), GameHapticKind.selection)
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 4, sweepSerial: 2, noticeToken: 0,
                                                                         actionTick: 1)),
                       GameHapticKind.unitComplete, "a batch that finishes units is one haptic")
        XCTAssertEqual(GameHapticKind.make(old: base, new: GameHapticKey(inputTick: 4, sweepSerial: 2, noticeToken: 1,
                                                                         actionTick: 1)),
                       GameHapticKind.warning)
    }

    // MARK: - One haptic per action and per batch (polish P11, B13)

    /// What the haptics carrier sees of `game`.
    @MainActor
    private static func key(_ game: GameModel) -> GameHapticKey {
        return GameHapticKey(inputTick: game.inputTick, sweepSerial: game.unitSweepSerial,
                             noticeToken: game.noticeToken, actionTick: game.actionTick)
    }

    /// `action` raises `actionTick` by one, whatever it changes, leaves `inputTick` alone, and plays `kind`.
    @MainActor
    private func assertOneTick(_ game: GameModel, _ what: String, plays kind: GameHapticKind = GameHapticKind.selection,
                               file: StaticString = #filePath, line: UInt = #line, _ action: () -> Void) {
        let before: GameHapticKey = UnitSweepTests.key(game)
        action()
        let after: GameHapticKey = UnitSweepTests.key(game)
        XCTAssertEqual(after.actionTick, before.actionTick &+ 1, what, file: file, line: line)
        XCTAssertEqual(after.inputTick, before.inputTick, what, file: file, line: line)
        XCTAssertEqual(GameHapticKind.make(old: before, new: after), kind, what, file: file, line: line)
    }

    /// `action` plays nothing.
    @MainActor
    private func assertSilent(_ game: GameModel, _ what: String, file: StaticString = #filePath, line: UInt = #line,
                              _ action: () -> Void) {
        let before: GameHapticKey = UnitSweepTests.key(game)
        action()
        XCTAssertEqual(UnitSweepTests.key(game), before, what, file: file, line: line)
    }

    /// 撤销, 笔记, 自动笔记 and 填入 in Classic. 「自动笔记」 writes many cells, and its undo clears them: one tick each.
    @MainActor
    func testClassicActionsTickOnce() async throws {
        let game: GameModel = UITestFixtures.classicIdle(app: UnitSweepTests.makeApp())
        assertSilent(game, "nothing to undo") { game.undo() }
        assertOneTick(game, "笔记 on") { game.toggleNotes() }
        assertOneTick(game, "笔记 off") { game.toggleNotes() }
        assertOneTick(game, "自动笔记") { game.autoNotes(motion: true) }
        XCTAssertGreaterThan(try XCTUnwrap(game.state.undoStack.last).changes.count, 1, "a batch")
        assertSilent(game, "自动笔记 with nothing to add") { game.autoNotes(motion: true) }
        assertOneTick(game, "undo of the batch") { game.undo() }
        assertSilent(game, "连点 is for Minefield") { game.toggleLatch() }

        // A digit is an entry, not an action. A wrong one feels like any other.
        game.select(10)
        let before: GameHapticKey = UnitSweepTests.key(game)
        game.input(digit: 1)
        XCTAssertTrue(game.state.isWrong(10))
        XCTAssertEqual(game.actionTick, before.actionTick)
        XCTAssertEqual(GameHapticKind.make(old: before, new: UnitSweepTests.key(game)), GameHapticKind.selection)
        assertOneTick(game, "撤销") { game.undo() }

        // 填入 finishes row 2 and box 1: the soft impact, alone.
        game.openExplain()
        await game.explain?.load()
        XCTAssertEqual(game.explainApplyCell, 10)
        assertOneTick(game, "填入", plays: GameHapticKind.unitComplete) { game.applyExplainedStep() }
    }

    /// 连点, 自动标安全 and its undo in Minefield. The batch resolves units, so it plays the soft impact, once.
    @MainActor
    func testMinefieldActionsTickOnce() async throws {
        let game: GameModel = UITestFixtures.mineProgress(app: UnitSweepTests.makeApp())
        assertOneTick(game, "连点 on") { game.toggleLatch() }
        assertOneTick(game, "连点 off") { game.toggleLatch() }
        assertSilent(game, "there are no notes") { game.toggleNotes() }
        XCTAssertTrue(game.canAutoSafe)
        let sweeps: Int = game.unitSweepSerial
        assertOneTick(game, "自动标安全", plays: GameHapticKind.unitComplete) { game.autoMarkSafe(motion: true) }
        XCTAssertEqual(game.unitSweepSerial, sweeps &+ 1)
        assertOneTick(game, "undo of the batch") { game.undo() }

        game.openExplain()
        await game.mineExplain?.load()
        XCTAssertFalse(game.mineExplainApplyCells.isEmpty)
        let before: GameHapticKey = UnitSweepTests.key(game)
        game.applyMineExplainedStep()
        XCTAssertEqual(game.actionTick, before.actionTick &+ 1, "填入")
        XCTAssertEqual(game.inputTick, before.inputTick)
        assertSilent(game, "closing 讲解") { game.closeExplain() }
    }
}
