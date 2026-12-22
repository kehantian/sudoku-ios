import SwiftUI
import SudokuCore

/// Home layout numbers from the viewport (safe-area) size (PLAN-v2 §2.2). The viewport lies below the system title bar
/// and, on iPhone, above the tab bar; the title is not part of the page (APP-21 F1a), so there is no header block.
/// Tall variant (iPhone, iPad portrait, narrow windows): one column; `regular` when `W >= 700`.
/// Wide variant (iPad landscape): two panes of equal height. Accessibility type sizes: tall, one tile per row.
/// `compactHero` (no game to continue, tall variants only): a shorter hero; the tiles take most of the height it
/// frees (B7 polish, see IMPL v2-b7 and `scratch/v2/b7/home_metrics_b7.py`).
/// No stats strip (it lives in 「记录」 since tab T5). The hero factors were scaled by the measured viewport ratio with
/// the tab bar (IMPL tab-t5, `scratch/tab-t5/home_metrics_t5.py`).
///
/// **Vertical balance** (KT: 「现在有点偏下」; the cards lay 11 to 43 pt below the middle of an iPhone's screen, 59 pt
/// below that of an iPad):
/// - iPhone: the title stands in the bar row (`titleInBarRow`), a little below the middle of it (`titleDrop`). In a row
///   of its own it left the bar row empty above it, and the page began 52 pt lower.
/// - iPhone: the tab bar floats right below the page, so it gets a section gap like every block, before the tiles
///   grow. With 12 pt, the gap between two rows of tiles, it read as a fourth row.
/// - Everywhere: the leftover height goes to the tiles first (up to their clamp); a third of the rest goes above the
///   grid (or the two panes) and two thirds below (`upperShare`).
///
/// APP-21 F1a retune (review blocker 3): the size factors were measured on a viewport without a navigation bar. They
/// are kept frozen to that **reference viewport** `ref = h + titleBarAllowance`, where `h` is the viewport now left
/// below the title bar and the allowance bridges back to the reference height. Two kinds of numbers must not be
/// mixed up: the factors (pre-F1a, measured, applied to `ref` only) and the post-title layout (gaps, margins, pane
/// heights, all from the real `h`). `test24_HomeLayoutProbe` pins the allowance in use and measures the title bar on
/// the screen (hidden-title `h` − shown `h`, ±8 pt).
struct HomeMetrics {
    /// Compact width (iPhone, iPad compact windows: bottom tab bar), the title in the bar row: 54 pt, the height of
    /// that row, the same as on the pushed screens.
    static let compactTitleBarAllowance: CGFloat = 54
    /// Compact width at accessibility type sizes, the title in a row of its own below the bar row: 106 pt (54 + 52,
    /// CI-measured in Y3c at the default type size).
    static let compactLargeTitleBarAllowance: CGFloat = 106
    /// Regular width (iPad): 96 pt, a KT design choice (Dec 9 15:46, Y3d) that restores the pre-Y3c iPad portrait hero
    /// (Y3b `provisionalTitleBarAllowance`), NOT the measured height of the iPad title bar (CI run 48239935711 measured
    /// ~42 pt: hidden-title `h` 1260@96 vs shown `h` 1218@138).
    static let regularTitleBarAllowance: CGFloat = 96

    /// Share of the spare height that goes above the grid, so the cards rest a little higher than centred.
    static let upperShare: CGFloat = 1.0 / 3.0

    /// How far 「数独」 stands below the place the system gives a title in the bar row (`HomeTitle`). The system centres it
    /// on the row's buttons, 22 pt under the status bar; the home has no buttons there, and the title crowded the clock
    /// (KT: 「"数独"需要在略微往下一点」). 12 pt lower it stands where it did in the layout KT had approved (tab T5), and its
    /// glyphs still lie inside the 54 pt row. It is no part of any layout: neither the bar nor the cards move with it.
    static let titleDrop: CGFloat = 12

    /// Where 「数独」 stands: in the bar row (true, `HomeTitle`) or in a row of its own below it (false, the system's large
    /// title). On iPhone the home has nothing else for the bar row; on iPad the tab bar is in it. At accessibility type
    /// sizes the title keeps its own row, which can grow with it (the page scrolls there anyway).
    static func titleInBarRow(regularWidth: Bool, accessibilitySize: Bool) -> Bool {
        return !regularWidth && !accessibilitySize
    }

