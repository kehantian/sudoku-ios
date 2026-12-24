import SwiftUI
import SudokuCore

/// Home hero card (PLAN-v2 §2.1): with a save, a mini board of the most recent slot, "继续", the game line,
/// elapsed time and fill ring (`home_resume`); without one, a decorative preview, "开始" and the line of the
/// game it starts (`home_start`). `vertical` (iPad landscape) puts the board on top.
/// B7 polish: in the tall variants the start card is shorter (`HomeMetrics.compactHero`), its titles are centred
/// next to a smaller preview, and the preview shows a faint decorative digit pattern instead of an empty grid.
/// Polish P4 (A7, KT's decision D2 = A): nothing covers the board any more, the play symbol stands beside the title;
/// a killer save and the killer preview show their cages.
/// At the accessibility text sizes only the title stands beside the board: the game line, the time and the fill ring
/// get the whole width below, and the card is as tall as they need.
struct HomeHero: View {
    /// The most recent save, or nil (start state).
    let summary: SaveSummary?
    /// "经典 · 简单 · 12".
    let line: String
    let height: CGFloat
    let boardSide: CGFloat
    let vertical: Bool
    let large: Bool
    /// Without a save: the mode whose decorative preview is shown (the selected mode).
    let mode: GameMode
    /// `BoardMotion.isOn`: a mode switch cross-fades the start card's preview and line (polish P6, B3).
    let motion: Bool
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// How much larger than at the default text size the figures are.
    @ScaledMetric(relativeTo: .subheadline) private var figureScale: CGFloat = 1

    init(summary: SaveSummary?, line: String, height: CGFloat, boardSide: CGFloat, vertical: Bool, large: Bool,
         mode: GameMode, motion: Bool, action: @escaping () -> Void) {
        self.summary = summary
        self.line = line
        self.height = height
        self.boardSide = boardSide
        self.vertical = vertical
        self.large = large
        self.mode = mode
        self.motion = motion
        self.action = action
    }

    /// Also the corners the game screen zooms out of (`ZoomSource.homeCard`).
    static let cornerRadius: CGFloat = 28
    /// Smallest scale of 「继续」 / 「开始」.
    static let titleScale: CGFloat = 0.6
    /// The same at the accessibility text sizes: the largest is more than twice the default, beside the same board.
    static let largeTextTitleScale: CGFloat = 0.4

    /// The texts stand below the board (accessibility text sizes; `HomeMetrics` is never `vertical` there).
    private var isStacked: Bool {
        return dynamicTypeSize.isAccessibilitySize
    }

    private var cardPadding: CGFloat {
        return large ? 24 : 16
    }

    private var actionTitle: String {
        return summary == nil ? S.start : S.resume
    }

    private var fillFraction: Double {
        guard let save = summary else { return 0 }
        return save.progress
    }

    private var accessibilityText: String {
        if let save = summary {
            return S.heroLabel(action: actionTitle, line: line, clock: TimeFormat.clock(save.elapsedSeconds),
                               percentText: S.percent(fillFraction))
        }
        return S.heroLabel(action: actionTitle, line: line, clock: nil, percentText: nil)
    }

