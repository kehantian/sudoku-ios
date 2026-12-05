import SwiftUI
import SudokuCore

/// 撤销 / 擦除 / 笔记 / 提示 as icon-only glass controls. 提示 opens explain mode (teach E3).
struct ActionBar: View {
    let model: GameModel
    /// 4 = one row (tall layout), 2 = 2x2 grid (wide layout).
    let columns: Int
    let height: CGFloat
    let spacing: CGFloat
    /// Key corner radius (14 on iPad and in the phone `.row` layout; size-driven in the phone grid).
    let cornerRadius: CGFloat

    var body: some View {
        GlassGroup(spacing: spacing) {
            if columns >= 4 {
                HStack(spacing: spacing) {
                    undoButton
                    eraseButton
                    notesButton
                    hintButton
                }
            } else {
                VStack(spacing: spacing) {
                    HStack(spacing: spacing) {
                        undoButton
                        eraseButton
                    }
                    HStack(spacing: spacing) {
                        notesButton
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

    private var notesButton: some View {
        ActionButton(icon: "pencil", label: S.notes, identifier: "action_notes",
                     selected: model.noteMode, height: height, cornerRadius: cornerRadius) {
            model.toggleNotes()
        }
    }

    private var hintButton: some View {
        ActionButton(icon: "lightbulb", label: S.hint, identifier: "action_hint",
                     selected: false, height: height, cornerRadius: cornerRadius) {
            // APP-19 (PLAN-explain-flow-v2 D4): the answer card for the next digit first (the mistake card if the
            // board has wrong digits); 「填入」 in the panel fills it from any card of that digit.
            model.openExplain()
        }
        .disabled(model.isCompleted)
    }
}

struct ActionButton: View {
    let icon: String
    let label: String
    let identifier: String
    let selected: Bool
    let height: CGFloat
    let cornerRadius: CGFloat
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    /// Icon size at the iPhone bar height (52 pt); follows Dynamic Type and grows with taller bars (iPad).
    @ScaledMetric(relativeTo: .title3) private var baseIconSize: CGFloat = 20

    var body: some View {
        let iconSize: CGFloat = baseIconSize * max(1, height / 52)
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .contentShape(Rectangle())
                .glassKey(selected: selected, cornerRadius: cornerRadius)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}
