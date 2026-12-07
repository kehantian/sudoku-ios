import SwiftUI
import SudokuCore

/// The slice's minimal hub (PLAN-visionos §11): one glass window with a single 「继续」 / 「开始」 button. What it
/// continues or starts is decided by `VisionPlayPolicy` (classic levels only; the shared `playMode(.classic)` would
/// also reach infinite play, which the slice excludes). No tabs yet. Existing strings only.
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
        .onChange(of: sessions.queuedPlays) { _, _ in
            // The tap queued while the last board window was going away.
            play()
        }
        .task {
            await openBoardForLaunchRoute()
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
    /// for it, once, shortly after its own window is up.
    private func openBoardForLaunchRoute() async {
        guard !sessions.didOpenBoardAtLaunch, VisionNavigation.boardLaunch(app.path) != nil else { return }
        sessions.didOpenBoardAtLaunch = true
        try? await Task.sleep(for: .milliseconds(600))
        openBoard()
    }

    private func refresh() {
        let action: VisionPlayAction = VisionPlayPolicy.action(for: app)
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
