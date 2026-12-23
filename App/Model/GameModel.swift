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
    /// Value of the selected cell where this cell shows it as a note; 0 = none (no digit selected, a filled cell, or
    /// no such note). The matching note is accented.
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

/// The idle hint on screen (APP-18, PLAN-idle-hint §3, §6). Never saved.
struct IdleHintState {
    /// +1 per shown hint within a game (the flash trigger and the VoiceOver announcement key).
    let serial: Int
    let hint: NextHint
    /// Cells that flash: the named cell, or the wrong cells while 错误提示 is on; none in paper mode.
    let flash: [Int]
    /// The explanation the trace was computed for (placement only), opened by a tap with no spinner.
    let preloaded: ExplainData?
    /// Minefield: the explanation the hint was computed from (placement only); `preloaded` is nil there.
    let minePreloaded: MineExplainData?
    /// The 81 values `hint` and the preloaded explanation were computed from.
    let values: [UInt8]

    init(serial: Int, hint: NextHint, flash: [Int], preloaded: ExplainData?, minePreloaded: MineExplainData? = nil,
         values: [UInt8]) {
        self.serial = serial
        self.hint = hint
        self.flash = flash
        self.preloaded = preloaded
        self.minePreloaded = minePreloaded
        self.values = values
    }

    /// Cells to flash for `hint` (PLAN-idle-hint §5; KT): a placement flashes its cell; wrong digits flash only while
    /// 错误提示 is on (paper mode never reveals where a mistake is); nothing otherwise.
    static func flashCells(_ hint: NextHint, highlightErrors: Bool) -> [Int] {
        switch hint {
        case .placement(_, let cell, _):
            return [cell]
        case .mistakes(let cells):
            return highlightErrors ? cells : []
        case .none:
            return []
        }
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
    /// +1 per 撤销, 笔记, 连点, 自动笔记, 自动标安全 and 填入 that did something, a whole batch counting once (polish P11, B13:
    /// selection haptic). Apart from `inputTick`, which counts only the player's own entries.
    private(set) var actionTick: Int = 0
    /// Unit sweeps in placement order (improvement plan A1-2). A digit starts a sweep when it leaves a row, column
    /// or box with nine different digits. Sweeps expire individually and are never saved.
    private(set) var unitSweeps: [UnitSweep] = []
    /// +1 per unit sweep (its serial; also the haptic trigger). Never reset within a game model.
    private(set) var unitSweepSerial: Int = 0
    /// The wave in which the board shows the last move (polish P8, B7): set only by 「自动笔记」 and 「自动标安全」 with
    /// motion on, nil again with the next move of any kind, undo included. Never saved.
    private(set) var cascade: BoardCascade? = nil
    /// +1 when the game is completed (the victory choreography key, APP-8).
    private(set) var completionTick: Int = 0
    /// A closed game (skipped or finished) never saves and never restarts its clock (PLAN-v2 §7.5).
    private(set) var isClosed: Bool = false
    /// Explain mode (teach E3, PLAN-teach §3.7); nil = the normal controls. Never saved (D9).
    private(set) var explain: ExplainModel? = nil
    /// Minefield explain mode (minefield M7); nil = the normal controls. Always nil in the sudoku modes, as `explain`
    /// is always nil in minefield. Never saved.
    private(set) var mineExplain: MineExplainModel? = nil
    /// The lesson sheet opened from explain mode (teach E4b, PLAN-e4 §8.1); the clock is paused while it is set.
    /// Never saved.
    private(set) var explainLesson: LessonLink? = nil
    /// Serial of explain traces (`ExplainModel.loadKey`); never repeats within a game.
    @ObservationIgnored private var explainSerial: Int = 0
    /// +1 on every input (`noteActivity`); part of `GameContent`'s idle-hint task key (APP-18).
    private(set) var idleSerial: Int = 0
    /// The idle hint on screen (APP-18); nil = none. Never saved.
    private(set) var idleHint: IdleHintState? = nil
    /// The idle-hint countdown (wall clock, `IdleHintTimer`). Read only by the idle-hint task, never by a view.
    @ObservationIgnored private(set) var idleTimer: IdleHintTimer
    @ObservationIgnored private var idleShownCount: Int = 0
    /// The game screen is on screen (APP-18 idle-hint gate; its view can stay alive in a hidden tab). Set by
    /// `IdleHintHost`'s appearance callbacks and by the lesson sheet's dismissal (APP-18 re-review B1).
    private(set) var idleScreenVisible: Bool = false
    /// This model instance's identity, shown only to UI tests (`GameContent`'s `uitest_game_model` probe), so `test23`
    /// can tell that a rotation kept the same game model, not just a capsule with the same serial (APP-18 re-review 2
    /// N3). Never saved.
    let testInstanceID: String = UUID().uuidString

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
    /// The typed minefield puzzle (minefield M6), computed once: nil in the sudoku modes.
    let mineBoard: MinefieldBoard?
    /// 「连点」 (minefield M6, K-M4: offered, off by default): a tap on an unknown cell applies `mineTool`. In memory
    /// only; never saved.
    private(set) var mineLatch: Bool = false
    /// The last tool used (「雷」 or 「安全」): what 连点 applies. In memory only.
    private(set) var mineTool: MineMark = MineMark.mine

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
        self.mineBoard = state.minefieldBoard
        // UI tests: `-uitest-idle-hint <seconds>` (without it the hint is off there, `IdleHintGate`).
        self.idleTimer = IdleHintTimer(delay: app?.config.idleHintSeconds ?? IdleHintTimer.defaultDelay)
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

    /// The minefield mode (M6): its own board, rails and controls; no number pad or notes. Its explain mode is
    /// `mineExplain` (M7).
    var isMinefield: Bool {
        return state.puzzle.mode == GameMode.minefield
    }

    /// Explain mode is open, of either kind (M7 plan §3.1). In Classic and Killer this is `explain != nil`.
    var explainOpen: Bool {
        return explain != nil || mineExplain != nil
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
        noteActivity()
        guard i >= 0 && i < 81 else { return }
        if selected != i {
            selected = i
        }
    }

    /// Hardware arrow key (improvement plan A2-2): the selection moves one cell and stops at the board's edge (no
    /// wrap). With nothing selected the centre cell (r5c5) becomes the selection. Goes through `select`, so it is
    /// activity like a tap on a cell, and like a tap it changes no game state and saves nothing.
    func moveSelection(dx: Int, dy: Int) {
        guard let i = selected else {
            select(GameModel.centreCell)
            return
        }
        let col: Int = min(max(i % 9 + dx, 0), 8)
        let row: Int = min(max(i / 9 + dy, 0), 8)
        select(row * 9 + col)
    }

    /// r5c5, where the first arrow key starts when no cell is selected.
    static let centreCell: Int = 40

    /// Number-pad tap: note toggle in note mode, otherwise set (or clear) the digit.
    /// Mistakes are always counted (silently when 错误提示 is off, PLAN-v2 §6).
    func input(digit: Int) {
        noteActivity()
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
            let placed: Bool = !notes && i < state.cells.count && state.cells[i].value != 0
            afterMutation(placedCell: placed ? i : nil, fromPad: true)
        }
    }

