import Foundation
import SudokuCore

/// Every user-visible Chinese string of the app (no String Catalog, PLAN D4).
enum S {
    static let appTitle = "数独"
    static let modeClassic = "经典"
    static let modeKiller = "杀手数独"
    static let easy = "简单"
    static let medium = "中等"
    static let hard = "困难"
    static let expert = "专家"
    static let custom = "自定义"
    static let levels = "关卡"
    static let newGame = "新游戏"
    static let randomGame = "随机新游戏"
    static let resume = "继续"
    static let nextLevel = "下一关"
    static let playAgain = "再来一局"
    static let back = "返回"
    static let start = "开始"
    static let notes = "笔记"
    static let undo = "撤销"
    static let erase = "擦除"
    static let hint = "提示"
    static let generating = "生成中"
    static let completedTitle = "恭喜完成"
    static let done = "完成"
    static let time = "用时"
    static let hintsUsed = "提示"
    static let mistakes = "错误"
    static let errorHighlight = "错误提示"
    static let restart = "重新开始"
    static let random = "随机"
    static let customClues = "提示数"
    static let customTechnique = "最高技巧"
    static let customMaxCage = "最大笼"
    static let customGivens = "已知数"
    static let cellEmpty = "空"
    static let cellNotes = "笔记"
    static let completed = "已完成"
    static let played = "已玩过"
    static let more = "更多"
    static let infinite = "无限"
    static let infiniteMode = "无限模式"
    static let nextPuzzle = "下一题"
    static let infinitySymbol = "∞"
    static let skip = "跳过"
    static let stillWrong = "还有错误"
    static let cellError = "错误"
    static let streak = "连胜"
    static let bestStreak = "最佳连胜"
    static let settings = "设置"
    static let showTimer = "计时"
    static let haptics = "触感反馈"
    static let appearance = "外观"
    static let appearanceAuto = "自动"
    static let appearanceLight = "浅色"
    static let appearanceDark = "深色"
    static let fastest = "最快"
    static let totalTime = "总用时"
    /// Tab labels (PLAN-tabbar, Tab naming); tab 4 reuses `more`. `tabHistory` and `tabLearn` are also their screens'
    /// large titles.
    static let tabPlay = "游戏"
    static let tabHistory = "记录"
    static let historyEmpty = "暂无记录"
    /// 「教学」 tab (teach E4a, PLAN-e4 §3.1); also the large title of the lesson list (teach E4b).
    static let tabLearn = "教学"
    /// 「更多」 easter egg (seven quick taps on the version line).
    static let moreEgg = "\u{2764}\u{FE0F}兽王"

    /// 「记录」 section headers of the current and the previous local day.
    static let today = "今天"
    static let yesterday = "昨天"
    /// 「记录」 row accessibility: outcome words (completed reuses `completed`) and the new-best marker.
    static let outcomeSkipped = "已跳过"
    static let outcomeAbandoned = "未完成"
    static let newRecord = "新纪录"

    /// Version caption on 「更多」, e.g. "数独 0.3.0 (3)".
    static func versionCaption(version: String, build: String) -> String {
        return appTitle + " " + version + " (" + build + ")"
    }

    /// Technique names for levels 1...7.
    static let techniques: [String] = ["唯余", "排除", "区块", "数对", "数组", "X翼", "不限"]

    static func technique(_ level: Int) -> String {
        let i = min(max(level, 1), techniques.count) - 1
        return techniques[i]
    }

    static func levelTitle(_ n: Int) -> String {
        return "关卡 \(n)"
    }

    static func modeName(_ mode: GameMode) -> String {
        switch mode {
        case .classic:
            return modeClassic
        case .killer:
            return modeKiller
        }
    }

    static func presetName(_ preset: Preset) -> String {
        switch preset {
        case .easy:
            return easy
        case .medium:
            return medium
        case .hard:
            return hard
        case .expert:
            return expert
        }
    }

    /// "第3行第5列，7" / "第3行第5列，空" (+ "，笔记 1 2 3"); "第3行第5列，7，错误" when the digit is shown red.
    /// Row and column are 1-based.
    static func cellLabel(row: Int, col: Int, value: Int, notes: [Int], isError: Bool = false) -> String {
        var text = "第\(row)行第\(col)列，"
        if value > 0 {
            text += String(value)
            if isError {
                text += "，" + cellError
            }
        } else {
            text += cellEmpty
        }
        if !notes.isEmpty {
            let list = notes.map { String($0) }.joined(separator: " ")
            text += "，" + cellNotes + " " + list
        }
        return text
    }

    /// Short game title: "简单 · 12", "简单 · 随机", "自定义", "简单 · ∞", "自定义 · ∞".
    static func gameTitle(_ request: GenerationRequest) -> String {
        switch request.difficulty {
        case .preset(let preset):
            switch request.source {
            case .level(let n):
                return presetName(preset) + " · " + String(n)
            case .random:
                return presetName(preset) + " · " + random
            case .infinite:
                return presetName(preset) + " · " + infinitySymbol
            }
        case .customClassic, .customKiller:
            switch request.source {
            case .level, .random:
                return custom
            case .infinite:
                return custom + " · " + infinitySymbol
            }
        }
    }

    // MARK: - Home, infinite picker (accessibility phrases; the screens show icons + numbers only)

    /// "经典 · 无限" (infinite picker title).
    static func infiniteTitle(_ mode: GameMode) -> String {
        return modeName(mode) + " · " + infinite
    }

    /// "已完成 128".
    static func solvedCount(_ n: Int) -> String {
        return completed + " " + String(n)
    }

