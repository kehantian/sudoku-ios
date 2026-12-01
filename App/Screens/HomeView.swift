import SwiftUI
import SudokuCore

/// Mode + difficulty picker.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var glassNamespace
    @State private var showsCustom: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                header
                modeSwitch
                difficultyGrid
                resumeButton
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: Theme.homeMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.home) }
        .navigationTitle(S.appTitle)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showsCustom) {
            customSheet
        }
    }

    private var customSheet: some View {
        CustomDifficultySheet(mode: app.selectedMode,
                              classic: app.settings.classicCustom,
                              killer: app.settings.killerCustom)
            .environment(app)
            .presentationDetents([.medium, .large])
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.grid.3x3")
                .font(.title.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(S.appTitle)
                .font(.largeTitle.weight(.bold))
                .accessibilityIdentifier("home_title")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Mode switch

    private var modeSwitch: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                modeButton(GameMode.classic)
                modeButton(GameMode.killer)
            }
        }
    }

    private func modeButton(_ mode: GameMode) -> some View {
        let selected: Bool = app.selectedMode == mode
        let identifier: String = "mode_" + mode.rawValue
        return Button {
            withAnimation {
                app.selectMode(mode)
            }
        } label: {
            Text(S.modeName(mode))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .glassControl(selected: selected)
                .glassMorphID(identifier, in: glassNamespace)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    // MARK: - Difficulties

    private var columns: [GridItem] {
        let count: Int = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    private var difficultyGrid: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Preset.allCases, id: \.self) { preset in
                presetButton(preset)
            }
            customButton
        }
    }

    private func presetButton(_ preset: Preset) -> some View {
        let done: Int = app.progress.completedCount(mode: app.selectedMode, preset: preset)
        let countText: String = "\(done)/\(LevelCatalog.levelCount)"
        return Button {
            app.openLevels(preset)
        } label: {
            HStack(spacing: 6) {
                Text(S.presetName(preset))
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text(verbatim: countText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .secondaryGlassButton()
        .accessibilityIdentifier("difficulty_" + preset.rawValue)
    }

    private var customButton: some View {
        Button {
            showsCustom = true
        } label: {
            HStack(spacing: 6) {
                Text(S.custom)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Image(systemName: "slider.horizontal.3")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .secondaryGlassButton()
        .accessibilityIdentifier("difficulty_custom")
    }

    // MARK: - Resume

    @ViewBuilder
    private var resumeButton: some View {
        if let request = app.recent?.request {
            Button {
                app.resumeRecent()
            } label: {
                VStack(spacing: 2) {
                    Text(S.resume)
                        .font(.headline)
                    Text(verbatim: S.modeName(request.mode) + " · " + S.gameTitle(request))
                        .font(.caption)
                        .opacity(0.85)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .primaryGlassButton()
            .accessibilityIdentifier("home_resume")
        }
    }
}