    func erase() {
        noteActivity()
        guard !isCompleted, let i = selected else { return }
        let previousMines = mineMarkCount
        if state.erase(at: i) {
            inputTick &+= 1
            afterMutation(previousMines: previousMines)
        }
    }

    func undo() {
        noteActivity()
        guard !isCompleted else { return }
        let previousMines = mineMarkCount
        if let i = state.undo() {
            selected = i
            actionTick &+= 1
            dropWaitingSweep()
            afterMutation(previousMines: previousMines)
        }
    }

    func hint() {
        noteActivity()
        guard !isCompleted else { return }
        if let i = state.hint(preferred: selected) {
            selected = i
            assisted = true
            afterMutation(placedCell: i)
        }
    }

    // MARK: - Explain mode (teach E3, PLAN-teach D8, D9, §3.4, §3.5)

    /// 提示: opens explain mode on card 0 (APP-19, PLAN-explain-flow-v2 D4): the mistake card if the board has wrong
    /// digits, else the answer card for the next digit (or its only step card). Every open builds a new explanation
    /// of the board as it is now (no resume). Opening an unfinished game sets the sticky `assisted` flag and saves at
    /// once (D9); `hintsUsed` grows only with 「填入」. `focus` is the `-uitest-explain` hook. `preloaded` (APP-18, the
    /// idle hint's tap) is the explanation already computed for the board; it is used only while the board still
    /// holds exactly the 81 digits it was computed from, so it opens on card 0 with no spinner. Otherwise the
    /// explanation is computed as for 提示.
    func openExplain(focus: Technique? = nil, preloaded: (data: ExplainData, values: [UInt8])? = nil) {
        if isMinefield {
            // Minefield (M7d): 提示 opens the minefield explanation, never the sudoku one. `focus` (a sudoku
            // technique) and a sudoku `preloaded` do not apply.
            openMineExplain()
            return
        }
        noteActivity()
        guard !isCompleted, !explainOpen else { return }
        let values: [UInt8] = currentValues
        var ready: ExplainData? = nil
        if let pre = preloaded, focus == nil, pre.values == values {
            ready = pre.data
        }
        explainSerial += 1
        explain = ExplainModel(puzzle: state.puzzle, playerValues: values, focus: focus, loadKey: explainSerial,
                               preloaded: ready)
        assisted = true
        save()
    }

