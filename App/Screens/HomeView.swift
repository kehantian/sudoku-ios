import SwiftUI
import SudokuCore

/// Home layout numbers from the viewport (safe-area) size (PLAN-v2 §2.2). The viewport lies below the system
/// large-title navigation bar (APP-21 F1a); the title is no longer part of the page, so there is no header block.
/// Tall variant (iPhone, iPad portrait, narrow windows): one column; `regular` when `W >= 700`.
/// Wide variant (iPad landscape): two panes of equal height. Accessibility type sizes: tall, one tile per row.
/// `compactHero` (no game to continue, tall variants only): a shorter hero; the tiles take most of the height it
/// frees (B7 polish, see IMPL v2-b7 and `scratch/v2/b7/home_metrics_b7.py`).
/// No stats strip (it lives in 「记录」 since tab T5). Tall: the leftover height goes to the tiles first (up to their
/// clamp), the rest is centred (regular) or left below the tiles (compact). The hero factors were scaled by the
/// measured viewport ratio with the tab bar (IMPL tab-t5, `scratch/tab-t5/home_metrics_t5.py`).
/// APP-21 F1a retune: those factors were measured on a viewport without a navigation bar, so the size factors use
/// `h + titleBarAllowance` (the viewport the factors were measured on) and hero / tile sizes stay what they were. The
/// allowance is an estimate (96 pt, the iOS large-title bar: 44 + 52), to be re-measured from CI frames.
struct HomeMetrics {
    /// Estimated height of the large-title navigation bar that now takes the top of the viewport (not measured).
    static let titleBarAllowance: CGFloat = 96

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
    let heroHeight: CGFloat
    let miniBoardSide: CGFloat
    let switchHeight: CGFloat
    let tileHeight: CGFloat
    /// Gap between tile rows and between the two tiles of a row.
    let rowGap: CGFloat
    /// Gap between the blocks (hero, mode switch, tiles).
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
        let isWide: Bool = !accessibilitySize && w > h * 1.1 && h + HomeMetrics.titleBarAllowance >= 600 && w >= 900
        wide = isWide

