import SwiftUI
import SudokuCore

/// 「教学」 tab (PLAN-e4 §7.6, teach E4b): one inset-grouped section per non-empty group (基础, 技巧; 杀手数独 and 数学
/// are not drawn while empty). Each row is a plain button with a running number, the title, the card count and a
/// chevron; it pushes the lesson on `app.learnPath` (`learn_lesson_<id>`, label 「区块，3 张卡片」). The list is
/// `learn_list`.
struct LearnListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    /// Width of the screen, for the iPad column (`RegularColumnMargins`).
    @State private var width: CGFloat = 0

    var body: some View {
        // iPad column (the width `RegularColumnMargins` starts at): the separators start at the title's leading
        // edge, as in 「记录」 and 「更多」 (they started under the number, 4 or 9 pt in; polish P2, A5). Narrower: the
        // system's inset.
        let regular: Bool = width >= 700
        let titleLeading: CGFloat = LearnLessonRow.titleLeading
        List {
            ForEach(LearnListView.sections()) { (section: LearnListSection) in
                Section {
                    ForEach(section.rows) { (row: LearnListRow) in
                        LearnLessonRow(row: row) {
                            open(row.lesson)
                        }
                        .alignmentGuide(HorizontalAlignment.listRowSeparatorLeading) { (d: ViewDimensions) in
                            return regular ? titleLeading : d[HorizontalAlignment.listRowSeparatorLeading]
                        }
                        .listRowBackground(rowFill)
                    }
                } header: {
                    Text(verbatim: LessonCopy.groupTitle(section.group))
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(RegularColumnMargins(width: width))
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("learn_list")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.list) }
        .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
            return proxy.size.width
        }, action: { (newValue: CGFloat) in
            width = newValue
        })
        .navigationTitle(S.tabLearn)
        .navigationBarTitleDisplayMode(.large)
    }

    /// Plain tinted fill of every row (as the 「记录」 rows).
    private var rowFill: Color {
        return Theme.levelTileFill(completed: false, dark: colorScheme == ColorScheme.dark)
    }

    private func open(_ lesson: LessonID) {
        app.learnPath.append(LessonLink(lesson: lesson, card: 0))
    }

    /// Display model: the non-empty groups in order, rows numbered across the whole list (1, 2, …).
    static func sections() -> [LearnListSection] {
        var result: [LearnListSection] = []
        var number: Int = 1
        for group in LessonCatalog.groups {
            var rows: [LearnListRow] = []
            for lesson in LessonCatalog.lessons(in: group) {
                let count: Int = LessonDeck.cards(for: lesson).count
                guard count > 0 else { continue }
                rows.append(LearnListRow(lesson: lesson.id, number: number, title: LessonCopy.title(lesson.id),
                                         cardCount: count))
                number += 1
            }
            if !rows.isEmpty {
                result.append(LearnListSection(group: group, rows: rows))
            }
        }
        return result
    }
}

struct LearnListSection: Identifiable {
    let group: LessonGroup
    let rows: [LearnListRow]

    var id: LessonGroup {
        return group
    }
}

struct LearnListRow: Identifiable {
    let lesson: LessonID
    let number: Int
    let title: String
    let cardCount: Int

    var id: LessonID {
        return lesson
    }
}

/// One lesson row: number badge, title, card count, chevron. One button element (the button combines its label).
struct LearnLessonRow: View {
    let row: LearnListRow
    let action: () -> Void

    static let badgeSide: CGFloat = 28
    static let spacing: CGFloat = 12
    /// Leading edge of the title inside the row.
    static let titleLeading: CGFloat = badgeSide + spacing

    var body: some View {
        Button(action: action) {
            HStack(spacing: LearnLessonRow.spacing) {
                Text(verbatim: String(row.number))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.white)
                    .frame(width: LearnLessonRow.badgeSide, height: LearnLessonRow.badgeSide)
                    .background {
                        Circle().fill(Theme.prominentTint)
                    }
                Text(verbatim: row.title)
                    .font(.body)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(verbatim: S.lessonCardCount(row.cardCount))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.secondary.opacity(0.6))
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: Alignment.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.lessonRowLabel(row.title, cards: row.cardCount))
        .accessibilityIdentifier("learn_lesson_" + row.lesson.rawValue)
    }
}
