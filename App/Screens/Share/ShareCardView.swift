import SwiftUI
import SudokuCore

/// Explicit colours of the share card for one appearance. Nothing here reads the environment or the asset
/// catalog: `ImageRenderer` draws the card outside the app's view tree (improvement plan C, "Rendering").
struct ShareCardPalette {
    let dark: Bool

    /// Text and given digits.
    var primary: Color {
        return dark ? Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 1)
            : Color(.sRGB, red: 0.07, green: 0.07, blue: 0.09, opacity: 1)
    }

    /// Wordmark, counts that earned no star, unlit stars.
    var secondary: Color {
        return primary.opacity(dark ? 0.62 : 0.55)
    }

    /// The player's digits: the two values of the `AccentColor` asset (#2F6FED light, #6EA0FF dark).
    var accent: Color {
        return dark ? Color(.sRGB, red: 0x6E / 255.0, green: 0xA0 / 255.0, blue: 0xFF / 255.0, opacity: 1)
            : Color(.sRGB, red: 0x2F / 255.0, green: 0x6F / 255.0, blue: 0xED / 255.0, opacity: 1)
    }

    var gold: Color {
        return VictoryPalette.gold(dark: dark)
    }

    /// The opaque panel on the mesh.
    var panel: Color {
        return dark ? Color(.sRGB, red: 0.11, green: 0.11, blue: 0.13, opacity: 1)
            : Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 1)
    }

    /// The board's own background (the game board's: white, black in dark appearance).
    var board: Color {
        return dark ? Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 1)
            : Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 1)
    }

    /// `Theme.thinLine` / `Theme.boxLine` with the explicit primary.
    var thinLine: Color {
        return primary.opacity(0.18)
    }

    var boxLine: Color {
        return primary.opacity(0.85)
    }

    /// Minefield beads and their highlight dot: the game board's fixed ink colours of the appearance.
    var bead: Color {
        return MineGlyph.ink(dark: dark)
    }

    var beadHighlight: Color {
        return MineGlyph.highlight(dark: dark)
    }
}

/// How the card's background is drawn. `.mesh` is the app's `MeshGradient` look; `.linear` is the fallback of
/// plan C if `MeshGradient` does not draw under `ImageRenderer` (the same `MeshPalette` colours).
enum ShareCardBackdrop {
    case mesh
    case linear
}

/// Fixed measures of the card, in points (design size 360 × 450, rendered at scale 3).
enum ShareCardMetrics {
    static let size: CGSize = CGSize(width: 360, height: 450)
    /// Inset of the opaque panel from the card edges (the mesh shows around it).
    static let panelInset: CGFloat = 12
    static let panelRadius: CGFloat = 24
    /// One board cell; the board is 9 × 31 = 279 pt.
    static let cell: CGFloat = 31
    static let board: CGFloat = cell * 9
    static let boardRadius: CGFloat = Theme.boardCornerRadius

    // The rows and gaps use 417 of the panel's 426 pt.
    static let titleHeight: CGFloat = 24
    static let titleGap: CGFloat = 10
    static let boardGap: CGFloat = 12
    static let timeHeight: CGFloat = 40
    static let timeGap: CGFloat = 8
    static let statsHeight: CGFloat = 22
    static let footerGap: CGFloat = 4
    static let footerHeight: CGFloat = 18

    static let titleFont: CGFloat = 17
    static let timeFont: CGFloat = 34
    static let trophyFont: CGFloat = 20
    static let starFont: CGFloat = 20
    static let statFont: CGFloat = 15
    static let wordmarkFont: CGFloat = 13
}

/// The share card (improvement plan C, slice S1): a fixed 360 × 450 pt opaque picture of one finished game.
/// Title, the solved board (givens primary, the player's digits accent, killer cages and sums; minefield: the clues
/// and the mines as ink beads), the time (gold with a trophy for a record), the three stars, hints / mistakes /
/// streak, and the wordmark. No date, no URL, nothing about the person or the device.
///
/// Made for `ImageRenderer` (`ShareCardRenderer`): no glass, no material, explicit colours and colour scheme, fixed
/// font sizes (Dynamic Type does not reach into the image), no accessibility of its own (the rendered image
/// carries `ShareCardRenderer.spokenSummary`). Texts come from `S`, which resolves the app language itself.
struct ShareCardView: View {
    let facts: ShareCardFacts
    let dark: Bool
    var backdrop: ShareCardBackdrop = ShareCardBackdrop.mesh

