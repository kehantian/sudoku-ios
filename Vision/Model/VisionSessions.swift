import Foundation
import Observation
import SudokuCore

/// The loaded game of one launch, owned by the app and not by the board window's view state (PLAN-visionos §4.4,
/// the launch replay rule: **a launch is applied at most once**). The session lives exactly as long as its route is
/// on `AppModel.path`; a board view that appears again for the same route re-attaches to it and loads nothing.
@MainActor
@Observable
final class VisionGameSession {
    let launch: GameLaunch
    /// nil while the game is generating (or when the launch could not produce a game).
    private(set) var game: GameModel? = nil
    /// The cell the digit ring is open on; nil = closed. Presentation state, never saved.
    var ringCell: Int? = nil
    /// The last digit a bead placed (entry mode), for the commit animation (§5.3). Presentation only.
    private(set) var lastCommit: VisionCommit? = nil
    /// How many times the launch was applied: 0 before `start`, 1 ever after.
    private(set) var applyCount: Int = 0
    /// The session's route left the path (or the board closed); it never loads, saves or shows anything again.
    private(set) var isEnded: Bool = false
    /// What the recorded completion of a persistent game came to (S1a); nil before it finished. 「下一关」 needs
    /// `.retired`: both outcome files verified and the level save archived.
    private(set) var outcome: VisionOutcomeResult? = nil
    /// The live save this session owns (S1a): nil for a fixture that is not recorded, and before the game loads.
    private(set) var lease: VisionSlotLease? = nil

    /// The board scene is active (its clock may run).
    @ObservationIgnored private var sceneActive: Bool = false
    /// The off-main generation, owned here so that a window that goes away does not cancel or restart it.
    @ObservationIgnored private var task: Task<Void, Never>? = nil
    /// The elapsed-time checkpoint loop (`updateCheckpointing`); nil while the game is not being played.
    @ObservationIgnored private var checkpointTask: Task<Void, Never>? = nil
    /// The winning digit came from a bead (the completion card waits for the commit animation). Presentation only.
    private(set) var completedByBead: Bool = false
    private let ringRequest: VisionRingRequest?
    /// The `-vision-complete` debug argument (UI-test launches only, `applyCompleteRequest`).
    private let completesAtLoad: Bool
    private let checkpointSeconds: Double
    /// The guard of the prepared store (S1a). Without it no persistent game is attached.
    private let storage: VisionSlotGuard?
    /// The model the session was started with (for the write guard's readback).
    @ObservationIgnored private weak var appModel: AppModel? = nil

    /// Seconds between two elapsed-time checkpoints while the board is active.
    nonisolated static let defaultCheckpointSeconds: Double = 5

    init(launch: GameLaunch, ringRequest: VisionRingRequest? = nil, completesAtLoad: Bool = false,
         checkpointSeconds: Double = VisionGameSession.defaultCheckpointSeconds, storage: VisionSlotGuard? = nil) {
        self.launch = launch
        self.ringRequest = ringRequest
        self.completesAtLoad = completesAtLoad
        self.checkpointSeconds = max(0.05, checkpointSeconds)
        self.storage = storage
    }

    /// Applies the launch, once. Every later call is a no-op, whatever the window did in between. The logic is the
    /// iOS game screen's (`GameView.load`), with the slice's boundary on top (§7.4, §11): only a classic level is
    /// shown. A killer or infinite request is refused; a resume is accepted for the level slot only, and no other
    /// slot's file is even read.
    ///
    /// S1a: a persistent game is attached only through the prepared store's guard (`storage`). A generated level
    /// needs a vacant level slot before and after generation; its first snapshot is published create-only and
    /// registered in the shared cache instead of `didStart()` (no replacement write, no abandoned-game
    /// bookkeeping), then the level is marked played under the `progress.json` guard. A resume is built from the
    /// freshly validated disk bytes, which must have a preserved copy. A recording fixture publishes its first
    /// snapshot the same way. Without a guard, or when a check fails, the route is popped and the files are left
    /// alone.
    func start(app: AppModel) {
        guard applyCount == 0, !isEnded else { return }
        applyCount = 1
        appModel = app
        switch launch {
        case .generate(let request):
            guard VisionPlayPolicy.isClassicLevel(request), let slots = storage,
                  slots.admitLevel(launch, app: app) == VisionAdmission.generate(request) else {
                leave(app)
                return
            }
            let ticket: GameLoadGate.Ticket = app.beginGameLoad()
            let ownLaunch: GameLaunch = launch
            task = Task { [weak self] in
                let generated: GeneratedPuzzle? = await GameLoader.generate(request)
                // As on iOS (fix-review H1): a load that was cancelled, superseded, or whose game route is no longer
                // on top changes nothing: no abandoned record, no save, no model.
                guard let session = self, !session.isEnded, session.game == nil, let result = generated,
                      app.mayApplyGameLoad(ticket, launch: ownLaunch, isCancelled: Task.isCancelled) else { return }
                session.attachGenerated(result, app: app)
            }
        case .resume(let slot):
            guard slot == SaveSlot.main, let slots = storage,
                  case .resume(let save, let data) = slots.admitLevel(launch, app: app),
                  VisionPlayPolicy.isClassicLevel(save.request),
                  let attached = slots.attachResume(save, data: data, app: app) else {
                leave(app)
                return
            }
            lease = attached.1
            game = attached.0
            didLoad(attached.0)
        case .fixture(let name):
            var loaded: GameModel = UITestFixtures.model(named: name, app: app)
                ?? UITestFixtures.classicProgress(app: app)
            if loaded.isKiller || loaded.isInfinite {
                loaded = UITestFixtures.classicProgress(app: app)
            }
            if loaded.persists {
                // `-uitest-record 1`: the fixture's first snapshot is published like a new game's.
                guard let slots = storage,
                      let owned = slots.publishFirstSave(loaded, app: app) ?? slots.adoptIdenticalSave(loaded) else {
                    leave(app)
                    return
                }
                lease = owned
            }
            game = loaded
            didLoad(loaded)
        }
    }

