import SwiftUI
import SudokuCore

/// The slice's minimal hub (PLAN-visionos §11): one glass window with a single 「继续」 / 「开始」 button. What it
/// continues or starts is decided by `VisionPlayPolicy` (classic levels only; the shared `playMode(.classic)` would
/// also reach infinite play, which the slice excludes). No tabs yet. Existing strings only.
///
/// S1b (learn-infinite plan §3.1.5, §4.1–4.2): a second, bordered button 「无限」 enters the Infinite picker, pushed in
/// the hub's own navigation stack. The stack is bound to the hub's part of `AppModel.path`
/// (`VisionNavigation.hubPath`); its setter never drops or moves a game route. A tap made while the last board is
/// going away is queued in the store, and this hub drains it when it is active (on appearance, activation, the
/// store's release signal and a board request), after handling a pending board request first.
///
/// S3 (learn-infinite plan §3.2.4, §4.1): a second bordered button 「教学」 beside 「无限」 opens the Learn window
/// (`VisionLearnLaunch.open`: always on its list). `-uitest-tab learn` opens it once at the first appearance. For the
/// one-shot return probe (`-vision-learn-return 1`) the hub reports its disappearance to the store, and its next
/// appearance after the Learn window's return request writes the completion marker.
struct VisionHubView: View {
    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore
    @Environment(\.scenePhase) private var scenePhase: ScenePhase
    @Environment(\.pushWindow) private var pushWindow: PushWindowAction
    @Environment(\.openWindow) private var openWindow: OpenWindowAction
    @Environment(\.dismissWindow) private var dismissWindow: DismissWindowAction

    /// A classic level is in progress (the button reads 「继续」). Computed in actions, never in the body: the
    /// policy reads the level slot's file.
    @State private var hasClassicSave: Bool = false
    /// 「经典 · 简单 · 1」: the game the button continues or starts; empty when there is none.
    @State private var line: String = ""
    /// The button has something to continue or start. False when every classic level is done.
    @State private var canPlay: Bool = true

    var body: some View {
        NavigationStack(path: hubPath) {
            root
                .navigationDestination(for: Route.self) { (route: Route) in
                    destination(route)
                }
        }
        .onAppear {
            retireBackgroundedBoard(phase: scenePhase)
            refresh()
            drain(phase: scenePhase)
            sessions.enterLaunchHubPage(app: app)
            if sessions.hubAppeared() {
                // S3 return probe: this is the hub the Learn window's 「游戏」 brought back.
                VisionLearnLaunch.writeReturnMarker()
            }
        }
        .onDisappear {
            sessions.hubDisappeared()
        }
        .onChange(of: app.path) { _, _ in
            refresh()
        }
        .onChange(of: app.recent) { _, _ in
            refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            retireBackgroundedBoard(phase: phase)
            refresh()
            drain(phase: phase)
        }
        .onChange(of: sessions.boardIsRequested) { _, _ in
            // A game route waits for a board: the window 「继续」 reached was on its way out and is now gone.
            drain(phase: scenePhase)
        }
        .onChange(of: sessions.queuedPlays) { _, _ in
            // The tap queued while the last board window was going away.
            drain(phase: scenePhase)
        }
        .task {
            await openBoardForLaunchRoute()
            await openLearnAtLaunch()
        }
    }

