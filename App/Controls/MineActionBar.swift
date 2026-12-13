import SwiftUI
import UIKit
import SudokuCore

/// Minefield action row (plan §5.6, D32; K-M15 provisional pending KT's screenshot review): 撤销 / 擦除 / 连点 / 提示,
/// the `ActionButton`s of the sudoku `ActionBar` in the same places. 连点 (K-M4) is a toggle, off by default.
/// 提示 stays disabled until M7 brings the minefield explanation.
struct MineActionBar: View {
    let model: GameModel
    /// 4 = one row (tall layouts), 2 = 2×2 grid (wide layout).
    let columns: Int
    let height: CGFloat
    let spacing: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        GlassGroup(spacing: spacing) {
            if columns >= 4 {
                HStack(spacing: spacing) {
                    undoButton
                    eraseButton
                    latchButton
                    hintButton
                }
            } else {
                VStack(spacing: spacing) {
                    HStack(spacing: spacing) {
                        undoButton
                        eraseButton
                    }
                    HStack(spacing: spacing) {
                        latchButton
                        hintButton
                    }
                }
            }
        }
    }

    private var undoButton: some View {
        ActionButton(icon: "arrow.uturn.backward", label: S.undo, identifier: "action_undo",
                     selected: false, height: height, cornerRadius: cornerRadius) {
            model.undo()
        }
        .disabled(!model.canUndo)
    }

    private var eraseButton: some View {
        ActionButton(icon: "eraser", label: S.erase, identifier: "action_erase",
                     selected: false, height: height, cornerRadius: cornerRadius) {
            model.erase()
        }
    }

    private var latchButton: some View {
        let icon = UIImage(systemName: "hand.tap") == nil ? "hand.raised" : "hand.tap"
        return ActionButton(icon: icon, label: S.mineKeyLatch, identifier: "action_latch",
                     selected: model.mineLatch, height: height, cornerRadius: cornerRadius) {
            model.toggleLatch()
        }
    }

    /// Disabled until M7 (`MineExplainModel`); the key keeps its place so the row does not change then.
    private var hintButton: some View {
        ActionButton(icon: "lightbulb", label: S.hint, identifier: "action_hint",
                     selected: false, height: height, cornerRadius: cornerRadius) {
        }
        .disabled(true)
    }
}
