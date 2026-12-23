import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Polish P8 (B7): the diagonal wave of 「自动标安全」 and 「自动笔记」. Its delays, and which moves have one: the two batch
/// actions with motion on, and never an undo or a move by hand. The sweep after the wave is in `MineAutoSafeTests`.
final class BoardCascadeTests: XCTestCase {

    // MARK: - Delays

    func testFullBoardTakesTheWholeLimit() throws {
        let wave: BoardCascade = try XCTUnwrap(BoardCascade(cells: Array(0..<81)))
        XCTAssertEqual(BoardCascade.limit, 0.24)
        XCTAssertEqual(wave.length, 0.24)
        XCTAssertEqual(wave.delay(of: 0), 0, "r1c1 is first")
        XCTAssertEqual(wave.delay(of: 80), 0.24, "r9c9 is last")
        XCTAssertEqual(try XCTUnwrap(wave.delay(of: 40)), 0.12, accuracy: 1e-9)
        for cell in 0..<81 {
            let delay: Double = try XCTUnwrap(wave.delay(of: cell))
            XCTAssertGreaterThanOrEqual(delay, 0, "cell \(cell)")
            XCTAssertLessThanOrEqual(delay, 0.24, "cell \(cell)")
            // One step per diagonal, right and down.
            if cell % 9 < 8 {
                XCTAssertEqual(try XCTUnwrap(wave.delay(of: cell + 1)) - delay, 0.015, accuracy: 1e-9)
            }
            if cell < 72 {
                XCTAssertEqual(try XCTUnwrap(wave.delay(of: cell + 9)) - delay, 0.015, accuracy: 1e-9)
            }
        }
    }

    /// The order comes from the places alone: the selected cell, which leads the undo entry, does not lead the wave.
    func testSameOrderEveryTime() throws {
        let cells: [Int] = [37, 18, 19, 21, 23, 36, 44, 46, 54, 55, 62, 71, 79]
        let wave: BoardCascade = try XCTUnwrap(BoardCascade(cells: cells))
        XCTAssertEqual(BoardCascade(cells: cells), wave)
        XCTAssertEqual(BoardCascade(cells: cells.sorted()), wave)
        XCTAssertEqual(BoardCascade(cells: cells.reversed()), wave)
        XCTAssertEqual(wave.delay(of: 18), 0, "r3c1 is on the first diagonal of the batch")
        XCTAssertGreaterThan(try XCTUnwrap(wave.delay(of: 37)), 0)
        XCTAssertEqual(wave.delay(of: 46), wave.delay(of: 54), "r6c2 and r7c1 are on one diagonal")
        XCTAssertNil(wave.delay(of: 38), "r5c3 is not in the batch")
    }

    /// No pause before a batch that begins further down: its first diagonal starts at 0, at the same pace.
    func testStartsWithTheFirstChangedDiagonal() throws {
        let low: BoardCascade = try XCTUnwrap(BoardCascade(cells: [80, 70, 60]))
        XCTAssertEqual(low.delay(of: 60), 0)
        XCTAssertEqual(try XCTUnwrap(low.delay(of: 70)), 0.03, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(low.delay(of: 80)), 0.06, accuracy: 1e-9)
        XCTAssertEqual(low.length, 0.06, accuracy: 1e-9)
        XCTAssertNil(low.delay(of: 0))

        let one: BoardCascade = try XCTUnwrap(BoardCascade(cells: [44]))
        XCTAssertEqual(one.delay(of: 44), 0)
        XCTAssertEqual(one.length, 0)
        XCTAssertNil(BoardCascade(cells: []))
        XCTAssertNil(BoardCascade(cells: [-1, 81]))
    }

    // MARK: - Which moves have a wave

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    private static func waiting(_ wave: BoardCascade?) -> [Int] {
        return (0..<81).filter { (i: Int) -> Bool in wave?.delay(of: i) != nil }
    }