    /// The generated game, back on the main actor: the level slot is checked again, `progress.json` must still be
    /// the verified state (while the outcome gate is open), the first snapshot is published create-only, then the
    /// level is marked played. Any failure pops the route.
    private func attachGenerated(_ result: GeneratedPuzzle, app: AppModel) {
        guard let slots = storage,
              slots.admitLevel(launch, app: app) == VisionAdmission.generate(result.request) else {
            leave(app)
            return
        }
        if slots.isOutcomeGateOpen && !slots.progressMatchesVerified(app: app) {
            slots.closeOutcomeGate()
            leave(app)
            return
        }
        let loaded: GameModel = GameModel.fromGenerated(result, app: app)
        guard let owned = slots.publishFirstSave(loaded, app: app) else {
            leave(app)
            return
        }
        guard slots.markLevelPlayed(loaded.request, app: app) else {
            slots.revoke(owned)
            loaded.close()
            leave(app)
            return
        }
        lease = owned
        game = loaded
        didLoad(loaded)
    }

    /// The generation started by `start`, for tests to await. nil for resume and fixture launches (they load at once).
    var loadTask: Task<Void, Never>? {
        return task
    }

    /// The board scene became active or stopped being active: the clock follows, and a pause saves (the iOS game
    /// screen's scene-phase rule). The ring closes when the window is not active (§5.3).
    func setSceneActive(_ active: Bool) {
        sceneActive = active
        guard let current = game, !isEnded else {
            updateCheckpointing()
            return
        }
        if active {
            current.resume()
            // A `-vision-ring` debug launch: the window may report a non-active phase first, which closes the ring;
            // it is opened again once the scene is active, so the CI board screenshots show it.
            applyRingRequest(current)
        } else {
            ringCell = nil
            write(current) { () -> Void in
                current.pause()
            }
        }
        updateCheckpointing()
    }

    // MARK: - Elapsed-time checkpoint

    /// The shared model saves on every move and when the scene pauses or the window goes away. If the process ends
    /// between those (the app is quit, the device restarts), the time since the last save would be lost: a player
    /// who studies the board for a minute before the first move would resume at zero. So while the board is active
    /// and the game is being played, the session saves it every `checkpointSeconds` through the shared
    /// `GameModel.save()`. The loop exists only then: a paused, finished or ended game has no task and no timer.
    private func updateCheckpointing() {
        var wanted: Bool = false
        if sceneActive && !isEnded, let current = game {
            wanted = !current.isCompleted && !current.isClosed
        }
        if !wanted {
            checkpointTask?.cancel()
            checkpointTask = nil
            return
        }
        if checkpointTask != nil {
            return
        }
        let seconds: Double = checkpointSeconds
        checkpointTask = Task { [weak self] in
            while true {
                do {
                    try await Task.sleep(for: .seconds(seconds))
                } catch {
                    return
                }
                if Task.isCancelled {
                    return
                }
                guard let session = self, session.checkpoint() else { return }
            }
        }
    }

    /// One checkpoint: saves the game with its elapsed time as of now. False (and nothing is written) when the
    /// game is not being played: the board is not active, or the game is missing, finished or ended.
    @discardableResult
    func checkpoint() -> Bool {
        guard sceneActive, !isEnded, let current = game, !current.isCompleted, !current.isClosed else { return false }
        return write(current) { () -> Void in
            current.save()
        }
    }

    /// The checkpoint loop is running (tests).
    var isCheckpointing: Bool {
        return checkpointTask != nil
    }

    /// The route left the path: the generation is cancelled and nothing more happens. Idempotent. The caller pauses
    /// (and so saves) the game first; see `VisionSessionStore.boardClosed`.
    func end() {
        guard !isEnded else { return }
        isEnded = true
        ringCell = nil
        task?.cancel()
        task = nil
        updateCheckpointing()
    }

    // MARK: - Input (the ring rules of `VisionRingRules`, then the shared `GameModel`)

    /// A pinch on a cell (§5.1, §5.3).
    func tapCell(_ cell: Int) {
        guard let current = game, !isEnded, !current.isCompleted, cell >= 0, cell < current.state.cells.count else {
            return
        }
        let result: VisionCellTapResult = VisionRingRules.tapCell(cell, facts: facts(current, cell),
                                                                  selected: current.selected, ringCell: ringCell,
                                                                  noteMode: current.noteMode)
        if let target = result.select {
            current.select(target)
        } else {
            current.noteActivity()
        }
        ringCell = result.ringCell
    }