    var body: some View {
        GlassGroup {
            Button(action: action) {
                card
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityText)
            .accessibilityIdentifier(summary == nil ? "home_start" : "home_resume")
        }
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: HomeHero.cornerRadius, style: .continuous)
        return sized
            .contentShape(shape)
            .glassCard(cornerRadius: HomeHero.cornerRadius, interactive: true)
    }

    @ViewBuilder
    private var sized: some View {
        if isStacked {
            stacked
                .padding(cardPadding)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        } else {
            arrangement
                .padding(cardPadding)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
    }

    /// Time and ring stay in one line while both fit it whole, else each gets its own.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: large ? 16 : 12) {
            HStack(alignment: .center, spacing: large ? 24 : 16) {
                board
                title(scale: HomeHero.largeTextTitleScale)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            gameLine
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if summary != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 0) {
                        clock
                            .fixedSize()
                        Spacer(minLength: 16)
                        largeTextFill
                            .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        clock
                        largeTextFill
                    }
                    .minimumScaleFactor(0.7)
                }
            }
        }
    }

    @ViewBuilder
    private var arrangement: some View {
        if summary == nil && !vertical {
            HStack(alignment: .center, spacing: large ? 24 : 16) {
                board
                titles
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if vertical {
            VStack(alignment: .center, spacing: 16) {
                board
                HStack(alignment: .bottom, spacing: 12) {
                    titles
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 6) {
                        clock
                        fill
                    }
                }
            }
        } else {
            HStack(alignment: .center, spacing: large ? 24 : 16) {
                board
                VStack(alignment: .leading, spacing: 0) {
                    titles
                    Spacer(minLength: 4)
                    HStack(alignment: .center, spacing: 8) {
                        clock
                        Spacer(minLength: 4)
                        fill
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: boardSide)
            }
        }
    }

    // MARK: - Parts

    private var board: some View {
        return miniBoard
            .shadow(color: Color.black.opacity(0.10), radius: 8, x: 0, y: 3)
    }

    /// The saved board, else the faint preview of the selected mode.
    @ViewBuilder
    private var miniBoard: some View {
        if let save = summary {
            MiniBoardView(values: save.values, givens: save.givens, side: boardSide, clues: save.clues,
                          cages: save.cages)
        } else {
            fadingPreview
        }
    }

    /// The preview; a mode switch cross-fades the old one with the new one, in the switch's transaction. The empty grid
    /// behind them keeps the board opaque meanwhile, so only digits, cages and beads change. It ends 2 pt inside the
    /// preview's edge (whose corner radius is `MiniBoardView`'s), so at rest nothing of it shows.
    private var fadingPreview: some View {
        let edge = RoundedRectangle(cornerRadius: max(6, boardSide * 0.06), style: .continuous)
        return ZStack {
            MiniBoardView(values: [], givens: [], side: boardSide)
                .clipShape(edge.inset(by: 2))
            preview
                .id(mode)
                .transition(BoardMotion.arriveTransition(motion))
        }
        .frame(width: boardSide, height: boardSide)
    }

    private var preview: MiniBoardView {
        switch mode {
        case .classic:
            return MiniBoardView(values: HomeHero.decorativeValues, givens: [], side: boardSide, muted: true)
        case .killer:
            return MiniBoardView(values: HomeHero.decorativeKillerValues, givens: [], side: boardSide, muted: true,
                                 cages: HomeHero.decorativeKillerCages)
        case .minefield:
            return MiniBoardView(values: HomeHero.decorativeMineValues, givens: [], side: boardSide, muted: true,
                                 clues: HomeHero.decorativeMineClues)
        }
    }

    /// Start-state preview: a sparse, symmetric subset of a valid grid (decoration only, not the game it starts).
    private static let decorativeValues: [UInt8] = [
        5, 0, 0, 0, 7, 0, 0, 0, 2,
        0, 7, 0, 1, 0, 0, 0, 0, 0,
        0, 0, 8, 0, 4, 0, 5, 0, 0,
        0, 5, 0, 7, 0, 0, 0, 2, 0,
        4, 0, 0, 0, 5, 0, 0, 0, 1,
        0, 1, 0, 0, 0, 4, 0, 5, 0,
        0, 0, 1, 0, 3, 0, 2, 0, 0,
        0, 0, 0, 0, 0, 9, 0, 3, 0,
        3, 0, 0, 0, 8, 0, 0, 0, 9
    ]

    /// Killer start-state preview (polish P4, A7): the cages of the UI-test fixture board, without sums, and nine of
    /// its solution's digits in a symmetric pattern (decoration only, not the game it starts).
    static let decorativeKillerCages: [[Int]] = SamplePuzzles.killerFixture.cages.map { (cage: Cage) -> [Int] in
        return cage.cells
    }

    static let decorativeKillerValues: [UInt8] = {
        let solution: [UInt8] = SamplePuzzles.grid(SamplePuzzles.killerSolution)
        var values: [UInt8] = Array(repeating: 0, count: 81)
        for i in [4, 19, 25, 38, 40, 42, 55, 61, 76] {
            values[i] = solution[i]
        }
        return values
    }()

    /// Minefield start-state preview (M6): the clues of the UI-test fixture board with a few beads and rings
    /// (decoration only, not the game it starts).
    private static var decorativeMineClues: [Int8] {
        return MineSamplePuzzles.fixture.clues
    }

    /// Marks of the preview: beads (1) on four of the fixture's mines, rings (2) on three safe cells.
    private static var decorativeMineValues: [UInt8] {
        var values: [UInt8] = Array(repeating: 0, count: 81)
        for i in [1, 8, 40, 72] {
            values[i] = MineRules.mineValue
        }
        for i in [2, 39, 73] {
            values[i] = MineRules.safeValue
        }
        return values
    }

    private var titleFont: Font {
        return large ? Font.largeTitle.weight(.bold) : Font.title2.weight(.bold)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: large ? 6 : 2) {
            title(scale: HomeHero.titleScale)
            gameLine
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// The action with the play symbol beside it. The symbol stops growing at `.xxxLarge` and the title may shrink a
    /// little further than the game line, so the symbol never costs the title a letter.
    private func title(scale: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: large ? 10 : 6) {
            Text(actionTitle)
                .font(titleFont)
                .foregroundStyle(Color.primary)
                .minimumScaleFactor(scale)
            Image(systemName: "play.fill")
                .font(titleFont)
                .imageScale(.small)
                .foregroundStyle(Color.accentColor)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHidden(true)
        }
    }

    private var gameLine: some View {
        Text(verbatim: line)
            .font(large ? Font.title3 : Font.subheadline)
            .foregroundStyle(Color.secondary)
            .contentTransition(motion ? ContentTransition.opacity : ContentTransition.identity)
    }

    private var footerFont: Font {
        return large ? Font.title3.monospacedDigit() : Font.subheadline.monospacedDigit()
    }

    /// Not private, like `fillFigure`: `HomePreviewTests` measures both at the largest text sizes.
    @ViewBuilder
    var clock: some View {
        if let save = summary {
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .accessibilityHidden(true)
                Text(verbatim: TimeFormat.clock(save.elapsedSeconds))
            }
            .font(footerFont)
            .foregroundStyle(Color.secondary)
            .lineLimit(1)
        }
    }

    private var fill: some View {
        return fillFigure(ring: large ? 30 : 20, lineWidth: large ? 4 : 3)
    }

    /// The ring as large as the clock symbol above or beside it.
    private var largeTextFill: some View {
        let ring: CGFloat = (large ? 20 : 15) * figureScale
        return fillFigure(ring: ring, lineWidth: ring * 0.15)
    }

    @ViewBuilder
    func fillFigure(ring: CGFloat, lineWidth: CGFloat) -> some View {
        if summary != nil {
            HStack(spacing: 6) {
                ProgressRing(fraction: fillFraction, lineWidth: lineWidth)
                    .frame(width: ring, height: ring)
                Text(verbatim: S.percent(fillFraction))
                    .font(footerFont)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
        }
    }
}
