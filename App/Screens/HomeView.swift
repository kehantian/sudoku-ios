import SwiftUI
import SudokuCore

/// Home layout numbers from the viewport (safe-area) size (PLAN-v2 §2.2).
/// Tall variant (iPhone, iPad portrait, narrow windows): one column; `regular` when `W >= 700`.
/// Wide variant (iPad landscape): two panes of equal height. Accessibility type sizes: tall, one tile per row.
/// `compactHero` (no game to continue, tall variants only): a shorter hero; the tiles take most of the height it
/// frees (B7 polish, see IMPL v2-b7 and `scratch/v2/b7/home_metrics_b7.py`).
/// No stats strip (it lives in 「记录」 since tab T5). Tall: the leftover height goes to the tiles first (up to their
/// clamp), the rest is centred (regular) or left below the tiles (compact). The hero factors were scaled by the
/// measured viewport ratio with the tab bar (IMPL tab-t5, `scratch/tab-t5/home_metrics_t5.py`).
struct HomeMetrics {
    let width: CGFloat
    let height: CGFloat
    /// Two panes (iPad landscape).
    let wide: Bool
    /// Larger sizes and fonts (`W >= 700`, and always in the wide variant).
    let regular: Bool
    /// One tile per row (accessibility type sizes).
    let singleColumn: Bool

    /// Width of the single column (tall) or of both panes plus their spacing (wide).
    let contentWidth: CGFloat
    let headerHeight: CGFloat
    let heroHeight: CGFloat
    let miniBoardSide: CGFloat
    let switchHeight: CGFloat
    let tileHeight: CGFloat
    /// Gap between tile rows and between the two tiles of a row.
    let rowGap: CGFloat
    /// Gap between the blocks (header, hero, mode switch, tiles).
    let sectionGap: CGFloat
    /// Space above the first block / below the last one (regular: half the remainder each, i.e. centred;
    /// compact: the remainder below the tiles).
    let topInset: CGFloat
    let bottomInset: CGFloat

    /// Wide variant only (0 otherwise).
    let paneHeight: CGFloat
    let leftPaneWidth: CGFloat
    let rightPaneWidth: CGFloat
    let paneSpacing: CGFloat

    init(size: CGSize, accessibilitySize: Bool, compactHero: Bool) {
        let w: CGFloat = max(0, size.width)
        let h: CGFloat = max(0, size.height)
        width = w
        height = h
        singleColumn = accessibilitySize
        let isWide: Bool = !accessibilitySize && w > h * 1.1 && h >= 600 && w >= 900
        wide = isWide

        if isWide {
            let p: CGFloat = min(h - 96, 760)
            let total: CGFloat = min(w - 96, 1240)
            let spacing: CGFloat = 32
            let left: CGFloat = (total - spacing) * 0.44
            let gap: CGFloat = 24
            regular = true
            contentWidth = total
            headerHeight = 66
            switchHeight = 60
            rowGap = 16
            sectionGap = gap
            // Left pane = header + hero (no stats strip since tab T5).
            let hero: CGFloat = p - 66 - gap
            heroHeight = hero
            // Plan: hero - 120 (card padding 2 × 24, spacing 16, 56 for the text). The text block (large title + line,
            // clock + ring) is about 72 pt, so 48 more is kept free. See IMPL v2-b6. Without the strip the width
            // bounds it: 483.5 on a 13" iPad (hero 670, IMPL tab-t5).
            miniBoardSide = max(60, min(left - 48, hero - 120 - 48))
            tileHeight = (p - 60 - gap - 2 * 16) / 3
            paneHeight = p
            leftPaneWidth = left
            rightPaneWidth = total - spacing - left
            paneSpacing = spacing
            let inset: CGFloat = max(12, (h - p) / 2)
            topInset = inset
            bottomInset = inset
            return
        }

        let isRegular: Bool = w >= 700
        regular = isRegular
        contentWidth = isRegular ? Theme.regularColumnWidth(w) : max(0, min(w - 40, 520))
        let header: CGFloat = isRegular ? 66 : 44
        let hero: CGFloat
        let tile: CGFloat
        let tileMax: CGFloat
        if compactHero {
            hero = isRegular ? HomeMetrics.clamp(h * 0.18, 180, 240) : HomeMetrics.clamp(h * 0.16, 100, 132)
            tileMax = isRegular ? 184 : 120
            tile = HomeMetrics.clamp(h * (isRegular ? 0.13 : 0.138), isRegular ? 120 : 72, tileMax)
        } else {
            hero = isRegular ? HomeMetrics.clamp(h * 0.275, 260, 360) : HomeMetrics.clamp(h * 0.235, 132, 200)
            tileMax = isRegular ? 160 : 104
            tile = HomeMetrics.clamp(h * (isRegular ? 0.115 : 0.118), isRegular ? 120 : 72, tileMax)
        }
        let modeSwitch: CGFloat = isRegular ? 60 : 48
        let gapBetweenRows: CGFloat = isRegular ? 16 : 12
        let rows: CGFloat = accessibilitySize ? 6 : 3
        let grid: CGFloat = rows * tile + (rows - 1) * gapBetweenRows
        let fixed: CGFloat = header + hero + modeSwitch + grid
        let gap: CGFloat = HomeMetrics.clamp((h - fixed - 24) / 4, 12, 28)
        let used: CGFloat = fixed + 3 * gap + 24
        let leftover: CGFloat = max(0, h - used)
        // The leftover goes to the tiles first (up to their clamp); the rest is placed by the insets.
        let grow: CGFloat = max(0, min(leftover / rows, tileMax - tile))
        let remainder: CGFloat = max(0, leftover - rows * grow)
        headerHeight = header
        heroHeight = hero
        miniBoardSide = hero - (isRegular ? 48 : 32)
        switchHeight = modeSwitch
        tileHeight = tile + grow
        rowGap = gapBetweenRows
        sectionGap = gap
        if isRegular {
            topInset = 12 + remainder / 2
            bottomInset = 12 + remainder / 2
        } else {
            topInset = 12
            bottomInset = 12 + remainder
        }
        paneHeight = 0
        leftPaneWidth = 0
        rightPaneWidth = 0
        paneSpacing = 0
    }

