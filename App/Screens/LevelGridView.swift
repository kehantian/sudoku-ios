import SwiftUI
import SudokuCore

/// Layout numbers of the level list and the rule for where it opens (polish P4, A8). Pure geometry: the view is laid
/// out with the same constants, so the rule needs no measured frames.
enum LevelListStart {
    static let maxWidth: CGFloat = 900
    static let sidePadding: CGFloat = 16
    static let topPadding: CGFloat = 12
    static let headerHeight: CGFloat = 72
    static let headerGap: CGFloat = 16
    static let tileMinWidth: CGFloat = 64
    static let tileMinHeight: CGFloat = 64
    static let tileSpacing: CGFloat = 10
    /// Height of the fade above the docked 下一关 (`LevelListFade`).
    static let fadeHeight: CGFloat = 16

    /// Tiles per row, as `GridItem(.adaptive(minimum: tileMinWidth))` counts them.
    static func columns(viewportWidth: CGFloat) -> Int {
        let grid: CGFloat = min(viewportWidth, maxWidth) - 2 * sidePadding
        return max(1, Int((grid + tileSpacing) / (tileMinWidth + tileSpacing)))
    }

    /// The level to bring into view when the list opens, or nil to open at the top: nil while the whole tile of
    /// `next` shows on the first screen above the fade, and when there is no next level (all 300 done).
    /// `viewport`: the list between the navigation bar and the docked button.
    static func target(next: Int?, viewport: CGSize, tileHeight: CGFloat = tileMinHeight,
                       headerHeight: CGFloat = LevelListStart.headerHeight) -> Int? {
        guard let next = next, next > 0 else { return nil }
        let row: Int = (next - 1) / columns(viewportWidth: viewport.width)
        let tileTop: CGFloat = topPadding + headerHeight + headerGap + CGFloat(row) * (tileHeight + tileSpacing)
        return tileTop + tileHeight <= viewport.height - fadeHeight ? nil : next
    }
}

/// Numbered level list of one (mode, preset), PLAN-v2 §3.2: glass summary header (`levels_header`), 300 plain
/// tiles (no glass of their own: far too many) that lie on one glass tray in light (polish P3), 下一关 in a bottom
/// band below the list and the ∞ toolbar button (`levels_random`). Polish P4 (A8): the list opens with the next level
/// in view and fades out above 下一关.
struct LevelGridView: View {
    let mode: GameMode
    let preset: Preset

    @Environment(AppModel.self) private var app
    /// The list was brought to the next level once; coming back from a game keeps the place the player left.
    @State private var opened: Bool = false
    /// Number and best time of a completed tile at the current text size; a tile is taller than its 64 pt only when
    /// these are.
    @ScaledMetric(relativeTo: .title3) private var tileTextHeight: CGFloat = 40
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var headerLine: CGFloat = LevelsHeader.lineHeight

    private let columns: [GridItem] = [GridItem(.adaptive(minimum: LevelListStart.tileMinWidth),
                                                spacing: LevelListStart.tileSpacing)]

    /// The tray reaches this far past the tiles on every side (half the 16 pt page margin and header gap), so the
    /// tiles keep their frames; its corners are concentric with theirs.
    private static let trayOutset: CGFloat = 8

    /// Gap between 下一关 and the bottom edge of the screen, equal to its side margin. The docked band ignores the
    /// bottom safe area (34 pt on an iPhone, 20 pt on an iPad); the home indicator ends about 13 pt above the edge.
    private static let nextBottomGap: CGFloat = 20

    init(mode: GameMode, preset: Preset) {
        self.mode = mode
        self.preset = preset
    }

    private var next: Int? {
        return app.progress.nextLevel(mode: mode, preset: preset)
    }