    /// Minefield 提示 (M7, plan §3.2): opens the minefield explain mode on card 0: the mistake card if the board has
    /// wrong marks, else the first hint step. Like `openExplain`: every open explains the board as it is now, sets the
    /// sticky `assisted` flag and saves at once; `hintsUsed` grows only with 「填入」. `preloaded` (the idle hint's, M7e)
    /// is used only while the board still holds exactly the 81 values it was computed from. No-op in the sudoku
    /// modes, after completion and while explain mode is open. The 提示 key reaches it through `openExplain` (M7d).
    func openMineExplain(preloaded: (data: MineExplainData, values: [UInt8])? = nil) {
        noteActivity()
        guard !isCompleted, !explainOpen, let board = mineBoard else { return }
        let values: [UInt8] = currentValues
        var ready: MineExplainData? = nil
        if let pre = preloaded, pre.values == values {
            ready = pre.data
        }
        explainSerial += 1
        mineExplain = MineExplainModel(board: board, playerValues: values, loadKey: explainSerial, preloaded: ready)
        assisted = true
        save()
    }

    /// ◀ ▶ ⏭ of the explain panel: activity before anything else (APP-18 D1, re-review R3), then the move.
    func explainGoBack() {
        noteActivity()
        explain?.goBack()
        mineExplain?.goBack()
    }

    func explainGoForward() {
        noteActivity()
        explain?.goForward()
        mineExplain?.goForward()
    }

    func explainNextDigit() {
        noteActivity()
        explain?.goToNextDigit()
    }

    /// The 81 digits on the board (0 = empty).
    private var currentValues: [UInt8] {
        return state.cells.map { (cell: CellState) -> UInt8 in cell.value }
    }

    // MARK: - Idle hint (APP-18, PLAN-idle-hint §2, §3, §6)

    /// Any input on the game screen (D1): called first in every input method, before its guards. Hides a shown hint
    /// and starts a new quiet stretch. Changes nothing else (nothing is saved).
    func noteActivity() {
        idleSerial &+= 1
        if idleHint != nil {
            idleHint = nil
        }
        idleTimer.activity(at: Date())
    }

    /// The idle-hint task reports the gate (`IdleHintGate`). Losing eligibility hides the hint and stops the
    /// countdown; gaining it starts a fresh countdown at `date`.
    func setIdleEligible(_ eligible: Bool, at date: Date) {
        if !eligible && idleHint != nil {
            idleHint = nil
        }
        idleTimer.setEligible(eligible, at: date)
    }

    /// The idle-hint task (`IdleHintHost.run`) reports its key's eligibility. A cancelled task reports nothing in
    /// either direction (APP-18 re-review B1): a newer task, or the synchronous loss on departure
    /// (`idleScreenDisappeared`), already did, and a late report could clear or restart that newer countdown.
    /// Returns true when the countdown runs (eligible, with a deadline).
    func reportIdleEligibility(_ eligible: Bool, cancelled: Bool, at date: Date) -> Bool {
        if cancelled { return false }
        setIdleEligible(eligible, at: date)
        return eligible && idleTimer.deadline != nil
    }

    /// The game screen appeared (`IdleHintHost.onAppear`).
    func idleScreenAppeared() {
        if !idleScreenVisible {
            idleScreenVisible = true
        }
    }

    /// The game screen went away (`IdleHintHost.onDisappear`): not visible, and the loss is reported at once, so a
    /// game that is left (and kept alive) comes back with no stale capsule and no overdue deadline (APP-18 review B1).
    func idleScreenDisappeared(at date: Date) {
        if idleScreenVisible {
            idleScreenVisible = false
        }
        setIdleEligible(false, at: date)
    }

    /// The lesson sheet was dismissed (`GameContent`'s `onDismiss`): closes it, and only if this game is still the
    /// active destination (`isActiveDestination`, for this game's own launch) marks the screen visible again, in case
    /// presenting the sheet made the screen disappear without a matching appearance (APP-18 re-review B1), and runs
    /// the clock again while the scene is active. The same result decides both, so a game whose route was replaced
    /// (another game on top, another tab, home) stays invisible with its clock paused (APP-18 re-review 2 B1).
    /// Explain mode, from which the sheet was opened, is still open, so the gate stays closed until ✕.
    func lessonSheetDismissed(isActiveDestination: Bool, sceneActive: Bool) {
        guard isActiveDestination else {
            // Off screen: invisible, and the clock stays paused, whatever order the sheet's callbacks and the screen's
            // disappearance came in (the scene flag is cleared before the lesson flag, so it cannot run for a moment).
            // Coming back makes it visible and runs the clock again (`IdleHintHost.onAppear`, `GameView`'s task).
            let now: Date = Date()
            clock.setScene(active: false, at: now)
            closeExplainLesson()
            idleScreenDisappeared(at: now)
            return
        }
        // This game's own route: closed through the destination-and-scene check (APP-18 re-review 4 R5-2), so a scene
        // that went inactive before its `pause()` arrived cannot run the clock for a moment either.
        closeLessonSheet(isActiveDestination: true, sceneActive: sceneActive)
        idleScreenAppeared()
        if sceneActive {
            resume()
        }
    }