    /// The hub's part of the path, for its navigation stack (S1b).
    private var hubPath: Binding<[Route]> {
        return Binding<[Route]>(
            get: { VisionNavigation.hubPath(app.path) },
            set: { (value: [Route]) in sessions.setHubPath(value, app: app) })
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .infinite(let mode):
            if mode == GameMode.classic {
                VisionInfiniteView(onPlay: { (preset: Preset) in playInfinite(preset) })
            }
        case .levels, .game:
            EmptyView()
        }
    }

    private var root: some View {
        VStack(spacing: 28) {
            Text(S.appTitle)
                .font(.extraLargeTitle)
                .accessibilityIdentifier("vision_hub_title")
            Text(line)
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("vision_hub_next")
            Button {
                play()
            } label: {
                Text(hasClassicSave ? S.resume : S.start)
                    .font(.title2)
                    .padding(.horizontal, 36)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            // Not off while the board window of the last game is still going away: that tap is queued
            // (`VisionSessionStore.playFromHub`).
            .disabled(!canPlay)
            .accessibilityIdentifier("vision_hub_play")
            HStack(spacing: 16) {
                // S1b, §4.1: the Infinite picker (classic only, KT decision D-I1), a bordered 152 × 60 button.
                Button {
                    _ = sessions.openInfinitePicker(app: app)
                } label: {
                    Text(S.infinite)
                        .font(.title3)
                        .lineLimit(1)
                        .frame(width: 152, height: 60)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("vision_hub_infinite")
                // S3, §4.1: the Learn window (KT decision D-L1), always opened on its list.
                Button {
                    openLearn()
                } label: {
                    Text(S.tabLearn)
                        .font(.title3)
                        .lineLimit(1)
                        .frame(width: 152, height: 60)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("vision_hub_learn")
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A row of the picker: the store admits the stream from disk and appends at most one game route; the board
    /// opens for it in place of the hub. While the last board is going away the tap is only queued.
    private func playInfinite(_ preset: Preset) {
        guard sessions.playInfinite(preset, app: app) == VisionPickerResult.openPendingBoard else { return }
        openBoard()
        refresh()
    }

    /// The active hub's drain (S1b, §3.1.5): a pending board request first (it opens the route already waiting, and
    /// no other), then the queued tap, which the store hands out once and only while it still applies.
    private func drain(phase: ScenePhase) {
        guard phase == ScenePhase.active else { return }
        openRequestedBoard(phase: phase)
        guard let intent = sessions.takeQueuedIntent(app: app) else { return }
        switch intent.kind {
        case .hub:
            play()
        case .infinite(let preset):
            playInfinite(preset)
        }
    }

    /// 「继续」 / 「开始」: resume the classic level in the level slot, else start the next classic level
    /// (`VisionPlayPolicy.play`), then open the board for the game route on top. The policy leaves the path alone
    /// when a game route is already on top, so the board is opened from the resulting state, not from a path
    /// change. If no game route results, nothing opens.
    ///
    /// While the previous board window is still going away the tap is only queued, and this runs again when the
    /// store releases it (`queuedPlays`): opening the board at once would bring that window forward.
    private func play() {
        guard sessions.playFromHub(app) != nil else { return }
        openBoard()
        refresh()
    }

    /// The board request of the store (`VisionSessionStore.boardIsRequested`): 「继续」 reached a board window that
    /// was on its way out, and that window is now gone, so the game route on top has no window. The hub opens the
    /// board for it exactly as for a tap, in place of itself, and only the hub does. The request is taken only
    /// while this window is active (in the push flow the hub is back once the old board window is gone; in the
    /// fallback flow the board window reopened it), so it is tried on appearance, on a scene-phase change and
    /// when the request arrives; the store hands it out once.
    private func openRequestedBoard(phase: ScenePhase) {
        guard phase == ScenePhase.active, sessions.takeBoardRequest(app: app) else { return }
        openBoard()
        refresh()
    }

    /// Fallback flow only (`VisionSessionStore.retireBackgroundedBoard`): the system closed the board as the app's
    /// last window, which backgrounds it with no disappearance report, and then presented this hub. The game the
    /// board still held is saved, its route popped and its session ended, so the button reads 「继续」 and the
    /// player resumes through it (§4.4 rule 3). Does nothing for a board this hub just asked for.
    private func retireBackgroundedBoard(phase: ScenePhase) {
        guard phase == ScenePhase.active else { return }
        sessions.retireBackgroundedBoard(app: app)
    }

    /// Opens the board window in place of the hub (KT decision D4) when a game route is on top of the path. The
    /// board is a single `Window`: opening it while it is open only brings it to the front, so repeated calls
    /// (a double tap, the launch task and a tap) present one board.
    private func openBoard() {
        guard sessions.canOpenBoard, VisionNavigation.boardLaunch(app.path) != nil else { return }
        if sessions.options.opensBoardWithOpenWindow {
            // The plan's fallback for `pushWindow` (V4), behind the debug argument `-vision-window open`.
            openWindow(id: VisionScenes.board)
            dismissWindow(id: VisionScenes.hub)
        } else {
            pushWindow(id: VisionScenes.board)
        }
    }

    /// A fixture launch (`-uitest-fixture`) starts with a game route already on the path: the hub opens the board
    /// for it, once, shortly after its own window is up. Only the first hub window of the process looks: a hub
    /// that appears later with a game route on top (reopened to take a board request) opens the board through
    /// `openRequestedBoard`, and must not open it a second time from here.
    private func openBoardForLaunchRoute() async {
        guard !sessions.didOpenBoardAtLaunch else { return }
        sessions.didOpenBoardAtLaunch = true
        guard VisionNavigation.boardLaunch(app.path) != nil else { return }
        try? await Task.sleep(for: .milliseconds(600))
        openBoard()
    }

    /// 「教学」: the Learn stack goes back to its list, then the single Learn window opens or comes forward.
    private func openLearn() {
        VisionLearnLaunch.open(app) {
            openWindow(id: VisionScenes.learn)
        }
    }

    /// `-uitest-tab learn` (UI-test launches): the first hub appearance of the process opens the Learn window, once,
    /// shortly after its own window is up.
    private func openLearnAtLaunch() async {
        guard sessions.takeLearnAtLaunch(app: app) else { return }
        try? await Task.sleep(for: .milliseconds(600))
        openLearn()
    }

    private func refresh() {
        let action: VisionPlayAction = VisionPlayPolicy.action(for: app, storage: sessions.storage)
        let request: GenerationRequest? = VisionPlayPolicy.request(of: action, app: app)
        let saved: Bool = action == VisionPlayAction.resume || action == VisionPlayAction.keepOpen
        let playable: Bool = action != VisionPlayAction.nothing
        var text: String = ""
        if let shown = request {
            text = S.heroLine(shown)
        }
        if hasClassicSave != saved {
            hasClassicSave = saved
        }
        if canPlay != playable {
            canPlay = playable
        }
        if line != text {
            line = text
        }
    }
}