    var body: some View {
        let next: Int? = self.next
        VStack(spacing: 0) {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    list(docked: next != nil)
                        .onAppear { bringIntoView(next, viewport: geo.size, proxy: proxy) }
                }
            }
            .anchorPreference(key: LevelListBoundsKey.self, value: .bounds) { $0 }
            nextButton(next)
        }
        // The band ignores the bottom safe area only while 下一关 exists; without it the list keeps the system inset.
        .ignoresSafeArea(.container, edges: next == nil ? [] : Edge.Set.bottom)
        .overlayPreferenceValue(LevelListBoundsKey.self) { bounds in
            if next != nil, let bounds = bounds {
                LevelListFade(mode: mode, list: bounds)
            }
        }
        .background { PageBackground(mode: mode, style: BackgroundStyle.list) }
        .navigationTitle(S.levelsTitle(mode, preset))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    app.startInfinite(mode: mode, difficulty: Difficulty.preset(preset))
                } label: {
                    Image(systemName: "infinity")
                }
                .accessibilityLabel(S.infiniteMode)
                .accessibilityIdentifier("levels_random")
            }
        }
    }

    /// `docked`: 下一关 is shown below the list. The end of the list then stays clear of the fade.
    private func list(docked: Bool) -> some View {
        ScrollView {
            VStack(spacing: LevelListStart.headerGap) {
                header
                LazyVGrid(columns: columns, spacing: LevelListStart.tileSpacing) {
                    ForEach(Array(1...LevelCatalog.levelCount), id: \.self) { level in
                        levelButton(level)
                    }
                }
                .glassTray(cornerRadius: LevelCell.cornerRadius + LevelGridView.trayOutset,
                           outset: LevelGridView.trayOutset)
            }
            .padding(.horizontal, LevelListStart.sidePadding)
            .padding(.top, LevelListStart.topPadding)
            .padding(.bottom, docked ? LevelListStart.fadeHeight + LevelGridView.trayOutset : LevelListStart.topPadding)
            .frame(maxWidth: LevelListStart.maxWidth)
            .frame(maxWidth: .infinity)
        }
        .softScrollEdges(Edge.Set.bottom)
    }

    /// Brings the next level to the middle of the list when it lies beyond the first screen (`LevelListStart`).
    private func bringIntoView(_ next: Int?, viewport: CGSize, proxy: ScrollViewProxy) {
        if opened { return }
        opened = true
        let tileHeight: CGFloat = max(LevelListStart.tileMinHeight, tileTextHeight)
        let headerHeight: CGFloat = LevelsHeader.height(stacked: dynamicTypeSize.isAccessibilitySize, line: headerLine)
        if let level = LevelListStart.target(next: next, viewport: viewport, tileHeight: tileHeight,
                                             headerHeight: headerHeight) {
            proxy.scrollTo(level, anchor: UnitPoint.center)
        }
    }

    private var header: some View {
        let done: Int = app.progress.completedCount(mode: mode, preset: preset)
        let fastest: Int? = app.progress.fastestSeconds(mode: mode, preset: preset)
        let sum: Int = app.progress.sumBestSeconds(mode: mode, preset: preset)
        return LevelsHeader(done: done, total: LevelCatalog.levelCount, fastest: fastest, sum: sum)
    }

    @ViewBuilder
    private func nextButton(_ next: Int?) -> some View {
        if let next = next {
            Button {
                app.startLevel(mode: mode, preset: preset, level: next)
            } label: {
                Text(verbatim: S.nextLevelButton(next))
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            }
            .primaryGlassButton()
            .accessibilityIdentifier("levels_next")
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, LevelGridView.nextBottomGap)
        }
    }

    private func levelButton(_ level: Int) -> some View {
        let record: LevelRecord? = app.progress.record(mode: mode, preset: preset, level: level)
        let isCurrent: Bool = app.isSavedLevel(mode: mode, preset: preset, level: level)
        return Button {
            app.openLevelTile(mode: mode, preset: preset, level: level)
        } label: {
            LevelCell(level: level, record: record, isCurrent: isCurrent)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("level_" + String(level))
        .zoomSource(ZoomSource.level(level), cornerRadius: LevelCell.cornerRadius)
    }
}

/// Frame of the scrolling list inside `LevelGridView`, for its fade.
struct LevelListBoundsKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The last 16 pt of the list fade into the page above the docked 下一关 (polish P4, A8). This is a strip of the page's
/// own background over the end of the list, which looks the same as fading the list itself but masks no glass: a mask
/// over the scroll view would put the glass header and the light glass tray into a flattened layer.
struct LevelListFade: View {
    let mode: GameMode
    let list: Anchor<CGRect>

