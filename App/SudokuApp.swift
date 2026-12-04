import SwiftUI
import UIKit
import SudokuCore

@main
@MainActor
struct SudokuApp: App {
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

    var body: some View {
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
            // A replaced game route always gets a fresh GameView (and model), never the finished one's state.
            GameView(launch: launch)
                .id(launch)
        }
    }
}
