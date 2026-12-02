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
    /// Tab labels (PLAN-tabbar, Tab naming); tab 3 reuses `more`. `tabHistory` is also that screen's large title.
    static let tabPlay = "游戏"
    static let tabHistory = "记录"
    static let historyEmpty = "暂无记录"
    /// 「更多」 easter egg (seven quick taps on the version line).
    static let moreEgg = "\u{2764}\u{FE0F}兽王"

    /// 「记录」 section headers of the current and the previous local day.
    static let today = "今天"
    static let yesterday = "昨天"
    /// 「记录」 row accessibility: outcome words (completed reuses `completed`) and the new-best marker.
    static let outcomeSkipped = "已跳过"
    static let outcomeAbandoned = "未完成"
    static let newRecord = "新纪录"

    /// Version caption on 「更多」, e.g. "数独 0.2.0 (2)".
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
    /// > 0, the last part only for a new best).
    static func historyRowLabel(_ record: HistoryRecord) -> String {
        var text: String = outcomeName(record.outcome) + "，" + historyTitle(record.request)
        if record.hints > 0 {
            text += "，" + hintsUsed + " " + String(record.hints)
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