    /// A pinch on the bead of `digit` (§5.3, §5.4). The model changes at once; animations never block input.
    func tapBead(_ digit: Int) {
        guard let current = game, !isEnded, let cell = ringCell, current.selected == cell else {
            ringCell = nil
            return
        }
        let noteMode: Bool = current.noteMode
        let remaining: Int = current.state.remaining(of: UInt8(clamping: digit))
        guard VisionRingRules.beadEnabled(remaining: remaining, noteMode: noteMode) else { return }
        let tick: Int = current.inputTick
        let finishes: Bool = !noteMode && VisionGameSession.completes(current) { (state: inout GameState) -> Void in
            _ = state.setValue(UInt8(clamping: digit), at: cell, countMistake: true)
        }
        act(current, completes: finishes) { () -> Void in
            current.input(digit: digit)
        }
        if current.isCompleted {
            // The winning bead travels into its cell like any other; the completion card waits for it
            // (`SpatialBoardView`).
            if !noteMode {
                lastCommit = VisionCommit(serial: (lastCommit?.serial ?? 0) + 1, digit: digit, cell: cell)
                completedByBead = true
            }
            ringCell = nil
            updateCheckpointing()
            return
        }
        let after: VisionCellFacts = facts(current, cell)
        if !noteMode && current.inputTick != tick && after.value == digit {
            lastCommit = VisionCommit(serial: (lastCommit?.serial ?? 0) + 1, digit: digit, cell: cell)
        }
        ringCell = VisionRingRules.ringAfterBead(ringCell: cell, facts: after, noteMode: noteMode)
    }

    /// A pinch on empty space, or the VoiceOver escape gesture: the ring closes, the selection stays (§5.3).
    func closeRing() {
        if ringCell != nil {
            ringCell = nil
        }
    }

    /// 「笔记」 in the bottom ornament and the clasp on the ring: the same shared state (§5.4, §6).
    func toggleNotes() {
        guard let current = game, !isEnded, !current.isCompleted else { return }
        write(current) { () -> Void in
            current.toggleNotes()
        }
        var cellFacts: VisionCellFacts? = nil
        if let cell = ringCell {
            cellFacts = facts(current, cell)
        }
        ringCell = VisionRingRules.ringAfterModeChange(ringCell: ringCell, facts: cellFacts,
                                                       noteMode: current.noteMode)
    }

    // The ornament actions. Like the ring input above, they do nothing once the session ended: a stale ornament or
    // a confirmation dialog answered after the board closed must not change (and save) the game it still holds.

    func undo() {
        guard let current = game, !isEnded else { return }
        ringCell = VisionRingRules.ringAfterAction()
        let finishes: Bool = VisionGameSession.completes(current) { (state: inout GameState) -> Void in
            _ = state.undo()
        }
        act(current, completes: finishes) { () -> Void in
            current.undo()
        }
    }

    func erase() {
        guard let current = game, !isEnded else { return }
        ringCell = VisionRingRules.ringAfterAction()
        write(current) { () -> Void in
            current.erase()
        }
    }

    /// 「提示」 as a simple fill (KT decision D9): the shared `GameModel.hint()`.
    func hint() {
        guard let current = game, !isEnded else { return }
        ringCell = VisionRingRules.ringAfterAction()
        let selected: Int? = current.selected
        let finishes: Bool = VisionGameSession.completes(current) { (state: inout GameState) -> Void in
            _ = state.hint(preferred: selected)
        }
        act(current, completes: finishes) { () -> Void in
            current.hint()
        }
        updateCheckpointing()
    }

    /// 「重新开始」, from the confirmation dialog of the top ornament's menu.
    func restart() {
        guard let current = game, !isEnded else { return }
        ringCell = VisionRingRules.ringAfterAction()
        write(current) { () -> Void in
            current.restart()
        }
    }

    // MARK: - The write and outcome guards (S1a)

    /// 「下一关」 may replace this game: it is finished, and a persistent game's completion was verified on disk
    /// and its save archived (`VisionSlotGuard.completeLevel`).
    var canPlayNext: Bool {
        guard let current = game, current.isCompleted, !isEnded else { return false }
        return !current.persists || outcome == VisionOutcomeResult.retired
    }

    /// The action would finish the game (computed on a copy of its state with the shared rules).
    static func completes(_ current: GameModel, _ change: (inout GameState) -> Void) -> Bool {
        guard !current.isCompleted else { return false }
        var copy: GameState = current.state
        change(&copy)
        return copy.isComplete
    }

    /// Runs `body`, a mutation of the shared game that may save it, under the prepared store's write guard. A game
    /// that does not persist (a fixture) is not guarded. False when the write was refused or could not be
    /// verified: the session then never writes again and the board goes back (`revoked`).
    @discardableResult
    private func write(_ current: GameModel, _ body: () -> Void) -> Bool {
        guard current.persists else {
            body()
            return true
        }
        guard let slots = storage, let owned = lease, owned.isWritable, let app = appModel else { return false }
        if slots.performWrite(owned, app: app, body) {
            return true
        }
        revoked(current, app: app)
        return false
    }

