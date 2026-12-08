import SwiftUI
import SudokuCore

/// Root of the board window (PLAN-visionos §4.4). It shows the game route on top of `AppModel.path` through the
/// app-level session of that route, attaches the ornaments (§8), and turns window events into the lifecycle rules:
/// - the game is loaded by its session, at most once (the launch replay rule);
/// - any non-active scene phase pauses and saves;
/// - the window going away (or 「返回」) pauses, saves, pops the route and ends the session, but only when this
///   window instance owns the board (`VisionSessionStore.claimBoard`): a late close signal from a window that
///   already closed, or from one that was replaced, changes nothing;
/// - a board with no game route dismisses itself, which brings the hub back;
/// - a board closed by the system as the app's last window (fallback flow) only goes to the background; the store
///   hears the owner's phase and the hub that the next launch presents closes the game
///   (`VisionSessionStore.retireBackgroundedBoard`);
/// - closing and reopening happen one after the other: from the moment this window is asked to go away until its
///   presentation is confirmed over, this window takes no game, whatever the time
///   (`VisionSessionStore.canAttachBoard`); the hub queues 「继续」 until then or for 1 s at most. The signal that
///   it is gone comes from `VisionBoardPresence`, which carries the token of the presentation it was installed
///   for, never the token the window holds by then. If a game route arrived meanwhile, that signal leaves a
///   board request for the hub (`VisionSessionStore.boardIsRequested`); this window never opens the board.
///
/// The window is a fixed square of `sceneSide` (V9 fallback).
struct VisionBoardScene: View {
    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore
    @Environment(VisionTuning.self) private var tuning: VisionTuning
    @Environment(\.scenePhase) private var scenePhase: ScenePhase
    @Environment(\.openWindow) private var openWindow: OpenWindowAction
    @Environment(\.dismissWindow) private var dismissWindow: DismissWindowAction

    /// The token of this window's current presentation: its ownership of the board while it shows a game, and its
    /// identity for the store until the window is gone. nil before the window shows a game or is dismissed.
    @State private var token: UUID? = nil
    /// This window already handed control back to the hub (so two close signals do not open two hubs).
    @State private var didClose: Bool = false
    @State private var confirmsRestart: Bool = false
    /// The session 「跳过」 was chosen for (S1b): the confirmation acts on that session only, never on one that
    /// replaced it while the dialog was up.
    @State private var skipTarget: VisionGameSession? = nil

