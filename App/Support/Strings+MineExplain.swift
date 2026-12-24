import Foundation
import SudokuCore

/// Minefield explanation strings (minefield M7, plan §4.2): the mistake card, the two explain-only technique names and
/// one sentence form per hint step. zh-Hans is the source; the zh-Hant and en drafts are `needs_review` in the catalog
/// until KT reviews them (K-M17).
///
/// Core names a sentence by `MineStep.templateKey`, but `scripts/l10n.py` needs literal keys, so every form is
/// chosen here by a `switch` and written with its literal key (`mineExplainRendered` returns the key it used, which
/// `MineL10nTests` compares with `templateKey`). Differences from `templateKey`, all deliberate:
/// - a trial's key gets `.now` or `.chain` (with or without 「顺着推 k 步」);
/// - an overlap step always uses `overlap.both` (L3 steps in real traces always conclude on both sides);
/// - routine steps (`MineStep.isRoutine`: `unit.safe`, `clue.zero`, `clue.safe`) have no wording: they never get a
///   card (M7 decision 1 = option B: the explain board shows their safe cells as light rings instead);
/// - any shape a form cannot say (a routine step, an overlap that is not the two-sided shape, a region step with
///   both kinds of conclusion, missing premises or trial facts) falls back to the 直接给出 sentence.
/// Cells, cell lists and units reuse the sudoku explanation's names (`explainCellName`, `explainCells`,
/// `explainCellsInUnit`, `explainHouseName`), which already handle zh-Hant's 行 / 列 swap.
extension S {
    // MARK: - Titles

    /// Technique name of a step card: 饱和 … 排查 (the custom sheet's names), 试探, 直接给出.
    static func mineTechniqueName(_ technique: MineTechnique) -> String {
        switch technique {
        case .unitSaturation, .clueSaturation:
            return mineTechnique(MineTechniqueLevel.saturation)
        case .subset:
            return mineTechnique(MineTechniqueLevel.subset)
        case .overlap:
            return mineTechnique(MineTechniqueLevel.overlap)
        case .region:
            return mineTechnique(MineTechniqueLevel.region)
        case .cases:
            return mineTechnique(MineTechniqueLevel.cases)
        case .trial:
            return L10n.string("mine.technique.trial", "试探")
        case .reveal:
            return L10n.string("mine.technique.reveal", "直接给出")
        }
    }

    /// Title of the mistake card.
    static var mineExplainMistakeTitle: String { L10n.string("mine.explain.mistake.title", "标错了") }

    /// Mistake card: 「第 4 行第 2 列标错了，讲解时当作未定。」 / 「有 3 格标错了，讲解时当作未定。」.
    static func mineExplainMistake(_ cells: [Int], voice: ExplainVoice = ExplainVoice.visible) -> String {
        if cells.count == 1, let first = cells.first {
            let text: String = L10n.string("mine.explain.mistake.one", "%@标错了，讲解时当作未定。",
                                           .str(explainCellName(first, voice: voice)))
            return S.sentenceStart(text)
        }
        return L10n.string("mine.explain.mistake.many", "有 %lld 格标错了，讲解时当作未定。", .int(cells.count))
    }

    // MARK: - Sentences

    /// The sentence of `step`, shown or spoken (the two differ only in how a language names a cell).
    static func mineExplainSentence(_ step: MineStep, voice: ExplainVoice = ExplainVoice.visible) -> String {
        return mineExplainRendered(step, voice: voice).text
    }

    /// The catalog key `mineExplainSentence` uses for `step` (tests: the correspondence with `templateKey`).
    static func mineExplainKey(_ step: MineStep) -> String {
        return mineExplainRendered(step, voice: ExplainVoice.visible).key
    }

    /// The sentence of `step` and the key it was built from.
    static func mineExplainRendered(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String) {
        let form: (key: String, text: String)? = mineExplainForm(step, voice: voice)
        let chosen: (key: String, text: String) = form ?? mineExplainReveal(step, voice: voice)
        return (key: chosen.key, text: S.sentenceStart(chosen.text))
    }

