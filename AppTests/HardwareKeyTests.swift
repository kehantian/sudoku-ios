import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Improvement plan slice I4 (A2-2): the hardware keyboard. `GameModel.moveSelection` at the edges, which key means
/// what (`GameKeys.command`), the gate (`GameKeys.isOpen`), and that a routed key does what the tap does while a
/// closed gate does nothing at all. Hermetic `AppModel`, UI fixtures (`classic-idle`: r5c4 selected, r2c2 empty with
/// solution 7; `classic-almost`: only r9c1 = 9 missing).
final class HardwareKeyTests: XCTestCase {

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    private static let up: Character = KeyEquivalent.upArrow.character
    private static let down: Character = KeyEquivalent.downArrow.character
    private static let left: Character = KeyEquivalent.leftArrow.character
    private static let right: Character = KeyEquivalent.rightArrow.character

    /// A plain key down whose typed text is the key itself.
    private static func plain(_ key: Character) -> GameKeyCommand? {
        return GameKeys.command(key: key, characters: String(key), modifiers: [], repeating: false)
    }

    // MARK: - moveSelection

    @MainActor
    func testMoveSelectionMovesOneCell() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        game.select(40)
        game.moveSelection(dx: 1, dy: 0)
        XCTAssertEqual(game.selected, 41)
        game.moveSelection(dx: 0, dy: 1)
        XCTAssertEqual(game.selected, 50)
        game.moveSelection(dx: -1, dy: 0)
        XCTAssertEqual(game.selected, 49)
        game.moveSelection(dx: 0, dy: -1)
        XCTAssertEqual(game.selected, 40)
    }

    /// The selection stops at the edges: no wrap to the other side, no slide into the next row.
    @MainActor
    func testMoveSelectionClampsAtTheEdges() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)

        game.select(0)
        game.moveSelection(dx: -1, dy: 0)
        XCTAssertEqual(game.selected, 0)
        game.moveSelection(dx: 0, dy: -1)
        XCTAssertEqual(game.selected, 0)

        game.select(8)
        game.moveSelection(dx: 1, dy: 0)
        XCTAssertEqual(game.selected, 8, "the end of row 1 does not continue in row 2")
        game.moveSelection(dx: 0, dy: -1)
        XCTAssertEqual(game.selected, 8)

        game.select(9)
        game.moveSelection(dx: -1, dy: 0)
        XCTAssertEqual(game.selected, 9, "the start of row 2 does not go back to row 1")

        game.select(72)
        game.moveSelection(dx: -1, dy: 0)
        XCTAssertEqual(game.selected, 72)
        game.moveSelection(dx: 0, dy: 1)
        XCTAssertEqual(game.selected, 72)

        game.select(80)
        game.moveSelection(dx: 1, dy: 0)
        XCTAssertEqual(game.selected, 80)
        game.moveSelection(dx: 0, dy: 1)
        XCTAssertEqual(game.selected, 80)

        // A move against the edge is still activity, like a tap on the selected cell.
        let serial: Int = game.idleSerial
        game.moveSelection(dx: 1, dy: 0)
        XCTAssertEqual(game.idleSerial, serial &+ 1)
    }

    /// With no selection the first arrow selects the centre cell, whatever its direction.
    @MainActor
    func testMoveSelectionWithoutSelectionStartsAtTheCentre() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let request: GenerationRequest = AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: 3)
        let game: GameModel = GameModel(state: UITestFixtures.classicIdleState(), request: request, baseSeed: 0,
                                        startedAt: nil, elapsedSeconds: 0, noteMode: false, selected: nil,
                                        frozenClock: true, persists: false, assisted: false, app: app)
        XCTAssertNil(game.selected)
        game.moveSelection(dx: -1, dy: 0)
        XCTAssertEqual(game.selected, GameModel.centreCell)
        XCTAssertEqual(GameModel.centreCell, 40)
    }

    // MARK: - Key map

    func testKeyMap() {
        for digit in 1...9 {
            let key: Character = Character(String(digit))
            XCTAssertEqual(HardwareKeyTests.plain(key), GameKeyCommand.digit(digit))
        }
        XCTAssertEqual(HardwareKeyTests.plain("0"), GameKeyCommand.erase)
        XCTAssertEqual(HardwareKeyTests.plain(KeyEquivalent.delete.character), GameKeyCommand.erase)
        XCTAssertEqual(HardwareKeyTests.plain(KeyEquivalent.deleteForward.character), GameKeyCommand.erase)
        XCTAssertEqual(HardwareKeyTests.plain("n"), GameKeyCommand.toggleNotes)
        XCTAssertEqual(HardwareKeyTests.plain("N"), GameKeyCommand.toggleNotes)
        XCTAssertEqual(HardwareKeyTests.plain(HardwareKeyTests.up), GameKeyCommand.move(dx: 0, dy: -1))
        XCTAssertEqual(HardwareKeyTests.plain(HardwareKeyTests.down), GameKeyCommand.move(dx: 0, dy: 1))
        XCTAssertEqual(HardwareKeyTests.plain(HardwareKeyTests.left), GameKeyCommand.move(dx: -1, dy: 0))
        XCTAssertEqual(HardwareKeyTests.plain(HardwareKeyTests.right), GameKeyCommand.move(dx: 1, dy: 0))

        XCTAssertNil(HardwareKeyTests.plain("a"))
        XCTAssertNil(HardwareKeyTests.plain("z"))
        XCTAssertNil(HardwareKeyTests.plain(" "))
        XCTAssertNil(HardwareKeyTests.plain(KeyEquivalent.return.character))
        XCTAssertNil(HardwareKeyTests.plain(KeyEquivalent.escape.character))
        XCTAssertNil(HardwareKeyTests.plain(KeyEquivalent.tab.character))
        XCTAssertNil(HardwareKeyTests.plain("１"), "a full-width digit is not a key of ours")
    }

    /// ⇧ and the numeric pad are fine; the typed text names the digit where the key itself does not (AZERTY: the key
    /// is `&`, with ⇧ it types 1).
    func testShiftAndNumericPad() {
        XCTAssertEqual(GameKeys.command(key: "n", characters: "N", modifiers: EventModifiers.shift, repeating: false),
                       GameKeyCommand.toggleNotes)
        XCTAssertEqual(GameKeys.command(key: "5", characters: "5", modifiers: EventModifiers.numericPad,
                                        repeating: false),
                       GameKeyCommand.digit(5))
        XCTAssertEqual(GameKeys.command(key: "&", characters: "1", modifiers: EventModifiers.shift, repeating: false),
                       GameKeyCommand.digit(1))
        XCTAssertNil(GameKeys.command(key: "&", characters: "&", modifiers: [], repeating: false))
        XCTAssertNil(GameKeys.command(key: "x", characters: "", modifiers: [], repeating: false))
        XCTAssertNil(GameKeys.command(key: "x", characters: "12", modifiers: [], repeating: false))
    }

    /// ⌘, ⌃ and ⌥ presses are never ours: ⌘Z belongs to the 撤销 button's shortcut, the rest to the system.
    func testModifiedPressesAreIgnored() {
        let foreign: [EventModifiers] = [EventModifiers.command, EventModifiers.control, EventModifiers.option,
                                         [EventModifiers.command, EventModifiers.shift]]
        let keys: [Character] = ["1", "0", "n", "z", KeyEquivalent.delete.character, HardwareKeyTests.left]
        for modifiers in foreign {
            for key in keys {
                XCTAssertNil(GameKeys.command(key: key, characters: String(key), modifiers: modifiers,
                                              repeating: false))
            }
        }
    }

    /// A held key repeats only for the arrows (a repeated digit would set and clear its cell in turn).
    func testOnlyArrowsRepeat() {
        let arrows: [Character] = [HardwareKeyTests.up, HardwareKeyTests.down, HardwareKeyTests.left,
                                   HardwareKeyTests.right]
        for key in arrows {
            XCTAssertEqual(GameKeys.command(key: key, characters: String(key), modifiers: [], repeating: true),
                           HardwareKeyTests.plain(key))
        }
        let others: [Character] = ["1", "9", "0", "n", KeyEquivalent.delete.character]
        for key in others {
            XCTAssertNil(GameKeys.command(key: key, characters: String(key), modifiers: [], repeating: true))
        }
    }

    // MARK: - Gate

    func testGate() {
        XCTAssertTrue(GameKeys.isOpen(onScreen: true, explainOpen: false, lessonOpen: false, dialogOpen: false,
                                      completed: false))
        XCTAssertFalse(GameKeys.isOpen(onScreen: false, explainOpen: false, lessonOpen: false, dialogOpen: false,
                                       completed: false), "a game in a hidden tab or under another game")
        XCTAssertFalse(GameKeys.isOpen(onScreen: true, explainOpen: true, lessonOpen: false, dialogOpen: false,
                                       completed: false))
        XCTAssertFalse(GameKeys.isOpen(onScreen: true, explainOpen: false, lessonOpen: true, dialogOpen: false,
                                       completed: false))
        XCTAssertFalse(GameKeys.isOpen(onScreen: true, explainOpen: false, lessonOpen: false, dialogOpen: true,
                                       completed: false))
        XCTAssertFalse(GameKeys.isOpen(onScreen: true, explainOpen: false, lessonOpen: false, dialogOpen: false,
                                       completed: true))
    }

    /// The `onScreen` input as `GameContent` computes it: only the game on top of the 游戏 tab's stack hears keys.
    @MainActor
    func testKeysClosedWhileTheGameIsNotOnScreen() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        let launch: GameLaunch = GameLaunch.fixture("classic-idle")
        let other: GameLaunch = GameLaunch.fixture("classic-almost")
        game.select(10)
        game.input(digit: 1)

        XCTAssertTrue(GameModel.isActiveDestination(tab: AppTab.play, path: [Route.game(launch)], launch: launch))
        XCTAssertTrue(HardwareKeyTests.gate(game))
        for tab in AppTab.allCases where tab != AppTab.play {
            let hidden: Bool = GameModel.isActiveDestination(tab: tab, path: [Route.game(launch)], launch: launch)
            HardwareKeyTests.assertClosed(game, onScreen: hidden)
        }
        let covered: Bool = GameModel.isActiveDestination(
            tab: AppTab.play, path: [Route.game(launch), Route.game(other)], launch: launch)
        HardwareKeyTests.assertClosed(game, onScreen: covered)
        let left: Bool = GameModel.isActiveDestination(tab: AppTab.play, path: [], launch: launch)
        HardwareKeyTests.assertClosed(game, onScreen: left)
    }

    /// The gate as `GameContent.keysOpen` computes it from a model and the dialogs' flag.
    @MainActor
    private static func gate(_ game: GameModel, onScreen: Bool = true, dialogOpen: Bool = false) -> Bool {
        return GameKeys.isOpen(onScreen: onScreen, explainOpen: game.explain != nil,
                               lessonOpen: game.explainLesson != nil, dialogOpen: dialogOpen,
                               completed: game.isCompleted || game.showsCompletion)
    }

    // MARK: - Routing

    /// Open gate: each key does what its tap does (state, the haptic's `inputTick`, idle-hint activity).
    @MainActor
    func testKeysActLikeTaps() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertTrue(HardwareKeyTests.gate(game))
        game.select(19)
        XCTAssertNotEqual(game.state.cells[19].value, 0, "r3c2 is filled in this fixture")

        // ↑ from r3c2 to the empty r2c2.
        var serial: Int = game.idleSerial
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain(HardwareKeyTests.up), open: true, to: game))
        XCTAssertEqual(game.selected, 10)
        XCTAssertEqual(game.idleSerial, serial &+ 1)

        // 7 enters the digit.
        var tick: Int = game.inputTick
        serial = game.idleSerial
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain("7"), open: true, to: game))
        XCTAssertEqual(game.state.cells[10].value, 7)
        XCTAssertEqual(game.inputTick, tick &+ 1)
        XCTAssertEqual(game.idleSerial, serial &+ 1)
        XCTAssertTrue(game.canUndo)

        // ⌫ erases it; 0 on the now empty cell changes nothing but is still activity.
        tick = game.inputTick
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain(KeyEquivalent.delete.character), open: true, to: game))
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(game.inputTick, tick &+ 1)
        serial = game.idleSerial
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain("0"), open: true, to: game))
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(game.idleSerial, serial &+ 1)

        // N turns note mode on; 3 is then a note, and N turns it off again.
        let notes: Bool = game.noteMode
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain("n"), open: true, to: game))
        XCTAssertEqual(game.noteMode, !notes)
        XCTAssertTrue(game.noteMode)
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain("3"), open: true, to: game))
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(game.state.cells[10].notes, UInt16(1) << 2)
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain("N"), open: true, to: game))
        XCTAssertFalse(game.noteMode)

        // ⌘Z (the hidden 撤销 button's command) takes the note back.
        XCTAssertTrue(GameKeys.apply(GameKeyCommand.undo, open: true, to: game))
        XCTAssertEqual(game.state.cells[10].notes, 0)

        // A key that is not ours: not handled, no activity.
        serial = game.idleSerial
        XCTAssertFalse(GameKeys.apply(HardwareKeyTests.plain("a"), open: true, to: game))
        XCTAssertEqual(game.idleSerial, serial)
    }

    /// Every command of the keyboard, for the closed-gate checks.
    private static let allCommands: [GameKeyCommand] = [
        GameKeyCommand.digit(7), GameKeyCommand.move(dx: 0, dy: -1), GameKeyCommand.erase,
        GameKeyCommand.toggleNotes, GameKeyCommand.undo,
    ]

    /// Nothing changes and nothing counts as activity when a closed gate turns the commands away.
    @MainActor
    private static func assertClosed(_ game: GameModel, onScreen: Bool = true, dialogOpen: Bool = false,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let open: Bool = HardwareKeyTests.gate(game, onScreen: onScreen, dialogOpen: dialogOpen)
        XCTAssertFalse(open, file: file, line: line)
        let values: [UInt8] = game.state.cells.map { $0.value }
        let noteMasks: [UInt16] = game.state.cells.map { $0.notes }
        let selected: Int? = game.selected
        let noteMode: Bool = game.noteMode
        let serial: Int = game.idleSerial
        let tick: Int = game.inputTick
        for command in HardwareKeyTests.allCommands {
            XCTAssertFalse(GameKeys.apply(command, open: open, to: game), file: file, line: line)
        }
        XCTAssertEqual(game.state.cells.map { $0.value }, values, file: file, line: line)
        XCTAssertEqual(game.state.cells.map { $0.notes }, noteMasks, file: file, line: line)
        XCTAssertEqual(game.selected, selected, file: file, line: line)
        XCTAssertEqual(game.noteMode, noteMode, file: file, line: line)
        XCTAssertEqual(game.idleSerial, serial, "a refused key is not activity", file: file, line: line)
        XCTAssertEqual(game.inputTick, tick, file: file, line: line)
    }

    /// Explain mode closes the keyboard; closing it opens the keyboard again.
    @MainActor
    func testKeysClosedWhileExplainIsOpen() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        game.select(10)
        game.input(digit: 1)
        game.openExplain()
        XCTAssertNotNil(game.explain)
        HardwareKeyTests.assertClosed(game)

        game.closeExplain()
        XCTAssertNil(game.explain)
        XCTAssertTrue(HardwareKeyTests.gate(game))
        XCTAssertTrue(GameKeys.apply(GameKeyCommand.undo, open: HardwareKeyTests.gate(game), to: game))
        XCTAssertEqual(game.state.cells[10].value, 0)
    }

    /// A 重新开始 / 跳过 dialog closes the keyboard.
    @MainActor
    func testKeysClosedWhileADialogIsOpen() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        game.select(10)
        game.input(digit: 1)
        HardwareKeyTests.assertClosed(game, dialogOpen: true)
        XCTAssertTrue(HardwareKeyTests.gate(game, dialogOpen: false))
    }

    /// A completed game (the victory screen and its share page) closes the keyboard.
    @MainActor
    func testKeysClosedOnceCompleted() {
        let app: AppModel = HardwareKeyTests.makeApp()
        let game: GameModel = UITestFixtures.classicAlmost(app: app)
        game.select(72)
        XCTAssertTrue(GameKeys.apply(HardwareKeyTests.plain("9"), open: HardwareKeyTests.gate(game), to: game))
        XCTAssertTrue(game.isCompleted)
        HardwareKeyTests.assertClosed(game)
    }
}
