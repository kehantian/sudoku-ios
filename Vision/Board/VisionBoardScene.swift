import SwiftUI
import SudokuCore

/// Root of the board window (PLAN-visionos §4.4). It shows the game route on top of `AppModel.path` through the
/// app-level session of that route, attaches the ornaments (§8), and turns window events into the lifecycle rules:
/// - the game is loaded by its session, at most once (the launch replay rule);
/// - any non-active scene phase pauses and saves;
/// - the window going away (or 「返回」) pauses, saves, pops the route and ends the session, but only when this
///   window instance owns the board (`VisionSessionStore.claimBoard`): a late close signal from a window that
///   already closed, or from one that was replaced, changes nothing;
/// - a board with no game route dismisses itself, which brings the hub back.
///
/// The window is a fixed square of `sceneSide` (V9 fallback).
struct VisionBoardScene: View {
    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore
    @Environment(VisionTuning.self) private var tuning: VisionTuning
    @Environment(\.scenePhase) private var scenePhase: ScenePhase
    @Environment(\.openWindow) private var openWindow: OpenWindowAction
    @Environment(\.dismissWindow) private var dismissWindow: DismissWindowAction

    /// This window instance's ownership of the board, nil before it shows a game and after it closed.
    @State private var token: UUID? = nil
    /// This window already handed control back to the hub (so two close signals do not open two hubs).
    @State private var didClose: Bool = false
    @State private var confirmsRestart: Bool = false

    var body: some View {
        let metrics: VisionMetrics = tuning.metrics
        let launch: GameLaunch? = VisionNavigation.boardLaunch(app.path)
        let session: VisionGameSession? = currentSession(launch)
        return ZStack {
            if let live = session {
                // One view identity per session: the board's own state (the delayed completion card, the
                // 「还有错误」 notice) never carries over to the next game.
                SpatialBoardView(session: live, metrics: metrics,
                                 highlightErrors: app.settings.highlightErrors,
                                 onNext: { playNext(live) }, onBack: { close(dismiss: true) })
                    .id(ObjectIdentifier(live))
            }
        }
        // V9 fallback: a fixed square. With `.windowResizability(.contentSize)` on the scene the window is exactly
        // this size and cannot be resized, so the scene stays square and the ornaments stay where the plan puts
        // them relative to the slab.
        .frame(width: metrics.sceneSide, height: metrics.sceneSide)
        .ornament(attachmentAnchor: .scene(UnitPoint.top)) {
            VisionTopBar(app: app, session: session, tuning: tuning,
                         onBack: { close(dismiss: true) }, onRestart: { confirmsRestart = true })
        }
        .ornament(attachmentAnchor: .scene(UnitPoint.bottom)) {
            VisionBottomBar(session: session)
        }
        .modifier(VisionTuningOrnament(tuning: tuning))
        .confirmationDialog(S.restartConfirmTitle, isPresented: $confirmsRestart, titleVisibility: .visible) {
            Button(S.restart, role: .destructive) {
                session?.restart()
            }
            Button(S.cancel, role: .cancel) {}
        } message: {
            Text(S.restartConfirmMessage)
        }
        .onChange(of: launch, initial: true) { _, _ in
            sync()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Only the owning window drives the game's clock.
            if sessions.ownsBoard(token) {
                sessions.current?.setSceneActive(phase == ScenePhase.active)
            }
        }
        .onDisappear {
            close(dismiss: false)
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
    /// after the last level).
    private func sync() {
        guard let session = sessions.attach(app: app) else {
            close(dismiss: true)
            return
        }
        if !sessions.ownsBoard(token) {
            // A window that never owned the board, or whose ownership ended, takes it. One that lost it to
            // another live window stays out: it shows nothing and none of its signals reach the game.
            guard token == nil || sessions.boardOwner == nil else { return }
            token = sessions.claimBoard()
        }
        didClose = false
        session.setSceneActive(scenePhase == ScenePhase.active)
    }

    /// 「下一关」 on the completion card: the shared model replaces the top route, the board stays open (§4.4).
    private func playNext(_ session: VisionGameSession) {
        guard let game = session.game else { return }
        app.playNext(after: game.request)
    }

    /// The board is closing (§4.4 rule 3): 「返回」, the completion card's 「返回」, no game route (`dismiss` true),
    /// or the window went away (`onDisappear`, `dismiss` false).
    ///
    /// Only the owning window closes the game (`VisionSessionStore.boardClosed(app:owner:)`). A signal from a
    /// window that does not own the board never touches the path or a session; it may still dismiss the board
    /// window and bring the hub back when no window owns the board (a board that appeared with no game route).
    /// In the fallback flow the hub is reopened once per window.
    private func close(dismiss: Bool) {
        let closedGame: Bool = sessions.boardClosed(app: app, owner: token)
        if closedGame {
            token = nil
        }
        let boardIsFree: Bool = sessions.boardOwner == nil
        let handsBack: Bool = closedGame || (dismiss && boardIsFree)
        if handsBack && !didClose {
            didClose = true
            if sessions.options.opensBoardWithOpenWindow {
                // Fallback flow (V4): the hub was dismissed when the board opened.
                openWindow(id: VisionScenes.hub)
            }
        }
        if dismiss && boardIsFree {
            dismissWindow(id: VisionScenes.board)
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

    var body: some View {
        HStack(spacing: 20) {
            Button(action: onBack) {
                Label(S.back, systemImage: "chevron.backward")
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
                        .disabled(game.isCompleted)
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
        let playable: Bool = game != nil && game?.isCompleted == false
        HStack(spacing: 20) {
            Button {
                session?.undo()
            } label: {
                Label(S.undo, systemImage: "arrow.uturn.backward")
            }
            .disabled(!(game?.canUndo ?? false))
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
