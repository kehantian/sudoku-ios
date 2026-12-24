import SwiftUI
import UIKit
import SudokuCore

@main
@MainActor
struct SudokuApp: App {
    /// Installs the scene delegate that receives the home-screen quick actions (APP-14, `AppDelegate.swift`).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate: AppDelegate
    @State private var app: AppModel

    init() {
        let config = UITestConfig.fromProcess()
        if config.isUITest && !config.animationsOn {
            UIView.setAnimationsEnabled(false)
        }
        _app = State(initialValue: AppModel(config: config))
    }

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .environment(app)
                .preferredColorScheme(app.config.colorScheme ?? app.settings.colorScheme)
        }
    }
}

/// Root tab view (PLAN-tabbar §1.3, PLAN-e4 §3.1): 「游戏」 (home → level grid / infinite picker → game on
/// `app.path`), 「记录」, 「教学」 (on `app.learnPath`) and 「更多」, each in its own NavigationStack. System Liquid Glass
/// tab bar; iPad uses the system placement.
struct RootView: View {
    @Bindable var app: AppModel

    @Environment(\.scenePhase) private var scenePhase
    /// The zoom transitions of the 「游戏」 stack and its sheets (`ZoomSource`).
    @Namespace private var zoomSpace

    var body: some View {
        tabs
            .onChange(of: QuickActionCatalog.signature(app.recent), initial: true) { _, _ in
                QuickActionCatalog.publish(recent: app.recent)
            }
            .onChange(of: scenePhase) { _, phase in
                // Apple's recommended moment to refresh dynamic quick actions.
                if phase == ScenePhase.background {
                    QuickActionCatalog.publish(recent: app.recent)
                }
                // Sync plan B4: the scene became active again.
                if phase == ScenePhase.active {
                    app.requestSync(SyncTrigger.sceneActive)
                }
            }
            .task {
                // Sync plan B4: launch, after the first frame (a task starts once the view is on screen).
                app.requestSync(SyncTrigger.launch)
            }
            .onChange(of: QuickActionInbox.shared.pending, initial: true) { _, action in
                // `initial` covers the cold launch, where the scene delegate fills the inbox before the first frame.
                performQuickAction(action)
            }
    }

    /// Home-screen quick actions (APP-14, PLAN-shortcuts §2): the items follow `app.recent`; an action handed over by
    /// the scene delegate is performed once and cleared.
    private func performQuickAction(_ action: QuickAction?) {
        guard let action = action else { return }
        QuickActionInbox.shared.pending = nil
        app.perform(action)
    }

    private var tabs: some View {
        TabView(selection: $app.selectedTab) {
            Tab(S.tabPlay, systemImage: "square.grid.3x3", value: AppTab.play) {
                playStack
            }
            .accessibilityIdentifier("tab_play", isEnabled: true)
            Tab(S.tabHistory, systemImage: "clock", value: AppTab.history) {
                NavigationStack {
                    HistoryView()
                }
            }
            .accessibilityIdentifier("tab_history", isEnabled: true)
            Tab(S.tabLearn, systemImage: "book", value: AppTab.learn) {
                learnStack
            }
            .accessibilityIdentifier("tab_learn", isEnabled: true)
            Tab(S.more, systemImage: "ellipsis.circle", value: AppTab.more) {
                NavigationStack {
                    MoreView()
                }
            }
            .accessibilityIdentifier("tab_more", isEnabled: true)
        }
        .tabViewStyle(.tabBarOnly)
    }

    /// 「游戏」. Tab-bar visibility is driven by the stack path on the stack itself, the one source of truth (APP-11,
    /// PLAN-app11 §2.5): visible exactly when `app.path` is empty (home), hidden on every pushed screen (PLAN-tabbar D3:
    /// level list, infinite picker, game). The bar therefore comes back in the same update that empties the path,
    /// instead of late after a destination-only `.hidden` goes away (the late bar and the home relayout on pop).
    /// A cancelled interactive swipe-back never empties the path, and a pop from the game to the level list leaves
    /// one route, so the bar stays hidden in both cases. `-uitest-fixture` pre-populates the path, so a fixture
    /// launch starts hidden.
    private var playStack: some View {
        NavigationStack(path: $app.path) {
            HomeView()
                .navPopProbeSensor(enabled: app.config.navProbe, isEmpty: app.path.isEmpty)
                .navigationDestination(for: Route.self) { (route: Route) in
                    RouteView(route: route)
                }
        }
        .environment(\.zoomNamespace, ZoomMotion.isOn(app.config) ? zoomSpace : nil)
        .navPopProbeLabel(enabled: app.config.navProbe, identifier: "uitest_nav_probe_play")
        .languageProbe(enabled: app.config.languageProbe)
        .toolbarVisibility(app.path.isEmpty ? Visibility.visible : Visibility.hidden, for: .tabBar)
    }

    /// 「教学」: the lesson list; a lesson is pushed as a `LessonLink`. Same path-driven tab-bar visibility as
    /// `playStack` (bar hidden on a lesson, PLAN-e4 §3.2).
    private var learnStack: some View {
        NavigationStack(path: $app.learnPath) {
            LearnListView()
                .navPopProbeSensor(enabled: app.config.navProbe, isEmpty: app.learnPath.isEmpty)
                .navigationDestination(for: LessonLink.self) { (link: LessonLink) in
                    LessonView(link: link)
                }
        }
        .navPopProbeLabel(enabled: app.config.navProbe, identifier: "uitest_nav_probe_learn")
        .toolbarVisibility(app.learnPath.isEmpty ? Visibility.visible : Visibility.hidden, for: .tabBar)
    }
}

/// Destination for a navigation value. The tab bar is hidden on every pushed screen (PLAN-tabbar D3, §3), so the
/// level list, the infinite picker and the game keep their v0.2 layout; the hide is declared on the stack from the
/// path (`RootView.playStack`, APP-11), not here.
struct RouteView: View {
    let route: Route

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        destination
    }

    @ViewBuilder
    private var destination: some View {
        switch route {
        case .levels(let mode, let preset):
            LevelGridView(mode: mode, preset: preset)
        case .infinite(let mode):
            InfiniteView(mode: mode)
        case .game(let launch):
            GameScreen(launch: launch, opener: reduceMotion ? nil : app.gameOpener)
        }
    }
}

/// The game screen of a route: it grows out of the card or tile it was opened from (`ZoomSource`), else it slides.
///
/// A replaced game route (下一关, 跳过) always gets a fresh `GameView` (and model), never the finished one's state.
/// Whether the stack then pushes a new screen or exchanges the game inside this one is up to the system. For the second
/// case the two games cross-fade when the victory screen asks for it (`VictoryExit`); any other exchange is at once, as
/// before.
struct GameScreen: View {
    let launch: GameLaunch
    /// How the game was opened, read once: the transition must not change while the screen is there.
    @State private var opener: GameOpener?

    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(launch: GameLaunch, opener: GameOpener?) {
        self.launch = launch
        _opener = State(initialValue: opener)
    }

    var body: some View {
        let source: ZoomSource? = ZoomSource.game(launch, openedFrom: opener)
        let motion: Bool = BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config)
        ZStack {
            GameView(launch: launch)
                .id(launch)
                .transition(VictoryExit.transition(motion))
        }
        .background {
            // The ground colour of the page, so the window does not show through two half-transparent games.
            MeshPalette.color(MeshPalette.base(dark: colorScheme == ColorScheme.dark))
                .ignoresSafeArea()
            if source != nil {
                ZoomGestureGuard()
                    .allowsHitTesting(false)
            }
        }
        .zoomDestination(source)
    }
}
