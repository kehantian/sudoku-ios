import SwiftUI
import SudokuCore

/// The slice's minimal hub (PLAN-visionos §11): one glass window with a single 「继续」 / 「开始」 button that calls
/// the shared `AppModel.playMode(.classic)` (§7.2). No tabs yet. Existing strings only.
struct VisionHubView: View {
    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore
    @Environment(\.scenePhase) private var scenePhase: ScenePhase
    @Environment(\.pushWindow) private var pushWindow: PushWindowAction
    @Environment(\.openWindow) private var openWindow: OpenWindowAction
    @Environment(\.dismissWindow) private var dismissWindow: DismissWindowAction

    /// A classic game is in progress (the button reads 「继续」). Computed in actions, never in the body: finding
    /// the newest classic save reads slot files.
    @State private var hasClassicSave: Bool = false
    /// 「经典 · 简单 · 1」: the game the button continues or starts.
    @State private var line: String = ""

    var body: some View {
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
            .accessibilityIdentifier("vision_hub_play")
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            refresh()
        }
        .onChange(of: app.path) { _, _ in
            refresh()
        }
        .onChange(of: app.recent) { _, _ in
            refresh()
        }
        .onChange(of: scenePhase) { _, _ in
            refresh()
        }
        .task {
            await openBoardForLaunchRoute()
        }
    }

    /// 「继续」 / 「开始」: resume the newest classic game, else start the next classic level (`playMode`), then open
    /// the board for whatever game route is on top. `playMode` leaves the path alone when its game is already the
    /// open one, so the board is opened from the resulting state, not from a path change. If no game route results,
    /// nothing opens.
    private func play() {
        app.playMode(GameMode.classic)
        openBoard()
        refresh()
    }

    /// Opens the board window in place of the hub (KT decision D4) when a game route is on top of the path.
    private func openBoard() {
        guard VisionNavigation.boardLaunch(app.path) != nil else { return }
        if sessions.options.opensBoardWithOpenWindow {
            // The plan's fallback for `pushWindow` (V4), behind the debug argument `-vision-window open`.
            openWindow(id: VisionScenes.board)
            dismissWindow(id: VisionScenes.hub)
        } else {
            pushWindow(id: VisionScenes.board)
        }
    }

    /// A fixture launch (`-uitest-fixture`) starts with a game route already on the path: the hub opens the board
    /// for it, once, shortly after its own window is up.
    private func openBoardForLaunchRoute() async {
        guard !sessions.didOpenBoardAtLaunch, VisionNavigation.boardLaunch(app.path) != nil else { return }
        sessions.didOpenBoardAtLaunch = true
        try? await Task.sleep(for: .milliseconds(600))
        openBoard()
    }

    private func refresh() {
        var request: GenerationRequest? = nil
        if let slot = app.newestSlot(mode: GameMode.classic) {
            request = app.loadSave(slot)?.request
        }
        let saved: Bool = request != nil
        let text: String = S.heroLine(request ?? app.heroStartRequest())
        if hasClassicSave != saved {
            hasClassicSave = saved
        }
        if line != text {
            line = text
        }
    }
}
