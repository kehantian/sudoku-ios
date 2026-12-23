import SwiftUI
import SudokuCore

/// Infinite picker of one mode (PLAN-v2 §3.1): four preset streams and the custom bucket, each with completed,
/// current streak and best streak. A preset row starts (or resumes) its stream; the custom row opens the
/// custom sheet. Plain stacks inside a ScrollView (no lazy containers).
struct InfiniteView: View {
    let mode: GameMode

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
            // The accessibility text sizes make the rows taller than `rowHeight`: the list then starts at the top.
            let centred: Bool = regular && !dynamicTypeSize.isAccessibilitySize
            let topInset: CGFloat = centred ? max(16, (geo.size.height - listHeight) / 2) : 16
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
            .zoomDestination(ZoomSource.infiniteCustom)
    }

    /// All custom parameter sets of the mode share one stats bucket.
    private var customDifficulty: Difficulty {
        return AppModel.customDifficulty(mode: mode, classic: app.settings.classicCustom,
                                         killer: app.settings.killerCustom, minefield: app.settings.minefieldCustom)
    }

    /// The largest count of each column over the five rows.
    private var widest: InfiniteStats {
        var difficulties: [Difficulty] = Preset.allCases.map { (preset: Preset) -> Difficulty in
            return Difficulty.preset(preset)
        }
        difficulties.append(customDifficulty)
        return InfiniteFigures.widest(difficulties.map { (difficulty: Difficulty) -> InfiniteStats in
            return app.infinite.stats(mode: mode, difficulty: difficulty)
        })
    }

    private func rows(rowHeight: CGFloat, large: Bool) -> some View {
        let widest: InfiniteStats = self.widest
        return GlassGroup(spacing: InfiniteView.rowSpacing) {
            VStack(spacing: InfiniteView.rowSpacing) {
                presetRow(Preset.easy, widest: widest, height: rowHeight, large: large)
                presetRow(Preset.medium, widest: widest, height: rowHeight, large: large)
                presetRow(Preset.hard, widest: widest, height: rowHeight, large: large)
                presetRow(Preset.expert, widest: widest, height: rowHeight, large: large)
                customRow(widest: widest, height: rowHeight, large: large)
            }
        }
    }

    private func presetRow(_ preset: Preset, widest: InfiniteStats, height: CGFloat, large: Bool) -> some View {
        let difficulty = Difficulty.preset(preset)
        let stats: InfiniteStats = app.infinite.stats(mode: mode, difficulty: difficulty)
        let inProgress: Bool = app.hasSave(mode: mode, difficulty: difficulty)
        let trailing: InfiniteRowContent.Trailing = inProgress ? InfiniteRowContent.Trailing.resume
                                                               : InfiniteRowContent.Trailing.play
        return Button {
            app.startInfinite(mode: mode, difficulty: difficulty)
        } label: {
            InfiniteRowContent(name: S.presetName(preset), stats: stats, widest: widest, trailing: trailing,
                               height: height, large: large)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.infiniteRowLabel(S.presetName(preset), completed: stats.completed,
                                               streak: stats.currentStreak, best: stats.bestStreak,
                                               inProgress: inProgress))
        .accessibilityIdentifier("infinite_" + preset.rawValue)
    }

    private func customRow(widest: InfiniteStats, height: CGFloat, large: Bool) -> some View {
        let stats: InfiniteStats = app.infinite.stats(mode: mode, difficulty: customDifficulty)
        return Button {
            showsCustom = true
        } label: {
            InfiniteRowContent(name: S.custom, stats: stats, widest: widest,
                               trailing: InfiniteRowContent.Trailing.custom, height: height, large: large)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.infiniteRowLabel(S.custom, completed: stats.completed, streak: stats.currentStreak,
                                               best: stats.bestStreak, inProgress: false))
        .accessibilityIdentifier("infinite_custom")
        .zoomSource(ZoomSource.infiniteCustom, cornerRadius: InfiniteRowContent.cornerRadius)
    }
}

/// One picker row: name, ✓ completed, flame current streak (orange), trophy best streak (gold), trailing icon; a streak
/// or best of 0 is grey (`Theme`, polish P3). The figures form columns over the rows (`InfiniteFigures`, polish P4).
/// At the accessibility text sizes the figures stand below the name and the row is as tall as they need (polish P10).
struct InfiniteRowContent: View {
    enum Trailing {
        case play
        case resume
        case custom
    }

