import SwiftUI
import SudokuCore

/// The explain panel of the minefield mode (minefield M7d, plan §3.2): `ExplainPanelChrome` filled from the game's
/// `MineExplainModel`. Kept clean (KT, 2026-12-21): the technique name with the 「从头讲 / 从当前讲」 toggle
/// (decision 2), one sentence, and the keys ✕ ◀ ▶ ✓ (no ✓ while told from the open cells). No counter, no chips, no
/// ⏭, and no 「教学 ›」 until M9. Without a chip row the sentence gets its height (`reservesChipRow: false`).
struct MineExplainPanel: View {
    let model: GameModel
    let explain: MineExplainModel
    let width: CGFloat
    let height: CGFloat
    let keyHeight: CGFloat
    let keyCornerRadius: CGFloat

    var body: some View {
        let source: ExplainPanelSource = ExplainPanelSource(toCurrent: explain.fromGivens) {
            model.toggleExplainSource()
        }
        // As in `ExplainPanel`, the sentences are not computed while the trace loads.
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
            lesson: nil,
            source: source,
            counter: nil,
            keys: keys,
            hasChips: false,
            reservesChipRow: false,
            claimAnnouncement: { explain.claimAnnouncement() },
            chips: { (_: CGFloat) in
                EmptyView()
            }
        )
    }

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
            }
        ]
        if explain.showsApply {
            list.append(ExplainPanelKey(icon: "checkmark", label: S.explainApply, identifier: "explain_apply",
                                        isEnabled: !model.mineExplainApplyCells.isEmpty, isPrimary: true) {
                model.applyMineExplainedStep()
            })
        }
        return list
    }
}