    /// `write`, for an action that may finish the game: a finishing action of a persistent classic level goes
    /// through the level-completion guard instead. A refused completion changes nothing; an unverified one shows
    /// its card with 「下一关」 blocked.
    private func act(_ current: GameModel, completes: Bool, _ body: () -> Void) {
        guard completes, current.persists, VisionPlayPolicy.isClassicLevel(current.request) else {
            write(current, body)
            return
        }
        guard let slots = storage, let owned = lease, owned.isWritable, let app = appModel else { return }
        let result: VisionOutcomeResult = slots.completeLevel(current, lease: owned, app: app, body)
        if current.isCompleted {
            outcome = result
            updateCheckpointing()
        } else if !owned.isWritable {
            revoked(current, app: app)
        }
    }

    /// The live save is no longer the one this session owns (or its write could not be verified): the game is
    /// closed (its clock stops and it never saves again), and the route is popped so the board goes back.
    private func revoked(_ current: GameModel, app: AppModel) {
        if !current.isClosed {
            current.close()
        }
        ringCell = nil
        updateCheckpointing()
        leave(app)
    }

    private func facts(_ current: GameModel, _ cell: Int) -> VisionCellFacts {
        return VisionCellFacts(isEditable: current.state.isEditable(cell),
                               value: Int(current.state.cells[cell].value))
    }

    private func didLoad(_ loaded: GameModel) {
        if sceneActive {
            loaded.resume()
        }
        applyCompleteRequest(loaded)
        applyRingRequest(loaded)
        // A generated game arrives after the scene reported active: the checkpoint loop starts here.
        updateCheckpointing()
    }

    /// The `-vision-ring` debug argument (UI-test launches only): select an empty editable cell and open the ring on
    /// it. Does nothing without the argument, on a finished game, or while the ring is open.
    private func applyRingRequest(_ loaded: GameModel) {
        guard let request = ringRequest, ringCell == nil, !loaded.isCompleted else { return }
        let facts: [VisionCellFacts] = VisionGameSession.facts(of: loaded.state)
        if let cell = VisionRingRules.debugRingCell(request, selected: loaded.selected, facts: facts) {
            loaded.select(cell)
            ringCell = cell
        }
    }

    /// The `-vision-complete` debug argument (UI-test launches only; the CI victory screenshot): every editable cell
    /// that does not hold its solution digit gets it through the shared model, `select` then `input` in entry mode,
    /// so the game finishes exactly as a played one does (`GameModel.complete`, then the completion card). No bead
    /// is involved, so the card shows at once. Does nothing without the argument, in note mode, or on a finished
    /// game.
    private func applyCompleteRequest(_ loaded: GameModel) {
        guard completesAtLoad, !loaded.isCompleted, !loaded.noteMode else { return }
        let solution: [UInt8] = loaded.state.puzzle.solution
        for i in VisionGameSession.unsolvedCells(of: loaded.state) {
            if loaded.isCompleted || loaded.isClosed || isEnded {
                break
            }
            loaded.select(i)
            let digit: Int = Int(solution[i])
            let finishes: Bool = VisionGameSession.completes(loaded) { (state: inout GameState) -> Void in
                _ = state.setValue(UInt8(clamping: digit), at: i, countMistake: true)
            }
            act(loaded, completes: finishes) { () -> Void in
                loaded.input(digit: digit)
            }
        }
    }

    /// The editable cells of `state` whose value is not their solution digit (empty or wrong), in index order.
    static func unsolvedCells(of state: GameState) -> [Int] {
        let solution: [UInt8] = state.puzzle.solution
        var list: [Int] = []
        for i in 0..<min(81, state.cells.count, solution.count) {
            if state.isEditable(i) && state.cells[i].value != solution[i] {
                list.append(i)
            }
        }
        return list
    }

    /// The launch cannot be shown (a missing save, or a request or save that is not a classic level): its route is
    /// popped if it is still on top, as the iOS game screen does for an unreadable slot. The save itself is left
    /// untouched.
    private func leave(_ app: AppModel) {
        if app.path.last == Route.game(launch) {
            app.leaveGame()
        }
    }

    /// The ring's facts for every cell of `state`.
    static func facts(of state: GameState) -> [VisionCellFacts] {
        var list: [VisionCellFacts] = []
        list.reserveCapacity(81)
        for i in 0..<min(81, state.cells.count) {
            list.append(VisionCellFacts(isEditable: state.isEditable(i), value: Int(state.cells[i].value)))
        }
        return list
    }
}