    private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        return min(max(value, low), high)
    }
}

/// Home (PLAN-v2 §2), the root of the 「游戏」 tab: header 「数独」, hero card, mode switch, 2×3 tiles.
/// Settings live in the 「更多」 tab (PLAN-tabbar §2.4); the stats strip in 「记录」 (§2.1, §2.3).
/// Plain stacks inside one ScrollView (no lazy containers), so every identifier exists for UI tests.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var modeNamespace
    @State private var showsCustom: Bool = false

    var body: some View {
        GeometryReader { geo in
            let metrics = HomeMetrics(size: geo.size, accessibilitySize: dynamicTypeSize.isAccessibilitySize,
                                      compactHero: app.recent == nil)
            ScrollView {
                page(metrics)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.home) }
        .navigationTitle(S.appTitle)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showsCustom) {
            customSheet
        }
    }

    @ViewBuilder
    private func page(_ m: HomeMetrics) -> some View {
        if m.wide {
            widePage(m)
        } else {
            tallPage(m)
        }
    }

    // MARK: - Variants

    private func tallPage(_ m: HomeMetrics) -> some View {
        VStack(spacing: 0) {
            header(m)
            hero(m)
                .padding(.top, m.sectionGap)
            modeSwitch(m)
                .padding(.top, m.sectionGap)
            tileGrid(m)
                .padding(.top, m.sectionGap)
        }
        .frame(width: m.contentWidth)
        .padding(.top, m.topInset)
        .padding(.bottom, m.bottomInset)
        .frame(maxWidth: .infinity)
    }

    private func widePage(_ m: HomeMetrics) -> some View {
        HStack(alignment: .top, spacing: m.paneSpacing) {
            VStack(spacing: 0) {
                header(m)
                hero(m)
                    .padding(.top, m.sectionGap)
            }
            .frame(width: m.leftPaneWidth)
            VStack(spacing: 0) {
                modeSwitch(m)
                tileGrid(m)
                    .padding(.top, m.sectionGap)
            }
            .frame(width: m.rightPaneWidth)
        }
        .frame(width: m.contentWidth, height: m.paneHeight, alignment: .top)
        .padding(.top, m.topInset)
        .padding(.bottom, m.bottomInset)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Sheets

    private var customSheet: some View {
        CustomDifficultySheet(mode: app.selectedMode,
                              classic: app.settings.classicCustom,
                              killer: app.settings.killerCustom)
            .environment(app)
            .presentationDetents([.medium, .large])
    }

    // MARK: - Header

    private func header(_ m: HomeMetrics) -> some View {
        HStack(spacing: 12) {
            Text(S.appTitle)
                .font(m.regular ? Font.system(size: 44, weight: .bold) : Font.largeTitle.weight(.bold))
                .lineLimit(1)
                .accessibilityIdentifier("home_title")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .frame(height: m.headerHeight)
    }

    // MARK: - Hero

    private func hero(_ m: HomeMetrics) -> some View {
        let summary: SaveSummary? = app.recent
        let request: GenerationRequest
        if let save = summary {
            request = save.request
        } else {
            request = app.heroStartRequest()
        }
        let line: String = S.modeName(request.mode) + " · " + S.gameTitle(request)
        return HomeHero(summary: summary, line: line, height: m.heroHeight, boardSide: m.miniBoardSide,
                        vertical: m.wide, large: m.regular, action: { app.startHero() })
    }

    // MARK: - Mode switch

    /// Translucent track with one tinted glass thumb that morphs between the two segments. The thumb track is a
    /// background layer and the segment labels sit above it, outside the `GlassGroup`: a label inside the group
    /// was drawn under the tinted glass (invisible selected label in the B6 screenshots).
    private func modeSwitch(_ m: HomeMetrics) -> some View {
        let thumbHeight: CGFloat = m.switchHeight - 8
        return HStack(spacing: 0) {
            modeSegment(GameMode.classic, height: thumbHeight, large: m.regular)
            modeSegment(GameMode.killer, height: thumbHeight, large: m.regular)
        }
        .padding(4)
        .background {
            modeTrack(thumbHeight: thumbHeight)
        }
        .frame(height: m.switchHeight)
    }

    private func modeTrack(thumbHeight: CGFloat) -> some View {
        GlassGroup(spacing: 0) {
            HStack(spacing: 0) {
                modeThumbSlot(GameMode.classic, height: thumbHeight)
                modeThumbSlot(GameMode.killer, height: thumbHeight)
            }
            .padding(4)
        }
        .background {
            Capsule().fill(Color.primary.opacity(0.06))
        }
        .accessibilityHidden(true)
    }

    private func modeThumbSlot(_ mode: GameMode, height: CGFloat) -> some View {
        let selected: Bool = app.selectedMode == mode
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                if selected {
                    Color.clear
                        .glassCard(cornerRadius: height / 2, tint: Theme.prominentTint, interactive: false)
                        .glassMorphID("mode_thumb", in: modeNamespace)
                }
            }
    }

    private func modeSegment(_ mode: GameMode, height: CGFloat, large: Bool) -> some View {
        let selected: Bool = app.selectedMode == mode
        let identifier: String = "mode_" + mode.rawValue
        return Button {
            withAnimation {
                app.selectMode(mode)
            }
        } label: {
            Text(S.modeName(mode))
                .font(large ? Font.title3.weight(.semibold) : Font.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    // MARK: - Tiles

    @ViewBuilder
    private func tileGrid(_ m: HomeMetrics) -> some View {
        if m.singleColumn {
            VStack(spacing: m.rowGap) {
                presetTile(Preset.easy, m)
                presetTile(Preset.medium, m)
                presetTile(Preset.hard, m)
                presetTile(Preset.expert, m)
                infiniteTile(m)
                customTile(m)
            }
        } else {
            VStack(spacing: m.rowGap) {
                HStack(spacing: m.rowGap) {
                    presetTile(Preset.easy, m)
                    presetTile(Preset.medium, m)
                }
                HStack(spacing: m.rowGap) {
                    presetTile(Preset.hard, m)
                    presetTile(Preset.expert, m)
                }
                HStack(spacing: m.rowGap) {
                    infiniteTile(m)
                    customTile(m)
                }
            }
        }
    }

    private func presetTile(_ preset: Preset, _ m: HomeMetrics) -> some View {
        let done: Int = app.progress.completedCount(mode: app.selectedMode, preset: preset)
        return PresetTile(preset: preset, done: done, total: LevelCatalog.levelCount, height: m.tileHeight,
                          large: m.regular, action: { app.openLevels(preset) })
    }

    private func infiniteTile(_ m: HomeMetrics) -> some View {
        let mode: GameMode = app.selectedMode
        return InfiniteTile(streak: app.infinite.bestCurrentStreak(mode: mode),
                            completed: app.infinite.completed(mode: mode),
                            height: m.tileHeight, large: m.regular, action: { app.openInfinite() })
    }

    private func customTile(_ m: HomeMetrics) -> some View {
        return CustomTile(height: m.tileHeight, large: m.regular, action: { showsCustom = true })
    }
}