    /// The technique's own form, nil when the step does not have a shape the form can say.
    private static func mineExplainForm(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String)? {
        switch step.technique {
        case .unitSaturation:
            guard let premise = step.premises.first, !step.mines.isEmpty, step.safes.isEmpty else { return nil }
            let text: String = L10n.string("mine.explain.unit.mines",
                                           "%1$@还差 %2$lld 颗雷，正好只剩%3$@没定，所以是雷。",
                                           .str(mineSubject(premise, voice: voice)), .int(premise.remaining),
                                           .str(mineCells(step.mines, within: premise, voice: voice)))
            return (key: "mine.explain.unit.mines", text: text)
        case .clueSaturation:
            guard let premise = step.premises.first, !step.mines.isEmpty, step.safes.isEmpty else { return nil }
            let text: String = L10n.string("mine.explain.clue.mines",
                                           "%1$@周围还差 %2$lld 颗雷，正好只剩%3$@没定，所以是雷。",
                                           .str(mineSubject(premise, voice: voice)), .int(premise.remaining),
                                           .str(mineCells(step.mines, within: nil, voice: voice)))
            return (key: "mine.explain.clue.mines", text: text)
        case .subset:
            return mineExplainSubset(step, voice: voice)
        case .overlap:
            return mineExplainOverlap(step, voice: voice)
        case .region:
            return mineExplainRegion(step, voice: voice)
        case .cases:
            return mineExplainCases(step, voice: voice)
        case .trial:
            return mineExplainTrial(step, voice: voice)
        case .reveal:
            return nil
        }
    }

    /// 包含 (premises: inner, outer). Safe: the inner constraint's mines are all the outer one still needs. Mines: the
    /// outer one needs exactly as many more as it has cells outside the inner one.
    private static func mineExplainSubset(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String)? {
        guard step.premises.count == 2 else { return nil }
        let inner: MinePremise = step.premises[0]
        let outer: MinePremise = step.premises[1]
        if step.mines.isEmpty && !step.safes.isEmpty {
            let text: String = L10n.string(
                "mine.explain.subset.safe",
                "%1$@还差的 %2$lld 颗雷只能落在%3$@里，而%3$@一共也只差 %2$lld 颗，所以%3$@的其余%4$@是安全的。",
                .str(mineSubject(inner, voice: voice)), .int(inner.remaining), .str(mineArea(outer, voice: voice)),
                .str(mineCells(step.safes, within: outer, voice: voice)))
            return (key: "mine.explain.subset.safe", text: text)
        }
        if step.safes.isEmpty && !step.mines.isEmpty {
            let text: String = L10n.string(
                "mine.explain.subset.mines",
                "%1$@还差 %2$lld 颗雷，其中落在%3$@没定的格子里的正好 %4$lld 颗，所以剩下的%5$@是雷。",
                .str(mineSubject(outer, voice: voice)), .int(outer.remaining), .str(mineArea(inner, voice: voice)),
                .int(inner.remaining), .str(mineCells(step.mines, within: outer, voice: voice)))
            return (key: "mine.explain.subset.mines", text: text)
        }
        return nil
    }

    /// 交叠 (premises: A, B; `region` = the shared cells): only the two-sided shape real traces produce, in which A's
    /// own cells are exactly the safe conclusions and B's own cells exactly the mines.
    private static func mineExplainOverlap(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String)? {
        guard step.premises.count == 2, !step.region.isEmpty, step.regionMines >= 0,
              step.regionMines == step.regionMaxMines else { return nil }
        let a: MinePremise = step.premises[0]
        let b: MinePremise = step.premises[1]
        let shared: [Int] = step.region
        let aOnly: [Int] = a.unknown.filter { (c: Int) -> Bool in !shared.contains(c) }
        let bOnly: [Int] = b.unknown.filter { (c: Int) -> Bool in !shared.contains(c) }
        guard !aOnly.isEmpty, !bOnly.isEmpty, aOnly.sorted() == step.safes.sorted(),
              bOnly.sorted() == step.mines.sorted() else { return nil }
        let text: String = L10n.string(
            "mine.explain.overlap.both",
            "%1$@和%2$@共用%3$@，共用格里正好 %4$lld 颗雷：%1$@的另外%5$@是安全的，%2$@的另外%6$@是雷。",
            .str(mineArea(a, voice: voice)), .str(mineArea(b, voice: voice)),
            .str(explainCells(shared, many: ExplainCellsWord.these, voice: voice)), .int(step.regionMines),
            .str(mineCells(aOnly, within: a, voice: voice)), .str(mineCells(bOnly, within: b, voice: voice)))
        return (key: "mine.explain.overlap.both", text: text)
    }

