import SwiftUI
import SudokuCore

/// Game screen: loads (generates / resumes / fixture) the game, then shows board + controls.
struct GameView: View {
    let launch: GameLaunch

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var model: GameModel? = nil

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PageBackground(mode: backgroundMode, style: BackgroundStyle.game) }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .environment(\.shareSheetDynamicTypeSize, dynamicTypeSize)
            .task {
                await load()
            }
            .onDisappear {
                model?.pause()
            }
            .onChange(of: scenePhase) { _, phase in
                handleScenePhase(phase)
            }
    }

    /// A1-4: a generated board cross-fades in over its placeholder (`BoardMotion.arriveDuration`). Both branches fill
    /// the same space, so the layout is the one of the plain swap.
    private var content: some View {
        let fades: Bool = arrivalFades
        return ZStack {
            if let model = model {
                GameContent(model: model, launch: launch)
                    .transition(BoardMotion.arriveTransition(fades))
            } else {
                GeneratingPlaceholder(minefield: backgroundMode == GameMode.minefield)
                    .transition(BoardMotion.arriveTransition(fades))
            }
        }
        .animation(BoardMotion.arriveAnimation(fades), value: model != nil)
    }

    /// Only a generated game fades in: a resumed game or a fixture is there within a frame, and a fade would ghost the
    /// 「生成中」 placeholder over it. Off with Reduce Motion and in UI tests without `-uitest-motion 1`.
    private var arrivalFades: Bool {
        guard BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config) else { return false }
        switch launch {
        case .generate:
            return true
        case .resume, .fixture:
            return false
        }
    }

    /// Mode that tints the background: the loaded game's, else the launch's, else the home selection.
    private var backgroundMode: GameMode {
        if let model = model {
            return model.request.mode
        }
        switch launch {
        case .generate(let request):
            return request.mode
        case .resume(let slot):
            return app.knownRequest(slot: slot)?.mode ?? app.selectedMode
        case .fixture:
            return app.selectedMode
        }
    }

    private var title: String {
        if let model = model {
            // The victory overlay keeps the bar's height but shows nothing in it (PLAN-app8 D2).
            return model.showsCompletion ? "" : model.title
        }
        switch launch {
        case .generate(let request):
            return S.gameTitle(request)
        case .resume(let slot):
            if let request = app.knownRequest(slot: slot) {
                return S.gameTitle(request)
            }
            return ""
        case .fixture:
            return ""
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        guard let model = model else { return }
        if phase == ScenePhase.active {
            model.resume()
        } else {
            model.pause()
        }
    }

    private func startClockIfActive(_ game: GameModel) {
        if scenePhase == ScenePhase.active {
            game.resume()
        }
    }

    private func load() async {
        if let existing = model {
            // The screen appears again with its game loaded (e.g. back on the 游戏 tab after the 教学 quick action;
            // `onDisappear` paused it). Like `handleScenePhase`: the clock runs again only while the scene is
            // active, and `GameModel.resume` keeps it stopped for a finished game or an open lesson sheet.
            startClockIfActive(existing)
            return
        }
        switch launch {
        case .generate(let request):
            let ticket: GameLoadGate.Ticket = app.beginGameLoad()
            let generated: GeneratedPuzzle? = await GameLoader.generate(request)
            // Fix-review H1: right after the await (on the main actor, nothing runs in between) a load that was
            // cancelled, superseded by a newer launch, or whose game screen is no longer on top changes nothing: no
            // abandoned record, no save, no model.
            guard let result = generated, model == nil,
                  app.mayApplyGameLoad(ticket, launch: launch, isCancelled: Task.isCancelled) else { return }
            let game = GameModel.fromGenerated(result, app: app)
            model = game
            game.didStart()
            startClockIfActive(game)
        case .resume(let slot):
            guard let save = app.loadSave(slot) else {
                app.leaveGame()
                return
            }
            let game = GameModel.fromSave(save, app: app)
            model = game
            startClockIfActive(game)
        case .fixture(let name):
            let game = UITestFixtures.model(named: name, app: app) ?? UITestFixtures.classicProgress(app: app)
            model = game
            if app.config.explain != nil {
                // `-uitest-explain` (PLAN-teach §6.2): open explain mode as a tap on 提示 does.
                game.openExplain(focus: app.config.explainFocus)
            }
            // A no-op for frozen fixtures; with `-uitest-clock run` the fixture's clock runs (teach E4b).
            startClockIfActive(game)
        }
    }
}

/// Board, action bar and number pad laid out for the available size; toolbar timer + menu; the victory overlay
/// (APP-8) over everything once the game is completed.
struct GameContent: View {
    @Bindable var model: GameModel
    /// The launch of this game screen (its route's value): tells this game from another one on top of the stack
    /// (APP-18 re-review 2 B1).
    let launch: GameLaunch

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    /// Regular width (iPad): the confirmation dialogs are popovers, see `dialogCancelButton`.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// The "还有错误" notice is visible (driven by `model.noticeToken`).
    @State private var showsNotice: Bool = false
    /// The board's global frame, measured only for the UI-test victory probe (`VictoryHost.probe`); `.zero` otherwise.
    @State private var boardFrame: CGRect = CGRect.zero
    /// The confirmation dialogs of the ⋯ menu (APP-14, KT): 「重新开始」 and 「跳过」 ask every time.
    @State private var confirmsRestart: Bool = false
    @State private var confirmsSkip: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Height of the idle-hint capsule before the gap cap (APP-18, PLAN-idle-hint §4.2).
    @ScaledMetric(relativeTo: .subheadline) private var idleBannerBase: CGFloat = 32
    /// The idle hint's flash pulses (PLAN-idle-hint §5), kept here above the layout branches so a rotation never
    /// restarts them (APP-18 re-review 2 F1).
    @State private var flashSequence: HintFlashSequence = HintFlashSequence()

