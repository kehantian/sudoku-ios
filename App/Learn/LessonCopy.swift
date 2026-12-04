import Foundation
import SudokuCore

/// Words of the 「教学」 lessons (PLAN-e4 D2, §7.4, §7.5): Core `LessonCatalog` holds the structure, this file the
/// copy as catalog keys with their zh-Hans source (APP-7, PLAN-app7 §2.5). Exhaustive switches over `LessonID` /
/// `LessonGroup`, none over `Technique`, so a new lesson without a title is a compile error. The card texts are KT's (the Polished column of `copy-polish.md`), verbatim.
enum LessonCopy {
    static func groupTitle(_ group: LessonGroup) -> String {
        switch group {
        case .basics:
            return L10n.string("lesson.group.basics", "基础")
        case .techniques:
            return L10n.string("lesson.group.techniques", "技巧")
        case .killer:
            return L10n.string("lesson.group.killer", "杀手数独")
        case .math:
            return L10n.string("lesson.group.math", "数学")
        }
    }

    static func title(_ id: LessonID) -> String {
        switch id {
        case .rules:
            return L10n.string("lesson.rules.title", "数独是什么")
        case .singles:
            return L10n.string("lesson.singles.title", "最后一个数")
        case .locked:
            return L10n.string("lesson.locked.title", "区块")
        case .pairs:
            return L10n.string("lesson.pairs.title", "数对与数组")
        case .xwing:
            return L10n.string("lesson.xwing.title", "X翼")
        }
    }

    /// One text per card, in card order (E4c: rules card 5 and the last card of each technique lesson, KT's
    /// practice texts, verbatim).
    static func texts(_ id: LessonID) -> [String] {
        switch id {
        case .rules:
            return [
                L10n.string("lesson.rules.card.1", "一共 81 个格子，有些已经填好了。把空格填满，就完成了。"),
                L10n.string("lesson.rules.card.2", "每一行、每一列，1 到 9 都要各出现一次。"),
                L10n.string("lesson.rules.card.3", "粗线围出了九个宫。每个宫里，1 到 9 也要各出现一次。"),
                L10n.string("lesson.rules.card.4", "就像排座位：同一行、同一列、同一宫里，谁也不能重复。"),
                L10n.string("lesson.rules.card.5", "试一试：把小棋盘填满，每行、每列、每宫 1 到 4 各一次。"),
            ]
        case .singles:
            return [
                L10n.string("lesson.singles.card.1", "这一格的行、列、宫里，已经有 8 个不同的数。剩下的那一个只能填在这里，叫「唯余」。"),
                L10n.string("lesson.singles.card.2", "换个看法，盯住一个数。这一行里只有一格能放它，就只能填这格，叫「排除」。"),
                L10n.string("lesson.singles.card.3", "这是一道真题。点棋盘下的小箭头，一步一步看。"),
                L10n.string("lesson.singles.card.4", "试一试：哪一格的行、列、宫里已经有 8 个不同的数？点出那一格。"),
            ]
        case .locked:
            return [
                L10n.string("lesson.locked.card.1", "在这个宫里，一个数只能放进这两格。这两格又正好在同一列。"),
                L10n.string("lesson.locked.card.2", "不管它落在哪一格，都占着这一列。所以这一列别处，就不会是它了。"),
                L10n.string("lesson.locked.card.3", "这是真题里的「区块」。用小箭头，看看它前后几步。"),
                L10n.string("lesson.locked.card.4", "试一试：这个数在宫里只能放进同一列的两格。点出这一列里可以划掉它的格子。"),
            ]
        case .pairs:
            return [
                L10n.string("lesson.pairs.card.1", "这两格都只剩同样的两个数。这两个数，一定就分给这两格了。"),
                L10n.string("lesson.pairs.card.2", "就像两个人占了两个座位，别人没法再用。同一行别处，删去这两个数。"),
                L10n.string("lesson.pairs.card.3", "三个数只能放进这三格，也一样。这三格一定被它们占满，别的候选都删去。"),
                L10n.string("lesson.pairs.card.4", "这是真题里的「数对」。用小箭头前后看看。"),
                L10n.string("lesson.pairs.card.5", "试一试：找出只剩同样两个数的那两格，再点出同一行里该删去这两个数的格子。"),
            ]
        case .xwing:
            return [
                L10n.string("lesson.xwing.card.1", "同一个数，在两行里都只能放进同样的两列。这四个格子，正好围成一个长方形。"),
                L10n.string("lesson.xwing.card.2", "它不是占这条对角线，就是占那条。不管哪种，这两列别处都不会是它。"),
                L10n.string("lesson.xwing.card.3", "这是真题里的「X翼」。用小箭头前后看看。"),
                L10n.string("lesson.xwing.card.4", "试一试：同一个数在两行里都只能放进同样的两列。点出这两列里可以划掉它的格子。"),
            ]
        }
    }
}

/// One card of a lesson as shown: its position in the lesson's `cards`, the Core card and its text.
struct DeckCard: Hashable {
    let index: Int
    let card: LessonCard
    let text: String
}

/// The cards a lesson shows (PLAN-e4 §7.2, §7.5): cards zipped with their texts (the shorter list wins); a card
/// whose demo has no puzzle is dropped, never drawn empty.
enum LessonDeck {
    static func cards(for lesson: Lesson) -> [DeckCard] {
        let texts: [String] = LessonCopy.texts(lesson.id)
        var result: [DeckCard] = []
        let count: Int = min(texts.count, lesson.cards.count)
        for k in 0..<count {
            let card: LessonCard = lesson.cards[k]
            if let demo = card.demo, LessonCatalog.demoPuzzle(demo) == nil {
                continue
            }
            result.append(DeckCard(index: k, card: card, text: texts[k]))
        }
        return result
    }

    static func cards(for id: LessonID) -> [DeckCard] {
        guard let lesson = LessonCatalog.lesson(id) else { return [] }
        return LessonDeck.cards(for: lesson)
    }
}