    /// "连胜 4".
    static func streakCount(_ n: Int) -> String {
        return streak + " " + String(n)
    }

    /// "最佳连胜 9".
    /// VoiceOver label of the victory screen's star row (APP-8, `completion_stars`): 「3 颗星中的 2 颗」.
    static func starsSpoken(earned: Int) -> String {
        return "3 颗星中的 " + String(earned) + " 颗"
    }

    static func bestStreakCount(_ n: Int) -> String {
        return bestStreak + " " + String(n)
    }

    /// "62%".
    static func percent(_ fraction: Double) -> String {
        let value = Int((min(max(fraction, 0), 1) * 100).rounded())
        return String(value) + "%"
    }

    /// Home preset tile: "简单，已完成 7/300".
    static func presetTileLabel(_ preset: Preset, done: Int, total: Int) -> String {
        return presetName(preset) + "，" + completed + " " + String(done) + "/" + String(total)
    }

    /// Home 无限 tile: "无限，连胜 4，已完成 17".
    static func infiniteTileLabel(streak current: Int, completed count: Int) -> String {
        return infinite + "，" + streakCount(current) + "，" + solvedCount(count)
    }

    /// Infinite picker row: "简单，已完成 12，连胜 4，最佳连胜 7" (+ "，继续" when a puzzle is in progress).
    static func infiniteRowLabel(_ name: String, completed count: Int, streak current: Int, best: Int,
                                 inProgress: Bool) -> String {
        var text = name + "，" + solvedCount(count) + "，" + streakCount(current) + "，" + bestStreakCount(best)
        if inProgress {
            text += "，" + resume
        }
        return text
    }

    /// Home hero: "继续，经典 · 简单 · 12，05:12，62%" / "开始，经典 · 简单 · 1".
    static func heroLabel(action: String, line: String, clock: String?, percentText: String?) -> String {
        var text = action + "，" + line
        if let value = clock {
            text += "，" + time + " " + value
        }
        if let value = percentText {
            text += "，" + value
        }
        return text
    }

    /// Level list header: "已完成 7/300，最快 03:05，总用时 37:26" (the fastest part only when one exists).
    static func levelsHeaderLabel(done: Int, total: Int, fastest: Int?, sum: Int) -> String {
        var text = completed + " " + String(done) + "/" + String(total)
        if let seconds = fastest {
            text += "，" + S.fastest + " " + TimeFormat.clock(seconds)
        }
        text += "，" + totalTime + " " + TimeFormat.clock(sum)
        return text
    }

    // MARK: - 「记录」 (PLAN-tabbar §2.3)

    /// Calendar of the day titles: gregorian in the current time zone.
    static func historyCalendar() -> Calendar {
        var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
        calendar.timeZone = TimeZone.current
        return calendar
    }

    /// Section header of the local day starting at `dayStart`: "今天", "昨天", "11月28日", or "2025年11月28日"
    /// when the year differs from the year of `now`.
    static func historyDayTitle(_ dayStart: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(dayStart, inSameDayAs: now) {
            return today
        }
        if let previous = calendar.date(byAdding: Calendar.Component.day, value: -1, to: now),
           calendar.isDate(dayStart, inSameDayAs: previous) {
            return yesterday
        }
        let units: Set<Calendar.Component> = [Calendar.Component.year, Calendar.Component.month,
                                              Calendar.Component.day]
        let day: DateComponents = calendar.dateComponents(units, from: dayStart)
        let current: Int = calendar.component(Calendar.Component.year, from: now)
        let year: Int = day.year ?? current
        let monthDay: String = String(day.month ?? 1) + "月" + String(day.day ?? 1) + "日"
        if year != current {
            return String(year) + "年" + monthDay
        }
        return monthDay
    }

    /// Row title: "经典 · 简单 · 3", "杀手数独 · 自定义 · ∞".
    static func historyTitle(_ request: GenerationRequest) -> String {
        return modeName(request.mode) + " · " + gameTitle(request)
    }

    static func outcomeName(_ outcome: HistoryOutcome) -> String {
        switch outcome {
        case .completed:
            return completed
        case .skipped:
            return outcomeSkipped
        case .abandoned:
            return outcomeAbandoned
        }
    }

    /// One history row: "已完成，经典 · 简单 · 3，提示 2，错误 3，用时 12:34，新纪录" (hints and mistakes only when
    /// > 0, the last part only for a new best; an assisted game without filled hints says "提示" without a count).
    static func historyRowLabel(_ record: HistoryRecord) -> String {
        var text: String = outcomeName(record.outcome) + "，" + historyTitle(record.request)
        if record.hints > 0 {
            text += "，" + hintsUsed + " " + String(record.hints)
        } else if record.assisted {
            // Explained but nothing filled in (teach E3, PLAN-teach §3.5): 「提示」 without a count.
            text += "，" + hintsUsed
        }
        if record.mistakes > 0 {
            text += "，" + mistakes + " " + String(record.mistakes)
        }
        text += "，" + time + " " + TimeFormat.clock(record.seconds)
        if record.newBest {
            text += "，" + newRecord
        }
        return text
    }

    /// Difficulty name only: "简单" or "自定义".
    static func difficultyName(_ difficulty: Difficulty) -> String {
        switch difficulty {
        case .preset(let preset):
            return presetName(preset)
        case .customClassic, .customKiller:
            return custom
        }
    }
}

// MARK: - Explain mode (teach E3, PLAN-teach §3.2, §3.4, §3.7; sentences rewritten in teach E4a, PLAN-e4 §4). Core
// emits facts only (D3): the `SolveStep` and its `StepEvidence`; every sentence is built here. Rows, columns and boxes
// are shown 1-based. No English names (Q7).

