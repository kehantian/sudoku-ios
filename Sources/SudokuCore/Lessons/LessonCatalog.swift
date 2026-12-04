import Foundation

/// The 「教学」 lessons (PLAN-e4 §7.2). Later batches append cases; nothing is renamed.
public enum LessonID: String, Hashable, Sendable, CaseIterable {
    case rules
    case singles
    case locked
    case pairs
    case xwing
    // 数学 (teach E5): no techniques, so no explain chip links to them.
    case latin
    case count
    case seventeen
    case coloring
    case killerMath
    case gauss
    // 数学 (teach E5c).
    case exactCover
    case integerProgram
    case symmetry
    case growth
    // 杀手数独 (teach E5b): technique lessons, so explain chips link here through `entry(for:)`.
    case sum45
    case cages
    // 杀手数独 (teach E6): one lesson per explain-only killer technique.
    case pair45
    case cageLock
    case cageClash
}

/// Sections of the 「教学」 list, in display order (基础 / 技巧 / 杀手数独 / 数学).
public enum LessonGroup: String, Hashable, Sendable, CaseIterable {
    case basics
    case techniques
    case killer
    case math
}

/// A real explained step of a lesson: the first step of `technique` with `variant` in the trace of
/// `LessonPuzzles.puzzle(for: technique)`.
public struct LessonDemo: Hashable, Sendable {
    public let technique: Technique
    public let variant: StepVariant

    public init(technique: Technique, variant: StepVariant) {
        self.technique = technique
        self.variant = variant
    }
}

/// What a lesson card shows above its text.
public enum LessonCardKind: Hashable, Sendable {
    /// A hand-built board figure, named (for example "rules.grid").
    case board(String)
    /// The demo step drawn in stages `firstStage...lastStage` (0 = where, 1 = why, 2 = result).
    case pattern(LessonDemo, firstStage: Int, lastStage: Int)
    /// The demo puzzle, steppable.
    case demo(LessonDemo)
    /// A tappable small board (teach E4c): "rules4" = `LatinExercise.rules4`, "latin4" = `LatinExercise.latin4`;
    /// "sym4" = `SymmetryExercise.sym4` (teach E5c, keys instead of digits); "combo", "combo.2.3", "combo.2.10" =
    /// `CageExplorer.named` (teach E5b, the combination explorer).
    case exercise(String)
    /// A practice board (teach E4c): the demo step's board, read-only; the player taps the cells `goal` asks for
    /// (`LessonPractice`).
    case practice(LessonDemo, goal: LessonPracticeGoal)
    /// A drawn figure that is not a 9 x 9 board (teach E5, the 数学 group), named (for example "gauss.bars"). The same
    /// name may appear on several cards of a lesson; the app draws later occurrences as later states.
    case figure(String)
}

public struct LessonCard: Hashable, Sendable {
    public let kind: LessonCardKind

    public init(kind: LessonCardKind) {
        self.kind = kind
    }

    /// The demo step of a `pattern`, `demo` or `practice` card; nil for a board figure or an exercise.
    public var demo: LessonDemo? {
        switch kind {
        case .board:
            return nil
        case .pattern(let demo, _, _):
            return demo
        case .demo(let demo):
            return demo
        case .exercise:
            return nil
        case .practice(let demo, _):
            return demo
        case .figure:
            return nil
        }
    }
}

public struct Lesson: Hashable, Sendable {
    public let id: LessonID
    public let group: LessonGroup
    /// Techniques this lesson teaches (explain mode links them here).
    public let techniques: [Technique]
    public let cards: [LessonCard]

    public init(id: LessonID, group: LessonGroup, techniques: [Technique], cards: [LessonCard]) {
        self.id = id
        self.group = group
        self.techniques = techniques
        self.cards = cards
    }
}

/// A lesson opened on a card (0-based).
public struct LessonEntry: Hashable, Sendable {
    public let lesson: LessonID
    public let card: Int

    public init(lesson: LessonID, card: Int) {
        self.lesson = lesson
        self.card = card
    }
}

