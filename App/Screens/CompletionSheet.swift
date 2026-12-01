import SwiftUI
import SudokuCore

/// "恭喜完成": time, difficulty·level / hints / mistakes, next level (or play again) and back.
struct CompletionSheet: View {
    let model: GameModel

    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text(S.completedTitle)
                    .font(.title.weight(.bold))
                    .accessibilityIdentifier("completion_title")
                Text(verbatim: TimeFormat.clock(model.finalSeconds))
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel(S.time + " " + TimeFormat.clock(model.finalSeconds))
                stats
                buttons
            }
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 16)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var stats: some View {
        HStack(spacing: 28) {
            stat(icon: "square.grid.3x3", text: S.gameTitle(model.request),
                 accessibility: S.gameTitle(model.request))
            stat(icon: "lightbulb", text: String(model.state.hintsUsed),
                 accessibility: S.hintsUsed + " " + String(model.state.hintsUsed))
            stat(icon: "xmark", text: String(model.state.mistakes),
                 accessibility: S.mistakes + " " + String(model.state.mistakes))
        }
    }

    private func stat(icon: String, text: String, accessibility: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title2.weight(.regular))
                .foregroundStyle(.secondary)
            Text(verbatim: text)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }

    private var hasNext: Bool {
        switch model.request.source {
        case .level(let n):
            return n < LevelCatalog.levelCount
        case .random:
            return true
        case .infinite:
            return true
        }
    }

    private var nextTitle: String {
        switch model.request.source {
        case .level:
            return S.nextLevel
        case .random:
            return S.playAgain
        case .infinite:
            return S.nextPuzzle
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            if hasNext {
                Button {
                    goNext()
                } label: {
                    Text(nextTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .primaryGlassButton()
                .accessibilityIdentifier("completion_next")
            }
            Button {
                goBack()
            } label: {
                Text(S.back)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .secondaryGlassButton()
            .accessibilityIdentifier("completion_back")
        }
        .padding(.top, 4)
    }

    private func goNext() {
        let request = model.request
        model.showsCompletion = false
        app.playNext(after: request)
    }

    private func goBack() {
        model.showsCompletion = false
        app.leaveGame()
    }
}