    /// The game screen of `launch` is the active destination: the 游戏 tab is selected and the top of its stack is
    /// this very game (`Route.game(launch)`; game screens are identified by their launch, `.id(launch)`), not merely
    /// some game (APP-18 re-review 2 B1).
    static func isActiveDestination(tab: AppTab, path: [Route], launch: GameLaunch) -> Bool {
        guard tab == AppTab.play, let last = path.last else { return false }
        return last == Route.game(launch)
    }

    /// When the next hint is due (nil: not eligible, or one is showing, or nothing to show until the next activity).
    var idleDeadline: Date? {
        return idleTimer.deadline
    }

    /// The countdown ran out (the task's sleep ended): builds the hint (D5). Wrong digits are shown at once; otherwise
    /// the explanation of the board is computed off the main actor (`ExplainLoader`, cancelled with the calling task)
    /// and kept for the tap. A result is dropped if anything happened meanwhile (`idleSerial`), the task was cancelled
    /// or the game changed state. Nothing here counts as help, and nothing is saved.
    func idleFire(now: Date) async {
        guard idleTimer.isDue(at: now), idleHint == nil, !isCompleted, !explainOpen else { return }
        let serial: Int = idleSerial
        let values: [UInt8] = currentValues
        if isMinefield {
            await idleFireMine(serial: serial, values: values)
            return
        }
        let puzzle: Puzzle = state.puzzle
        if case .wrong(let cells) = Explainer.check(values, puzzle: puzzle) {
            showIdleHint(NextHint.mistakes(cells), preloaded: nil, values: values)
            return
        }
        let loaded: ExplainData? = await ExplainLoader.load(puzzle: puzzle, values: values)
        guard !Task.isCancelled, serial == idleSerial, idleHint == nil, !isCompleted, !explainOpen,
              idleTimer.deadline != nil else { return }
        guard let data = loaded else { return }
        let hint: NextHint = NextHint.make(puzzle: puzzle, values: values, trace: data.trace)
        switch hint {
        case .placement:
            showIdleHint(hint, preloaded: data, values: values)
        case .mistakes:
            showIdleHint(hint, preloaded: nil, values: values)
        case .none:
            idleTimer.suppress()
        }
    }

    /// The minefield branch of `idleFire` (M7 plan §3.3), under the same rules: wrong marks give 「还有错误」 at once;
    /// otherwise the hint is the first hint step of the board's trace (`NextHint.makeMine`; routine "the rest is
    /// safe" steps are skipped), named by its lowest conclusion cell, and the explanation is kept for the tap.
    private func idleFireMine(serial: Int, values: [UInt8]) async {
        guard let board = mineBoard else { return }
        if case .wrong(let cells) = MineExplainer.check(values, board: board) {
            showIdleHint(NextHint.mistakes(cells), preloaded: nil, values: values)
            return
        }
        let loaded: MineExplainData? = await ExplainLoader.loadMine(board: board, values: values)
        guard !Task.isCancelled, serial == idleSerial, idleHint == nil, !isCompleted, !explainOpen,
              idleTimer.deadline != nil else { return }
        guard let data = loaded else { return }
        let hint: NextHint = NextHint.makeMine(board: board, values: values, trace: data.trace)
        switch hint {
        case .placement:
            showIdleHint(hint, preloaded: nil, minePreloaded: data, values: values)
        case .mistakes:
            showIdleHint(hint, preloaded: nil, values: values)
        case .none:
            idleTimer.suppress()
        }
    }

    private func showIdleHint(_ hint: NextHint, preloaded: ExplainData?, minePreloaded: MineExplainData? = nil,
                              values: [UInt8]) {
        idleTimer.markShown()
        idleShownCount &+= 1
        let cells: [Int] = IdleHintState.flashCells(hint, highlightErrors: highlightErrors)
        idleHint = IdleHintState(serial: idleShownCount, hint: hint, flash: cells, preloaded: preloaded,
                                 minePreloaded: minePreloaded, values: values)
    }

    /// Tap on the capsule (D9, D10): exactly 提示 (sticky `assisted`, save; `hintsUsed` only with 「填入」), opening on
    /// card 0 with the hint's explanation when it still fits the board.
    func openIdleHint() {
        if isMinefield {
            var ready: (data: MineExplainData, values: [UInt8])? = nil
            if let shown = idleHint, let data = shown.minePreloaded {
                ready = (data: data, values: shown.values)
            }
            openMineExplain(preloaded: ready)
            return
        }
        var pre: (data: ExplainData, values: [UInt8])? = nil
        if let shown = idleHint, let data = shown.preloaded {
            pre = (data: data, values: shown.values)
        }
        openExplain(focus: nil, preloaded: pre)
    }

    /// VoiceOver escape on the capsule: counts as activity (the hint goes, a new quiet stretch starts).
    func dismissIdleHint() {
        noteActivity()
    }