/// Structure of the lessons (copy lives in the app, PLAN-e4 D2). E4 data: 基础 `rules`, 技巧 `singles`, `locked`,
/// `pairs`, `xwing`; E5: 数学 `latin`, `count`, `seventeen`, `coloring`, `killerMath`, `gauss` (COPY-E5-E6-FINAL §3.1);
/// E5c: 数学 `exactCover`, `integerProgram`, `symmetry`, `growth` (§3.3); E5b: 杀手数独 `sum45`, `cages` (§3.2);
/// E6: 杀手数独 `pair45`, `cageLock`, `cageClash` (§3.4).
public enum LessonCatalog {
    /// Every lesson, in list order (within a group, the order of this list).
    public static let lessons: [Lesson] = [rules(), singles(), locked(), pairs(), xwing(), sum45(), cages(), pair45(),
                                           cageLock(), cageClash(), latin(), count(), seventeen(), coloring(),
                                           killerMath(), gauss(), exactCover(), integerProgram(), symmetry(),
                                           growth()]

    public static func lesson(_ id: LessonID) -> Lesson? {
        let all: [Lesson] = LessonCatalog.lessons
        return all.first { (l: Lesson) -> Bool in l.id == id }
    }

    public static func lessons(in group: LessonGroup) -> [Lesson] {
        let all: [Lesson] = LessonCatalog.lessons
        return all.filter { (l: Lesson) -> Bool in l.group == group }
    }

    /// Groups that have at least one lesson, in `LessonGroup.allCases` order.
    public static var groups: [LessonGroup] {
        let all: [Lesson] = LessonCatalog.lessons
        return LessonGroup.allCases.filter { (g: LessonGroup) -> Bool in
            all.contains { (l: Lesson) -> Bool in l.group == g }
        }
    }

    /// The lesson that teaches `technique`, on the first card whose demo uses it (else card 0); nil if no lesson
    /// teaches it. Data-driven: no switch over `Technique`.
    public static func entry(for technique: Technique) -> LessonEntry? {
        let all: [Lesson] = LessonCatalog.lessons
        for lesson in all where lesson.techniques.contains(technique) {
            for (index, card) in lesson.cards.enumerated() {
                if let demo = card.demo, demo.technique == technique {
                    return LessonEntry(lesson: lesson.id, card: index)
                }
            }
            return LessonEntry(lesson: lesson.id, card: 0)
        }
        return nil
    }

    /// The puzzle whose trace holds the demo step.
    public static func demoPuzzle(_ demo: LessonDemo) -> Puzzle? {
        return LessonPuzzles.puzzle(for: demo.technique)
    }

    /// Index of the first step with the demo's technique and variant.
    public static func demoIndex(_ demo: LessonDemo, in trace: SolveTrace) -> Int? {
        return trace.steps.firstIndex { (s: SolveStep) -> Bool in
            s.technique == demo.technique && s.variant == demo.variant
        }
    }

    // MARK: - Lessons

    private static func board(_ name: String) -> LessonCard {
        return LessonCard(kind: LessonCardKind.board(name))
    }

    private static func pattern(_ technique: Technique, _ variant: StepVariant, _ first: Int,
                                _ last: Int) -> LessonCard {
        let demo = LessonDemo(technique: technique, variant: variant)
        return LessonCard(kind: LessonCardKind.pattern(demo, firstStage: first, lastStage: last))
    }

    private static func demo(_ technique: Technique, _ variant: StepVariant) -> LessonCard {
        return LessonCard(kind: LessonCardKind.demo(LessonDemo(technique: technique, variant: variant)))
    }

    private static func exercise(_ name: String) -> LessonCard {
        return LessonCard(kind: LessonCardKind.exercise(name))
    }

    private static func figure(_ name: String) -> LessonCard {
        return LessonCard(kind: LessonCardKind.figure(name))
    }

    private static func practice(_ technique: Technique, _ variant: StepVariant,
                                 _ goal: LessonPracticeGoal) -> LessonCard {
        let demo = LessonDemo(technique: technique, variant: variant)
        return LessonCard(kind: LessonCardKind.practice(demo, goal: goal))
    }

    /// 数独是什么: the grid, rows and columns, boxes, a clash, then the 4 x 4 exercise (E4c).
    private static func rules() -> Lesson {
        let cards: [LessonCard] = [board("rules.grid"), board("rules.lines"), board("rules.box"),
                                   board("rules.clash"), exercise("rules4")]
        return Lesson(id: LessonID.rules, group: LessonGroup.basics, techniques: [], cards: cards)
    }

