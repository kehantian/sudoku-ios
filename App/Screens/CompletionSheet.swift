import SwiftUI
import SudokuCore

/// "恭喜完成": time, difficulty·level (infinite: streak) / hints / mistakes, next level (next puzzle, play again)
/// and back. Values come from `model.summary`, computed once at completion.
struct CompletionSheet: View {
    let model: GameModel

    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text(S.completedTitle)
                    .font(.title.weight(.bold))
                    .accessibilityIdentifier("completion_title")
                Text(verbatim: TimeFormat.clock(seconds))
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel(S.time + " " + TimeFormat.clock(seconds))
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

    private var seconds: Int {
        return model.summary?.seconds ?? model.finalSeconds
    }

    private var hints: Int {
        return model.summary?.hints ?? model.state.hintsUsed
    }

    private var mistakes: Int {
        return model.summary?.mistakes ?? model.state.mistakes
    }

    /// Mistakes are shown in both 错误提示 modes (post-game, PLAN-v2 §6).
    private var stats: some View {
        HStack(spacing: 28) {
            firstStat
            stat(icon: "lightbulb", text: String(hints),
                 accessibility: S.hintsUsed + " " + String(hints))
            stat(icon: "xmark", text: String(mistakes),
                 accessibility: S.mistakes + " " + String(mistakes))
        }
    }

    /// Filled flame for a new best streak (restyled in B7).
    private var streakIcon: String {
        let isBest: Bool = model.summary?.isNewBestStreak ?? false
        return isBest ? "flame.fill" : "flame"
    }

    /// Infinite games: the streak after this puzzle (`completion_streak`); otherwise difficulty · level.
    @ViewBuilder
    private var firstStat: some View {
        if let streak = model.summary?.streak {
            stat(icon: streakIcon, text: String(streak),
                 accessibility: S.streak + " " + String(streak))
                .accessibilityIdentifier("completion_streak")
        } else {
            stat(icon: "square.grid.3x3", text: S.gameTitle(model.request),
                 accessibility: S.gameTitle(model.request))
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
