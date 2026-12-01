import SwiftUI
import SudokuCore

/// "恭喜完成" (PLAN-v2 §4.2): bouncing seal, title, time (accent + star when a new best), three tinted stat chips
/// (difficulty·level or, for infinite games, the streak / hints / mistakes), next level (next puzzle, play again)
/// and back. Values come from `model.summary`, computed once at completion.
struct CompletionSheet: View {
    let model: GameModel

    @Environment(AppModel.self) private var app
    /// Changed once on appear so the seal bounces once.
    @State private var sealBounce: Int = 0

    /// Layout budget (17e, `.medium` ≈ 427 pt): 20 + seal 40 + 6 + title 28 + time 62 + 16 + chips 72 + 20
    /// + buttons 2 × 48 + 12 + 16 ≈ 388 pt (scratch/v2/b7/completion_budget.py, IMPL v2-b7).
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                seal
                Text(S.completedTitle)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("completion_title")
                    .padding(.top, 6)
                timeRow
                stats
                    .padding(.top, 16)
                buttons
                    .padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear {
            sealBounce += 1
        }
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

    private var isNewBestTime: Bool {
        return model.summary?.isNewBestTime ?? false
    }

    private var seal: some View {
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: 40, weight: .regular))
            .foregroundStyle(Color.accentColor)
            .symbolEffect(.bounce, value: sealBounce)
            .accessibilityHidden(true)
    }

    /// 52-pt rounded monospaced time; accent with a star when it is a new best time (`completion_time`).
    private var timeRow: some View {
        let best: Bool = isNewBestTime
        return HStack(alignment: .center, spacing: 8) {
            Text(verbatim: TimeFormat.clock(seconds))
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if best {
                Image(systemName: "star.fill")
                    .font(.title2)
            }
        }
        .foregroundStyle(best ? Color.accentColor : Color.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.time + " " + TimeFormat.clock(seconds))
        .accessibilityIdentifier("completion_time")
    }

    /// Three equal chips. Mistakes are shown in both 错误提示 modes (post-game, PLAN-v2 §6).
    private var stats: some View {
        HStack(spacing: 12) {
            firstChip
            chip(icon: "lightbulb", tint: Color.secondary, text: String(hints),
                 accessibility: S.hintsUsed + " " + String(hints))
            chip(icon: "xmark", tint: Color.secondary, text: String(mistakes),
                 accessibility: S.mistakes + " " + String(mistakes))
        }
    }

    /// Infinite games: the streak after this puzzle (`completion_streak`); otherwise difficulty · level.
    @ViewBuilder
    private var firstChip: some View {
        if let streak = model.summary?.streak {
            chip(icon: streakIcon, tint: streakTint(streak), text: String(streak),
                 accessibility: S.streak + " " + String(streak))
                .accessibilityIdentifier("completion_streak")
        } else {
            chip(icon: "square.grid.3x3", tint: Color.secondary, text: S.gameTitle(model.request),
                 accessibility: S.gameTitle(model.request))
        }
    }

    /// Filled flame for a new best streak.
    private var streakIcon: String {
        let isBest: Bool = model.summary?.isNewBestStreak ?? false
        return isBest ? "flame.fill" : "flame"
    }

    /// Accent while the streak runs; secondary ("broken") at 0, e.g. after a hint.
    private func streakTint(_ streak: Int) -> Color {
        return streak > 0 ? Color.accentColor : Color.secondary
    }

    /// Chip: icon over value on a tinted fill (not glass: no glass on the sheet's glass), one accessibility element.
    private func chip(icon: String, tint: Color, text: String, accessibility: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(verbatim: text)
                .font(.headline.monospacedDigit())
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.06))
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