/// What a board window does after a close signal (`VisionSessionStore.closeBoard`).
struct VisionBoardClose: Equatable {
    /// The signal came from the owner: the game was paused, saved and its route popped.
    var closedGame: Bool = false
    /// Control goes back to the hub (the fallback flow reopens it).
    var handsBack: Bool = false
    /// The board window is dismissed, and the board stays closed to the hub until it is gone.
    var dismisses: Bool = false
    /// A dismissed presentation went away while a game route waits with no window to show it (a 「继续」 that
    /// landed in the window on its way out). The store now holds a board request for the hub
    /// (`VisionSessionStore.boardIsRequested`); the board window opens nothing itself. In the fallback flow it
    /// reopens the hub, which that 「继续」 dismissed, so that a hub exists to take the request.
    var asksHubForBoard: Bool = false
}

/// The scene phase of a board window, as the store hears it (the store does not import SwiftUI).
enum VisionBoardPhase: Equatable {
    case active
    case inactive
    case background
}

/// A digit a bead just placed: the bead travels from its slot into `cell` (§5.3).
struct VisionCommit: Equatable {
    let serial: Int
    let digit: Int
    let cell: Int
}

/// The app-level owner of game sessions, keyed by launch (§4.4 rule 1). One per app, shared by the hub and the
/// board scene through the environment.
@MainActor
@Observable
final class VisionSessionStore {
    let options: VisionLaunchOptions
    /// The session of the game route on top of the path, as last attached by the board scene.
    private(set) var current: VisionGameSession? = nil
    /// The first hub window of the process looked for a game route that existed at launch (fixture launches) and
    /// opened the board for it; no later hub window does.
    var didOpenBoardAtLaunch: Bool = false

    /// The token of the board window instance that owns the board (`claimBoard`); nil when no board owns it.
    private(set) var boardOwner: UUID? = nil

    /// The hub's gate: the token of the board presentation whose window was asked to go away, until it reports
    /// gone or `closingSeconds` passed (`closeBoard`); nil otherwise. While it is set the board cannot be opened
    /// or taken, and a 「继续」 is queued (`playFromHub`).
    private(set) var closingBoard: UUID? = nil

    /// The tokens of the board presentations that were asked to go away and are not confirmed gone. Time never
    /// removes a token: only the scene lifecycle does (that presentation disappearing, a window holding it
    /// appearing again, or a window that was never dismissed taking the board). A window holding one of these
    /// never attaches to a game and never takes the board, however long its dismissal takes.
    private(set) var dismissedBoards: Set<UUID> = []

    /// Counts the queued 「继续」 taps released so far (at most one per dismissal). The hub observes it and runs
    /// its `play()` on each change.
    private(set) var queuedPlays: Int = 0

    /// A game route is on top with no board window to show it, because the window that 「继续」 reached was on its
    /// way out and is now confirmed gone (`closeBoard`). The hub observes this and opens the board the way it
    /// always does, in place of itself (KT decision D4), after taking the request with `takeBoardRequest`. At most
    /// one request is pending, and it is dropped as soon as the board is opened, taken or closed some other way.
    private(set) var boardIsRequested: Bool = false

    /// The token of the owning presentation once its scene was active and then went to the background, until it
    /// is active again; nil otherwise. In the fallback flow the board is the app's only window, and the system
    /// backgrounds the last closed window without a disappearance report: this marker is all that is left of that
    /// close (`retireBackgroundedBoard`). It is a token, so it can never name a board opened later.
    private(set) var backgroundedBoard: UUID? = nil

    /// The token of the presentation whose game was closed while its scene was in the background
    /// (`retireBackgroundedBoard`, or its own late disappearance report). If that window's view is still alive it
    /// sees the route go and asks to be dismissed and to hand back (`VisionBoardScene.sync`); `closeBoard` answers
    /// that with nothing, so no second hub opens and the window is not marked dismissed. Cleared when a window
    /// takes the board, or when that window is seen again (it appears or its scene is active).
    private(set) var retiredBoard: UUID? = nil

    /// The owning presentation's scene was active at least once since it took the board.
    @ObservationIgnored private var ownerWasActive: Bool = false

    /// 「继续」 was tapped while the gate was closed; released once when the gate opens.
    @ObservationIgnored private var playIsQueued: Bool = false

    @ObservationIgnored private var sessions: [GameLaunch: VisionGameSession] = [:]
    /// The one-shot release of `closingBoard` (`boardDismissalRequested`).
    @ObservationIgnored private var closingTask: Task<Void, Never>? = nil
    private let checkpointSeconds: Double
    private let closingSeconds: Double
    /// The guard of the prepared store (S1a; production always has one). Sessions get it to attach and write a
    /// persistent game, the hub's policy reads the level slot through it.
    let storage: VisionSlotGuard?

    /// Seconds after which a requested dismissal counts as done even if the window never reported that it went
    /// away (whether a dismissed window fires `onDisappear` is unverified, plan V7).
    nonisolated static let defaultClosingSeconds: Double = 1

    init(options: VisionLaunchOptions = VisionLaunchOptions(),
         checkpointSeconds: Double = VisionGameSession.defaultCheckpointSeconds,
         closingSeconds: Double = VisionSessionStore.defaultClosingSeconds,
         storage: VisionSlotGuard? = nil) {
        self.options = options
        self.checkpointSeconds = checkpointSeconds
        self.closingSeconds = max(0.05, closingSeconds)
        self.storage = storage
    }