    /// ✕: back to the normal controls; the player's board and notes were never touched. Activity, like every explain
    /// key (APP-18 D1, re-review R3).
    func closeExplain() {
        noteActivity()
        closeExplainLesson()
        explain = nil
        mineExplain = nil
    }

    /// 「教学 ›」 (teach E4b, PLAN-e4 §8.1, §8.2): opens the lesson of the current step's technique as a sheet. The
    /// clock folds and pauses, and the game is saved at once, so a force quit keeps the paused time. Explain state,
    /// the board, `assisted` and the hint count are untouched.
    func openExplainLesson() {
        noteActivity()
        guard explainLesson == nil, !isCompleted, let current = explain, let entry = current.lessonEntry else { return }
        explainLesson = LessonLink(lesson: entry.lesson, card: entry.card)
        clock.setLesson(open: true, at: Date())
        save()
    }

    /// The game screen closes the lesson (the sheet's binding, its ✕, a quick action; APP-18 re-review 3 R4-1): as in
    /// `lessonSheetDismissed`, the clock may run again only while this game is the active destination and the scene
    /// is active. Otherwise the scene flag is cleared first, so closing the lesson cannot restart the clock, not even
    /// for the moment before the screen's `onDisappear` or the sheet's `onDismiss`; coming back runs it again
    /// (`GameView`'s appearance and scene handling, or `lessonSheetDismissed` on this game's own route).
    func closeLessonSheet(isActiveDestination: Bool, sceneActive: Bool) {
        if !isActiveDestination || !sceneActive {
            clock.setScene(active: false, at: Date())
        }
        closeExplainLesson()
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
        noteActivity()
        if let mine = mineExplain {
            // Minefield (M7 decision 2): the same rule. 「从头讲」 keeps the model and explains from the open cells;
            // 「从当前讲」 is a new explanation of the board as it is now.
            guard let board = mineBoard else { return }
            explainSerial += 1
            if mine.fromGivens {
                mineExplain = MineExplainModel(board: board, playerValues: currentValues, loadKey: explainSerial)
            } else {
                mine.toggleSource(newKey: explainSerial)
            }
            return
        }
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
        noteActivity()
        guard let target = explainApplyCell, let current = explain else { return }
        guard let i = state.hint(preferred: target) else { return }
        selected = i
        assisted = true
        actionTick &+= 1
        current.noteCorrected(i)
        current.advanceAfterApply()
        afterMutation(placedCell: i)
    }

    /// The cells the minefield 「填入」 would write: the conclusions of the current hint step that are still editable
    /// and do not yet hold their answer (a wrong mark on one is overwritten). [] on the mistake card, while loading,
    /// when told from the open cells (decision 2), after completion and when every conclusion is already there: the
    /// ✓ key is then disabled (and hidden while `MineExplainModel.showsApply` is false).
    var mineExplainApplyCells: [Int] {
        guard !isCompleted, let current = mineExplain, state.puzzle.solution.count == 81,
              state.cells.count == 81 else { return [] }
        var result: [Int] = []
        for i in current.applyCells where i >= 0 && i < 81 && !result.contains(i) {
            if state.isEditable(i) && state.cells[i].value != state.puzzle.solution[i] {
                result.append(i)
            }
        }
        return result
    }

    /// Minefield 「填入」 (M7, plan §3.2): writes every conclusion of the current hint step as one hint (counted once,
    /// not undoable, `GameState.applyMineHint`), selects the first cell written and moves to the next card. Units
    /// the step resolves sweep once. Completing the puzzle closes explain mode (see `complete()`).
    func applyMineExplainedStep() {
        noteActivity()
        let targets: [Int] = mineExplainApplyCells
        guard !targets.isEmpty, let current = mineExplain else { return }
        let previousMines = mineMarkCount
        let changed: [Int] = state.applyMineHint(cells: targets)
        guard let first = changed.first else { return }
        selected = first
        assisted = true
        actionTick &+= 1
        current.noteApplied(changed)
        current.advanceAfterApply()
        afterMutation(previousMines: previousMines)
        startMineSweep(afterMarking: changed)
    }

    func toggleNotes() {
        noteActivity()
        // Minefield has no notes (D12): the N key and a stale call change nothing.
        guard !isMinefield else { return }
        noteMode.toggle()
        actionTick &+= 1
        save()
    }

    /// Notes of the selected cell (bit d-1 = digit d); 0 with no selection or a cell that shows a digit. In note
    /// mode the number pad tints the keys of these digits (improvement plan A2-1).
    var selectedNotes: UInt16 {
        guard let i = selected, i >= 0, i < state.cells.count else { return 0 }
        let cell: CellState = state.cells[i]
        return cell.value == 0 ? cell.notes : 0
    }

    /// Digit `digit` is pencilled in the selected cell.
    func isNotedInSelection(_ digit: Int) -> Bool {
        guard digit >= 1, digit <= 9 else { return false }
        return selectedNotes & (UInt16(1) << UInt16(digit - 1)) != 0
    }