    var body: some View {
        PageBackground(mode: mode, style: BackgroundStyle.list)
            .mask {
                GeometryReader { geo in
                    LinearGradient(colors: [Color.clear, Color.black], startPoint: UnitPoint.top,
                                   endPoint: UnitPoint.bottom)
                        .frame(height: LevelListStart.fadeHeight)
                        .offset(y: geo[list].maxY - LevelListStart.fadeHeight)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Level list header (glass card, 72 pt): progress ring + done/total, fastest time, total of the best times.
/// Icons and numbers only; one accessibility element with a Chinese label. At the accessibility text sizes the three
/// figures stand one below the other (polish P10, A14).
struct LevelsHeader: View {
    let done: Int
    let total: Int
    let fastest: Int?
    let sum: Int

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Height of a line and width of the icons' column when the figures are stacked.
    @ScaledMetric(relativeTo: .headline) private var line: CGFloat = LevelsHeader.lineHeight

    /// Line height of the figures at the default text size.
    static let lineHeight: CGFloat = 22
    private static let stackSpacing: CGFloat = 6
    private static let stackPadding: CGFloat = 16

    /// Height of the header; `line`: the figures' line height at the current text size.
    static func height(stacked: Bool, line: CGFloat) -> CGFloat {
        return stacked ? 3 * line + 2 * stackSpacing + 2 * stackPadding : LevelListStart.headerHeight
    }

    init(done: Int, total: Int, fastest: Int?, sum: Int) {
        self.done = done
        self.total = total
        self.fastest = fastest
        self.sum = sum
    }

    private var fraction: Double {
        if total <= 0 { return 0 }
        return Double(done) / Double(total)
    }

    /// "03:05", or a dash before the first completion.
    private var fastestText: String {
        if let seconds = fastest {
            return TimeFormat.clock(seconds)
        }
        return "–"
    }

    var body: some View {
        let stacked: Bool = dynamicTypeSize.isAccessibilitySize
        content(stacked: stacked)
            .font(Font.headline.monospacedDigit())
            .foregroundStyle(Color.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .frame(height: LevelsHeader.height(stacked: stacked, line: line))
            .glassCard(cornerRadius: 24)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(S.levelsHeaderLabel(done: done, total: total, fastest: fastest, sum: sum))
            .accessibilityIdentifier("levels_header")
    }

    @ViewBuilder
    private func content(stacked: Bool) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: LevelsHeader.stackSpacing) {
                HStack(spacing: 10) {
                    ProgressRing(fraction: fraction, lineWidth: 5)
                        .padding(3)
                        .frame(width: line, height: line)
                    progressText
                }
                stackedFigure(icon: "stopwatch", text: fastestText)
                stackedFigure(icon: "sum", text: TimeFormat.clock(sum))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    ProgressRing(fraction: fraction, lineWidth: 4)
                        .frame(width: 32, height: 32)
                    progressText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                figure(icon: "stopwatch", text: fastestText)
                    .frame(maxWidth: .infinity, alignment: .center)
                figure(icon: "sum", text: TimeFormat.clock(sum))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var progressText: some View {
        Text(verbatim: String(done) + "/" + String(total))
    }

    private func figure(icon: String, text: String) -> some View {
        return HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(Color.secondary)
            Text(verbatim: text)
        }
    }

    /// The icon as wide as the ring above it, so the three numbers start at one edge.
    private func stackedFigure(icon: String, text: String) -> some View {
        return HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Color.secondary)
                .frame(width: line, height: line)
            Text(verbatim: text)
        }
    }
}

/// One tile of the level grid: number; completed → checkmark + best time; played → dot; current save → ring.
/// Fills (`Theme.levelTileFill`): completed accent 14 %, otherwise white 55 % with a hairline (light) / 8 % (dark).
struct LevelCell: View {
    let level: Int
    let record: LevelRecord?
    let isCurrent: Bool

    @Environment(\.colorScheme) private var colorScheme

    static let cornerRadius: CGFloat = 16

    private var dark: Bool {
        return colorScheme == ColorScheme.dark
    }

    /// Ring of the current save, else the hairline of an untouched tile.
    private var rim: Color {
        return isCurrent ? Color.accentColor : Theme.levelTileRim(completed: isCompleted, dark: dark)
    }

    private var isCompleted: Bool {
        return record?.completed ?? false
    }

    private var isPlayed: Bool {
        return record != nil && !isCompleted
    }

    var body: some View {
        VStack(spacing: 3) {
            Text(verbatim: String(level))
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(isCompleted ? Color.secondary : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            status
        }
        .frame(maxWidth: .infinity, minHeight: LevelListStart.tileMinHeight)
        .background {
            RoundedRectangle(cornerRadius: LevelCell.cornerRadius, style: .continuous)
                .fill(Theme.levelTileFill(completed: isCompleted, dark: dark))
        }
        .overlay {
            RoundedRectangle(cornerRadius: LevelCell.cornerRadius, style: .continuous)
                .strokeBorder(rim, lineWidth: isCurrent ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: LevelCell.cornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var status: some View {
        if isCompleted {
            HStack(spacing: 2) {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                Text(verbatim: TimeFormat.clock(record?.bestSeconds ?? 0))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            // The largest accessibility text sizes need it: the tile does not get wider.
            .minimumScaleFactor(0.5)
        } else if isPlayed {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
        }
    }

    private var accessibilityText: String {
        let best: Int? = isCompleted ? (record?.bestSeconds ?? 0) : nil
        return S.levelCellLabel(level: level, bestSeconds: best, played: isPlayed)
    }
}