    /// The session of `launch`: the existing one while its route is on the path, else a new one. Never starts it.
    func session(for launch: GameLaunch, isUITest: Bool) -> VisionGameSession {
        if let existing = sessions[launch], !existing.isEnded {
            return existing
        }
        let created: VisionGameSession = VisionGameSession(launch: launch,
                                                           ringRequest: isUITest ? options.ring : nil,
                                                           completesAtLoad: isUITest && options.completesAtLoad,
                                                           checkpointSeconds: checkpointSeconds, storage: storage)
        sessions[launch] = created
        return created
    }

    /// The board scene shows `app.path`: sessions whose route left the path end, and the game route on top (if
    /// any) gets its session, started at most once. Safe to call any number of times.
    @discardableResult
    func attach(app: AppModel) -> VisionGameSession? {
        prune(path: app.path)
        guard let launch = VisionNavigation.boardLaunch(app.path) else {
            setCurrent(nil)
            return nil
        }
        let session: VisionGameSession = self.session(for: launch, isUITest: app.config.isUITest)
        setCurrent(session)
        session.start(app: app)
        // `start` may have popped the route (a launch that cannot be shown).
        if VisionNavigation.boardLaunch(app.path) != launch {
            prune(path: app.path)
            setCurrent(nil)
            return nil
        }
        return session
    }

    /// Ends every session whose launch is no longer on `path`.
    func prune(path: [Route]) {
        let live: Set<GameLaunch> = Set(VisionNavigation.gameLaunches(path))
        for (launch, session) in sessions where !live.contains(launch) {
            session.end()
            sessions[launch] = nil
        }
    }

    // MARK: - Board ownership

    /// A board window instance that shows a game takes the board: it gets a fresh token, and any earlier owner
    /// stops being one. Ownership is an identity, not a launch: closing a game and continuing it gives an equal
    /// `GameLaunch.resume("main")`, so a launch cannot tell the old window's late close signal from the new
    /// window's own.
    func claimBoard() -> UUID {
        let token: UUID = UUID()
        boardOwner = token
        // A new presentation: it was never active and never backgrounded.
        forgetOwnerPhase()
        retiredBoard = nil
        // The game route has its window: nothing is left for the hub to open.
        dropBoardRequest()
        return token
    }

    // MARK: - Closing and reopening, one after the other

    /// The hub's gate is open: no dismissal was requested in the last `closingSeconds` without being confirmed.
    /// While it is closed the board window is probably still on its way out, and opening it would only bring
    /// that same window forward. The gate is a courtesy delay, not the safety rule: a dismissed window is kept
    /// out of every game by `canAttachBoard`, with or without the gate.
    var canOpenBoard: Bool {
        return closingBoard == nil
    }

    /// The hub's 「继续」 / 「开始」 (`VisionPlayPolicy.play`). While the previous board window is still going away
    /// the tap is queued (nil, nothing else changes): when the gate opens `queuedPlays` changes once and the hub
    /// plays then.
    @discardableResult
    func playFromHub(_ app: AppModel) -> VisionPlayAction? {
        guard canOpenBoard else {
            playIsQueued = true
            return nil
        }
        // The hub opens the board right after this call, which is all a pending board request asks for.
        dropBoardRequest()
        return VisionPlayPolicy.play(app, storage: storage)
    }

    /// 「下一关」 on the completion card (S1a): only for the current session of the game route on top, once its game
    /// is finished and, for a persistent game, its completion verified and its save archived
    /// (`VisionGameSession.canPlayNext`). Then the shared level Next policy replaces the top route. A second tap
    /// finds the session replaced and does nothing.
    @discardableResult
    func playNext(app: AppModel, session: VisionGameSession) -> Bool {
        guard current === session, session.canPlayNext, let game = session.game,
              VisionNavigation.boardLaunch(app.path) == session.launch else { return false }
        app.playNext(after: game.request)
        return true
    }

    /// The hub takes the pending board request (`boardIsRequested`). True, once per request: the hub must now open
    /// the board for the game route on top, in place of itself. False: there is nothing to open, either because no
    /// request is pending or because it no longer applies (the route left the path, a window owns the board, or a
    /// newer dismissal closed the gate); a request that no longer applies is dropped.
    func takeBoardRequest(app: AppModel) -> Bool {
        guard boardIsRequested else { return false }
        boardIsRequested = false
        guard canOpenBoard, boardOwner == nil else { return false }
        return VisionNavigation.boardLaunch(app.path) != nil
    }

    private func dropBoardRequest() {
        if boardIsRequested {
            boardIsRequested = false
        }
    }

    /// The board window holding `token` (nil: it never held one) may attach to the game on top: the gate is open
    /// and the window was not asked to go away. A window asked to go away stays out after the gate's timeout too,
    /// until the scene lifecycle confirms its presentation is over (`dismissedBoards`).
    func canAttachBoard(presentation token: UUID?) -> Bool {
        guard closingBoard == nil else { return false }
        if let held = token, dismissedBoards.contains(held) {
            return false
        }
        return true
    }