    /// 自动笔记 can do something now: not after completion and not in explain mode (which shows its own board).
    var canAutoNote: Bool {
        return !isCompleted && !explainOpen && !isMinefield
    }

    /// ⋯ → 「自动笔记」 (improvement plan A4-1, K12): the candidates of every empty cell by the row / column / box /
    /// cage rule, as one undo entry. It shows nothing the board does not, so it is not help: `assisted`, the hint
    /// count, the mistakes, the selection and note mode are untouched (the 「无提示」 star and the streak stay).
    /// `motion` (`BoardMotion.isOn`): the board shows the notes in a wave (`cascade`); false = all at once.
    func autoNotes(motion: Bool = false) {
        noteActivity()
        guard canAutoNote else { return }
        if state.fillAllNotes(primary: selected) {
            actionTick &+= 1
            afterMutation(cascade: motion ? BoardCascade(cells: lastChangedCells) : nil)
        }
    }

    func restart() {
        noteActivity()
        closeExplainLesson()
        explain = nil
        mineExplain = nil
        state.restart()
        selected = nil
        unitSweeps.removeAll()
        cascade = nil
        noteMode = false
        if isMinefield {
            mineLatch = false
            mineTool = .mine
        }
        isCompleted = false
        showsCompletion = false
        finalSeconds = 0
        clock.restart(at: Date())
        save()
    }

    var canUndo: Bool {
        return !isCompleted && !state.undoStack.isEmpty
    }

    // MARK: - Minefield input (M6, plan §1.4, §5.6, D5)

    /// A tap on a minefield cell: selects it; with 连点 on, an unknown (unmarked, editable) cell also gets the current
    /// tool's mark (`mineTool`). Open cells, marked cells and hinted cells are only selected.
    func tapMineCell(_ i: Int) {
        select(i)
        guard isMinefield, mineLatch, !isCompleted, i >= 0, i < state.cells.count else { return }
        let cell: CellState = state.cells[i]
        guard state.isEditable(i), cell.value == 0 else { return }
        applyMark(mineTool, at: i)
    }

    /// 「雷」 / 「安全」 key. 连点 off: marks the selected cell (pressing the mark it already carries clears it,
    /// `GameState.setMark`) and remembers the tool. 连点 on: only chooses the tool, which the next taps on unknown
    /// cells apply (so switching tools never re-marks the cell tapped last). A wrong mark counts a mistake (D8).
    func mark(_ mark: MineMark) {
        noteActivity()
        guard isMinefield, mark != MineMark.unknown, canMarkSelection else { return }
        if mineTool != mark {
            mineTool = mark
        }
        if mineLatch { return }
        guard !isCompleted, let i = selected else { return }
        applyMark(mark, at: i)
    }

    /// Marks cell `i` directly, whatever 连点 is set to (M8c): the hardware keys M / S (on the selected cell) and the
    /// VoiceOver actions of a cell (`MineCellAction`). Selects the cell, then marks it as the tool keys do: the mark
    /// it already carries is cleared, `.unknown` clears any mark, the tool is remembered, a wrong mark counts a
    /// mistake (D8). An open or hinted cell is only selected, and so is any cell once the game is completed.
    func markCell(_ mark: MineMark, at i: Int) {
        select(i)
        guard isMinefield, !isCompleted, state.isEditable(i) else { return }
        if mark != MineMark.unknown && mineTool != mark {
            mineTool = mark
        }
        applyMark(mark, at: i)
    }

    /// 「连点」 (K-M4): toggles the latch. Not saved.
    func toggleLatch() {
        noteActivity()
        guard isMinefield else { return }
        mineLatch.toggle()
        actionTick &+= 1
    }

    private func applyMark(_ mark: MineMark, at i: Int) {
        let previousMines = mineMarkCount
        guard state.setMark(mark, at: i, countMistake: true) else { return }
        inputTick &+= 1
        afterMutation(previousMines: previousMines)
        startMineSweep(afterMarking: [i])
    }

    /// 「自动标安全」 can do something now (M8b, K-M5): a minefield game that is not completed, not in explain mode (which
    /// shows its own board), with at least one undecided cell the rule marks safe (`MineRules.autoSafeCells`). Reads
    /// only the marks and the visible clues, never the answer, so the menu item gives nothing away.
    var canAutoSafe: Bool {
        guard !isCompleted, !explainOpen, let board = mineBoard, state.cells.count == 81 else { return false }
        return !MineRules.autoSafeCells(state.mineMarks, spec: board.spec).isEmpty
    }