    @MainActor
    func testAutoNotesHaveAWaveOverTheCellsTheyChange() {
        let app: AppModel = BoardCascadeTests.makeApp()
        for game in [UITestFixtures.classicIdle(app: app), UITestFixtures.killerProgress(app: app)] {
            XCTAssertNil(game.cascade)
            let before: GameState = game.state
            game.autoNotes(motion: true)
            let changed: [Int] = (0..<81).filter { (i: Int) -> Bool in
                game.state.cells[i].notes != before.cells[i].notes
            }
            XCTAssertGreaterThan(changed.count, 1)
            XCTAssertEqual(BoardCascadeTests.waiting(game.cascade), changed)
            XCTAssertEqual(game.state.undoStack.count, before.undoStack.count + 1, "one undo entry")

            // Looking around keeps it. Nothing left to note: a second tap is no move.
            game.select(0)
            game.autoNotes(motion: true)
            XCTAssertEqual(BoardCascadeTests.waiting(game.cascade), changed)

            game.undo()
            XCTAssertNil(game.cascade, "undo has no wave")
            XCTAssertEqual(game.state, before)
        }
    }

    /// The next move ends the wave, whatever it is, so notes and digits by hand show at once.
    @MainActor
    func testMovesByHandHaveNoWave() throws {
        let app: AppModel = BoardCascadeTests.makeApp()
        let moves: [(String, (GameModel) -> Void)] = [
            ("note", { (game: GameModel) -> Void in
                game.toggleNotes()
                game.input(digit: 5)
            }),
            ("digit", { (game: GameModel) -> Void in game.input(digit: 5) }),
            ("erase", { (game: GameModel) -> Void in game.erase() }),
            ("hint", { (game: GameModel) -> Void in game.hint() }),
            ("restart", { (game: GameModel) -> Void in game.restart() })
        ]
        for (name, move) in moves {
            let game: GameModel = UITestFixtures.classicIdle(app: app)
            game.select(36)
            game.autoNotes(motion: true)
            XCTAssertNotNil(game.cascade, name)
            let before: GameState = game.state
            move(game)
            XCTAssertNotEqual(game.state, before, name + " changed nothing")
            XCTAssertNil(game.cascade, name)
        }
    }

    /// Motion off: the notes are there at once, by the model and by the view.
    @MainActor
    func testMotionOffHasNoWave() {
        let game: GameModel = UITestFixtures.classicIdle(app: BoardCascadeTests.makeApp())
        game.autoNotes()
        XCTAssertNil(game.cascade)
        XCTAssertNil(BoardMotion.waveNotesAnimation(false, delay: 0.1))
        XCTAssertNil(BoardMotion.digitAnimation(false, delay: 0.1))
        XCTAssertNil(BoardMotion.errorAnimation(false))
        XCTAssertNil(BoardMotion.waveNotesAnimation(true, delay: nil), "a cell outside the wave does not animate")
        XCTAssertNotNil(BoardMotion.waveNotesAnimation(true, delay: 0))
        XCTAssertNotNil(BoardMotion.errorAnimation(true))
        XCTAssertEqual(BoardMotion.errorDuration, 0.15)
    }

    // MARK: - The error slash (B8)

    /// Empty at 0 (not even the dot of its round cap), the whole diagonal at 1, and always from the top right corner.
    func testSlashPath() {
        let cell = CGRect(x: 0, y: 0, width: 50, height: 50)
        XCTAssertTrue(MineSlash(progress: 0).path(in: cell).isEmpty)
        XCTAssertTrue(MineSlash(progress: -0.1).path(in: cell).isEmpty)
        let whole: CGRect = MineSlash(progress: 1).path(in: cell).boundingRect
        XCTAssertEqual(whole.minX, 9, accuracy: 1e-9)
        XCTAssertEqual(whole.maxX, 41, accuracy: 1e-9)
        XCTAssertEqual(whole.minY, 9, accuracy: 1e-9)
        XCTAssertEqual(whole.maxY, 41, accuracy: 1e-9)
        let half: CGRect = MineSlash(progress: 0.5).path(in: cell).boundingRect
        XCTAssertEqual(half.minX, 25, accuracy: 1e-9)
        XCTAssertEqual(half.maxX, 41, accuracy: 1e-9)
        XCTAssertEqual(half.minY, 9, accuracy: 1e-9)
        XCTAssertEqual(half.maxY, 25, accuracy: 1e-9)
    }
}