    var body: some View {
        let metrics: VisionMetrics = tuning.metrics
        let launch: GameLaunch? = VisionNavigation.boardLaunch(app.path)
        let session: VisionGameSession? = currentSession(launch)
        // 讲解 (S6, learn-infinite plan v2 §3.3, §4.4): the panel's ornament shows while it is open.
        let explaining: Bool = session?.game?.explain != nil
        let observed: VisionExplainObservation = VisionExplainObservation.of(session, owner: sessions.boardOwner)
        return ZStack {
            if let live = session {
                // One view identity per session: the board's own state (the delayed completion card, the
                // 「还有错误」 notice) never carries over to the next game.
                SpatialBoardView(session: live, metrics: metrics,
                                 highlightErrors: app.settings.highlightErrors,
                                 onNext: { playNext(live) },
                                 onBack: { close(dismiss: true, presentation: token) })
                    .id(ObjectIdentifier(live))
            }
        }
        // V9 fallback: a fixed square. With `.windowResizability(.contentSize)` on the scene the window is exactly
        // this size and cannot be resized, so the scene stays square and the ornaments stay where the plan puts
        // them relative to the slab.
        .frame(width: metrics.sceneSide, height: metrics.sceneSide)
        .background {
            // One per presentation: when the window goes away, or the window takes a new token, the view of the
            // old token reports that token.
            if let installed = token {
                VisionBoardPresence(token: installed, onGone: { (gone: UUID) in
                    close(dismiss: false, presentation: gone)
                })
                .id(installed)
            }
            // S6 (§3.3.3): the lesson sheet opened from 讲解, hosted by this board and bound to one presentation.
            if let live = session, let shown = live.lessonPresentation {
                VisionLessonSheetHost(session: live, presentation: shown, app: app, sessions: sessions)
                    .id(shown.id)
            }
        }
        // The bars sit `ornamentGap` (80 pt) from the slab, over the halo: the top bar's bottom edge and the bottom
        // bar's top edge are on the anchors. They are never hidden; 80 pt clears an outer-row ring.
        .ornament(attachmentAnchor: .scene(metrics.topOrnamentAnchor), contentAlignment: Alignment.bottom) {
            VisionTopBar(app: app, session: session, tuning: tuning,
                         onBack: { close(dismiss: true, presentation: token) },
                         onRestart: { confirmsRestart = true },
                         onSkip: { skipTarget = session })
        }
        .ornament(attachmentAnchor: .scene(metrics.bottomOrnamentAnchor), contentAlignment: Alignment.top) {
            VisionBottomBar(session: session)
        }
        // S6 (§3.3.4, §4.4): the 讲解 panel owns the trailing edge; the debug tuning panel steps aside while it shows.
        .ornament(visibility: explaining ? Visibility.visible : Visibility.hidden,
                  attachmentAnchor: .scene(UnitPoint.trailing), contentAlignment: Alignment.leading) {
            if let live = session, let game = live.game, let explain = game.explain {
                VisionExplainPanel(session: live, game: game, explain: explain, onLesson: {
                    _ = live.openExplainLesson(owner: token)
                })
            }
        }
        .modifier(VisionTuningOrnament(tuning: tuning, suppressed: explaining))
        .confirmationDialog(S.restartConfirmTitle, isPresented: $confirmsRestart, titleVisibility: .visible) {
            Button(S.restart, role: .destructive) {
                session?.restart()
            }
            Button(S.cancel, role: .cancel) {}
        } message: {
            Text(S.restartConfirmMessage)
        }
        .confirmationDialog(S.skipConfirmTitle, isPresented: Binding<Bool>(
            get: { skipTarget != nil },
            set: { (shown: Bool) in
                if !shown {
                    skipTarget = nil
                }
            }), titleVisibility: .visible) {
            Button(S.skip, role: .destructive) {
                if let target = skipTarget {
                    sessions.skip(app: app, session: target, owner: token)
                }
                skipTarget = nil
            }
            Button(S.cancel, role: .cancel) {
                skipTarget = nil
            }
        } message: {
            Text(S.skipConfirmMessage)
        }
        .onChange(of: launch, initial: true) { _, _ in
            sync()
        }
        .onChange(of: observed, initial: true) { _, _ in
            // S6 (§3.3.1): the session's Explain task follows the model, its trace key and the board owner.
            currentSession(VisionNavigation.boardLaunch(app.path))?.syncExplain()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Only the owning window drives the game's clock. The store also hears the owner's phase: a board
            // closed by the system as the last window goes to the background with no disappearance report.
            sessions.boardPhaseChanged(presentation: token, phase: VisionBoardScene.boardPhase(scenePhase: phase))
            if sessions.ownsBoard(token) {
                sessions.current?.setSceneActive(phase == ScenePhase.active)
            }
        }
        .onAppear {
            // A window that comes back with its state may have seen the launch change while it was going away. Its
            // appearing again means the presentation it was dismissed from is over.
            sessions.boardAppeared(presentation: token)
            sync()
        }
    }

    /// The store's current session, only while it is the session of the route on top and this window owns the
    /// board.
    private func currentSession(_ launch: GameLaunch?) -> VisionGameSession? {
        guard sessions.ownsBoard(token) else { return nil }
        guard let top = launch, let current = sessions.current, current.launch == top, !current.isEnded else {
            return nil
        }
        return current
    }

