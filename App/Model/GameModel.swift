import Foundation
import Observation
import SudokuCore

/// Cell background highlight, highest priority first.
enum CellFill: Equatable {
    case selected
    case sameDigit
    case peer
    case none
}

enum DigitStyle: Equatable {
    case given
    case user
    case hinted
}

/// Precomputed, comparable presentation of one cell.
struct CellDisplay: Equatable {
    let index: Int
    let value: UInt8
    let notes: UInt16
    let style: DigitStyle
    let isError: Bool
    let fill: CellFill
    /// Value of the selected cell (0 = none); matching notes are accented.
    let accentDigit: UInt8
    let isSelected: Bool

    var row: Int { return index / 9 + 1 }
    var col: Int { return index % 9 + 1 }

    var noteDigits: [Int] {
        var list: [Int] = []
        for d in 1...9 where notes & (UInt16(1) << UInt16(d - 1)) != 0 {
            list.append(d)
        }
        return list
    }
}

/// View model of one game (wraps the Core `GameState`).
@MainActor
@Observable
final class GameModel {
    private(set) var state: GameState
    private(set) var selected: Int?
    private(set) var noteMode: Bool
    private(set) var isCompleted: Bool = false
    var showsCompletion: Bool = false
    private(set) var elapsedBase: TimeInterval
    private(set) var runningSince: Date? = nil
    private(set) var finalSeconds: Int = 0

    let request: GenerationRequest
    let baseSeed: UInt64
    let title: String
    /// Fixtures keep the clock stopped so screenshots are stable.
    let frozenClock: Bool
    /// Fixtures neither save nor record progress.
    let persists: Bool
    /// Cage index per cell (killer), [] for classic.
    let cageOf: [Int]

    @ObservationIgnored private weak var app: AppModel?

    init(state: GameState, request: GenerationRequest, baseSeed: UInt64, elapsedSeconds: Int,
         noteMode: Bool, selected: Int?, frozenClock: Bool, persists: Bool, app: AppModel?) {
        self.state = state
        self.request = request
        self.baseSeed = baseSeed
        self.elapsedBase = TimeInterval(max(0, elapsedSeconds))
        self.noteMode = noteMode
        if let s = selected, s >= 0, s < 81 {
            self.selected = s
        } else {
            self.selected = nil
        }
        self.frozenClock = frozenClock
        self.persists = persists
        self.title = S.gameTitle(request)
        self.cageOf = state.puzzle.cageIndexByCell()
        self.app = app
    }

    static func fromGenerated(_ generated: GeneratedPuzzle, app: AppModel) -> GameModel {
        return GameModel(state: GameState(puzzle: generated.puzzle), request: generated.request,
                         baseSeed: generated.baseSeed, elapsedSeconds: 0, noteMode: false, selected: nil,
                         frozenClock: false, persists: true, app: app)
    }

    static func fromSave(_ save: SaveGame, app: AppModel) -> GameModel {
        return GameModel(state: save.state, request: save.request, baseSeed: save.baseSeed ?? 0,
                         elapsedSeconds: save.elapsedSeconds, noteMode: save.noteMode, selected: save.selectedCell,
                         frozenClock: false, persists: true, app: app)
    }

    var isKiller: Bool {
        return state.puzzle.mode == GameMode.killer
    }

    private var highlightErrors: Bool {
        return app?.settings.highlightErrors ?? true
    }

    // MARK: - Input

    func select(_ i: Int) {
        guard i >= 0 && i < 81 else { return }
        if selected != i {
            selected = i
        }
    }

    /// Number-pad tap: note toggle in note mode, otherwise set (or clear) the digit.
    func input(digit: Int) {
        guard !isCompleted, let i = selected, digit >= 1, digit <= 9 else { return }
        let d = UInt8(digit)
        let changed: Bool
        if noteMode {
            changed = state.toggleNote(d, at: i)
        } else {
            changed = state.setValue(d, at: i, countMistake: highlightErrors)
        }
        if changed {
            afterMutation()
        }
    }

    func erase() {
        guard !isCompleted, let i = selected else { return }
        if state.erase(at: i) {
            afterMutation()
        }
    }

