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
    /// 「生成中」 may show: the load has taken longer than `QuietProgress.delay` (polish P6, B1). Timed here, above the
    /// placeholder, which stays for its cross-fade after the board is there.
    @State private var showsProgress: Bool = false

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
            .quietProgress(active: model == nil, visible: $showsProgress)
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
                GeneratingPlaceholder(minefield: backgroundMode == GameMode.minefield, showsProgress: showsProgress,
                                      motion: BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config))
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
    /// The "还有错误" notice: whether it is visible, and which warning was shown last (driven by `model.noticeToken`).
    @State private var notice: NoticeOnce = NoticeOnce()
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
            noticeHost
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

    /// Invisible host of the notice's work: its task per warning, and the two ways it ends early. 讲解 replaces the
    /// board and its toast, and a screen that went away has none either; coming back must not show the rest of the 2.5 s.
    private var noticeHost: some View {
        Color.clear
            .accessibilityHidden(true)
            .task(id: model.noticeToken) { [token = self.model.noticeToken] in
                await showNotice(token: token)
            }
            .onChange(of: model.explainOpen) { _, open in
                if open {
                    notice.hide()
                }
            }
            .onDisappear {
                notice.hide()
            }
    }

    /// Shows the notice for 2.5 s per new token (token 0 = never), once: this task also runs when the screen comes back
    /// with a token it has shown (polish P6, B2; `NoticeOnce`). A newer token cancels this task; a cancelled task leaves
    /// the notice to its successor, or to `noticeHost`'s `onDisappear`.
    private func showNotice(token: Int) async {
        if Task.isCancelled { return }
        guard notice.present(token) else { return }
        try? await Task.sleep(for: .seconds(NoticeOnce.seconds))
        if Task.isCancelled { return }
        notice.hide()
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
        .zoomDestination(ZoomSource.lesson)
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
                        sweepSerial: model.unitSweepSerial, actionTick: model.actionTick)
        }
    }

    /// The game's board and the transient notice (drawn above the controls; never intercepts taps).
    /// iPhone (top-aligned): centred in the board → action row gap. iPad layouts, whose controls sit close
    /// under (or beside) the board: inset inside the board's bottom edge. APP-18: the idle hint's flashing cells
    /// inside the board, and its capsule inside the board (`IdleHintPlacement.insideBoard`; the iPhone gap capsule is an
    /// overlay of the action row, `layout`). `layer`: its place on the stage of `boardSlot`, which also casts the shadow.
    /// No accessibility modifier may go around the board and these slots together (`stageElement`).
    private func board(_ metrics: GameMetrics, highlight: Bool, layer: ExplainStage.Layer) -> some View {
        let inside: Bool = !metrics.topAligned || metrics.isWide
        let gap: CGFloat = metrics.boardToActions
        let shown: IdleHintState? = model.idleHint
        let level: Double = flashSequence.level(serial: shown?.serial ?? 0, still: flashStill)
        return boardView(metrics, highlight: highlight, flash: shown?.flash ?? [], level: level, layer: layer)
            .victoryBoardSensor(enabled: VictoryHost.probe(app.config), frame: $boardFrame)
            .overlay(alignment: .bottom) {
                noticeOverlay(inside: inside, gap: gap)
            }
            .overlay(alignment: .bottom) {
                idleOverlay(metrics, at: IdleHintPlacement.insideBoard(top: false))
            }
            .overlay(alignment: .top) {
                idleOverlay(metrics, at: IdleHintPlacement.insideBoard(top: true))
            }
    }

    /// The sudoku `BoardView`, or in the minefield mode `MineBoardView` with the space of its rails around it
    /// (`mineRails` draws them), both with the idle hint's flash. `layer`: how much of the board has faded in.
    @ViewBuilder
    private func boardView(_ metrics: GameMetrics, highlight: Bool, flash: [Int], level: Double,
                           layer: ExplainStage.Layer) -> some View {
        if model.isMinefield {
            MineBoardView(model: model, boardSide: metrics.boardSide, highlightErrors: highlight,
                          flash: flash, flashLevel: level, sweeps: shownSweeps,
                          sweepUniform: sweepMode == UnitSweepMode.fade, motion: boardMotion)
                .stageFade(layer)
                .padding(BoardSurface.railInsets(metrics.rails))
        } else {
            BoardView(model: model, boardSide: metrics.boardSide, highlightErrors: highlight,
                      flash: flash, flashLevel: level, sweeps: shownSweeps,
                      sweepUniform: sweepMode == UnitSweepMode.fade, motion: boardMotion)
                .stageFade(layer)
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
                        highlightErrors: app.settings.highlightErrors, motion: boardMotion)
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
        guard let shown = model.idleHint, !notice.isShown, !model.explainOpen else { return nil }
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
            .stageElement()
            .padding(.horizontal, 8)
    }

    /// The slot of `placement` (`IdleHintPlacement.slot`), in which the capsule comes and goes as glass (polish P6,
    /// B2). It is placed only with edge padding inside an overlay aligned to the same edge of its host, so the button
    /// stays within the host's layout bounds; no `.offset` (APP-18 re-review 4 R5-1). Hosts (`IdleHintPlacement.slot`):
    /// - `.gap` (iPhone): the action row, whose top padding (`boardToActions`) is the board → action row gap; the slot
    ///   fills it, flush with the host's top edge, the capsule centred in it.
    /// - `.insideBoard`: the board, 16 pt above its bottom edge, or below its top edge when a flashed cell sits under
    ///   the bottom spot.
    /// - `.aboveControls` (wide): the board-high container of the controls column, its bottom `controlsGap` above the
    ///   action keys.
    /// The slot is there without a capsule too, but only where this layout can show one, no higher than the capsule's
    /// tappable slot, and it then lets every touch through.
    @ViewBuilder
    private func idleOverlay(_ metrics: GameMetrics, at placement: IdleHintPlacement) -> some View {
        let height: CGFloat = idleBannerHeight(metrics)
        if IdleHintPlacement.possible(metrics: metrics, height: height).contains(placement) {
            let slot: IdleHintSlot = placement.slot(metrics: metrics, height: height)
            let shown: IdleHintState? = idlePlacement(metrics) == placement ? model.idleHint : nil
            GlassCapsuleSlot(id: shown?.serial, motion: boardMotion) {
                if let hint = shown {
                    idleBanner(hint, height: height, slot: slot.height)
                }
            }
            .frame(height: slot.height)
            .padding(slot.paddedEdge, slot.inset)
            .allowsHitTesting(shown != nil)
        }
    }

    /// The keys draw above the board (and its shadow) only while the gap capsule shows; otherwise 0, the default, so
    /// every other frame is drawn as before.
    private func actionRowLayer(_ metrics: GameMetrics) -> Double {
        if model.idleHint != nil && idlePlacement(metrics) == IdleHintPlacement.gap {
            return 2
        }
        return 0
    }

    /// The board slot: the game's board, or in explain mode a read-only one with the same frame. One fades in over the
    /// other, and so does every new card (polish P7, B5; `ExplainStage`). One static plate behind the board grid (not
    /// the minefield rails) casts the shadow for all of them (C1).
    private func boardSlot(_ metrics: GameMetrics, highlight: Bool) -> some View {
        let shown: ExplainStageBoard = ExplainStageBoard.shown(by: model)
        return ExplainStageView(board: shown, motion: boardMotion) { (layer: ExplainStage.Layer) in
            stageLayer(layer, metrics: metrics, highlight: highlight)
        }
        .background(alignment: .topLeading) {
            mineRails(metrics, shown: shown, highlight: highlight)
        }
        .boardShadow(insets: BoardSurface.railInsets(metrics.rails))
        .zIndex(1)
    }

    /// Minefield: the bead rails of the board slot, below and beside its boards. The counts of the game, or in 讲解 those
    /// of the open card (never the player's wrong marks, so they agree with the sentence, and never over N), with the
    /// rows and columns dimmed that are no premise of its step. One view for both, so it moves from one to the other
    /// (polish P8, B6).
    @ViewBuilder
    private func mineRails(_ metrics: GameMetrics, shown: ExplainStageBoard, highlight: Bool) -> some View {
        if let board = model.mineBoard {
            let scene: MineExplainScene? = shown.mineScene
            let told: [MineUnitCount]? = scene?.unitCounts.map { (marked: Int) -> MineUnitCount in
                MineUnitCount(marked: marked, n: board.n)
            }
            MineRails(counts: told ?? model.mineUnitCounts, boardSide: metrics.boardSide, thickness: metrics.rails,
                      highlightErrors: highlight, motion: boardMotion, rowEmphasis: scene?.rowEmphasis,
                      columnEmphasis: scene?.columnEmphasis)
        }
    }

    /// One layer of the board slot: `board`, `ExplainBoardView`, or in Minefield `MineExplainBoardView` with the space of
    /// the rails around it (M7d). A layer on its way out still draws the scene it was made for, so nothing here may ask
    /// for the open card.
    @ViewBuilder
    private func stageLayer(_ layer: ExplainStage.Layer, metrics: GameMetrics, highlight: Bool) -> some View {
        switch layer.board {
        case .game:
            board(metrics, highlight: highlight, layer: layer)
        case .explain(let scene):
            ExplainBoardView(scene: scene, cages: model.state.puzzle.cages, cageOf: model.cageOf,
                             isKiller: model.isKiller, boardSide: metrics.boardSide, sweeps: shownSweeps,
                             sweepUniform: sweepMode == UnitSweepMode.fade)
                .stageFade(layer)
        case .mineExplain(let scene, let hinted):
            MineExplainBoardView(scene: scene, hinted: hinted, boardSide: metrics.boardSide, sweeps: shownSweeps,
                                 sweepUniform: sweepMode == UnitSweepMode.fade)
                .stageFade(layer)
                .padding(BoardSurface.railInsets(metrics.rails))
        }
    }

    /// The explain panel of the open explanation (`ExplainPanel`, Minefield: `MineExplainPanel`, M7d), at the top of
    /// the keys' place, `top` below its edge, or centred in it (`controlsSlot`). Nothing while the keys are there.
    @ViewBuilder
    private func explainPanel(_ metrics: GameMetrics, top: CGFloat) -> some View {
        if let current = model.explain {
            ExplainPanel(model: model, explain: current, width: metrics.controlsWidth,
                         height: metrics.controlsHeight, keyHeight: min(metrics.actionHeight, 60),
                         keyCornerRadius: metrics.actionCornerRadius)
                .padding(.top, top)
                .transition(ExplainMotion.transition(boardMotion))
        } else if let mine = model.mineExplain {
            MineExplainPanel(model: model, explain: mine, width: metrics.controlsWidth,
                             height: metrics.controlsHeight, keyHeight: min(metrics.actionHeight, 60),
                             keyCornerRadius: metrics.actionCornerRadius)
                .padding(.top, top)
                .transition(ExplainMotion.transition(boardMotion))
        }
    }

    /// The place of the keys, taken over by the explain panel in explain mode (polish P7, B5): the panel materialises
    /// while the keys fade, and the reverse. The slot is `height` high either way, the keys' own height, so neither
    /// moves while they change places, and the board beside or above it stays where it is. `top`: space above the
    /// panel (iPhone: the board → action row gap, which the keys include themselves).
    private func controlsSlot<Keys: View>(_ metrics: GameMetrics, height: CGFloat, alignment: Alignment,
                                          top: CGFloat = 0, @ViewBuilder keys: () -> Keys) -> some View {
        let open: Bool = model.explainOpen
        return ZStack {
            // Always there, or the panel's glass would have no group to materialise in (as in `GlassCapsuleSlot`).
            GlassGroup {
                ZStack(alignment: alignment) {
                    Color.clear
                    explainPanel(metrics, top: top)
                }
            }
            .allowsHitTesting(open)
            if !open {
                keys()
                    .frame(height: height, alignment: alignment)
                    .transition(ExplainMotion.transition(boardMotion))
            }
        }
        .frame(width: metrics.controlsWidth, height: height)
        .animation(ExplainMotion.animation(boardMotion), value: open)
    }

    /// The toast's slot, an overlay on the board's bottom edge in which the toast comes and goes as glass (polish P6,
    /// B2). Below: the slot is the `gap` between board and action row, the toast centred in it. Inside: the toast's
    /// bottom sits 16 pt above the board's bottom edge. It takes no touches, so the slot below the board may leave its
    /// host's bounds (`.offset`).
    private func noticeOverlay(inside: Bool, gap: CGFloat) -> some View {
        let edge: Alignment = inside ? Alignment.bottom : Alignment.center
        return GlassCapsuleSlot(id: notice.isShown ? 1 : nil, motion: boardMotion, alignment: edge) {
            NoticeToast(text: S.stillWrong)
                .stageElement()
        }
        .frame(height: inside ? NoticeToast.slotHeight : gap, alignment: edge)
        .offset(y: inside ? -16 : gap)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func layout(_ metrics: GameMetrics) -> some View {
        let highlight: Bool = app.settings.highlightErrors
        if metrics.isWide {
            HStack(spacing: metrics.columnGap) {
                boardSlot(metrics, highlight: highlight)
                controlsSlot(metrics, height: metrics.controlsHostHeight, alignment: .center) {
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
                        idleOverlay(metrics, at: IdleHintPlacement.aboveControls)
                    }
                }
            }
        } else if metrics.topAligned {
            // iPhone: board just below the navigation bar, then the action row and the number pad
            // (3×3 grid or one row, `GameMetrics.phonePad`); the rest of the height stays below the pad.
            // Explain mode: the panel takes the place of action row + pad (`controlsHeight`).
            VStack(spacing: 0) {
                boardSlot(metrics, highlight: highlight)
                controlsSlot(metrics, height: metrics.boardToActions + metrics.controlsHeight, alignment: .top,
                             top: metrics.boardToActions) {
                    VStack(spacing: 0) {
                        actionBar(metrics, columns: 4)
                            .frame(width: metrics.controlsWidth)
                            .padding(.top, metrics.boardToActions)
                            .overlay(alignment: .top) {
                                idleOverlay(metrics, at: IdleHintPlacement.gap)
                            }
                        keyPad(metrics)
                            .padding(.top, metrics.groupGap)
                    }
                }
                .zIndex(actionRowLayer(metrics))
            }
            .padding(.top, metrics.topInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            VStack(spacing: metrics.stackSpacing) {
                boardSlot(metrics, highlight: highlight)
                controlsSlot(metrics, height: metrics.controlsHeight, alignment: .top) {
                    VStack(spacing: metrics.stackSpacing) {
                        actionBar(metrics, columns: 4)
                            .frame(width: metrics.controlsWidth)
                        keyPad(metrics)
                    }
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
                    model.autoMarkSafe(motion: boardMotion)
                } label: {
                    Label(S.mineAutoSafe, systemImage: "circle")
                }
                .disabled(!model.canAutoSafe)
                .accessibilityIdentifier("game_auto_safe")
            } else {
                // 自动笔记 (improvement plan A4-1): candidates of every empty cell, one undo entry; not help (K12).
                Button {
                    model.autoNotes(motion: boardMotion)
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

/// The "还有错误" toast of one game screen (polish P6, B2): each warning (`GameModel.noticeToken`) shows once. The
/// screen's task runs again whenever the screen comes back, with the token of a warning it has already shown.
struct NoticeOnce: Equatable {
    /// How long the toast stays.
    static let seconds: Double = 2.5

    /// The toast is on screen.
    private(set) var isShown: Bool = false
    /// The newest warning that was shown; 0 = none yet.
    private(set) var lastToken: Int = 0

    init() {}

    /// The screen's task runs for `token`. True when it is a new warning: the toast shows now, and the caller hides it
    /// after `seconds`. False when there is no warning (0) or it was shown before: no toast.
    mutating func present(_ token: Int) -> Bool {
        guard token > lastToken else {
            isShown = false
            return false
        }
        lastToken = token
        isShown = true
        return true
    }

    /// Its time is over, the screen went away, or 讲解 took the board's place.
    mutating func hide() {
        isShown = false
    }
}

/// Transient glass capsule below the board ("还有错误"); names no cell. Its glass materialises when it comes and goes in
/// a `GlassCapsuleSlot` (polish P6, B2).
struct NoticeToast: View {
    /// Height of its slot inside the board. A taller toast (large text) grows upwards from the slot's bottom edge.
    static let slotHeight: CGFloat = 44

    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassSurface()
            .glassMaterialize()
            .accessibilityIdentifier("game_notice")
    }
}

/// Counters for the game's selection, unit completion and warning haptics.
struct GameHapticKey: Equatable {
    let inputTick: Int
    let sweepSerial: Int
    let noticeToken: Int
    /// 撤销, 笔记, 连点, 自动笔记, 自动标安全, 填入 (`GameModel.actionTick`, polish P11, B13).
    var actionTick: Int = 0
}

/// The haptic of one change of `GameHapticKey` (improvement plan A1-2, A2-5).
enum GameHapticKind: Equatable {
    /// A number-pad entry or erase, or one of the actions of `GameModel.actionTick`.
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
        if new.inputTick != old.inputTick || new.actionTick != old.actionTick {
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
/// unit completion impact and the selection tick, so a batch that also finishes a unit is one haptic. Victory success
/// feedback belongs to `VictoryHaptics`.
struct GameHaptics: View {
    let inputTick: Int
    let noticeToken: Int
    var sweepSerial: Int = 0
    var actionTick: Int = 0

    var body: some View {
        Color.clear
            .sensoryFeedback(trigger: GameHapticKey(inputTick: inputTick, sweepSerial: sweepSerial,
                                                   noticeToken: noticeToken, actionTick: actionTick)) {
                (old: GameHapticKey, new: GameHapticKey) -> SensoryFeedback? in
                return GameHapticKind.make(old: old, new: new)?.feedback
            }
            .accessibilityHidden(true)
    }
}

/// One selection tick per change of `tick`: the home's mode switch (polish P11, B13). Like `GameHaptics` an invisible
/// background that exists only while 触感反馈 is on.
struct SelectionHaptic: View {
    let tick: Int

    var body: some View {
        Color.clear
            .sensoryFeedback(SensoryFeedback.selection, trigger: tick)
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

/// Empty board while the puzzle is generated, with the glass "生成中" capsule once that takes longer than 0.3 s
/// (polish P6, B1). The empty board stands where the game board will (follow-up F1): the three arrangements of
/// `GameContent.layout`, with empty space of the controls' size beside (wide) or below (tall iPad) the board, so the two
/// grids coincide during the A1-4 cross-fade.
struct GeneratingPlaceholder: View {
    /// Minefield (M6, plan §5.3): the rails' space is reserved too (`GameMetrics.rails`), so the empty board stands
    /// exactly where the minefield board will.
    var minefield: Bool = false
    /// The capsule shows (`QuietProgress`, timed by `GameView`).
    var showsProgress: Bool = false
    /// `BoardMotion.isOn`: the capsule fades in.
    var motion: Bool = false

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
        BoardPlaceholder(boardSide: metrics.boardSide)
            .overlay {
                GeneratingOverlay(visible: showsProgress, motion: motion)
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
