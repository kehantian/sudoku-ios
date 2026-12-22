import SwiftUI
import SudokuCore

/// Numbered level list of one (mode, preset), PLAN-v2 §3.2: glass summary header (`levels_header`), 300 plain
/// tiles (no glass of their own: far too many) that lie on one glass tray in light (polish P3), 下一关 in a bottom
/// band below the list and the ∞ toolbar button (`levels_random`).
struct LevelGridView: View {
    let mode: GameMode
    let preset: Preset

    @Environment(AppModel.self) private var app

    private let columns: [GridItem] = [GridItem(.adaptive(minimum: 64), spacing: 10)]

    /// The tray reaches this far past the tiles on every side (half the 16 pt page margin and header gap), so the
    /// tiles keep their frames; its corners are concentric with theirs.
    private static let trayOutset: CGFloat = 8

    /// Gap between 下一关 and the bottom edge of the screen, equal to its side margin. The docked band ignores the
    /// bottom safe area (34 pt on an iPhone, 20 pt on an iPad); the home indicator ends about 13 pt above the edge.
    private static let nextBottomGap: CGFloat = 20

    /// The band ignores the bottom safe area only while 下一关 exists; without it the list keeps the system inset.
    private var dockEdges: Edge.Set {
        return app.progress.nextLevel(mode: mode, preset: preset) == nil ? [] : Edge.Set.bottom
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Array(1...LevelCatalog.levelCount), id: \.self) { level in
                            levelButton(level)
                        }
                    }
                    .glassTray(cornerRadius: LevelCell.cornerRadius + LevelGridView.trayOutset,
                               outset: LevelGridView.trayOutset)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .softScrollEdges(Edge.Set.bottom)
            nextButton
        }
        .ignoresSafeArea(.container, edges: dockEdges)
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

    private var header: some View {
        let done: Int = app.progress.completedCount(mode: mode, preset: preset)
        let fastest: Int? = app.progress.fastestSeconds(mode: mode, preset: preset)
        let sum: Int = app.progress.sumBestSeconds(mode: mode, preset: preset)
        return LevelsHeader(done: done, total: LevelCatalog.levelCount, fastest: fastest, sum: sum)
    }

    @ViewBuilder
    private var nextButton: some View {
        if let next = app.progress.nextLevel(mode: mode, preset: preset) {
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
            app.startLevel(mode: mode, preset: preset, level: level)
        } label: {
            LevelCell(level: level, record: record, isCurrent: isCurrent)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("level_" + String(level))
    }
}

/// Level list header (glass card, 72 pt): progress ring + done/total, fastest time, total of the best times.
/// Icons and numbers only; one accessibility element with a Chinese label.
struct LevelsHeader: View {
    let done: Int
    let total: Int
    let fastest: Int?
    let sum: Int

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
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                ProgressRing(fraction: fraction, lineWidth: 4)
                    .frame(width: 32, height: 32)
                Text(verbatim: String(done) + "/" + String(total))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            figure(icon: "stopwatch", text: fastestText)
                .frame(maxWidth: .infinity, alignment: .center)
            figure(icon: "sum", text: TimeFormat.clock(sum))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(Font.headline.monospacedDigit())
        .foregroundStyle(Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .glassCard(cornerRadius: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.levelsHeaderLabel(done: done, total: total, fastest: fastest, sum: sum))
        .accessibilityIdentifier("levels_header")
    }

    private func figure(icon: String, text: String) -> some View {
        return HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(Color.secondary)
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
        .frame(maxWidth: .infinity, minHeight: 64)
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
            .minimumScaleFactor(0.6)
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
