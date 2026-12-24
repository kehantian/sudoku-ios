import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Minefield M8c (M8 plan §2.3, §2.4): the hardware keys M / S / L and the VoiceOver actions of a cell, which share
/// `GameModel.markCell`. The key table and the closed gate, 连点 not standing in the way of M / S, what every kind of
/// cell offers, and that keys and actions select, mark, clear, undo, count mistakes and complete like the tool keys.
/// Hermetic `AppModel`, UI fixtures (`MineSamplePuzzles.fixture`, N = 2; `mine-progress`: r5c2 selected). In row 5,
/// r5c3 (38) and r5c5 (40) are mines, r5c1, r5c2 and r5c4 (36, 37, 39) are safe, r5c6 (41) is open.
///
/// XCUITest cannot run a VoiceOver custom action, so that `MineCellView` offers them is checked on a device.
final class MineKeysTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - Helpers

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    /// `mine-progress` with r5c1 (safe) and r5c3 (mine) written by a hint; r5c3 selected.
    @MainActor
    private static func makeHintedGame(app: AppModel) -> GameModel {
        var state: GameState = UITestFixtures.mineProgressState()
        state.applyMineHint(cells: [36, 38])
        XCTAssertTrue(state.cells[36].isHinted && state.cells[38].isHinted)
        let request: GenerationRequest = AppModel.levelRequest(mode: GameMode.minefield, preset: Preset.medium,
                                                               level: 1)
        return GameModel(state: state, request: request, baseSeed: 0, startedAt: nil, elapsedSeconds: 0,
                         noteMode: false, selected: 38, frozenClock: true, persists: false, assisted: true, app: app)
    }

    private static let up: Character = KeyEquivalent.upArrow.character
    private static let down: Character = KeyEquivalent.downArrow.character
    private static let left: Character = KeyEquivalent.leftArrow.character
    private static let right: Character = KeyEquivalent.rightArrow.character
    private static let delete: Character = KeyEquivalent.delete.character
    private static let deleteForward: Character = KeyEquivalent.deleteForward.character

    /// A plain key down in the minefield whose typed text is the key itself.
    private static func plain(_ key: Character) -> GameKeyCommand? {
        return GameKeys.command(key: key, characters: String(key), modifiers: [], repeating: false, minefield: true)
    }

    /// The gate as `GameContent.keysOpen` computes it from a model and the dialogs' flag.
    @MainActor
    private static func gate(_ game: GameModel, onScreen: Bool = true, dialogOpen: Bool = false) -> Bool {
        return GameKeys.isOpen(onScreen: onScreen, explainOpen: game.explainOpen,
                               lessonOpen: game.explainLesson != nil, dialogOpen: dialogOpen,
                               completed: game.isCompleted || game.showsCompletion)
    }

    /// Presses `key` as `GameKeyHost` does; true = the key was ours.
    @MainActor
    @discardableResult
    private static func press(_ key: Character, in game: GameModel) -> Bool {
        let command: GameKeyCommand? = GameKeys.command(key: key, characters: String(key), modifiers: [],
                                                        repeating: false, minefield: game.isMinefield)
        return GameKeys.apply(command, open: MineKeysTests.gate(game), to: game)
    }

    /// The actions VoiceOver offers on cell `i` now.
    @MainActor
    private static func actions(at i: Int, in game: GameModel) -> [MineCellAction] {
        return MineCellAction.available(for: game.mineDisplays(highlightErrors: true)[i])
    }

    /// Runs one of the actions cell `i` offers now, with the call `MineCellView` makes.
    @MainActor
    private static func perform(_ action: MineCellAction, at i: Int, in game: GameModel,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(MineKeysTests.actions(at: i, in: game).contains(action), "\(action) is not offered on cell \(i)",
                      file: file, line: line)
        game.markCell(action.mark, at: i)
    }

    // MARK: - Key table

    func testKeyMap() {
        for key in ["m", "M"] as [Character] {
            XCTAssertEqual(MineKeysTests.plain(key), GameKeyCommand.mark(MineMark.mine))
        }
        for key in ["s", "S"] as [Character] {
            XCTAssertEqual(MineKeysTests.plain(key), GameKeyCommand.mark(MineMark.safe))
        }
        for key in ["l", "L"] as [Character] {
            XCTAssertEqual(MineKeysTests.plain(key), GameKeyCommand.toggleLatch)
        }

        // Unchanged: 擦除 and the arrows.
        for key in ["0", MineKeysTests.delete, MineKeysTests.deleteForward] as [Character] {
            XCTAssertEqual(MineKeysTests.plain(key), GameKeyCommand.erase)
        }
        XCTAssertEqual(MineKeysTests.plain(MineKeysTests.up), GameKeyCommand.move(dx: 0, dy: -1))
        XCTAssertEqual(MineKeysTests.plain(MineKeysTests.down), GameKeyCommand.move(dx: 0, dy: 1))
        XCTAssertEqual(MineKeysTests.plain(MineKeysTests.left), GameKeyCommand.move(dx: -1, dy: 0))
        XCTAssertEqual(MineKeysTests.plain(MineKeysTests.right), GameKeyCommand.move(dx: 1, dy: 0))

        // Not ours: the digits and N of the sudoku modes, and everything else.
        for key in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "n", "N", "a", "z", " ", "ｍ"] as [Character] {
            XCTAssertNil(MineKeysTests.plain(key), "\(key)")
        }
        XCTAssertNil(MineKeysTests.plain(KeyEquivalent.return.character))
        XCTAssertNil(MineKeysTests.plain(KeyEquivalent.escape.character))
    }

    /// ⇧ and Caps Lock are fine. The typed text is asked second, as in the sudoku modes (AZERTY: the key `à` types 0
    /// with ⇧), and a typed digit is not ours either.
    func testShiftCapsLockAndTypedText() {
        XCTAssertEqual(GameKeys.command(key: "m", characters: "M", modifiers: EventModifiers.shift, repeating: false,
                                        minefield: true), GameKeyCommand.mark(MineMark.mine))
        XCTAssertEqual(GameKeys.command(key: "s", characters: "S", modifiers: EventModifiers.capsLock,
                                        repeating: false, minefield: true), GameKeyCommand.mark(MineMark.safe))
        XCTAssertEqual(GameKeys.command(key: "à", characters: "0", modifiers: EventModifiers.shift, repeating: false,
                                        minefield: true), GameKeyCommand.erase)
        XCTAssertNil(GameKeys.command(key: "&", characters: "1", modifiers: EventModifiers.shift, repeating: false,
                                      minefield: true))
        XCTAssertNil(GameKeys.command(key: "5", characters: "5", modifiers: EventModifiers.numericPad,
                                      repeating: false, minefield: true))
    }

    /// ⌘, ⌃ and ⌥ presses belong to the system (⌘Z to the 撤销 button's shortcut).
    func testModifiedPressesAreIgnored() {
        let foreign: [EventModifiers] = [EventModifiers.command, EventModifiers.control, EventModifiers.option,
                                         [EventModifiers.command, EventModifiers.shift]]
        let keys: [Character] = ["m", "M", "s", "S", "l", "L", "0", "z", MineKeysTests.delete, MineKeysTests.left]
        for modifiers in foreign {
            for key in keys {
                XCTAssertNil(GameKeys.command(key: key, characters: String(key), modifiers: modifiers,
                                              repeating: false, minefield: true), "\(key)")
            }
        }
    }

    /// A held M or S would mark and clear in turn, a held L would flicker: only the arrows repeat.
    func testOnlyArrowsRepeat() {
        for key in [MineKeysTests.up, MineKeysTests.down, MineKeysTests.left, MineKeysTests.right] {
            XCTAssertEqual(GameKeys.command(key: key, characters: String(key), modifiers: [], repeating: true,
                                            minefield: true), MineKeysTests.plain(key))
        }
        for key in ["m", "M", "s", "S", "l", "L", "0", MineKeysTests.delete] as [Character] {
            XCTAssertNil(GameKeys.command(key: key, characters: String(key), modifiers: [], repeating: true,
                                          minefield: true), "\(key)")
        }
    }

    /// The sudoku modes do not know M, S and L, and keep their digits and N.
    @MainActor
    func testClassicAndKillerIgnoreTheMinefieldKeys() {
        let app: AppModel = MineKeysTests.makeApp()
        for key in ["m", "M", "s", "S", "l", "L"] as [Character] {
            XCTAssertNil(GameKeys.command(key: key, characters: String(key), modifiers: [], repeating: false), "\(key)")
        }
        for game in [UITestFixtures.classicIdle(app: app), UITestFixtures.killerProgress(app: app)] {
            let before: GameState = game.state
            let serial: Int = game.idleSerial
            for key in ["m", "M", "s", "S", "l", "L"] as [Character] {
                XCTAssertFalse(MineKeysTests.press(key, in: game), "\(key)")
            }
            XCTAssertEqual(game.state, before)
            XCTAssertEqual(game.idleSerial, serial)
            XCTAssertFalse(game.mineLatch)
            XCTAssertTrue(MineKeysTests.press("n", in: game))
        }
        XCTAssertEqual(GameKeys.command(key: "7", characters: "7", modifiers: [], repeating: false, minefield: false),
                       GameKeyCommand.digit(7))
    }

    // MARK: - Keys on the board

    /// Arrows, M, S, ⌫, 0 and ⌘Z play like taps: state, the haptic's `inputTick`, one activity per key.
    @MainActor
    func testKeysMarkClearAndUndo() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineKeysTests.makeApp())
        XCTAssertEqual(game.selected, 37)
        XCTAssertTrue(MineKeysTests.press(MineKeysTests.right, in: game))
        XCTAssertEqual(game.selected, 38)

        var tick: Int = game.inputTick
        let serial: Int = game.idleSerial
        let entries: Int = game.state.undoStack.count
        XCTAssertTrue(MineKeysTests.press("m", in: game))
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue)
        XCTAssertEqual(game.selected, 38)
        XCTAssertEqual(game.mineMarkCount, 7)
        XCTAssertEqual(game.inputTick, tick &+ 1)
        XCTAssertEqual(game.idleSerial, serial &+ 1, "one key, one activity")
        XCTAssertEqual(game.state.undoStack.count, entries + 1)

        XCTAssertTrue(MineKeysTests.press("M", in: game))
        XCTAssertEqual(game.state.cells[38].value, 0, "the same mark again clears it")
        XCTAssertEqual(game.state.mistakes, 0)

        XCTAssertTrue(MineKeysTests.press("s", in: game))
        XCTAssertEqual(game.state.cells[38].value, MineRules.safeValue)
        XCTAssertEqual(game.state.mistakes, 1, "a safe mark on a mine is a mistake")
        XCTAssertEqual(game.mineTool, MineMark.safe, "the tool is remembered, as with the on-screen key")
        XCTAssertTrue(MineKeysTests.press("m", in: game))
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue, "the other mark replaces it")
        XCTAssertEqual(game.mineTool, MineMark.mine)

        XCTAssertTrue(MineKeysTests.press(MineKeysTests.delete, in: game))
        XCTAssertEqual(game.state.cells[38].value, 0)
        XCTAssertTrue(GameKeys.apply(GameKeyCommand.undo, open: MineKeysTests.gate(game), to: game))
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue)
        XCTAssertTrue(MineKeysTests.press("0", in: game))
        XCTAssertEqual(game.state.cells[38].value, 0)

        // 1-9 and N: not handled, nothing changes, not even activity.
        let before: GameState = game.state
        let quiet: Int = game.idleSerial
        tick = game.inputTick
        for key in ["1", "5", "9", "n", "N"] as [Character] {
            XCTAssertFalse(MineKeysTests.press(key, in: game), "\(key)")
        }
        XCTAssertEqual(game.state, before)
        XCTAssertEqual(game.idleSerial, quiet)
        XCTAssertEqual(game.inputTick, tick)
        XCTAssertFalse(game.noteMode)
    }

    /// 连点 on: the on-screen key only chooses the tool, but M and S still mark the selected cell.
    @MainActor
    func testKeysMarkTheSelectionWithLatchOn() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineKeysTests.makeApp())
        XCTAssertTrue(MineKeysTests.press("l", in: game))
        XCTAssertTrue(game.mineLatch)
        MineKeysTests.press(MineKeysTests.right, in: game)
        XCTAssertEqual(game.selected, 38)
        XCTAssertEqual(game.state.cells[38].value, 0, "an arrow key only selects, 连点 or not")
        game.mark(MineMark.mine)
        XCTAssertEqual(game.state.cells[38].value, 0, "the on-screen key")

        MineKeysTests.press("m", in: game)
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue)
        MineKeysTests.press("m", in: game)
        XCTAssertEqual(game.state.cells[38].value, 0)
        MineKeysTests.press(MineKeysTests.left, in: game)
        MineKeysTests.press("S", in: game)
        XCTAssertEqual(game.state.cells[37].value, MineRules.safeValue)
        XCTAssertEqual(game.state.mistakes, 0)
        XCTAssertEqual(game.mineTool, MineMark.safe)
        XCTAssertTrue(game.mineLatch, "marking by key leaves 连点 on")
        game.tapMineCell(39)
        XCTAssertEqual(game.state.cells[39].value, MineRules.safeValue, "the next latched tap uses the last tool")

        XCTAssertTrue(MineKeysTests.press("L", in: game))
        XCTAssertFalse(game.mineLatch)
    }

    /// Open cells and a hint's marks keep their value, with 连点 off and on; the key is still ours, and the tool is not
    /// changed by a mark that was not made.
    @MainActor
    func testOpenAndHintedCellsStayAsTheyAre() {
        let game: GameModel = MineKeysTests.makeHintedGame(app: MineKeysTests.makeApp())
        for latched in [false, true] {
            if latched { MineKeysTests.press("l", in: game) }
            XCTAssertEqual(game.mineLatch, latched)
            // The open r5c6 (clue 3), the hinted safe r5c1 and the hinted mine r5c3.
            for i in [41, 36, 38] {
                game.select(i)
                let before: GameState = game.state
                let tick: Int = game.inputTick
                for key in ["m", "s", "0"] as [Character] {
                    XCTAssertTrue(MineKeysTests.press(key, in: game), "\(key) on cell \(i)")
                }
                XCTAssertEqual(game.state, before, "cell \(i)")
                XCTAssertEqual(game.selected, i)
                XCTAssertEqual(game.inputTick, tick)
                XCTAssertEqual(game.mineTool, MineMark.mine)
            }
        }
    }

    /// With nothing selected M and S mark nothing; like the on-screen keys they still choose the tool.
    @MainActor
    func testMarkKeysWithoutASelection() {
        let game: GameModel = UITestFixtures.mineErrors(app: MineKeysTests.makeApp())
        XCTAssertNil(game.selected)
        let before: GameState = game.state
        XCTAssertTrue(MineKeysTests.press("s", in: game))
        XCTAssertEqual(game.state, before)
        XCTAssertNil(game.selected)
        XCTAssertEqual(game.mineTool, MineMark.safe)
    }

    /// Arrows and M finish the game, 连点 on or off.
    @MainActor
    func testTheLastMineByKeyCompletes() {
        for latched in [false, true] {
            let game: GameModel = UITestFixtures.mineAlmost(app: MineKeysTests.makeApp())
            if latched { MineKeysTests.press("l", in: game) }
            game.select(77)
            MineKeysTests.press(MineKeysTests.right, in: game)
            XCTAssertFalse(game.isCompleted)
            MineKeysTests.press("m", in: game)
            XCTAssertTrue(game.isCompleted)
            XCTAssertTrue(game.showsCompletion)
            XCTAssertEqual(game.summary?.mistakes, 0)
            MineKeysTests.assertClosed(game)
        }
    }

    // MARK: - Closed gate

    /// Nothing changes and nothing counts as activity when a closed gate turns the minefield's keys away.
    @MainActor
    private static func assertClosed(_ game: GameModel, onScreen: Bool = true, dialogOpen: Bool = false,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let open: Bool = MineKeysTests.gate(game, onScreen: onScreen, dialogOpen: dialogOpen)
        XCTAssertFalse(open, file: file, line: line)
        let state: GameState = game.state
        let selected: Int? = game.selected
        let latch: Bool = game.mineLatch
        let tool: MineMark = game.mineTool
        let serial: Int = game.idleSerial
        let tick: Int = game.inputTick
        var commands: [GameKeyCommand?] = [GameKeyCommand.undo]
        for key in ["m", "s", "l", "0", MineKeysTests.up] as [Character] {
            let command: GameKeyCommand? = MineKeysTests.plain(key)
            XCTAssertNotNil(command, file: file, line: line)
            commands.append(command)
        }
        for command in commands {
            XCTAssertFalse(GameKeys.apply(command, open: open, to: game), file: file, line: line)
        }
        XCTAssertEqual(game.state, state, file: file, line: line)
        XCTAssertEqual(game.selected, selected, file: file, line: line)
        XCTAssertEqual(game.mineLatch, latch, file: file, line: line)
        XCTAssertEqual(game.mineTool, tool, file: file, line: line)
        XCTAssertEqual(game.idleSerial, serial, "a refused key is not activity", file: file, line: line)
        XCTAssertEqual(game.inputTick, tick, file: file, line: line)
    }

    /// Off screen, under a dialog and in explain mode the keys do nothing; after ✕ they work again.
    @MainActor
    func testKeysClosedOffScreenUnderADialogAndInExplainMode() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineKeysTests.makeApp())
        game.select(38)
        XCTAssertTrue(MineKeysTests.gate(game))
        MineKeysTests.assertClosed(game, onScreen: false)
        MineKeysTests.assertClosed(game, dialogOpen: true)

        game.openExplain()
        XCTAssertNotNil(game.mineExplain)
        MineKeysTests.assertClosed(game)

        game.closeExplain()
        XCTAssertTrue(MineKeysTests.press("m", in: game))
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue)
    }

    // MARK: - VoiceOver actions: the list

    private static func display(_ kind: MineCellKind, hinted: Bool = false, isError: Bool = false) -> MineCellDisplay {
        return MineCellDisplay(index: 38, kind: kind, hinted: hinted, isError: isError, fill: CellFill.none,
                               isSelected: false)
    }

    func testActionsOfEveryKindOfCell() {
        let toMark: [MineCellAction] = [MineCellAction.mine, MineCellAction.safe]
        let onMine: [MineCellAction] = [MineCellAction.safe, MineCellAction.clear]
        let onSafe: [MineCellAction] = [MineCellAction.mine, MineCellAction.clear]
        XCTAssertEqual(MineCellAction.available(for: MineKeysTests.display(MineCellKind.unknown)), toMark)
        // A wrong mark offers what a right one does.
        for wrong in [false, true] {
            XCTAssertEqual(MineCellAction.available(for: MineKeysTests.display(MineCellKind.mine, isError: wrong)),
                           onMine)
            XCTAssertEqual(MineCellAction.available(for: MineKeysTests.display(MineCellKind.safe, isError: wrong)),
                           onSafe)
        }
        for n in 0...8 {
            XCTAssertEqual(MineCellAction.available(for: MineKeysTests.display(MineCellKind.clue(n))), [], "clue \(n)")
        }
        for kind in [MineCellKind.mine, MineCellKind.safe] {
            XCTAssertEqual(MineCellAction.available(for: MineKeysTests.display(kind, hinted: true)), [], "\(kind)")
        }
    }

    /// The same list from the displays the board draws: a cell offers actions exactly when it can take a mark.
    @MainActor
    func testActionsOnTheBoard() {
        let game: GameModel = MineKeysTests.makeHintedGame(app: MineKeysTests.makeApp())
        // r1c2 is marked a mine, r1c3 safe, r5c2 is undecided.
        XCTAssertEqual(MineKeysTests.actions(at: 1, in: game), [MineCellAction.safe, MineCellAction.clear])
        XCTAssertEqual(MineKeysTests.actions(at: 2, in: game), [MineCellAction.mine, MineCellAction.clear])
        XCTAssertEqual(MineKeysTests.actions(at: 37, in: game), [MineCellAction.mine, MineCellAction.safe])
        for i in 0..<81 {
            XCTAssertEqual(!MineKeysTests.actions(at: i, in: game).isEmpty, game.state.isEditable(i), "cell \(i)")
        }
    }

    @MainActor
    func testActionTitles() {
        let rows: [(String, [String])] = [("zh-Hans", ["标为雷", "标为安全", "清除标记"]),
                                          ("zh-Hant", ["標為雷", "標為安全", "清除標記"]),
                                          ("en", ["Mark as Mine", "Mark as Safe", "Clear Mark"]),
                                          ("de", ["Als Mine markieren", "Als sicher markieren", "Markierung löschen"]),
                                          ("fr", ["Marquer comme mine", "Marquer comme sûre", "Effacer la marque"])]
        let actions: [MineCellAction] = [MineCellAction.mine, MineCellAction.safe, MineCellAction.clear]
        for (language, titles) in rows {
            L10n.use(language: language)
            XCTAssertEqual(actions.map { (action: MineCellAction) -> String in action.title }, titles, language)
        }
    }

    // MARK: - VoiceOver actions: what they do

    /// An action selects its cell and marks it; undo, the mistake count and the offered list follow.
    @MainActor
    func testActionsSelectMarkClearAndUndo() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineKeysTests.makeApp())
        XCTAssertEqual(game.selected, 37)
        let before: GameState = game.state
        let tick: Int = game.inputTick
        let serial: Int = game.idleSerial

        MineKeysTests.perform(MineCellAction.mine, at: 38, in: game)
        XCTAssertEqual(game.selected, 38)
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue)
        XCTAssertEqual(game.state.cells[37].value, 0, "the cell selected before is untouched")
        XCTAssertEqual(game.state.mistakes, 0)
        XCTAssertEqual(game.inputTick, tick &+ 1)
        XCTAssertEqual(game.idleSerial, serial &+ 1)
        game.select(0)
        game.undo()
        XCTAssertEqual(game.state, before)
        XCTAssertEqual(game.selected, 38)

        MineKeysTests.perform(MineCellAction.safe, at: 38, in: game)
        XCTAssertEqual(game.state.cells[38].value, MineRules.safeValue)
        XCTAssertEqual(game.state.mistakes, 1, "counted as by hand")
        XCTAssertEqual(MineKeysTests.actions(at: 38, in: game), [MineCellAction.mine, MineCellAction.clear])
        game.select(0)
        MineKeysTests.perform(MineCellAction.clear, at: 38, in: game)
        XCTAssertEqual(game.selected, 38)
        XCTAssertEqual(game.state.cells[38].value, 0)
        XCTAssertEqual(game.state.mistakes, 1)
        XCTAssertEqual(game.mineTool, MineMark.safe, "clearing keeps the tool")
        game.undo()
        XCTAssertEqual(game.state.cells[38].value, MineRules.safeValue, "undo brings the cleared mark back")
        MineKeysTests.perform(MineCellAction.mine, at: 38, in: game)
        XCTAssertEqual(game.state.cells[38].value, MineRules.mineValue)
        XCTAssertEqual(game.state.mistakes, 1)
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertFalse(game.assisted)
    }

    /// 连点 on: an action does what it says, once, and leaves 连点 on.
    @MainActor
    func testActionsWithLatchOn() {
        let game: GameModel = UITestFixtures.mineProgress(app: MineKeysTests.makeApp())
        game.toggleLatch()
        XCTAssertEqual(game.mineTool, MineMark.mine)
        let entries: Int = game.state.undoStack.count
        MineKeysTests.perform(MineCellAction.safe, at: 36, in: game)
        XCTAssertEqual(game.state.cells[36].value, MineRules.safeValue)
        XCTAssertEqual(game.state.undoStack.count, entries + 1)
        MineKeysTests.perform(MineCellAction.clear, at: 36, in: game)
        XCTAssertEqual(game.state.cells[36].value, 0)
        XCTAssertEqual(game.state.mistakes, 0)
        XCTAssertTrue(game.mineLatch)
    }

    /// Marking the safe cells of row 3 one by one: r3c2 resolves box 1, then r3c6 resolves row 3 and box 2 in one sweep
    /// (D35). Units are `Board.units` indices: rows 0-8, boxes 18-26.
    @MainActor
    func testActionsSweepResolvedUnits() throws {
        let game: GameModel = UITestFixtures.mineProgress(app: MineKeysTests.makeApp())
        MineKeysTests.perform(MineCellAction.safe, at: 18, in: game)
        XCTAssertEqual(game.unitSweepSerial, 0)
        MineKeysTests.perform(MineCellAction.safe, at: 19, in: game)
        XCTAssertEqual(game.unitSweepSerial, 1)
        let first: UnitSweep = try XCTUnwrap(game.unitSweeps.last)
        XCTAssertEqual(first, UnitSweep.make(serial: 1, units: [18], start: first.start))
        MineKeysTests.perform(MineCellAction.safe, at: 21, in: game)
        XCTAssertEqual(game.unitSweepSerial, 1)
        MineKeysTests.perform(MineCellAction.safe, at: 23, in: game)
        XCTAssertEqual(game.unitSweepSerial, 2)
        let second: UnitSweep = try XCTUnwrap(game.unitSweeps.last)
        XCTAssertEqual(second, UnitSweep.make(serial: 2, units: [2, 19], start: second.start))
        XCTAssertEqual(game.state.mistakes, 0)
    }

    /// 「标为雷」 on the last mine completes the game; afterwards nothing can be marked any more.
    @MainActor
    func testTheLastMineByActionCompletes() {
        let game: GameModel = UITestFixtures.mineAlmost(app: MineKeysTests.makeApp())
        XCTAssertNil(game.selected)
        MineKeysTests.perform(MineCellAction.mine, at: 78, in: game)
        XCTAssertTrue(game.isCompleted)
        XCTAssertTrue(game.showsCompletion)
        XCTAssertEqual(game.selected, 78)
        XCTAssertEqual(game.summary?.hints, 0)
        XCTAssertEqual(game.summary?.mistakes, 0)

        let done: GameState = game.state
        let tick: Int = game.inputTick
        game.markCell(MineMark.unknown, at: 78)
        game.markCell(MineMark.safe, at: 36)
        XCTAssertEqual(game.state, done)
        XCTAssertEqual(game.inputTick, tick)
        XCTAssertEqual(game.mineTool, MineMark.mine)
    }

    /// 错误提示 off: a wrong last mark raises 「还有错误」 (D9), as with the tool keys.
    @MainActor
    func testAWrongLastMineRaisesTheNotice() {
        let app: AppModel = MineKeysTests.makeApp()
        app.settings.setHighlightErrors(false)
        let game: GameModel = UITestFixtures.mineAlmost(app: app)
        let before: Int = game.noticeToken
        MineKeysTests.perform(MineCellAction.mine, at: 36, in: game)
        XCTAssertFalse(game.isCompleted)
        XCTAssertEqual(game.state.mistakes, 1)
        XCTAssertEqual(game.noticeToken, before + 1)
        XCTAssertFalse(app.settings.highlightErrors, "keeps the app alive: the game holds it weakly")
    }

    /// `markCell` where there is nothing to mark: no such cell, nothing to clear, an open or hinted cell, a sudoku.
    @MainActor
    func testMarkCellWithNothingToDo() {
        let app: AppModel = MineKeysTests.makeApp()
        let game: GameModel = MineKeysTests.makeHintedGame(app: app)
        let before: GameState = game.state
        for i in [-1, 81] {
            game.markCell(MineMark.safe, at: i)
            XCTAssertEqual(game.selected, 38, "index \(i)")
        }
        game.markCell(MineMark.unknown, at: 37)
        XCTAssertEqual(game.selected, 37)
        for i in [41, 36] {
            for mark in [MineMark.mine, MineMark.safe, MineMark.unknown] {
                game.markCell(mark, at: i)
                XCTAssertEqual(game.selected, i)
            }
        }
        XCTAssertEqual(game.state, before)
        XCTAssertEqual(game.mineTool, MineMark.mine)

        let classic: GameModel = UITestFixtures.classicIdle(app: app)
        let sudoku: GameState = classic.state
        classic.markCell(MineMark.mine, at: 10)
        XCTAssertEqual(classic.state, sudoku)
    }
}
