import SwiftUI
import SudokuCore

/// 撤销 / 擦除 / 笔记 / 提示 as icon-only glass controls.
struct ActionBar: View {
    let model: GameModel
    /// 4 = one row (tall layout), 2 = 2x2 grid (wide layout).
    let columns: Int
    let height: CGFloat
    let spacing: CGFloat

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
                     selected: false, height: height) {
            model.undo()
        }
        .disabled(!model.canUndo)
    }

    private var eraseButton: some View {
        ActionButton(icon: "eraser", label: S.erase, identifier: "action_erase",
                     selected: false, height: height) {
            model.erase()
        }
    }

    private var notesButton: some View {
        ActionButton(icon: "pencil", label: S.notes, identifier: "action_notes",
                     selected: model.noteMode, height: height) {
            model.toggleNotes()
        }
    }

    private var hintButton: some View {
        ActionButton(icon: "lightbulb", label: S.hint, identifier: "action_hint",
                     selected: false, height: height) {
            model.hint()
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
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .contentShape(Rectangle())
                .glassControl(selected: selected)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}
