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
    /// The game clock (teach E4b, PLAN-e4 §8.2): runs only while the scene is active, no lesson sheet is open and the
    /// game is not stopped (frozen fixture, completed, closed).
    private(set) var clock: PlayClock
    private(set) var finalSeconds: Int = 0
    /// Sticky per-puzzle "a hint was used" flag: set by `hint()`, kept by `restart()`, persisted (streak rule D4).
    private(set) var assisted: Bool
    /// Computed once in `complete()`; the victory screen reads only this.
    private(set) var summary: CompletionSummary? = nil
    /// +1 whenever a placed digit fills the board while it is still wrong and 错误提示 is off (toast "还有错误").
    private(set) var noticeToken: Int = 0
    /// +1 per successful number-pad entry or erase (selection haptic).
    private(set) var inputTick: Int = 0
    /// +1 when the game is completed (the victory choreography key, APP-8).
    private(set) var completionTick: Int = 0
    /// A closed game (skipped or finished) never saves and never restarts its clock (PLAN-v2 §7.5).
    private(set) var isClosed: Bool = false
    /// Explain mode (teach E3, PLAN-teach §3.7); nil = the normal controls. Never saved (D9).
    private(set) var explain: ExplainModel? = nil
    /// The lesson sheet opened from explain mode (teach E4b, PLAN-e4 §8.1); the clock is paused while it is set.
    /// Never saved.
    private(set) var explainLesson: LessonLink? = nil
    /// Serial of explain traces (`ExplainModel.loadKey`); never repeats within a game.
    @ObservationIgnored private var explainSerial: Int = 0

    let request: GenerationRequest
    let baseSeed: UInt64
    /// Unix seconds when the game was first shown (history); nil for saves from before v0.3 and for fixtures.
    /// Kept by `restart()`.
    let startedAt: Int?
    let title: String
    /// Fixtures keep the clock stopped so screenshots are stable.
    let frozenClock: Bool
    /// Fixtures neither save nor record progress (unless `-uitest-record 1`).
    let persists: Bool
    /// Cage index per cell (killer), [] for classic.
    let cageOf: [Int]

    @ObservationIgnored private weak var app: AppModel?

    init(state: GameState, request: GenerationRequest, baseSeed: UInt64, startedAt: Int?, elapsedSeconds: Int,
         noteMode: Bool, selected: Int?, frozenClock: Bool, persists: Bool, assisted: Bool, app: AppModel?) {
        self.state = state
        self.assisted = assisted
        self.request = request
        self.baseSeed = baseSeed
        self.startedAt = startedAt
        self.clock = PlayClock(elapsedSeconds: elapsedSeconds, stopped: frozenClock)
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
                         baseSeed: generated.baseSeed, startedAt: AppModel.nowSeconds(), elapsedSeconds: 0,
                         noteMode: false, selected: nil, frozenClock: false, persists: true, assisted: false, app: app)
    }

    static func fromSave(_ save: SaveGame, app: AppModel) -> GameModel {
        return GameModel(state: save.state, request: save.request, baseSeed: save.baseSeed ?? 0,
                         startedAt: save.startedAt, elapsedSeconds: save.elapsedSeconds, noteMode: save.noteMode,
                         selected: save.selectedCell, frozenClock: false, persists: true, assisted: save.isAssisted,
                         app: app)
    }

    var isKiller: Bool {
        return state.puzzle.mode == GameMode.killer
    }

    private var highlightErrors: Bool {
        return app?.settings.highlightErrors ?? true
    }

    /// Infinite puzzles can be skipped (⋯ menu).
    var isInfinite: Bool {
        if case .infinite = request.source {
            return true
        }
        return false
    }

    // MARK: - Input

    func select(_ i: Int) {
        guard i >= 0 && i < 81 else { return }
        if selected != i {
            selected = i
        }
    }

    /// Number-pad tap: note toggle in note mode, otherwise set (or clear) the digit.
    /// Mistakes are always counted (silently when 错误提示 is off, PLAN-v2 §6).
    func input(digit: Int) {
        guard !isCompleted, let i = selected, digit >= 1, digit <= 9 else { return }
        let d = UInt8(digit)
        let notes: Bool = noteMode
        let changed: Bool
        if notes {
            changed = state.toggleNote(d, at: i)
        } else {
            changed = state.setValue(d, at: i, countMistake: true)
        }
        if changed {
            inputTick &+= 1
            // A real digit entry: not a note, and not the same digit toggled off.
            let placed: Bool = !notes && i < state.cells.count && state.cells[i].value != 0
            afterMutation(placedDigit: placed)
        }
    }

    func erase() {
        guard !isCompleted, let i = selected else { return }
        if state.erase(at: i) {
            inputTick &+= 1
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
            assisted = true
            afterMutation()
        }
    }

    // MARK: - Explain mode (teach E3, PLAN-teach D8, D9, §3.4, §3.5)

    /// 提示: opens explain mode on card 0 (APP-19, PLAN-explain-flow-v2 D4): the mistake card if the board has wrong
    /// digits, else the answer card for the next digit (or its only step card). Every open builds a new explanation
    /// of the board as it is now (no resume). Opening an unfinished game sets the sticky `assisted` flag and saves at
    /// once (D9); `hintsUsed` grows only with 「填入」. `focus` is the `-uitest-explain` hook.
    func openExplain(focus: Technique? = nil) {
        guard !isCompleted, explain == nil else { return }
        let values: [UInt8] = state.cells.map { (cell: CellState) -> UInt8 in cell.value }
        explainSerial += 1
        explain = ExplainModel(puzzle: state.puzzle, playerValues: values, focus: focus, loadKey: explainSerial)
        assisted = true
        save()
    }

    /// ✕: back to the normal controls; the player's board and notes were never touched.
    func closeExplain() {
        closeExplainLesson()
        explain = nil
    }

    /// 「教学 ›」 (teach E4b, PLAN-e4 §8.1, §8.2): opens the lesson of the current step's technique as a sheet. The
    /// clock folds and pauses, and the game is saved at once, so a force quit keeps the paused time. Explain state,
    /// the board, `assisted` and the hint count are untouched.
    func openExplainLesson() {
        guard explainLesson == nil, !isCompleted, let current = explain, let entry = current.lessonEntry else { return }
        explainLesson = LessonLink(lesson: entry.lesson, card: entry.card)
        clock.setLesson(open: true, at: Date())
        save()
    }

    /// Every dismissal of the lesson sheet (✕, swipe down, tap outside) ends here. The clock runs again only if the
    /// scene is active; repeated calls are no-ops.
    func closeExplainLesson() {
        guard explainLesson != nil else { return }
        explainLesson = nil
        clock.setLesson(open: false, at: Date())
    }

    /// 「从头讲」 / 「从当前讲」. Back to the current board starts afresh from the board as it is now (digits filled
    /// with 「填入」 since opening included, mistakes re-checked).
    func toggleExplainSource() {
        guard let current = explain else { return }
        explainSerial += 1
        if current.fromGivens {
            let values: [UInt8] = state.cells.map { (cell: CellState) -> UInt8 in cell.value }
            explain = ExplainModel(puzzle: state.puzzle, playerValues: values, focus: nil, loadKey: explainSerial)
        } else {
            current.toggleSource(newKey: explainSerial)
        }
    }

    /// The cell 「填入」 would fill: the current chapter's digit (APP-19: from any card of the chapter, the answer card
    /// included), from the current board only, while that cell is still editable and not yet correct (so
    /// `GameState.hint(preferred:)` fills exactly this cell).
    var explainApplyCell: Int? {
        guard !isCompleted, let current = explain, !current.fromGivens, !current.isMistakeCard,
              let placement = current.chapterTarget else { return nil }
        let i: Int = placement.cell
        guard i >= 0, i < 81, i < state.cells.count, i < state.puzzle.solution.count else { return nil }
        let cell: CellState = state.cells[i]
        if cell.isGiven || cell.isHinted || cell.value == state.puzzle.solution[i] {
            return nil
        }
        return i
    }

    /// 「填入」: places this chapter's digit as a hint (counted, not undoable), then moves to the next chapter's
    /// first card (APP-19). Completing the puzzle closes explain mode (see `complete()`).
    func applyExplainedStep() {
        guard let target = explainApplyCell, let current = explain else { return }
        guard let i = state.hint(preferred: target) else { return }
        selected = i
        assisted = true
        current.advanceAfterApply()
        afterMutation()
    }

    func toggleNotes() {
        noteMode.toggle()
        save()
    }

    func restart() {
        closeExplainLesson()
        explain = nil
        state.restart()
        selected = nil
        noteMode = false
        isCompleted = false
        showsCompletion = false
        finalSeconds = 0
        clock.restart(at: Date())
        save()
    }

    var canUndo: Bool {
        return !isCompleted && !state.undoStack.isEmpty
    }

    // MARK: - Timer

    /// Seconds played at `date`.
    func elapsed(at date: Date) -> Int {
        return clock.elapsed(at: date)
    }

    /// Scene active (load, foreground): the clock runs unless a lesson sheet is open or the game is stopped (frozen
    /// fixture, completed, closed), so becoming active while the sheet is up does not restart it (PLAN-e4 §8.2).
    func resume() {
        clock.setScene(active: true, at: Date())
    }

    /// Disappear / backgrounding: stops the clock and saves, refreshing home's `recent` board.
    func pause() {
        clock.setScene(active: false, at: Date())
        persist(refreshRecent: true)
    }

    /// Stops the clock; from now on the game never saves (skip). Call before its slot is cleared.
    func close() {
        clock.stop(at: Date())
        isClosed = true
    }

    // MARK: - Lifecycle

    /// Called once when a freshly generated game is shown.
    func didStart() {
        if persists {
            app?.recordStarted(request)
        }
        save()
    }

    /// `placedDigit` is true only for a real digit entry (number pad, not note mode, digit left in the cell):
    /// then a full but wrong board raises the "还有错误" notice when 错误提示 is off (F3). Erase, undo and hint
    /// never raise it.
    private func afterMutation(placedDigit: Bool = false) {
        if state.isComplete {
            complete()
            return
        }
        if placedDigit && state.isFull && !highlightErrors {
            noticeToken &+= 1
        }
        save()
    }

    private func complete() {
        closeExplainLesson()
        explain = nil
        let now: Date = Date()
        clock.stop(at: now)
        isCompleted = true
        finalSeconds = clock.elapsed(at: now)
        let hints: Int = state.hintsUsed
        let mistakes: Int = state.mistakes
        if let app = app {
            if persists {
                // Also retires the slot, once the outcome is on disk (fix-review H2).
                summary = app.recordCompleted(request, baseSeed: baseSeed, startedAt: startedAt,
                                              seconds: finalSeconds, hints: hints, mistakes: mistakes,
                                              assisted: assisted)
            } else {
                summary = app.previewSummary(request, seconds: finalSeconds, hints: hints, mistakes: mistakes,
                                             assisted: assisted)
            }
        } else {
            summary = CompletionSummary(seconds: finalSeconds, hints: hints, mistakes: mistakes, isNewBestTime: false,
                                        hadBestTime: false, streak: nil, isNewBestStreak: false)
        }
        isClosed = true
        completionTick &+= 1
        showsCompletion = true
    }

    /// Writes this game's save slot (not for fixtures, finished or closed games). `recent` is not refreshed
    /// unless the slot changed (see `AppModel.storeSave`).
    func save() {
        persist(refreshRecent: false)
    }

    private func persist(refreshRecent: Bool) {
        guard persists, !isCompleted, !isClosed, let app = app else { return }
        let current: SaveGame = snapshot()
        app.storeSave(current, refreshRecent: refreshRecent)
    }

    /// The `SaveGame` of this game as it is now (what `persist` writes; 跳过 also hands it to the history after
    /// `close()`). No guards: a closed game still has a snapshot.
    func snapshot() -> SaveGame {
        return SaveGame(request: request, baseSeed: baseSeed, state: state, elapsedSeconds: elapsed(at: Date()),
                        noteMode: noteMode, selectedCell: selected, assisted: assisted, startedAt: startedAt)
    }

    // MARK: - Presentation

    func displays(highlightErrors showWrong: Bool) -> [CellDisplay] {
        let cells: [CellState] = state.cells
        let sel: Int? = selected
        var selectedValue: UInt8 = 0
        if let s = sel, s < cells.count {
            selectedValue = cells[s].value
        }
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
            // 错误提示 off = paper mode: nothing is red, not even rule conflicts (PLAN-v2 §6).
            var isError = false
            if showWrong && cell.value != 0 && !cell.isGiven && !cell.isHinted {
                isError = state.isWrong(i)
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