    let name: String
    let stats: InfiniteStats
    /// The largest count of each column over all rows of the screen.
    let widest: InfiniteStats
    let trailing: Trailing
    let height: CGFloat
    let large: Bool

    init(name: String, stats: InfiniteStats, widest: InfiniteStats, trailing: Trailing, height: CGFloat,
         large: Bool) {
        self.name = name
        self.stats = stats
        self.widest = widest
        self.trailing = trailing
        self.height = height
        self.large = large
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let cornerRadius: CGFloat = 24

    // Sizes shared with `L10nFitTests`.
    static func spacing(large: Bool) -> CGFloat {
        return large ? 20 : 12
    }

    static func sidePadding(large: Bool) -> CGFloat {
        return large ? 24 : 18
    }

    static func trailingWidth(large: Bool) -> CGFloat {
        return large ? 36 : 28
    }

    static let nameGap: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: InfiniteRowContent.cornerRadius, style: .continuous)
        content
            .padding(.horizontal, InfiniteRowContent.sidePadding(large: large))
            .contentShape(shape)
            .glassCard(cornerRadius: InfiniteRowContent.cornerRadius, interactive: true)
    }

    @ViewBuilder
    private var content: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        } else {
            line
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
    }

    private var line: some View {
        HStack(spacing: InfiniteRowContent.spacing(large: large)) {
            title
            Spacer(minLength: InfiniteRowContent.nameGap)
            // The figures take their width before the name does, so a long name cannot push one row's columns aside.
            InfiniteFigures(stats: stats, widest: widest, large: large)
                .layoutPriority(1)
            trailingIcon
                .frame(width: InfiniteRowContent.trailingWidth(large: large))
        }
    }

    /// The figures stay in one line while they fit; every row reserves the same widths, so all rows decide alike.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: InfiniteRowContent.spacing(large: large)) {
                title
                Spacer(minLength: InfiniteRowContent.nameGap)
                trailingIcon
            }
            ViewThatFits(in: .horizontal) {
                InfiniteFigures(stats: stats, widest: widest, large: large)
                InfiniteFigures(stats: stats, widest: widest, large: large, stacked: true)
            }
        }
    }

    private var title: some View {
        Text(name)
            .font(large ? Font.title2.weight(.semibold) : Font.title3.weight(.semibold))
            .foregroundStyle(Color.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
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

/// The three counts of a picker row as columns (polish P4, A9). Every row is a card of its own, so there is no shared
/// grid: each count reserves the width of the largest count of its column (digits are monospaced), which gives all
/// rows the same three widths, and the icons and the first digits line up at any text size.
struct InfiniteFigures: View {
    let stats: InfiniteStats
    /// The largest count of each column (`widest(_:)`).
    let widest: InfiniteStats
    let large: Bool
    /// One count per line.
    let stacked: Bool

    @Environment(\.colorScheme) private var colorScheme

    init(stats: InfiniteStats, widest: InfiniteStats, large: Bool, stacked: Bool = false) {
        self.stats = stats
        self.widest = widest
        self.large = large
        self.stacked = stacked
    }

    /// The largest completed count, current streak and best streak of `rows`.
    static func widest(_ rows: [InfiniteStats]) -> InfiniteStats {
        var result = InfiniteStats()
        for row in rows {
            result.completed = max(result.completed, row.completed)
            result.currentStreak = max(result.currentStreak, row.currentStreak)
            result.bestStreak = max(result.bestStreak, row.bestStreak)
        }
        return result
    }

    var body: some View {
        let dark: Bool = colorScheme == ColorScheme.dark
        let layout: AnyLayout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                        : AnyLayout(HStackLayout(spacing: InfiniteRowContent.spacing(large: large)))
        layout {
            figure(icon: "checkmark", value: stats.completed, widest: widest.completed, tint: Color.secondary)
            figure(icon: "flame", value: stats.currentStreak, widest: widest.currentStreak,
                   tint: Theme.streakTint(stats.currentStreak, dark: dark))
            figure(icon: "trophy", value: stats.bestStreak, widest: widest.bestStreak,
                   tint: Theme.awardTint(stats.bestStreak, dark: dark))
        }
        .font(large ? Font.title3 : Font.subheadline)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private func figure(icon: String, value: Int, widest: Int, tint: Color) -> some View {
        return HStack(spacing: 3) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            ZStack(alignment: .leading) {
                Text(verbatim: String(max(value, widest)))
                    .hidden()
                Text(verbatim: String(value))
                    .foregroundStyle(Color.primary)
            }
            .monospacedDigit()
        }
    }
}