    /// 区域计数 (premises: the units of family P, then those of family Q; P's undecided cells lie inside Q's).
    private static func mineExplainRegion(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String)? {
        let split: Int = step.firstGroup
        guard split >= 1, split < step.premises.count else { return nil }
        let p: [MinePremise] = Array(step.premises[0..<split])
        let q: [MinePremise] = Array(step.premises[split...])
        guard let pName = mineFamily(p), let qName = mineFamily(q) else { return nil }
        let pNeed: Int = p.reduce(0) { (sum: Int, premise: MinePremise) -> Int in sum + premise.remaining }
        let qNeed: Int = q.reduce(0) { (sum: Int, premise: MinePremise) -> Int in sum + premise.remaining }
        if step.mines.isEmpty && !step.safes.isEmpty {
            let text: String = L10n.string(
                "mine.explain.region.safe",
                "%1$@还差的 %2$lld 颗雷都在%3$@里，而%3$@一共也只差 %2$lld 颗，所以%3$@的其余%4$@是安全的。",
                .str(pName), .int(pNeed), .str(qName), .str(mineCells(step.safes, within: nil, voice: voice)))
            return (key: "mine.explain.region.safe", text: text)
        }
        if step.safes.isEmpty && !step.mines.isEmpty {
            let text: String = L10n.string(
                "mine.explain.region.mines",
                "%1$@一共还差 %2$lld 颗雷，其中落在%3$@没定的格子里的正好 %4$lld 颗，所以剩下的%5$@是雷。",
                .str(qName), .int(qNeed), .str(pName), .int(pNeed),
                .str(mineCells(step.mines, within: nil, voice: voice)))
            return (key: "mine.explain.region.mines", text: text)
        }
        return nil
    }

    /// 排查 (`region` = the enumerated cells, `arrangements` = how many ways the premises leave).
    private static func mineExplainCases(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String)? {
        guard !step.premises.isEmpty, !step.region.isEmpty else { return nil }
        let constraints: String = mineConstraintList(step.premises, voice: voice)
        let window: String = explainCells(step.region, many: ExplainCellsWord.these, voice: voice)
        let mines: String = mineCells(step.mines, within: nil, voice: voice)
        let safes: String = mineCells(step.safes, within: nil, voice: voice)
        if step.mines.isEmpty && step.safes.isEmpty { return nil }
        if step.safes.isEmpty {
            let text: String = L10n.string("mine.explain.cases.mines",
                                           "只看%1$@，%2$@一共只有 %3$lld 种放法，每一种里%4$@都是雷。",
                                           .str(constraints), .str(window), .int(step.arrangements), .str(mines))
            return (key: "mine.explain.cases.mines", text: text)
        }
        if step.mines.isEmpty {
            let text: String = L10n.string("mine.explain.cases.safe",
                                           "只看%1$@，%2$@一共只有 %3$lld 种放法，每一种里%4$@都是安全的。",
                                           .str(constraints), .str(window), .int(step.arrangements), .str(safes))
            return (key: "mine.explain.cases.safe", text: text)
        }
        let text: String = L10n.string("mine.explain.cases.both",
                                       "只看%1$@，%2$@一共只有 %3$lld 种放法，每一种里%4$@都是雷、%5$@都是安全的。",
                                       .str(constraints), .str(window), .int(step.arrangements), .str(mines),
                                       .str(safes))
        return (key: "mine.explain.cases.both", text: text)
    }

    /// 试探: the assumption, the chain length when there is one, what breaks.
    private static func mineExplainTrial(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String)? {
        guard let trial = step.trial else { return nil }
        let cell: String = explainCellName(trial.cell, voice: voice)
        let where_: String = mineArea(trial.broken, voice: voice)
        let failure: String = trial.tooMany
            ? L10n.string("mine.explain.trial.tooMany", "%@的雷就多了", .str(where_))
            : L10n.string("mine.explain.trial.tooFew", "%@的雷就放不够了", .str(where_))
        if trial.assumedMine {
            if trial.chainSteps > 0 {
                let text: String = L10n.string("mine.explain.trial.asMine.chain",
                                               "假设%1$@是雷，顺着推 %2$lld 步，%3$@，所以它是安全的。", .str(cell),
                                               .int(trial.chainSteps), .str(failure))
                return (key: "mine.explain.trial.asMine.chain", text: text)
            }
            let text: String = L10n.string("mine.explain.trial.asMine.now", "假设%1$@是雷，%2$@，所以它是安全的。",
                                           .str(cell), .str(failure))
            return (key: "mine.explain.trial.asMine.now", text: text)
        }
        if trial.chainSteps > 0 {
            let text: String = L10n.string("mine.explain.trial.asSafe.chain",
                                           "假设%1$@是安全的，顺着推 %2$lld 步，%3$@，所以它是雷。", .str(cell),
                                           .int(trial.chainSteps), .str(failure))
            return (key: "mine.explain.trial.asSafe.chain", text: text)
        }
        let text: String = L10n.string("mine.explain.trial.asSafe.now", "假设%1$@是安全的，%2$@，所以它是雷。",
                                       .str(cell), .str(failure))
        return (key: "mine.explain.trial.asSafe.now", text: text)
    }