extension S {
    static let explainTitle = "讲解"
    static let explainLoading = "正在分析…"
    static let explainClose = "关闭"
    static let explainPrev = "上一步"
    static let explainNext = "下一步"
    static let explainNextDigit = "下一个数"
    static let explainApply = "填入"
    static let explainFromStart = "从头讲"
    static let explainFromCurrent = "从当前讲"
    static let explainMistakeTitle = "填错了"
    static let explainUnavailable = "这一局现在没法讲解。"
    static let explainBoard = "讲解棋盘"

    /// Technique name; the six classic ones reuse `techniques` (唯余 … X翼).
    static func techniqueName(_ technique: Technique, houses: [House]) -> String {
        switch technique {
        case .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing:
            return S.technique(technique.classicLevel ?? 7)
        case .cageCombination:
            return "笼子组合"
        case .ruleOf45:
            return "45 法则"
        case .cageEnumeration:
            return "笼内枚举"
        case .ruleOf45Multi:
            if let first = houses.first, case .column = first {
                return "45 法则（多列）"
            }
            return "45 法则（多行）"
        case .trial:
            return "试数"
        case .reveal:
            return "直接给出"
        }
    }

    /// Concatenation without long `+` chains (keeps the type checker fast).
    static func explainJoin(_ parts: [String]) -> String {
        return parts.joined()
    }

    /// Visible counter "3/41"; the mistake card is step 0.
    static func explainCounter(_ position: Int, of count: Int) -> String {
        return String(max(0, position)) + "/" + String(count)
    }

    /// Spoken counter "第 3 步，共 41 步"; the mistake card says "共 41 步".
    static func explainCounterSpoken(_ position: Int, of count: Int) -> String {
        if position <= 0 {
            return "共 " + String(count) + " 步"
        }
        return explainJoin(["第 ", String(position), " 步，共 ", String(count), " 步"])
    }

    /// "第 5 行第 2 列" (cell index 0...80).
    static func explainCellName(_ cell: Int) -> String {
        let c: Int = min(max(cell, 0), 80)
        return explainJoin(["第 ", String(c / 9 + 1), " 行第 ", String(c % 9 + 1), " 列"])
    }

    /// "第 3 行", "第 7 列", "第 5 宫".
    static func explainHouseName(_ house: House) -> String {
        switch house {
        case .row(let r):
            return "第 " + String(r + 1) + " 行"
        case .column(let c):
            return "第 " + String(c + 1) + " 列"
        case .box(let b):
            return "第 " + String(b + 1) + " 宫"
        }
    }

    /// "这一行" / "这一列" / "这一宫".
    static func explainThisHouse(_ house: House) -> String {
        switch house {
        case .row:
            return "这一行"
        case .column:
            return "这一列"
        case .box:
            return "这一宫"
        }
    }

    /// "同一行" / "同一列" / "同一宫".
    static func explainSameHouse(_ house: House) -> String {
        switch house {
        case .row:
            return "同一行"
        case .column:
            return "同一列"
        case .box:
            return "同一宫"
        }
    }

    /// Digits of a mask, ascending (bit d - 1 = digit d).
    static func explainDigits(_ mask: UInt16) -> [Int] {
        var list: [Int] = []
        for d in 1...9 where mask & (UInt16(1) << UInt16(d - 1)) != 0 {
            list.append(d)
        }
        return list
    }

    /// "2、9".
    static func explainDigitList(_ digits: [Int]) -> String {
        return digits.map { (d: Int) -> String in String(d) }.joined(separator: "、")
    }

    /// "2 和 9" for two digits, "1、4、8" otherwise.
    static func explainDigitPhrase(_ digits: [Int]) -> String {
        if digits.count == 2 {
            return String(digits[0]) + " 和 " + String(digits[1])
        }
        return explainDigitList(digits)
    }

    /// Combination chip text "568": digits side by side, no separator (teach E4a, KT).
    static func explainComboChip(_ mask: UInt16) -> String {
        return explainDigits(mask).map { (d: Int) -> String in String(d) }.joined()
    }

    /// Spoken combination list "1+9、2+8".
    static func explainComboList(_ masks: [UInt16]) -> String {
        let parts: [String] = masks.map { (m: UInt16) -> String in
            explainDigits(m).map { (d: Int) -> String in String(d) }.joined(separator: "+")
        }
        return parts.joined(separator: "、")
    }

    /// Mistake card (PLAN-teach §3.4).
    static func explainMistake(_ cells: [Int]) -> String {
        if cells.count == 1, let first = cells.first {
            return explainCellName(first) + "填错了，讲解时当作空格。"
        }
        return "有 " + String(cells.count) + " 格填错了，讲解时当作空格。"
    }

    /// Board accessibility label: "讲解棋盘，第 2 行第 2 列，第 5 行第 6 列".
    static func explainBoardLabel(_ cells: [Int]) -> String {
        var text: String = explainBoard
        for cell in cells.prefix(6) {
            text += "，" + explainCellName(cell)
        }
        if cells.count > 6 {
            text += "，等 " + String(cells.count) + " 格"
        }
        return text
    }

    // MARK: Sentences (teach E4a, PLAN-e4 §4): each says where its numbers come from, then which cells change.
    // One interpolated literal per form (D4); lists come from the list helpers below. Facts from `StepEvidence`.

