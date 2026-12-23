import SwiftUI
import SudokuCore

/// Home hero card (PLAN-v2 §2.1): with a save, a mini board of the most recent slot, "继续", the game line,
/// elapsed time and fill ring (`home_resume`); without one, a decorative preview, "开始" and the line of the
/// game it starts (`home_start`). `vertical` (iPad landscape) puts the board on top.
/// B7 polish: in the tall variants the start card is shorter (`HomeMetrics.compactHero`), its titles are centred
/// next to a smaller preview, and the preview shows a faint decorative digit pattern instead of an empty grid.
/// Polish P4 (A7, KT's decision D2 = A): nothing covers the board any more, the play symbol stands beside the title;
/// a killer save and the killer preview show their cages.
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
        return arrangement
            .padding(cardPadding)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(shape)
            .glassCard(cornerRadius: HomeHero.cornerRadius, interactive: true)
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

    /// The action with the play symbol beside it, and the game line. The symbol stops growing at `.xxxLarge` and the
    /// title may shrink a little further than the line, so the symbol never costs the title a letter.
    private var titles: some View {
        VStack(alignment: .leading, spacing: large ? 6 : 2) {
            HStack(alignment: .firstTextBaseline, spacing: large ? 10 : 6) {
                Text(actionTitle)
                    .font(titleFont)
                    .foregroundStyle(Color.primary)
                    .minimumScaleFactor(HomeHero.titleScale)
                Image(systemName: "play.fill")
                    .font(titleFont)
                    .imageScale(.small)
                    .foregroundStyle(Color.accentColor)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityHidden(true)
            }
            Text(verbatim: line)
                .font(large ? Font.title3 : Font.subheadline)
                .foregroundStyle(Color.secondary)
                .contentTransition(motion ? ContentTransition.opacity : ContentTransition.identity)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var fillRingSide: CGFloat {
        return large ? 30 : 20
    }

    private var footerFont: Font {
        return large ? Font.title3.monospacedDigit() : Font.subheadline.monospacedDigit()
    }

    @ViewBuilder
    private var clock: some View {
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

    @ViewBuilder
    private var fill: some View {
        if summary != nil {
            HStack(spacing: 6) {
                ProgressRing(fraction: fillFraction, lineWidth: large ? 4 : 3)
                    .frame(width: fillRingSide, height: fillRingSide)
                Text(verbatim: S.percent(fillFraction))
                    .font(footerFont)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
        }
    }
}
