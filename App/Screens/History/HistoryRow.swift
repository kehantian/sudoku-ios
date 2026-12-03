import SwiftUI
import SudokuCore

/// One row of 「记录」 (PLAN-tabbar §2.3), icons and numbers only: outcome icon · "经典 · 简单 · 3" ·
/// lightbulb n / xmark n (only when > 0; a bare lightbulb for an assisted game without filled hints) · play time ·
/// star when it was a new best. Completed rows are normal; skipped and abandoned rows are dimmed (secondary). One
/// accessibility element `history_row_<index>` whose Chinese label includes the clock text. No tap action and no
/// chevron. The plain tinted fill is the list row background set by `HistoryView` (no glass).
struct HistoryRow: View {
    let record: HistoryRecord
    /// Position in the whole list, 0 = newest (display order).
    let index: Int

    init(record: HistoryRecord, index: Int) {
        self.record = record
        self.index = index
    }

    /// Width of the trailing star slot (kept when there is no star, so the times line up).
    private static let starWidth: CGFloat = 16

    private var isCompleted: Bool {
        switch record.outcome {
        case .completed:
            return true
        case .skipped, .abandoned:
            return false
        }
    }

    private var outcomeIcon: String {
        switch record.outcome {
        case .completed:
            return "checkmark.circle.fill"
        case .skipped:
            return "forward.end"
        case .abandoned:
            return "circle.dashed"
        }
    }

    private var iconTint: Color {
        return isCompleted ? Color.accentColor : Color.secondary
    }

    private var textTint: Color {
        return isCompleted ? Color.primary : Color.secondary
    }

    /// Explained but nothing filled in (teach E3, PLAN-teach §3.5): a lightbulb without a number, so the game is
    /// never shown as unassisted.
    private var isBareHint: Bool {
        return record.assisted && record.hints == 0
    }

    private var hasCounters: Bool {
        return record.hints > 0 || record.mistakes > 0 || isBareHint
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: outcomeIcon)
                .font(Font.body)
                .foregroundStyle(iconTint)
                .frame(width: 24)
            Text(verbatim: S.historyTitle(record.request))
                .font(Font.body)
                .foregroundStyle(textTint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            if hasCounters {
                counters
            }
            Text(verbatim: TimeFormat.clock(record.seconds))
                .font(Font.body.monospacedDigit())
                .foregroundStyle(textTint)
                .lineLimit(1)
                .fixedSize()
            Image(systemName: "star.fill")
                .font(Font.footnote)
                .foregroundStyle(Color.orange)
                .opacity(record.newBest ? 1 : 0)
                .frame(width: HistoryRow.starWidth)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.historyRowLabel(record))
        .accessibilityIdentifier("history_row_" + String(index))
    }

    private var counters: some View {
        HStack(spacing: 8) {
            if record.hints > 0 {
                figure(icon: "lightbulb", value: record.hints)
            } else if isBareHint {
                Image(systemName: "lightbulb")
                    .font(Font.footnote)
                    .foregroundStyle(Color.secondary)
            }
            if record.mistakes > 0 {
                figure(icon: "xmark", value: record.mistakes)
            }
        }
    }

    private func figure(icon: String, value: Int) -> some View {
        return HStack(spacing: 2) {
            Image(systemName: icon)
            Text(verbatim: String(value))
                .monospacedDigit()
        }
        .font(Font.footnote)
        .foregroundStyle(Color.secondary)
        .lineLimit(1)
        .fixedSize()
    }
}