    /// One sentence for `step`, with its evidence (`StepEvidence.make` on the board before the step) and the
    /// puzzle's cages ([] for classic; the rule of 45 names their sums).
    static func explainSentence(_ step: SolveStep, evidence: StepEvidence, cages: [Cage]) -> String {
        switch step.technique {
        case .nakedSingle:
            return explainNakedSingle(step, evidence: evidence)
        case .hiddenSingle:
            return explainHiddenSingle(step, evidence: evidence)
        case .lockedCandidates:
            return explainLocked(step)
        case .pair, .triple:
            return explainSubset(step)
        case .xWing:
            return explainXWing(step)
        case .cageCombination:
            return explainCageCombination(step, evidence: evidence)
        case .ruleOf45, .ruleOf45Multi:
            return explainRuleOf45(step, evidence: evidence, cages: cages)
        case .cageEnumeration:
            return explainCageEnumeration(step, evidence: evidence)
        case .trial:
            return explainTrial(step)
        case .reveal:
            return explainReveal(step)
        }
    }

    /// Spoken form: the sentence, plus 「组合：5+6+8、…。」 only when the chips carry combinations the sentence did
    /// not list (the 「下面 n 组」 form), so VoiceOver never reads them twice.
    static func explainSpokenSentence(_ step: SolveStep, evidence: StepEvidence, cages: [Cage]) -> String {
        let sentence: String = explainSentence(step, evidence: evidence, cages: cages)
        let combos: [UInt16] = explainChipCombos(step)
        if combos.isEmpty || explainSentenceListsCombos(step, evidence: evidence) {
            return sentence
        }
        return sentence + "组合：" + explainComboList(combos) + "。"
    }

    /// Combinations shown as chips: a cage-combination step with at least two surviving sets; else [].
    static func explainChipCombos(_ step: SolveStep) -> [UInt16] {
        switch step.technique {
        case .cageCombination:
            guard let sum = step.sum, sum.combos.count >= 2 else { return [] }
            return sum.combos
        case .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing, .ruleOf45, .cageEnumeration,
             .ruleOf45Multi, .trial, .reveal:
            return []
        }
    }

    /// True unless the cage-combination sentence says 「只能是下面 n 组」 (more than 3 combinations).
    static func explainSentenceListsCombos(_ step: SolveStep, evidence: StepEvidence) -> Bool {
        guard step.technique == Technique.cageCombination, let cage = evidence.cage else { return true }
        if cage.cellCount <= 1 || cage.emptyCells.count <= 1 {
            return true
        }
        return cage.allowed.count <= 3
    }

    // MARK: List helpers

    private static func explainInts(_ digits: [UInt8]) -> [Int] {
        return digits.map { (d: UInt8) -> Int in Int(d) }
    }

    /// "3、5、6" (numbers, not digits: cage sums, columns).
    private static func explainNumberList(_ numbers: [Int]) -> String {
        return numbers.map { (n: Int) -> String in String(n) }.joined(separator: "、")
    }

    /// "5+6+8".
    static func explainCombo(_ mask: UInt16) -> String {
        return explainDigits(mask).map { (d: Int) -> String in String(d) }.joined(separator: "+")
    }

    /// "第 1 宫", "第 1 宫和第 9 列", "第 1 宫、第 2 宫和第 9 列".
    static func explainHouseList(_ houses: [House]) -> String {
        let names: [String] = houses.map { (h: House) -> String in explainHouseName(h) }
        guard let last = names.last else { return "" }
        if names.count == 1 {
            return last
        }
        return names.dropLast().joined(separator: "、") + "和" + last
    }

    /// "行" / "列" / "宫".
    private static func explainKindWord(_ house: House) -> String {
        switch house {
        case .row:
            return "行"
        case .column:
            return "列"
        case .box:
            return "宫"
        }
    }

    /// True if the cells share one row or one column.
    private static func explainInLine(_ cells: [Int]) -> Bool {
        guard let first = cells.first else { return false }
        let sameRow: Bool = cells.allSatisfy { (c: Int) -> Bool in c / 9 == first / 9 }
        let sameColumn: Bool = cells.allSatisfy { (c: Int) -> Bool in c % 9 == first % 9 }
        return sameRow || sameColumn
    }