    /// The path changed (or the window appeared): attach to the session of the game route on top and take the
    /// board. No game route: the board has nothing to show and hands back to the hub (§4.4 rule 2; also 「下一关」
    /// after the last level). A window that was asked to go away does neither, until its presentation is over.
    private func sync() {
        guard sessions.canAttachBoard(presentation: token) else {
            if VisionNavigation.boardLaunch(app.path) != nil {
                // The hub handed over again (and, in the fallback flow, dismissed itself): 「返回」 on this
                // window must bring it back.
                didClose = false
            }
            return
        }
        if VisionNavigation.boardLaunch(app.path) != nil && !sessions.ownsBoard(token) {
            // A window that never owned the board, or whose ownership ended, takes it, before the game of the route
            // is attached (S1b: an Infinite generation is bound to the owner it started under). One that lost it to
            // another live window stays out: it shows nothing and none of its signals reach the game.
            if let fresh = sessions.claimBoard(after: token) {
                token = fresh
            }
        }
        guard let session = sessions.attach(app: app) else {
            close(dismiss: true, presentation: token)
            return
        }
        guard sessions.ownsBoard(token) else { return }
        didClose = false
        session.setSceneActive(scenePhase == ScenePhase.active)
        // A window that takes the board while it is already active sees no later phase change.
        sessions.boardPhaseChanged(presentation: sessions.boardOwner,
                                   phase: VisionBoardScene.boardPhase(scenePhase: scenePhase))
    }

    private static func boardPhase(scenePhase: ScenePhase) -> VisionBoardPhase {
        if scenePhase == ScenePhase.active {
            return VisionBoardPhase.active
        }
        if scenePhase == ScenePhase.background {
            return VisionBoardPhase.background
        }
        return VisionBoardPhase.inactive
    }

    /// 「下一关」 / 「下一题」 on the completion card: the top route is replaced, the board stays open (§4.4). S1a: only
    /// through the session store's guard, after the finished game's outcome was verified on disk
    /// (`VisionSessionStore.playNext`). S1b: from this window's owner token, and an Infinite game is replaced by the
    /// disk-admitted successor of its stream.
    private func playNext(_ session: VisionGameSession) {
        sessions.playNext(app: app, session: session, owner: token)
    }

    /// The board is closing (§4.4 rule 3): 「返回」, the completion card's 「返回」, no game route (`dismiss` true),
    /// or the presentation `presentation` went away (`VisionBoardPresence`, `dismiss` false).
    ///
    /// The store decides (`VisionSessionStore.closeBoard`): only the owning presentation closes the game; a signal
    /// from any other never touches the path or a session. It may still dismiss the board window and bring the
    /// hub back when no window owns the board (a board that appeared with no game route). In the fallback flow
    /// the hub is reopened once per handover. Once dismissed, this window shows no game again until its
    /// presentation is over. If a game route arrived by then, the store keeps a board request and the hub opens
    /// the board in place of itself (KT decision D4): the push flow brings the hub back when this window goes; in
    /// the fallback flow the hub was dismissed by the 「继续」 that put the route there, so it is opened here.
    private func close(dismiss: Bool, presentation: UUID?) {
        var mine: UUID? = presentation
        if dismiss && mine == nil {
            // A window that never showed a game still needs an identity for its dismissal.
            let minted: UUID = UUID()
            token = minted
            mine = minted
        }
        let result: VisionBoardClose = sessions.closeBoard(app: app, presentation: mine, dismiss: dismiss)
        var returnsToHub: Bool = result.handsBack && !didClose
        if result.asksHubForBoard {
            // Once per dismissed presentation (the store reports it for the first disappearance only), so it does
            // not depend on `didClose`, which a window on its way out may not have reset.
            returnsToHub = true
        }
        if returnsToHub {
            didClose = true
            if sessions.options.opensBoardWithOpenWindow {
                // Fallback flow (V4): the hub was dismissed when the board opened.
                openWindow(id: VisionScenes.hub)
            }
        }
        if result.dismisses {
            dismissWindow(id: VisionScenes.board)
        }
    }
}

/// Reports that one board presentation went away. The token is a constant of the view and the view's identity is
/// the token (`.id`), so the report always names the presentation it was installed for, whatever token the window
/// holds by then.
struct VisionBoardPresence: View {
    let token: UUID
    let onGone: (UUID) -> Void

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onDisappear {
                onGone(token)
            }
    }
}

