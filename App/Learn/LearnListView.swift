import SwiftUI
import SudokuCore

/// 「教学」 tab (PLAN-e4 §7.6, teach E4b): one inset-grouped section per non-empty group (基础, 技巧; 杀手数独 and 数学
/// are not drawn while empty), each on one glass surface (`glassSectionListRow`, polish P3). Each row is a plain
/// button with a running number, the title, the card count and a chevron; it pushes the lesson on `app.learnPath`
/// (`learn_lesson_<id>`, label 「区块，3 张卡片」). The list is `learn_list`.
struct LearnListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Width of the screen, for the iPad column (`RegularColumnMargins`).
    @State private var width: CGFloat = 0

    var body: some View {
        List {
            ForEach(LearnListView.sections()) { (section: LearnListSection) in
                Section {
                    lessonRows(section)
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
        .rootTabListPage(mode: app.selectedMode)
        .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
            return proxy.size.width
        }, action: { (newValue: CGFloat) in
            width = newValue
        })
        .rootTabTitle(AppTab.learn)
    }

    /// The rows of one group on one glass section. The separators start at the title, as in 「记录」 and 「更多」
    /// (polish P2, A5).
    private func lessonRows(_ section: LearnListSection) -> some View {
        let last: LessonID? = section.rows.last?.id
        let leading: CGFloat = LearnLessonRow.titleLeading(dynamicTypeSize)
        return VStack(spacing: 0) {
            ForEach(section.rows) { (row: LearnListRow) in
                LearnLessonRow(row: row) {
                    open(row.lesson)
                }
                .sectionRowSeparator(leading: leading, last: row.id == last)
            }
        }
        .glassSectionListRow(width: width)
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

/// One lesson row: number badge, title, card count, chevron. One button element (the button combines its label). At the
/// accessibility text sizes the card count stands below the title, which takes as many lines as it needs, and the
/// number stops growing with its badge (polish P10, A14).
struct LearnLessonRow: View {
    let row: LearnListRow
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let spacing: CGFloat = 12

    /// Side of the number badge: 28 pt, and 40 pt at the accessibility text sizes, for a number at `.xxxLarge`.
    static func badgeSide(_ size: DynamicTypeSize) -> CGFloat {
        return size.isAccessibilitySize ? 40 : 28
    }

    /// Leading edge of the title inside the row.
    static func titleLeading(_ size: DynamicTypeSize) -> CGFloat {
        return badgeSide(size) + spacing
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: LearnLessonRow.spacing) {
                badge
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        title
                            .fixedSize(horizontal: false, vertical: true)
                        cardCount
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    title
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    cardCount
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.secondary.opacity(0.6))
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: Alignment.leading)
            .padding(.vertical, SectionRowMetrics.controlInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.lessonRowLabel(row.title, cards: row.cardCount))
        .accessibilityIdentifier("learn_lesson_" + row.lesson.rawValue)
    }

    private var badge: some View {
        let side: CGFloat = LearnLessonRow.badgeSide(dynamicTypeSize)
        return Text(verbatim: String(row.number))
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(Color.white)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: side, height: side)
            .background {
                Circle().fill(Theme.prominentTint)
            }
    }

    private var title: some View {
        Text(verbatim: row.title)
            .font(.body)
            .foregroundStyle(Color.primary)
    }

    private var cardCount: some View {
        Text(verbatim: S.lessonCardCount(row.cardCount))
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(Color.secondary)
            .lineLimit(1)
    }
}
