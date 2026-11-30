import SwiftUI
import SudokuCore

/// Batch-6 placeholder: generates the puzzle off the main thread behind the glass progress capsule.
/// The full game screen arrives in batch 7.
struct GameView: View {
    let launch: GameLaunch

    @Environment(AppModel.self) private var app
    @State private var puzzle: Puzzle? = nil

    var body: some View {
        ZStack {
            PageBackground()
            if puzzle == nil {
                GeneratingOverlay()
            } else {
                Text(S.appTitle)
                    .font(.title)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    private func load() async {
        if puzzle != nil { return }
        switch launch {
        case .generate(let request):
            if let generated = await GameLoader.generate(request) {
                puzzle = generated.puzzle
            }
        case .resume:
            puzzle = app.savedGame?.state.puzzle
        case .fixture:
            puzzle = SamplePuzzles.classicFixture
        }
    }
}