    /// The board window that held `previous` (nil: it never held a token) wants to show the game on top. It gets
    /// a fresh token unless it may not attach (`canAttachBoard`), or another live window owns the board. nil: it
    /// does not take the board.
    func claimBoard(after previous: UUID?) -> UUID? {
        guard canAttachBoard(presentation: previous) else { return nil }
        guard previous == nil || boardOwner == nil else { return nil }
        if previous == nil && !dismissedBoards.isEmpty {
            // A window that never held a token was never dismissed (`VisionBoardScene.close` gives a window its
            // token before it dismisses it), so this is a new presentation. The board is a single window: every
            // dismissed presentation is over.
            dismissedBoards.removeAll()
        }
        return claimBoard()
    }

    /// The board window's root appeared while holding `token`. For a token that was asked to go away this is a
    /// new presentation of a window that kept its state (a view appears again only after it disappeared), so the
    /// dismissed presentation is over even if it never reported gone.
    func boardAppeared(presentation token: UUID?) {
        if let seen = token, retiredBoard == seen {
            // The retired window is on screen again: it is an ordinary board window from here on.
            retiredBoard = nil
        }
        guard let held = token, dismissedBoards.contains(held) else { return }
        boardPresentationGone(held)
    }

    /// A close signal from the board presentation `token`, as the store's decision of what the window does next.
    /// `dismiss` true: 「返回」 or a board with nothing to show; false: the presentation went away.
    ///
    /// The game is closed only by its owner (`boardClosed(app:owner:)`). A dismissal is requested only while no
    /// window owns the board, and from then until that presentation reports gone (or `closingSeconds` passed) the
    /// hub's gate is closed. The presentation itself stays out of every game until it reports gone, whatever the
    /// time (`dismissedBoards`). A presentation that went away ends the dismissal pending for its own token, and
    /// no other; if a game route was put on the path meanwhile (a 「继续」 after the timeout, which this window
    /// could not show), the route is left alone and a board request is left for the hub (`boardIsRequested`,
    /// `VisionBoardClose.asksHubForBoard`). The board is not opened from here: in the push flow the hub comes back
    /// when this window goes, and a board opened beside it would break KT decision D4. In the fallback flow an
    /// owner that was in the background when it went away closes its game without handing back: no second hub.
    @discardableResult
    func closeBoard(app: AppModel, presentation token: UUID?, dismiss: Bool) -> VisionBoardClose {
        if dismiss, let held = token, retiredBoard == held, !ownsBoard(held) {
            // The backgrounded window whose game was already closed saw its route go. The hub is there (or the
            // system presents it), and the window is left as it is: asked to go away it could be locked out of
            // the next 「继续」 if the system brings it back without a new appearance.
            return VisionBoardClose()
        }
        var wasDismissed: Bool = false
        if let held = token {
            wasDismissed = dismissedBoards.contains(held)
        }
        // The owner went to the background and only now reports gone (fallback flow): the system closed it as the
        // last window. The hub is presented by the system when the app is opened again (the board's launch
        // behaviour is suppressed), so this close does not open a hub of its own.
        var hubComesFromSystem: Bool = false
        if !dismiss && options.opensBoardWithOpenWindow, let held = token {
            hubComesFromSystem = ownsBoard(held) && backgroundedBoard == held
        }
        let closedGame: Bool = boardClosed(app: app, owner: token)
        if closedGame && hubComesFromSystem {
            retiredBoard = token
        }
        let boardIsFree: Bool = boardOwner == nil
        if dismiss && wasDismissed && boardIsFree {
            // 「返回」 on a dismissed window that is still there: a game route it could not show goes with it, so
            // the hub that comes back is not asked to reopen the board. No session exists for that route.
            boardClosed(app: app)
        }
        var result: VisionBoardClose = VisionBoardClose()
        result.closedGame = closedGame
        result.handsBack = (closedGame && !hubComesFromSystem) || (dismiss && boardIsFree)
        result.dismisses = dismiss && boardIsFree
        if !dismiss {
            if let gone = token {
                var routeWaits: Bool = false
                if wasDismissed && boardIsFree {
                    routeWaits = VisionNavigation.boardLaunch(app.path) != nil
                }
                if routeWaits {
                    // The route is already there: a tap still queued asks for the same board, not for a second.
                    playIsQueued = false
                }
                boardPresentationGone(gone)
                if routeWaits {
                    boardIsRequested = true
                    result.asksHubForBoard = true
                }
            }
        } else if result.dismisses, let mine = token {
            boardDismissalRequested(presentation: mine)
        }
        return result
    }

