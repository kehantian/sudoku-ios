import Foundation
import SudokuCore

/// Every user-visible string of the app (APP-7, PLAN-app7 D1-D3): each value is a String Catalog lookup
/// (`App/Localization/Localizable.xcstrings`) whose zh-Hans source text stays here, at the call site. Values are
/// computed (`static var`) so a language switch is never cached. Only 「∞」 and the easter egg stay literal.
enum S {
    static var appTitle: String { L10n.string("app.title", "数独") }
    static var modeClassic: String { L10n.string("mode.classic", "经典") }
    static var modeKiller: String { L10n.string("mode.killer", "杀手数独") }
    /// Minefield mode name (K-M3); the third segment of the home mode switch (K-M18, M6).
    static var modeMinefield: String { L10n.string("mode.minefield", "雷区数独") }
    static var easy: String { L10n.string("preset.easy", "简单") }
    static var medium: String { L10n.string("preset.medium", "中等") }
    static var hard: String { L10n.string("preset.hard", "困难") }
    static var expert: String { L10n.string("preset.expert", "专家") }
    static var custom: String { L10n.string("difficulty.custom", "自定义") }
    static var resume: String { L10n.string("action.resume", "继续") }
    static var nextLevel: String { L10n.string("action.nextLevel", "下一关") }
    static var playAgain: String { L10n.string("action.playAgain", "再来一局") }
    static var back: String { L10n.string("action.back", "返回") }
    /// The share entry on the victory screen and the share page's first button (improvement plan C, slice S2).
    static var share: String { L10n.string("action.share", "分享") }
    /// The share page's second button (KT's K8 decision): adds the card to Photos.
    static var saveImage: String { L10n.string("action.saveImage", "存储图像") }
    /// Shown on that button for a moment after the image was added.
    static var imageSaved: String { L10n.string("share.saved", "已存储") }
    /// Shown on that button for a moment when Photos access is denied or the save failed.
    static var imageSaveFailed: String { L10n.string("share.saveFailed", "无法存储图像") }
    static var start: String { L10n.string("action.start", "开始") }
    static var notes: String { L10n.string("game.key.notes", "笔记") }
    static var undo: String { L10n.string("game.key.undo", "撤销") }
    static var erase: String { L10n.string("game.key.erase", "擦除") }
    static var hint: String { L10n.string("game.key.hint", "提示") }
    static var generating: String { L10n.string("game.generating", "生成中") }
    static var completedTitle: String { L10n.string("completion.title", "恭喜完成") }
    static var time: String { L10n.string("stat.time", "用时") }
    static var hintsUsed: String { L10n.string("stat.hints", "提示") }
    static var mistakes: String { L10n.string("stat.mistakes", "错误") }
    static var errorHighlight: String { L10n.string("settings.errorHighlight", "错误提示") }
    static var restart: String { L10n.string("game.restart", "重新开始") }
    /// ⋯ menu of the game: fill the candidates of every empty cell (improvement plan A4-1).
    static var autoNotes: String { L10n.string("game.autoNotes", "自动笔记") }
    static var random: String { L10n.string("difficulty.random", "随机") }
    static var customClues: String { L10n.string("custom.clues", "提示数") }
    static var customTechnique: String { L10n.string("custom.technique", "最高技巧") }
    static var customMaxCage: String { L10n.string("custom.maxCage", "最大笼") }
    static var customGivens: String { L10n.string("custom.givens", "已知数") }
    static var cellEmpty: String { L10n.string("a11y.cell.empty", "空") }
    static var completed: String { L10n.string("stat.completed", "已完成") }
    static var played: String { L10n.string("levels.played", "已玩过") }
    static var more: String { L10n.string("tab.more", "更多") }
    static var infinite: String { L10n.string("mode.infinite", "无限") }
    static var infiniteMode: String { L10n.string("mode.infiniteTitle", "无限模式") }
    static var nextPuzzle: String { L10n.string("action.nextPuzzle", "下一题") }
    static let infinitySymbol: String = "∞"
    static var skip: String { L10n.string("action.skip", "跳过") }
    static var stillWrong: String { L10n.string("game.stillWrong", "还有错误") }
    static var cellError: String { L10n.string("a11y.cell.error", "错误") }
    static var streak: String { L10n.string("stat.streak", "连胜") }
    static var bestStreak: String { L10n.string("stat.bestStreak", "最佳连胜") }
    static var showTimer: String { L10n.string("settings.timer", "计时") }
    static var haptics: String { L10n.string("settings.haptics", "触感反馈") }
    /// 「更多」 toggle of the idle hint (APP-18).
    static var idleHintSetting: String { L10n.string("settings.idleHint", "自动提示") }
    /// VoiceOver hint of the idle-hint capsule (APP-18; not visible).
    static var idleHintA11yHint: String { L10n.string("a11y.idleHint", "打开讲解") }
    static var appearance: String { L10n.string("settings.appearance", "外观") }
    static var appearanceAuto: String { L10n.string("settings.appearance.auto", "自动") }
    static var appearanceLight: String { L10n.string("settings.appearance.light", "浅色") }
    static var appearanceDark: String { L10n.string("settings.appearance.dark", "深色") }
    /// 「更多」 rows that open the website in the system browser (`SupportLinks`).
    static var privacyPolicy: String { L10n.string("settings.privacy", "隐私政策") }
    static var support: String { L10n.string("settings.support", "技术支持") }
    static var fastest: String { L10n.string("stat.fastest", "最快") }
    static var totalTime: String { L10n.string("stat.totalTime", "总用时") }
    /// Tab labels (PLAN-tabbar, Tab naming); tab 4 reuses `more`. `tabHistory` and `tabLearn` are also their screens'
    /// large titles.
    static var tabPlay: String { L10n.string("tab.play", "游戏") }
    static var tabHistory: String { L10n.string("tab.history", "记录") }
    static var historyEmpty: String { L10n.string("history.empty", "暂无记录") }
    /// 「教学」 tab (teach E4a, PLAN-e4 §3.1); also the large title of the lesson list (teach E4b).
    static var tabLearn: String { L10n.string("tab.learn", "教学") }
    /// 「更多」 easter egg (seven quick taps on the version line); not translated (PLAN-app7 §5.5).
    static let moreEgg: String = "\u{2764}\u{FE0F}兽王"

    /// Home-screen quick actions (APP-14, `QuickActionCatalog`); 「教学」 reuses `tabLearn`, the continue subtitle
    /// `heroLine`.
    static var shortcutContinue: String { L10n.string("shortcut.continue", "继续游戏") }
    static var shortcutClassic: String { L10n.string("shortcut.classic", "经典数独") }
    static var shortcutKiller: String { L10n.string("shortcut.killer", "杀手数独") }
    static var shortcutMinefield: String { L10n.string("shortcut.minefield", "雷区数独") }
    /// Confirmation dialogs of the game menu (APP-14): 「重新开始」 and 「跳过」 ask first; the buttons reuse
    /// `restart` / `skip`.
    static var restartConfirmTitle: String { L10n.string("game.restart.confirmTitle", "重新开始这一局？") }
    static var restartConfirmMessage: String {
        L10n.string("game.restart.confirmMessage", "已填的数字、笔记和用时都会清空，无法撤销。")
    }
    static var skipConfirmTitle: String { L10n.string("game.skip.confirmTitle", "跳过这一题？") }
    static var skipConfirmMessage: String { L10n.string("game.skip.confirmMessage", "连胜会中断，这一题记为跳过。") }
    static var cancel: String { L10n.string("common.cancel", "取消") }

    /// 「记录」 section headers of the current and the previous local day.
    static var today: String { L10n.string("history.today", "今天") }
    static var yesterday: String { L10n.string("history.yesterday", "昨天") }
    /// 「记录」 row accessibility: outcome words (completed reuses `completed`) and the new-best marker.
    static var outcomeSkipped: String { L10n.string("history.outcome.skipped", "已跳过") }
    static var outcomeAbandoned: String { L10n.string("history.outcome.abandoned", "未完成") }
    static var newRecord: String { L10n.string("stat.newRecord", "新纪录") }

    /// Version caption on 「更多」, e.g. "数独 0.3.0 (3)".
    static func versionCaption(version: String, build: String) -> String {
        return L10n.string("more.version", "%1$@ %2$@ (%3$@)", .str(appTitle), .str(version), .str(build))
    }

    /// Technique names for levels 1...7.
    static var techniques: [String] {
        return [
            L10n.string("technique.level.1", "唯余"),
            L10n.string("technique.level.2", "排除"),
            L10n.string("technique.level.3", "区块"),
            L10n.string("technique.level.4", "数对"),
            L10n.string("technique.level.5", "数组"),
            L10n.string("technique.level.6", "X翼"),
            L10n.string("technique.level.7", "不限"),
        ]
    }

    static func technique(_ level: Int) -> String {
        let names: [String] = techniques
        let i = min(max(level, 1), names.count) - 1
        return names[i]
    }

    static func levelTitle(_ n: Int) -> String {
        return L10n.string("levels.title", "关卡 %lld", .int(n))
    }

