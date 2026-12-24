import SwiftUI
import SudokuCore

/// One row of 「记录」 (PLAN-tabbar §2.3), icons and numbers only: outcome icon · "经典 · 简单 · 3" ·
/// lightbulb n / xmark n (only when > 0; a bare lightbulb for an assisted game without filled hints) · play time ·
/// star when it was a new best. Completed rows are normal; skipped and abandoned rows are dimmed (secondary). One
/// accessibility element `history_row_<index>` whose Chinese label includes the clock text. No tap action and no
/// chevron. The surface is the day's glass section in `HistoryView`; the row has no fill or glass of its own.
/// At the accessibility text sizes the time and the figures stand below the title (polish P10, A14).
struct HistoryRow: View {
    let record: HistoryRecord
    /// Position in the whole list, 0 = newest (display order).
    let index: Int

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The icon's column at the accessibility text sizes.
    @ScaledMetric(relativeTo: .body) private var largeIconWidth: CGFloat = HistoryRow.iconWidth

    init(record: HistoryRecord, index: Int) {
        self.record = record
        self.index = index
    }

    private static let iconWidth: CGFloat = 24
    private static let spacing: CGFloat = 10
    /// Leading edge of the title inside the row (where the row separators start).
    static let titleLeading: CGFloat = iconWidth + spacing

    /// Where the row separators start: at the title, or at the row's edge at the accessibility text sizes, where the
    /// icon is wider.
    static func separatorLeading(_ size: DynamicTypeSize) -> CGFloat {
        return size.isAccessibilitySize ? 0 : titleLeading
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
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(S.historyRowLabel(record))
            .accessibilityIdentifier("history_row_" + String(index))
    }

    @ViewBuilder
    private var content: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            line
        }
    }

    private var line: some View {
        HStack(spacing: HistoryRow.spacing) {
            icon
                .frame(width: HistoryRow.iconWidth)
            Text(verbatim: S.historyTitle(record.request))
                .font(Font.body)
                .foregroundStyle(textTint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.vertical, SectionRowMetrics.textInset)
            Spacer(minLength: 8)
            if hasCounters {
                counters
            }
            time
                .fixedSize()
            star
                .opacity(record.newBest ? 1 : 0)
                .frame(width: HistoryRow.starWidth)
        }
    }

    /// The title takes as many lines as it needs; the figures never share a line with it.
    private var stacked: some View {
        HStack(alignment: .firstTextBaseline, spacing: HistoryRow.spacing) {
            icon
                .frame(width: largeIconWidth)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: S.historyTitle(record.request))
                    .font(Font.body)
                    .foregroundStyle(textTint)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: HistoryRow.spacing) {
                    time
                        .minimumScaleFactor(0.7)
                    if record.newBest {
                        star
                    }
                }
                if hasCounters {
                    counters
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, SectionRowMetrics.textInset)
    }

    private var icon: some View {
        Image(systemName: outcomeIcon)
            .font(Font.body)
            .foregroundStyle(iconTint)
    }

    private var time: some View {
        Text(verbatim: TimeFormat.clock(record.seconds))
            .font(Font.body.monospacedDigit())
            .foregroundStyle(textTint)
            .lineLimit(1)
    }

    private var star: some View {
        Image(systemName: "star.fill")
            .font(Font.footnote)
            .foregroundStyle(Theme.awardColor(dark: colorScheme == ColorScheme.dark))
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
