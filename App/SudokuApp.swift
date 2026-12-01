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

/// Root navigation stack: home → level grid / infinite picker → game.
struct RootView: View {
    @Bindable var app: AppModel

    var body: some View {
        NavigationStack(path: $app.path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    RouteView(route: route)
                }
        }
    }
}

/// Destination for a navigation value.
struct RouteView: View {
    let route: Route

    var body: some View {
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