    /// ⋯ → 「自动标安全」 (M8b, K-M5): marks safe, once per tap, every undecided cell of the units whose mines are all
    /// marked and around the clues whose mines are all marked, as one undo entry (the selected cell first if it is one
    /// of them). It is not help: `assisted`, the hint count, the selection and the tool are untouched. A cell marked
    /// safe on a mine (only after a wrong mine mark) counts as a mistake, as by hand (D8). One sweep for the batch.
    /// `motion` (`BoardMotion.isOn`): the board shows the marks in a wave (`cascade`), and the sweep starts when the
    /// wave has reached its last cell; false = marks and sweep at once.
    func autoMarkSafe(motion: Bool = false) {
        noteActivity()
        guard canAutoSafe, state.fillAutoSafe(primary: selected, countMistake: true) else { return }
        actionTick &+= 1
        let changed: [Int] = lastChangedCells
        let wave: BoardCascade? = motion ? BoardCascade(cells: changed) : nil
        afterMutation(cascade: wave)
        startMineSweep(afterMarking: changed, delay: wave?.length ?? 0)
    }

    /// The cells of the newest undo entry.
    private var lastChangedCells: [Int] {
        let changes: [CellChange] = state.undoStack.last?.changes ?? []
        return changes.map { (change: CellChange) -> Int in change.index }
    }

    /// Mine marks on the board (hinted ones included).
    var mineMarkCount: Int {
        guard isMinefield else { return 0 }
        var count: Int = 0
        for cell in state.cells where cell.value == MineRules.mineValue {
            count += 1
        }
        return count
    }

    /// Mines still to mark, shown on the 「雷」 key: 9N minus the mine marks, at least 0.
    var minesRemaining: Int {
        guard let board = mineBoard else { return 0 }
        return max(0, 9 * board.n - mineMarkCount)
    }

    /// Mines per unit (0 in the sudoku modes).
    var minesPerUnit: Int {
        return mineBoard?.n ?? 0
    }

    /// The 27 unit counts in `Board.units` order (rows, columns, boxes), from the marks only; [] in the sudoku modes.
    var mineUnitCounts: [MineUnitCount] {
        guard let board = mineBoard else { return [] }
        let counts: [Int] = state.unitMineCounts
        return counts.map { (marked: Int) -> MineUnitCount in MineUnitCount(marked: marked, n: board.n) }
    }

    /// The tool keys act on the selection: false while the selected cell cannot take a mark (open or hinted), so the
    /// keys dim (plan §1.4). With 连点 on they only choose the tool and stay enabled.
    var canMarkSelection: Bool {
        if isCompleted { return false }
        if mineLatch { return true }
        guard let i = selected else { return true }
        return state.isEditable(i)
    }

