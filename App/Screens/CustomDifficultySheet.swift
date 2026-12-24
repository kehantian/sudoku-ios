import SwiftUI
import SudokuCore

/// Custom difficulty: classic (clues, highest technique), killer (max cage size, given digits) or minefield (mines per
/// unit, clues, highest technique; K-M12, M6).
/// Layout matches the settings sheet (B7): title2 bold header, 24-pt side margins, 52-pt rows with hairlines.
/// The sheet is as tall as this content (polish P4, A10); text too large for that scrolls, or opens to full height.
struct CustomDifficultySheet: View {
    let mode: GameMode

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var clues: Int
    @State private var technique: Int
    @State private var maxCage: Int
    @State private var givens: Int
    @State private var mines: Int
    @State private var mineClues: Int
    @State private var mineTechnique: Int
    /// Height of the whole content, margins included. Starts at the height it has at the default text size, so the
    /// sheet does not resize as it opens.
    @State private var contentHeight: CGFloat

    static let sidePadding: CGFloat = 24

    init(mode: GameMode, classic: ClassicCustom, killer: KillerCustom,
         minefield: MinefieldCustom = MinefieldCustom()) {
        self.mode = mode
        let c = classic.clamped
        let k = killer.clamped
        let m = minefield.clamped
        _clues = State(initialValue: c.clues)
        _technique = State(initialValue: c.maxTechnique)
        _maxCage = State(initialValue: k.maxCageSize)
        _givens = State(initialValue: k.givens)
        _mines = State(initialValue: m.mines)
        _mineClues = State(initialValue: m.clues)
        _mineTechnique = State(initialValue: m.maxTechnique)
        _contentHeight = State(initialValue: mode == GameMode.minefield ? 325 : 274)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.bottom, 12)
                controls
                startButton
                    .padding(.top, 20)
            }
            .padding(.horizontal, CustomDifficultySheet.sidePadding)
            .padding(.top, 28)
            .padding(.bottom, 20)
            .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
                return proxy.size.height.rounded(.up)
            }, action: { (height: CGFloat) in
                contentHeight = height
            })
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight), .large])
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(S.custom)
                .font(.title2.weight(.bold))
            Text(S.modeName(mode))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch mode {
        case .classic:
            classicControls
        case .killer:
            killerControls
        case .minefield:
            minefieldControls
        }
    }

    // MARK: - Classic

    private var cluesBinding: Binding<Double> {
        return Binding<Double>(
            get: { Double(clues) },
            set: { newValue in clues = Int(newValue.rounded()) }
        )
    }

    private var cluesRange: ClosedRange<Double> {
        return Double(ClassicCustom.cluesRange.lowerBound)...Double(ClassicCustom.cluesRange.upperBound)
    }

    private var classicControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                valueRow(S.customClues, value: clues)
                Slider(value: cluesBinding, in: cluesRange, step: 1)
                    .accessibilityLabel(S.customClues)
                    .accessibilityValue(String(clues))
                    .accessibilityIdentifier("custom_clues")
            }
            .padding(.vertical, 10)
            Divider()
            CustomTechniqueRow(selection: $technique, levels: ClassicCustom.techniqueRange, name: S.technique,
                               identifier: "custom_technique")
                .frame(minHeight: 52)
        }
    }

    // MARK: - Killer

    private var givensBinding: Binding<Double> {
        return Binding<Double>(
            get: { Double(givens) },
            set: { newValue in givens = Int(newValue.rounded()) }
        )
    }

    private var givensRange: ClosedRange<Double> {
        return Double(KillerCustom.givensRange.lowerBound)...Double(KillerCustom.givensRange.upperBound)
    }

    private var killerControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            Stepper(value: $maxCage, in: KillerCustom.cageRange) {
                valueRow(S.customMaxCage, value: maxCage)
            }
            .frame(minHeight: 52)
            .accessibilityIdentifier("custom_cage")
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                valueRow(S.customGivens, value: givens)
                Slider(value: givensBinding, in: givensRange, step: 1)
                    .accessibilityLabel(S.customGivens)
                    .accessibilityValue(String(givens))
                    .accessibilityIdentifier("custom_givens")
            }
            .padding(.vertical, 10)
        }
    }

    // MARK: - Minefield (K-M12: mines 1...3, clues in the range of the mine count, technique L1...L5)

    /// Changing the mine count re-clamps the clues into its range (plan §4.3).
    private var minesBinding: Binding<Int> {
        return Binding<Int>(
            get: { mines },
            set: { (newValue: Int) in
                let clamped: MinefieldCustom = MinefieldCustom(mines: newValue, clues: mineClues,
                                                               maxTechnique: mineTechnique)
                mines = clamped.mines
                mineClues = clamped.clues
            }
        )
    }

    private var mineCluesBinding: Binding<Double> {
        return Binding<Double>(
            get: { Double(mineClues) },
            set: { newValue in mineClues = Int(newValue.rounded()) }
        )
    }

    private var mineCluesRange: ClosedRange<Double> {
        let range: ClosedRange<Int> = MinefieldCustom.cluesRange(mines: mines)
        return Double(range.lowerBound)...Double(range.upperBound)
    }

    private var minefieldControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            Stepper(value: minesBinding, in: MinefieldCustom.minesRange) {
                valueRow(S.customMines, value: mines)
            }
            .frame(minHeight: 52)
            .accessibilityIdentifier("custom_mines")
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                valueRow(S.customMineClues, value: mineClues)
                Slider(value: mineCluesBinding, in: mineCluesRange, step: 1)
                    .accessibilityLabel(S.customMineClues)
                    .accessibilityValue(String(mineClues))
                    .accessibilityIdentifier("custom_mine_clues")
            }
            .padding(.vertical, 10)
            Divider()
            CustomTechniqueRow(selection: $mineTechnique, levels: MinefieldCustom.techniqueRange,
                               name: S.mineTechnique, identifier: "custom_mine_technique")
                .frame(minHeight: 52)
        }
    }

    // MARK: - Shared

    private func valueRow(_ title: String, value: Int) -> some View {
        CustomSheetRow(title: title) {
            Text(verbatim: String(value))
                .font(.body.monospacedDigit().weight(.semibold))
                .foregroundStyle(Color.accentColor)
        }
    }

    private var startButton: some View {
        Button {
            start()
        } label: {
            Text(startTitle)
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .primaryGlassButton()
        .accessibilityIdentifier("custom_start")
    }

    /// 继续 when the infinite stream of the selected values has an in-progress puzzle, else 开始.
    private var startTitle: String {
        let difficulty: Difficulty = AppModel.customDifficulty(mode: mode, classic: currentClassic,
                                                               killer: currentKiller, minefield: currentMinefield)
        return app.hasSave(mode: mode, difficulty: difficulty) ? S.resume : S.start
    }

    private var currentClassic: ClassicCustom {
        return ClassicCustom(clues: clues, maxTechnique: technique)
    }

    private var currentKiller: KillerCustom {
        return KillerCustom(maxCageSize: maxCage, givens: givens)
    }

    private var currentMinefield: MinefieldCustom {
        return MinefieldCustom(mines: mines, clues: mineClues, maxTechnique: mineTechnique)
    }

    private func start() {
        let classic: ClassicCustom = currentClassic
        let killer: KillerCustom = currentKiller
        let minefield: MinefieldCustom = currentMinefield
        dismiss()
        app.startCustomInfinite(mode: mode, classic: classic, killer: killer, minefield: minefield)
    }
}

/// 「最高技巧」 with the menu of its technique names (classic and minefield).
struct CustomTechniqueRow: View {
    @Binding var selection: Int
    let levels: ClosedRange<Int>
    let name: (Int) -> String
    let identifier: String

    var body: some View {
        CustomSheetRow(title: S.customTechnique) {
            Picker(S.customTechnique, selection: $selection) {
                ForEach(Array(levels), id: \.self) { level in
                    Text(name(level)).tag(level)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier(identifier)
        }
    }
}

/// Name and value of one parameter of the custom sheet: on one line when both fit unbroken, else the name above and
/// the value below it, still at the trailing edge (polish P4, A10). A plain `HStack` would break the value (「Locked
/// Candidates」) with room to spare.
struct CustomSheetRow<Value: View>: View {
    private let title: String
    private let value: Value

    init(title: String, @ViewBuilder value: () -> Value) {
        self.title = title
        self.value = value()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(title)
                    .fixedSize()
                Spacer(minLength: 4)
                value
                    .fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                value
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.vertical, 8)
        }
    }
}
