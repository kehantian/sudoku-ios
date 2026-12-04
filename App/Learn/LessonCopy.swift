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
        case .latin:
            return L10n.string("lesson.latin.title", "拉丁方与 36 军官")
        case .count:
            return L10n.string("lesson.count.title", "一共有多少种数独")
        case .seventeen:
            return L10n.string("lesson.seventeen.title", "至少 17 个数")
        case .coloring:
            return L10n.string("lesson.coloring.title", "给点涂颜色")
        case .killerMath:
            return L10n.string("lesson.killerMath.title", "杀手数独里的数")
        case .gauss:
            return L10n.string("lesson.gauss.title", "1 加到 9")
        case .exactCover:
            return L10n.string("lesson.exactCover.title", "正好一次")
        case .integerProgram:
            return L10n.string("lesson.integerProgram.title", "开关和等式")
        case .symmetry:
            return L10n.string("lesson.symmetry.title", "换个样子")
        case .growth:
            return L10n.string("lesson.growth.title", "更大的数独")
        case .sum45:
            return L10n.string("lesson.sum45.title", "为什么总是 45")
        case .cages:
            return L10n.string("lesson.cages.title", "笼子：凑数")
        case .pair45:
            return L10n.string("lesson.pair45.title", "两格的 45")
        case .cageLock:
            return L10n.string("lesson.cageLock.title", "每组都有的数")
        case .cageClash:
            return L10n.string("lesson.cageClash.title", "两个笼子抢数")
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
        // 数学 (teach E5): COPY-E5-E6-FINAL §3.1, verbatim.
        case .latin:
            return [
                L10n.string("lesson.latin.card.1", "只管行和列、不分宫的方阵，叫拉丁方。数独，就是加上了宫的拉丁方。"),
                L10n.string("lesson.latin.card.2", "试一试：这个小方阵没有宫。每行、每列，1 到 4 各一次。"),
                L10n.string("lesson.latin.card.3", "36 个军官，6 种军衔，来自 6 个团。排成 6 行 6 列，每行、每列里，军衔和团都不重复。"),
                L10n.string("lesson.latin.card.4", "这就要把两张拉丁方叠起来，每种搭配正好出现一次。小方阵能做到，看图。"),
                L10n.string("lesson.latin.card.5", "换成 6 行 6 列，怎么排都不行，约 1900 年才证实。1959 年又查清：只有 2 和 6 不行。"),
            ]
        case .count:
            return [
                L10n.string("lesson.count.card.1", "把 81 格填满，一共有这么多种填法，约 67 万亿亿种。"),
                L10n.string("lesson.count.card.2", "地球上每人约分 8000 亿种。一秒看一种，要看宇宙年龄的约 1.5 万倍。"),
                L10n.string("lesson.count.card.3", "很多只是换了样子：数字换个名字，行或列换个位置，或者翻过来。这样的变法约 1.2 万亿种。"),
                L10n.string("lesson.count.card.4", "把换了样子的算作同一种，真正不同的约 55 亿种，比地球上的人还少。"),
            ]
        case .seventeen:
            return [
                L10n.string("lesson.seventeen.card.1", "路标太少，会走到两个地方。提示太少，题就有两个答案，这几格可以互换。"),
                L10n.string("lesson.seventeen.card.2", "17 个提示，就能只有一个答案。16 个，永远不够。这是 2012 年用电脑全部查完才知道的。"),
                L10n.string("lesson.seventeen.card.3", "只给 17 个数的题很难找，找到的约有 4.9 万道。"),
            ]
        case .coloring:
            return [
                L10n.string("lesson.coloring.card.1", "把每一格画成一个点。不能填同一个数的两格，就连一条线。"),
                L10n.string("lesson.coloring.card.2", "每个点连着 20 个点：同行 8 个，同列 8 个，同宫另外 4 个。全图共 810 条线。"),
                L10n.string("lesson.coloring.card.3", "填数就像给地图涂色：9 个数当 9 种颜色，连着的两点不能同色。给的数是先涂好的点。"),
                L10n.string("lesson.coloring.card.4", "一行的 9 个点两两相连，所以 9 种颜色一种也不能少。"),
            ]
        case .killerMath:
            return [
                L10n.string("lesson.killerMath.card.1", "2 格的笼子，最小 1+2=3，最大 8+9=17。3 格的，总和在 6 到 24 之间。"),
                L10n.string("lesson.killerMath.card.2", "靠两头的和，只有一种凑法。2 格：3、4、16、17。3 格：6、7、23、24。"),
                L10n.string("lesson.killerMath.card.3", "每个数都换成 10 减它：1 变 9，2 变 8。2 格凑 4 只有 1+3，凑 16 也就只有 9+7。"),
                L10n.string("lesson.killerMath.card.4", "一行 9 个数共 45。一个笼子在这行凑了 6，这行剩下的格就共 39。"),
                L10n.string("lesson.killerMath.card.5", "1 到 9 里有 5 个奇数。奇数个奇数相加还是奇数，所以每行的 45 是奇数。"),
            ]
        case .gauss:
            return [
                L10n.string("lesson.gauss.card.1", "1 和 9 凑 10，2 和 8、3 和 7、4 和 6 也是。4 个 10 再加中间的 5，就是 45。"),
                L10n.string("lesson.gauss.card.2", "1 加到 100：正着排一行，倒着排一行，每列都是 101，共 100 列。取一半，就是 5,050。"),
                L10n.string("lesson.gauss.card.3", "每行、每列、每宫都是 45，整盘 9 行共 405。45 法则就是从这里来的。"),
                L10n.string("lesson.gauss.card.4", "平方也一样：每一行的 1²+2²+…+9²，都是 285。"),
            ]
        // 数学 (teach E5c): COPY-E5-E6-FINAL §3.3, verbatim.
        case .exactCover:
            return [
                L10n.string("lesson.exactCover.card.1", "像拼地板：每块地方都要正好铺一次。数独的每条规则，也都是「正好一次」。"),
                L10n.string("lesson.exactCover.card.2", "每格一个数，每行、每列、每宫里每个数各一次：一共 324 条规则。"),
                L10n.string("lesson.exactCover.card.3", "「第几行第几列填几」，共 729 种选法。每一种都正好满足 4 条规则。"),
                L10n.string("lesson.exactCover.card.4", "解题，就是挑出 81 种选法，让 324 条规则各满足一次。"),
                L10n.string("lesson.exactCover.card.5", "电脑有个快办法：选了就把相关的线摘下，走不通再挂回去，叫「舞蹈链」。"),
            ]
        case .integerProgram:
            return [
                L10n.string("lesson.integerProgram.card.1", "把每种选法当成一个开关：「第几行第几列填几」，开或关，共 729 个。"),
                L10n.string("lesson.integerProgram.card.2", "每条规则写成一个等式：有关的开关里，正好开 1 个。共 324 条，给的数先开好。"),
                L10n.string("lesson.integerProgram.card.3", "杀手数独每个笼子再加一条：笼子里开着的数加起来，等于笼子的和。"),
                L10n.string("lesson.integerProgram.card.4", "排课表、排送货路线这类问题，也能写成这样的开关和等式。"),
            ]
        case .symmetry:
            return [
                L10n.string("lesson.symmetry.card.1", "试一试：点「换行」「换列」或「镜像」。小棋盘变了样，还是一个数独。"),
                L10n.string("lesson.symmetry.card.2", "换两行，就是用一个每行、每列只有一个 1、别处是 0 的方阵去乘棋盘。镜像，就是行和列对调。"),
                L10n.string("lesson.symmetry.card.3", "9×9 不破坏规则的换行法有 1,296 种，换列也是。再乘翻不翻的 2，共 3,359,232 种。"),
                L10n.string("lesson.symmetry.card.4", "连做两次变法，还是一种变法；每一种都能变回去。这样的一套变法，叫「群」。"),
            ]
        case .growth:
            return [
                L10n.string("lesson.growth.card.1", "数独还能更大：4×4、9×9、16×16、25×25。格子数是 16、81、256、625。"),
                L10n.string("lesson.growth.card.2", "选法涨得更快：64、729、4,096、15,625。"),
                L10n.string("lesson.growth.card.3", "填满的盘面，4×4 只有 288 种，9×9 约 67 万亿亿种。16×16 的，至今没人算出准数。"),
                L10n.string("lesson.growth.card.4", "什么大小都管用的快办法，至今没人找到。9×9 对电脑来说还是很容易。"),
            ]
        // 杀手数独 (teach E5b): COPY-E5-E6-FINAL §3.2, verbatim.
        case .sum45:
            return [
                L10n.string("lesson.sum45.card.1", "9 个人分别付 1 到 9 块钱，一共总是 45 块：两两凑成 4 个 10，再加中间的 5。"),
                L10n.string("lesson.sum45.card.2", "每一行、每一列、每一宫，都是 1 到 9 各一次，所以和都是 45。"),
                L10n.string("lesson.sum45.card.3", "整块在这一行里的笼子共 38，还差一格。那一格就是 45 − 38 = 7。"),
                L10n.string("lesson.sum45.card.4", "这是真题里的「45 法则」。用小箭头前后看看。"),
                L10n.string("lesson.sum45.card.5", "试一试：哪一行、列或宫里，只有一格不在整块的笼子里？点出那一格。"),
            ]
        case .cages:
            return [
                L10n.string("lesson.cages.card.1", "像找零：两枚不同的硬币凑 3 块，只能是 1 和 2。笼子里的数也不能重复。"),
                L10n.string("lesson.cages.card.2", "试一试：改格数和总和，看看能凑出哪几组。"),
                L10n.string("lesson.cages.card.3", "越靠中间，凑法越多。2 格凑 10 有 4 组，凑 3 或 17 只有 1 组。"),
                L10n.string("lesson.cages.card.4", "这是真题里的「笼子组合」。用小箭头前后看看。"),
                L10n.string("lesson.cages.card.5", "试一试：哪个笼子的每一组里都没有某个数？点出要划掉它的格子。"),
            ]
        case .pair45:
            return [
                L10n.string("lesson.pair45.card.1", "整块在这一行里的笼子共 31，还差两格。这两格加起来，就是 45 − 31 = 14。"),
                L10n.string("lesson.pair45.card.2", "两格凑 14，就像一个看不见的 2 格笼子：只能是 5+9、6+8。"),
                L10n.string("lesson.pair45.card.3", "一格在里、一格伸出去时，算出的是差：伸出去的那格比里面那格大 2。"),
                L10n.string("lesson.pair45.card.4", "这是真题里的「45 法则（两格）」。用小箭头前后看看。"),
                L10n.string("lesson.pair45.card.5", "试一试：哪一行、列或宫里，只有两格不在整块的笼子里？点出这两格。"),
            ]
        case .cageLock:
            return [
                L10n.string("lesson.cageLock.card.1", "两份套餐都有米饭，点哪份，米饭都会上。每组都有的数，一定在笼子里。"),
                L10n.string("lesson.cageLock.card.2", "3 格凑 8，只能是 1+2+5、1+3+4，都有 1。这 3 格都在一个宫里，宫里别处就不会是 1。"),
                L10n.string("lesson.cageLock.card.3", "这是真题里的「笼子必有数」。用小箭头前后看看。"),
                L10n.string("lesson.cageLock.card.4", "试一试：哪个笼子的每一组里都有这个数？点出笼子外面要划掉它的格子。"),
            ]
        case .cageClash:
            return [
                L10n.string("lesson.cageClash.card.1", "两个人抢一把椅子，只有一个能坐。同一行的两个笼子，也不能都用同一个数。"),
                L10n.string("lesson.cageClash.card.2", "右边 3 格凑 22，只能是 5+8+9、6+7+9，一定有 9。"),
                L10n.string("lesson.cageClash.card.3", "左边 2 格凑 10，就不能是 1+9，只剩 2+8、3+7、4+6。所以划掉 1 和 9。"),
                L10n.string("lesson.cageClash.card.4", "这是真题里的「笼间组合」。用小箭头前后看看。"),
                L10n.string("lesson.cageClash.card.5", "试一试：这两个笼子在抢同一个数。点出抢不到的笼子里要划掉数的格子。"),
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
