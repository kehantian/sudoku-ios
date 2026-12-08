import Foundation
import SudokuCore

/// The lessons the visionOS Learn window shows (learn-infinite plan v2 §3.2, §4.3, KT decision D-L3): the groups
/// shipped in this slice, in `LessonCatalog` order, each lesson numbered across the whole list as on iOS
/// (`LearnListView.sections`). 杀手数独 stays hidden (killer play is not on visionOS).
enum VisionLearnCatalog {
    /// The groups shipped: 基础 and 技巧 (S3–S4, 5 lessons) and 数学 (S5, 10 lessons): 15 lessons (KT decision D-L3).
    static let shippedGroups: [LessonGroup] = [LessonGroup.basics, LessonGroup.techniques, LessonGroup.math]

    /// The non-empty sections of `groups`, in catalog order; a lesson with no card is left out, and the rows are
    /// numbered 1, 2, … across the sections.
    static func sections(groups: [LessonGroup] = VisionLearnCatalog.shippedGroups) -> [VisionLearnSection] {
        var result: [VisionLearnSection] = []
        var number: Int = 1
        for group in LessonCatalog.groups where groups.contains(group) {
            var rows: [VisionLearnRow] = []
            for lesson in LessonCatalog.lessons(in: group) {
                let count: Int = LessonDeck.cards(for: lesson).count
                guard count > 0 else { continue }
                rows.append(VisionLearnRow(lesson: lesson.id, number: number, title: LessonCopy.title(lesson.id),
                                           cardCount: count))
                number += 1
            }
            if !rows.isEmpty {
                result.append(VisionLearnSection(group: group, rows: rows))
            }
        }
        return result
    }

    /// The link of lesson `id` opened on the card whose Core index (`DeckCard.index`) is exactly `card`, if the
    /// lesson is in one of `groups` and its deck shows that card; nil otherwise (an unknown or hidden lesson, a
    /// negative or missing card).
    static func link(id: String, card: Int, groups: [LessonGroup] = VisionLearnCatalog.shippedGroups) -> LessonLink? {
        guard card >= 0, let lessonID = LessonID(rawValue: id), let lesson = LessonCatalog.lesson(lessonID),
              groups.contains(lesson.group) else { return nil }
        let deck: [DeckCard] = LessonDeck.cards(for: lesson)
        guard deck.contains(where: { (c: DeckCard) -> Bool in c.index == card }) else { return nil }
        return LessonLink(lesson: lessonID, card: card)
    }

    /// The link of a `-vision-lesson` selector (`VisionLaunchOptions.lesson`), validated as `link(id:card:groups:)`.
    static func link(selector: VisionLessonSelector?,
                     groups: [LessonGroup] = VisionLearnCatalog.shippedGroups) -> LessonLink? {
        guard let shown = selector else { return nil }
        return VisionLearnCatalog.link(id: shown.id, card: shown.card, groups: groups)
    }
}

/// One section of the Learn list: a group's title and its rows.
struct VisionLearnSection: Identifiable, Equatable {
    let group: LessonGroup
    let rows: [VisionLearnRow]

    var id: LessonGroup {
        return group
    }
}

/// One row of the Learn list: the lesson, its running number, its localized title and its card count (spoken only).
struct VisionLearnRow: Identifiable, Equatable {
    let lesson: LessonID
    let number: Int
    let title: String
    let cardCount: Int

    var id: LessonID {
        return lesson
    }
}
