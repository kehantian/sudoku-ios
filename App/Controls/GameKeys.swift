import SwiftUI
import SudokuCore

/// What a hardware key does on the game screen (improvement plan A2-2).
enum GameKeyCommand: Equatable {
    /// 1-9: the number pad's key (a note in note mode).
    case digit(Int)
    /// An arrow: the selection moves by one cell.
    case move(dx: Int, dy: Int)
    /// ⌫, ⌦ or 0: 擦除.
    case erase
    /// N: 笔记.
    case toggleNotes
    /// ⌘Z: 撤销.
    case undo
    /// Minefield M / S (M8c): the selected cell is marked 雷 / 安全; the mark it already carries is cleared.
    case mark(MineMark)
    /// Minefield L (M8c): 连点.
    case toggleLatch
}

/// Hardware-keyboard routing (improvement plan A2-2): which key means what, when keys are accepted, and the one place
/// that turns a command into the `GameModel` call a tap makes (so idle-hint activity, haptics and saving are those of
/// the tap). Pure, so AppTests cover it without a keyboard.
enum GameKeys {
    /// Keys are accepted only on the plain board of the game on screen: closed while this game is not the active
    /// destination (`GameModel.isActiveDestination`; ⌘Z is a keyboard shortcut and needs no focus), in explain mode,
    /// under the lesson sheet, with a confirmation dialog open, and once the game is completed (the victory screen;
    /// its share page is a sheet of it).
    static func isOpen(onScreen: Bool, explainOpen: Bool, lessonOpen: Bool, dialogOpen: Bool,
                       completed: Bool) -> Bool {
        return onScreen && !(explainOpen || lessonOpen || dialogOpen || completed)
    }

    /// The command of one key press; nil = not ours (the press is left to the system).
    /// - `key`: the key's own character; `characters`: what the press types (the digit on a layout whose digit row
    ///   needs ⇧, e.g. AZERTY). Either may name the command; `key` is asked first.
    /// - A press with ⌘, ⌃ or ⌥ is never ours: ⌘Z is the keyboard shortcut of `GameKeyHost`'s 撤销 button,
    ///   and system shortcuts pass through.
    /// - `repeating`: a held key repeats only for the arrows; a held digit or mark would set and clear its cell
    ///   in turn.
    /// - `minefield` (M8c): the minefield's key table. M, S and L are ours there, 1-9 and N are not.
    static func command(key: Character, characters: String, modifiers: EventModifiers,
                        repeating: Bool, minefield: Bool = false) -> GameKeyCommand? {
        let foreign: EventModifiers = [EventModifiers.command, EventModifiers.control, EventModifiers.option]
        if !modifiers.isDisjoint(with: foreign) { return nil }
        var found: GameKeyCommand? = command(character: key, minefield: minefield)
        if found == nil && characters.count == 1, let typed = characters.first {
            found = command(character: typed, minefield: minefield)
        }
        guard let result = found else { return nil }
        if repeating {
            if case GameKeyCommand.move = result {
                return result
            }
            return nil
        }
        return result
    }

    private static func command(character: Character, minefield: Bool) -> GameKeyCommand? {
        if character == KeyEquivalent.upArrow.character { return GameKeyCommand.move(dx: 0, dy: -1) }
        if character == KeyEquivalent.downArrow.character { return GameKeyCommand.move(dx: 0, dy: 1) }
        if character == KeyEquivalent.leftArrow.character { return GameKeyCommand.move(dx: -1, dy: 0) }
        if character == KeyEquivalent.rightArrow.character { return GameKeyCommand.move(dx: 1, dy: 0) }
        if character == KeyEquivalent.delete.character || character == KeyEquivalent.deleteForward.character {
            return GameKeyCommand.erase
        }
        if minefield { return minefieldCommand(character: character) }
        if character == "n" || character == "N" { return GameKeyCommand.toggleNotes }
        if character.isASCII, let digit = character.wholeNumberValue {
            return digit == 0 ? GameKeyCommand.erase : GameKeyCommand.digit(digit)
        }
        return nil
    }

    /// The character keys of the minefield (M8c). There are no digits to enter and no notes, so 1-9 and N stay the
    /// system's; 0 is 擦除 as in the other modes.
    private static func minefieldCommand(character: Character) -> GameKeyCommand? {
        switch character {
        case "m", "M":
            return GameKeyCommand.mark(MineMark.mine)
        case "s", "S":
            return GameKeyCommand.mark(MineMark.safe)
        case "l", "L":
            return GameKeyCommand.toggleLatch
        case "0":
            return GameKeyCommand.erase
        default:
            return nil
        }
    }

    /// Runs `command` as the matching tap does. False (and nothing happens, not even idle-hint activity) while the
    /// gate is closed or there is no command; true = the key was ours.
    /// M / S differ from the 「雷」 / 「安全」 keys in one way: they mark the selected cell with 连点 on too
    /// (`GameModel.markCell`), where the on-screen keys only choose the tool; else arrows + M could never mark.
    @MainActor
    static func apply(_ command: GameKeyCommand?, open: Bool, to model: GameModel) -> Bool {
        guard open, let command = command else { return false }
        switch command {
        case .digit(let digit):
            model.input(digit: digit)
        case .move(let dx, let dy):
            model.moveSelection(dx: dx, dy: dy)
        case .erase:
            model.erase()
        case .toggleNotes:
            model.toggleNotes()
        case .undo:
            model.undo()
        case .mark(let mark):
            if let i = model.selected {
                model.markCell(mark, at: i)
            } else {
                model.mark(mark)
            }
        case .toggleLatch:
            model.toggleLatch()
        }
        return true
    }
}
