import SwiftUI
import SudokuCore

/// Home hero card (PLAN-v2 §2.1): with a save, a mini board of the most recent slot, "继续", the game line,
/// elapsed time and fill ring (`home_resume`); without one, a decorative preview, "开始" and the line of the
/// game it starts (`home_start`). `vertical` (iPad landscape) puts the board on top.
/// B7 polish: in the tall variants the start card is shorter (`HomeMetrics.compactHero`), its titles are centred
/// next to a smaller preview, and the preview shows a faint decorative digit pattern instead of an empty grid.
struct HomeHero: View {
    /// The most recent save, or nil (start state).
    let summary: SaveSummary?
    /// "经典 · 简单 · 12".
    let line: String
    let height: CGFloat
    let boardSide: CGFloat
    let vertical: Bool
    let large: Bool
    /// Without a save: the decorative preview is a minefield board (the selected mode is minefield, M6).
    let minefield: Bool
    let action: () -> Void

    init(summary: SaveSummary?, line: String, height: CGFloat, boardSide: CGFloat, vertical: Bool, large: Bool,
         minefield: Bool = false, action: @escaping () -> Void) {
        self.summary = summary
        self.line = line
        self.height = height
        self.boardSide = boardSide
        self.vertical = vertical
        self.large = large
        self.minefield = minefield
        self.action = action
    }

    private static let cornerRadius: CGFloat = 28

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

    private var badgeSide: CGFloat {
        return min(max(boardSide * 0.24, 30), 64)
    }

    private var board: some View {
        var values: [UInt8] = summary?.values ?? HomeHero.decorativeValues
        let givens: [Bool] = summary?.givens ?? []
        var clues: [Int8] = summary?.clues ?? []
        if summary == nil && minefield {
            values = HomeHero.decorativeMineValues
            clues = HomeHero.decorativeMineClues
        }
        let badge: CGFloat = badgeSide
        return MiniBoardView(values: values, givens: givens, side: boardSide, muted: summary == nil, clues: clues)
            .shadow(color: Color.black.opacity(0.10), radius: 8, x: 0, y: 3)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "play.fill")
                    .font(.system(size: badge * 0.4, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: badge, height: badge)
                    .glassClearBadge()
                    .padding(max(4, boardSide * 0.04))
                    .accessibilityHidden(true)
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

    private var titles: some View {
        VStack(alignment: .leading, spacing: large ? 6 : 2) {
            Text(actionTitle)
                .font(large ? Font.largeTitle.weight(.bold) : Font.title2.weight(.bold))
                .foregroundStyle(Color.primary)
            Text(verbatim: line)
                .font(large ? Font.title3 : Font.subheadline)
                .foregroundStyle(Color.secondary)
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
