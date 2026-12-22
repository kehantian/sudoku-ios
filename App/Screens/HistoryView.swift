import SwiftUI
import SudokuCore

/// 「记录」 tab (PLAN-tabbar §2.3): the ended games grouped by local day, newest first, with the headers 「今天」,
/// 「昨天」, then "11月28日" (with the year when it differs). Rows are view-only (`HistoryRow`). Each day is one
/// glass section (`glassSectionListRow`: one list row that holds the day's rows on one surface). The first row is the
/// stats strip (`HomeStats`, `stats_strip`; its own section without a header, not a history row, so
/// `history_row_<n>` is unchanged). No history yet: the strip plus the empty state `history_empty` as an overlay of
/// the list.
struct HistoryView: View {
    @Environment(AppModel.self) private var app
    /// Width of the screen, for the iPad column (`RegularColumnMargins`).
    @State private var width: CGFloat = 0

    var body: some View {
        historyList(sections)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.list) }
            .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
                return proxy.size.width
            }, action: { (newValue: CGFloat) in
                width = newValue
            })
            .navigationTitle(S.tabHistory)
            .navigationBarTitleDisplayMode(.large)
    }

    private var sections: [HistoryListSection] {
        let days: [HistoryDay] = app.history.log.days(calendar: Calendar.current)
        return HistoryView.listSections(days: days, now: Date(), calendar: S.historyCalendar())
    }

    /// Same rule as the home strip had (`HomeMetrics.regular`): larger on iPad-wide screens.
    private var largeStrip: Bool {
        return width >= 700
    }

    private var emptyState: some View {
        ContentUnavailableView(S.historyEmpty, systemImage: "clock")
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history_empty")
    }

    private func historyList(_ all: [HistoryListSection]) -> some View {
        List {
            statsSection
            ForEach(all) { (section: HistoryListSection) in
                Section {
                    dayRows(section)
                } header: {
                    Text(verbatim: section.title)
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(RegularColumnMargins(width: width))
        .scrollContentBackground(.hidden)
        .overlay {
            if all.isEmpty {
                emptyState
            }
        }
    }

    /// The stats strip as the first row: clear row, no separator, no horizontal inset (as wide as the cards).
    private var statsSection: some View {
        Section {
            HomeStats(solved: app.totalSolved, streak: app.highestCurrentStreak, best: app.bestStreakEver,
                      height: largeStrip ? 80 : 56, large: largeStrip)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    /// The rows of one day on one glass section, separated from the title on.
    private func dayRows(_ section: HistoryListSection) -> some View {
        let last: Int? = section.items.last?.id
        return VStack(spacing: 0) {
            ForEach(section.items) { (item: HistoryListItem) in
                HistoryRow(record: item.record, index: item.index)
                    .sectionRowSeparator(leading: HistoryRow.titleLeading, last: item.id == last)
            }
        }
        .glassSectionListRow(width: width)
    }

    /// Display model: one section per day (newest first) with the running row index across the whole list
    /// (0 = newest), which is the `history_row_<n>` number.
    static func listSections(days: [HistoryDay], now: Date, calendar: Calendar) -> [HistoryListSection] {
        var result: [HistoryListSection] = []
        var index: Int = 0
        for day in days {
            var items: [HistoryListItem] = []
            for record in day.records {
                items.append(HistoryListItem(index: index, record: record))
                index += 1
            }
            if items.isEmpty { continue }
            let title: String = S.historyDayTitle(day.dayStart, now: now, calendar: calendar)
            result.append(HistoryListSection(dayStart: day.dayStart, title: title, items: items))
        }
        return result
    }
}

/// One day of the 「记录」 list.
struct HistoryListSection: Identifiable {
    let dayStart: Date
    let title: String
    let items: [HistoryListItem]

    var id: Date {
        return dayStart
    }
}

/// One row of the 「记录」 list with its position in the whole list (0 = newest).
struct HistoryListItem: Identifiable {
    let index: Int
    let record: HistoryRecord

    var id: Int {
        return record.seq
    }
}
