import SwiftUI
import SudokuCore

/// Circular progress ring over a faint track (home tiles, hero). `fraction` is clamped to 0...1.
struct ProgressRing: View {
    let fraction: Double
    let lineWidth: CGFloat

    init(fraction: Double, lineWidth: CGFloat) {
        self.fraction = fraction
        self.lineWidth = lineWidth
    }

    private var clamped: CGFloat {
        return CGFloat(min(max(fraction, 0), 1))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(Angle.degrees(-90))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

/// Shared sizes of the home tiles.
enum HomeTileStyle {
    static let cornerRadius: CGFloat = 24

    static func nameFont(large: Bool) -> Font {
        return large ? Font.title2.weight(.semibold) : Font.headline
    }

    static func detailFont(large: Bool) -> Font {
        return large ? Font.title3 : Font.subheadline
    }

    static func horizontalPadding(large: Bool) -> CGFloat {
        return large ? 24 : 16
    }
}

/// Preset tile: name, `done/300`, progress ring with `done` in the middle. Opens the level list.
struct PresetTile: View {
    let preset: Preset
    let done: Int
    let total: Int
    let height: CGFloat
    let large: Bool
    let action: () -> Void

    init(preset: Preset, done: Int, total: Int, height: CGFloat, large: Bool, action: @escaping () -> Void) {
        self.preset = preset
        self.done = done
        self.total = total
        self.height = height
        self.large = large
        self.action = action
    }

    private var ringSide: CGFloat {
        if large {
            return min(max(height * 0.46, 48), 76)
        }
        return min(max(height * 0.5, 32), 48)
    }

    private var fraction: Double {
        if total <= 0 { return 0 }
        return Double(done) / Double(total)
    }

    var body: some View {
        Button(action: action) {
            label
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.presetTileLabel(preset, done: done, total: total))
        .accessibilityIdentifier("difficulty_" + preset.rawValue)
    }

    private var label: some View {
        let ring: CGFloat = ringSide
        let shape = RoundedRectangle(cornerRadius: HomeTileStyle.cornerRadius, style: .continuous)
        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: large ? 8 : 4) {
                Text(S.presetName(preset))
                    .font(HomeTileStyle.nameFont(large: large))
                    .foregroundStyle(Color.primary)
                Text(verbatim: String(done) + "/" + String(total))
                    .font(HomeTileStyle.detailFont(large: large).monospacedDigit())
                    .foregroundStyle(Color.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            ZStack {
                ProgressRing(fraction: fraction, lineWidth: max(3, ring * 0.1))
                Text(verbatim: String(done))
                    .font(.system(size: max(10, ring * 0.3), weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    .padding(.horizontal, ring * 0.16)
            }
            .frame(width: ring, height: ring)
        }
        .padding(.horizontal, HomeTileStyle.horizontalPadding(large: large))
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .contentShape(shape)
        .glassCard(cornerRadius: HomeTileStyle.cornerRadius, interactive: true)
    }
}

/// 无限 tile (deep-accent tinted glass, `Theme.prominentTint`, so the white text keeps its contrast in dark mode):
/// "∞ 无限", highest current streak and completed puzzles of the mode.
/// Opens the infinite picker.
struct InfiniteTile: View {
    let streak: Int
    let completed: Int
    let height: CGFloat
    let large: Bool
    let action: () -> Void

    init(streak: Int, completed: Int, height: CGFloat, large: Bool, action: @escaping () -> Void) {
        self.streak = streak
        self.completed = completed
        self.height = height
        self.large = large
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            label
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.infiniteTileLabel(streak: streak, completed: completed))
        .accessibilityIdentifier("home_infinite")
    }

    private var label: some View {
        let shape = RoundedRectangle(cornerRadius: HomeTileStyle.cornerRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: large ? 8 : 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: S.infinitySymbol)
                    .font(HomeTileStyle.nameFont(large: large).weight(.bold))
                Text(S.infinite)
                    .font(HomeTileStyle.nameFont(large: large))
            }
            HStack(spacing: large ? 18 : 12) {
                figure(icon: "flame.fill", value: streak)
                figure(icon: "checkmark", value: completed)
            }
            .font(HomeTileStyle.detailFont(large: large).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(Color.white)
        .padding(.horizontal, HomeTileStyle.horizontalPadding(large: large))
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height)
        .contentShape(shape)
        .glassCard(cornerRadius: HomeTileStyle.cornerRadius, tint: Theme.prominentTint, interactive: true)
    }

    private func figure(icon: String, value: Int) -> some View {
        return HStack(spacing: 4) {
            Image(systemName: icon)
                .accessibilityHidden(true)
            Text(verbatim: String(value))
                .contentTransition(.numericText())
        }
    }
}

/// 自定义 tile: name and a slider icon. Opens the custom sheet.
struct CustomTile: View {
    let height: CGFloat
    let large: Bool
    let action: () -> Void

    init(height: CGFloat, large: Bool, action: @escaping () -> Void) {
        self.height = height
        self.large = large
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            label
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.custom)
        .accessibilityIdentifier("difficulty_custom")
    }

    private var label: some View {
        let shape = RoundedRectangle(cornerRadius: HomeTileStyle.cornerRadius, style: .continuous)
        return HStack(spacing: 8) {
            Text(S.custom)
                .font(HomeTileStyle.nameFont(large: large))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Image(systemName: "slider.horizontal.3")
                .font(HomeTileStyle.detailFont(large: large))
                .foregroundStyle(Color.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, HomeTileStyle.horizontalPadding(large: large))
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .contentShape(shape)
        .glassCard(cornerRadius: HomeTileStyle.cornerRadius, interactive: true)
    }
}
