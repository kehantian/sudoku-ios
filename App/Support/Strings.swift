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
    /// 「教学」 tab (teach E4a, PLAN-e4 §3.1); `learnEmpty` is the E4a placeholder (E4b replaces it with the lessons).
    static let tabLearn = "教学"
    static let learnEmpty = "课程准备中"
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

// MARK: - Explain mode (teach E3, PLAN-teach §3.2, §3.4, §3.7). Core emits facts only (D3); every sentence is built
// here from a `SolveStep` and the board before it. Rows, columns and boxes are shown 1-based. No English names (Q7).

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

    /// Combination chip text "1 9" (digits only).
    static func explainComboChip(_ mask: UInt16) -> String {
        return explainDigits(mask).map { (d: Int) -> String in String(d) }.joined(separator: " ")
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

    /// One sentence for `step` on the board before it (`board.values`: 81 digits, 0 = empty).
    static func explainSentence(_ step: SolveStep, board: BoardSnapshot) -> String {
        switch step.technique {
        case .nakedSingle:
            return explainNakedSingle(step, board: board)
        case .hiddenSingle:
            let d: Int = explainPlacedDigit(step)
            guard let unit = step.houses.first else {
                return "这一格只能填 " + String(d) + "。"
            }
            return explainHouseName(unit) + "里，" + String(d) + " 只有这一格能填。"
        case .lockedCandidates:
            let d: Int = explainDigits(step.digits).first ?? 0
            guard step.houses.count >= 2 else {
                return "标红的 " + String(d) + " 可以删去。"
            }
            let from: House = step.houses[0]
            let line: House = step.houses[1]
            return explainJoin([explainHouseName(from), "的 ", String(d), " 都在", explainHouseName(line), "，",
                                explainThisHouse(line), "别处不会是 ", String(d), "。"])
        case .pair, .triple:
            return explainSubset(step)
        case .xWing:
            return explainXWing(step)
        case .cageCombination:
            return explainCageCombination(step)
        case .ruleOf45, .ruleOf45Multi:
            return explainRuleOf45(step)
        case .cageEnumeration:
            return explainCageEnumeration(step)
        case .trial:
            return explainTrial(step)
        case .reveal:
            return "这一步没有现成的技巧，直接给出：" + String(explainPlacedDigit(step)) + "。"
        }
    }

    /// Spoken form: the sentence, with the combinations spelled out when the chips carry them.
    static func explainSpokenSentence(_ step: SolveStep, board: BoardSnapshot) -> String {
        let sentence: String = explainSentence(step, board: board)
        let combos: [UInt16] = explainChipCombos(step)
        if combos.isEmpty {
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

    private static func explainPlacedDigit(_ step: SolveStep) -> Int {
        if let p = step.placements.first {
            return Int(p.digit)
        }
        return explainDigits(step.digits).first ?? 0
    }

    private static func explainNakedSingle(_ step: SolveStep, board: BoardSnapshot) -> String {
        let d: Int = explainPlacedDigit(step)
        guard let cell = step.placements.first?.cell ?? step.cells.first, cell >= 0, cell < 81,
              board.values.count == 81 else {
            return "这一格的候选只剩 " + String(d) + "。"
        }
        var seen: UInt16 = 0
        for q in Board.peers[cell] {
            let v: UInt8 = board.values[q]
            if v >= 1 && v <= 9 {
                seen |= Board.bit(v)
            }
        }
        let others: UInt16 = Board.allDigits & ~Board.bit(UInt8(max(1, min(9, d))))
        if seen & others == others {
            return "这一格的行、列、宫已有其余 8 个数，只能填 " + String(d) + "。"
        }
        return "这一格的候选只剩 " + String(d) + "。"
    }

    private static func explainSubset(_ step: SolveStep) -> String {
        let digits: [Int] = explainDigits(step.digits)
        let two: Bool = step.technique == Technique.pair
        let cellsWord: String = two ? "这两格" : "这三格"
        guard let unit = step.houses.first else {
            return cellsWord + "只能是 " + explainDigitPhrase(digits) + "。"
        }
        switch step.variant {
        case .hidden:
            return explainJoin([explainHouseName(unit), "里，", explainDigitPhrase(digits), " 只能进", cellsWord, "，",
                                cellsWord, "的其他候选删去。"])
        case .plain, .naked, .pointing, .claiming, .innie, .outie:
            if two {
                return explainJoin([cellsWord, "只能是 ", explainDigitPhrase(digits), "，", explainSameHouse(unit),
                                    "别处删去 ", explainDigitList(digits), "。"])
            }
            return explainJoin([cellsWord, "占住了 ", explainDigitList(digits), "，", explainSameHouse(unit),
                                "别处删去它们。"])
        }
    }

    /// "第 2、8 行" from two lines of the same kind.
    private static func explainLines(_ a: House, _ b: House) -> String {
        switch (a, b) {
        case (.row(let x), .row(let y)):
            return explainJoin(["第 ", String(min(x, y) + 1), "、", String(max(x, y) + 1), " 行"])
        case (.column(let x), .column(let y)):
            return explainJoin(["第 ", String(min(x, y) + 1), "、", String(max(x, y) + 1), " 列"])
        default:
            return explainHouseName(a) + "和" + explainHouseName(b)
        }
    }

    private static func explainXWing(_ step: SolveStep) -> String {
        let d: Int = explainDigits(step.digits).first ?? 0
        guard step.houses.count >= 4 else {
            return "标红的 " + String(d) + " 可以删去。"
        }
        let cover: House = step.houses[2]
        let coverWord: String
        switch cover {
        case .row:
            coverWord = "这两行"
        case .column:
            coverWord = "这两列"
        case .box:
            coverWord = "这两宫"
        }
        return explainJoin([String(d), " 在", explainLines(step.houses[0], step.houses[1]), "都只能进",
                            explainLines(step.houses[2], step.houses[3]), "，", coverWord, "别处不会是 ", String(d),
                            "。"])
    }

    /// Union of the eliminated digits, ascending.
    private static func explainEliminatedDigits(_ step: SolveStep) -> [Int] {
        var mask: UInt16 = 0
        for e in step.eliminations {
            mask |= Board.bit(e.digit)
        }
        return explainDigits(mask)
    }

    /// "3 格合计 15" (nothing placed yet) or "笼子还差 15，剩 3 格".
    private static func explainCageLead(_ sum: SumFacts) -> String {
        if sum.known > 0 {
            return explainJoin(["笼子还差 ", String(sum.target), "，剩 ", String(sum.emptyCells), " 格"])
        }
        return String(sum.emptyCells) + " 格合计 " + String(sum.target)
    }

    private static func explainCageCombination(_ step: SolveStep) -> String {
        let removed: [Int] = explainEliminatedDigits(step)
        let removedText: String = removed.isEmpty ? "" : "，删去 " + explainDigitList(removed)
        guard let sum = step.sum else {
            return "按笼子的合计" + (removed.isEmpty ? "推出候选" : "删去 " + explainDigitList(removed)) + "。"
        }
        if sum.emptyCells == 1 {
            if sum.known > 0 {
                return explainJoin(["笼子还差 ", String(sum.target), "，只剩这一格，只能是 ", String(sum.target), "。"])
            }
            return explainJoin(["这个笼子只有一格，合计 ", String(sum.target), "，就是 ", String(sum.target), "。"])
        }
        let lead: String = explainCageLead(sum)
        if sum.combos.count == 1, let only = sum.combos.first {
            let digits: [Int] = explainDigits(only)
            let combo: String = digits.map { (d: Int) -> String in String(d) }.joined(separator: "+")
            return explainJoin([lead, "，只能是 ", combo, removedText, "。"])
        }
        return explainJoin([lead, "，只能是下面 ", String(sum.combos.count), " 组", removedText, "。"])
    }

    /// "第 4 行" or "第 1–2 行" / "第 3–5 列" for the region of a 45 step.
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
            return explainJoin(["第 ", String(lo + 1), "–", String(hi + 1), " 行"])
        }
        if columns.count == houses.count, let lo = columns.min(), let hi = columns.max() {
            return explainJoin(["第 ", String(lo + 1), "–", String(hi + 1), " 列"])
        }
        return "这几个区域"
    }

    private static func explainRuleOf45(_ step: SolveStep) -> String {
        let d: Int = explainPlacedDigit(step)
        let region: String = explainRegion(step.houses)
        guard let sum = step.sum else {
            return region + "合计是 45 的倍数，这一格是 " + String(d) + "。"
        }
        let whole: Int = 45 * max(1, step.houses.count)
        switch step.variant {
        case .outie:
            let placed: Int = sum.known - whole
            let placedText: String = placed > 0 ? " 和笼里已填的 " + String(placed) : ""
            return explainJoin(["碰到", region, "的笼子合计 ", String(sum.target), "，减去", region, "的 ", String(whole),
                                placedText, "，伸出去的这一格是 ", String(d), "。"])
        case .plain, .naked, .hidden, .pointing, .claiming, .innie:
            return explainJoin([region, "合计 ", String(sum.target), "，其余部分共 ", String(sum.known), "，这一格是 ",
                                String(d), "。"])
        }
    }

    private static func explainCageEnumeration(_ step: SolveStep) -> String {
        let tail: String
        if step.eliminations.count == 1, let only = step.eliminations.first {
            tail = explainCellName(only.cell) + "不会是 " + String(only.digit)
        } else {
            tail = "标红的候选都凑不成"
        }
        guard let sum = step.sum else {
            return "按各格的候选逐一凑过，" + tail + "。"
        }
        return explainCageLead(sum) + "，按各格的候选逐一凑过，" + tail + "。"
    }

    private static func explainTrial(_ step: SolveStep) -> String {
        guard let trial = step.trial else {
            return "试过这个数会出现矛盾，所以删去它。"
        }
        let d: String = String(trial.assumption.digit)
        let failure: String
        if let dead = trial.deadCell {
            failure = explainCellName(dead) + (trial.chain > 0 ? "就" : "马上") + "无数可填"
        } else if let house = trial.deadHouse {
            failure = explainHouseName(house) + (trial.chain > 0 ? "就" : "马上") + "有一个数无处可放"
        } else {
            failure = (trial.chain > 0 ? "就" : "马上") + "出现矛盾"
        }
        let chain: String = trial.chain > 0 ? "顺着推 " + String(trial.chain) + " 步，" : ""
        return explainJoin(["假设这一格是 ", d, "，", chain, failure, "，所以不是 ", d, "。"])
    }
}