    /// 直接给出, also the fallback of every other form: the mines when the step decides any, else the safe cells.
    private static func mineExplainReveal(_ step: MineStep, voice: ExplainVoice) -> (key: String, text: String) {
        if !step.mines.isEmpty {
            let text: String = L10n.string("mine.explain.reveal.mine",
                                           "这一步没有现成的技巧可讲，直接给出答案：%@是雷。",
                                           .str(mineCells(step.mines, within: nil, voice: voice)))
            return (key: "mine.explain.reveal.mine", text: text)
        }
        let text: String = L10n.string("mine.explain.reveal.safe",
                                       "这一步没有现成的技巧可讲，直接给出答案：%@是安全的。",
                                       .str(mineCells(step.safes, within: nil, voice: voice)))
        return (key: "mine.explain.reveal.safe", text: text)
    }

    // MARK: - Fragments

    /// A constraint as the one that still needs mines: 「第 3 行」, 「第 3 行第 3 列的数字 2」.
    static func mineSubject(_ premise: MinePremise, voice: ExplainVoice) -> String {
        switch premise.ref {
        case .unit(let house):
            return explainHouseName(house)
        case .clue(let cell):
            return L10n.string("mine.explain.clue", "%1$@的数字 %2$lld", .str(explainCellName(cell, voice: voice)),
                               .int(premise.total))
        }
    }

    /// A constraint as the place its cells are in: 「第 3 行」, 「第 3 行第 3 列周围」.
    static func mineArea(_ premise: MinePremise, voice: ExplainVoice) -> String {
        switch premise.ref {
        case .unit(let house):
            return explainHouseName(house)
        case .clue(let cell):
            return L10n.string("mine.explain.clue.around", "%@周围", .str(explainCellName(cell, voice: voice)))
        }
    }

    /// Cells of a conclusion: by their column (row) inside a row (column) premise, 「第 8、9 行」; otherwise the
    /// sudoku explanation's compact names, 「这 4 格」 for more than two scattered cells.
    private static func mineCells(_ cells: [Int], within premise: MinePremise?, voice: ExplainVoice) -> String {
        if let p = premise, case .unit(let house) = p.ref {
            let inside: Bool = cells.allSatisfy { (c: Int) -> Bool in house.cells.contains(c) }
            if inside, let text = explainCellsInUnit(cells, unit: house) {
                return text
            }
        }
        return explainCells(cells, many: ExplainCellsWord.these, voice: voice)
    }

    /// Units of one kind as a family: 「第 1、2 行」, 「第 4、5、6 列」, 「第 1、4 宫」; nil when the premises are not
    /// all rows, all columns or all boxes.
    private static func mineFamily(_ premises: [MinePremise]) -> String? {
        var rows: [Int] = []
        var columns: [Int] = []
        var boxes: [Int] = []
        for premise in premises {
            guard case .unit(let house) = premise.ref else { return nil }
            switch house {
            case .row(let r):
                rows.append(r + 1)
            case .column(let c):
                columns.append(c + 1)
            case .box(let b):
                boxes.append(b + 1)
            }
        }
        if !rows.isEmpty && columns.isEmpty && boxes.isEmpty {
            return L10n.string("mine.explain.family.rows", "第 %@ 行", .str(explainNumberList(rows)))
        }
        if !columns.isEmpty && rows.isEmpty && boxes.isEmpty {
            return L10n.string("mine.explain.family.columns", "第 %@ 列", .str(explainNumberList(columns)))
        }
        if !boxes.isEmpty && rows.isEmpty && columns.isEmpty {
            return L10n.string("mine.explain.family.boxes", "第 %@ 宫", .str(explainNumberList(boxes)))
        }
        return nil
    }

    /// The constraints of a 排查 step: named when there are at most two, else 「标出的这 4 处」 (the board highlights
    /// them; real steps can have more than five).
    private static func mineConstraintList(_ premises: [MinePremise], voice: ExplainVoice) -> String {
        if premises.count <= 2 {
            return L10n.list(premises.map { (p: MinePremise) -> String in mineSubject(p, voice: voice) }, .houses)
        }
        return L10n.string("mine.explain.premises.many", "标出的这 %lld 处", .int(premises.count))
    }
}
