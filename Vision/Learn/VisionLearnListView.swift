import SwiftUI
import SudokuCore

/// The Learn list (learn-infinite plan v2 §4.3): titled 「教学」 (`S.tabLearn`), one section per shipped group
/// (`LessonCopy.groupTitle`), one 64 pt row per lesson with its running number and `LessonCopy.title`, as iOS
/// `LearnLessonRow` numbers them. A row pushes the lesson's first card on the window's stack
/// (`NavigationLink(value:)`). Identifiers `learn_list` and `learn_row_<id>`; each row is spoken as on iOS
/// (`S.lessonRowLabel`: the title and the card count).
struct VisionLearnListView: View {
    static let rowHeight: CGFloat = 64

    var body: some View {
        List {
            ForEach(VisionLearnCatalog.sections()) { (section: VisionLearnSection) in
                Section {
                    ForEach(section.rows) { (row: VisionLearnRow) in
                        NavigationLink(value: LessonLink(lesson: row.lesson, card: 0)) {
                            VisionLearnListView.label(row)
                        }
                        .accessibilityLabel(S.lessonRowLabel(row.title, cards: row.cardCount))
                        .accessibilityIdentifier("learn_row_" + row.lesson.rawValue)
                    }
                } header: {
                    Text(verbatim: LessonCopy.groupTitle(section.group))
                }
            }
        }
        .accessibilityIdentifier("learn_list")
        .navigationTitle(S.tabLearn)
        .visionLearnReturnButton()
    }

    /// Number badge and title.
    private static func label(_ row: VisionLearnRow) -> some View {
        return HStack(spacing: 16) {
            Text(verbatim: String(row.number))
                .font(.headline.monospacedDigit())
                .frame(width: 36, height: 36)
                .background {
                    Circle().fill(Color.accentColor.opacity(0.85))
                }
            Text(verbatim: row.title)
                .font(.title3)
                .lineLimit(1)
            Spacer(minLength: 8)
        }
        .frame(minHeight: VisionLearnListView.rowHeight)
    }
}
