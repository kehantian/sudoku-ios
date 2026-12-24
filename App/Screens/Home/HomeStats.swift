import SwiftUI

/// Stats strip (PLAN-v2 §2.1), the first row of 「记录」 since tab T5 (PLAN-tabbar §2.3; `stats_strip`, `stat_*`):
/// total solved, highest current streak, best streak ever. Icons and numbers
/// only; each segment is its own accessibility element with a Chinese label. F1: every segment carries its own
/// glass surface and the three are joined into one glass bar (`glassUnion`) inside one `GlassGroup`. Icon colours by
/// meaning (`Theme`, polish P3): solved accent, streak orange, best gold; a zero is grey.
struct HomeStats: View {
    let solved: Int
    let streak: Int
    let best: Int
    let height: CGFloat
    let large: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var statsNamespace

    init(solved: Int, streak: Int, best: Int, height: CGFloat, large: Bool) {
        self.solved = solved
        self.streak = streak
        self.best = best
        self.height = height
        self.large = large
    }

    private var cornerRadius: CGFloat {
        return min(20, height * 0.32)
    }

    var body: some View {
        let dark: Bool = colorScheme == ColorScheme.dark
        GlassGroup(spacing: 0) {
            HStack(spacing: 0) {
                segment(icon: "checkmark.circle", tint: Theme.solvedTint(solved), value: solved,
                        label: S.solvedCount(solved), identifier: "stat_solved", divider: true)
                segment(icon: "flame", tint: Theme.streakTint(streak, dark: dark), value: streak,
                        label: S.streakCount(streak), identifier: "stat_streak", divider: true)
                segment(icon: "trophy", tint: Theme.awardTint(best, dark: dark), value: best,
                        label: S.bestStreakCount(best), identifier: "stat_best", divider: false)
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats_strip")
    }

    private func segment(icon: String, tint: Color, value: Int, label: String, identifier: String,
                         divider: Bool) -> some View {
        let lineHeight: CGFloat = height * 0.4
        return HStack(spacing: large ? 10 : 6) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(verbatim: String(value))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
                .contentTransition(.numericText())
        }
        .font(large ? Font.title2.weight(.semibold) : Font.headline)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .trailing) {
            if divider {
                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 1, height: lineHeight)
            }
        }
        .glassSurface(cornerRadius: cornerRadius)
        .glassUnion("stats", in: statsNamespace)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