    /// Cells named compactly: one name; "第 7 行第 7、9 列" (one row); "第 3、5 行第 2 列" (one column); two full
    /// names joined by 和; otherwise `many` + " n 格" ("这 4 格", "另外 4 格").
    static func explainCells(_ cells: [Int], many: String) -> String {
        let list: [Int] = cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 }.sorted()
        guard let first = list.first else { return "" }
        if list.count == 1 {
            return explainCellName(first)
        }
        if list.allSatisfy({ (c: Int) -> Bool in c / 9 == first / 9 }) {
            let columns: String = explainNumberList(list.map { (c: Int) -> Int in c % 9 + 1 })
            return "第 \(first / 9 + 1) 行第 \(columns) 列"
        }
        if list.allSatisfy({ (c: Int) -> Bool in c % 9 == first % 9 }) {
            let rows: String = explainNumberList(list.map { (c: Int) -> Int in c / 9 + 1 })
            return "第 \(rows) 行第 \(first % 9 + 1) 列"
        }
        if list.count == 2 {
            return explainCellName(list[0]) + "和" + explainCellName(list[1])
        }
        return "\(many) \(list.count) 格"
    }

    /// Cells inside `unit` by their varying coordinate: row unit "第 3、5、6 列", column unit "第 2、4 行"; nil in a box.
    private static func explainCellsInUnit(_ cells: [Int], unit: House) -> String? {
        let list: [Int] = cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 }.sorted()
        if list.isEmpty { return nil }
        switch unit {
        case .row:
            return "第 " + explainNumberList(list.map { (c: Int) -> Int in c % 9 + 1 }) + " 列"
        case .column:
            return "第 " + explainNumberList(list.map { (c: Int) -> Int in c / 9 + 1 }) + " 行"
        case .box:
            return nil
        }
    }

    /// Cells that lose candidates (ascending, without repeats).
    private static func explainEliminatedCells(_ step: SolveStep) -> [Int] {
        var set: Set<Int> = []
        for e in step.eliminations {
            set.insert(e.cell)
        }
        return set.sorted()
    }

    /// Union of the eliminated digits, ascending.
    private static func explainEliminatedDigits(_ step: SolveStep) -> [Int] {
        var mask: UInt16 = 0
        for e in step.eliminations {
            mask |= Board.bit(e.digit)
        }
        return explainDigits(mask)
    }

    private static func explainPlacedDigit(_ step: SolveStep) -> Int {
        if let p = step.placements.first {
            return Int(p.digit)
        }
        return explainDigits(step.digits).first ?? 0
    }

    // MARK: Classic forms

    /// 唯余: A (one house holds the other 8), B (the houses together), C (earlier steps removed some).
    private static func explainNakedSingle(_ step: SolveStep, evidence ev: StepEvidence) -> String {
        let d: Int = explainPlacedDigit(step)
        guard let cell = step.placements.first?.cell else {
            return "这一格的候选只剩 \(d)，填 \(d)。"
        }
        let name: String = explainCellName(cell)
        let earlier: [Int] = explainInts(ev.earlierRemoved)
        if earlier.isEmpty && ev.cageSeen.isEmpty && ev.seen.count == 1, let only = ev.seen.first {
            let house: String = explainHouseName(only.house)
            let list: String = explainDigitList(explainInts(only.digits))
            return "\(name)：\(house)已经有 \(list)，只缺 \(d)，填 \(d)。"
        }
        if earlier.isEmpty {
            let parts: String = explainSeenParts(ev)
            if parts.isEmpty {
                return "\(name)：候选只剩 \(d)，填 \(d)。"
            }
            return "\(name)：\(parts)，只缺 \(d)，填 \(d)。"
        }
        var seen: [Int] = explainInts(ev.cageSeen)
        for h in ev.seen {
            seen += explainInts(h.digits)
        }
        seen.sort()
        let removed: String = explainDigitList(earlier)
        if seen.isEmpty {
            return "\(name)：前面几步划掉了 \(removed)，只剩 \(d)，填 \(d)。"
        }
        let list: String = explainDigitList(seen)
        if ev.cageSeen.isEmpty {
            return "\(name)：行、列、宫里已有 \(list)，前面几步又划掉了 \(removed)，只剩 \(d)，填 \(d)。"
        }
        return "\(name)：行、列、宫和笼子里已有 \(list)，前面几步又划掉了 \(removed)，只剩 \(d)，填 \(d)。"
    }

    /// "同一行有 2、4、8，同一列还有 1、6、9，同一宫还有 3、5，同一笼子还有 7" (empty parts left out).
    private static func explainSeenParts(_ ev: StepEvidence) -> String {
        var parts: [String] = []
        for h in ev.seen where !h.digits.isEmpty {
            let verb: String = parts.isEmpty ? "有" : "还有"
            let list: String = explainDigitList(explainInts(h.digits))
            parts.append(explainSameHouse(h.house) + verb + " " + list)
        }
        if !ev.cageSeen.isEmpty {
            let verb: String = parts.isEmpty ? "有" : "还有"
            parts.append("同一笼子" + verb + " " + explainDigitList(explainInts(ev.cageSeen)))
        }
        return parts.joined(separator: "，")
    }

    /// 排除: the houses that already hold the digit block the unit's other empty cells.
    private static func explainHiddenSingle(_ step: SolveStep, evidence ev: StepEvidence) -> String {
        let d: Int = explainPlacedDigit(step)
        guard let cell = step.placements.first?.cell, let unit = step.houses.first else {
            return "这一格只能填 \(d)。"
        }
        let unitName: String = explainHouseName(unit)
        let name: String = explainCellName(cell)
        let houses: [House] = ev.blockers.map { (h: HouseDigits) -> House in h.house }
        if houses.isEmpty && ev.blockedEarlier.isEmpty {
            return "\(unitName)只剩\(name)一个空格，缺的 \(d) 就填这里。"
        }
        let list: String = explainHouseList(houses)
        if ev.blockedEarlier.isEmpty {
            let this: String = explainThisHouse(unit)
            return "\(unitName)还缺 \(d)：\(list)已经有 \(d)，挡住了\(this)别的空格，\(d) 只能填\(name)。"
        }
        let earlier: String = explainCells(ev.blockedEarlier, many: "另外")
        if houses.isEmpty {
            return "\(unitName)还缺 \(d)：前面几步划掉了\(earlier)的 \(d)，\(d) 只能填\(name)。"
        }
        return "\(unitName)还缺 \(d)：\(list)已经有 \(d)，前面几步也划掉了\(earlier)的 \(d)，\(d) 只能填\(name)。"
    }

    /// 区块 (pointing: box then line; claiming: line then box).
    private static func explainLocked(_ step: SolveStep) -> String {
        let d: Int = explainDigits(step.digits).first ?? 0
        guard step.houses.count >= 2 else {
            return "标红的 \(d) 可以划掉。"
        }
        let a: String = explainHouseName(step.houses[0])
        let b: String = explainHouseName(step.houses[1])
        let k: Int = step.cells.count
        let removed: [Int] = explainEliminatedCells(step)
        let others: String = removed.count <= 2 ? "（" + explainCells(removed, many: "另外") + "）"
            : "另外 \(removed.count) 格"
        return "\(a)的 \(d) 只能放在\(b)的 \(k) 格里，所以\(b)的 \(d) 一定在\(a)，\(b)别处\(others)划掉 \(d)。"
    }

    /// 数对 / 数组, naked or hidden.
    private static func explainSubset(_ step: SolveStep) -> String {
        let digits: [Int] = explainDigits(step.digits)
        let phrase: String = explainDigitPhrase(digits)
        guard let unit = step.houses.first else {
            return "这几格只能是 \(phrase)。"
        }
        let unitName: String = explainHouseName(unit)
        let k: Int = step.cells.count
        let removedCells: [Int] = explainEliminatedCells(step)
        let removed: [Int] = explainEliminatedDigits(step)
        switch step.variant {
        case .hidden:
            let inUnit: String = explainCellsInUnit(step.cells, unit: unit) ?? ""
            let tail: String = removed.isEmpty || removed.count > 4 ? "" : " " + explainDigitList(removed)
            return "\(unitName)里，\(phrase) 只能放在\(inUnit)这 \(k) 格，这 \(k) 格就只能是 \(phrase)，划掉它们的其他候选\(tail)。"
        case .plain, .naked, .pointing, .claiming, .innie, .outie:
            var paren: String = ""
            if let inUnit = explainCellsInUnit(removedCells, unit: unit) {
                paren = "（" + inUnit + "）"
            }
            let m: Int = removedCells.count
            let list: String = explainDigitList(removed)
            if step.technique == Technique.pair {
                let who: String = explainCells(step.cells, many: "这")
                return "\(who)都只剩 \(phrase)，这两个数一定归这两格，所以\(unitName)另外 \(m) 格\(paren)划掉 \(list)。"
            }
            let who: String = explainInLine(step.cells) ? explainCells(step.cells, many: "这") : unitName + "这三格"
            let three: String = explainDigitList(digits)
            return "\(who)只剩 \(three) 三个数，它们一定归这三格，所以\(unitName)另外 \(m) 格\(paren)划掉 \(list)。"
        }
    }

    /// "第 2、8 行" from two lines of the same kind.
    private static func explainLines(_ a: House, _ b: House) -> String {
        switch (a, b) {
        case (.row(let x), .row(let y)):
            return "第 \(min(x, y) + 1)、\(max(x, y) + 1) 行"
        case (.column(let x), .column(let y)):
            return "第 \(min(x, y) + 1)、\(max(x, y) + 1) 列"
        default:
            return explainHouseName(a) + "和" + explainHouseName(b)
        }
    }

    /// X翼 (rows then columns, or columns then rows).
    private static func explainXWing(_ step: SolveStep) -> String {
        let d: Int = explainDigits(step.digits).first ?? 0
        guard step.houses.count >= 4 else {
            return "标红的 \(d) 可以划掉。"
        }
        let base: String = explainLines(step.houses[0], step.houses[1])
        let cover: String = explainLines(step.houses[2], step.houses[3])
        let baseWord: String = explainKindWord(step.houses[0])
        let coverWord: String = explainKindWord(step.houses[2])
        let m: Int = explainEliminatedCells(step).count
        return "\(base)的 \(d) 都只能在\(cover)。两\(baseWord)各占一\(coverWord)，\(cover)的 \(d) 就都在这两\(baseWord)，所以这两\(coverWord)别处 \(m) 格划掉 \(d)。"
    }

    /// 试数: the assumption, the chain length, what breaks.
    private static func explainTrial(_ step: SolveStep) -> String {
        guard let trial = step.trial else {
            return "试过这个数会出现矛盾，所以划掉它。"
        }
        let cell: String = explainCellName(trial.assumption.cell)
        let d: Int = Int(trial.assumption.digit)
        let soon: String = trial.chain > 0 ? "就" : "马上"
        let failure: String
        if let dead = trial.deadCell {
            failure = explainCellName(dead) + soon + "无数可填"
        } else if let house = trial.deadHouse {
            failure = explainHouseName(house) + soon + "有一个数放不下"
        } else {
            failure = soon + "出现矛盾"
        }
        if trial.chain > 0 {
            return "假设\(cell)是 \(d)，顺着推 \(trial.chain) 步，\(failure)，所以这格划掉 \(d)。"
        }
        return "假设\(cell)是 \(d)，\(failure)，所以这格划掉 \(d)。"
    }

    /// 直接给出.
    private static func explainReveal(_ step: SolveStep) -> String {
        let d: Int = explainPlacedDigit(step)
        guard let cell = step.placements.first?.cell else {
            return "这一步没有现成的技巧可讲，直接给出答案：\(d)。"
        }
        let name: String = explainCellName(cell)
        return "这一步没有现成的技巧可讲，直接给出\(name)的答案：\(d)。"
    }

    // MARK: Killer forms

    /// 「不用 7、也不用这几格放不下的 9 」, 「不用 7 」, 「不用这几格放不下的 9，」 (nothing filled) or "": why the
    /// other combinations of the cage's size and sum drop out.
    private static func explainCageWhy(filled: [Int], reusesFilled: Bool, missing: [Int]) -> String {
        let f: String = explainDigitList(filled)
        let x: String = explainDigitList(missing)
        if !filled.isEmpty && reusesFilled && !missing.isEmpty {
            return "不用 \(f)、也不用这几格放不下的 \(x) "
        }
        if !filled.isEmpty && reusesFilled {
            return "不用 \(f) "
        }
        if !missing.isEmpty {
            return filled.isEmpty ? "不用这几格放不下的 \(x)，" : "不用这几格放不下的 \(x) "
        }
        return ""
    }

    /// 笼子组合 (KT's template): the cage's size and total, what is filled, what is left to make, which
    /// combinations remain, and what the empty cells lose.
    private static func explainCageCombination(_ step: SolveStep, evidence ev: StepEvidence) -> String {
        let removed: [Int] = explainEliminatedDigits(step)
        let list: String = explainDigitList(removed)
        guard let c = ev.cage else {
            return "按这个笼子的总和，划掉 \(list)。"
        }
        let n: Int = c.cellCount
        let total: Int = c.total
        let k: Int = c.emptyCells.count
        let r: Int = c.remaining
        let filledDigits: [Int] = explainInts(c.filled)
        let filled: String = explainDigitList(filledDigits)
        if n == 1 {
            return "这个笼子只有 1 格，总和 \(total)，它就是 \(total)。"
        }
        if k == 1 {
            let placed: Int = total - r
            return "这个笼子 \(n) 格总和 \(total)，已填 \(filled)，剩下 1 格就是 \(total) − \(placed) = \(r)。"
        }
        let lead: String = filledDigits.isEmpty ? "这个笼子 \(n) 格总和 \(total)，"
            : "这个笼子 \(n) 格总和 \(total)，已填 \(filled)，剩下 \(k) 格要凑 \(r)。"
        let why: String = explainCageWhy(filled: filledDigits, reusesFilled: !c.excludedByFilled.isEmpty,
                                         missing: explainDigits(c.unplaceable))
        let combos: [UInt16] = c.allowed
        if combos.count == 1, let only = combos.first {
            let keep: String = explainDigitPhrase(explainDigits(only))
            return "\(lead)\(why)只能是 \(explainCombo(only))，所以这 \(k) 格只留 \(keep)。"
        }
        if combos.isEmpty || removed.isEmpty {
            return "\(lead)这 \(k) 格划掉 \(list)。"
        }
        let none: String = explainDigitPhrase(removed)
        if combos.count <= 3 {
            let inline: String = explainComboList(combos)
            return "\(lead)\(why)只能是 \(inline)，都没有 \(none)，所以这 \(k) 格划掉 \(list)。"
        }
        return "\(lead)\(why)只能是下面 \(combos.count) 组，都没有 \(none)，所以这 \(k) 格划掉 \(list)。"
    }

    /// 「第 4 行」 or 「第 1–2 行」 / 「第 3–5 列」 for the region of a 45 step.
    private static func explainRegion(_ houses: [House]) -> String {
        guard let first = houses.first else { return "这一片" }
        if houses.count == 1 {
            return explainHouseName(first)
        }
        var rows: [Int] = []
        var columns: [Int] = []
        for h in houses {
            switch h {
            case .row(let r):
                rows.append(r)
            case .column(let c):
                columns.append(c)
            case .box:
                break
            }
        }
        if rows.count == houses.count, let lo = rows.min(), let hi = rows.max() {
            return "第 \(lo + 1)–\(hi + 1) 行"
        }
        if columns.count == houses.count, let lo = columns.min(), let hi = columns.max() {
            return "第 \(lo + 1)–\(hi + 1) 列"
        }
        return "这几个区域"
    }

    /// 「这一行」, 「这两行」 … 「这四列」.
    private static func explainRegionThis(_ houses: [House]) -> String {
        guard let first = houses.first else { return "这里" }
        let word: String = explainKindWord(first)
        switch houses.count {
        case 1:
            return "这一" + word
        case 2:
            return "这两" + word
        case 3:
            return "这三" + word
        case 4:
            return "这四" + word
        default:
            return "这几" + word
        }
    }

    /// 「笼子 14、9、15 共 38」 for at most 4 cages, else 「 9 个笼子共 130」.
    private static func explainCageSums(_ indices: [Int], cages: [Cage], total: Int) -> String {
        if indices.count <= 4 {
            let sums: [Int] = indices.map { (k: Int) -> Int in k >= 0 && k < cages.count ? cages[k].sum : 0 }
            return "笼子 \(explainNumberList(sums)) 共 \(total)"
        }
        return " \(indices.count) 个笼子共 \(total)"
    }

    /// 45 法则 innie / outie, one house or several rows or columns.
    private static func explainRuleOf45(_ step: SolveStep, evidence ev: StepEvidence, cages: [Cage]) -> String {
        let d: Int = explainPlacedDigit(step)
        let region: String = explainRegion(step.houses)
        guard let r = ev.region, let cell = step.placements.first?.cell else {
            return "\(region)的总和是 45 的倍数，这一格是 \(d)。"
        }
        let name: String = explainCellName(cell)
        let w: Int = r.total
        let size: Int = 9 * step.houses.count
        switch step.variant {
        case .outie:
            let t: Int = r.touchingSum
            let extra: Int = t - w
            let sums: String = explainCageSums(r.touchingCages, cages: cages, total: t)
            if r.filledOutside > 0 {
                let p: Int = r.filledOutside
                return "碰到\(region)的\(sums)，比\(region)的 \(w) 多 \(extra)，减去伸出去已填的 \(p)，剩下的就是伸出去的\(name)：\(d)。"
            }
            return "碰到\(region)的\(sums)，比\(region)的 \(w) 多 \(extra)，多出来的就是伸出去的\(name)：\(d)。"
        case .plain, .naked, .hidden, .pointing, .claiming, .innie:
            let inside: Int = r.insideSum
            let p: Int = r.filledInside
            if r.insideCages.isEmpty {
                return "\(region) \(size) 格总和 \(w)，已填的格共 \(p)，剩下的\(name)就是 \(w) − \(p) = \(d)。"
            }
            let this: String = explainRegionThis(step.houses)
            let sums: String = explainCageSums(r.insideCages, cages: cages, total: inside)
            if p > 0 {
                return "\(region) \(size) 格总和 \(w)，整块在\(this)里的\(sums)，已填 \(p)，剩下的\(name)就是 \(w) − \(inside) − \(p) = \(d)。"
            }
            return "\(region) \(size) 格总和 \(w)，整块在\(this)里的\(sums)，剩下的\(name)就是 \(w) − \(inside) = \(d)。"
        }
    }

    /// 笼内枚举: one candidate (why it cannot work) or several (counted).
    private static func explainCageEnumeration(_ step: SolveStep, evidence ev: StepEvidence) -> String {
        guard let c = ev.cage else {
            return "按各格的候选一一配过，标红的候选都配不出来，划掉。"
        }
        let n: Int = c.cellCount
        let total: Int = c.total
        let k: Int = c.emptyCells.count
        let r: Int = c.remaining
        let filled: String = explainDigitList(explainInts(c.filled))
        let lead: String = c.filled.isEmpty ? "这个笼子 \(n) 格总和 \(total)。"
            : "这个笼子 \(n) 格总和 \(total)，已填 \(filled)，剩下 \(k) 格要凑 \(r)。"
        if step.eliminations.count == 1, let only = step.eliminations.first, k >= 2, r - Int(only.digit) > 0 {
            let name: String = explainCellName(only.cell)
            let d: Int = Int(only.digit)
            let rest: Int = k - 1
            let need: Int = r - d
            let them: String = rest == 1 ? "它" : "它们"
            return "\(lead)\(name)放 \(d) 时，另外 \(rest) 格要凑 \(need)，用\(them)的候选凑不出来，所以这格划掉 \(d)。"
        }
        let m: Int = step.eliminations.count
        return "\(lead)把各格候选一一配过，标红的 \(m) 个候选都配不出 \(r)，划掉。"
    }
}

