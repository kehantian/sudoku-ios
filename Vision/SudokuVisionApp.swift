import SwiftUI
import SudokuCore

/// The visionOS app (PLAN-visionos). The first slice ("One playable board", §11): a minimal hub window and the
/// layered board in its own plain-style window, both reading one `AppModel` (§4.4).
@main
@MainActor
struct SudokuVisionApp: App {
    @State private var app: AppModel
    @State private var sessions: VisionSessionStore
    @State private var tuning: VisionTuning

    init() {
        // §7.4 and S1a: the store is preflighted before the shared model opens it (live saves preserved, holds
        // reconciled), the mode is pinned to classic, and the session store gets the guard of the prepared store
        // (`VisionStorage.makeLaunch`): every persistent attach, write and outcome goes through it.
        let launch: VisionLaunch = VisionStorage.makeLaunch()
        _app = State(initialValue: launch.app)
        _sessions = State(initialValue: VisionSessionStore(options: VisionLaunchOptions.fromProcess(),
                                                           storage: launch.storage))
        _tuning = State(initialValue: VisionTuning())
    }

    var body: some Scene {
        // The hub (§4.4): a standard glass window. It is the first scene, so it is what a launch shows.
        //
        // S3 (learn-infinite plan §3.2.4): a singleton `Window`, no longer a `WindowGroup`, so that an explicit open
        // (the Learn window's 「游戏」, the fallback board flow) brings the one hub forward instead of adding a second.
        // The title is never shown; it is the app's existing name.
        Window(S.appTitle, id: VisionScenes.hub) {
            VisionHubView()
                .environment(app)
                .environment(sessions)
        }
        .defaultSize(width: VisionScenes.hubWidth, height: VisionScenes.hubHeight)

        // The board (§4.1, KT decision D3): a plain-style window, no glass panel behind its content. Only the hub
        // opens it, in place of itself (KT decision D4). Its restoration is disabled (§4.4 rule 2): launches are
        // never persisted, so a restored board would have nothing to show.
        //
        // It is a `Window` (visionOS 26.0), not a `WindowGroup`: one board exists at a time (§4.4). Opening or
        // pushing a `Window` that is already open only orders it to the front, so a repeated open cannot create a
        // second board. The title is never shown by a plain window; it is the app's existing name.
        //
        // V9 fallback: the window is a fixed square. Its content has a fixed size (`VisionBoardScene`) and
        // `.contentSize` makes that both the minimum and the maximum, so the slab and the ornaments keep their
        // geometry.
        Window(S.appTitle, id: VisionScenes.board) {
            VisionBoardScene()
                .environment(app)
                .environment(sessions)
                .environment(tuning)
        }
        .windowStyle(.plain)
        .defaultSize(width: VisionMetrics.standard.sceneSide, height: VisionMetrics.standard.sceneSide)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        // The system never presents the board by itself (visionOS 26.0): when the board was the last window and
        // the system closed it, it is only backgrounded, and opening the app again must show the hub, whose
        // 「继续」 resumes the save (§4.4 rule 3; `VisionSessionStore.retireBackgroundedBoard`).
        .defaultLaunchBehavior(.suppressed)

        // The Learn window (S3, learn-infinite plan §3.2.4, §4.3, KT decision D-L1): a standard glass window, one
        // instance, opened from the hub's 「教学」 (always on its list). One two-column layout from its content minimum
        // of 960 × 740 (`VisionLearnWindow`), so it may grow but never shrink below it. Like the board it is never
        // restored and never presented by the system on its own: a launch shows the hub, and the Learn window's
        // 「游戏」 brings the hub back while Learn stays open.
        Window(S.tabLearn, id: VisionScenes.learn) {
            VisionLearnWindow()
                .environment(app)
                .environment(sessions)
        }
        .defaultSize(width: VisionLearnWindow.defaultWidth, height: VisionLearnWindow.defaultHeight)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
    }
}

/// Scene identifiers and the hub's default size.
enum VisionScenes {
    static let hub: String = "hub"
    static let board: String = "board"
    /// S3: the Learn window.
    static let learn: String = "learn"
    static let hubWidth: CGFloat = 640
    static let hubHeight: CGFloat = 480
}

/// Phase 0 constants, kept for `VisionProbeTests`, and the hermetic storage rule used while the app only hosts
/// unit tests (`VisionStorage.launchConfig`).
enum VisionProbe {
    /// Default scene side and slab side in points (§4.2).
    static let sceneSide: CGFloat = VisionMetrics.standard.sceneSide
    static let slabSide: CGFloat = VisionMetrics.standard.slabSide

    /// `isUITest` gives the model a fresh temporary directory (`FileStore.temporary()`), whatever the launch
    /// arguments are.
    static func hermeticConfig() -> UITestConfig {
        var config: UITestConfig = UITestConfig.fromProcess()
        config.isUITest = true
        return config
    }
}