    /// The allowance for a width class (`HomeView` passes `horizontalSizeClass == .regular`) and type size.
    static func titleBarAllowance(regularWidth: Bool, accessibilitySize: Bool) -> CGFloat {
        if HomeMetrics.titleInBarRow(regularWidth: regularWidth, accessibilitySize: accessibilitySize) {
            return HomeMetrics.compactTitleBarAllowance
        }
        return regularWidth ? HomeMetrics.regularTitleBarAllowance : HomeMetrics.compactLargeTitleBarAllowance
    }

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
    /// Space above the first block / below the last one (see "Vertical balance" above).
    let topInset: CGFloat
    let bottomInset: CGFloat

    /// Wide variant only (0 otherwise).
    let paneHeight: CGFloat
    let leftPaneWidth: CGFloat
    let rightPaneWidth: CGFloat
    let paneSpacing: CGFloat

    /// `titleBarAllowance`: `HomeView` passes the one of its size class; nil (tests, other callers) takes the width
    /// class from the size (`W >= 700` is regular).
    init(size: CGSize, accessibilitySize: Bool, compactHero: Bool, titleBarAllowance: CGFloat? = nil) {
        let w: CGFloat = max(0, size.width)
        let h: CGFloat = max(0, size.height)
        let allowance: CGFloat = titleBarAllowance
            ?? HomeMetrics.titleBarAllowance(regularWidth: w >= 700, accessibilitySize: accessibilitySize)
        // The pre-F1a viewport: all pre-F1a decisions (wide variant, size factors) are taken on it.
        let ref: CGFloat = h + allowance
        width = w
        height = h
        singleColumn = accessibilitySize
        // Same test as before F1a, on the reference viewport (aspect and minimum height both on `ref`).
        let isWide: Bool = !accessibilitySize && w > ref * 1.1 && ref >= 600 && w >= 900
        wide = isWide

        if isWide {
            // At least 24 pt above and below the panes (48 before F1a, when the custom header sat in the page).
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
            // Left pane = the hero alone: it takes the height the 66 pt header and its gap had (F1a). This is a design
            // choice (panes of equal height), NOT a size frozen to a measured pre-F1a value (that hero was p - 90,
            // e.g. 670 on a 13" iPad). Seen in the CI landscape screenshots (01 / 12-home-landscape); the wide layout
            // uses only the real `h`, not the title-bar allowance. `testWideHeroContentFitsItsCard` pins the fit.
            let hero: CGFloat = p
            heroHeight = hero
            // `miniBoardSide` is the smaller of the pane width bound (`left − 48`) and the height bound (`hero − 168`:
            // card padding 2 × 24, spacing 16, 56 for the text, and 48 more kept free since the text block, large title
            // + line, clock + ring, is about 72 pt; IMPL v2-b6). On a 13" iPad landscape (1376 × 878) the width bound
            // wins (483.5 of a 760 card, the rest is free space above and below); in short landscape windows the height
            // bound does (1133 × 590: 374 of a 542 card, width bound 394.2).
            miniBoardSide = max(60, min(left - 48, hero - 120 - 48))
            tileHeight = (p - 60 - gap - 2 * 16) / 3
            paneHeight = p
            leftPaneWidth = left
            rightPaneWidth = total - spacing - left
            paneSpacing = spacing
            let spare: CGFloat = h - 48 - p
            topInset = 24 + spare * HomeMetrics.upperShare
            bottomInset = 24 + spare * (1 - HomeMetrics.upperShare)
            return
        }

        let isRegular: Bool = w >= 700
        regular = isRegular
        contentWidth = isRegular ? Theme.regularColumnWidth(w) : max(0, min(w - 40, 520))
        // The size factors apply to the reference viewport (`ref`, see above), the layout below to the real `h`.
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
        // Two gaps between the three blocks and 12 pt above the hero; below the grid a third gap on iPhone (the tab bar
        // floats there), 12 pt on iPad. The slack is split three ways.
        let gaps: CGFloat = isRegular ? 2 : 3
        let margins: CGFloat = isRegular ? 24 : 12
        let gap: CGFloat = HomeMetrics.clamp((h - fixed - margins) / 3, 12, 28)
        let used: CGFloat = fixed + gaps * gap + margins
        let leftover: CGFloat = max(0, h - used)
        // The leftover goes to the tiles first (up to their clamp); the rest lies above and below the grid.
        let grow: CGFloat = max(0, min(leftover / rows, tileMax - tile))
        let remainder: CGFloat = max(0, leftover - rows * grow)
        let above: CGFloat = remainder * HomeMetrics.upperShare
        let below: CGFloat = remainder - above
        heroHeight = hero
        miniBoardSide = hero - (isRegular ? 48 : 32)
        switchHeight = modeSwitch
        tileHeight = tile + grow
        rowGap = gapBetweenRows
        if isRegular {
            // The title is off in the corner: the three blocks keep their gaps and move as one.
            sectionGap = gap
            topInset = 12 + above
            bottomInset = 12 + below
        } else {
            // The title stands right above the hero: the space between them grows with the two section gaps, so title,
            // hero, switch and grid stay evenly spaced.
            sectionGap = gap + above / 3
            topInset = 12 + above / 3
            bottomInset = gap + below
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

/// Home (PLAN-v2 §2), the root of the 「游戏」 tab: the title 「数独」 in the navigation bar (APP-21 F1a; the system's large
/// title, on iPhone `HomeTitle` in the bar row), hero card, mode switch, 2×3 tiles.
/// Settings live in the 「更多」 tab (PLAN-tabbar §2.4); the stats strip in 「记录」 (§2.1, §2.3).
/// Plain stacks inside one ScrollView (no lazy containers), so every identifier exists for UI tests.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decides where the tab bar is (bottom: compact, in the bar row: regular), so where the title stands and which
    /// title-bar allowance applies.
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showsCustom: Bool = false
    /// The latched bar-visible frame and its release rules (APP-21 F2a, `HomeLatchState`).
    @State private var latch: HomeLatchState = HomeLatchState()
    /// UI-test-only event trace of the latch (`-uitest-home-probe on`, `HomeProbeTrace`); never appended otherwise.
    @State private var probeTrace: HomeProbeTrace = HomeProbeTrace()

    var body: some View {
        GeometryReader { geo in
            // While a screen is pushed the tab bar is hidden and the frame is taller (iPhone) or starts higher
            // (iPad); the page keeps the latched bar-visible frame, so an interactive swipe-back (which only empties
            // the path at commit) shows the home exactly where it was at rest. See `HomeLayoutLatch`.
            // Size and top edge are read from this one pass: the `onGeometryChange` sample below can be a pass old
            // and must not be mixed into the layout (it would pad the top with a stale edge).
            let live = HomeFrame(size: geo.size, minY: geo.frame(in: .global).minY)
            let viewport = latch.viewport(live: live, pathIsEmpty: app.path.isEmpty)
            let accessibilitySize: Bool = dynamicTypeSize.isAccessibilitySize
            let allowance: CGFloat = HomeMetrics.titleBarAllowance(regularWidth: sizeClass == .regular,
                                                                   accessibilitySize: accessibilitySize)
            let metrics = HomeMetrics(size: viewport.size, accessibilitySize: accessibilitySize,
                                      compactHero: app.recent == nil, titleBarAllowance: allowance)
            ScrollView {
                page(metrics)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(alignment: .topLeading) {
                if app.config.homeProbe {
                    HomeProbeLabel(text: HomeProbe.label(viewport: viewport, live: live, metrics: metrics,
                                                         allowance: allowance, latch: latch, trace: probeTrace))
                }
            }
            .padding(.top, viewport.top)
            .padding(.bottom, viewport.bottom)
        }
        // Only feeds the latch (which frame is the bar-visible one); never the layout of the same pass.
        .onGeometryChange(for: HomeFrame.self, of: { (proxy: GeometryProxy) -> HomeFrame in
            return HomeFrame(size: proxy.size, minY: proxy.frame(in: .global).minY)
        }, action: { (frame: HomeFrame) in
            let empty: Bool = app.path.isEmpty
            latch.record(frame, pathIsEmpty: empty)
            if app.config.homeProbe {
                probeTrace.append(kind: "F", empty: empty, frame: frame,
                                  viewportHeight: latch.viewport(live: frame, pathIsEmpty: empty).size.height)
            }
        })
        // The hold is armed from the navigation state (a push), not from a frame callback: a push with no changed
        // frame while pushed must still hold the latch through the commit (N1).
        .onChange(of: app.path.isEmpty, initial: true) { _, isEmpty in
            latch.navigate(pathIsEmpty: isEmpty)
            if app.config.homeProbe {
                probeTrace.append(kind: "N", empty: isEmpty, frame: latch.last,
                                  viewportHeight: probeViewportHeight(pathIsEmpty: isEmpty))
            }
        }
        // The settle wait belongs to one revision (every frame report and navigation change makes a new one, which
        // cancels this task and starts another). After `settleSeconds` of quiet, `settle(revision:)` CONFIRMS: it ends
        // the hold only on the latch itself or on a frame the latch cannot describe, never on a "latch + clear strip"
        // frame (R2: the cap adopts that one). It ignores a stale wait even if cancellation did not stop it.
        .task(id: latch.revision) {
            guard app.path.isEmpty, latch.holding else {
                return
            }
            let revision: Int = latch.revision
            try? await Task.sleep(for: .seconds(HomeLayoutLatch.settleSeconds))
            if Task.isCancelled {
                return
            }
            // The live path, read after the sleep: the model may have re-pushed before any observer saw it (B4-2).
            let wasHolding: Bool = latch.holding
            latch.settle(revision: revision, pathIsEmpty: app.path.isEmpty)
            noteHoldEnded(kind: "S", wasHolding: wasHolding)
        }
        // The commit starts a cap wait so continuous frame reports cannot keep the quiet wait pending indefinitely.
        // The cap token allows one restart per commit when the latch frame is seen again (B5-1).
        .task(id: latch.capToken) {
            guard app.path.isEmpty, latch.holding else {
                return
            }
            let token: Int = latch.capToken
            try? await Task.sleep(for: .seconds(HomeLayoutLatch.maxHoldSeconds))
            if Task.isCancelled {
                return
            }
            let wasHolding: Bool = latch.holding
            latch.expire(capToken: token, pathIsEmpty: app.path.isEmpty)
            noteHoldEnded(kind: "X", wasHolding: wasHolding)
        }
        .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.home) }
        // Always set: it names the page for the back button and VoiceOver, whoever draws the title.
        .navigationTitle(S.appTitle)
        .toolbarTitleDisplayMode(titleInBarRow ? ToolbarTitleDisplayMode.inline : ToolbarTitleDisplayMode.large)
        .toolbarRole(titleInBarRow ? ToolbarRole.editor : ToolbarRole.automatic)
        .toolbar { titleItem }
        // UI tests only (`-uitest-home-title hidden`): no navigation bar, the pre-F1a chrome, to measure the allowance.
        .homeTitleProbe(hidden: app.config.homeTitleHidden)
        .sheet(isPresented: $showsCustom) {
            customSheet
        }
        .onChange(of: app.quickActionToken) { _, _ in
            // A home-screen quick action (APP-14) closes the 自定义 sheet before it navigates.
            showsCustom = false
        }
        .onAppear {
            // Polish P6 (B4): an interactive swipe-back brings the home on screen while the game is still there and
            // unpaused; the 「继续」 card shows its board from the start instead of changing once the game has gone.
            app.refreshRecentFromMemory()
        }
    }

    // MARK: - Title

    /// Whether 「数独」 stands in the bar row (`HomeMetrics.titleInBarRow`). The bar is visible either way. With the title
    /// in the row it is as high, and in the same title mode, as on the pushed screens, so nothing flips during a swipe
    /// back (APP-20).
    private var titleInBarRow: Bool {
        return HomeMetrics.titleInBarRow(regularWidth: sizeClass == .regular,
                                         accessibilitySize: dynamicTypeSize.isAccessibilitySize)
    }

    /// The title in the bar row, Apple's way of putting a large title there (sample "Wishlist"): a `.title` item takes
    /// the place of the text of `navigationTitle`, and the editor role puts it at the leading edge. Not `.inlineLarge`
    /// with a `.largeTitle` item: UIKit's container for large titles clips (seen on iOS 27), which could cut off the
    /// lowered glyphs; the one for `.title` does not.
    @ToolbarContentBuilder
    private var titleItem: some ToolbarContent {
        if titleInBarRow {
            ToolbarItem(placement: ToolbarItemPlacement.title) {
                HomeTitle()
            }
        }
    }

    // MARK: - UI-test probe

    /// The viewport height of the last reported frame for the probe trace (0 before any frame).
    private func probeViewportHeight(pathIsEmpty empty: Bool) -> CGFloat {
        guard let frame = latch.last else {
            return 0
        }
        return latch.viewport(live: frame, pathIsEmpty: empty).size.height
    }

    /// Appends an `S` (settle) or `X` (cap expiry) probe event when that call ended the hold.
    private func noteHoldEnded(kind: Character, wasHolding: Bool) {
        guard app.config.homeProbe, wasHolding, !latch.holding else {
            return
        }
        let empty: Bool = app.path.isEmpty
        probeTrace.append(kind: kind, empty: empty, frame: latch.last,
                          viewportHeight: probeViewportHeight(pathIsEmpty: empty))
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
                              killer: app.settings.killerCustom,
                              minefield: app.settings.minefieldCustom)
            .environment(app)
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
                        vertical: m.wide, large: m.regular, mode: app.selectedMode, motion: modeMotion,
                        action: { app.startHero() })
    }

    // MARK: - Mode switch

    /// The mode switch animates (polish P6, B3); off (Reduce Motion, still UI tests) the new mode is there at once.
    private var modeMotion: Bool {
        return BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config)
    }

    /// One transaction moves the thumb, the counts, their rings and the start card in the time of the mesh cross-fade
    /// (`MeshMotion`, 0.35 s), which `MeshBackground` runs itself.
    private func switchMode(to mode: GameMode) {
        withAnimation(MeshMotion.animation(modeMotion)) {
            app.selectMode(mode)
        }
    }

    /// Classic / killer / minefield (K-M18, minefield M6): the Liquid Glass switch `GlassModeSwitch` (APP-11, all glass
    /// calls in `GlassStyles.swift`): a glass capsule track and a tinted interactive glass thumb that morphs between
    /// the three segments, the labels drawn above the glass. Same 48 / 60 pt height as before
    /// (`HomeMetrics.switchHeight`). The segments' identifiers are `mode_classic` / `mode_killer` / `mode_minefield`; a
    /// tap goes through `app.selectMode` (persists the mode). The label size stops at `.xxxLarge` (as the game's timer
    /// capsule), so four characters still fit a third of the switch at the accessibility sizes.
    private func modeSwitch(_ m: HomeMetrics) -> some View {
        let segments: [GlassSwitchSegment<GameMode>] = [
            GlassSwitchSegment<GameMode>(value: GameMode.classic, title: S.modeName(GameMode.classic),
                                         identifier: "mode_" + GameMode.classic.rawValue),
            GlassSwitchSegment<GameMode>(value: GameMode.killer, title: S.modeName(GameMode.killer),
                                         identifier: "mode_" + GameMode.killer.rawValue),
            GlassSwitchSegment<GameMode>(value: GameMode.minefield, title: S.modeName(GameMode.minefield),
                                         identifier: "mode_" + GameMode.minefield.rawValue)
        ]
        return GlassModeSwitch<GameMode>(segments: segments,
                                         selection: app.selectedMode,
                                         height: m.switchHeight,
                                         font: m.regular ? Font.title3.weight(.semibold) : Font.headline,
                                         tint: Theme.prominentTint,
                                         select: { (mode: GameMode) in
                                             switchMode(to: mode)
                                         })
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: - Tiles

    /// The six tiles in one `GlassGroup(spacing: 0)` (polish P5, C5): their glass renders together; spacing 0 keeps
    /// the shapes from merging.
    private func tileGrid(_ m: HomeMetrics) -> some View {
        return GlassGroup(spacing: 0) {
            tileStack(m)
        }
    }

    @ViewBuilder
    private func tileStack(_ m: HomeMetrics) -> some View {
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
            // The count rolls with the switch, as the 无限 tile's figures do.
            .contentTransition(BoardMotion.countTransition(modeMotion, remaining: done))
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

/// 「数独」 in the navigation bar's row (iPhone, `HomeMetrics.titleInBarRow`): in the size and weight of the system's
/// large title, at the bar's leading margin, `HomeMetrics.titleDrop` lower than the system would put it. The drop is an
/// offset: it moves the glyphs and the frame VoiceOver shows, not the item's layout, so the bar keeps its height.
struct HomeTitle: View {
    var body: some View {
        Text(S.appTitle)
            .font(Font.largeTitle.weight(.bold))
            .lineLimit(1)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home_title")
            .frame(maxWidth: .infinity, alignment: .leading)
            .offset(y: HomeMetrics.titleDrop)
    }
}