// MARK: - Lessons (teach E4b, PLAN-e4 §7.5, §8.1). Titles and card texts live in `LessonCopy`.

extension S {
    static let lessonPrev = "上一张"
    static let lessonNext = "下一张"
    static let lessonClose: String = S.explainClose
    /// Chip in the explain title row that opens the lesson sheet (「教学 ›」).
    static let explainLessonChip = "教学 ›"
    static let lessonFigure = "图示"

    /// Visible card counter "2/4".
    static func lessonCounter(_ card: Int, of count: Int) -> String {
        return String(card) + "/" + String(count)
    }

    /// Spoken card counter "第 2 张，共 4 张".
    static func lessonCounterSpoken(_ card: Int, of count: Int) -> String {
        return "第 \(card) 张，共 \(count) 张"
    }

    /// Visible card count of a list row: "3 张".
    static func lessonCardCount(_ count: Int) -> String {
        return "\(count) 张"
    }

    /// List row: "区块，3 张卡片".
    static func lessonRowLabel(_ title: String, cards count: Int) -> String {
        return "\(title)，\(count) 张卡片"
    }

    /// Spoken label of the explain chip: "打开教学：排除".
    static func explainLessonLabel(_ technique: String) -> String {
        return "打开教学：" + technique
    }

    /// Figure value: the stage shown, "2/3".
    static func lessonFigureStage(_ stage: Int, of count: Int) -> String {
        return String(stage) + "/" + String(count)
    }
}

