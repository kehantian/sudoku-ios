import SwiftUI
import UIKit
import SudokuCore

@main
@MainActor
struct SudokuApp: App {
    @State private var app: AppModel

    init() {
        let config = UITestConfig.fromProcess()
        if config.isUITest {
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

    private var playStack: some View {
        NavigationStack(path: $app.path) {
            HomeView()
                .navigationDestination(for: Route.self) { (route: Route) in
                    RouteView(route: route)
                }
        }
    }

    /// 「教学」: the lesson list; a lesson is pushed as a `LessonLink` and hides the tab bar like `RouteView` does
    /// (PLAN-e4 §3.2; fallback F1 `.toolbar(.hidden, for: .tabBar)`).
    private var learnStack: some View {
        NavigationStack(path: $app.learnPath) {
            LearnListView()
                .navigationDestination(for: LessonLink.self) { (link: LessonLink) in
                    LessonView(link: link)
                        .toolbarVisibility(.hidden, for: .tabBar)
                }
        }
    }
}

/// Destination for a navigation value. Every pushed screen hides the tab bar (PLAN-tabbar D3, §3), so the level
/// list, the infinite picker and the game keep their v0.2 layout. Fallback F1: `.toolbar(.hidden, for: .tabBar)`.
struct RouteView: View {
    let route: Route

    var body: some View {
        destination
            .toolbarVisibility(.hidden, for: .tabBar)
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
