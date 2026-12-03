import SwiftUI
import SudokuCore

/// 「教学」 tab (PLAN-e4 §3.1). E4a placeholder, the way T1 shipped 「记录」: large title 「教学」 and an empty state
/// `learn_empty` (one combined element) on the list background. E4b replaces it with the lesson list.
struct LearnListView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ContentUnavailableView(S.learnEmpty, systemImage: "book")
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("learn_empty")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.list) }
            .navigationTitle(S.tabLearn)
            .navigationBarTitleDisplayMode(.large)
    }
}