// MARK: - Mini board and practice boards (teach E4c, PLAN-e4 §7.4, §9.3; KT 2026-12-03 Q2, Q3)

extension S {
    /// Status line of the 4 x 4 board when nothing is wrong and it is not full.
    static let miniStart = "点一个空格，再点数字。"
    static let miniSolved = "填好了。"
    /// Reset key of the mini board and of the practice boards.
    static let miniReset = "重来"

    /// 「同一行有两个 3。」 / 「同一列…」 / 「同一宫…」.
    static func miniConflict(house: House, digit: UInt8) -> String {
        let kind: String
        switch house {
        case .row:
            kind = "行"
        case .column:
            kind = "列"
        case .box:
            kind = "宫"
        }
        return "同一" + kind + "有两个 " + String(digit) + "。"
    }

    /// 「第 1 行第 2 列，空」 / 「…，3」 / 「…，3，重复」 (row and column 1-based).
    static func miniCellLabel(row: Int, column: Int, value: UInt8, repeated: Bool) -> String {
        var text: String = "第 " + String(row) + " 行第 " + String(column) + " 列，"
        text += value == 0 ? S.cellEmpty : String(value)
        if repeated && value != 0 {
            text += "，重复"
        }
        return text
    }

    /// Digit key of the mini board: 「填 3」.
    static func miniKeyLabel(_ digit: Int) -> String {
        return "填 " + String(digit)
    }

    /// Practice boards (KT, verbatim): start, wrong tap, partly found, done.
    static let practiceStart = "点出要找的格子。"
    static let practiceWrong = "不是这一格。"
    static let practiceDone = "找到了。"

    /// 「对了，还有 2 格。」
    static func practicePartial(_ remaining: Int) -> String {
        return "对了，还有 " + String(remaining) + " 格。"
    }

    /// 「第 5 行第 6 列，空」 / 「…，3」, plus 「，已找到」 on a found target.
    static func practiceCellLabel(_ cell: Int, value: UInt8, found: Bool) -> String {
        var text: String = explainCellName(cell) + "，"
        text += value == 0 ? S.cellEmpty : String(value)
        if found {
            text += "，已找到"
        }
        return text
    }
}