    private var palette: ShareCardPalette {
        return ShareCardPalette(dark: dark)
    }

    var body: some View {
        let colors: ShareCardPalette = palette
        ZStack {
            background
            RoundedRectangle(cornerRadius: ShareCardMetrics.panelRadius, style: .continuous)
                .fill(colors.panel)
                .padding(ShareCardMetrics.panelInset)
            VStack(spacing: 0) {
                title
                    .frame(width: ShareCardMetrics.board, height: ShareCardMetrics.titleHeight)
                board
                    .padding(.top, ShareCardMetrics.titleGap)
                timeRow
                    .frame(width: ShareCardMetrics.board, height: ShareCardMetrics.timeHeight)
                    .padding(.top, ShareCardMetrics.boardGap)
                statsRow
                    .frame(width: ShareCardMetrics.board, height: ShareCardMetrics.statsHeight)
                    .padding(.top, ShareCardMetrics.timeGap)
                footer
                    .frame(width: ShareCardMetrics.board, height: ShareCardMetrics.footerHeight)
                    .padding(.top, ShareCardMetrics.footerGap)
            }
        }
        .frame(width: ShareCardMetrics.size.width, height: ShareCardMetrics.size.height)
        .clipped()
        .environment(\.colorScheme, dark ? ColorScheme.dark : ColorScheme.light)
        .environment(\.dynamicTypeSize, DynamicTypeSize.large)
        .environment(\.layoutDirection, LayoutDirection.leftToRight)
        .accessibilityHidden(true)
    }

    // MARK: - Background

    /// The mode's mesh colours (style `.home`), opaque. The linear gradient of the same colours always lies under
    /// the mesh, so the card has its tint even where a `MeshGradient` would draw nothing.
    private var background: some View {
        let rgb: [MeshPalette.RGB] = MeshPalette.meshRGB(mode: facts.mode, style: BackgroundStyle.home, dark: dark)
        let colors: [Color] = rgb.map { (value: MeshPalette.RGB) -> Color in MeshPalette.color(value) }
        let useMesh: Bool = backdrop == ShareCardBackdrop.mesh && colors.count == 9
        return ZStack {
            MeshPalette.color(MeshPalette.base(dark: dark))
            if colors.count == 9 {
                LinearGradient(colors: [colors[0], colors[4], colors[8]], startPoint: UnitPoint.topLeading,
                               endPoint: UnitPoint.bottomTrailing)
            }
            if useMesh {
                MeshGradient(width: 3, height: 3, points: MeshBackground.points, colors: colors)
            }
        }
    }

    // MARK: - Rows