    /// 最后一个数: 唯余 (g1), 排除 (g2), the g2 puzzle, then practice on the g1 step (E4c).
    private static func singles() -> Lesson {
        let cards: [LessonCard] = [pattern(.nakedSingle, .plain, 0, 2), pattern(.hiddenSingle, .plain, 0, 2),
                                   demo(.hiddenSingle, .plain), practice(.nakedSingle, .plain, .nakedSingle)]
        return Lesson(id: LessonID.singles, group: LessonGroup.techniques,
                      techniques: [Technique.nakedSingle, Technique.hiddenSingle], cards: cards)
    }

    /// 区块: pointing in g3, then practice on that step (E4c).
    private static func locked() -> Lesson {
        let cards: [LessonCard] = [pattern(.lockedCandidates, .pointing, 0, 1),
                                   pattern(.lockedCandidates, .pointing, 2, 2), demo(.lockedCandidates, .pointing),
                                   practice(.lockedCandidates, .pointing, .pointingLine)]
        return Lesson(id: LessonID.locked, group: LessonGroup.techniques,
                      techniques: [Technique.lockedCandidates], cards: cards)
    }

    /// 数对与数组: naked pair in g4, hidden triple in g5, then practice on the g4 pair (E4c).
    private static func pairs() -> Lesson {
        let cards: [LessonCard] = [pattern(.pair, .naked, 0, 1), pattern(.pair, .naked, 2, 2),
                                   pattern(.triple, .hidden, 0, 2), demo(.pair, .naked),
                                   practice(.pair, .naked, .nakedPairRow)]
        return Lesson(id: LessonID.pairs, group: LessonGroup.techniques,
                      techniques: [Technique.pair, Technique.triple], cards: cards)
    }

    /// X翼: g6, then practice on that step (E4c).
    private static func xwing() -> Lesson {
        let cards: [LessonCard] = [pattern(.xWing, .plain, 0, 1), pattern(.xWing, .plain, 2, 2),
                                   demo(.xWing, .plain), practice(.xWing, .plain, .xWingRows)]
        return Lesson(id: LessonID.xwing, group: LessonGroup.techniques, techniques: [Technique.xWing],
                      cards: cards)
    }

    // MARK: - 杀手数独 (teach E5b, COPY-E5-E6-FINAL §3.2)

    /// 为什么总是 45: the paired bars, a row / column / box each 45, a drawn innie, the killer fixture's first innie
    /// (step 31), then practice on that step.
    private static func sum45() -> Lesson {
        let cards: [LessonCard] = [figure("gauss.bars"), board("sum45.houses"), board("sum45.innie"),
                                   demo(.ruleOf45, .innie), practice(.ruleOf45, .innie, .innieCell)]
        return Lesson(id: LessonID.sum45, group: LessonGroup.killer,
                      techniques: [Technique.ruleOf45, Technique.ruleOf45Multi], cards: cards)
    }

    /// 笼子：凑数: the explorer preset 2 cells / 3, free, preset 2 cells / 10, the killer fixture's first cage
    /// combination (step 1, chips), then practice on that step.
    private static func cages() -> Lesson {
        let cards: [LessonCard] = [exercise("combo.2.3"), exercise("combo"), exercise("combo.2.10"),
                                   demo(.cageCombination, .plain),
                                   practice(.cageCombination, .plain, .cageEliminations)]
        return Lesson(id: LessonID.cages, group: LessonGroup.killer,
                      techniques: [Technique.cageCombination, Technique.cageEnumeration], cards: cards)
    }

    // MARK: - 杀手数独, explain-only techniques (teach E6, COPY-E5-E6-FINAL §3.4)

    /// 两格的 45: a drawn row whose cages leave two cells (sum 14), the same row with the 2-cell combinations, the
    /// difference figure, the first real 45 法则（两格） sum step, then practice on that step.
    private static func pair45() -> Lesson {
        let cards: [LessonCard] = [board("pair45.sum"), board("pair45.sum"), board("pair45.diff"),
                                   demo(.ruleOf45Pair, .innie), practice(.ruleOf45Pair, .innie, .pairCells)]
        return Lesson(id: LessonID.pair45, group: LessonGroup.killer, techniques: [Technique.ruleOf45Pair],
                      cards: cards)
    }

    /// 每组都有的数: a cage whose combinations share a digit, the 3-cell cage of 8 in one box, the first real 笼子必有数
    /// step, then practice on that step.
    private static func cageLock() -> Lesson {
        let cards: [LessonCard] = [board("cageLock.menu"), board("cageLock.box"), demo(.cageLock, .plain),
                                   practice(.cageLock, .plain, .cageLockCells)]
        return Lesson(id: LessonID.cageLock, group: LessonGroup.killer, techniques: [Technique.cageLock],
                      cards: cards)
    }

