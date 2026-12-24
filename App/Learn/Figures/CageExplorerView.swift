import SwiftUI
import SudokuCore

/// A change of the combination explorer (teach E5b).
enum CageExplorerChange {
    case removeCell
    case addCell
    case lowerSum
    case raiseSum
}

/// The combination explorer of 笼子：凑数 cards 1–3 (teach E5b, COPY-E5-E6-FINAL §4.3), inside the figure square on
/// a board-coloured card: 「格数」 − 「2 格」 + (`cage_count_minus`, `cage_count`, `cage_count_plus`), 「总和」 − 「10」 +
/// (`cage_sum_minus`, `cage_sum`, `cage_sum_plus`), the heading 「4 组」 (`cage_total`) and the combinations as chips
/// styled like the explain panel's (`cage_combos`, one chip `cage_combo_19` per combination, spoken 「1+9」). The sum
/// is clamped by `CageExplorer`, so a key at its limit is disabled. State lives in `LessonModel` (never saved).
struct CageExplorerView: View {
    let explorer: CageExplorer
    /// Side of the figure square.
    let side: CGFloat
    let change: (CageExplorerChange) -> Void

    /// Chips per row (at most 12 combinations: three rows).
    static let chipsPerRow: Int = 4
    static let keyWidth: CGFloat = 52
    static let padding: CGFloat = 16

    var body: some View {
        let combos: [UInt16] = explorer.combinations
        let heading: String = S.comboCount(combos.count)
        VStack(alignment: .leading, spacing: 12) {
            stepRow(label: S.comboCells, value: S.comboCellsValue(explorer.cells),
                    spoken: S.comboCellsSpoken(explorer.cells), identifier: "cage_count",
                    minus: KeySpec(label: S.comboCellsMinus, identifier: "cage_count_minus",
                                   enabled: explorer.canRemoveCell, change: CageExplorerChange.removeCell),
                    plus: KeySpec(label: S.comboCellsPlus, identifier: "cage_count_plus",
                                  enabled: explorer.canAddCell, change: CageExplorerChange.addCell))
            stepRow(label: S.comboSum, value: String(explorer.sum), spoken: S.comboSumSpoken(explorer.sum),
                    identifier: "cage_sum",
                    minus: KeySpec(label: S.comboSumMinus, identifier: "cage_sum_minus",
                                   enabled: explorer.canLowerSum, change: CageExplorerChange.lowerSum),
                    plus: KeySpec(label: S.comboSumPlus, identifier: "cage_sum_plus",
                                  enabled: explorer.canRaiseSum, change: CageExplorerChange.raiseSum))
            Text(verbatim: heading)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .accessibilityLabel(heading)
                .accessibilityIdentifier("cage_total")
                .onChange(of: heading) { (_: String, now: String) in
                    MiniExerciseView.announce(now)
                }
            CageComboChips(combos: combos)
            Spacer(minLength: 0)
        }
        .padding(CageExplorerView.padding)
        .frame(width: side, height: side, alignment: Alignment.topLeading)
        .background {
            RoundedRectangle(cornerRadius: Theme.boardCornerRadius, style: .continuous)
                .fill(Theme.boardBackground)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cage_explorer")
    }

    /// One − / + key of a row.
    struct KeySpec {
        let label: String
        let identifier: String
        let enabled: Bool
        let change: CageExplorerChange
    }

    /// 「格数」 … − value + (the label left, the keys and the value right).
    private func stepRow(label: String, value: String, spoken: String, identifier: String, minus: KeySpec,
                         plus: KeySpec) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: label)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityHidden(true)
            Spacer(minLength: 4)
            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    key("−", minus)
                    Text(verbatim: value)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(minWidth: 56)
                        .accessibilityLabel(spoken)
                        .accessibilityIdentifier(identifier)
                    key("+", plus)
                }
            }
        }
    }

    private func key(_ title: String, _ spec: KeySpec) -> some View {
        let action: CageExplorerChange = spec.change
        return MiniKey(title: title, label: spec.label, identifier: spec.identifier, width: CageExplorerView.keyWidth,
                       accent: true) {
            change(action)
        }
        // `MiniKey` dims its own label inside the glass when disabled.
        .disabled(!spec.enabled)
    }
}

/// The combinations as chips (「19」, 「28」 …), four per row, styled like the explain panel's combination chips.
/// Lesson cards (E5–E6 review fix): `struck` chips are drawn crossed out in red (两个笼子抢数 card 3: 「19」) and left out
/// of the spoken list; `limit` shows only the first chips and then 「+n」 (the demo row, as the explain panel does);
/// `perRow` chips per row. The explorer passes none of them and draws as before.
struct CageComboChips: View {
    let combos: [UInt16]
    var struck: [UInt16] = []
    var limit: Int? = nil
    var perRow: Int = CageExplorerView.chipsPerRow

    var body: some View {
        let count: Int = min(max(limit ?? combos.count, 0), combos.count)
        let shown: [UInt16] = Array(combos.prefix(count))
        let hidden: Int = combos.count - count
        let rows: [[UInt16]] = CageComboChips.rows(shown, perRow: perRow)
        let crossed: [UInt16] = struck
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<rows.count, id: \.self) { (r: Int) in
                HStack(spacing: 6) {
                    ForEach(rows[r], id: \.self) { (mask: UInt16) in
                        CageComboChip(mask: mask, struck: crossed.contains(mask))
                    }
                    if hidden > 0 && r == rows.count - 1 {
                        CageComboMore(count: hidden)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(S.explainComboList(spokenCombos))
        .accessibilityIdentifier("cage_combos")
    }

    /// The combinations VoiceOver reads: every chip that is not struck.
    private var spokenCombos: [UInt16] {
        let crossed: [UInt16] = struck
        return combos.filter { (m: UInt16) -> Bool in !crossed.contains(m) }
    }

    /// `combos` in rows of `perRow`.
    static func rows(_ combos: [UInt16], perRow: Int) -> [[UInt16]] {
        let n: Int = max(perRow, 1)
        var result: [[UInt16]] = []
        var start: Int = 0
        while start < combos.count {
            let end: Int = min(start + n, combos.count)
            result.append(Array(combos[start..<end]))
            start = end
        }
        return result
    }
}

/// One chip: the digits side by side (`S.explainComboChip`), accent text on a 15 % accent capsule (the explain
/// panel's chip style); spoken 「1+9」; `cage_combo_<digits>`. `struck`: red text crossed by a red line on a red 15 %
/// capsule (a combination the card rules out), like the explain board's struck candidates.
struct CageComboChip: View {
    let mask: UInt16
    var struck: Bool = false

    var body: some View {
        if struck {
            Text(verbatim: S.explainComboChip(mask))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.red)
                .lineLimit(1)
                .fixedSize()
                .overlay {
                    Rectangle()
                        .fill(Color.red)
                        .frame(height: 1.5)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background {
                    Capsule().fill(Color.red.opacity(0.15))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(S.explainCombo(mask))
                .accessibilityIdentifier("cage_combo_" + CageExplorer.key(mask))
        } else {
            Text(verbatim: S.explainComboChip(mask))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background {
                    Capsule().fill(Color.accentColor.opacity(0.15))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(S.explainCombo(mask))
                .accessibilityIdentifier("cage_combo_" + CageExplorer.key(mask))
        }
    }
}

/// 「+n」 after the chips that fit (the explain panel's overflow chip), in the same capsule.
struct CageComboMore: View {
    let count: Int

    var body: some View {
        Text(verbatim: "+" + String(count))
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                Capsule().fill(Color.accentColor.opacity(0.15))
            }
            .accessibilityHidden(true)
    }
}