    var body: some View {
        GeometryReader { geo in
            let rails: CGFloat = model.isMinefield ? MineRailMetrics.thickness(for: geo.size) : 0
            let metrics = GameMetrics(size: geo.size, rails: rails)
            layout(metrics)
                .frame(width: geo.size.width, height: geo.size.height)
                .allowsHitTesting(!model.showsCompletion)
                .accessibilityHidden(model.showsCompletion)
        }
        .overlay {
            victoryOverlay
        }
        .background {
            hapticsProbe
            lessonSheetHost
            clockProbe
            idleHintHost
            gameModelProbe
            keyHost
        }
        .toolbar {
            // Removed while the victory overlay shows (PLAN-app8 D2); the bar keeps its height, so the board stays.
            if !model.showsCompletion {
                ToolbarItem(placement: .topBarTrailing) {
                    timerAndMenu
                }
            }
        }
        .navigationBarBackButtonHidden(model.showsCompletion)
        // The bar is empty during the victory overlay; keep it explicitly visible so its height (and with it
        // `GameMetrics` and the board's position) cannot change (APP-8 review fixes). Automatic otherwise, as before.
        .toolbarVisibility(model.showsCompletion ? Visibility.visible : Visibility.automatic, for: .navigationBar)
        .task(id: model.noticeToken) {
            await showNotice(token: model.noticeToken)
        }
        .task(id: flashSerial) { [serial = self.flashSerial] in
            // The flash pulses of the shown capsule (APP-18 re-review 2 F1): keyed by its serial only, here and not
            // in the board, so a rotation (the board rebuilt in another layout branch) does not restart them. The
            // serial is the one captured with this task's id, never the live one (APP-18 re-review 3 R4-2).
            await runFlash(serial: serial)
        }
        .task(id: model.unitSweeps.first) { [sweep = self.model.unitSweeps.first] in
            await endSweep(sweep)
        }
        .task(id: model.explain?.loadKey) {
            // Off-main explanation (PLAN-teach §3.6). Lives here, not in the panel, so a rotation that rebuilds the
            // panel does not restart it; closing explain mode or leaving the game cancels it.
            if let current = model.explain {
                await current.load()
            }
        }
        .task(id: model.mineExplain?.loadKey) {
            // The minefield explanation (M7d), under the same rule.
            if let mine = model.mineExplain {
                await mine.load()
            }
        }
        .onChange(of: app.quickActionToken) { _, _ in
            // A home-screen quick action (APP-14) closes this screen's presentations before it navigates.
            closePresentations()
        }
    }

    private func closePresentations() {
        confirmsRestart = false
        confirmsSkip = false
        closeLesson()
    }

    /// Closes the lesson sheet from this screen (its binding, its ✕, a quick action): the clock runs again only while
    /// this game is the active destination and the scene is active (APP-18 re-review 3 R4-1).
    private func closeLesson() {
        let destination: Bool = GameModel.isActiveDestination(tab: app.selectedTab, path: app.path, launch: launch)
        model.closeLessonSheet(isActiveDestination: destination, sceneActive: scenePhase == ScenePhase.active)
    }

    /// Shows the notice for 2.5 s per new token (token 0 = never). A newer token cancels this task; a cancelled
    /// task leaves the flag to its successor.
    private func showNotice(token: Int) async {
        guard token > 0 else { return }
        showsNotice = true
        try? await Task.sleep(for: .seconds(2.5))
        if Task.isCancelled { return }
        showsNotice = false
    }

    /// Invisible host of the lesson sheet opened from explain mode (teach E4b, PLAN-e4 §8.1): a `.large` sheet on
    /// `model.explainLesson`. Every dismissal (✕, swipe down, tap outside on iPad) goes through the binding's setter,
    /// i.e. `closeLesson()`, which resumes the clock only while this game is the active destination and the scene is
    /// active (APP-18 re-review 3 R4-1). In case presenting the
    /// sheet made the game screen's `onDisappear` mark the scene inactive (PLAN-e4 R9), `onDismiss` marks it active
    /// again, but only while the scene phase really is `.active` and this game is still the active destination
    /// (idempotent: the clock never restarts twice).
    private var lessonSheetHost: some View {
        Color.clear
            .sheet(item: lessonBinding, onDismiss: {
                lessonSheetDismissed()
            }, content: { (link: LessonLink) in
                lessonSheet(link)
            })
    }

    private var lessonBinding: Binding<LessonLink?> {
        return Binding<LessonLink?>(
            get: { model.explainLesson },
            set: { (value: LessonLink?) in
                if value == nil {
                    closeLesson()
                }
            }
        )
    }

    private func lessonSheetDismissed() {
        // APP-18 re-review B1: also marks the game screen visible again, and runs its clock again, but only while
        // this game (its own launch, not any game) is still the active destination (re-review 2 B1).
        let destination: Bool = GameModel.isActiveDestination(tab: app.selectedTab, path: app.path, launch: launch)
        model.lessonSheetDismissed(isActiveDestination: destination, sceneActive: scenePhase == ScenePhase.active)
    }

    private func lessonSheet(_ link: LessonLink) -> some View {
        NavigationStack {
            LessonView(link: link, close: { closeLesson() })
        }
        .overlay(alignment: .topLeading) {
            sheetClockProbe
        }
        .environment(app)
        .presentationDetents([.large])
    }

    /// UI-test-only clock probe on the game screen (`-uitest-clock run`, PLAN-e4b-fix §2.3); never built otherwise.
    @ViewBuilder
    private var clockProbe: some View {
        if app.config.runClock {
            ClockProbe(model: model, identifier: "uitest_clock_probe")
        }
    }

    /// UI-test-only identity of this screen's game model (`GameModel.testInstanceID`), built only with
    /// `-uitest-idle-hint`: `test23` checks it next to the capsule's serial across rotations (APP-18 re-review 2 N3).
    @ViewBuilder
    private var gameModelProbe: some View {
        if app.config.isUITest && app.config.idleHintSeconds != nil {
            Text(verbatim: model.testInstanceID)
                .font(.system(size: 1))
                .foregroundStyle(Color.clear)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityLabel(Text(verbatim: model.testInstanceID))
                .accessibilityIdentifier("uitest_game_model")
        }
    }

    /// The same probe inside the lesson sheet (elements behind a `.large` sheet may be hidden from UI tests).
    @ViewBuilder
    private var sheetClockProbe: some View {
        if app.config.runClock {
            ClockProbe(model: model, identifier: "uitest_clock_probe_sheet")
        }
    }

    /// Haptics live on an invisible background view that exists only while the setting is on, so turning the
    /// setting off removes them without changing the identity of the game content.
    @ViewBuilder
    private var hapticsProbe: some View {
        if app.settings.haptics {
            GameHaptics(inputTick: model.inputTick, noticeToken: model.noticeToken,
                        sweepSerial: model.unitSweepSerial)
        }
    }

