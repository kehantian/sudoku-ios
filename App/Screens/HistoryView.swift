import SwiftUI
import SudokuCore

/// 「记录」 tab (PLAN-tabbar §2.3). Tab T1: large title and the empty state only; the stats strip and the list of
/// played games come in later batches (T4, T5).
struct HistoryView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ContentUnavailableView(S.historyEmpty, systemImage: "clock")
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history_empty")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.list) }
            .navigationTitle(S.tabHistory)
            .navigationBarTitleDisplayMode(.large)
    }
}
