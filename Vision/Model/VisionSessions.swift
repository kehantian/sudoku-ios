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
    /// 「下一题」 / 「下一关」 or 「跳过」 already replaced this session's game (S1b): every later Next or Skip on it is a
    /// no-op. Set only by the session store and by `skip`.
    fileprivate(set) var isHandedOver: Bool = false

    /// The store whose board owner an Infinite generation is bound to (S1b, §3.1.4): the owner token at `start` must
    /// still own the board when the generation returns. nil for a session made outside a store (tests).
    @ObservationIgnored weak var ownerSource: VisionSessionStore? = nil
    /// The board owner token when the Infinite generation started.
    @ObservationIgnored private var ownerAtStart: UUID? = nil
    /// The request the picker admitted for this resume route (S1b): the save found at attach must be that request.
    /// nil for a direct resume, which validates the exact slot and uses its disk request.
    private let admittedRequest: GenerationRequest?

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

    /// The lesson sheet opened from 讲解 on this session's game (S6, learn-infinite plan v2 §3.3.3), bound to the board
    /// owner that opened it; nil = no sheet. Only a matching dismissal or a teardown clears it.
    private(set) var lessonPresentation: VisionLessonPresentation? = nil
    /// The Explain trace load (S6, §3.3.1), owned here and not by a view, keyed by `explainLoadKey`.
    @ObservationIgnored private var explainLoadTask: Task<Void, Never>? = nil
    @ObservationIgnored private var explainLoadKey: VisionExplainTaskKey? = nil
    /// The Explain model a launch fixture opened (`-uitest-explain`): only its own valid load may consume the one-shot
    /// `-vision-explain-lesson` option (`VisionSessionStore.takeLaunchExplainLesson`).
    @ObservationIgnored private weak var launchExplain: ExplainModel? = nil
    /// How the Explain task loads a trace: the shared `ExplainModel.load()`. Tests replace it with a controllable
    /// suspension in front of that call.
    @ObservationIgnored var explainLoad: @MainActor (ExplainModel) async -> Void = {
        (model: ExplainModel) async -> Void in
        await model.load()
    }

    /// Seconds between two elapsed-time checkpoints while the board is active.
    nonisolated static let defaultCheckpointSeconds: Double = 5

    init(launch: GameLaunch, ringRequest: VisionRingRequest? = nil, completesAtLoad: Bool = false,
         checkpointSeconds: Double = VisionGameSession.defaultCheckpointSeconds, storage: VisionSlotGuard? = nil,
         admittedRequest: GenerationRequest? = nil) {
        self.launch = launch
        self.admittedRequest = admittedRequest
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
    ///
    /// S1b: a classic preset Infinite request (`VisionPlayPolicy.infinitePreset`) is generated or resumed through the
    /// same guard (`startInfinite`, `resumeInfinite`); killer, custom and random requests are still refused, and the
    /// `infinite-almost` fixture is shown as itself only in a UI-test launch.
    ///
    /// Vision V1: Minefield is not shown yet. Its requests and slots are refused like killer ones, and a `mine-*`
    /// fixture, which this digit board would draw as digits 1 and 2, shows the classic fixture as a killer one does.
    func start(app: AppModel) {
        guard applyCount == 0, !isEnded else { return }
        applyCount = 1
        appModel = app
        switch launch {
        case .generate(let request):
            if let preset = VisionPlayPolicy.infinitePreset(of: request) {
                startInfinite(request, preset: preset, app: app)
                return
            }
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
            if let preset = VisionPlayPolicy.infinitePreset(ofSlot: slot) {
                resumeInfinite(slot, preset: preset, app: app)
                return
            }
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
            if loaded.isKiller || loaded.isMinefield
                || (loaded.isInfinite && !VisionGameSession.showsInfiniteFixture(loaded, app: app)) {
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
            openLaunchExplain(loaded, app: app)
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

    /// An Infinite fixture (`infinite-almost`) is shown as itself only in a UI-test launch, and only for a classic
    /// preset stream (S1b, §3.1.2).
    static func showsInfiniteFixture(_ loaded: GameModel, app: AppModel) -> Bool {
        return app.config.isUITest && VisionPlayPolicy.infinitePreset(of: loaded.request) != nil
    }

    // MARK: - Infinite attach (S1b, §3.1.4 "Admission and attach")

    /// A new puzzle of the classic stream `preset`: the disk admission must allow exactly this generation now, and
    /// again after the off-main generation, with the same load ticket, the same route on top and the same board owner
    /// token as at the start. Any refusal pops the route.
    private func startInfinite(_ request: GenerationRequest, preset: Preset, app: AppModel) {
        guard let slots = storage,
              slots.admitInfinite(preset, app: app) == VisionAdmission.generate(request) else {
            leave(app)
            return
        }
        ownerAtStart = ownerSource?.boardOwner
        let ticket: GameLoadGate.Ticket = app.beginGameLoad()
        let ownLaunch: GameLaunch = launch
        task = Task { [weak self] in
            let generated: GeneratedPuzzle? = await GameLoader.generate(request)
            // An ended session (its route left, or its owner changed and the store removed it), another owner, a
            // superseded or cancelled load: nothing is published, saved or attached, and the route is left alone.
            guard let session = self, !session.isEnded, session.game == nil, let result = generated,
                  session.ownerSource?.boardOwner == session.ownerAtStart,
                  app.mayApplyGameLoad(ticket, launch: ownLaunch, isCancelled: Task.isCancelled) else { return }
            session.attachGeneratedInfinite(result, preset: preset, app: app)
        }
    }

    /// The generated Infinite puzzle, back on the main actor: admitted again, then its first snapshot is published
    /// create-only into the vacant live name and registered in the shared cache (`publishFirstSave`; no
    /// `didStart()`, so no shared replacement write). Only then does the session hold the game.
    private func attachGeneratedInfinite(_ result: GeneratedPuzzle, preset: Preset, app: AppModel) {
        guard let slots = storage,
              slots.admitInfinite(preset, app: app) == VisionAdmission.generate(result.request) else {
            leave(app)
            return
        }
        let loaded: GameModel = GameModel.fromGenerated(result, app: app)
        guard let owned = slots.publishFirstSave(loaded, app: app) else {
            loaded.close()
            leave(app)
            return
        }
        lease = owned
        game = loaded
        didLoad(loaded)
    }

    /// The in-progress puzzle of the classic stream `preset`: the live bytes are re-read, validated and preserved by
    /// the admission, must be the save of exactly `slot` (and of the request the picker admitted, if any), and must
    /// not change before attachment. The model is built from those disk bytes, whatever the shared cache holds.
    private func resumeInfinite(_ slot: String, preset: Preset, app: AppModel) {
        guard let slots = storage,
              case .resume(let save, let data) = slots.admitInfinite(preset, app: app),
              SaveSlot.key(for: save.request) == slot,
              admittedRequest == nil || admittedRequest == save.request,
              let attached = slots.attachResume(save, data: data, app: app) else {
            leave(app)
            return
        }
        lease = attached.1
        game = attached.0
        didLoad(attached.0)
    }

    /// The session is generating a classic preset Infinite puzzle (its game not attached yet).
    var isGeneratingInfinite: Bool {
        guard applyCount == 1, !isEnded, game == nil, task != nil, case .generate(let request) = launch else {
            return false
        }
        return VisionPlayPolicy.infinitePreset(of: request) != nil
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
        // S6: a lesson sheet of this session's game closes first, its clock left paused (§3.3.3).
        invalidateLesson()
        isEnded = true
        ringCell = nil
        task?.cancel()
        task = nil
        cancelExplainTask()
        updateCheckpointing()
    }

    // MARK: - Input (the ring rules of `VisionRingRules`, then the shared `GameModel`)

    /// A pinch on a cell (§5.1, §5.3).
    func tapCell(_ cell: Int) {
        guard let current = game, !isEnded, !current.isCompleted, current.explain == nil, cell >= 0,
              cell < current.state.cells.count else {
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
        guard let current = game, !isEnded, current.explain == nil, let cell = ringCell, current.selected == cell else {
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
        act(current, completes: finishes, action: VisionCompletingAction.entry(cell: cell, digit: digit)) { () -> Void in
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
        guard let current = game, !isEnded, !current.isCompleted, current.explain == nil else { return }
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
        guard let current = game, !isEnded, current.explain == nil else { return }
        ringCell = VisionRingRules.ringAfterAction()
        let finishes: Bool = VisionGameSession.completes(current) { (state: inout GameState) -> Void in
            _ = state.undo()
        }
        act(current, completes: finishes, action: VisionCompletingAction.undo) { () -> Void in
            current.undo()
        }
    }

    func erase() {
        guard let current = game, !isEnded, current.explain == nil else { return }
        ringCell = VisionRingRules.ringAfterAction()
        write(current) { () -> Void in
            current.erase()
        }
    }

    /// 「提示」 opens 讲解 like iOS (S6, KT decisions D9 and D-L7): the shared `GameModel.openExplain()` builds the
    /// explanation of the board as it is, sets the sticky `assisted` flag and saves (through the write guard); the
    /// board, the notes and the hint count are unchanged, and only 「填入」 fills a cell. The ring closes and the
    /// session's Explain task loads the trace (`syncExplain`).
    func hint() {
        guard let current = game, !isEnded, !current.isCompleted, !current.isClosed, current.explain == nil,
              lessonPresentation == nil else { return }
        ringCell = VisionRingRules.ringAfterAction()
        write(current) { () -> Void in
            current.openExplain()
        }
        syncExplain()
    }

    /// 「重新开始」, from the confirmation dialog of the top ornament's menu.
    func restart() {
        guard let current = game, !isEnded, current.explain == nil else { return }
        ringCell = VisionRingRules.ringAfterAction()
        write(current) { () -> Void in
            current.restart()
        }
    }

    // MARK: - 讲解 (S6, learn-infinite plan v2 §3.3)

    /// 讲解 is open on this session's game: the live controls are frozen (§3.3.2).
    var isExplaining: Bool {
        return game?.explain != nil
    }

    /// The Explain trace load of the current Explain model (tests await it); nil when none is wanted.
    var explainTask: Task<Void, Never>? {
        return explainLoadTask
    }

    /// Starts, keeps or cancels the session-owned Explain task (§3.3.1). It is keyed by the Explain model's identity,
    /// its `loadKey`, the game and the board owner token: an equal key keeps the running (or finished) task; any other
    /// state cancels it. Called after every Explain action and when the board sees the model, key or owner change.
    /// No task without an open Explain model of a live game, or without a board owner.
    func syncExplain() {
        guard !isEnded, let current = game, !current.isClosed, !current.isCompleted, let model = current.explain,
              let owner = ownerSource?.boardOwner else {
            cancelExplainTask()
            return
        }
        let key: VisionExplainTaskKey = VisionExplainTaskKey(model: ObjectIdentifier(model), loadKey: model.loadKey,
                                                             owner: owner, game: ObjectIdentifier(current))
        if explainLoadKey == key && explainLoadTask != nil {
            return
        }
        cancelExplainTask()
        explainLoadKey = key
        let load: @MainActor (ExplainModel) async -> Void = explainLoad
        explainLoadTask = Task { [weak self] in
            await load(model)
            let cancelled: Bool = Task.isCancelled
            self?.explainLoadFinished(model: model, key: key, game: current, cancelled: cancelled)
        }
    }

    private func cancelExplainTask() {
        explainLoadTask?.cancel()
        explainLoadTask = nil
        explainLoadKey = nil
    }

    /// After `await load`: only an uncancelled task that is still this session's task, of the unended current session
    /// of the same game and top route, whose captured owner still owns the board and whose Explain model and key are
    /// still the game's, may act. Then the one-shot launch lesson option is consumed, once, by the load of the launch
    /// fixture's own Explain model only; it opens the lesson only when the loaded card has a lesson.
    private func explainLoadFinished(model: ExplainModel, key: VisionExplainTaskKey, game loaded: GameModel,
                                     cancelled: Bool) {
        guard !cancelled, explainLoadKey == key, !isEnded, let source = ownerSource, source.current === self,
              let current = game, current === loaded, ObjectIdentifier(current) == key.game,
              let app = appModel, app.path.last == Route.game(launch), source.boardOwner == key.owner,
              let shown = current.explain, shown === model, model.loadKey == key.loadKey, !model.isLoading else {
            return
        }
        guard let launched = launchExplain, launched === model else { return }
        launchExplain = nil
        guard source.takeLaunchExplainLesson(app: app) else { return }
        if model.lessonEntry != nil {
            openExplainLesson(owner: key.owner)
        }
    }

    /// `-uitest-explain` (UI-test launches only): once the fixture is loaded and its board has claimed ownership,
    /// 讲解 opens as 「提示」 does, focused on `config.explainFocus` (nil for `open`).
    private func openLaunchExplain(_ loaded: GameModel, app: AppModel) {
        guard app.config.isUITest, app.config.explain != nil, !isEnded, game === loaded, !loaded.isCompleted,
              !loaded.isClosed, loaded.explain == nil, ownerSource?.boardOwner != nil else { return }
        ringCell = nil
        write(loaded) { () -> Void in
            loaded.openExplain(focus: app.config.explainFocus)
        }
        launchExplain = loaded.explain
        syncExplain()
    }

    /// The game an Explain control may act on: 讲解 open on a live game and no lesson sheet presented (§3.3.2).
    private func explainGame() -> GameModel? {
        guard let current = game, !isEnded, !current.isClosed, current.explain != nil,
              lessonPresentation == nil else { return nil }
        return current
    }

    /// ‹ of the panel.
    func explainGoBack() {
        explainGame()?.explainGoBack()
    }

    /// › of the panel.
    func explainGoForward() {
        explainGame()?.explainGoForward()
    }

    /// ⏭ of the panel: the next digit's first card.
    func explainNextDigit() {
        explainGame()?.explainNextDigit()
    }

    /// 「从头讲」 / 「从当前讲」 (iOS's own source control): a new trace, loaded by the session's task.
    func explainToggleSource() {
        guard let current = explainGame() else { return }
        current.toggleExplainSource()
        syncExplain()
    }

    /// ✕ of the panel: back to the normal controls; the board and notes were never touched. The task is cancelled.
    func closeExplain() {
        guard let current = explainGame() else { return }
        current.closeExplain()
        ringCell = nil
        syncExplain()
    }

    /// 「填入」: the only Explain action that changes cells. The shared `applyExplainedStep()` fills the chapter's cell
    /// as a counted hint (not undoable) and moves to the next chapter, through the write guard; an action that
    /// finishes the game goes through the level-completion guard or the Infinite hold (`act`, §3.1.4), with the
    /// predicted post-action state (`assisted`, hints + 1) in the hold's `.tx`.
    func explainApply() {
        guard let current = explainGame(), let cell = current.explainApplyCell else { return }
        ringCell = nil
        let finishes: Bool = VisionGameSession.completes(current) { (state: inout GameState) -> Void in
            _ = state.hint(preferred: cell)
        }
        act(current, completes: finishes, action: VisionCompletingAction.explainApply) { () -> Void in
            current.applyExplainedStep()
        }
        syncExplain()
        updateCheckpointing()
    }

    /// 「教学 ›」 (`explain_lesson`, §3.3.3): from the current board owner `owner`, for the current session of the
    /// game route on top, while the loaded card has a lesson. The shared `openExplainLesson()` pauses the clock and
    /// saves (through the write guard); then a presentation with a fresh identity, the owner and the lesson is kept
    /// until a matching dismissal or a teardown. True when the sheet is to be presented.
    @discardableResult
    func openExplainLesson(owner: UUID?) -> Bool {
        guard lessonPresentation == nil, !isEnded, let current = game, !current.isClosed, !current.isCompleted,
              let model = current.explain, !model.isLoading, model.lessonEntry != nil, current.explainLesson == nil,
              let source = ownerSource, source.current === self, let mine = owner, source.boardOwner == mine,
              let app = appModel, app.path.last == Route.game(launch) else { return false }
        ringCell = nil
        write(current) { () -> Void in
            current.openExplainLesson()
        }
        guard let link = current.explainLesson else { return false }
        guard !current.isClosed, !isEnded, app.path.last == Route.game(launch) else {
            // The write was refused and the route went: the lesson closes with the clock left paused.
            current.closeLessonSheet(isActiveDestination: false, sceneActive: false)
            return false
        }
        lessonPresentation = VisionLessonPresentation(id: UUID(), owner: mine, link: link,
                                                      game: ObjectIdentifier(current))
        return true
    }

    /// Every dismissal of the lesson sheet (its binding's nil setter, `onDismiss`, its ✕) with the presentation
    /// identity and owner it captured. Only the matching live presentation of the current session, game, top route
    /// and board owner is closed, and it is consumed before the shared clock code runs; a duplicate or stale call
    /// does nothing. The owning board's latest reported phase decides: active, the shared lesson close runs the clock
    /// again (and `resume()` restores the scene flag, as iOS does); otherwise the clock stays paused until the board
    /// reports an active phase. True when this call closed the lesson.
    @discardableResult
    func dismissLesson(_ id: UUID, owner: UUID?) -> Bool {
        guard let shown = lessonPresentation, shown.id == id, let mine = owner, shown.owner == mine, !isEnded,
              let source = ownerSource, source.current === self, source.boardOwner == mine,
              let current = game, ObjectIdentifier(current) == shown.game,
              let app = appModel, app.path.last == Route.game(launch) else { return false }
        lessonPresentation = nil
        guard current.explainLesson != nil else { return false }
        let active: Bool = source.ownerPhase == VisionBoardPhase.active
        current.closeLessonSheet(isActiveDestination: true, sceneActive: active)
        if active {
            current.resume()
        }
        return true
    }

    /// Teardown of the lesson sheet (board closed, route or session replaced, owner lost): the presentation is
    /// invalidated (which also clears the sheet's binding) and the shared lesson closes with destination and scene
    /// both false, so the clock stays paused. Idempotent.
    func invalidateLesson() {
        guard lessonPresentation != nil else { return }
        lessonPresentation = nil
        game?.closeLessonSheet(isActiveDestination: false, sceneActive: false)
    }

    /// The board was taken by the window holding `owner` (`VisionSessionStore.claimBoard`): a lesson sheet or an
    /// Explain task of another owner goes. The new owner's board syncs the task again.
    func boardOwnerChanged(to owner: UUID) {
        if let shown = lessonPresentation, shown.owner != owner {
            invalidateLesson()
        }
        if let key = explainLoadKey, key.owner != owner {
            cancelExplainTask()
        }
    }

    // MARK: - The write and outcome guards (S1a)

    /// 「下一关」 may replace this game: it is finished, and a persistent game's completion was verified on disk
    /// and its save archived (`VisionSlotGuard.completeLevel`).
    var canPlayNext: Bool {
        guard let current = game, current.isCompleted, !isEnded, !isHandedOver else { return false }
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
    ///
    /// S1b: a finishing action of a persistent classic preset Infinite game goes through the Infinite hold
    /// (`VisionSlotGuard.completeInfinite`), which applies `action` itself (`body` is not run). A persistent
    /// finishing action of any other request is not run at all.
    private func act(_ current: GameModel, completes: Bool, action: VisionCompletingAction, _ body: () -> Void) {
        guard completes, current.persists else {
            write(current, body)
            return
        }
        guard let slots = storage, let owned = lease, owned.isWritable, let app = appModel else { return }
        let result: VisionOutcomeResult
        if VisionPlayPolicy.isClassicLevel(current.request) {
            result = slots.completeLevel(current, lease: owned, app: app, body)
        } else if VisionPlayPolicy.infinitePreset(of: current.request) != nil {
            result = slots.completeInfinite(current, lease: owned, app: app, action: action)
        } else {
            return
        }
        // A successful hold also ends the lease's writability: the finished game is checked first.
        if current.isCompleted {
            outcome = result
            updateCheckpointing()
        } else if !owned.isWritable {
            revoked(current, app: app)
        }
    }

    // MARK: - 「跳过」 (S1b, §3.1.5)

    /// 「跳过」 on the unfinished Infinite game of this session. A persistent game goes through the hold
    /// (`VisionSlotGuard.skipInfinite`: the live save is held, the game closed, the shared `skipInfinite` records the
    /// outcome and replaces the top route, then both outcomes and the vacant live name are verified). A fixture that
    /// records nothing is only closed: the store puts the disk-admitted successor on top. Call through
    /// `VisionSessionStore.skip`, which checks the session, its route and the board owner first.
    fileprivate func skip(app: AppModel) -> VisionSkipResult {
        guard let current = game, !isEnded, !isHandedOver, VisionPlayPolicy.infinitePreset(of: current.request) != nil,
              !current.isCompleted, !current.isClosed, current.explain == nil,
              app.path.last == Route.game(launch) else {
            return VisionSkipResult.refused
        }
        ringCell = nil
        guard current.persists else {
            isHandedOver = true
            current.close()
            updateCheckpointing()
            return VisionSkipResult.closed
        }
        guard let slots = storage, let owned = lease, owned.isWritable else { return VisionSkipResult.refused }
        switch slots.skipInfinite(current, lease: owned, app: app) {
        case .retired:
            isHandedOver = true
            outcome = VisionOutcomeResult.retired
            updateCheckpointing()
            return VisionSkipResult.recorded
        case .unverified:
            // The predecessor stays held and the store's outcome gate is closed. Either the guard already restored
            // the old top and popped it, or the shared action never ran and the route is still there: it goes now.
            isHandedOver = true
            outcome = VisionOutcomeResult.unverified
            if !current.isClosed {
                current.close()
            }
            updateCheckpointing()
            leave(app)
            return VisionSkipResult.left
        case .refused:
            if !owned.isWritable {
                revoked(current, app: app)
                return VisionSkipResult.left
            }
            return VisionSkipResult.refused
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
        guard let request = ringRequest, ringCell == nil, !loaded.isCompleted, loaded.explain == nil else { return }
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
            act(loaded, completes: finishes, action: VisionCompletingAction.entry(cell: i, digit: digit)) { () -> Void in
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

/// What `VisionGameSession.skip` did (S1b).
enum VisionSkipResult: Equatable {
    /// Nothing: the session, game or guard refused before any change.
    case refused
    /// A fixture that records nothing was closed; the store puts the successor on top.
    case closed
    /// The skip was recorded and verified; the shared action put its successor on top.
    case recorded
    /// The game was closed and its route left the path (an unverified or revoked skip).
    case left
}

/// A tap made while the hub's gate was closed (S1b, §3.1.5): what it asked for, where and when.
struct VisionPlayIntent: Equatable {
    enum Kind: Equatable {
        /// The hub's 「继续」 / 「开始」.
        case hub
        /// A row of the Infinite picker.
        case infinite(Preset)
    }

    let kind: Kind
    /// The hub path (`VisionNavigation.hubPath`) the tap was made on.
    let origin: [Route]
    /// The hub navigation revision at the tap (`VisionSessionStore.hubRevision`).
    let revision: Int
}

/// The one-shot Learn-to-hub return probe of a UI-test launch (S3, learn-infinite plan §3.2.4,
/// `-vision-learn-return 1`): the Learn root asks the hub to go away, the hub's disappearance is reported, the Learn
/// root runs the guarded 「游戏」 return action, and the hub's next appearance writes the marker the CI step requires.
enum VisionLearnReturnProbe: Equatable {
    /// Not started (or not asked for).
    case idle
    /// The Learn root requested `dismissWindow(id: hub)`.
    case dismissingHub
    /// The hub's root disappeared.
    case hubGone
    /// The Learn root ran the guarded return action and opened the hub.
    case reopening
    /// The hub appeared again and wrote the marker.
    case done
    /// The guarded return action refused (a board owned or pending): no marker.
    case refused
}

/// What a picker tap asks the hub to do (`VisionSessionStore.playInfinite`).
enum VisionPickerResult: Equatable {
    /// Open the board for the game route now on top (just appended, or already waiting for this picker).
    case openPendingBoard
}

/// A digit a bead just placed: the bead travels from its slot into `cell` (§5.3).
struct VisionCommit: Equatable {
    let serial: Int
    let digit: Int
    let cell: Int
}

/// The key of a session's Explain task (S6, §3.3.1): the Explain model's identity, its trace key, the board owner token
/// and the game it belongs to.
struct VisionExplainTaskKey: Equatable {
    let model: ObjectIdentifier
    let loadKey: Int
    let owner: UUID
    let game: ObjectIdentifier
}

/// The lesson sheet opened from 讲解 (S6, §3.3.3): a fresh identity per opening, the board owner that opened it, the
/// lesson card and the game it belongs to. The sheet is bound to exactly this value.
struct VisionLessonPresentation: Identifiable, Equatable {
    let id: UUID
    let owner: UUID
    let link: LessonLink
    let game: ObjectIdentifier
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
    /// S6 (§3.3.3): the owning presentation's latest reported scene phase (nil before its first report). A lesson
    /// sheet's dismissal reads it, never the sheet's own phase.
    @ObservationIgnored private(set) var ownerPhase: VisionBoardPhase? = nil
    /// S6: the `-vision-explain-lesson` option was consumed (`takeLaunchExplainLesson`), once per process.
    @ObservationIgnored private(set) var didTakeLaunchExplainLesson: Bool = false

    /// The latest tap made while the gate was closed (S1b: a 「继续」 or a picker row), with its origin. The gate
    /// opening only signals it (`queuedPlays`); the active hub takes it (`takeQueuedIntent`).
    private(set) var pendingIntent: VisionPlayIntent? = nil

    /// Raised whenever the hub's own navigation changes (the picker is entered or left, by any means): a queued tap
    /// from an earlier page, or from an earlier visit of an equal page, no longer applies.
    private(set) var hubRevision: Int = 0

    /// The `-vision-hub` page was entered (or declined) on the first hub appearance.
    @ObservationIgnored private var didEnterHubPage: Bool = false

    /// The requests the picker admitted for its resume routes, until the route leaves the path (S1b).
    @ObservationIgnored private var admittedRequests: [GameLaunch: GenerationRequest] = [:]

    /// S3 (learn-infinite plan §3.2.4): the first hub appearance looked at `-uitest-tab learn` and opened the Learn
    /// window for it, once per process (`takeLearnAtLaunch`).
    @ObservationIgnored private(set) var didOpenLearnAtLaunch: Bool = false
    /// S3: the `-vision-lesson` selector was consumed, once per process, when the Learn window first appeared
    /// (`takeLaunchLesson`).
    @ObservationIgnored private(set) var didApplyLaunchLesson: Bool = false
    /// S3: the one-shot Learn-to-hub return probe (`-vision-learn-return 1`). The Learn root observes it.
    private(set) var learnReturnProbe: VisionLearnReturnProbe = VisionLearnReturnProbe.idle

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
                                                           checkpointSeconds: checkpointSeconds, storage: storage,
                                                           admittedRequest: admittedRequests[launch])
        created.ownerSource = self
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
        for launch in admittedRequests.keys where !live.contains(launch) {
            admittedRequests[launch] = nil
        }
    }

    // MARK: - Board ownership

    /// A board window instance that shows a game takes the board: it gets a fresh token, and any earlier owner
    /// stops being one. Ownership is an identity, not a launch: closing a game and continuing it gives an equal
    /// `GameLaunch.resume("main")`, so a launch cannot tell the old window's late close signal from the new
    /// window's own.
    ///
    /// S1b: ownership changing while an Infinite puzzle generates ends that unfinished session and removes it, so
    /// its generation can never publish or attach; the new owner's attach starts a fresh session for the route.
    func claimBoard() -> UUID {
        let token: UUID = UUID()
        boardOwner = token
        // S6 (§3.3.1, §3.3.3): a lesson sheet or an Explain task of the previous owner goes.
        for (_, session) in sessions {
            session.boardOwnerChanged(to: token)
        }
        for (launch, session) in sessions where session.isGeneratingInfinite {
            session.end()
            sessions[launch] = nil
            if current === session {
                setCurrent(nil)
            }
        }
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
    ///
    /// S1b: the queued tap is the store's single pending intent (`pendingIntent`), replaced by the latest tap; a tap
    /// made with the gate open supersedes it.
    @discardableResult
    func playFromHub(_ app: AppModel) -> VisionPlayAction? {
        guard canOpenBoard else {
            queue(VisionPlayIntent.Kind.hub, app: app)
            return nil
        }
        pendingIntent = nil
        // The hub opens the board right after this call, which is all a pending board request asks for.
        dropBoardRequest()
        return VisionPlayPolicy.play(app, storage: storage)
    }

    // MARK: - The Infinite picker (S1b, §3.1.5)

    /// The hub path of the Infinite picker: the classic picker only (KT decision D-I1).
    static let pickerPath: [Route] = [Route.infinite(GameMode.classic)]

    /// The hub's 「无限」: enters the classic picker, only from the hub's root with no game route and no board owner.
    /// The picker already showing is a no-op, so rapid taps leave one picker. True when it entered.
    @discardableResult
    func openInfinitePicker(app: AppModel) -> Bool {
        guard VisionNavigation.gameLaunches(app.path).isEmpty, boardOwner == nil,
              VisionNavigation.hubPath(app.path).isEmpty else { return false }
        VisionStorage.pinClassic(app)
        app.openInfinite()
        guard VisionNavigation.hubPath(app.path) == VisionSessionStore.pickerPath else {
            // The shared model opened another mode's picker: not a page of this app.
            app.path = []
            hubNavigated()
            return false
        }
        hubNavigated()
        return true
    }

    /// The hub's navigation stack set its part of the path (a back gesture or button): the hub pages change, every
    /// game route stays on top (`VisionNavigation.path(_:withHubPath:)`). An equal value changes nothing.
    func setHubPath(_ hub: [Route], app: AppModel) {
        let wanted: [Route] = VisionNavigation.hubPath(hub)
        guard wanted != VisionNavigation.hubPath(app.path) else { return }
        app.path = VisionNavigation.path(app.path, withHubPath: wanted)
        hubNavigated()
    }

    /// `-vision-hub infinite` (UI-test launches only): the first hub appearance enters the picker, once.
    @discardableResult
    func enterLaunchHubPage(app: AppModel) -> Bool {
        guard !didEnterHubPage else { return false }
        didEnterHubPage = true
        guard app.config.isUITest, options.hubPage == VisionHubPage.infinite else { return false }
        return openInfinitePicker(app: app)
    }

    /// A row of the picker. While the gate is closed the tap is queued (nil). Otherwise, from the picker only:
    /// with a game route already waiting for this picker and no board owner, that route is to be opened (no second
    /// route); with no game route, the production disk admission decides, and exactly one admitted
    /// `.game(launch)` is appended (a resume carries its admitted request to the attach). A refusal appends nothing.
    /// The shared `startInfinite` is never used: it derives its route from the shared cache and cursor.
    @discardableResult
    func playInfinite(_ preset: Preset, app: AppModel) -> VisionPickerResult? {
        guard canOpenBoard else {
            queue(VisionPlayIntent.Kind.infinite(preset), app: app)
            return nil
        }
        pendingIntent = nil
        guard VisionNavigation.hubPath(app.path) == VisionSessionStore.pickerPath, boardOwner == nil else {
            return nil
        }
        if VisionNavigation.boardLaunch(app.path) != nil {
            dropBoardRequest()
            return VisionPickerResult.openPendingBoard
        }
        guard VisionNavigation.gameLaunches(app.path).isEmpty, let next = admittedLaunch(preset, app: app) else {
            return nil
        }
        app.path.append(Route.game(next))
        dropBoardRequest()
        return VisionPickerResult.openPendingBoard
    }

    /// The light availability of the picker row of `preset` (no disk access, safe to compute in an action): the
    /// prepared store is real, the migration complete and the live name not refused for this process. A tap still
    /// runs the full disk admission.
    func isInfiniteAvailable(_ preset: Preset) -> Bool {
        guard let slots = storage else { return false }
        return !slots.prepared.isFallback && slots.levelAttachAllowed
            && !slots.blockedNames.contains(VisionSlotNames.presetFileName(preset))
    }

    /// The active hub takes the queued tap (once): nil while the gate is closed or when nothing is queued. A taken
    /// intent is cleared before it is checked, and returned only if the hub is still on the page and visit it was
    /// made on, with no game route and no board owner; the hub then dispatches it without queueing it again.
    func takeQueuedIntent(app: AppModel) -> VisionPlayIntent? {
        guard canOpenBoard, let intent = pendingIntent else { return nil }
        pendingIntent = nil
        guard intent.revision == hubRevision, intent.origin == VisionNavigation.hubPath(app.path),
              VisionNavigation.gameLaunches(app.path).isEmpty, boardOwner == nil else { return nil }
        return intent
    }

    /// Records the latest tap made while the gate is closed. A picker tap counts only on the picker.
    private func queue(_ kind: VisionPlayIntent.Kind, app: AppModel) {
        let origin: [Route] = VisionNavigation.hubPath(app.path)
        if case .infinite = kind, origin != VisionSessionStore.pickerPath {
            return
        }
        pendingIntent = VisionPlayIntent(kind: kind, origin: origin, revision: hubRevision)
    }

    /// The hub's own pages changed: a new revision, and any queued tap is discarded.
    private func hubNavigated() {
        hubRevision += 1
        pendingIntent = nil
    }

    /// The disk admission of the classic stream `preset` as a launch: a generation at the disk cursor, or the
    /// resume of the live save with its admitted request remembered for the attach; nil when refused.
    private func admittedLaunch(_ preset: Preset, app: AppModel) -> GameLaunch? {
        guard let slots = storage else { return nil }
        switch slots.admitInfinite(preset, app: app) {
        case .generate(let request):
            return GameLaunch.generate(request)
        case .resume(let save, _):
            let launch: GameLaunch = GameLaunch.resume(SaveSlot.key(for: save.request))
            admittedRequests[launch] = save.request
            return launch
        case .refused:
            return nil
        }
    }

    // MARK: - 「下一关」 / 「下一题」 and 「跳过」

    /// 「下一关」 / 「下一题」 on the completion card (S1a, S1b): only for the current session of the game route on top,
    /// from the current board owner (`owner`; nil only while no board owns, as in hosted tests), once its game is
    /// finished and, for a persistent game, its completion verified and its save retired
    /// (`VisionGameSession.canPlayNext`). A level continues through the shared level Next policy; an Infinite game
    /// is replaced in place by the disk-admitted successor of its stream (`replaceTop`). A second tap finds the
    /// session handed over and does nothing. False when nothing happened (a refused successor blocks Next).
    @discardableResult
    func playNext(app: AppModel, session: VisionGameSession, owner: UUID? = nil) -> Bool {
        guard current === session, owner == boardOwner, !session.isHandedOver, session.canPlayNext,
              let game = session.game, VisionNavigation.boardLaunch(app.path) == session.launch else { return false }
        if let preset = VisionPlayPolicy.infinitePreset(of: game.request) {
            guard let next = admittedLaunch(preset, app: app) else { return false }
            session.isHandedOver = true
            app.replaceTop(with: next)
            retire(session, app: app)
            return true
        }
        session.isHandedOver = true
        app.playNext(after: game.request)
        return true
    }

    /// 「跳过」 from the board's menu (S1b): only for the current session of the game route on top and from the current
    /// board owner. The session records the skip through the hold (or, for a fixture that records nothing, only
    /// closes the game); then the successor on top must be the disk-admitted one, or it is taken off again. True when
    /// the skip changed something.
    @discardableResult
    func skip(app: AppModel, session: VisionGameSession, owner: UUID?) -> Bool {
        guard current === session, owner == boardOwner,
              VisionNavigation.boardLaunch(app.path) == session.launch,
              let game = session.game, let preset = VisionPlayPolicy.infinitePreset(of: game.request) else {
            return false
        }
        switch session.skip(app: app) {
        case .refused:
            return false
        case .left:
            prune(path: app.path)
            return true
        case .closed:
            if let next = admittedLaunch(preset, app: app) {
                app.replaceTop(with: next)
            } else {
                app.leaveGame()
            }
            retire(session, app: app)
            return true
        case .recorded:
            let successor: GameLaunch? = VisionNavigation.boardLaunch(app.path)
            if let shown = successor, shown != session.launch, shown == admittedLaunch(preset, app: app) {
                retire(session, app: app)
                return true
            }
            // The shared action's successor does not agree with the disk admission: it is not attached.
            if successor != nil {
                app.leaveGame()
            }
            retire(session, app: app)
            return true
        }
    }

    /// A handed-over session ends now, even if an equal launch replaced it, so the board attaches a fresh one.
    private func retire(_ session: VisionGameSession, app: AppModel) {
        session.end()
        if sessions[session.launch] === session {
            sessions[session.launch] = nil
        }
        if current === session {
            setCurrent(nil)
        }
        prune(path: app.path)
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
                    pendingIntent = nil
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

    /// The hub's gate for `token` opens, and a queued tap is released (signalled, not consumed). Any other token
    /// changes nothing.
    func boardDismissalEnded(presentation token: UUID) {
        guard closingBoard == token else { return }
        closingBoard = nil
        closingTask?.cancel()
        closingTask = nil
        if pendingIntent != nil {
            // Signalled once per release; the intent itself is left for the active hub (`takeQueuedIntent`).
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
        ownerPhase = phase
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
        ownerPhase = nil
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
            // S6 (§3.3.3): a lesson sheet of this game closes first, with its clock paused.
            session.invalidateLesson()
            session.setSceneActive(false)
        }
        app.path = VisionNavigation.pathAfterBoardClosed(app.path)
        prune(path: app.path)
        setCurrent(nil)
        // The route a board request was for is gone.
        dropBoardRequest()
    }

    // MARK: - 讲解 (S6, learn-infinite plan §3.3.3)

    /// The `-vision-explain-lesson 1` option (UI-test launches only), consumed on the first call: true once, when the
    /// option was given. Only a launch fixture's valid Explain load calls it (`VisionGameSession`).
    func takeLaunchExplainLesson(app: AppModel) -> Bool {
        guard !didTakeLaunchExplainLesson else { return false }
        didTakeLaunchExplainLesson = true
        return app.config.isUITest && options.explainLesson
    }

    // MARK: - Learn (S3, learn-infinite plan §3.2.4)

    /// The hub's first appearance opens the Learn window when the launch asked for it (`-uitest-tab learn` in a
    /// UI-test launch). True once per process; every later call is false.
    func takeLearnAtLaunch(app: AppModel) -> Bool {
        guard !didOpenLearnAtLaunch else { return false }
        didOpenLearnAtLaunch = true
        return app.config.isUITest && app.config.initialTab == AppTab.learn
    }

    /// The lesson card of `-vision-lesson` (UI-test launches only), validated against the shipped groups and the
    /// lesson's deck (`VisionLearnCatalog.link(selector:groups:)`). Consumed on the first call: later calls, and an
    /// invalid selector, give nil (the Learn window then shows its list).
    func takeLaunchLesson(app: AppModel) -> LessonLink? {
        guard !didApplyLaunchLesson else { return nil }
        didApplyLaunchLesson = true
        guard app.config.isUITest else { return nil }
        return VisionLearnCatalog.link(selector: options.lesson)
    }

    /// The Learn window's 「游戏」 return may bring the hub forward: no board window owns the board, no game route is
    /// on the path, no board request is pending and the board's dismissal gate is open. Any of those means a board
    /// is shown or about to be shown in place of the hub (KT decision D4), so the hub must not be opened beside it.
    func canReturnToHub(app: AppModel) -> Bool {
        return boardOwner == nil && VisionNavigation.gameLaunches(app.path).isEmpty && !boardIsRequested
            && canOpenBoard
    }

    /// The Learn root's first appearance starts the return probe: only with `-vision-learn-return 1` in a UI-test
    /// launch that opened Learn through `-uitest-tab learn`, and only from `idle`. True: the root now asks the hub
    /// window to go away.
    func beginLearnReturnProbe(app: AppModel) -> Bool {
        guard learnReturnProbe == VisionLearnReturnProbe.idle, options.learnReturn, app.config.isUITest,
              app.config.initialTab == AppTab.learn else { return false }
        learnReturnProbe = VisionLearnReturnProbe.dismissingHub
        return true
    }

    /// The hub's root disappeared. Advances the probe only after the probe asked the hub to go away.
    func hubDisappeared() {
        if learnReturnProbe == VisionLearnReturnProbe.dismissingHub {
            learnReturnProbe = VisionLearnReturnProbe.hubGone
        }
    }

    /// The still-mounted Learn root takes the probe's return step (once): true when the hub is gone and the root
    /// must now run the guarded return action.
    func takeLearnReturnStep() -> Bool {
        guard learnReturnProbe == VisionLearnReturnProbe.hubGone else { return false }
        learnReturnProbe = VisionLearnReturnProbe.reopening
        return true
    }

    /// The guarded return action refused the probe's request: the probe ends without a marker.
    func learnReturnRefused() {
        if learnReturnProbe == VisionLearnReturnProbe.reopening {
            learnReturnProbe = VisionLearnReturnProbe.refused
        }
    }

    /// The hub's root appeared. True exactly once: the first appearance after the probe's return request, which is
    /// the one that writes the completion marker (`VisionLearnLaunch.writeReturnMarker`).
    func hubAppeared() -> Bool {
        guard learnReturnProbe == VisionLearnReturnProbe.reopening else { return false }
        learnReturnProbe = VisionLearnReturnProbe.done
        return true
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
