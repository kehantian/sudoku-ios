import SwiftUI
import SudokuCore

/// Root of the board window (PLAN-visionos §4.4). It shows the game route on top of `AppModel.path` through the
/// app-level session of that route, attaches the ornaments (§8), and turns window events into the lifecycle rules:
/// - the game is loaded by its session, at most once (the launch replay rule);
/// - any non-active scene phase pauses and saves;
/// - the window going away (or 「返回」) pauses, saves, pops the route and ends the session;
/// - a board with no game route dismisses itself, which brings the hub back.
struct VisionBoardScene: View {
    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore
    @Environment(VisionTuning.self) private var tuning: VisionTuning
    @Environment(\.scenePhase) private var scenePhase: ScenePhase
    @Environment(\.openWindow) private var openWindow: OpenWindowAction
    @Environment(\.dismissWindow) private var dismissWindow: DismissWindowAction

    /// This window already handed control back to the hub (so two close signals do not open two hubs).
    @State private var didClose: Bool = false
    @State private var confirmsRestart: Bool = false

    var body: some View {
        let metrics: VisionMetrics = tuning.metrics
        let launch: GameLaunch? = VisionNavigation.boardLaunch(app.path)
        let session: VisionGameSession? = currentSession(launch)
        return GeometryReader { (proxy: GeometryProxy) in
            let scale: CGFloat = VisionBoardScene.scale(for: proxy.size, metrics: metrics)
            ZStack {
                if let live = session {
                    SpatialBoardView(session: live, metrics: metrics,
                                     highlightErrors: app.settings.highlightErrors,
                                     onNext: { playNext(live) }, onBack: { close(dismiss: true) })
                }
            }
            .frame(width: metrics.sceneSide, height: metrics.sceneSide)
            .scaleEffect(scale)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // §4.2: the scene may grow to about 1.5x and never shrinks below the default. The square aspect is not
        // locked (V9); the board scales with the shorter side.
        .frame(minWidth: metrics.sceneSide, maxWidth: metrics.sceneSide * metrics.maxScale,
               minHeight: metrics.sceneSide, maxHeight: metrics.sceneSide * metrics.maxScale)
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
            sessions.current?.setSceneActive(phase == ScenePhase.active)
        }
        .onDisappear {
            close(dismiss: false)
        }
    }

    /// The store's current session, only while it is the session of the route on top.
    private func currentSession(_ launch: GameLaunch?) -> VisionGameSession? {
        guard let top = launch, let current = sessions.current, current.launch == top, !current.isEnded else {
            return nil
        }
        return current
    }

    /// Scale of the board for the window's size: 1 at the default size, up to `maxScale`.
    static func scale(for size: CGSize, metrics: VisionMetrics) -> CGFloat {
        guard metrics.sceneSide > 0 else { return 1 }
        let raw: CGFloat = min(size.width, size.height) / metrics.sceneSide
        return min(metrics.maxScale, max(1, raw))
    }

    /// The path changed (or the window appeared): attach to the session of the game route on top. No game route:
    /// the board has nothing to show and hands back to the hub (§4.4 rule 2; also 「下一关」 after the last level).
    private func sync() {
        if let session = sessions.attach(app: app) {
            didClose = false
            session.setSceneActive(scenePhase == ScenePhase.active)
        } else {
            close(dismiss: true)
        }
    }

    /// 「下一关」 on the completion card: the shared model replaces the top route, the board stays open (§4.4).
    private func playNext(_ session: VisionGameSession) {
        guard let game = session.game else { return }
        app.playNext(after: game.request)
    }

    /// The board is closing (§4.4 rule 3). Idempotent: `VisionSessionStore.boardClosed` does nothing twice, and in
    /// the fallback flow the hub is reopened once per window.
    private func close(dismiss: Bool) {
        sessions.boardClosed(app: app)
        if !didClose {
            didClose = true
            if sessions.options.opensBoardWithOpenWindow {
                // Fallback flow (V4): the hub was dismissed when the board opened.
                openWindow(id: VisionScenes.hub)
            }
        }
        // Always dismissed when asked, so a window that outlived an earlier close signal cannot stay behind.
        if dismiss {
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
