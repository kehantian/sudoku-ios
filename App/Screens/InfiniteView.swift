import SwiftUI
import SudokuCore

/// Infinite picker of one mode (PLAN-v2 §3.1): four preset streams and the custom bucket, each with completed,
/// current streak and best streak. A preset row starts (or resumes) its stream; the custom row opens the
/// custom sheet. Plain stacks inside a ScrollView (no lazy containers).
struct InfiniteView: View {
    let mode: GameMode

    @Environment(AppModel.self) private var app
    @State private var showsCustom: Bool = false

    private static let rowSpacing: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let regular: Bool = geo.size.width >= 700
            let rowHeight: CGFloat = regular ? min(max(geo.size.height * 0.085, 96), 120)
                                             : min(max(geo.size.height * 0.11, 72), 96)
            // iPad: the same column as home (B7 polish; was min(W - 96, 640)).
            let contentWidth: CGFloat = regular ? Theme.regularColumnWidth(geo.size.width)
                                                : max(0, geo.size.width - 40)
            let listHeight: CGFloat = rowHeight * 5 + InfiniteView.rowSpacing * 4
            let topInset: CGFloat = regular ? max(16, (geo.size.height - listHeight) / 2) : 16
            ScrollView {
                rows(rowHeight: rowHeight, large: regular)
                    .frame(width: contentWidth)
                    .padding(.top, topInset)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { PageBackground(mode: mode, style: BackgroundStyle.list) }
        .navigationTitle(S.infiniteTitle(mode))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsCustom) {
            customSheet
        }
        .onChange(of: app.quickActionToken) { _, _ in
            // A home-screen quick action (APP-14) closes the 自定义 sheet, as on home (the 教学 action keeps this stack).
            showsCustom = false
        }
    }

    private var customSheet: some View {
        CustomDifficultySheet(mode: mode,
                              classic: app.settings.classicCustom,
                              killer: app.settings.killerCustom,
                              minefield: app.settings.minefieldCustom)
            .environment(app)
            .presentationDetents([.medium, .large])
    }

    private func rows(rowHeight: CGFloat, large: Bool) -> some View {
        GlassGroup(spacing: InfiniteView.rowSpacing) {
            VStack(spacing: InfiniteView.rowSpacing) {
                presetRow(Preset.easy, height: rowHeight, large: large)
                presetRow(Preset.medium, height: rowHeight, large: large)
                presetRow(Preset.hard, height: rowHeight, large: large)
                presetRow(Preset.expert, height: rowHeight, large: large)
                customRow(height: rowHeight, large: large)
            }
        }
    }

    private func presetRow(_ preset: Preset, height: CGFloat, large: Bool) -> some View {
        let difficulty = Difficulty.preset(preset)
        let stats: InfiniteStats = app.infinite.stats(mode: mode, difficulty: difficulty)
        let inProgress: Bool = app.hasSave(mode: mode, difficulty: difficulty)
        let trailing: InfiniteRowContent.Trailing = inProgress ? InfiniteRowContent.Trailing.resume
                                                               : InfiniteRowContent.Trailing.play
        return Button {
            app.startInfinite(mode: mode, difficulty: difficulty)
        } label: {
            InfiniteRowContent(name: S.presetName(preset), stats: stats, trailing: trailing, height: height,
                               large: large)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.infiniteRowLabel(S.presetName(preset), completed: stats.completed,
                                               streak: stats.currentStreak, best: stats.bestStreak,
                                               inProgress: inProgress))
        .accessibilityIdentifier("infinite_" + preset.rawValue)
    }

    /// All custom parameter sets of the mode share one stats bucket.
    private func customRow(height: CGFloat, large: Bool) -> some View {
        let difficulty: Difficulty = AppModel.customDifficulty(mode: mode, classic: app.settings.classicCustom,
                                                               killer: app.settings.killerCustom,
                                                               minefield: app.settings.minefieldCustom)
        let stats: InfiniteStats = app.infinite.stats(mode: mode, difficulty: difficulty)
        return Button {
            showsCustom = true
        } label: {
            InfiniteRowContent(name: S.custom, stats: stats, trailing: InfiniteRowContent.Trailing.custom,
                               height: height, large: large)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.infiniteRowLabel(S.custom, completed: stats.completed, streak: stats.currentStreak,
                                               best: stats.bestStreak, inProgress: false))
        .accessibilityIdentifier("infinite_custom")
    }
}

/// One picker row: name, ✓ completed, flame current streak (orange), trophy best streak (gold), trailing icon; a streak
/// or best of 0 is grey (`Theme`, polish P3).
struct InfiniteRowContent: View {
    enum Trailing {
        case play
        case resume
        case custom
    }

    let name: String
    let stats: InfiniteStats
    let trailing: Trailing
    let height: CGFloat
    let large: Bool

    init(name: String, stats: InfiniteStats, trailing: Trailing, height: CGFloat, large: Bool) {
        self.name = name
        self.stats = stats
        self.trailing = trailing
        self.height = height
        self.large = large
    }

    private static let cornerRadius: CGFloat = 24
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark: Bool = colorScheme == ColorScheme.dark
        let shape = RoundedRectangle(cornerRadius: InfiniteRowContent.cornerRadius, style: .continuous)
        HStack(spacing: large ? 20 : 12) {
            Text(name)
                .font(large ? Font.title2.weight(.semibold) : Font.title3.weight(.semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            figure(icon: "checkmark", value: stats.completed, tint: Color.secondary)
            figure(icon: "flame", value: stats.currentStreak,
                   tint: Theme.streakTint(stats.currentStreak, dark: dark))
            figure(icon: "trophy", value: stats.bestStreak, tint: Theme.awardTint(stats.bestStreak, dark: dark))
            trailingIcon
                .frame(width: large ? 36 : 28)
        }
        .padding(.horizontal, large ? 24 : 18)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .contentShape(shape)
        .glassCard(cornerRadius: InfiniteRowContent.cornerRadius, interactive: true)
    }

    private func figure(icon: String, value: Int, tint: Color) -> some View {
        return HStack(spacing: 3) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(verbatim: String(value))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
        }
        .font(large ? Font.title3 : Font.subheadline)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var trailingIcon: some View {
        switch trailing {
        case .play:
            Image(systemName: "play.fill")
                .font(large ? Font.title3 : Font.body)
                .foregroundStyle(Color.secondary)
        case .resume:
            Image(systemName: "play.circle.fill")
                .font(large ? Font.title : Font.title2)
                .foregroundStyle(Color.accentColor)
        case .custom:
            Image(systemName: "slider.horizontal.3")
                .font(large ? Font.title3 : Font.body)
                .foregroundStyle(Color.secondary)
        }
    }
}