    /// 「经典 · 简单 · 3」.
    private var title: some View {
        return Text(verbatim: S.historyTitle(facts.request))
            .font(.system(size: ShareCardMetrics.titleFont, weight: .semibold))
            .foregroundStyle(palette.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var board: some View {
        let colors: ShareCardPalette = palette
        let card: ShareCardFacts = facts
        let isDark: Bool = dark
        let cell: CGFloat = ShareCardMetrics.cell
        let side: CGFloat = ShareCardMetrics.board
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: ShareCardMetrics.boardRadius, style: .continuous)
        return ZStack {
            colors.board
            Canvas { context, _ in
                BoardOverlay.drawGrid(in: &context, side: cell, thin: colors.thinLine, thick: colors.boxLine)
                if card.mode == GameMode.minefield {
                    // Never `drawDigits`: a minefield solution holds the codes 1 (mine) and 2 (safe), not digits.
                    ShareCardView.drawMinefield(in: &context, facts: card, cell: cell, colors: colors)
                } else {
                    if card.hasCages {
                        BoardOverlay.drawCages(in: &context, cages: card.cages, cageOf: card.cageOf, side: cell,
                                               dark: isDark)
                    }
                    ShareCardView.drawDigits(in: &context, facts: card, cell: cell, given: colors.primary,
                                             player: colors.accent)
                }
            }
            .frame(width: side, height: side)
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(colors.boxLine, lineWidth: 1.5)
        }
    }

    /// The solved minefield, sized like the game board (`MineCellView`): the clue of every open cell in one colour (0 in
    /// the secondary colour) and an ink bead on every mine, a hint's mines included (the card never tells hints apart).
    /// The other safe cells stay blank, without rings. Missing or malformed data draws nothing: just the grid.
    nonisolated static func drawMinefield(in context: inout GraphicsContext, facts: ShareCardFacts, cell: CGFloat,
                                          colors: ShareCardPalette) {
        if facts.mineLayout.count != 81 || facts.clueNumbers.count != 81 { return }
        let mines: [UInt8] = facts.mineLayout.map { (mine: Bool) -> UInt8 in mine ? MineRules.mineValue : 0 }
        MiniBoardView.drawMinefield(in: &context, values: mines, clues: facts.clueNumbers, cell: cell, muted: false,
                                    ink: colors.bead, digitRatio: MineGlyph.digitRatio, digit: colors.primary,
                                    zero: colors.secondary, highlight: colors.beadHighlight)
    }

    /// The solved grid, sized and placed like the game board's digits (`CellView.digit`: smaller and a little lower
    /// in killer cells, below the cage sum).
    nonisolated static func drawDigits(in context: inout GraphicsContext, facts: ShareCardFacts, cell: CGFloat,
                                       given: Color, player: Color) {
        if facts.digits.count < 81 { return }
        let killer: Bool = facts.hasCages
        let fontSize: CGFloat = killer ? cell * 0.50 : cell * 0.56
        let offsetY: CGFloat = killer ? cell * 0.06 : 0
        for i in 0..<81 {
            let value: UInt8 = facts.digits[i]
            if value == 0 { continue }
            let isGiven: Bool = i < facts.givens.count ? facts.givens[i] : true
            let label: Text = Text(verbatim: String(value))
                .font(.system(size: fontSize, weight: isGiven ? Font.Weight.semibold : Font.Weight.medium,
                              design: .rounded))
                .foregroundStyle(isGiven ? given : player)
            let resolved: GraphicsContext.ResolvedText = context.resolve(label)
            let x: CGFloat = (CGFloat(i % 9) + 0.5) * cell
            let y: CGFloat = (CGFloat(i / 9) + 0.5) * cell + offsetY
            context.draw(resolved, at: CGPoint(x: x, y: y), anchor: UnitPoint.center)
        }
    }

    /// The time on the left (gold with the trophy for a record), the three stars on the right.
    private var timeRow: some View {
        let colors: ShareCardPalette = palette
        let record: Bool = facts.celebratesRecord
        return HStack(alignment: .center, spacing: 6) {
            if record {
                Image(systemName: "trophy.fill")
                    .font(.system(size: ShareCardMetrics.trophyFont, weight: .semibold))
                    .foregroundStyle(colors.gold)
            }
            Text(verbatim: TimeFormat.clock(facts.seconds))
                .font(.system(size: ShareCardMetrics.timeFont, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(record ? colors.gold : colors.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                star(0)
                star(1)
                star(2)
            }
            .fixedSize()
        }
    }

    private func star(_ index: Int) -> some View {
        let earned: Bool = index < facts.stars.count ? facts.stars[index] : false
        return Image(systemName: earned ? "star.fill" : "star")
            .font(.system(size: ShareCardMetrics.starFont, weight: .semibold))
            .foregroundStyle(earned ? palette.gold : palette.secondary)
    }

    /// Icon + number for hints, mistakes, and the streak of an infinite game.
    /// Icons as on the victory card: gold when the value earned its star, a gold filled flame for a new best streak.
    private var statsRow: some View {
        let colors: ShareCardPalette = palette
        return HStack(alignment: .center, spacing: 16) {
            stat(icon: "lightbulb", tint: facts.hints == 0 ? colors.gold : colors.secondary, value: facts.hints)
            stat(icon: "xmark", tint: facts.mistakes == 0 ? colors.gold : colors.secondary, value: facts.mistakes)
            if let streak = facts.streak {
                let best: Bool = facts.celebratesStreak
                stat(icon: best ? "flame.fill" : "flame",
                     tint: best ? colors.gold : (streak > 0 ? colors.accent : colors.secondary), value: streak)
            }
            Spacer(minLength: 8)
        }
    }

    private var footer: some View {
        return Text(verbatim: S.appTitle)
            .font(.system(size: ShareCardMetrics.wordmarkFont, weight: .semibold))
            .foregroundStyle(palette.secondary)
            .lineLimit(1)
            .fixedSize()
    }

    private func stat(icon: String, tint: Color, value: Int) -> some View {
        return HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: ShareCardMetrics.statFont, weight: .semibold))
                .foregroundStyle(tint)
            Text(verbatim: String(value))
                .font(.system(size: ShareCardMetrics.statFont, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.primary)
                .lineLimit(1)
        }
        .fixedSize()
    }
}