    static func modeName(_ mode: GameMode) -> String {
        switch mode {
        case .classic:
            return modeClassic
        case .killer:
            return modeKiller
        case .minefield:
            return modeMinefield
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

    /// 「a · b」 (titles; the separator is a key so a language can change it).
    static func dot(_ a: String, _ b: String) -> String {
        return L10n.string("fmt.dot", "%1$@ · %2$@", .str(a), .str(b))
    }

    /// "第3行第5列，7" / "第3行第5列，空" (+ "，笔记 1 2 3"); "第3行第5列，7，错误" when the digit is shown red.
    /// Row and column are 1-based.
    static func cellLabel(row: Int, col: Int, value: Int, notes: [Int], isError: Bool = false) -> String {
        var parts: [String] = [L10n.string("a11y.cell", "第%1$lld行第%2$lld列", .int(row), .int(col))]
        if value > 0 {
            parts.append(String(value))
            if isError {
                parts.append(cellError)
            }
        } else {
            parts.append(cellEmpty)
        }
        if !notes.isEmpty {
            let list: String = notes.map { (n: Int) -> String in String(n) }.joined(separator: " ")
            parts.append(L10n.string("a11y.cell.notes", "笔记 %@", .str(list)))
        }
        return L10n.list(parts, .label)
    }

    /// A Killer cell: "第3行第5列，7，笼子总和 12"; the sum of its cage comes before the notes.
    static func killerCellLabel(row: Int, col: Int, value: Int, notes: [Int], isError: Bool = false,
                                cageSum: Int) -> String {
        var parts: [String] = [cellLabel(row: row, col: col, value: value, notes: [], isError: isError)]
        parts.append(L10n.string("a11y.cell.cageSum", "笼子总和 %lld", .int(cageSum)))
        if !notes.isEmpty {
            let list: String = notes.map { (n: Int) -> String in String(n) }.joined(separator: " ")
            parts.append(L10n.string("a11y.cell.notes", "笔记 %@", .str(list)))
        }
        return L10n.list(parts, .label)
    }

    /// Short game title: "简单 · 12", "简单 · 随机", "自定义", "简单 · ∞", "自定义 · ∞".
    static func gameTitle(_ request: GenerationRequest) -> String {
        switch request.difficulty {
        case .preset(let preset):
            switch request.source {
            case .level(let n):
                return dot(presetName(preset), String(n))
            case .random:
                return dot(presetName(preset), random)
            case .infinite:
                return dot(presetName(preset), infinitySymbol)
            }
        case .customClassic, .customKiller, .customMinefield:
            switch request.source {
            case .level, .random:
                return custom
            case .infinite:
                return dot(custom, infinitySymbol)
            }
        }
    }

    // MARK: - Home, infinite picker (accessibility phrases; the screens show icons + numbers only)

    /// "经典 · 无限" (infinite picker title).
    static func infiniteTitle(_ mode: GameMode) -> String {
        return dot(modeName(mode), infinite)
    }

    /// "经典 · 简单 · 12" (home hero line).
    static func heroLine(_ request: GenerationRequest) -> String {
        return dot(modeName(request.mode), gameTitle(request))
    }

    /// "经典 · 简单" (level list title).
    static func levelsTitle(_ mode: GameMode, _ preset: Preset) -> String {
        return dot(modeName(mode), presetName(preset))
    }

    /// "下一关 · 8" (level list button).
    static func nextLevelButton(_ level: Int) -> String {
        return dot(nextLevel, String(level))
    }

    /// "已完成 128".
    static func solvedCount(_ n: Int) -> String {
        return L10n.string("stat.solvedCount", "已完成 %lld", .int(n))
    }

    /// "连胜 4".
    static func streakCount(_ n: Int) -> String {
        return L10n.string("stat.streakCount", "连胜 %lld", .int(n))
    }

    /// VoiceOver label of the victory screen's star row (APP-8, `completion_stars`): 「3 颗星中的 2 颗」.
    static func starsSpoken(earned: Int) -> String {
        return L10n.string("completion.stars", "3 颗星中的 %lld 颗", .int(earned))
    }

    /// "最佳连胜 9".
    static func bestStreakCount(_ n: Int) -> String {
        return L10n.string("stat.bestStreakCount", "最佳连胜 %lld", .int(n))
    }

    /// "62%".
    static func percent(_ fraction: Double) -> String {
        let value = Int((min(max(fraction, 0), 1) * 100).rounded())
        return L10n.string("stat.percent", "%lld%%", .int(value))
    }

    /// "已完成 7/300".
    static func progressLabel(done: Int, total: Int) -> String {
        return L10n.string("stat.progress", "已完成 %1$lld/%2$lld", .int(done), .int(total))
    }

    /// "用时 05:12" (the clock text as shown).
    static func timeLabel(_ clock: String) -> String {
        return L10n.string("stat.timeValue", "用时 %@", .str(clock))
    }

    /// "提示 2".
    static func hintsLabel(_ n: Int) -> String {
        return L10n.string("stat.hintsValue", "提示 %lld", .int(n))
    }

    /// "错误 3".
    static func mistakesLabel(_ n: Int) -> String {
        return L10n.string("stat.mistakesValue", "错误 %lld", .int(n))
    }

    /// Home preset tile: "简单，已完成 7/300".
    static func presetTileLabel(_ preset: Preset, done: Int, total: Int) -> String {
        return L10n.list([presetName(preset), progressLabel(done: done, total: total)], .label)
    }

    /// Home 无限 tile: "无限，连胜 4，已完成 17".
    static func infiniteTileLabel(streak current: Int, completed count: Int) -> String {
        return L10n.list([infinite, streakCount(current), solvedCount(count)], .label)
    }

    /// Infinite picker row: "简单，已完成 12，连胜 4，最佳连胜 7" (+ "，继续" when a puzzle is in progress).
    static func infiniteRowLabel(_ name: String, completed count: Int, streak current: Int, best: Int,
                                 inProgress: Bool) -> String {
        var parts: [String] = [name, solvedCount(count), streakCount(current), bestStreakCount(best)]
        if inProgress {
            parts.append(resume)
        }
        return L10n.list(parts, .label)
    }

    /// Home hero: "继续，经典 · 简单 · 12，用时 05:12，62%" / "开始，经典 · 简单 · 1".
    static func heroLabel(action: String, line: String, clock: String?, percentText: String?) -> String {
        var parts: [String] = [action, line]
        if let value = clock {
            parts.append(timeLabel(value))
        }
        if let value = percentText {
            parts.append(value)
        }
        return L10n.list(parts, .label)
    }

    /// Level list header: "已完成 7/300，最快 03:05，总用时 37:26" (the fastest part only when one exists).
    static func levelsHeaderLabel(done: Int, total: Int, fastest: Int?, sum: Int) -> String {
        var parts: [String] = [progressLabel(done: done, total: total)]
        if let seconds = fastest {
            parts.append(L10n.string("stat.fastestValue", "最快 %@", .str(TimeFormat.clock(seconds))))
        }
        parts.append(L10n.string("stat.totalTimeValue", "总用时 %@", .str(TimeFormat.clock(sum))))
        return L10n.list(parts, .label)
    }

    /// Level cell: "关卡 3，已完成 03:05" / "关卡 4，已玩过" / "关卡 5".
    static func levelCellLabel(level: Int, bestSeconds: Int?, played isPlayed: Bool) -> String {
        var parts: [String] = [levelTitle(level)]
        if let seconds = bestSeconds {
            parts.append(L10n.string("levels.completedTime", "已完成 %@", .str(TimeFormat.clock(seconds))))
        } else if isPlayed {
            parts.append(played)
        }
        return L10n.list(parts, .label)
    }

    // MARK: - Victory (APP-8) accessibility

    /// 「用时 12:34」, record 「用时 12:34，新纪录」.
    static func victoryTimeLabel(_ clock: String, record: Bool) -> String {
        var parts: [String] = [timeLabel(clock)]
        if record {
            parts.append(newRecord)
        }
        return L10n.list(parts, .label)
    }

    /// 「连胜 4」, new best 「连胜 4，最佳连胜」.
    static func victoryStreakLabel(_ streak: Int, best: Bool) -> String {
        var parts: [String] = [streakCount(streak)]
        if best {
            parts.append(bestStreak)
        }
        return L10n.list(parts, .label)
    }

    // MARK: - 「记录」 (PLAN-tabbar §2.3)

    /// Calendar of the day titles: gregorian in the current time zone.
    static func historyCalendar() -> Calendar {
        var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
        calendar.timeZone = TimeZone.current
        return calendar
    }

    /// Section header of the local day starting at `dayStart`: "今天", "昨天", "11月28日", or "2025年11月28日"
    /// when the year differs from the year of `now`. The date patterns are catalog values (ICU patterns).
    static func historyDayTitle(_ dayStart: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(dayStart, inSameDayAs: now) {
            return today
        }
        if let previous = calendar.date(byAdding: Calendar.Component.day, value: -1, to: now),
           calendar.isDate(dayStart, inSameDayAs: previous) {
            return yesterday
        }
        let year: Int = calendar.component(Calendar.Component.year, from: dayStart)
        let current: Int = calendar.component(Calendar.Component.year, from: now)
        let formatter: DateFormatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = L10n.locale
        if year != current {
            formatter.dateFormat = L10n.string("history.date.yearMonthDay", "y年M月d日")
        } else {
            formatter.dateFormat = L10n.string("history.date.monthDay", "M月d日")
        }
        return formatter.string(from: dayStart)
    }

    /// Row title: "经典 · 简单 · 3", "杀手数独 · 自定义 · ∞".
    static func historyTitle(_ request: GenerationRequest) -> String {
        return dot(modeName(request.mode), gameTitle(request))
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
        var parts: [String] = [outcomeName(record.outcome), historyTitle(record.request)]
        if record.hints > 0 {
            parts.append(hintsLabel(record.hints))
        } else if record.assisted {
            // Explained but nothing filled in (teach E3, PLAN-teach §3.5): 「提示」 without a count.
            parts.append(hintsUsed)
        }
        if record.mistakes > 0 {
            parts.append(mistakesLabel(record.mistakes))
        }
        parts.append(timeLabel(TimeFormat.clock(record.seconds)))
        if record.newBest {
            parts.append(newRecord)
        }
        return L10n.list(parts, .label)
    }

    /// Difficulty name only: "简单" or "自定义".
    static func difficultyName(_ difficulty: Difficulty) -> String {
        switch difficulty {
        case .preset(let preset):
            return presetName(preset)
        case .customClassic, .customKiller, .customMinefield:
            return custom
        }
    }
}

// MARK: - Explain mode (teach E3, PLAN-teach §3.2, §3.4, §3.7; sentences rewritten in teach E4a, PLAN-e4 §4). Core
// emits facts only (D3): the `SolveStep` and its `StepEvidence`; every sentence is built here. Rows, columns and boxes
// are shown 1-based. APP-7 (PLAN-app7 §4.1): one catalog key per sentence form, fragments (cells, houses, regions,
// lists) are keys of their own passed in as `%@`, no word is assembled from pieces.

extension S {
    static var explainTitle: String { L10n.string("explain.title", "讲解") }
    static var explainLoading: String { L10n.string("explain.loading", "正在分析…") }
    static var explainClose: String { L10n.string("explain.close", "关闭") }
    static var explainPrev: String { L10n.string("explain.prev", "上一步") }
    static var explainNext: String { L10n.string("explain.next", "下一步") }
    static var explainNextDigit: String { L10n.string("explain.nextDigit", "下一个数") }
    static var explainApply: String { L10n.string("explain.apply", "填入") }
    static var explainFromStart: String { L10n.string("explain.fromStart", "从头讲") }
    static var explainFromCurrent: String { L10n.string("explain.fromCurrent", "从当前讲") }
    static var explainMistakeTitle: String { L10n.string("explain.mistake.title", "填错了") }
    static var explainUnavailable: String { L10n.string("explain.unavailable", "这一局现在没法讲解。") }
    static var explainBoard: String { L10n.string("explain.board", "讲解棋盘") }

    /// Technique name; the six classic ones reuse `techniques` (唯余 … X翼).
    static func techniqueName(_ technique: Technique, houses: [House]) -> String {
        switch technique {
        case .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing:
            return S.technique(technique.classicLevel ?? 7)
        case .cageCombination:
            return L10n.string("technique.cageCombination", "笼子组合")
        case .ruleOf45:
            return L10n.string("technique.ruleOf45", "45 法则")
        case .cageEnumeration:
            return L10n.string("technique.cageEnumeration", "笼内枚举")
        case .ruleOf45Multi:
            if let first = houses.first, case .column = first {
                return L10n.string("technique.ruleOf45.columns", "45 法则（多列）")
            }
            return L10n.string("technique.ruleOf45.rows", "45 法则（多行）")
        case .ruleOf45Pair:
            return L10n.string("technique.ruleOf45Pair", "45 法则（两格）")
        case .cageLock:
            return L10n.string("technique.cageLock", "笼子必有数")
        case .cageClash:
            return L10n.string("technique.cageClash", "笼间组合")
        case .trial:
            return L10n.string("technique.trial", "试数")
        case .reveal:
            return L10n.string("technique.reveal", "直接给出")
        }
    }

    /// Announcement when a step changes: 「区块。第 6 宫的 6 …」.
    static func explainAnnouncement(title: String, sentence: String) -> String {
        return L10n.string("explain.announcement", "%1$@。%2$@", .str(title), .str(sentence))
    }

    /// Visible counter "3/41"; the mistake card is step 0.
    static func explainCounter(_ position: Int, of count: Int) -> String {
        return String(max(0, position)) + "/" + String(count)
    }

    /// Spoken counter "第 3 步，共 41 步"; the mistake card says "共 41 步".
    static func explainCounterSpoken(_ position: Int, of count: Int) -> String {
        if position <= 0 {
            return L10n.string("explain.counter.total", "共 %lld 步", .int(count))
        }
        return L10n.string("explain.counter.spoken", "第 %1$lld 步，共 %2$lld 步", .int(position), .int(count))
    }

    /// Shown text or text read by VoiceOver (PLAN-app7 §2.4, §4.3): only the cell name has its own spoken key, so a
    /// language may write a compact name on screen and a spelled-out one aloud. KT Q4: English spells it out in both.
    enum ExplainVoice {
        case visible
        case spoken
    }

    /// "第 5 行第 2 列" (cell index 0...80), as shown.
    static func explainCellName(_ cell: Int) -> String {
        return explainCellName(cell, voice: ExplainVoice.visible)
    }

    /// "第 5 行第 2 列" (cell index 0...80), shown or spoken.
    static func explainCellName(_ cell: Int, voice: ExplainVoice) -> String {
        let c: Int = min(max(cell, 0), 80)
        switch voice {
        case .visible:
            return L10n.string("explain.cell", "第 %1$lld 行第 %2$lld 列", .int(c / 9 + 1), .int(c % 9 + 1))
        case .spoken:
            return L10n.string("explain.cell.spoken", "第 %1$lld 行第 %2$lld 列", .int(c / 9 + 1), .int(c % 9 + 1))
        }
    }

    /// "第 3 行", "第 7 列", "第 5 宫".
    static func explainHouseName(_ house: House) -> String {
        switch house {
        case .row(let r):
            return L10n.string("explain.house.row", "第 %lld 行", .int(r + 1))
        case .column(let c):
            return L10n.string("explain.house.column", "第 %lld 列", .int(c + 1))
        case .box(let b):
            return L10n.string("explain.house.box", "第 %lld 宫", .int(b + 1))
        }
    }

    /// "这一行" / "这一列" / "这一宫".
    static func explainThisHouse(_ house: House) -> String {
        switch house {
        case .row:
            return L10n.string("explain.house.this.row", "这一行")
        case .column:
            return L10n.string("explain.house.this.column", "这一列")
        case .box:
            return L10n.string("explain.house.this.box", "这一宫")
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
        return L10n.list(digits.map { (d: Int) -> String in String(d) }, .plain)
    }

    /// "2 和 9" for two digits, "1、4、8" otherwise.
    static func explainDigitPhrase(_ digits: [Int]) -> String {
        return L10n.list(digits.map { (d: Int) -> String in String(d) }, .and)
    }

    /// As `explainDigitPhrase`, in a negative sense (「都没有 1 和 3」; English "none has 1 or 3").
    static func explainDigitPhraseOr(_ digits: [Int]) -> String {
        return L10n.list(digits.map { (d: Int) -> String in String(d) }, .or)
    }

    /// Combination chip text "568": digits side by side, no separator (teach E4a, KT).
    static func explainComboChip(_ mask: UInt16) -> String {
        return explainDigits(mask).map { (d: Int) -> String in String(d) }.joined()
    }

    /// Combination list "1+9、2+8".
    static func explainComboList(_ masks: [UInt16]) -> String {
        let parts: [String] = masks.map { (m: UInt16) -> String in explainCombo(m) }
        return L10n.list(parts, .alt)
    }

    /// Mistake card (PLAN-teach §3.4).
    static func explainMistake(_ cells: [Int]) -> String {
        if cells.count == 1, let first = cells.first {
            return L10n.string("explain.mistake.one", "%@填错了，讲解时当作空格。", .str(explainCellName(first)))
        }
        return L10n.string("explain.mistake.many", "有 %lld 格填错了，讲解时当作空格。", .int(cells.count))
    }

    /// Answer card (APP-19, PLAN-explain-flow-v2 §2.10; copy KT Dec 9, no step count): 「第 4 行第 7 列应填 5，来看为什么」.
    /// English cell names start lowercase ("row 4, …"), so the sentence's first letter is upper-cased.
    static func explainGoal(_ cell: Int, digit: Int, voice: ExplainVoice) -> String {
        let text: String = L10n.string("explain.goal", "%1$@应填 %2$lld，来看为什么",
                                       .str(explainCellName(cell, voice: voice)), .int(digit))
        return S.sentenceStart(text)
    }

    /// Upper-cases a leading lowercase ASCII letter (an English sentence that starts with a cell name); CJK text and
    /// anything else is returned unchanged.
    static func sentenceStart(_ text: String) -> String {
        guard let first = text.first, first.isASCII, first.isLowercase else { return text }
        return first.uppercased() + String(text.dropFirst())
    }

    /// The idle-hint capsule (APP-18, PLAN-idle-hint §3.3): 「试试第 2 行第 2 列」. Names where to look, never the digit.
    static func idleHintTry(_ cell: Int) -> String {
        return idleHintTry(cell, voice: ExplainVoice.visible)
    }

    /// `idleHintTry` with the cell name shown or spoken (VoiceOver label and announcement).
    static func idleHintTry(_ cell: Int, voice: ExplainVoice) -> String {
        return L10n.string("game.idleHint", "试试%@", .str(explainCellName(cell, voice: voice)))
    }

    /// Board accessibility label: "讲解棋盘，第 2 行第 2 列，第 5 行第 6 列".
    static func explainBoardLabel(_ cells: [Int]) -> String {
        var parts: [String] = [explainBoard]
        for cell in cells.prefix(6) {
            parts.append(explainCellName(cell, voice: ExplainVoice.spoken))
        }
        if cells.count > 6 {
            parts.append(L10n.string("explain.board.more", "等 %lld 格", .int(cells.count)))
        }
        return L10n.list(parts, .label)
    }

    // MARK: Sentences (teach E4a, PLAN-e4 §4): each says where its numbers come from, then which cells change.
    // One catalog key per form (PLAN-app7 §4.1); lists come from `L10n.list`. Facts from `StepEvidence`.

    /// One sentence for `step`, with its evidence (`StepEvidence.make` on the board before the step) and the
    /// puzzle's cages ([] for classic; the rule of 45 names their sums).
    static func explainSentence(_ step: SolveStep, evidence: StepEvidence, cages: [Cage]) -> String {
        return explainSentence(step, evidence: evidence, cages: cages, voice: ExplainVoice.visible)
    }

    /// The sentence with its cell names shown (`visible`) or read aloud (`spoken`).
    static func explainSentence(_ step: SolveStep, evidence: StepEvidence, cages: [Cage],
                                voice: ExplainVoice) -> String {
        switch step.technique {
        case .nakedSingle:
            return explainNakedSingle(step, evidence: evidence, voice: voice)
        case .hiddenSingle:
            return explainHiddenSingle(step, evidence: evidence, voice: voice)
        case .lockedCandidates:
            return explainLocked(step, voice: voice)
        case .pair, .triple:
            return explainSubset(step, voice: voice)
        case .xWing:
            return explainXWing(step)
        case .cageCombination:
            return explainCageCombination(step, evidence: evidence)
        case .ruleOf45, .ruleOf45Multi:
            return explainRuleOf45(step, evidence: evidence, cages: cages, voice: voice)
        case .cageEnumeration:
            return explainCageEnumeration(step, evidence: evidence, voice: voice)
        case .ruleOf45Pair:
            return explainPairOf45(step, evidence: evidence, cages: cages)
        case .cageLock:
            return explainCageLock(step, evidence: evidence)
        case .cageClash:
            return explainCageClash(step, evidence: evidence)
        case .trial:
            return explainTrial(step, voice: voice)
        case .reveal:
            return explainReveal(step, voice: voice)
        }
    }

    /// Spoken form: the sentence, plus 「组合：5+6+8、…。」 only when the chips carry combinations the sentence did
    /// not list (the 「下面 n 组」 form), so VoiceOver never reads them twice.
    static func explainSpokenSentence(_ step: SolveStep, evidence: StepEvidence, cages: [Cage]) -> String {
        let sentence: String = explainSentence(step, evidence: evidence, cages: cages, voice: ExplainVoice.spoken)
        let combos: [UInt16] = explainChipCombos(step)
        if combos.isEmpty || explainSentenceListsCombos(step, evidence: evidence) {
            return sentence
        }
        return L10n.string("explain.combos.spoken", "%1$@组合：%2$@。", .str(sentence), .str(explainComboList(combos)))
    }

    /// Combinations shown as chips: a cage-combination step with at least two surviving sets; else []. Teach E6: the
    /// 2-digit combinations of a 45 法则（两格） sum form, a 笼子必有数 cage's combinations, a 笼间组合 cage's kept ones
    /// (`sum.combos` of the step, at least two).
    static func explainChipCombos(_ step: SolveStep) -> [UInt16] {
        switch step.technique {
        case .cageCombination, .ruleOf45Pair, .cageLock, .cageClash:
            guard let sum = step.sum, sum.combos.count >= 2 else { return [] }
            return sum.combos
        case .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing, .ruleOf45, .cageEnumeration,
             .ruleOf45Multi, .trial, .reveal:
            return []
        }
    }

    /// True unless the sentence says 「只能是下面 n 组」 for the chips' combinations: a cage combination with more than 3,
    /// a 45 法则（两格） sum form with more than 2, a 笼子必有数 chips form (teach E6). 笼间组合 never does (its chips are the
    /// kept combinations, which the sentence does not list).
    static func explainSentenceListsCombos(_ step: SolveStep, evidence: StepEvidence) -> Bool {
        if step.technique == Technique.ruleOf45Pair {
            guard let p = evidence.pair45 else { return true }
            return p.allowed.count <= 2
        }
        if step.technique == Technique.cageLock {
            guard let lock = evidence.cageLock else { return true }
            return explainCageLockInline(lock.cage)
        }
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
    static func explainNumberList(_ numbers: [Int]) -> String {
        return L10n.list(numbers.map { (n: Int) -> String in String(n) }, .plain)
    }

    /// "5+6+8".
    static func explainCombo(_ mask: UInt16) -> String {
        return explainDigits(mask).map { (d: Int) -> String in String(d) }.joined(separator: "+")
    }

    /// "第 1 宫", "第 1 宫和第 9 列", "第 1 宫、第 2 宫和第 9 列".
    static func explainHouseList(_ houses: [House]) -> String {
        return L10n.list(houses.map { (h: House) -> String in explainHouseName(h) }, .houses)
    }

    /// True if the cells share one row or one column.
    private static func explainInLine(_ cells: [Int]) -> Bool {
        guard let first = cells.first else { return false }
        let sameRow: Bool = cells.allSatisfy { (c: Int) -> Bool in c / 9 == first / 9 }
        let sameColumn: Bool = cells.allSatisfy { (c: Int) -> Bool in c % 9 == first % 9 }
        return sameRow || sameColumn
    }

    /// How `explainCells` names more than two scattered cells: 「这 4 格」 or 「另外 4 格」.
    enum ExplainCellsWord {
        case these
        case others
    }

    /// 「这 4 格」 / 「另外 4 格」.
    static func explainCellCount(_ count: Int, _ word: ExplainCellsWord) -> String {
        switch word {
        case .these:
            return L10n.string("explain.cells.these", "这 %lld 格", .int(count))
        case .others:
            return L10n.string("explain.cells.others", "另外 %lld 格", .int(count))
        }
    }

    /// Cells named compactly: one name; "第 7 行第 7、9 列" (one row); "第 3、5 行第 2 列" (one column); two full
    /// names joined by 和; otherwise `many` with the count ("这 4 格", "另外 4 格").
    static func explainCells(_ cells: [Int], many: ExplainCellsWord) -> String {
        return explainCells(cells, many: many, voice: ExplainVoice.visible)
    }

    /// `explainCells` with the cell names shown or spoken.
    static func explainCells(_ cells: [Int], many: ExplainCellsWord, voice: ExplainVoice) -> String {
        let list: [Int] = cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 }.sorted()
        guard let first = list.first else { return "" }
        if list.count == 1 {
            return explainCellName(first, voice: voice)
        }
        if list.allSatisfy({ (c: Int) -> Bool in c / 9 == first / 9 }) {
            let columns: String = explainNumberList(list.map { (c: Int) -> Int in c % 9 + 1 })
            return L10n.string("explain.cells.row", "第 %1$lld 行第 %2$@ 列", .int(first / 9 + 1), .str(columns))
        }
        if list.allSatisfy({ (c: Int) -> Bool in c % 9 == first % 9 }) {
            let rows: String = explainNumberList(list.map { (c: Int) -> Int in c / 9 + 1 })
            return L10n.string("explain.cells.column", "第 %1$@ 行第 %2$lld 列", .str(rows), .int(first % 9 + 1))
        }
        if list.count == 2 {
            return L10n.string("explain.cells.two", "%1$@和%2$@", .str(explainCellName(list[0], voice: voice)),
                               .str(explainCellName(list[1], voice: voice)))
        }
        return explainCellCount(list.count, many)
    }

    /// Cells inside `unit` by their varying coordinate: row unit "第 3 列" / "第 3、5、6 列", column unit "第 2 行" /
    /// "第 2、4 行" (one key for one cell, one for a list, so a language can tell "column 3" from "columns 3 and 5");
    /// nil in a box.
    static func explainCellsInUnit(_ cells: [Int], unit: House) -> String? {
        let list: [Int] = cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 }.sorted()
        if list.isEmpty { return nil }
        switch unit {
        case .row:
            if list.count == 1, let only = list.first {
                return L10n.string("explain.unit.column", "第 %lld 列", .int(only % 9 + 1))
            }
            let columns: String = explainNumberList(list.map { (c: Int) -> Int in c % 9 + 1 })
            return L10n.string("explain.unit.columns", "第 %@ 列", .str(columns))
        case .column:
            if list.count == 1, let only = list.first {
                return L10n.string("explain.unit.row", "第 %lld 行", .int(only / 9 + 1))
            }
            let rows: String = explainNumberList(list.map { (c: Int) -> Int in c / 9 + 1 })
            return L10n.string("explain.unit.rows", "第 %@ 行", .str(rows))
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
    private static func explainNakedSingle(_ step: SolveStep, evidence ev: StepEvidence,
                                           voice: ExplainVoice) -> String {
        let d: Int = explainPlacedDigit(step)
        guard let cell = step.placements.first?.cell else {
            return L10n.string("explain.naked.noCell", "这一格的候选只剩 %1$lld，填 %1$lld。", .int(d))
        }
        let name: String = explainCellName(cell, voice: voice)
        let earlier: [Int] = explainInts(ev.earlierRemoved)
        if earlier.isEmpty && ev.cageSeen.isEmpty && ev.seen.count == 1, let only = ev.seen.first {
            let house: String = explainHouseName(only.house)
            let list: String = explainDigitList(explainInts(only.digits))
            return L10n.string("explain.naked.oneHouse", "%1$@：%2$@已经有 %3$@，只缺 %4$lld，填 %4$lld。",
                               .str(name), .str(house), .str(list), .int(d))
        }
        if earlier.isEmpty {
            let parts: String = explainSeenParts(ev)
            if parts.isEmpty {
                return L10n.string("explain.naked.onlyLeft", "%1$@：候选只剩 %2$lld，填 %2$lld。", .str(name), .int(d))
            }
            return L10n.string("explain.naked.seen", "%1$@：%2$@，只缺 %3$lld，填 %3$lld。", .str(name), .str(parts),
                               .int(d))
        }
        var seen: [Int] = explainInts(ev.cageSeen)
        for h in ev.seen {
            seen += explainInts(h.digits)
        }
        seen.sort()
        let removed: String = explainDigitList(earlier)
        if seen.isEmpty {
            return L10n.string("explain.naked.earlierOnly", "%1$@：前面几步划掉了 %2$@，只剩 %3$lld，填 %3$lld。",
                               .str(name), .str(removed), .int(d))
        }
        let list: String = explainDigitList(seen)
        if ev.cageSeen.isEmpty {
            return L10n.string("explain.naked.earlier",
                               "%1$@：行、列、宫里已有 %2$@，前面几步又划掉了 %3$@，只剩 %4$lld，填 %4$lld。",
                               .str(name), .str(list), .str(removed), .int(d))
        }
        return L10n.string("explain.naked.earlierCage",
                           "%1$@：行、列、宫和笼子里已有 %2$@，前面几步又划掉了 %3$@，只剩 %4$lld，填 %4$lld。",
                           .str(name), .str(list), .str(removed), .int(d))
    }

    /// One part of the naked-single list: 「同一行有 2、4、8」 (first) or 「同一列还有 1、6、9」 (later).
    private static func explainSeenPart(_ house: House, first: Bool, list: String) -> String {
        switch (house, first) {
        case (.row, true):
            return L10n.string("explain.seen.row.first", "同一行有 %@", .str(list))
        case (.row, false):
            return L10n.string("explain.seen.row.more", "同一行还有 %@", .str(list))
        case (.column, true):
            return L10n.string("explain.seen.column.first", "同一列有 %@", .str(list))
        case (.column, false):
            return L10n.string("explain.seen.column.more", "同一列还有 %@", .str(list))
        case (.box, true):
            return L10n.string("explain.seen.box.first", "同一宫有 %@", .str(list))
        case (.box, false):
            return L10n.string("explain.seen.box.more", "同一宫还有 %@", .str(list))
        }
    }

    /// "同一行有 2、4、8，同一列还有 1、6、9，同一宫还有 3、5，同一笼子还有 7" (empty parts left out).
    private static func explainSeenParts(_ ev: StepEvidence) -> String {
        var parts: [String] = []
        for h in ev.seen where !h.digits.isEmpty {
            let list: String = explainDigitList(explainInts(h.digits))
            parts.append(explainSeenPart(h.house, first: parts.isEmpty, list: list))
        }
        if !ev.cageSeen.isEmpty {
            let list: String = explainDigitList(explainInts(ev.cageSeen))
            if parts.isEmpty {
                parts.append(L10n.string("explain.seen.cage.first", "同一笼子有 %@", .str(list)))
            } else {
                parts.append(L10n.string("explain.seen.cage.more", "同一笼子还有 %@", .str(list)))
            }
        }
        return L10n.list(parts, .clauses)
    }

    /// 排除: the houses that already hold the digit block the unit's other empty cells.
    private static func explainHiddenSingle(_ step: SolveStep, evidence ev: StepEvidence,
                                            voice: ExplainVoice) -> String {
        let d: Int = explainPlacedDigit(step)
        guard let cell = step.placements.first?.cell, let unit = step.houses.first else {
            return L10n.string("explain.hidden.noCell", "这一格只能填 %lld。", .int(d))
        }
        let unitName: String = explainHouseName(unit)
        let name: String = explainCellName(cell, voice: voice)
        let houses: [House] = ev.blockers.map { (h: HouseDigits) -> House in h.house }
        if houses.isEmpty && ev.blockedEarlier.isEmpty {
            return L10n.string("explain.hidden.last", "%1$@只剩%2$@一个空格，缺的 %3$lld 就填这里。", .str(unitName),
                               .str(name), .int(d))
        }
        let list: String = explainHouseList(houses)
        if ev.blockedEarlier.isEmpty {
            let this: String = explainThisHouse(unit)
            return L10n.string("explain.hidden.blocked",
                               "%1$@还缺 %2$lld：%3$@已经有 %2$lld，挡住了%4$@别的空格，%2$lld 只能填%5$@。",
                               .str(unitName), .int(d), .str(list), .str(this), .str(name))
        }
        let earlier: String = explainCells(ev.blockedEarlier, many: ExplainCellsWord.others, voice: voice)
        if houses.isEmpty {
            return L10n.string("explain.hidden.earlier", "%1$@还缺 %2$lld：前面几步划掉了%3$@的 %2$lld，%2$lld 只能填%4$@。",
                               .str(unitName), .int(d), .str(earlier), .str(name))
        }
        return L10n.string("explain.hidden.blockedEarlier",
                           "%1$@还缺 %2$lld：%3$@已经有 %2$lld，前面几步也划掉了%4$@的 %2$lld，%2$lld 只能填%5$@。",
                           .str(unitName), .int(d), .str(list), .str(earlier), .str(name))
    }

    /// 「标红的 6 可以划掉。」 (locked candidates or X-Wing without their houses).
    private static func explainRedFallback(_ d: Int) -> String {
        return L10n.string("explain.fallback.red", "标红的 %lld 可以划掉。", .int(d))
    }

    /// 区块 (pointing: box then line; claiming: line then box).
    private static func explainLocked(_ step: SolveStep, voice: ExplainVoice) -> String {
        let d: Int = explainDigits(step.digits).first ?? 0
        guard step.houses.count >= 2 else {
            return explainRedFallback(d)
        }
        let a: String = explainHouseName(step.houses[0])
        let b: String = explainHouseName(step.houses[1])
        let k: Int = step.cells.count
        let removed: [Int] = explainEliminatedCells(step)
        if removed.count <= 2 {
            let named: String = explainCells(removed, many: ExplainCellsWord.others, voice: voice)
            return L10n.string("explain.locked.named",
                               "%1$@的 %2$lld 只能放在%3$@的 %4$lld 格里，所以%3$@的 %2$lld 一定在%1$@，%3$@别处（%5$@）划掉 %2$lld。",
                               .str(a), .int(d), .str(b), .int(k), .str(named))
        }
        return L10n.string("explain.locked.count",
                           "%1$@的 %2$lld 只能放在%3$@的 %4$lld 格里，所以%3$@的 %2$lld 一定在%1$@，%3$@别处另外 %5$lld 格划掉 %2$lld。",
                           .str(a), .int(d), .str(b), .int(k), .int(removed.count))
    }

    /// 数对 / 数组, naked or hidden.
    private static func explainSubset(_ step: SolveStep, voice: ExplainVoice) -> String {
        let digits: [Int] = explainDigits(step.digits)
        let phrase: String = explainDigitPhrase(digits)
        guard let unit = step.houses.first else {
            return L10n.string("explain.subset.noHouse", "这几格只能是 %@。", .str(phrase))
        }
        let unitName: String = explainHouseName(unit)
        let removedCells: [Int] = explainEliminatedCells(step)
        let removed: [Int] = explainEliminatedDigits(step)
        switch step.variant {
        case .hidden:
            return explainHiddenSubset(step, unit: unit, unitName: unitName, phrase: phrase, removed: removed)
        case .plain, .naked, .pointing, .claiming, .innie, .outie:
            let inUnit: String? = explainCellsInUnit(removedCells, unit: unit)
            let m: Int = removedCells.count
            let list: String = explainDigitList(removed)
            if step.technique == Technique.pair {
                let who: String = explainCells(step.cells, many: ExplainCellsWord.these, voice: voice)
                if let paren = inUnit {
                    return L10n.string("explain.pair.named",
                                       "%1$@都只剩 %2$@，这两个数一定归这两格，所以%3$@另外 %4$lld 格（%5$@）划掉 %6$@。",
                                       .str(who), .str(phrase), .str(unitName), .int(m), .str(paren), .str(list))
                }
                return L10n.string("explain.pair", "%1$@都只剩 %2$@，这两个数一定归这两格，所以%3$@另外 %4$lld 格划掉 %5$@。",
                                   .str(who), .str(phrase), .str(unitName), .int(m), .str(list))
            }
            let who: String = explainInLine(step.cells)
                ? explainCells(step.cells, many: ExplainCellsWord.these, voice: voice)
                : L10n.string("explain.triple.unitCells", "%@这三格", .str(unitName))
            let three: String = explainDigitList(digits)
            if let paren = inUnit {
                return L10n.string("explain.triple.named",
                                   "%1$@只剩 %2$@ 三个数，它们一定归这三格，所以%3$@另外 %4$lld 格（%5$@）划掉 %6$@。",
                                   .str(who), .str(three), .str(unitName), .int(m), .str(paren), .str(list))
            }
            return L10n.string("explain.triple", "%1$@只剩 %2$@ 三个数，它们一定归这三格，所以%3$@另外 %4$lld 格划掉 %5$@。",
                               .str(who), .str(three), .str(unitName), .int(m), .str(list))
        }
    }

    /// Hidden pair / triple: the digits fit only these cells, which lose their other candidates (listed when at
    /// most 4).
    private static func explainHiddenSubset(_ step: SolveStep, unit: House, unitName: String, phrase: String,
                                            removed: [Int]) -> String {
        let k: Int = step.cells.count
        let listed: Bool = !removed.isEmpty && removed.count <= 4
        let tail: String = explainDigitList(removed)
        if let inUnit = explainCellsInUnit(step.cells, unit: unit) {
            if listed {
                return L10n.string("explain.subset.hidden.line.list",
                                   "%1$@里，%2$@ 只能放在%3$@这 %4$lld 格，这 %4$lld 格就只能是 %2$@，划掉它们的其他候选 %5$@。",
                                   .str(unitName), .str(phrase), .str(inUnit), .int(k), .str(tail))
            }
            return L10n.string("explain.subset.hidden.line",
                               "%1$@里，%2$@ 只能放在%3$@这 %4$lld 格，这 %4$lld 格就只能是 %2$@，划掉它们的其他候选。",
                               .str(unitName), .str(phrase), .str(inUnit), .int(k))
        }
        if listed {
            return L10n.string("explain.subset.hidden.box.list",
                               "%1$@里，%2$@ 只能放在这 %3$lld 格，这 %3$lld 格就只能是 %2$@，划掉它们的其他候选 %4$@。",
                               .str(unitName), .str(phrase), .int(k), .str(tail))
        }
        return L10n.string("explain.subset.hidden.box",
                           "%1$@里，%2$@ 只能放在这 %3$lld 格，这 %3$lld 格就只能是 %2$@，划掉它们的其他候选。",
                           .str(unitName), .str(phrase), .int(k))
    }

    /// "第 2、8 行" from two lines of the same kind.
    private static func explainLines(_ a: House, _ b: House) -> String {
        switch (a, b) {
        case (.row(let x), .row(let y)):
            return L10n.string("explain.lines.rows", "第 %1$lld、%2$lld 行", .int(min(x, y) + 1), .int(max(x, y) + 1))
        case (.column(let x), .column(let y)):
            return L10n.string("explain.lines.columns", "第 %1$lld、%2$lld 列", .int(min(x, y) + 1), .int(max(x, y) + 1))
        default:
            return L10n.list([explainHouseName(a), explainHouseName(b)], .houses)
        }
    }

    /// X翼 (rows then columns, or columns then rows): one whole key per direction, no word built from pieces.
    private static func explainXWing(_ step: SolveStep) -> String {
        let d: Int = explainDigits(step.digits).first ?? 0
        guard step.houses.count >= 4 else {
            return explainRedFallback(d)
        }
        let base: String = explainLines(step.houses[0], step.houses[1])
        let cover: String = explainLines(step.houses[2], step.houses[3])
        let m: Int = explainEliminatedCells(step).count
        if case .column = step.houses[0] {
            return L10n.string("explain.xwing.columns",
                               "%1$@的 %2$lld 都只能在%3$@。两列各占一行，%3$@的 %2$lld 就都在这两列，所以这两行别处 %4$lld 格划掉 %2$lld。",
                               .str(base), .int(d), .str(cover), .int(m))
        }
        return L10n.string("explain.xwing.rows",
                           "%1$@的 %2$lld 都只能在%3$@。两行各占一列，%3$@的 %2$lld 就都在这两行，所以这两列别处 %4$lld 格划掉 %2$lld。",
                           .str(base), .int(d), .str(cover), .int(m))
    }

    /// What breaks at the end of a trial: 「第 5 行第 4 列就无数可填」, 「第 3 行马上有一个数放不下」, 「就出现矛盾」.
    private static func explainTrialFailure(_ trial: TrialFacts, chained: Bool, voice: ExplainVoice) -> String {
        if let dead = trial.deadCell {
            let cell: String = explainCellName(dead, voice: voice)
            return chained ? L10n.string("explain.trial.fail.cell.chain", "%@就无数可填", .str(cell))
                : L10n.string("explain.trial.fail.cell.now", "%@马上无数可填", .str(cell))
        }
        if let house = trial.deadHouse {
            let name: String = explainHouseName(house)
            return chained ? L10n.string("explain.trial.fail.house.chain", "%@就有一个数放不下", .str(name))
                : L10n.string("explain.trial.fail.house.now", "%@马上有一个数放不下", .str(name))
        }
        return chained ? L10n.string("explain.trial.fail.other.chain", "就出现矛盾")
            : L10n.string("explain.trial.fail.other.now", "马上出现矛盾")
    }

    /// 试数: the assumption, the chain length, what breaks.
    private static func explainTrial(_ step: SolveStep, voice: ExplainVoice) -> String {
        guard let trial = step.trial else {
            return L10n.string("explain.trial.none", "试过这个数会出现矛盾，所以划掉它。")
        }
        let cell: String = explainCellName(trial.assumption.cell, voice: voice)
        let d: Int = Int(trial.assumption.digit)
        let failure: String = explainTrialFailure(trial, chained: trial.chain > 0, voice: voice)
        if trial.chain > 0 {
            return L10n.string("explain.trial.chain", "假设%1$@是 %2$lld，顺着推 %3$lld 步，%4$@，所以这格划掉 %2$lld。",
                               .str(cell), .int(d), .int(trial.chain), .str(failure))
        }
        return L10n.string("explain.trial.now", "假设%1$@是 %2$lld，%3$@，所以这格划掉 %2$lld。", .str(cell), .int(d),
                           .str(failure))
    }

    /// 直接给出.
    private static func explainReveal(_ step: SolveStep, voice: ExplainVoice) -> String {
        let d: Int = explainPlacedDigit(step)
        guard let cell = step.placements.first?.cell else {
            return L10n.string("explain.reveal.noCell", "这一步没有现成的技巧可讲，直接给出答案：%lld。", .int(d))
        }
        return L10n.string("explain.reveal", "这一步没有现成的技巧可讲，直接给出%1$@的答案：%2$lld。",
                           .str(explainCellName(cell, voice: voice)), .int(d))
    }

    // MARK: Killer forms

    /// 「不用 7、也不用这几格放不下的 9 」, 「不用 7 」, 「不用这几格放不下的 9，」 (nothing filled) or "": why the
    /// other combinations of the cage's size and sum drop out (the zh-Hans fragments end in a space or 「，」).
    private static func explainCageWhy(filled: [Int], reusesFilled: Bool, missing: [Int]) -> String {
        let f: String = explainDigitList(filled)
        let x: String = explainDigitList(missing)
        if !filled.isEmpty && reusesFilled && !missing.isEmpty {
            return L10n.string("explain.cage.why.both", "不用 %1$@、也不用这几格放不下的 %2$@ ", .str(f), .str(x))
        }
        if !filled.isEmpty && reusesFilled {
            return L10n.string("explain.cage.why.filled", "不用 %@ ", .str(f))
        }
        if !missing.isEmpty {
            return filled.isEmpty ? L10n.string("explain.cage.why.missingLead", "不用这几格放不下的 %@，", .str(x))
                : L10n.string("explain.cage.why.missing", "不用这几格放不下的 %@ ", .str(x))
        }
        return ""
    }

    /// 「这个笼子 4 格总和 26，已填 7，剩下 3 格要凑 19。」 (the cage-combination and enumeration lead when some
    /// cells are filled).
    private static func explainCageLeadFilled(cells n: Int, total: Int, filled: String, left k: Int,
                                              remaining r: Int) -> String {
        return L10n.string("explain.cage.lead.filled", "这个笼子 %1$lld 格总和 %2$lld，已填 %3$@，剩下 %4$lld 格要凑 %5$lld。",
                           .int(n), .int(total), .str(filled), .int(k), .int(r))
    }

    /// 笼子组合 (KT's template): the cage's size and total, what is filled, what is left to make, which
    /// combinations remain, and what the empty cells lose.
    private static func explainCageCombination(_ step: SolveStep, evidence ev: StepEvidence) -> String {
        let removed: [Int] = explainEliminatedDigits(step)
        let list: String = explainDigitList(removed)
        guard let c = ev.cage else {
            return L10n.string("explain.cage.noCage", "按这个笼子的总和，划掉 %@。", .str(list))
        }
        let n: Int = c.cellCount
        let total: Int = c.total
        let k: Int = c.emptyCells.count
        let r: Int = c.remaining
        let filledDigits: [Int] = explainInts(c.filled)
        let filled: String = explainDigitList(filledDigits)
        if n == 1 {
            return L10n.string("explain.cage.oneCell", "这个笼子只有 1 格，总和 %1$lld，它就是 %1$lld。", .int(total))
        }
        if k == 1 {
            let placed: Int = total - r
            return L10n.string("explain.cage.oneLeft", "这个笼子 %1$lld 格总和 %2$lld，已填 %3$@，剩下 1 格就是 %2$lld − %4$lld = %5$lld。",
                               .int(n), .int(total), .str(filled), .int(placed), .int(r))
        }
        let lead: String = filledDigits.isEmpty
            ? L10n.string("explain.cage.lead", "这个笼子 %1$lld 格总和 %2$lld，", .int(n), .int(total))
            : explainCageLeadFilled(cells: n, total: total, filled: filled, left: k, remaining: r)
        let why: String = explainCageWhy(filled: filledDigits, reusesFilled: !c.excludedByFilled.isEmpty,
                                         missing: explainDigits(c.unplaceable))
        let combos: [UInt16] = c.allowed
        if combos.count == 1, let only = combos.first {
            let keep: String = explainDigitPhrase(explainDigits(only))
            return L10n.string("explain.cage.onlyCombo", "%1$@%2$@只能是 %3$@，所以这 %4$lld 格只留 %5$@。", .str(lead),
                               .str(why), .str(explainCombo(only)), .int(k), .str(keep))
        }
        if combos.isEmpty || removed.isEmpty {
            return L10n.string("explain.cage.fallback", "%1$@这 %2$lld 格划掉 %3$@。", .str(lead), .int(k), .str(list))
        }
        let none: String = explainDigitPhraseOr(removed)
        if combos.count <= 3 {
            let inline: String = explainComboList(combos)
            return L10n.string("explain.cage.inline", "%1$@%2$@只能是 %3$@，都没有 %4$@，所以这 %5$lld 格划掉 %6$@。",
                               .str(lead), .str(why), .str(inline), .str(none), .int(k), .str(list))
        }
        return L10n.string("explain.cage.chips", "%1$@%2$@只能是下面 %3$lld 组，都没有 %4$@，所以这 %5$lld 格划掉 %6$@。",
                           .str(lead), .str(why), .int(combos.count), .str(none), .int(k), .str(list))
    }

    /// 「第 4 行」 or 「第 1–2 行」 / 「第 3–5 列」 for the region of a 45 step.
    private static func explainRegion(_ houses: [House]) -> String {
        guard let first = houses.first else {
            return L10n.string("explain.region.none", "这一片")
        }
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
            return L10n.string("explain.region.rows", "第 %1$lld–%2$lld 行", .int(lo + 1), .int(hi + 1))
        }
        if columns.count == houses.count, let lo = columns.min(), let hi = columns.max() {
            return L10n.string("explain.region.columns", "第 %1$lld–%2$lld 列", .int(lo + 1), .int(hi + 1))
        }
        return L10n.string("explain.region.mixed", "这几个区域")
    }

    /// 「这一行」, 「这两行」 … 「这四列」, 「这几行」 (whole keys, no word built from pieces).
    private static func explainRegionThis(_ houses: [House]) -> String {
        guard let first = houses.first else {
            return L10n.string("explain.region.this.none", "这里")
        }
        switch first {
        case .row:
            return explainRegionThisRows(houses.count)
        case .column:
            return explainRegionThisColumns(houses.count)
        case .box:
            return explainRegionThisBoxes(houses.count)
        }
    }

    private static func explainRegionThisRows(_ count: Int) -> String {
        switch count {
        case 1:
            return L10n.string("explain.region.this.row.1", "这一行")
        case 2:
            return L10n.string("explain.region.this.row.2", "这两行")
        case 3:
            return L10n.string("explain.region.this.row.3", "这三行")
        case 4:
            return L10n.string("explain.region.this.row.4", "这四行")
        default:
            return L10n.string("explain.region.this.row.many", "这几行")
        }
    }

    private static func explainRegionThisColumns(_ count: Int) -> String {
        switch count {
        case 1:
            return L10n.string("explain.region.this.column.1", "这一列")
        case 2:
            return L10n.string("explain.region.this.column.2", "这两列")
        case 3:
            return L10n.string("explain.region.this.column.3", "这三列")
        case 4:
            return L10n.string("explain.region.this.column.4", "这四列")
        default:
            return L10n.string("explain.region.this.column.many", "这几列")
        }
    }

    private static func explainRegionThisBoxes(_ count: Int) -> String {
        switch count {
        case 1:
            return L10n.string("explain.region.this.box.1", "这一宫")
        case 2:
            return L10n.string("explain.region.this.box.2", "这两宫")
        case 3:
            return L10n.string("explain.region.this.box.3", "这三宫")
        case 4:
            return L10n.string("explain.region.this.box.4", "这四宫")
        default:
            return L10n.string("explain.region.this.box.many", "这几宫")
        }
    }

    /// 「笼子 14、9、15 共 38」 for at most `maxListed` cages (4 for the rule of 45, 3 for 45 法则（两格）, COPY-E5-E6-FINAL
    /// §5), else 「 9 个笼子共 130」 (zh-Hans: leading space).
    private static func explainCageSums(_ indices: [Int], cages: [Cage], total: Int, maxListed: Int = 4) -> String {
        if indices.count <= maxListed {
            let sums: [Int] = indices.map { (k: Int) -> Int in k >= 0 && k < cages.count ? cages[k].sum : 0 }
            return L10n.string("explain.sums.list", "笼子 %1$@ 共 %2$lld", .str(explainNumberList(sums)), .int(total))
        }
        return L10n.string("explain.sums.count", " %1$lld 个笼子共 %2$lld", .int(indices.count), .int(total))
    }

    /// 45 法则 innie / outie, one house or several rows or columns.
    private static func explainRuleOf45(_ step: SolveStep, evidence ev: StepEvidence, cages: [Cage],
                                        voice: ExplainVoice) -> String {
        let d: Int = explainPlacedDigit(step)
        let region: String = explainRegion(step.houses)
        guard let r = ev.region, let cell = step.placements.first?.cell else {
            return L10n.string("explain.r45.noRegion", "%1$@的总和是 45 的倍数，这一格是 %2$lld。", .str(region), .int(d))
        }
        let name: String = explainCellName(cell, voice: voice)
        let w: Int = r.total
        let size: Int = 9 * step.houses.count
        switch step.variant {
        case .outie:
            let t: Int = r.touchingSum
            let extra: Int = t - w
            let sums: String = explainCageSums(r.touchingCages, cages: cages, total: t)
            if r.filledOutside > 0 {
                return L10n.string("explain.r45.outie.filled",
                                   "碰到%1$@的%2$@，比%1$@的 %3$lld 多 %4$lld，减去伸出去已填的 %5$lld，剩下的就是伸出去的%6$@：%7$lld。",
                                   .str(region), .str(sums), .int(w), .int(extra), .int(r.filledOutside), .str(name),
                                   .int(d))
            }
            return L10n.string("explain.r45.outie", "碰到%1$@的%2$@，比%1$@的 %3$lld 多 %4$lld，多出来的就是伸出去的%5$@：%6$lld。",
                               .str(region), .str(sums), .int(w), .int(extra), .str(name), .int(d))
        case .plain, .naked, .hidden, .pointing, .claiming, .innie:
            let inside: Int = r.insideSum
            let p: Int = r.filledInside
            if r.insideCages.isEmpty {
                return L10n.string("explain.r45.innie.noCage",
                                   "%1$@ %2$lld 格总和 %3$lld，已填的格共 %4$lld，剩下的%5$@就是 %3$lld − %4$lld = %6$lld。",
                                   .str(region), .int(size), .int(w), .int(p), .str(name), .int(d))
            }
            let this: String = explainRegionThis(step.houses)
            let sums: String = explainCageSums(r.insideCages, cages: cages, total: inside)
            if p > 0 {
                return L10n.string("explain.r45.innie.filled",
                                   "%1$@ %2$lld 格总和 %3$lld，整块在%4$@里的%5$@，已填 %6$lld，剩下的%7$@就是 %3$lld − %8$lld − %6$lld = %9$lld。",
                                   .str(region), .int(size), .int(w), .str(this), .str(sums), .int(p), .str(name),
                                   .int(inside), .int(d))
            }
            return L10n.string("explain.r45.innie",
                               "%1$@ %2$lld 格总和 %3$lld，整块在%4$@里的%5$@，剩下的%6$@就是 %3$lld − %7$lld = %8$lld。",
                               .str(region), .int(size), .int(w), .str(this), .str(sums), .str(name), .int(inside),
                               .int(d))
        }
    }

    /// 笼内枚举: one candidate (why it cannot work) or several (counted).
    private static func explainCageEnumeration(_ step: SolveStep, evidence ev: StepEvidence,
                                               voice: ExplainVoice) -> String {
        guard let c = ev.cage else {
            return L10n.string("explain.enum.noCage", "按各格的候选一一配过，标红的候选都配不出来，划掉。")
        }
        let n: Int = c.cellCount
        let total: Int = c.total
        let k: Int = c.emptyCells.count
        let r: Int = c.remaining
        let filled: String = explainDigitList(explainInts(c.filled))
        let lead: String = c.filled.isEmpty
            ? L10n.string("explain.enum.lead", "这个笼子 %1$lld 格总和 %2$lld。", .int(n), .int(total))
            : explainCageLeadFilled(cells: n, total: total, filled: filled, left: k, remaining: r)
        if step.eliminations.count == 1, let only = step.eliminations.first, k >= 2, r - Int(only.digit) > 0 {
            let name: String = explainCellName(only.cell, voice: voice)
            let d: Int = Int(only.digit)
            let rest: Int = k - 1
            let need: Int = r - d
            if rest == 1 {
                return L10n.string("explain.enum.one.single",
                                   "%1$@%2$@放 %3$lld 时，另外 %4$lld 格要凑 %5$lld，用它的候选凑不出来，所以这格划掉 %3$lld。",
                                   .str(lead), .str(name), .int(d), .int(rest), .int(need))
            }
            return L10n.string("explain.enum.one",
                               "%1$@%2$@放 %3$lld 时，另外 %4$lld 格要凑 %5$lld，用它们的候选凑不出来，所以这格划掉 %3$lld。",
                               .str(lead), .str(name), .int(d), .int(rest), .int(need))
        }
        let m: Int = step.eliminations.count
        return L10n.string("explain.enum.many", "%1$@把各格候选一一配过，标红的 %2$lld 个候选都配不出 %3$lld，划掉。",
                           .str(lead), .int(m), .int(r))
    }

    // MARK: Teach E6 forms (COPY-E5-E6-FINAL §5)

    /// 45 法则（两格）: sum forms (the pair's combinations, or the split form when the two cells share no house) and the
    /// difference forms (more / less / equal).
    private static func explainPairOf45(_ step: SolveStep, evidence ev: StepEvidence, cages: [Cage]) -> String {
        let removed: [Int] = explainEliminatedDigits(step)
        guard let p = ev.pair45 else {
            return L10n.string("explain.cage.noCage", "按这个笼子的总和，划掉 %@。", .str(explainDigitList(removed)))
        }
        let m: Int = step.eliminations.count
        let region: String = explainRegion(p.houses)
        if step.variant == StepVariant.outie {
            let sums: String = explainCageSums(p.usedCages, cages: cages, total: p.usedSum, maxListed: 3)
                .trimmingCharacters(in: CharacterSet.whitespaces)
            if p.value > 0 {
                return L10n.string("explain.pair45.diff.more",
                                   "%1$@，盖住%2$@的 %3$lld 格，还伸出去 1 格。比 %4$lld 多 %5$lld，伸出去的那格就比剩下的那格大 %5$lld，配不上的 %6$lld 个候选划掉。",
                                   .str(sums), .str(region), .int(p.covered), .int(p.total), .int(p.value), .int(m))
            }
            if p.value < 0 {
                return L10n.string("explain.pair45.diff.less",
                                   "%1$@，盖住%2$@的 %3$lld 格，还伸出去 1 格。比 %4$lld 少 %5$lld，伸出去的那格就比剩下的那格小 %5$lld，配不上的 %6$lld 个候选划掉。",
                                   .str(sums), .str(region), .int(p.covered), .int(p.total), .int(-p.value), .int(m))
            }
            return L10n.string("explain.pair45.diff.equal",
                               "%1$@，盖住%2$@的 %3$lld 格，还伸出去 1 格。和 %4$lld 一样多，伸出去的那格就和剩下的那格一样大，配不上的 %5$lld 个候选划掉。",
                               .str(sums), .str(region), .int(p.covered), .int(p.total), .int(m))
        }
        let this: String = explainRegionThis(p.houses)
        let known: Int = p.insideSum + p.filledLoose
        let source: String = p.filledLoose > 0
            ? L10n.string("explain.pair45.source.filled", "笼子和已填的数共 %lld", .int(known))
            : explainCageSums(p.insideCages, cages: cages, total: known, maxListed: 3)
        if !p.sharesHouse {
            return L10n.string("explain.pair45.split",
                               "%1$@总和 %2$lld，整块在%3$@里的%4$@，剩下 2 格合起来是 %2$lld − %5$lld = %6$lld，配不出 %6$lld 的 %7$lld 个候选划掉。",
                               .str(region), .int(p.total), .str(this), .str(source), .int(known), .int(p.value), .int(m))
        }
        if p.allowed.count == 1, let only = p.allowed.first {
            let keep: String = explainDigitPhrase(explainDigits(only))
            return L10n.string("explain.pair45.sum.one",
                               "%1$@总和 %2$lld，整块在%3$@里的%4$@，剩下 2 格合起来是 %2$lld − %5$lld = %6$lld，只能是 %7$@，所以这 2 格只留 %8$@。",
                               .str(region), .int(p.total), .str(this), .str(source), .int(known), .int(p.value),
                               .str(explainCombo(only)), .str(keep))
        }
        let rest: Bool = removed.count > 3
        if p.allowed.count <= 2 {
            let inline: String = explainComboList(p.allowed)
            if rest {
                return L10n.string("explain.pair45.sum.rest",
                                   "%1$@总和 %2$lld，整块在%3$@里的%4$@，剩下 2 格合起来是 %2$lld − %5$lld = %6$lld，只能是 %7$@，所以这 2 格别的候选都划掉。",
                                   .str(region), .int(p.total), .str(this), .str(source), .int(known), .int(p.value),
                                   .str(inline))
            }
            return L10n.string("explain.pair45.sum",
                               "%1$@总和 %2$lld，整块在%3$@里的%4$@，剩下 2 格合起来是 %2$lld − %5$lld = %6$lld，只能是 %7$@，所以这 2 格划掉 %8$@。",
                               .str(region), .int(p.total), .str(this), .str(source), .int(known), .int(p.value),
                               .str(inline), .str(explainDigitList(removed)))
        }
        if rest {
            return L10n.string("explain.pair45.sum.chips.rest",
                               "%1$@总和 %2$lld，整块在%3$@里的%4$@，剩下 2 格合起来是 %2$lld − %5$lld = %6$lld，只能是下面 %7$lld 组，所以这 2 格别的候选都划掉。",
                               .str(region), .int(p.total), .str(this), .str(source), .int(known), .int(p.value),
                               .int(p.allowed.count))
        }
        return L10n.string("explain.pair45.sum.chips",
                           "%1$@总和 %2$lld，整块在%3$@里的%4$@，剩下 2 格合起来是 %2$lld − %5$lld = %6$lld，只能是下面 %7$lld 组，所以这 2 格划掉 %8$@。",
                           .str(region), .int(p.total), .str(this), .str(source), .int(known), .int(p.value),
                           .int(p.allowed.count), .str(explainDigitList(removed)))
    }

    /// 笼子必有数: the combinations are written out when there is one of at most 4 digits, or two of at most 3 digits
    /// with at most 2 filled digits (COPY-E5-E6-FINAL §5 caps); else 「下面 m 组」 with chips.
    static func explainCageLockInline(_ cage: CageFacts) -> Bool {
        let combos: [UInt16] = cage.allowed
        if combos.count == 1, let only = combos.first {
            return only.nonzeroBitCount <= 4
        }
        if combos.count == 2 {
            let short: Bool = combos.allSatisfy { (m: UInt16) -> Bool in m.nonzeroBitCount <= 3 }
            return short && cage.filled.count <= 2
        }
        return false
    }

    /// 笼子必有数 (form A): the cage's combinations all hold d; the cage cells that can hold d lie in one unit, so the
    /// unit's other cells lose d.
    private static func explainCageLock(_ step: SolveStep, evidence ev: StepEvidence) -> String {
        guard let lock = ev.cageLock else {
            return L10n.string("explain.cage.noCage", "按这个笼子的总和，划掉 %@。",
                               .str(explainDigitList(explainEliminatedDigits(step))))
        }
        let c: CageFacts = lock.cage
        let d: Int = Int(lock.digit)
        let unit: String = explainHouseName(lock.unit)
        let m: Int = ev.changed.count
        let inline: Bool = explainCageLockInline(c)
        let one: Bool = inline && c.allowed.count == 1
        let combos: String = explainComboList(c.allowed)
        if c.filled.isEmpty {
            if one {
                return L10n.string("explain.cageLock.one",
                                   "这个笼子 %1$lld 格总和 %2$lld，只能是 %3$@，一定有 %4$lld。能放 %4$lld 的格都在%5$@，所以%5$@别处另外 %6$lld 格划掉 %4$lld。",
                                   .int(c.cellCount), .int(c.total), .str(combos), .int(d), .str(unit), .int(m))
            }
            if inline {
                return L10n.string("explain.cageLock",
                                   "这个笼子 %1$lld 格总和 %2$lld，只能是 %3$@，都有 %4$lld。能放 %4$lld 的格都在%5$@，所以%5$@别处另外 %6$lld 格划掉 %4$lld。",
                                   .int(c.cellCount), .int(c.total), .str(combos), .int(d), .str(unit), .int(m))
            }
            return L10n.string("explain.cageLock.chips",
                               "这个笼子 %1$lld 格总和 %2$lld，只能是下面 %3$lld 组，都有 %4$lld。能放 %4$lld 的格都在%5$@，所以%5$@别处另外 %6$lld 格划掉 %4$lld。",
                               .int(c.cellCount), .int(c.total), .int(c.allowed.count), .int(d), .str(unit), .int(m))
        }
        let filled: String = explainDigitList(explainInts(c.filled))
        let k: Int = c.emptyCells.count
        if one {
            return L10n.string("explain.cageLock.filled.one",
                               "这个笼子 %1$lld 格总和 %2$lld，已填 %3$@，剩下 %4$lld 格要凑 %5$lld，只能是 %6$@，一定有 %7$lld。这几格都在%8$@，所以%8$@别处另外 %9$lld 格划掉 %7$lld。",
                               .int(c.cellCount), .int(c.total), .str(filled), .int(k), .int(c.remaining), .str(combos),
                               .int(d), .str(unit), .int(m))
        }
        if inline {
            return L10n.string("explain.cageLock.filled",
                               "这个笼子 %1$lld 格总和 %2$lld，已填 %3$@，剩下 %4$lld 格要凑 %5$lld，只能是 %6$@，都有 %7$lld。这几格都在%8$@，所以%8$@别处另外 %9$lld 格划掉 %7$lld。",
                               .int(c.cellCount), .int(c.total), .str(filled), .int(k), .int(c.remaining), .str(combos),
                               .int(d), .str(unit), .int(m))
        }
        return L10n.string("explain.cageLock.filled.chips",
                           "这个笼子 %1$lld 格总和 %2$lld，已填 %3$@，剩下 %4$lld 格要凑 %5$lld，只能是下面 %6$lld 组，都有 %7$lld。这几格都在%8$@，所以%8$@别处另外 %9$lld 格划掉 %7$lld。",
                           .int(c.cellCount), .int(c.total), .str(filled), .int(k), .int(c.remaining),
                           .int(c.allowed.count), .int(d), .str(unit), .int(m))
    }

    /// 「行」 / 「列」 / 「宫」 after 「同一」 (whole keys, COPY-E5-E6-FINAL §5.3).
    private static func explainCageClashKind(_ house: House) -> String {
        switch house {
        case .row:
            return L10n.string("explain.cageClash.kind.row", "行")
        case .column:
            return L10n.string("explain.cageClash.kind.column", "列")
        case .box:
            return L10n.string("explain.cageClash.kind.box", "宫")
        }
    }

    /// 笼间组合: shared forms (the other cage always has d), the general form (one dropped combination of at most 5
    /// digits) and the counted form.
    private static func explainCageClash(_ step: SolveStep, evidence ev: StepEvidence) -> String {
        let removed: [Int] = explainEliminatedDigits(step)
        guard let clash = ev.cageClash else {
            return L10n.string("explain.cage.noCage", "按这个笼子的总和，划掉 %@。", .str(explainDigitList(removed)))
        }
        let c: CageFacts = clash.cage
        let o: CageFacts = clash.other
        // 「这 k 格」: the cells that lose a candidate (review fix: not the cage's size).
        let k: Int = ev.changed.count
        let m: Int = step.eliminations.count
        let list: String = explainDigitList(removed)
        if let shared = clash.sharedDigit {
            let d: Int = Int(shared)
            let kind: String = explainCageClashKind(clash.unit)
            let inlineOther: Bool = o.allowed.count <= 2
            let otherList: String = explainComboList(o.allowed)
            if clash.dropped.count == 1, let only = clash.dropped.first {
                if inlineOther {
                    return L10n.string("explain.cageClash.shared",
                                       "同一%1$@的另一个笼子 %2$lld 格总和 %3$lld，只能是 %4$@，都有 %5$lld。所以这个笼子 %6$lld 格总和 %7$lld 不能是 %8$@，这 %9$lld 格划掉 %10$@。",
                                       .str(kind), .int(o.cellCount), .int(o.total), .str(otherList), .int(d),
                                       .int(c.cellCount), .int(c.total), .str(explainCombo(only)), .int(k), .str(list))
                }
                return L10n.string("explain.cageClash.shared.count",
                                   "同一%1$@的另一个笼子 %2$lld 格总和 %3$lld，%4$lld 组凑法都有 %5$lld。所以这个笼子 %6$lld 格总和 %7$lld 不能是 %8$@，这 %9$lld 格划掉 %10$@。",
                                   .str(kind), .int(o.cellCount), .int(o.total), .int(o.allowed.count), .int(d),
                                   .int(c.cellCount), .int(c.total), .str(explainCombo(only)), .int(k), .str(list))
            }
            if inlineOther {
                return L10n.string("explain.cageClash.shared.any",
                                   "同一%1$@的另一个笼子 %2$lld 格总和 %3$lld，只能是 %4$@，都有 %5$lld。所以这个笼子 %6$lld 格总和 %7$lld 不能带 %5$lld，这 %8$lld 格划掉 %9$@。",
                                   .str(kind), .int(o.cellCount), .int(o.total), .str(otherList), .int(d),
                                   .int(c.cellCount), .int(c.total), .int(k), .str(list))
            }
            return L10n.string("explain.cageClash.shared.count.any",
                               "同一%1$@的另一个笼子 %2$lld 格总和 %3$lld，%4$lld 组凑法都有 %5$lld。所以这个笼子 %6$lld 格总和 %7$lld 不能带 %5$lld，这 %8$lld 格划掉 %9$@。",
                               .str(kind), .int(o.cellCount), .int(o.total), .int(o.allowed.count), .int(d),
                               .int(c.cellCount), .int(c.total), .int(k), .str(list))
        }
        let unit: String = explainHouseName(clash.unit)
        if clash.dropped.count == 1, let only = clash.dropped.first, only.nonzeroBitCount <= 5 {
            return L10n.string("explain.cageClash.general",
                               "这个笼子 %1$lld 格总和 %2$lld，如果是 %3$@，同在%4$@的另一个笼子 %5$lld 格总和 %6$lld 就凑不出来，所以不能是 %3$@，标红的 %7$lld 个候选划掉。",
                               .int(c.cellCount), .int(c.total), .str(explainCombo(only)), .str(unit), .int(o.cellCount),
                               .int(o.total), .int(m))
        }
        return L10n.string("explain.cageClash.counted",
                           "这个笼子 %1$lld 格总和 %2$lld，有 %3$lld 组会让同在%4$@的另一个笼子 %5$lld 格总和 %6$lld 凑不出来，标红的 %7$lld 个候选划掉。",
                           .int(c.cellCount), .int(c.total), .int(clash.dropped.count), .str(unit), .int(o.cellCount),
                           .int(o.total), .int(m))
    }
}

// MARK: - Lessons (teach E4b, PLAN-e4 §7.5, §8.1). Titles and card texts live in `LessonCopy`.

extension S {
    static var lessonPrev: String { L10n.string("lesson.prev", "上一张") }
    static var lessonNext: String { L10n.string("lesson.next", "下一张") }
    static var lessonClose: String { S.explainClose }
    /// Chip in the explain title row that opens the lesson sheet (「教学 ›」).
    static var explainLessonChip: String { L10n.string("explain.lessonChip", "教学 ›") }
    static var lessonFigure: String { L10n.string("lesson.figure", "图示") }

    /// Visible card counter "2/4".
    static func lessonCounter(_ card: Int, of count: Int) -> String {
        return String(card) + "/" + String(count)
    }

    /// Spoken card counter "第 2 张，共 4 张".
    static func lessonCounterSpoken(_ card: Int, of count: Int) -> String {
        return L10n.string("lesson.counter.spoken", "第 %1$lld 张，共 %2$lld 张", .int(card), .int(count))
    }

    /// Visible card count of a list row: "3 张".
    static func lessonCardCount(_ count: Int) -> String {
        return L10n.string("lesson.cardCount", "%lld 张", .int(count))
    }

    /// List row: "区块，3 张卡片".
    static func lessonRowLabel(_ title: String, cards count: Int) -> String {
        return L10n.string("lesson.row.a11y", "%1$@，%2$lld 张卡片", .str(title), .int(count))
    }

    /// Spoken label of the explain chip: "打开教学：排除".
    static func explainLessonLabel(_ technique: String) -> String {
        return L10n.string("explain.lessonChip.a11y", "打开教学：%@", .str(technique))
    }

    /// Figure value: the stage shown, "2/3".
    static func lessonFigureStage(_ stage: Int, of count: Int) -> String {
        return String(stage) + "/" + String(count)
    }
}

// MARK: - Mini board and practice boards (teach E4c, PLAN-e4 §7.4, §9.3; KT 2026-12-03 Q2, Q3)

extension S {
    /// Status line of the 4 x 4 board when nothing is wrong and it is not full.
    static var miniStart: String { L10n.string("mini.start", "点一个空格，再点数字。") }
    static var miniSolved: String { L10n.string("mini.solved", "填好了。") }
    /// Reset key of the mini board and of the practice boards.
    static var miniReset: String { L10n.string("mini.reset", "重来") }

    /// 「同一行有两个 3。」 / 「同一列…」 / 「同一宫…」.
    static func miniConflict(house: House, digit: UInt8) -> String {
        let d: Int = Int(digit)
        switch house {
        case .row:
            return L10n.string("mini.conflict.row", "同一行有两个 %lld。", .int(d))
        case .column:
            return L10n.string("mini.conflict.column", "同一列有两个 %lld。", .int(d))
        case .box:
            return L10n.string("mini.conflict.box", "同一宫有两个 %lld。", .int(d))
        }
    }

    /// 「第 1 行第 2 列，空」 / 「…，3」 / 「…，3，重复」 (row and column 1-based).
    static func miniCellLabel(row: Int, column: Int, value: UInt8, repeated: Bool) -> String {
        var parts: [String] = [L10n.string("mini.cell", "第 %1$lld 行第 %2$lld 列", .int(row), .int(column))]
        parts.append(value == 0 ? S.cellEmpty : String(value))
        if repeated && value != 0 {
            parts.append(L10n.string("mini.cell.repeated", "重复"))
        }
        return L10n.list(parts, .label)
    }

    /// Digit key of the mini board: 「填 3」.
    static func miniKeyLabel(_ digit: Int) -> String {
        return L10n.string("mini.key", "填 %lld", .int(digit))
    }

    /// Practice boards (KT, verbatim): start, wrong tap, partly found, done.
    static var practiceStart: String { L10n.string("practice.start", "点出要找的格子。") }
    static var practiceWrong: String { L10n.string("practice.wrong", "不是这一格。") }
    static var practiceDone: String { L10n.string("practice.done", "找到了。") }

    /// 「对了，还有 2 格。」
    static func practicePartial(_ remaining: Int) -> String {
        return L10n.string("practice.partial", "对了，还有 %lld 格。", .int(remaining))
    }

    /// 「第 5 行第 6 列，空」 / 「…，3」, plus 「，已找到」 on a found target.
    static func practiceCellLabel(_ cell: Int, value: UInt8, found: Bool) -> String {
        var parts: [String] = [explainCellName(cell, voice: ExplainVoice.spoken)]
        parts.append(value == 0 ? S.cellEmpty : String(value))
        if found {
            parts.append(L10n.string("practice.found", "已找到"))
        }
        return L10n.list(parts, .label)
    }
}

// MARK: - 数学 lesson figures (teach E5, COPY-E5-E6-FINAL §4.2)

extension S {
    /// Visible caption on the 4 x 4 drawings that stand for the 9 x 9 board.
    static var figureCaptionSmall: String { L10n.string("figure.caption.small", "小棋盘示意") }

    /// Visible tag on the flicking two-solution board of 至少 17 个数: 「第 1 个答案」.
    static func seventeenAnswer(_ n: Int) -> String {
        return L10n.string("lesson.seventeen.answer", "第 %lld 个答案", .int(n))
    }

    /// Spoken summary of a drawn figure (`LessonCardKind.figure`); nil for a name without one.
    static func figureSummary(_ name: String) -> String? {
        switch name {
        case "latin.square":
            return L10n.string("figure.latin.square.a11y", "4 行 4 列，每行、每列 1 到 4 各一次")
        case "latin.officers":
            return L10n.string("figure.latin.officers.a11y", "6 行 6 列的军官方阵")
        case "latin.pair3":
            return L10n.string("figure.latin.pair3.a11y", "两张小方阵叠在一起，每种搭配各出现一次")
        case "count.roll":
            return L10n.string("figure.count.roll.a11y", "6,670,903,752,021,072,936,960 种")
        case "count.scale":
            return L10n.string("figure.count.scale.a11y", "每人约 8000 亿种；宇宙年龄的约 1.5 万倍")
        case "count.ess":
            return L10n.string("figure.count.ess.a11y", "5,472,730,538 种")
        case "killer.chips":
            return L10n.string("figure.killer.chips.a11y", "2 格的和从 3 到 17，3 格的和从 6 到 24")
        case "killer.mirror":
            return L10n.string("figure.killer.mirror.a11y", "1 变 9，2 变 8")
        case "killer.odd":
            return L10n.string("figure.killer.odd.a11y", "1、3、5、7、9 是奇数")
        case "gauss.bars":
            return L10n.string("figure.gauss.bars.a11y", "1 到 9 相加等于 45")
        case "gauss.staircase":
            return L10n.string("figure.gauss.staircase.a11y", "两个阶梯拼成一个长方形")
        case "gauss.squares":
            return L10n.string("figure.gauss.squares.a11y", "1 到 9 的平方相加等于 285")
        case "cover.floor":
            return L10n.string("figure.cover.floor.a11y", "地板，每块地方正好铺一次")
        case "cover.matrix":
            return L10n.string("figure.cover.matrix.a11y", "64 种选法，64 条规则")
        case "cover.links":
            return L10n.string("figure.cover.links.a11y", "线摘下又挂回去")
        case "ip.switches":
            return L10n.string("figure.ip.switches.a11y", "一排开关，开或关")
        case "ip.equation":
            return L10n.string("figure.ip.equation.a11y", "有关的开关里正好开 1 个")
        case "ip.cage":
            return L10n.string("figure.ip.cage.a11y", "笼子里开着的数加起来等于笼子的和")
        case "sym.matrix":
            return L10n.string("figure.sym.matrix.a11y", "每行、每列只有一个 1 的方阵")
        case "sym.count":
            return L10n.string("figure.sym.count.a11y", "1,296 乘 1,296 乘 2，共 3,359,232 种")
        case "sym.compose":
            return L10n.string("figure.sym.compose.a11y", "两次变法连起来，还是一种变法")
        case "growth.bars":
            return L10n.string("figure.growth.bars.a11y", "格子和选法，越来越多")
        default:
            return nil
        }
    }
}

// MARK: - 换个样子 board (teach E5c, COPY-E5-E6-FINAL §4.4)

extension S {
    /// Visible key title: 「换行」 / 「换列」 / 「镜像」.
    static func symmetryKey(_ move: SymmetryMove) -> String {
        switch move {
        case .swapRows:
            return L10n.string("sym.swapRows", "换行")
        case .swapColumns:
            return L10n.string("sym.swapColumns", "换列")
        case .mirror:
            return L10n.string("sym.mirror", "镜像")
        }
    }

    /// Spoken key label: 「交换第 1、2 行」 / 「交换第 1、2 列」 / 「沿对角线翻过来」.
    static func symmetryKeyLabel(_ move: SymmetryMove) -> String {
        switch move {
        case .swapRows:
            return L10n.string("sym.swapRows.a11y", "交换第 1、2 行")
        case .swapColumns:
            return L10n.string("sym.swapColumns.a11y", "交换第 1、2 列")
        case .mirror:
            return L10n.string("sym.mirror.a11y", "沿对角线翻过来")
        }
    }

    /// Status line: 「点一个键，看看棋盘怎么变。」 at the start, 「变了样，还是一个数独。」 once the board differs.
    static var symmetryStart: String { L10n.string("sym.start", "点一个键，看看棋盘怎么变。") }
    static var symmetryChanged: String { L10n.string("sym.changed", "变了样，还是一个数独。") }
}

// MARK: - 笼子：凑数 explorer (teach E5b, COPY-E5-E6-FINAL §4.3)

extension S {
    /// Visible label of the cell-count row: 「格数」.
    static var comboCells: String { L10n.string("combo.cells", "格数") }

    /// Visible cell count: 「3 格」.
    static func comboCellsValue(_ cells: Int) -> String {
        return L10n.string("combo.cells.value", "%lld 格", .int(cells))
    }

    /// Spoken cell count: 「格数，3 格」.
    static func comboCellsSpoken(_ cells: Int) -> String {
        return L10n.string("combo.cells.a11y", "格数，%lld 格", .int(cells))
    }

    static var comboCellsMinus: String { L10n.string("combo.cells.minus.a11y", "少一格") }
    static var comboCellsPlus: String { L10n.string("combo.cells.plus.a11y", "多一格") }

    /// Visible label of the sum row: 「总和」 (the value is the plain number).
    static var comboSum: String { L10n.string("combo.sum", "总和") }

    /// Spoken sum: 「总和 10」.
    static func comboSumSpoken(_ sum: Int) -> String {
        return L10n.string("combo.sum.a11y", "总和 %lld", .int(sum))
    }

    static var comboSumMinus: String { L10n.string("combo.sum.minus.a11y", "总和减 1") }
    static var comboSumPlus: String { L10n.string("combo.sum.plus.a11y", "总和加 1") }

    /// Heading over the chips: 「4 组」; 「凑不出来。」 without any (unreachable: the sum is clamped).
    static func comboCount(_ count: Int) -> String {
        if count <= 0 {
            return L10n.string("combo.none", "凑不出来。")
        }
        return L10n.string("combo.count", "%lld 组", .int(count))
    }
}
