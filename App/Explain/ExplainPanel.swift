import SwiftUI
import UIKit
import SudokuCore

/// The explain panel of Classic and Killer: `ExplainPanelChrome` (the shared layout, minefield M7b) filled from the
/// game's `ExplainModel`, plus the killer combination chips (tinted fills, no glass). The keys are ✕ ◀ ▶ ⏭ ✓ (no ✓
/// when told from the givens). Since APP-19 the counter counts the steps of the current digit only and shows on step
/// cards of chapters with two or more steps. The chip row is reserved in every game (teach E4a).
struct ExplainPanel: View {
    let model: GameModel
    let explain: ExplainModel
    let width: CGFloat
    let height: CGFloat
    let keyHeight: CGFloat
    let keyCornerRadius: CGFloat

    var body: some View {
        let lesson: (() -> Void)? = explain.lessonEntry != nil ? { model.openExplainLesson() } : nil
        let source: ExplainPanelSource = ExplainPanelSource(toCurrent: explain.fromGivens) {
            model.toggleExplainSource()
        }
        // As before the extraction, the sentences are not computed while the trace loads (the chrome shows the
        // spinner then and does not announce).
        let loading: Bool = explain.isLoading
        return ExplainPanelChrome(
            width: width,
            height: height,
            keyHeight: keyHeight,
            keyCornerRadius: keyCornerRadius,
            title: explain.title,
            isLoading: loading,
            sentence: loading ? "" : explain.sentence,
            spokenSentence: loading ? "" : explain.spokenSentence,
            cardID: explain.position,
            lesson: lesson,
            source: source,
            counter: explain.counter,
            keys: keys,
            hasChips: !explain.chips.isEmpty,
            reservesChipRow: true,
            claimAnnouncement: { explain.claimAnnouncement() },
            chips: { (available: CGFloat) in
                chipRow(available: available)
            }
        )
    }

    // MARK: - Keys

    private var keys: [ExplainPanelKey] {
        var list: [ExplainPanelKey] = [
            ExplainPanelKey(icon: "xmark", label: S.explainClose, identifier: "explain_close", animated: false) {
                model.closeExplain()
            },
            ExplainPanelKey(icon: "chevron.left", label: S.explainPrev, identifier: "explain_prev",
                            isEnabled: explain.canGoBack) {
                model.explainGoBack()
            },
            ExplainPanelKey(icon: "chevron.right", label: S.explainNext, identifier: "explain_next",
                            isEnabled: explain.canGoForward) {
                model.explainGoForward()
            },
            ExplainPanelKey(icon: "forward.end", label: S.explainNextDigit, identifier: "explain_next_digit",
                            isEnabled: explain.nextChapterCardIndex != nil) {
                model.explainNextDigit()
            }
        ]
        if !explain.fromGivens {
            list.append(ExplainPanelKey(icon: "checkmark", label: S.explainApply, identifier: "explain_apply",
                                        isEnabled: model.explainApplyCell != nil, isPrimary: true) {
                model.applyExplainedStep()
            })
        }
        return list
    }

    // MARK: - Chips

    /// Chips that fit `available` points (estimated per digit), then "+n".
    @ViewBuilder
    private func chipRow(available: CGFloat) -> some View {
        let combos: [UInt16] = explain.chips
        if !combos.isEmpty {
            let shown: Int = ExplainPanel.fittingChips(combos, available: available)
            HStack(spacing: 6) {
                ForEach(0..<shown, id: \.self) { (k: Int) in
                    chip(S.explainComboChip(combos[k]))
                }
                if shown < combos.count {
                    chip("+" + String(combos.count - shown))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(S.explainComboList(combos))
            .accessibilityIdentifier("explain_chips")
        }
    }

    private func chip(_ text: String) -> some View {
        return Text(verbatim: text)
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                Capsule().fill(Color.accentColor.opacity(0.15))
            }
    }

    /// How many chips fit: about 9 pt per digit (chips are "568", no inner gap since teach E4a), 16 pt padding,
    /// 6 pt spacing, room for "+n".
    static func fittingChips(_ combos: [UInt16], available: CGFloat) -> Int {
        var used: CGFloat = 0
        var count: Int = 0
        let reserve: CGFloat = 40
        for (k, mask) in combos.enumerated() {
            let digits: CGFloat = CGFloat(mask.nonzeroBitCount)
            let w: CGFloat = 16 + digits * 9 + (k > 0 ? 6 : 0)
            let isLast: Bool = k == combos.count - 1
            if used + w + (isLast ? 0 : reserve) > available {
                break
            }
            used += w
            count += 1
        }
        return min(count, 8)
    }
}