    /// Board (with a soft shadow) and the transient notice (drawn above the controls; never intercepts taps).
    /// iPhone (top-aligned): centred in the board → action row gap. iPad layouts, whose controls sit close
    /// under (or beside) the board: inset inside the board's bottom edge. APP-18: the idle hint's flashing cells
    /// inside the board, and its capsule inside the board (`IdleHintPlacement.insideBoard`; the iPhone gap capsule is an
    /// overlay of the action row, `idleGapOverlay`).
    private func board(_ metrics: GameMetrics, highlight: Bool) -> some View {
        let inside: Bool = !metrics.topAligned || metrics.isWide
        let gap: CGFloat = metrics.boardToActions
        let shown: IdleHintState? = model.idleHint
        let level: Double = flashSequence.level(serial: shown?.serial ?? 0, still: flashStill)
        return boardView(metrics, highlight: highlight, flash: shown?.flash ?? [], level: level)
            .victoryBoardSensor(enabled: VictoryHost.probe(app.config), frame: $boardFrame)
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.10), radius: 16, x: 0, y: 6)
            .overlay(alignment: .bottom) {
                noticeOverlay(inside: inside, gap: gap)
            }
            .overlay(alignment: .bottom) {
                idleBottomOverlay(metrics)
            }
            .overlay(alignment: .top) {
                idleTopOverlay(metrics)
            }
            .zIndex(1)
    }

    /// The sudoku `BoardView`, or in the minefield mode the board block with its bead rails (`MineBoardBlock`),
    /// both with the idle hint's flash.
    @ViewBuilder
    private func boardView(_ metrics: GameMetrics, highlight: Bool, flash: [Int], level: Double) -> some View {
        if model.isMinefield {
            MineBoardBlock(model: model, boardSide: metrics.boardSide, rails: metrics.rails,
                           highlightErrors: highlight, flash: flash, flashLevel: level, sweeps: shownSweeps,
                           sweepUniform: sweepMode == UnitSweepMode.fade, motion: boardMotion)
        } else {
            BoardView(model: model, boardSide: metrics.boardSide, highlightErrors: highlight,
                      flash: flash, flashLevel: level, sweeps: shownSweeps,
                      sweepUniform: sweepMode == UnitSweepMode.fade, motion: boardMotion)
        }
    }

    /// The action row: `ActionBar`, or `MineActionBar` (撤销 / 擦除 / 连点 / 提示) in the minefield mode.
    @ViewBuilder
    private func actionBar(_ metrics: GameMetrics, columns: Int) -> some View {
        if model.isMinefield {
            MineActionBar(model: model, columns: columns, height: metrics.actionHeight,
                          spacing: metrics.actionSpacing, cornerRadius: metrics.actionCornerRadius)
        } else {
            ActionBar(model: model, columns: columns, height: metrics.actionHeight, spacing: metrics.actionSpacing,
                      cornerRadius: metrics.actionCornerRadius)
        }
    }

    /// The key block under the action row: `NumberPad`, or in the minefield mode `MineToolPad` (box count dial,
    /// 「雷」, 「安全」) in the number pad's frame.
    @ViewBuilder
    private func keyPad(_ metrics: GameMetrics) -> some View {
        if model.isMinefield {
            MineToolPad(model: model, arrangement: MineToolArrangement.make(metrics), width: metrics.controlsWidth,
                        height: MineToolArrangement.height(metrics), keyHeight: metrics.padButtonHeight,
                        spacing: metrics.padSpacing, cornerRadius: metrics.keyCornerRadius,
                        highlightErrors: app.settings.highlightErrors)
        } else {
            NumberPad(model: model, columns: metrics.padColumns, buttonWidth: metrics.padButtonWidth,
                      buttonHeight: metrics.padButtonHeight, spacing: metrics.padSpacing,
                      cornerRadius: metrics.keyCornerRadius, motion: boardMotion)
        }
    }

    // MARK: - Hardware keyboard (improvement plan A2-2)

    /// Invisible host of the hardware-keyboard input; see `GameKeyHost`.
    private var keyHost: some View {
        GameKeyHost(model: model, open: keysOpen)
    }

    /// Keys reach the game only on the plain board of the game on screen: not while this game is not the active
    /// destination (its view can stay alive in a hidden tab or under another game), in explain mode, under the
    /// lesson sheet, with a 重新开始 / 跳过 dialog open, or once the game is completed (the victory screen and its
    /// share page).
    private var keysOpen: Bool {
        let onScreen: Bool = GameModel.isActiveDestination(tab: app.selectedTab, path: app.path, launch: launch)
        return GameKeys.isOpen(onScreen: onScreen, explainOpen: model.explainOpen,
                               lessonOpen: model.explainLesson != nil, dialogOpen: confirmsRestart || confirmsSkip,
                               completed: model.isCompleted || model.showsCompletion)
    }

    // MARK: - Idle hint (APP-18, PLAN-idle-hint)

    /// The countdown, the 错误提示 toggle as activity, the announcement and the visibility flag.
    private var idleHintHost: some View {
        IdleHintHost(model: model, key: idleTaskKey, highlightErrors: app.settings.highlightErrors)
    }

    private var idleTaskKey: IdleTaskKey {
        let eligible: Bool = IdleHintGate.isEligible(
            setting: app.settings.idleHint, isUITest: app.config.isUITest, uiTestSeconds: app.config.idleHintSeconds,
            sceneActive: scenePhase == ScenePhase.active, visible: model.idleScreenVisible,
            explainOpen: model.explainOpen, lessonOpen: model.explainLesson != nil,
            dialogOpen: confirmsRestart || confirmsSkip,
            completed: model.isCompleted || model.showsCompletion)
        return IdleTaskKey(serial: model.idleSerial, eligible: eligible)
    }

    /// Board micro-motion (A1-1, A1-3, A1-5): digits land, fills glide, the pad's counts roll.
    private var boardMotion: Bool {
        return BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config)
    }

    /// How a unit sweep is shown (A1-2): not at all in UI tests without `-uitest-motion 1`, one uniform fade with
    /// Reduce Motion, else the travelling wave.
    private var sweepMode: UnitSweepMode {
        return UnitSweepMode.make(reduceMotion: reduceMotion, config: app.config)
    }

    private var shownSweeps: [UnitSweep] {
        return sweepMode == UnitSweepMode.off ? [] : model.unitSweeps
    }

    /// Each expiry removes the oldest sweep and gives the task the next deadline. The task lives above both boards.
    private func endSweep(_ sweep: UnitSweep?) async {
        guard let sweep = sweep else { return }
        let wait: Double = UnitSweepMotion.remaining(start: sweep.start, now: Date())
        if wait > 0 {
            try? await Task.sleep(for: .seconds(wait))
        }
        guard !Task.isCancelled else { return }
        model.endUnitSweep(sweep)
    }

    /// Static flash (no pulses): Reduce Motion, or UI tests without `-uitest-motion 1` (the `LessonView` rule).
    private var flashStill: Bool {
        return reduceMotion || (app.config.isUITest && !app.config.motion)
    }

    /// The shown capsule's serial; 0 = none.
    private var flashSerial: Int {
        return model.idleHint?.serial ?? 0
    }

    /// Plays the pulses of the capsule `serial` once (`HintFlashSequence`): each half pulse animated, then the rest
    /// fill. A newer serial or the screen's disappearance cancels the task; the same serial never starts them again.
    private func runFlash(serial: Int) async {
        // A task cancelled before it ran (a newer serial took over) must not claim the sequence (re-review 3 R4-2).
        if Task.isCancelled { return }
        guard flashSequence.begin(serial: serial, still: flashStill) else { return }
        let half: Animation = Animation.easeInOut(duration: HintFlashSequence.halfPulse)
        while true {
            let more: Bool = withAnimation(half) { () -> Bool in
                return flashSequence.advance(serial: serial)
            }
            if !more { return }
            try? await Task.sleep(for: .seconds(HintFlashSequence.halfPulse))
            if Task.isCancelled { return }
        }
    }

    /// Capsule height: the scaled 32 pt, at most 4 pt less than the iPhone gap (`IdleHintPlacement.bannerHeight`).
    private func idleBannerHeight(_ metrics: GameMetrics) -> CGFloat {
        return IdleHintPlacement.bannerHeight(metrics: metrics, base: idleBannerBase)
    }

    /// Where the capsule goes now; nil = no capsule (none shown, or the 「还有错误」 toast wins, PLAN-idle-hint §4.4).
    private func idlePlacement(_ metrics: GameMetrics) -> IdleHintPlacement? {
        guard let shown = model.idleHint, !showsNotice, !model.explainOpen else { return nil }
        return IdleHintPlacement.choose(metrics: metrics, height: idleBannerHeight(metrics), flashed: shown.flash)
    }

    /// The capsule; `slot` is its tappable height.
    private func idleBanner(_ shown: IdleHintState, height: CGFloat, slot: CGFloat) -> some View {
        IdleHintBanner(text: IdleHintCopy.text(shown.hint, voice: S.ExplainVoice.visible),
                       spoken: IdleHintCopy.text(shown.hint, voice: S.ExplainVoice.spoken),
                       height: height, slot: slot,
                       testValue: app.config.isUITest ? String(shown.serial) : "",
                       onOpen: { model.openIdleHint() },
                       onDismiss: { model.dismissIdleHint() })
            .padding(.horizontal, 8)
    }

    /// The capsule in `placement`'s slot (`IdleHintPlacement.slot`), placed only with edge padding inside an overlay
    /// aligned to the same edge of its host, so the button stays within the host's layout bounds; no `.offset`
    /// (APP-18 re-review 4 R5-1).
    private func idleSlotBanner(_ shown: IdleHintState, placement: IdleHintPlacement,
                                metrics: GameMetrics) -> some View {
        let height: CGFloat = idleBannerHeight(metrics)
        let slot: IdleHintSlot = placement.slot(metrics: metrics, height: height)
        return idleBanner(shown, height: height, slot: slot.height)
            .padding(slot.paddedEdge, slot.inset)
    }

    /// iPhone: the whole board → action row gap, the capsule centred in it. An overlay of the action row whose top
    /// padding (`boardToActions`) is that gap: the slot fills the padding, flush with the host's top edge.
    @ViewBuilder
    private func idleGapOverlay(_ metrics: GameMetrics) -> some View {
        if let shown = model.idleHint, idlePlacement(metrics) == IdleHintPlacement.gap {
            idleSlotBanner(shown, placement: IdleHintPlacement.gap, metrics: metrics)
        }
    }

    /// Inside the board 16 pt above its bottom edge.
    @ViewBuilder
    private func idleBottomOverlay(_ metrics: GameMetrics) -> some View {
        if let shown = model.idleHint, idlePlacement(metrics) == IdleHintPlacement.insideBoard(top: false) {
            idleSlotBanner(shown, placement: IdleHintPlacement.insideBoard(top: false), metrics: metrics)
        }
    }

    /// Inside the board 16 pt below its top edge (a flashed cell sits under the bottom spot).
    @ViewBuilder
    private func idleTopOverlay(_ metrics: GameMetrics) -> some View {
        if let shown = model.idleHint, idlePlacement(metrics) == IdleHintPlacement.insideBoard(top: true) {
            idleSlotBanner(shown, placement: IdleHintPlacement.insideBoard(top: true), metrics: metrics)
        }
    }

    /// Wide layout: in the board-high container of the controls column, its bottom `controlsGap` above the action
    /// keys (the container's clearance above the centred column).
    @ViewBuilder
    private func idleControlsOverlay(_ metrics: GameMetrics) -> some View {
        if let shown = model.idleHint, idlePlacement(metrics) == IdleHintPlacement.aboveControls {
            idleSlotBanner(shown, placement: IdleHintPlacement.aboveControls, metrics: metrics)
        }
    }

    /// The action row draws above the board (and its shadow) only while the gap capsule shows; otherwise 0, the
    /// default, so every other frame is drawn as before.
    private func actionRowLayer(_ metrics: GameMetrics) -> Double {
        if model.idleHint != nil && idlePlacement(metrics) == IdleHintPlacement.gap {
            return 2
        }
        return 0
    }

    /// The board slot: `BoardView`, or in explain mode the read-only `ExplainBoardView` (minefield:
    /// `MineExplainBoardBlock`) with the same frame and shadow.
    @ViewBuilder
    private func boardSlot(_ metrics: GameMetrics, highlight: Bool) -> some View {
        if let current = model.explain {
            ExplainBoardView(scene: current.scene(cages: model.state.puzzle.cages), cages: model.state.puzzle.cages,
                             cageOf: model.cageOf, isKiller: model.isKiller, boardSide: metrics.boardSide,
                             sweeps: shownSweeps, sweepUniform: sweepMode == UnitSweepMode.fade)
                .compositingGroup()
                .shadow(color: Color.black.opacity(0.10), radius: 16, x: 0, y: 6)
                .zIndex(1)
        } else if let mine = model.mineExplain {
            // Minefield (M7d): the read-only explain board with its rails, in `MineBoardBlock`'s frame.
            MineExplainBoardBlock(scene: mine.scene, n: mine.board.n,
                                  hinted: model.state.cells.map { (cell: CellState) -> Bool in cell.isHinted },
                                  boardSide: metrics.boardSide, rails: metrics.rails, sweeps: shownSweeps,
                                  sweepUniform: sweepMode == UnitSweepMode.fade)
                .compositingGroup()
                .shadow(color: Color.black.opacity(0.10), radius: 16, x: 0, y: 6)
                .zIndex(1)
        } else {
            board(metrics, highlight: highlight)
        }
    }

    /// The explain panel in the frame of the action bar + number pad.
    private func explainPanel(_ current: ExplainModel, metrics: GameMetrics) -> some View {
        return ExplainPanel(model: model, explain: current, width: metrics.controlsWidth,
                            height: metrics.controlsHeight, keyHeight: min(metrics.actionHeight, 60),
                            keyCornerRadius: metrics.actionCornerRadius)
    }

    /// The minefield explain panel (M7d) in the same frame.
    private func mineExplainPanel(_ current: MineExplainModel, metrics: GameMetrics) -> some View {
        return MineExplainPanel(model: model, explain: current, width: metrics.controlsWidth,
                                height: metrics.controlsHeight, keyHeight: min(metrics.actionHeight, 60),
                                keyCornerRadius: metrics.actionCornerRadius)
    }

    @ViewBuilder
    private func noticeOverlay(inside: Bool, gap: CGFloat) -> some View {
        if showsNotice {
            NoticeToast(text: S.stillWrong)
                .alignmentGuide(VerticalAlignment.bottom) { (d: ViewDimensions) -> CGFloat in
                    // Below: the toast is centred in the `gap` between board and action row. Inside: its bottom
                    // sits 16 pt above the board's bottom edge.
                    let below: CGFloat = (gap - d.height) / 2
                    return inside ? d[VerticalAlignment.bottom] + 16 : d[VerticalAlignment.top] - below
                }
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func layout(_ metrics: GameMetrics) -> some View {
        let highlight: Bool = app.settings.highlightErrors
        if metrics.isWide {
            HStack(spacing: metrics.columnGap) {
                boardSlot(metrics, highlight: highlight)
                if let current = model.explain {
                    explainPanel(current, metrics: metrics)
                } else if let mine = model.mineExplain {
                    mineExplainPanel(mine, metrics: metrics)
                } else {
                    VStack(spacing: metrics.stackSpacing) {
                        actionBar(metrics, columns: 2)
                        keyPad(metrics)
                    }
                    .frame(width: metrics.controlsWidth)
                    // Board-high and centred, as the row centres the column beside the board: the same position,
                    // and the clearance above the column is inside this container (APP-18 re-review 4 R5-1). In a
                    // compact wide window the controls are taller than the board: the host takes their height
                    // (`controlsHostHeight`), so its bounds contain every key.
                    .frame(height: metrics.controlsHostHeight, alignment: .center)
                    .overlay(alignment: .top) {
                        idleControlsOverlay(metrics)
                    }
                }
            }
        } else if metrics.topAligned {
            // iPhone: board just below the navigation bar, then the action row and the number pad
            // (3×3 grid or one row, `GameMetrics.phonePad`); the rest of the height stays below the pad.
            // Explain mode: the panel takes the frame of action row + pad (`controlsHeight`).
            VStack(spacing: 0) {
                boardSlot(metrics, highlight: highlight)
                if let current = model.explain {
                    explainPanel(current, metrics: metrics)
                        .padding(.top, metrics.boardToActions)
                } else if let mine = model.mineExplain {
                    mineExplainPanel(mine, metrics: metrics)
                        .padding(.top, metrics.boardToActions)
                } else {
                    actionBar(metrics, columns: 4)
                        .frame(width: metrics.controlsWidth)
                        .padding(.top, metrics.boardToActions)
                        .overlay(alignment: .top) {
                            idleGapOverlay(metrics)
                        }
                        .zIndex(actionRowLayer(metrics))
                    keyPad(metrics)
                        .padding(.top, metrics.groupGap)
                }
            }
            .padding(.top, metrics.topInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            VStack(spacing: metrics.stackSpacing) {
                boardSlot(metrics, highlight: highlight)
                if let current = model.explain {
                    explainPanel(current, metrics: metrics)
                } else if let mine = model.mineExplain {
                    mineExplainPanel(mine, metrics: metrics)
                } else {
                    actionBar(metrics, columns: 4)
                        .frame(width: metrics.controlsWidth)
                    keyPad(metrics)
                }
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { app.settings.highlightErrors },
            set: { value in app.settings.setHighlightErrors(value) }
        )
    }

    /// Timer and ⋯ menu share one toolbar item, so one system glass capsule holds both and the spacing is ours:
    /// the same padding before the timer and after the dots (equal by construction), and a gap between them that
    /// adds the platter's own inset so it reads the same. Height stays the system's (matches the back button).
    /// With 计时 off only the clock text goes; the capsule keeps the menu (time is still measured).
    private var timerAndMenu: some View {
        HStack(alignment: .center, spacing: 0) {
            if app.settings.showTimer {
                TimerLabel(model: model)
                    .padding(.leading, TimerPillMetrics.side)
                    .padding(.trailing, TimerPillMetrics.gap - TimerPillMetrics.menuLead)
            }
            menu
        }
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .confirmationDialog(S.restartConfirmTitle, isPresented: $confirmsRestart,
                            titleVisibility: Visibility.visible) {
            restartDialogButtons
        } message: {
            Text(model.isMinefield ? S.mineRestartConfirmMessage : S.restartConfirmMessage)
        }
        .confirmationDialog(S.skipConfirmTitle, isPresented: $confirmsSkip, titleVisibility: Visibility.visible) {
            skipDialogButtons
        } message: {
            Text(S.skipConfirmMessage)
        }
    }

    /// 「重新开始这一局？」: 重新开始 (destructive) clears entries, notes, time, mistakes and hints; 取消 keeps the game.
    @ViewBuilder
    private var restartDialogButtons: some View {
        Button(S.restart, role: ButtonRole.destructive) {
            model.restart()
        }
        .accessibilityIdentifier("game_restart_confirm")
        dialogCancelButton(identifier: "game_restart_cancel")
    }

    /// 「跳过这一题？」 (infinite games): 跳过 ends the streak and records the puzzle as skipped; 取消 keeps playing.
    @ViewBuilder
    private var skipDialogButtons: some View {
        Button(S.skip, role: ButtonRole.destructive) {
            // Activity before the guard, like every input (APP-18 D1, re-review R3).
            model.noteActivity()
            if model.isInfinite && !model.isCompleted {
                skip()
            }
        }
        .accessibilityIdentifier("game_skip_confirm")
        dialogCancelButton(identifier: "game_skip_cancel")
    }

    /// 「取消」 of both dialogs: it only dismisses (every dialog button does), so the game is unchanged. Compact width
    /// (iPhone, iPad Slide Over): the cancel-role button, as before. Regular width (iPad): the dialog is a popover at
    /// ⋯, which hides cancel-role buttons, so 「取消」 is a plain button there and stays visible (review fixes, KT).
    /// Exactly one 「取消」 either way: the popover hides the system's default dismiss action too.
    private func dialogCancelButton(identifier: String) -> some View {
        let role: ButtonRole? = horizontalSizeClass == UserInterfaceSizeClass.regular ? nil : ButtonRole.cancel
        return Button(S.cancel, role: role) {
        }
        .accessibilityIdentifier(identifier)
    }

    private var menu: some View {
        Menu {
            Toggle(isOn: errorBinding) {
                Label(S.errorHighlight, systemImage: "exclamationmark.triangle")
            }
            if model.isMinefield {
                // 自动标安全 (K-M5): the cells the marks already prove safe, once per tap, one undo entry; not help.
                Button {
                    model.autoMarkSafe()
                } label: {
                    Label(S.mineAutoSafe, systemImage: "circle")
                }
                .disabled(!model.canAutoSafe)
                .accessibilityIdentifier("game_auto_safe")
            } else {
                // 自动笔记 (improvement plan A4-1): candidates of every empty cell, one undo entry; not help (K12).
                Button {
                    model.autoNotes()
                } label: {
                    Label(S.autoNotes, systemImage: "square.grid.3x3")
                }
                .disabled(!model.canAutoNote)
                .accessibilityIdentifier("game_auto_notes")
            }
            Button(role: .destructive) {
                confirmsRestart = true
            } label: {
                Label(S.restart, systemImage: "arrow.counterclockwise")
            }
            .accessibilityIdentifier("game_restart")
            if model.isInfinite && !model.isCompleted {
                Button(role: .destructive) {
                    confirmsSkip = true
                } label: {
                    Label(S.skip, systemImage: "forward.end")
                }
                .accessibilityIdentifier("game_skip")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.leading, TimerPillMetrics.menuLead)
                .padding(.trailing, TimerPillMetrics.side)
                .frame(minHeight: TimerPillMetrics.menuMinHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.more)
        .accessibilityIdentifier("game_menu")
    }

    /// 跳过: close first (a closed game never writes itself back into the slot), then record + replace.
    /// The snapshot is taken after `close()`, so its play time is final.
    private func skip() {
        let request: GenerationRequest = model.request
        let record: Bool = model.persists
        model.close()
        let snapshot: SaveGame = model.snapshot()
        app.skipInfinite(request, record: record, snapshot: snapshot)
    }

    @ViewBuilder
    private var victoryOverlay: some View {
        if model.showsCompletion {
            VictoryHost(model: model, boardFrame: boardFrame)
        }
    }
}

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

/// Invisible host of the hardware-keyboard input (improvement plan A2-2), a background of `GameContent`. A clear view
/// holds the keyboard focus and hears the plain keys (`onKeyPress`); a hidden 撤销 button carries ⌘Z. Nothing is
/// drawn (no focus ring), nothing reacts to touches, nothing is exposed to accessibility. `open` is `GameKeys.isOpen`.
struct GameKeyHost: View {
    let model: GameModel
    let open: Bool

    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focused: Bool

    /// Key down, and the repeats of a held key (`GameKeys.command` lets only the arrows repeat).
    private static let phases: KeyPress.Phases = [KeyPress.Phases.down, KeyPress.Phases.repeat]

    var body: some View {
        Color.clear
            // Always focusable (toggling it would drop the focus); the gate is checked per key press.
            .focusable(true, interactions: FocusInteractions.edit)
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(phases: GameKeyHost.phases) { (press: KeyPress) -> KeyPress.Result in
                return handle(press)
            }
            .background {
                undoShortcut
            }
            .accessibilityHidden(true)
            .onAppear {
                focused = true
            }
            // The focus can go to a sheet, a dialog or a menu and not come back by itself: take it again when the
            // gate reopens, when the scene is active again, and on any input (`idleSerial`, e.g. the next tap).
            .onChange(of: open) { _, _ in
                refocus()
            }
            .onChange(of: scenePhase) { _, _ in
                refocus()
            }
            .onChange(of: model.idleSerial) { _, _ in
                refocus()
            }
    }

    /// ⌘Z = the 撤销 key, enabled as that key is (`canUndo`) and only while the gate is open.
    private var undoShortcut: some View {
        Button(S.undo) {
            _ = GameKeys.apply(GameKeyCommand.undo, open: open, to: model)
        }
        .keyboardShortcut(KeyEquivalent("z"), modifiers: EventModifiers.command)
        .disabled(!open || !model.canUndo)
        .opacity(0)
    }

    private func refocus() {
        if open && scenePhase == ScenePhase.active && !focused {
            focused = true
        }
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        let command: GameKeyCommand? = GameKeys.command(
            key: press.key.character, characters: press.characters, modifiers: press.modifiers,
            repeating: press.phase == KeyPress.Phases.repeat, minefield: model.isMinefield)
        return GameKeys.apply(command, open: open, to: model) ? KeyPress.Result.handled : KeyPress.Result.ignored
    }
}

/// Transient glass capsule below the board ("还有错误"); names no cell.
struct NoticeToast: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassSurface()
            .accessibilityIdentifier("game_notice")
    }
}

/// Counters for the game's selection, unit completion and warning haptics.
struct GameHapticKey: Equatable {
    let inputTick: Int
    let sweepSerial: Int
    let noticeToken: Int
}

/// The haptic of one change of `GameHapticKey` (improvement plan A1-2, A2-5).
enum GameHapticKind: Equatable {
    /// A number-pad entry or erase.
    case selection
    /// The entry finished a row, column or box.
    case unitComplete
    /// The entry filled the board with errors in paper mode.
    case warning

    static func make(old: GameHapticKey, new: GameHapticKey) -> GameHapticKind? {
        if new.noticeToken != old.noticeToken {
            return GameHapticKind.warning
        }
        if new.sweepSerial != old.sweepSerial {
            return GameHapticKind.unitComplete
        }
        if new.inputTick != old.inputTick {
            return GameHapticKind.selection
        }
        return nil
    }

    var feedback: SensoryFeedback {
        switch self {
        case .selection:
            return SensoryFeedback.selection
        case .unitComplete:
            return SensoryFeedback.impact(flexibility: SensoryFeedback.Flexibility.soft, intensity: 0.7)
        case .warning:
            return SensoryFeedback.warning
        }
    }
}

/// Picks one game haptic per change while 触感反馈 is on. The "还有错误" warning takes priority, followed by the
/// unit completion impact and the selection tick. Victory success feedback belongs to `VictoryHaptics`.
struct GameHaptics: View {
    let inputTick: Int
    let noticeToken: Int
    var sweepSerial: Int = 0

    var body: some View {
        Color.clear
            .sensoryFeedback(trigger: GameHapticKey(inputTick: inputTick, sweepSerial: sweepSerial,
                                                   noticeToken: noticeToken)) {
                (old: GameHapticKey, new: GameHapticKey) -> SensoryFeedback? in
                return GameHapticKind.make(old: old, new: new)?.feedback
            }
            .accessibilityHidden(true)
    }
}

/// Horizontal spacing inside the toolbar's timer + menu capsule (points).
enum TimerPillMetrics {
    /// Padding before the timer text and after the ⋯ icon (the system platter adds its own inset on both sides).
    static let side: CGFloat = 10
    /// Space between timer text and ⋯ icon: `side` plus the platter's measured inset (about 5 pt), so the gap
    /// looks like the two outer margins. Tune this one value if the CI screenshots show otherwise.
    static let gap: CGFloat = 15
    /// Part of `gap` that belongs to the menu's tappable area.
    static let menuLead: CGFloat = 12
    /// Minimum tappable height of the ⋯ label; stays below the 44-pt capsule so the platter keeps its height.
    static let menuMinHeight: CGFloat = 30
}

/// mm:ss clock in the toolbar, refreshed once per second.
struct TimerLabel: View {
    let model: GameModel
    /// Fixed tick phase, so re-evaluating `body` (taps, digit entry) does not restart the schedule.
    @State private var anchor: Date = Date()

    var body: some View {
        TimelineView(.periodic(from: anchor, by: 1.0)) { context in
            Text(verbatim: TimeFormat.clock(model.elapsed(at: context.date)))
                .font(.body.monospacedDigit())
                .lineLimit(1)
        }
        .accessibilityIdentifier("game_timer")
    }
}

/// Empty board + glass "生成中" capsule while the puzzle is generated. The empty board stands where the game board
/// will (follow-up F1): the three arrangements of `GameContent.layout`, with empty space of the controls' size
/// beside (wide) or below (tall iPad) the board, so the two grids coincide during the A1-4 cross-fade.
struct GeneratingPlaceholder: View {
    /// Minefield (M6, plan §5.3): the rails' space is reserved too (`GameMetrics.rails`), so the empty board stands
    /// exactly where the minefield board will.
    var minefield: Bool = false

    var body: some View {
        GeometryReader { geo in
            let rails: CGFloat = minefield ? MineRailMetrics.thickness(for: geo.size) : 0
            let metrics = GameMetrics(size: geo.size, rails: rails)
            arranged(metrics)
                .frame(width: geo.size.width, height: geo.size.height,
                       alignment: metrics.topAligned ? Alignment.top : Alignment.center)
        }
    }

    @ViewBuilder
    private func arranged(_ metrics: GameMetrics) -> some View {
        let controls: CGSize = metrics.placeholderControls
        if metrics.isWide {
            HStack(spacing: metrics.columnGap) {
                board(metrics)
                Color.clear.frame(width: controls.width, height: controls.height)
            }
        } else if metrics.topAligned {
            board(metrics)
                .padding(.top, metrics.topInset)
        } else {
            VStack(spacing: metrics.stackSpacing) {
                board(metrics)
                Color.clear.frame(width: controls.width, height: controls.height)
            }
        }
    }

    private func board(_ metrics: GameMetrics) -> some View {
        ZStack {
            BoardPlaceholder(boardSide: metrics.boardSide)
            GeneratingOverlay()
        }
        .padding(.leading, metrics.rails)
        .padding(.top, metrics.rails)
    }
}

/// Size-driven layout numbers (PLAN 3.3, v0.2 §5.2): tall = board above controls, wide = board left, controls right.
/// Small tall sizes (iPhone) put the board at the top under the navigation bar, then a 4-key action row and a
/// 3×3 grid of wide digit keys (`phonePad == .grid`; `.row` = the round-3 single row); large sizes (iPad) scale
/// board and controls together and stay centred.
/// Minefield (M6, plan §5.3): `rails` is the thickness of the bead rails (a column rail above the board, a row rail on
/// its left). The board block (board + rails) takes the place the board has in the sudoku modes, and the controls are
/// as wide as that block where they are as wide as the board. `rails == 0` (classic, killer) gives exactly the old
/// numbers (`MineLayoutMetricsTests`).
struct GameMetrics: Equatable {
    /// Arrangement of the iPhone (width < 700) number pad.
    enum PhonePad {
        /// Board · action row · 3×3 grid of wide keys (v0.2).
        case grid
        /// Round-3 layout: board · action row · one row of 9 keys.
        case row
    }

    /// One-constant switch between the two iPhone arrangements.
    static let phonePad: PhonePad = PhonePad.grid

    let isWide: Bool
    /// Side of the 9×9 board alone (without the minefield rails).
    let boardSide: CGFloat
    /// Thickness of the minefield bead rails; 0 in the sudoku modes.
    let rails: CGFloat
    let controlsWidth: CGFloat
    let padButtonWidth: CGFloat
    let padButtonHeight: CGFloat
    let padSpacing: CGFloat
    let actionHeight: CGFloat
    let actionSpacing: CGFloat
    let stackSpacing: CGFloat
    let columnGap: CGFloat
    /// Tall iPhone layout: board at the top (below `topInset`), `boardToActions` above the action bar,
    /// the rest of the spare height below the number pad. Other layouts are centred (both values 0).
    let topAligned: Bool
    let topInset: CGFloat
    /// Phone grid: the whole board → action row distance. Other layouts: extra space added to `stackSpacing`.
    let controlsGap: CGFloat
    /// Columns of the number pad: 3 (phone grid, wide) or 9 (phone row, tall iPad).
    let padColumns: Int
    /// Action row → number pad distance (12 in the phone grid; `stackSpacing` elsewhere).
    let groupGap: CGFloat
    /// Corner radius of the digit keys (and of the action keys in the phone grid).
    let keyCornerRadius: CGFloat
    /// Corner radius of the action keys (14 everywhere except the phone grid, which uses `keyCornerRadius`).
    let actionCornerRadius: CGFloat

    /// Height of the action bar + number pad block (the explain panel's frame, teach E3): action rows (2 in the wide
    /// layout, else 1), the action → pad gap (`groupGap`, which equals `stackSpacing` in the iPad layouts) and the pad
    /// rows (1 when `padColumns` is 9, else 3).
    var controlsHeight: CGFloat {
        let actionRows: CGFloat = isWide ? 2 : 1
        let padRows: CGFloat = padColumns >= 9 ? 1 : 3
        return actionRows * actionHeight + (actionRows - 1) * actionSpacing + groupGap
            + padRows * padButtonHeight + (padRows - 1) * padSpacing
    }

    /// Height of the wide layout's controls host: board-high (the column centred beside the board, where the
    /// above-controls capsule finds its clearance), or the controls' own height when that is greater (compact
    /// windows, e.g. 500 × 320: 284 > 270), so the host's bounds contain every key.
    var controlsHostHeight: CGFloat {
        return max(boardBlock, controlsHeight)
    }

    /// Side of the board block: the board plus the minefield rails (`boardSide` in the sudoku modes).
    var boardBlock: CGFloat {
        return boardSide + rails
    }

    /// The space the controls take beside the board (wide: the controls host, `controlsHostHeight`) or below it (tall
    /// iPad: action row + pad), which `GeneratingPlaceholder` leaves empty so its board stands where the game board
    /// will. Not used in the top-aligned (iPhone) layout, whose board is pinned to the top.
    var placeholderControls: CGSize {
        if isWide {
            return CGSize(width: controlsWidth, height: controlsHostHeight)
        }
        return CGSize(width: controlsWidth, height: controlsHeight)
    }

    /// Board → action row distance in the top-aligned (iPhone) layout.
    var boardToActions: CGFloat {
        switch GameMetrics.phonePad {
        case .grid:
            return controlsGap
        case .row:
            return stackSpacing + controlsGap
        }
    }

    init(size: CGSize, rails railWidth: CGFloat = 0) {
        let width: CGFloat = max(size.width, 1)
        let height: CGFloat = max(size.height, 1)
        let wide: Bool = width > height * 1.1
        let gap: CGFloat = 32
        // Subtracting 0 and adding 0 are exact, so `rails == 0` reproduces every number of the sudoku layout.
        let rails: CGFloat = max(0, railWidth)
        isWide = wide
        columnGap = gap
        self.rails = rails
        if wide {
            let pad: CGFloat = 24
            let spacing: CGFloat = 12
            let stack: CGFloat = 20
            let rawSide: CGFloat = min(height - 2 * pad - rails, width * 0.64 - rails, 1000)
            let side: CGFloat = GameMetrics.snap(max(rawSide, 120))
            let column: CGFloat = max(150, min(width - side - rails - gap - 2 * pad, 440))
            var button: CGFloat = min((column - 2 * spacing) / 3, 128)
            let firstAction: CGFloat = GameMetrics.wideActionHeight(button)
            // Two action rows + three pad rows must fit in the height as well.
            let maxButton: CGFloat = (height - 2 * pad - 2 * firstAction - 3 * spacing - stack) / 3
            button = max(44, min(button, maxButton))
            boardSide = side
            controlsWidth = 3 * button + 2 * spacing
            padSpacing = spacing
            padButtonWidth = button
            padButtonHeight = button
            actionHeight = GameMetrics.wideActionHeight(button)
            actionSpacing = spacing
            stackSpacing = stack
            topAligned = false
            topInset = 0
            controlsGap = 0
            padColumns = 3
            groupGap = stack
            keyCornerRadius = min(14, button * 0.3)
            actionCornerRadius = 14
        } else if width < 700 {
            switch GameMetrics.phonePad {
            case .grid:
                // v0.2 §5.2 (scratch/plan-v2/layout_v2.py, `v2`): board · action row · 3×3 keys, top-aligned.
                let pad: CGFloat = 12
                let topMin: CGFloat = 8
                let bottomMin: CGFloat = 8
                let spacing: CGFloat = 8
                let group: CGFloat = 12
                let gapMin: CGFloat = 16
                let gapTarget: CGFloat = 28
                let minKey: CGFloat = 44
                let minAction: CGFloat = 44
                let keyBlockMin: CGFloat = group + 3 * minKey + 2 * spacing
                let minControls: CGFloat = minAction + keyBlockMin
                let rawSide: CGFloat = min(width - 2 * pad - rails,
                                           height - topMin - bottomMin - gapMin - minControls - rails, 720)
                let side: CGFloat = GameMetrics.snap(max(rawSide, 120))
                let free: CGFloat = height - topMin - side - rails - bottomMin
                let preferredAction: CGFloat = GameMetrics.clamp(side * 0.145, 44, 60)
                let action: CGFloat = max(minAction, min(preferredAction, free - gapMin - keyBlockMin))
                let keyMax: CGFloat = max(minKey, min(72, side * 0.175))
                let key: CGFloat = GameMetrics.clamp((free - gapTarget - action - group - 2 * spacing) / 3,
                                                     minKey, keyMax)
                let keyWidth: CGFloat = (side + rails - 2 * spacing) / 3
                let controls: CGFloat = action + group + 3 * key + 2 * spacing
                let slack: CGFloat = free - controls
                var top: CGFloat = topMin
                var boardGap: CGFloat = max(0, slack)
                if slack >= gapTarget {
                    let left: CGFloat = slack - gapTarget
                    let extraGap: CGFloat = min(left * 0.5, 28)
                    let extraBottom: CGFloat = min(left - extraGap, 28)
                    // > 0 only in very tall, narrow windows (iPad slide-over); the stack is top-aligned, so the
                    // bottom margin is implicitly bottomMin + extraBottom + rest * 0.6.
                    let rest: CGFloat = left - extraGap - extraBottom
                    boardGap = gapTarget + extraGap
                    top = topMin + rest * 0.4
                }
                boardSide = side
                controlsWidth = side + rails
                padSpacing = spacing
                padButtonWidth = keyWidth
                padButtonHeight = key
                actionHeight = action
                actionSpacing = spacing
                stackSpacing = group
                topAligned = true
                topInset = top
                controlsGap = boardGap
                padColumns = 3
                groupGap = group
                keyCornerRadius = min(22, key * 0.34)
                actionCornerRadius = min(22, key * 0.34)
            case .row:
                let pad: CGFloat = 12
                let action: CGFloat = 52
                let padGuess: CGFloat = 64
                let rawSide: CGFloat = min(width - 2 * pad - rails, height - action - padGuess - 3 * 16 - rails, 720)
                let side: CGFloat = GameMetrics.snap(max(rawSide, 120))
                let spacing: CGFloat = 6
                let buttonWidth: CGFloat = max(20, (side + rails - 8 * spacing) / 9)
                boardSide = side
                controlsWidth = side + rails
                padSpacing = spacing
                padButtonWidth = buttonWidth
                let buttonHeight: CGFloat = min(buttonWidth * 1.5, 64)
                padButtonHeight = buttonHeight
                actionHeight = action
                actionSpacing = 10
                stackSpacing = 16
                // Spare height: a modest gap under the navigation bar, 40 % of the rest (at most 80 pt)
                // between board and controls, the remainder below the number pad.
                let spare: CGFloat = max(0, height - (side + rails + action + buttonHeight + 2 * 16))
                let top: CGFloat = min(16, spare * 0.1)
                topAligned = true
                topInset = top
                controlsGap = min((spare - top) * 0.4, 80)
                padColumns = 9
                groupGap = 16
                keyCornerRadius = min(14, buttonWidth * 0.3)
                actionCornerRadius = 14
            }
        } else {
            let pad: CGFloat = 24
            let spacing: CGFloat = 10
            let stack: CGFloat = 20
            var rawSide: CGFloat = min(width - 2 * pad - rails, 1100)
            let available: CGFloat = height - 2 * stack - pad - rails
            let firstControls: CGFloat = GameMetrics.tallActionHeight(rawSide + rails)
                + GameMetrics.tallPadHeight(GameMetrics.tallPadWidth(rawSide + rails, spacing: spacing))
            if rawSide + firstControls > available {
                // Controls shrink with the board, so the second pass always fits.
                rawSide = available - firstControls
            }
            let side: CGFloat = GameMetrics.snap(max(rawSide, 120))
            let block: CGFloat = side + rails
            let buttonWidth: CGFloat = GameMetrics.tallPadWidth(block, spacing: spacing)
            boardSide = side
            controlsWidth = block
            padSpacing = spacing
            padButtonWidth = buttonWidth
            padButtonHeight = GameMetrics.tallPadHeight(buttonWidth)
            actionHeight = GameMetrics.tallActionHeight(block)
            actionSpacing = spacing
            stackSpacing = stack
            topAligned = false
            topInset = 0
            controlsGap = 0
            padColumns = 9
            groupGap = stack
            keyCornerRadius = min(14, buttonWidth * 0.3)
            actionCornerRadius = 14
        }
    }

    private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        return max(low, min(value, high))
    }

    private static func wideActionHeight(_ button: CGFloat) -> CGFloat {
        return min(84, max(48, button * 0.6))
    }

    private static func tallActionHeight(_ side: CGFloat) -> CGFloat {
        return min(84, max(52, side * 0.075))
    }

    private static func tallPadWidth(_ side: CGFloat, spacing: CGFloat) -> CGFloat {
        return max(20, (side - 8 * spacing) / 9)
    }

    private static func tallPadHeight(_ buttonWidth: CGFloat) -> CGFloat {
        return min(buttonWidth * 1.45, max(64, buttonWidth * 0.85))
    }

    /// Board side rounded down so that one cell is a multiple of half a point.
    static func snap(_ side: CGFloat) -> CGFloat {
        return floor(side / 9 * 2) / 2 * 9
    }
}

extension View {
    /// UI-test-only board sensor (APP-8 review fixes): reports the view's global frame into `frame` for the victory
    /// probe. Built only when `enabled` (`VictoryHost.probe`: UI tests with `-uitest-motion 1`), never otherwise.
    @ViewBuilder
    func victoryBoardSensor(enabled: Bool, frame: Binding<CGRect>) -> some View {
        if enabled {
            self.onGeometryChange(for: CGRect.self, of: { (proxy: GeometryProxy) -> CGRect in
                return proxy.frame(in: .global)
            }, action: { (newValue: CGRect) in
                frame.wrappedValue = newValue
            })
        } else {
            self
        }
    }
}
