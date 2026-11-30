import SwiftUI
import SudokuCore

/// Game screen: loads (generates / resumes / fixture) the game, then shows board + controls.
struct GameView: View {
    let launch: GameLaunch

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: GameModel? = nil

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PageBackground() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .task {
                await load()
            }
            .onDisappear {
                model?.pause()
            }
            .onChange(of: scenePhase) { _, phase in
                handleScenePhase(phase)
            }
    }

    @ViewBuilder
    private var content: some View {
        if let model = model {
            GameContent(model: model)
        } else {
            GeneratingPlaceholder()
        }
    }

    private var title: String {
        if let model = model {
            return model.title
        }
        switch launch {
        case .generate(let request):
            return S.gameTitle(request)
        case .resume:
            if let request = app.savedRequest {
                return S.gameTitle(request)
            }
            return ""
        case .fixture:
            return ""
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        guard let model = model else { return }
        if phase == ScenePhase.active {
            model.resume()
        } else {
            model.pause()
        }
    }

    private func startClockIfActive(_ game: GameModel) {
        if scenePhase == ScenePhase.active {
            game.resume()
        }
    }

    private func load() async {
        if model != nil { return }
        switch launch {
        case .generate(let request):
            let generated: GeneratedPuzzle? = await GameLoader.generate(request)
            guard let result = generated, model == nil else { return }
            let game = GameModel.fromGenerated(result, app: app)
            model = game
            game.didStart()
            startClockIfActive(game)
        case .resume:
            guard let save = app.savedGame else {
                app.leaveGame()
                return
            }
            let game = GameModel.fromSave(save, app: app)
            model = game
            startClockIfActive(game)
        case .fixture(let name):
            let game = UITestFixtures.model(named: name, app: app) ?? UITestFixtures.classicProgress(app: app)
            model = game
        }
    }
}

/// Board, action bar and number pad laid out for the available size; toolbar timer + menu; completion sheet.
struct GameContent: View {
    @Bindable var model: GameModel

    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { geo in
            let metrics = GameMetrics(size: geo.size)
            layout(metrics)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                TimerLabel(model: model)
            }
            ToolbarItem(placement: .topBarTrailing) {
                menu
            }
        }
        .sheet(isPresented: $model.showsCompletion) {
            completionSheet
        }
    }

    @ViewBuilder
    private func layout(_ metrics: GameMetrics) -> some View {
        let highlight: Bool = app.settings.highlightErrors
        if metrics.isWide {
            HStack(spacing: metrics.columnGap) {
                BoardView(model: model, boardSide: metrics.boardSide, highlightErrors: highlight)
                VStack(spacing: 20) {
                    ActionBar(model: model, columns: 2, height: metrics.actionHeight, spacing: 10)
                    NumberPad(model: model, columns: 3, buttonWidth: metrics.padButtonWidth,
                              buttonHeight: metrics.padButtonHeight, spacing: metrics.padSpacing)
                }
                .frame(width: metrics.controlsWidth)
            }
        } else {
            VStack(spacing: metrics.stackSpacing) {
                BoardView(model: model, boardSide: metrics.boardSide, highlightErrors: highlight)
                ActionBar(model: model, columns: 4, height: metrics.actionHeight, spacing: 10)
                    .frame(width: metrics.controlsWidth)
                NumberPad(model: model, columns: 9, buttonWidth: metrics.padButtonWidth,
                          buttonHeight: metrics.padButtonHeight, spacing: metrics.padSpacing)
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { app.settings.highlightErrors },
            set: { value in app.settings.setHighlightErrors(value) }
        )
    }

    private var menu: some View {
        Menu {
            Toggle(isOn: errorBinding) {
                Label(S.errorHighlight, systemImage: "exclamationmark.triangle")
            }
            Button(role: .destructive) {
                model.restart()
            } label: {
                Label(S.restart, systemImage: "arrow.counterclockwise")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel(S.more)
        .accessibilityIdentifier("game_menu")
    }

    private var completionSheet: some View {
        CompletionSheet(model: model)
            .environment(app)
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled()
    }
}

/// mm:ss clock in the toolbar, refreshed once per second.
struct TimerLabel: View {
    let model: GameModel
    /// Fixed tick phase, so re-evaluating `body` (taps, digit entry) does not restart the schedule.
    @State private var anchor: Date = Date()

    var body: some View {
        TimelineView(.periodic(from: anchor, by: 1.0)) { context in
            Text(verbatim: TimeFormat.clock(model.elapsed(at: context.date)))
                .font(.body.monospacedDigit())
        }
        .accessibilityIdentifier("game_timer")
    }
}

/// Empty board + glass "生成中" capsule while the puzzle is generated.
struct GeneratingPlaceholder: View {
    var body: some View {
        GeometryReader { geo in
            let metrics = GameMetrics(size: geo.size)
            ZStack {
                BoardPlaceholder(boardSide: metrics.boardSide)
                GeneratingOverlay()
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Size-driven layout numbers (PLAN 3.3): tall = board above controls, wide = board left, controls right.
struct GameMetrics {
    let isWide: Bool
    let boardSide: CGFloat
    let controlsWidth: CGFloat
    let padButtonWidth: CGFloat
    let padButtonHeight: CGFloat
    let padSpacing: CGFloat
    let actionHeight: CGFloat
    let stackSpacing: CGFloat
    let columnGap: CGFloat

    init(size: CGSize) {
        let width: CGFloat = max(size.width, 1)
        let height: CGFloat = max(size.height, 1)
        let wide: Bool = width > height * 1.1
        isWide = wide
        stackSpacing = 16
        columnGap = 32
        if wide {
            let pad: CGFloat = 24
            let rawSide: CGFloat = min(height - 2 * pad, width * 0.6, 760)
            let side: CGFloat = GameMetrics.snap(max(rawSide, 120))
            let column: CGFloat = max(150, min(width - side - 32 - 2 * pad, 360))
            let spacing: CGFloat = 10
            let button: CGFloat = min((column - 2 * spacing) / 3, 96)
            boardSide = side
            controlsWidth = column
            padSpacing = spacing
            padButtonWidth = button
            padButtonHeight = button
            actionHeight = min(64, max(48, button * 0.6))
        } else {
            let pad: CGFloat = width >= 700 ? 24 : 12
            let action: CGFloat = 52
            let padGuess: CGFloat = 64
            let rawSide: CGFloat = min(width - 2 * pad, height - action - padGuess - 3 * 16, 720)
            let side: CGFloat = GameMetrics.snap(max(rawSide, 120))
            let spacing: CGFloat = 6
            let buttonWidth: CGFloat = max(20, (side - 8 * spacing) / 9)
            boardSide = side
            controlsWidth = side
            padSpacing = spacing
            padButtonWidth = buttonWidth
            padButtonHeight = min(buttonWidth * 1.45, 64)
            actionHeight = action
        }
    }

    /// Board side rounded down so that one cell is a multiple of half a point.
    static func snap(_ side: CGFloat) -> CGFloat {
        return floor(side / 9 * 2) / 2 * 9
    }
}
