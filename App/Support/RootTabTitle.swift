import SwiftUI
import SudokuCore

/// The titles of the four root tabs (数独, 记录, 教学, 更多): the one place that says where they stand and how they look,
/// so that they are level on every tab (KT: 「首页位置满意，顺手把记录、教学、更多三个 Tab 的标题高度也齐平一下」).
/// `rootTabTitle(_:)` sets the title of a tab; a tab that shows a list also takes `rootTabListPage(mode:)`.
enum RootTabTitle {
    /// How far a title stands below the place the system gives it in the bar row. The system centres it on the row's
    /// buttons, 22 pt under the status bar; the root tabs have no buttons there, and the title crowded the clock (KT on
    /// the home: 「"数独"需要在略微往下一点」). 12 pt lower it stands where it did in the layout KT had approved (tab T5),
    /// and its glyphs still lie inside the 54 pt row. It is no part of any layout: neither the bar nor the page moves.
    static let drop: CGFloat = 12

    /// Clear height between the bar row and the first section of a list under a title in that row. The first card then
    /// starts level with the home's hero (iPhone 17: 132 and 131 pt) and 20 pt below the glyphs. The system would leave
    /// about 34 pt here (0 under a title in a row of its own).
    static let listTopMargin: CGFloat = 16

    /// Where a title stands: in the bar row (true, `RootTabTitleLabel`) or in a row of its own below it (false, the
    /// system's large title). On iPhone the root tabs have nothing else for the bar row; on iPad the tab bar is in it.
    /// At accessibility type sizes the title keeps its own row, which can grow with it.
    static func inBarRow(regularWidth: Bool, accessibilitySize: Bool) -> Bool {
        return !regularWidth && !accessibilitySize
    }

    static func text(_ tab: AppTab) -> String {
        switch tab {
        case .play:
            return S.appTitle
        case .history:
            return S.tabHistory
        case .learn:
            return S.tabLearn
        case .more:
            return S.more
        }
    }

    /// Of the title in the bar row; the system's large title has none.
    static func identifier(_ tab: AppTab) -> String {
        switch tab {
        case .play:
            return "home_title"
        case .history:
            return "history_title"
        case .learn:
            return "learn_title"
        case .more:
            return "more_title"
        }
    }
}

extension View {
    /// The title of a root tab, on the root view of its navigation stack.
    func rootTabTitle(_ tab: AppTab) -> some View {
        return self.modifier(RootTabTitleModifier(tab: tab))
    }

    /// The page behind the list of a root tab, and how that list meets the title above it.
    func rootTabListPage(mode: GameMode) -> some View {
        return self.modifier(RootTabListPage(mode: mode))
    }
}

/// The title of a root tab (`RootTabTitle.inBarRow` decides where it stands). The bar is visible either way. With the
/// title in the row it is as high, and in the same title mode, as on the pushed screens, so nothing flips during a
/// swipe back (APP-20).
///
/// In the row it is Apple's way of putting a large title there (sample "Wishlist"): a `.title` item takes the place of
/// the text of `navigationTitle`, and the editor role puts it at the leading edge. Not `.inlineLarge` with a
/// `.largeTitle` item: UIKit's container for large titles clips (seen on iOS 27), which could cut off the lowered
/// glyphs; the one for `.title` does not. The title stays in the row while the page scrolls.
struct RootTabTitleModifier: ViewModifier {
    let tab: AppTab

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var inBarRow: Bool {
        return RootTabTitle.inBarRow(regularWidth: sizeClass == .regular,
                                     accessibilitySize: dynamicTypeSize.isAccessibilitySize)
    }

    func body(content: Content) -> some View {
        content
            // Always set: it names the page for the back button and VoiceOver, whoever draws the title.
            .navigationTitle(RootTabTitle.text(tab))
            .toolbarTitleDisplayMode(inBarRow ? ToolbarTitleDisplayMode.inline : ToolbarTitleDisplayMode.large)
            .toolbarRole(inBarRow ? ToolbarRole.editor : ToolbarRole.automatic)
            .toolbar { titleItem }
    }

    @ToolbarContentBuilder
    private var titleItem: some ToolbarContent {
        if inBarRow {
            ToolbarItem(placement: ToolbarItemPlacement.title) {
                RootTabTitleLabel(tab: tab)
            }
        }
    }
}

/// A root tab's title in the navigation bar's row: in the size and weight of the system's large title, at the bar's
/// leading margin, `RootTabTitle.drop` lower than the system would put it. The drop is an offset: it moves the glyphs
/// and the frame VoiceOver shows, not the item's layout, so the bar keeps its height.
struct RootTabTitleLabel: View {
    let tab: AppTab

    var body: some View {
        Text(RootTabTitle.text(tab))
            .font(Font.largeTitle.weight(.bold))
            .lineLimit(1)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(RootTabTitle.identifier(tab))
            .frame(maxWidth: .infinity, alignment: .leading)
            .offset(y: RootTabTitle.drop)
    }
}

/// The page of 记录, 教学 and 更多. Under a title in the bar row the list starts `RootTabTitle.listTopMargin` below the
/// bar, and what scrolls up fades out in that margin (`RootTabTitleCover`). Under the system's large title (iPad,
/// accessibility type sizes) both are left to the system.
struct RootTabListPage: ViewModifier {
    let mode: GameMode

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var inBarRow: Bool {
        return RootTabTitle.inBarRow(regularWidth: sizeClass == .regular,
                                     accessibilitySize: dynamicTypeSize.isAccessibilitySize)
    }

    func body(content: Content) -> some View {
        list(content)
            .background { PageBackground(mode: mode, style: BackgroundStyle.list) }
            .overlay {
                if inBarRow {
                    RootTabTitleCover(mode: mode)
                }
            }
    }

    @ViewBuilder
    private func list(_ content: Content) -> some View {
        if inBarRow {
            content.contentMargins(.top, RootTabTitle.listTopMargin, for: .scrollContent)
        } else {
            content
        }
    }
}

/// Keeps what scrolls under the bar row off the title: the page itself once more, above the list, opaque down to the
/// bar's lower edge and fading out over the list's top margin. Nothing is drawn there at rest, so it does not show
/// until the list scrolls, and then the rows dissolve into the page.
///
/// The system's soft edge effect alone is made for a title in the middle of the row: 34 to 50 pt below the status bar,
/// where the lower half of ours stands, rows keep 30 to 60 % of their contrast (`19-history-end`, iPhone 17). Its hard
/// style would hide them behind a plate with a line under it, on a page that has neither.
struct RootTabTitleCover: View {
    let mode: GameMode

    var body: some View {
        GeometryReader { geo in
            let bar: CGFloat = geo.safeAreaInsets.top
            PageBackground(mode: mode, style: BackgroundStyle.list)
                .mask(alignment: .top) {
                    VStack(spacing: 0) {
                        Color.black
                            .frame(height: bar)
                        LinearGradient(colors: [Color.black, Color.clear], startPoint: UnitPoint.top,
                                       endPoint: UnitPoint.bottom)
                            .frame(height: RootTabTitle.listTopMargin)
                        Spacer(minLength: 0)
                    }
                }
                // Outermost: the page and its mask both span the whole screen, like the page behind the list.
                .ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