    /// The window of presentation `token` was asked to go away. The hub's gate opens when that presentation
    /// reports gone, or after `closingSeconds`, whichever comes first (one delayed release, not a loop). The
    /// token stays in `dismissedBoards` until the scene lifecycle removes it.
    func boardDismissalRequested(presentation token: UUID) {
        closingTask?.cancel()
        closingBoard = token
        dismissedBoards.insert(token)
        let seconds: Double = closingSeconds
        closingTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return
            }
            if Task.isCancelled {
                return
            }
            self?.boardDismissalTimedOut(presentation: token)
        }
    }

    /// `closingSeconds` passed and presentation `token` did not report gone. The hub's gate opens, so its button
    /// is never dead, and a queued 「继续」 is released. The presentation is not confirmed gone: it stays in
    /// `dismissedBoards` and still cannot attach. If its window is in fact still there, the released 「继续」 only
    /// puts the route on the path; when that window goes, the hub is asked to open the board again
    /// (`boardIsRequested`).
    func boardDismissalTimedOut(presentation token: UUID) {
        boardDismissalEnded(presentation: token)
    }

    /// The scene lifecycle confirmed that presentation `token` is over: it may be forgotten, and its gate opens.
    func boardPresentationGone(_ token: UUID) {
        dismissedBoards.remove(token)
        boardDismissalEnded(presentation: token)
    }

    /// The hub's gate for `token` opens, and a queued 「继续」 is released. Any other token changes nothing.
    func boardDismissalEnded(presentation token: UUID) {
        guard closingBoard == token else { return }
        closingBoard = nil
        closingTask?.cancel()
        closingTask = nil
        if playIsQueued {
            playIsQueued = false
            queuedPlays += 1
        }
    }

    // MARK: - A board backgrounded with no disappearance report (fallback flow)

    /// The scene phase of the board window holding `token`, reported on every phase change and right after the
    /// window took the board. Only the owner's phase is kept. Background counts only after the presentation was
    /// active: a window that is still opening is never marked. Inactive changes nothing.
    func boardPhaseChanged(presentation token: UUID?, phase: VisionBoardPhase) {
        if phase == VisionBoardPhase.active, let seen = token, retiredBoard == seen {
            retiredBoard = nil
        }
        guard ownsBoard(token), let owner = boardOwner else { return }
        switch phase {
        case .active:
            ownerWasActive = true
            if backgroundedBoard != nil {
                backgroundedBoard = nil
            }
        case .background:
            if ownerWasActive && backgroundedBoard != owner {
                backgroundedBoard = owner
            }
        case .inactive:
            break
        }
    }

    /// The hub window appeared or became active. In the fallback flow (`-vision-window open`) the hub was
    /// dismissed when the board opened, so a hub that shows up while the owning board presentation is in the
    /// background means the system closed the board as the app's last window and reported no disappearance. The
    /// game of that presentation is closed through the owner's own close path (`boardClosed(app:owner:)`: paused
    /// and saved, route popped, session ended), so the player comes back through 「继续」 (§4.4 rule 3). True when
    /// it closed the game; every later call finds no owner and does nothing.
    ///
    /// Nothing else is retired: no owner (the hub's own board is still opening), an owner that was never active or
    /// is active again, and the push flow (there the hub stays behind the board and may become active first when
    /// the app returns). The gate and `dismissedBoards` are left alone: the backgrounded window was not asked to
    /// go away, and if the system brings it back for the next 「继续」 it takes the board like any window whose
    /// ownership ended.
    @discardableResult
    func retireBackgroundedBoard(app: AppModel) -> Bool {
        guard options.opensBoardWithOpenWindow, let owner = boardOwner, backgroundedBoard == owner else {
            return false
        }
        let closed: Bool = boardClosed(app: app, owner: owner)
        if closed {
            retiredBoard = owner
        }
        return closed
    }

    private func forgetOwnerPhase() {
        ownerWasActive = false
        if backgroundedBoard != nil {
            backgroundedBoard = nil
        }
    }

    /// `token` is the current owner's.
    func ownsBoard(_ token: UUID?) -> Bool {
        guard let mine = token, let owner = boardOwner else { return false }
        return mine == owner
    }

    /// A close signal from the board presentation holding `token` (its 「返回」, or `VisionBoardPresence` reporting
    /// it gone), as passed on by `closeBoard`. Only the
    /// owner closes the board: its ownership ends and `boardClosed(app:)` runs. From any other instance (a window
    /// that already closed, or one that was replaced) nothing happens: the path, the session and its clock are
    /// left alone. Returns whether the board was closed.
    @discardableResult
    func boardClosed(app: AppModel, owner token: UUID?) -> Bool {
        guard ownsBoard(token) else { return false }
        boardOwner = nil
        forgetOwnerPhase()
        boardClosed(app: app)
        return true
    }

    /// The board closed (§4.4 rule 3): the game is paused and saved, its route is popped and its session ends, in
    /// that order. Coming back goes through 「继续」, which resumes the save, so no launch is replayed and no
    /// `abandoned` record is written. Idempotent: with no game route on top it only prunes. Window code calls
    /// `closeBoard`, which checks ownership first (`boardClosed(app:owner:)`).
    func boardClosed(app: AppModel) {
        guard let launch = VisionNavigation.boardLaunch(app.path) else {
            prune(path: app.path)
            setCurrent(nil)
            return
        }
        if let session = sessions[launch] {
            session.setSceneActive(false)
        }
        app.path = VisionNavigation.pathAfterBoardClosed(app.path)
        prune(path: app.path)
        setCurrent(nil)
        // The route a board request was for is gone.
        dropBoardRequest()
    }

    /// Number of live sessions (tests).
    var sessionCount: Int {
        return sessions.count
    }

    private func setCurrent(_ session: VisionGameSession?) {
        if current !== session {
            current = session
        }
    }
}