    /// 两个笼子抢数: two cages in one row (three states of the same drawing), the first real 笼间组合 step, then
    /// practice on that step.
    private static func cageClash() -> Lesson {
        let cards: [LessonCard] = [board("cageClash.row"), board("cageClash.row"), board("cageClash.row"),
                                   demo(.cageClash, .plain), practice(.cageClash, .plain, .cageClashCells)]
        return Lesson(id: LessonID.cageClash, group: LessonGroup.killer, techniques: [Technique.cageClash],
                      cards: cards)
    }

    // MARK: - 数学 (teach E5, COPY-E5-E6-FINAL §3.1; no techniques)

    /// 拉丁方与 36 军官: a Latin square, the 4 x 4 board without boxes, the 36 officers, a 3 x 3 pair, the clash.
    private static func latin() -> Lesson {
        let cards: [LessonCard] = [figure("latin.square"), exercise("latin4"), figure("latin.officers"),
                                   figure("latin.pair3"), figure("latin.officers")]
        return Lesson(id: LessonID.latin, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 一共有多少种数独: the rolling count, its scale, the disguises (4 x 4 row swap), the essentially different count.
    private static func count() -> Lesson {
        let cards: [LessonCard] = [figure("count.roll"), figure("count.scale"), board("count.swap4"),
                                   figure("count.ess")]
        return Lesson(id: LessonID.count, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 至少 17 个数: the two-solution board (flicking on card 1, still on cards 2 and 3).
    private static func seventeen() -> Lesson {
        let cards: [LessonCard] = [board("seventeen.two"), board("seventeen.two"), board("seventeen.two")]
        return Lesson(id: LessonID.seventeen, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 给点涂颜色: cells as dots, the 20 peers, colours, one row's clique.
    private static func coloring() -> Lesson {
        let cards: [LessonCard] = [board("coloring.dots"), board("coloring.peers"), board("coloring.colors"),
                                   board("coloring.row")]
        return Lesson(id: LessonID.coloring, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 杀手数独里的数: sum ranges, the unique edge sums, the mirror, the rest of a row, odd digits.
    private static func killerMath() -> Lesson {
        let cards: [LessonCard] = [figure("killer.chips"), figure("killer.chips"), figure("killer.mirror"),
                                   board("killer.row45"), figure("killer.odd")]
        return Lesson(id: LessonID.killerMath, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 1 加到 9: paired bars, the staircase, the houses of the grid, squares.
    private static func gauss() -> Lesson {
        let cards: [LessonCard] = [figure("gauss.bars"), figure("gauss.staircase"), board("gauss.houses"),
                                   figure("gauss.squares")]
        return Lesson(id: LessonID.gauss, group: LessonGroup.math, techniques: [], cards: cards)
    }

    // MARK: - 数学 (teach E5c, COPY-E5-E6-FINAL §3.3; no techniques)

    /// 正好一次: floor tiles, the 4 x 4 exact-cover matrix (ticks, one choice, a full cover), dancing links.
    private static func exactCover() -> Lesson {
        let cards: [LessonCard] = [figure("cover.floor"), figure("cover.matrix"), figure("cover.matrix"),
                                   figure("cover.matrix"), figure("cover.links")]
        return Lesson(id: LessonID.exactCover, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 开关和等式: switches, one equation, a cage's equation, switches again.
    private static func integerProgram() -> Lesson {
        let cards: [LessonCard] = [figure("ip.switches"), figure("ip.equation"), figure("ip.cage"),
                                   figure("ip.switches")]
        return Lesson(id: LessonID.integerProgram, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 换个样子: the 4 x 4 board with keys, the permutation matrix, the count, two moves composed.
    private static func symmetry() -> Lesson {
        let cards: [LessonCard] = [exercise("sym4"), figure("sym.matrix"), figure("sym.count"),
                                   figure("sym.compose")]
        return Lesson(id: LessonID.symmetry, group: LessonGroup.math, techniques: [], cards: cards)
    }

    /// 更大的数独: four boards (cells), the choices, the filled grids, the fast method.
    private static func growth() -> Lesson {
        let cards: [LessonCard] = [figure("growth.bars"), figure("growth.bars"), figure("growth.bars"),
                                   figure("growth.bars")]
        return Lesson(id: LessonID.growth, group: LessonGroup.math, techniques: [], cards: cards)
    }
}