/// Top ornament (§8): back to the hub, the game title, the timer when 「计时」 is on, and the menu with the
/// 「错误提示」 toggle and 「重新开始」. Everything it needs is passed in, not read from the environment.
struct VisionTopBar: View {
    let app: AppModel
    let session: VisionGameSession?
    let tuning: VisionTuning
    let onBack: () -> Void
    let onRestart: () -> Void
    /// 「跳过」 (S1b): Infinite games only, before they are finished.
    var onSkip: () -> Void = {}

    var body: some View {
        HStack(spacing: 20) {
            Button(action: onBack) {
                // Arrow only: the title squeezed (「返/回」 stacked) in the bar. The label's title stays the
                // accessibility label, so VoiceOver still reads 「返回」 / "Back".
                Label(S.back, systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
            }
            .accessibilityIdentifier("vision_board_back")
            if let game = session?.game {
                Text(game.title)
                    .font(.title3)
                    .accessibilityIdentifier("vision_board_title")
                if app.settings.showTimer {
                    TimelineView(.periodic(from: Date(), by: 1)) { context in
                        let clock: String = TimeFormat.clock(game.elapsed(at: context.date))
                        Text(clock)
                            .font(.title3)
                            .monospacedDigit()
                            .accessibilityLabel(S.timeLabel(clock))
                    }
                }
                Menu {
                    Toggle(S.errorHighlight, isOn: Binding<Bool>(
                        get: { app.settings.highlightErrors },
                        set: { (value: Bool) in app.settings.setHighlightErrors(value) }))
                    Button(S.restart, role: .destructive, action: onRestart)
                        .disabled(game.isCompleted || game.explain != nil)
                    if game.isInfinite && !game.isCompleted {
                        Button(S.skip, action: onSkip)
                            .disabled(game.explain != nil)
                            .accessibilityIdentifier("vision_board_skip")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .accessibilityLabel(S.more)
                }
                .accessibilityIdentifier("vision_board_menu")
            } else {
                Text(S.generating)
                    .font(.title3)
            }
            #if DEBUG
            Button {
                tuning.showsPanel.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .accessibilityIdentifier("vision_board_tuning")
            #endif
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .glassBackgroundEffect()
        .accessibilityIdentifier("vision_board_top")
    }
}

/// Bottom ornament (§6, §8): 「撤销」, 「擦除」, the 「笔记」 toggle (the canonical notes control, mirrored by the
/// ring's clasp) and 「提示」.
struct VisionBottomBar: View {
    let session: VisionGameSession?

    var body: some View {
        let game: GameModel? = session?.game
        // S6 (§3.3.2): while 讲解 is open the live controls, 「提示」 included, are disabled (the session guards them too).
        let explaining: Bool = game?.explain != nil
        let playable: Bool = game != nil && game?.isCompleted == false && !explaining
        HStack(spacing: 20) {
            Button {
                session?.undo()
            } label: {
                Label(S.undo, systemImage: "arrow.uturn.backward")
            }
            .disabled(!(game?.canUndo ?? false) || explaining)
            .accessibilityIdentifier("vision_board_undo")
            Button {
                session?.erase()
            } label: {
                Label(S.erase, systemImage: "eraser")
            }
            .disabled(!playable)
            .accessibilityIdentifier("vision_board_erase")
            Toggle(isOn: Binding<Bool>(
                get: { game?.noteMode ?? false },
                set: { (value: Bool) in
                    if (game?.noteMode ?? false) != value {
                        session?.toggleNotes()
                    }
                })) {
                Label(S.notes, systemImage: "pencil")
                    .padding(.horizontal, 12)
            }
            .toggleStyle(.button)
            .disabled(!playable)
            .accessibilityIdentifier("vision_board_notes")
            Button {
                // 「提示」 opens 讲解 (S6, KT decision D-L7).
                session?.hint()
            } label: {
                Label(S.hint, systemImage: "lightbulb")
            }
            .disabled(!playable)
            .accessibilityIdentifier("vision_board_hint")
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .glassBackgroundEffect()
        .accessibilityIdentifier("vision_board_bottom")
    }
}