        if isWide {
            // 24 pt above and below the panes (48 before F1a, when the custom header sat in the page).
            let p: CGFloat = min(h - 48, 760)
            let total: CGFloat = min(w - 96, 1240)
            let spacing: CGFloat = 32
            let left: CGFloat = (total - spacing) * 0.44
            let gap: CGFloat = 24
            regular = true
            contentWidth = total
            switchHeight = 60
            rowGap = 16
            sectionGap = gap
            // Left pane = the hero alone: it takes the height the 66 pt header and its gap had (F1a).
            let hero: CGFloat = p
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
        // The size factors apply to the viewport they were measured on (before the large-title bar took part of it).
        let ref: CGFloat = h + HomeMetrics.titleBarAllowance
        let hero: CGFloat
        let tile: CGFloat
        let tileMax: CGFloat
        if compactHero {
            hero = isRegular ? HomeMetrics.clamp(ref * 0.18, 180, 240) : HomeMetrics.clamp(ref * 0.16, 100, 132)
            tileMax = isRegular ? 184 : 120
            tile = HomeMetrics.clamp(ref * (isRegular ? 0.13 : 0.138), isRegular ? 120 : 72, tileMax)
        } else {
            hero = isRegular ? HomeMetrics.clamp(ref * 0.275, 260, 360) : HomeMetrics.clamp(ref * 0.235, 132, 200)
            tileMax = isRegular ? 160 : 104
            tile = HomeMetrics.clamp(ref * (isRegular ? 0.115 : 0.118), isRegular ? 120 : 72, tileMax)
        }
        let modeSwitch: CGFloat = isRegular ? 60 : 48
        let gapBetweenRows: CGFloat = isRegular ? 16 : 12
        let rows: CGFloat = accessibilitySize ? 6 : 3
        let grid: CGFloat = rows * tile + (rows - 1) * gapBetweenRows
        let fixed: CGFloat = hero + modeSwitch + grid
        // Two gaps between three blocks (three between four before F1a); the slack is split three ways (four before).
        let gap: CGFloat = HomeMetrics.clamp((h - fixed - 24) / 3, 12, 28)
        let used: CGFloat = fixed + 2 * gap + 24
        let leftover: CGFloat = max(0, h - used)
        // The leftover goes to the tiles first (up to their clamp); the rest is placed by the insets.
        let grow: CGFloat = max(0, min(leftover / rows, tileMax - tile))
        let remainder: CGFloat = max(0, leftover - rows * grow)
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

/// Home (PLAN-v2 §2), the root of the 「游戏」 tab: the system large title 「数独」 (APP-21 F1a, like the other tab
/// roots), hero card, mode switch, 2×3 tiles.
/// Settings live in the 「更多」 tab (PLAN-tabbar §2.4); the stats strip in 「记录」 (§2.1, §2.3).
/// Plain stacks inside one ScrollView (no lazy containers), so every identifier exists for UI tests.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsCustom: Bool = false
    /// The frame of the home in window coordinates as last reported (size and top edge).
    @State private var liveFrame: HomeFrame? = nil
    /// The last frame seen while `app.path` was empty, i.e. with the tab bar shown (APP-21 F2a, `HomeLayoutLatch`).
    @State private var latchedFrame: HomeFrame? = nil

    var body: some View {
        GeometryReader { geo in
            // While a screen is pushed the tab bar is hidden and the frame is taller (iPhone) or starts higher
            // (iPad); the page keeps the latched bar-visible frame, so an interactive swipe-back (which only empties
            // the path at commit) shows the home exactly where it was at rest. See `HomeLayoutLatch`.
            let live = HomeFrame(size: geo.size, minY: liveFrame?.minY ?? 0)
            let viewport = HomeLayoutLatch.viewport(latched: latchedFrame, live: live, pathIsEmpty: app.path.isEmpty)
            let metrics = HomeMetrics(size: viewport.size, accessibilitySize: dynamicTypeSize.isAccessibilitySize,
                                      compactHero: app.recent == nil)
            ScrollView {
                page(metrics)
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.top, viewport.top)
            .padding(.bottom, viewport.bottom)
        }
        .onGeometryChange(for: HomeFrame.self, of: { (proxy: GeometryProxy) -> HomeFrame in
            return HomeFrame(size: proxy.size, minY: proxy.frame(in: .global).minY)
        }, action: { (frame: HomeFrame) in
            liveFrame = frame
            if HomeLayoutLatch.shouldLatch(pathIsEmpty: app.path.isEmpty) {
                latchedFrame = frame
            }
        })
        .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.home) }
        .navigationTitle(S.appTitle)
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showsCustom) {
            customSheet
        }
        .onChange(of: app.quickActionToken) { _, _ in
            // A home-screen quick action (APP-14) closes the 自定义 sheet before it navigates.
            showsCustom = false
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
            hero(m)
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
            hero(m)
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

    // MARK: - Hero

    private func hero(_ m: HomeMetrics) -> some View {
        let summary: SaveSummary? = app.recent
        let request: GenerationRequest
        if let save = summary {
            request = save.request
        } else {
            request = app.heroStartRequest()
        }
        let line: String = S.heroLine(request)
        return HomeHero(summary: summary, line: line, height: m.heroHeight, boardSide: m.miniBoardSide,
                        vertical: m.wide, large: m.regular, action: { app.startHero() })
    }

    // MARK: - Mode switch

    /// Classic / killer: the Liquid Glass switch `GlassModeSwitch` (APP-11, all glass calls in `GlassStyles.swift`):
    /// a glass capsule track and a tinted interactive glass thumb that morphs between the two segments, the labels
    /// drawn above the glass. Same 48 / 60 pt height as before (`HomeMetrics.switchHeight`). The segments keep their
    /// identifiers `mode_classic` / `mode_killer`; a tap goes through `app.selectMode` (persists the mode).
    private func modeSwitch(_ m: HomeMetrics) -> some View {
        let segments: [GlassSwitchSegment<GameMode>] = [
            GlassSwitchSegment<GameMode>(value: GameMode.classic, title: S.modeName(GameMode.classic),
                                         identifier: "mode_" + GameMode.classic.rawValue),
            GlassSwitchSegment<GameMode>(value: GameMode.killer, title: S.modeName(GameMode.killer),
                                         identifier: "mode_" + GameMode.killer.rawValue)
        ]
        return GlassModeSwitch<GameMode>(segments: segments,
                                         selection: app.selectedMode,
                                         height: m.switchHeight,
                                         font: m.regular ? Font.title3.weight(.semibold) : Font.headline,
                                         tint: Theme.prominentTint,
                                         select: { (mode: GameMode) in
                                             withAnimation {
                                                 app.selectMode(mode)
                                             }
                                         })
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