    func undo() {
        guard !isCompleted else { return }
        if let i = state.undo() {
            selected = i
            afterMutation()
        }
    }

    func hint() {
        guard !isCompleted else { return }
        if let i = state.hint(preferred: selected) {
            selected = i
            afterMutation()
        }
    }

    func toggleNotes() {
        noteMode.toggle()
        save()
    }

    func restart() {
        state.restart()
        selected = nil
        noteMode = false
        isCompleted = false
        showsCompletion = false
        finalSeconds = 0
        elapsedBase = 0
        if runningSince != nil {
            runningSince = Date()
        }
        save()
    }

    var canUndo: Bool {
        return !isCompleted && !state.undoStack.isEmpty
    }

    // MARK: - Timer

    /// Seconds played at `date`.
    func elapsed(at date: Date) -> Int {
        var total: TimeInterval = elapsedBase
        if let since = runningSince {
            total += max(0, date.timeIntervalSince(since))
        }
        return Int(total)
    }

    func resume() {
        guard !frozenClock, !isCompleted, runningSince == nil else { return }
        runningSince = Date()
    }

    func pause() {
        foldClock()
        save()
    }

    private func foldClock() {
        if let since = runningSince {
            elapsedBase += max(0, Date().timeIntervalSince(since))
            runningSince = nil
        }
    }

    // MARK: - Lifecycle

    /// Called once when a freshly generated game is shown.
    func didStart() {
        if persists {
            app?.recordStarted(request)
        }
        save()
    }

    private func afterMutation() {
        if state.isComplete {
            complete()
        } else {
            save()
        }
    }

    private func complete() {
        foldClock()
        isCompleted = true
        finalSeconds = Int(elapsedBase)
        if persists, let app = app {
            app.recordCompleted(request, seconds: finalSeconds, hints: state.hintsUsed)
            app.clearSave()
        }
        showsCompletion = true
    }

    /// Writes the single save slot (not for fixtures or finished games).
    func save() {
        guard persists, !isCompleted, let app = app else { return }
        let snapshot = SaveGame(request: request, baseSeed: baseSeed, state: state,
                                elapsedSeconds: elapsed(at: Date()), noteMode: noteMode, selectedCell: selected)
        app.storeSave(snapshot)
    }

    // MARK: - Presentation

    func displays(highlightErrors showWrong: Bool) -> [CellDisplay] {
        let cells: [CellState] = state.cells
        let sel: Int? = selected
        var selectedValue: UInt8 = 0
        if let s = sel, s < cells.count {
            selectedValue = cells[s].value
        }
        let conflicts: [Bool] = showWrong ? [] : state.conflictMask()
        var result: [CellDisplay] = []
        result.reserveCapacity(81)
        for i in 0..<min(81, cells.count) {
            let cell = cells[i]
            let style: DigitStyle
            if cell.isGiven {
                style = DigitStyle.given
            } else if cell.isHinted {
                style = DigitStyle.hinted
            } else {
                style = DigitStyle.user
            }
            var isError = false
            if cell.value != 0 && !cell.isGiven && !cell.isHinted {
                if showWrong {
                    isError = state.isWrong(i)
                } else if i < conflicts.count {
                    isError = conflicts[i]
                }
            }
            let fill = fillFor(i, selected: sel, selectedValue: selectedValue, value: cell.value)
            result.append(CellDisplay(index: i, value: cell.value, notes: cell.notes, style: style,
                                      isError: isError, fill: fill, accentDigit: selectedValue,
                                      isSelected: sel == i))
        }
        return result
    }

    private func fillFor(_ i: Int, selected sel: Int?, selectedValue: UInt8, value: UInt8) -> CellFill {
        guard let s = sel else { return CellFill.none }
        if i == s { return CellFill.selected }
        if selectedValue != 0 && value == selectedValue { return CellFill.sameDigit }
        if Board.rowOf[i] == Board.rowOf[s] || Board.colOf[i] == Board.colOf[s] || Board.boxOf[i] == Board.boxOf[s] {
            return CellFill.peer
        }
        if cageOf.count == 81 && cageOf[i] == cageOf[s] {
            return CellFill.peer
        }
        return CellFill.none
    }
}