    /// The minefield board's cells (plan §5.4). Highlight: the selected cell; a selected clue lights its neighbours
    /// (reading a number needs them), any other selection its row, column and box. Wrong marks are shown only while
    /// 错误提示 is on (paper mode shows nothing red); hinted marks are never wrong.
    func mineDisplays(highlightErrors showWrong: Bool) -> [MineCellDisplay] {
        let cells: [CellState] = state.cells
        guard let board = mineBoard, cells.count == 81 else { return [] }
        let sel: Int? = selected
        var selectedIsClue: Bool = false
        if let s = sel, s >= 0, s < 81 {
            selectedIsClue = board.open.contains(s)
        }
        var result: [MineCellDisplay] = []
        result.reserveCapacity(81)
        for i in 0..<81 {
            let cell: CellState = cells[i]
            let kind: MineCellKind
            if board.open.contains(i) {
                kind = MineCellKind.clue(Int(board.clues[i]))
            } else if cell.value == MineRules.mineValue {
                kind = MineCellKind.mine
            } else if cell.value == MineRules.safeValue {
                kind = MineCellKind.safe
            } else {
                kind = MineCellKind.unknown
            }
            var isError: Bool = false
            if showWrong && cell.value != 0 && !cell.isGiven && !cell.isHinted {
                isError = state.isWrong(i)
            }
            var fill: CellFill = CellFill.none
            if let s = sel {
                if i == s {
                    fill = CellFill.selected
                } else if selectedIsClue {
                    if MineGeometry.neighborBits[s].contains(i) {
                        fill = CellFill.peer
                    }
                } else if Board.rowOf[i] == Board.rowOf[s] || Board.colOf[i] == Board.colOf[s]
                            || Board.boxOf[i] == Board.boxOf[s] {
                    fill = CellFill.peer
                }
            }
            result.append(MineCellDisplay(index: i, kind: kind, hinted: cell.isHinted, isError: isError, fill: fill,
                                          isSelected: sel == i))
        }
        return result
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

    /// Disappear / backgrounding: stops the clock and saves, refreshing home's `recent` board. A saving game then
    /// asks for a sync pass (B4 "a game is paused or left"; throttled to one per 30 s).
    func pause() {
        clock.setScene(active: false, at: Date())
        persist(refreshRecent: true)
        if persists {
            app?.requestSync(SyncTrigger.pauseOrLeave)
        }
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

    /// Sudoku raises "还有错误" only on a number-pad placement (F3). Minefield raises it when a move brings
    /// the mine count to 9N (D9), including undo or removing an excess mark. Safe-only edits do not repeat it.
    /// Every move comes through here, so `cascade` is the wave of this one, and nil when it has none.
    private func afterMutation(placedCell: Int? = nil, fromPad: Bool = false, previousMines: Int? = nil,
                               cascade wave: BoardCascade? = nil) {
        if cascade != wave {
            cascade = wave
        }
        if state.isComplete {
            complete()
        } else {
            if fromPad && placedCell != nil && state.isFull && !highlightErrors {
                noticeToken &+= 1
            } else if let previous = previousMines, let board = mineBoard, !highlightErrors,
                      previous != 9 * board.n, mineMarkCount == 9 * board.n {
                noticeToken &+= 1
            }
            save()
        }
        if let cell = placedCell {
            startUnitSweep(afterPlacing: cell)
        }
    }

    private func startUnitSweep(afterPlacing cell: Int) {
        let units: [Int] = state.completedUnits(afterPlacing: cell)
        guard !units.isEmpty else { return }
        unitSweepSerial &+= 1
        unitSweeps.append(UnitSweep.make(serial: unitSweepSerial, units: units, start: Date()))
    }

    /// Minefield (D35): one sweep over every unit the marks just placed on `cells` resolved (a key, 「填入」 or
    /// 「自动标安全」); none when they resolve nothing. It begins in `delay` seconds.
    private func startMineSweep(afterMarking cells: [Int], delay: Double = 0) {
        var units: [Int] = []
        for i in cells {
            for u in state.resolvedUnits(afterMarking: i) where !units.contains(u) {
                units.append(u)
            }
        }
        guard !units.isEmpty else { return }
        unitSweepSerial &+= 1
        unitSweeps.append(UnitSweep.make(serial: unitSweepSerial, units: units.sorted(),
                                         start: Date().addingTimeInterval(delay)))
    }

    /// Undo while the wave of 「自动标安全」 still runs: its sweep has not begun, and goes with the marks. (A sweep that
    /// has begun always runs to its end.)
    private func dropWaitingSweep() {
        guard cascade != nil else { return }
        let now: Date = Date()
        unitSweeps.removeAll { (sweep: UnitSweep) -> Bool in sweep.start > now }
    }

    /// Retire the sweep whose deadline elapsed. Restart may have cleared it while the task was suspended.
    func endUnitSweep(_ sweep: UnitSweep) {
        guard unitSweeps.first == sweep else { return }
        unitSweeps.removeFirst()
    }

    /// A tap during the final sweep (follow-up F1, `VictoryHost`): every running sweep ends now. Only once the game is
    /// completed; a sweep during play always runs to its end.
    func skipUnitSweeps() {
        guard isCompleted else { return }
        unitSweeps.removeAll()
    }

    private func complete() {
        closeExplainLesson()
        explain = nil
        mineExplain = nil
        idleHint = nil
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

    // MARK: - Killer cages (polish P9, B9)

    /// The cage of the selected cell (an index into the puzzle's cages), which the board outlines; nil with nothing
    /// selected and outside Killer.
    var selectedCage: Int? {
        guard isKiller, let i = selected, i >= 0, i < cageOf.count, cageOf[i] >= 0 else { return nil }
        return cageOf[i]
    }

    /// Per cage of the puzzle: finished, so the board fades its sum. Only what the player could add up on the board
    /// counts (`isFinished`), never the answer, and 错误提示 makes no difference: a cage can be finished with wrong digits.
    /// [] outside Killer.
    var finishedCages: [Bool] {
        guard isKiller else { return [] }
        let cells: [CellState] = state.cells
        return state.puzzle.cages.map { (cage: Cage) -> Bool in GameModel.isFinished(cage, cells: cells) }
    }

    /// Every cell of `cage` shows a digit, no digit twice, and together they make its sum.
    nonisolated static func isFinished(_ cage: Cage, cells: [CellState]) -> Bool {
        var seen: UInt16 = 0
        var total: Int = 0
        for i in cage.cells {
            guard i >= 0, i < cells.count else { return false }
            let bit: UInt16 = Board.bit(cells[i].value)
            if bit == 0 || seen & bit != 0 { return false }
            seen |= bit
            total += Int(cells[i].value)
        }
        return seen != 0 && total == cage.sum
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
            // Polish P5 (C3): only a cell that shows this digit as a note uses the accent, so only the displays of
            // those cells change when the selected digit changes (the other cells stay equal and are not redrawn).
            var accent: UInt8 = 0
            if selectedValue >= 1 && selectedValue <= 9 && cell.value == 0
                && cell.notes & (UInt16(1) << UInt16(selectedValue - 1)) != 0 {
                accent = selectedValue
            }
            result.append(CellDisplay(index: i, value: cell.value, notes: cell.notes, style: style,
                                      isError: isError, fill: fill, accentDigit: accent,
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
