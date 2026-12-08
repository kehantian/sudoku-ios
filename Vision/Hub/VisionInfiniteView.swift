import SwiftUI
import SudokuCore

/// The Infinite picker (learn-infinite plan S1b, §4.2), pushed in the hub's navigation stack: the four classic preset
/// streams (KT decisions D-I1, D-I2: no killer, no 自定义), each with ✓ completed, the current streak and the best
/// streak (a zero streak figure is omitted), and ▶ to start or ↻ when the stream has a puzzle in progress
/// (`AppModel.hasSave`). Existing strings only (§4.5).
///
/// A tap goes to the hub (`onPlay`), which asks the session store: the disk admission decides what is played, and
/// at most one game route is appended (§3.1.5). Rows stay enabled while the last board is going away, so a tap can
/// queue. A row is disabled when its stream is unavailable for this launch (`VisionSessionStore.isInfiniteAvailable`,
/// computed in actions only: the body reads no file).
struct VisionInfiniteView: View {
    let onPlay: (Preset) -> Void

    @Environment(AppModel.self) private var app: AppModel
    @Environment(VisionSessionStore.self) private var sessions: VisionSessionStore

    /// The presets whose stream may be offered (refreshed on appearance and when the path changes).
    @State private var available: Set<Preset> = []

    static let rowHeight: CGFloat = 72

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Preset.allCases, id: \.self) { (preset: Preset) in
                row(preset)
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(S.infiniteMode)
        .onAppear {
            refresh()
        }
        .onChange(of: app.path) { _, _ in
            refresh()
        }
    }

    private func row(_ preset: Preset) -> some View {
        let difficulty: Difficulty = Difficulty.preset(preset)
        let stats: InfiniteStats = app.infinite.stats(mode: GameMode.classic, difficulty: difficulty)
        let inProgress: Bool = app.hasSave(mode: GameMode.classic, difficulty: difficulty)
        return Button {
            onPlay(preset)
        } label: {
            HStack(spacing: 20) {
                Text(S.presetName(preset))
                    .font(.title2)
                    .lineLimit(1)
                Spacer(minLength: 8)
                figure(icon: "checkmark", value: stats.completed, showsZero: true)
                figure(icon: "flame", value: stats.currentStreak, showsZero: false)
                figure(icon: "trophy", value: stats.bestStreak, showsZero: false)
                Image(systemName: inProgress ? "arrow.clockwise" : "play.fill")
                    .font(.title3)
                    .frame(width: 32)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: VisionInfiniteView.rowHeight - 16)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 20))
        .frame(height: VisionInfiniteView.rowHeight)
        .disabled(!available.contains(preset))
        .accessibilityLabel(S.infiniteRowLabel(S.presetName(preset), completed: stats.completed,
                                               streak: stats.currentStreak, best: stats.bestStreak,
                                               inProgress: inProgress))
        .accessibilityIdentifier("infinite_" + preset.rawValue)
    }

    @ViewBuilder
    private func figure(icon: String, value: Int, showsZero: Bool) -> some View {
        if value > 0 || showsZero {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                Text(verbatim: String(value))
                    .monospacedDigit()
            }
            .font(.title3)
            .lineLimit(1)
            .accessibilityHidden(true)
        }
    }

    private func refresh() {
        var list: Set<Preset> = []
        for preset in Preset.allCases where sessions.isInfiniteAvailable(preset) {
            list.insert(preset)
        }
        if available != list {
            available = list
        }
    }
}
