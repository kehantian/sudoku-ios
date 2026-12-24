import XCTest
import UIKit

/// Shared helpers for the screenshot UI tests.
enum UITestSupport {
    static let appearances: [String] = ["light", "dark"]
    static let defaultTimeout: TimeInterval = 15
    /// Pre-seeded progress (classic/easy 1-7 completed, killer/easy 1-2).
    static let progressArguments: [String] = ["-uitest-progress", "1"]
    /// Polish P4 (A8): classic/easy 1-140 completed, so the next level is `farLevel`, far down a phone's list.
    static let farProgressArguments: [String] = ["-uitest-progress", "far"]
    static let farLevel: Int = 141

    /// Seeded infinite stats/cursors plus an in-progress classic 中等 slot (PLAN-v2 §9.2).
    static let infiniteArguments: [String] = ["-uitest-infinite", "1"]
    /// A main-slot level save (classic 简单 12).
    static let saveArguments: [String] = ["-uitest-save", "1"]
    /// 错误提示 off.
    static let errorsOffArguments: [String] = ["-uitest-errors", "off"]
    /// zh-Hans texts of the restart confirmation (APP-14): the menu item and the dialog's destructive button share
    /// 「重新开始」; the cancel button; the empty-cell word of a cell's accessibility label (「第5行第2列，空」).
    static let restartTitle: String = "重新开始"
    static let cancelTitle: String = "取消"
    /// The restart dialog's title and message (zh-Hans), waited for before its buttons are resolved (review fixes).
    static let restartConfirmTitle: String = "重新开始这一局？"
    static let restartConfirmMessage: String = "已填的数字、笔记和用时都会清空，无法撤销。"
    static let cellEmptyWord: String = "空"
    /// 8 seeded history records, all before today (PLAN-tabbar §6.1).
    static let historyArguments: [String] = ["-uitest-history", "1"]
    /// Fixture games are persisted, so finishing one writes a real history record.
    static let recordArguments: [String] = ["-uitest-record", "1"]

    // MARK: Language (APP-7, PLAN-app7 D11, §8.2)

    /// Language every launch pins unless a test asks for another one (`launchApp(appearance:language:…)`): the
    /// texts below are the zh-Hans ones, independent of the simulator's own language (English on CI).
    static let defaultLanguage: String = "zh-Hans"
    /// A language the app does not ship (KT Q5): the app must show English. `test30_LanguageEnglish` runs its second
    /// launch under it.
    static let unsupportedLanguage: String = "nl-NL"
    /// `-uitest-lang-probe on` (APP-7 review fixes): the hidden language probe `uitest_lang_probe` on the 「游戏」 stack
    /// (`UITestLanguageProbe` in the app). Label: 「received=<first preferred language L10n got> shown=<language>」.
    static let languageProbeArguments: [String] = ["-uitest-lang-probe", "on"]
    static let languageProbeIdentifier: String = "uitest_lang_probe"

    /// The two fields of a language probe label (`"received=nl-NL shown=en"`), or nil for any other shape.
    static func languageProbeFields(_ label: String) -> (received: String, shown: String)? {
        let tokens: [String] = label.split(separator: " ").map { (token: Substring) -> String in String(token) }
        guard tokens.count == 2, tokens[0].hasPrefix("received="), tokens[1].hasPrefix("shown=") else {
            return nil
        }
        let received: String = String(tokens[0].dropFirst("received=".count))
        let shown: String = String(tokens[1].dropFirst("shown=".count))
        return (received: received, shown: shown)
    }

    /// True when `identifier` is the language of `unsupportedLanguage` as the app reports it ("nl-NL", also "nl_NL" or
    /// a bare "nl"): the language subtags must be equal. An English simulator that ignored the launch argument reports
    /// "en-US" / "en" and fails.
    static func isUnsupportedLanguage(_ identifier: String) -> Bool {
        return languageSubtag(identifier) == languageSubtag(unsupportedLanguage)
    }

    /// The lowercased language subtag of an identifier: "nl" for "nl-NL", "nl_NL" and "nl"; "" for "".
    private static func languageSubtag(_ identifier: String) -> String {
        let normalized: String = identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        return String(normalized.prefix(while: { (character: Character) -> Bool in character != "-" }))
    }

    /// Polish P10 (A14): true where the launch at a large text size runs (`test32_LargeText`): `UITEST_LARGE_TEXT` in
    /// the runner environment (CI matrix `large_text`, exported by scripts/run-ui-tests.sh as
    /// `TEST_RUNNER_UITEST_LARGE_TEXT`).
    static var largeText: Bool {
        let raw: String = ProcessInfo.processInfo.environment["UITEST_LARGE_TEXT"] ?? ""
        return ["1", "true", "yes", "on"].contains(raw.lowercased())
    }

    /// The system's own launch argument for the text size: the third of the five accessibility sizes (body text 40 pt
    /// instead of 17). Unlike a modifier in the app it also reaches the navigation bar and the tab bar.
    static let largeTextArguments: [String] = ["-UIPreferredContentSizeCategoryName",
                                               "UICTContentSizeCategoryAccessibilityXL"]
    /// Height of the level header above which its three figures stand below each other; 72 pt side by side. It shows
    /// that the text size reached the app.
    static let stackedHeaderMinHeight: CGFloat = 120
    /// Height of the 「继续」 card above which the game line and the figures stand below its board; at most 200 pt with
    /// everything side by side (`HomeMetrics.heroHeight` on iPhone).
    static let stackedHomeCardMinHeight: CGFloat = 220

    /// `-AppleLanguages (<language>) -AppleLocale <locale>` for one launch.
    static func languageArguments(_ language: String) -> [String] {
        let locale: String
        switch language {
        case "zh-Hans":
            locale = "zh_CN"
        case "zh-Hant":
            locale = "zh_TW"
        case "en":
            locale = "en_US"
        case "de":
            locale = "de_DE"
        case "fr":
            locale = "fr_FR"
        default:
            locale = language.replacingOccurrences(of: "-", with: "_")
        }
        return ["-AppleLanguages", "(" + language + ")", "-AppleLocale", locale]
    }

    /// Languages whose extra launches run on this device: `UITEST_LANGS` in the runner environment (CI matrix
    /// `langs`, exported by scripts/run-ui-tests.sh as `TEST_RUNNER_UITEST_LANGS`), separated by spaces or commas.
    /// `en` and `zh-Hant`: test30, test31; the languages added since (`de`, `fr`): `LanguageScreenshotTests`.
    static var extraLanguages: [String] {
        let raw: String = ProcessInfo.processInfo.environment["UITEST_LANGS"] ?? ""
        let separators: CharacterSet = CharacterSet(charactersIn: " ,")
        return raw.components(separatedBy: separators).filter { (part: String) -> Bool in !part.isEmpty }
    }

    /// 「4 张」: the visible card count of a lesson row (`S.lessonCardCount`, zh-Hans).
    static func cardCountText(_ count: Int) -> String {
        return String(count) + " 张"
    }

    /// English counterparts of the zh-Hans texts below (`test30_LanguageEnglish`; catalog en values).
    enum English {
        /// `S.appTitle` (`app.title`): the home's large title.
        static let homeTitle: String = "Sudoku"
        static let tabPlayTitle: String = "Play"
        static let tabHistoryTitle: String = "History"
        static let tabLearnTitle: String = "Learn"
        static let tabMoreTitle: String = "More"
        /// The answer card of `killer-progress` (APP-19, `explain.goal`, copy KT Dec 9): "Row 4, column 7 should be 5.
        /// Here's why.".
        static let explainKillerGoal: String = "Row 4, column 7 should be 5"
        /// `explain.counter.spoken` "Step %1$lld of %2$lld" on its support card.
        static let explainKillerCounter: String = "Step 1 of 2"
        /// Its support card, the 24-cage with one cell left (`explain.cage.oneLeft`): "4-cell cage, sum 24, … placed: the
        /// last cell is 24 − 19 = 5.".
        static let explainKillerSentence: String = "24 − 19 = 5"
        /// `lesson.counter.spoken` "Card %1$lld of %2$lld".
        static let lessonFirstCard: String = "Card 1 of "
        /// `completion.title`.
        static let completedTitle: String = "Solved"
        /// `completion.stars` "%lld of 3 stars".
        static let starsSuffix: String = " of 3 stars"

        /// "4 cards" (`lesson.cardCount`, plural other).
        static func cardCountText(_ count: Int) -> String {
            return String(count) + (count == 1 ? " card" : " cards")
        }
    }

    /// Traditional Chinese (Taiwan, KT Q3: 列 = row, 行 = column) counterparts (`test31_LanguageTraditional`).
    enum Traditional {
        /// `S.appTitle` (`app.title`): the home's large title.
        static let homeTitle: String = "數獨"
        static let tabLearnTitle: String = "教學"
        /// The `classic-progress` mistake card names r5c2: 「第 5 列第 2 行填錯了，…」.
        static let explainMistakeCell: String = "第 5 列第 2 行"
        static let explainMistakeWord: String = "填錯了"
        /// Chapter 1 of `classic-progress` (APP-19): r2c2, 「第 2 列第 2 行：…」.
        static let explainClassicCell: String = "第 2 列第 2 行"
        static let lessonFirstCard: String = "第 1 張，"
    }

    /// `S.appTitle` (zh-Hans): the home's title. It names the home's navigation bar, which the tests wait on (APP-21
    /// F1a), and the back button of a screen pushed from the home.
    static let homeTitle: String = "数独"
    /// The title itself on iPhone (`RootTabTitleLabel` in the app); on iPad the system draws it, without an identifier.
    static let homeTitleIdentifier: String = "home_title"

    /// Tab titles, equal to `S.tabPlay`, `S.tabHistory`, `S.more` in the app (UI tests cannot import `S`).
    static let tabPlayTitle: String = "游戏"
    static let tabHistoryTitle: String = "记录"
    static let tabMoreTitle: String = "更多"
    /// `S.tabLearn` (teach E4a).
    static let tabLearnTitle: String = "教学"

    static func fixtureArguments(_ name: String) -> [String] {
        return ["-uitest-fixture", name]
    }

    /// `-uitest-idle-hint 3` (APP-18): the idle hint after 3 s of quiet (off in UI tests without it).
    static let idleHintArguments: [String] = ["-uitest-idle-hint", "3"]
    /// Wait for the capsule: the 3 s delay plus launch and trace time.
    static let idleHintTimeout: TimeInterval = 20
    /// The capsule on `classic-idle` (`S.idleHintTry(10)`): its next digit is r2c2.
    static let idleHintTryText: String = "试试第 2 行第 2 列"
    /// The capsule while the board has a wrong digit (`S.stillWrong`).
    static let idleHintStillWrong: String = "还有错误"

    /// `-uitest-explain open|<Technique raw value>` (teach E3): open explain mode after the fixture loads.
    static func explainArguments(_ value: String) -> [String] {
        return ["-uitest-explain", value]
    }

    /// Explain-mode texts the UI test asserts (equal to `S.explainCellName` / `S.explainCounterSpoken` /
    /// `S.techniqueName` / `S.explainGoal` in the app).
    /// The `classic-progress` fixture has one wrong digit, at r5c2; the mistake card names it.
    static let explainMistakeCell: String = "第 5 行第 2 列"
    /// Chapter 1 of `classic-progress` (APP-19): r2c2 = 7, one card 「第 2 行第 2 列：第 2 行已经有…，填 7。」.
    static let explainClassicCell: String = "第 2 行第 2 列"
    /// The start of that sentence; gone once ✓ opened the next digit.
    static let explainClassicCellLead: String = "第 2 行第 2 列："
    /// Technique titles (`S.techniqueName`): 唯余 and 排除.
    static let explainNakedTitle: String = "唯余"
    static let explainHiddenTitle: String = "排除"
    /// Title of the answer card (`S.explainNextDigit`, the ⏭ label).
    static let explainNextDigitTitle: String = "下一个数"
    /// Spoken counter of a step card ("第 1 步，共 n 步"): only the current digit's steps since APP-19.
    static let explainFirstStep: String = "第 1 步，"
    static let explainSecondStep: String = "第 2 步，"
    /// `killer-progress` (APP-19, PLAN-explain-flow-v2 §2.2, checked in the Python port and `ExplainChapterTests`): the
    /// answer card 「第 4 行第 7 列应填 5，来看为什么」 (copy KT Dec 9), two steps for that digit, the first being the 24-cage
    /// with one cell left 「这个笼子 4 格总和 24，已填 2、8、9，剩下 1 格就是 24 − 19 = 5。」.
    static let explainKillerGoal: String = "第 4 行第 7 列应填 5"
    /// Chapter 2's answer card, where ⏭ goes from chapter 1: 「第 8 行第 4 列应填 8，来看为什么」 (APP-19 re-review R2).
    static let explainKillerSecondGoal: String = "第 8 行第 4 列应填 8"
    static let explainKillerTotal: String = "共 2 步"
    static let explainKillerSentence: String = "24 − 19 = 5"
    /// r4c7 after ✓ (`S.cellLabel`: 「第4行第7列，5」; before it the label reads 「第4行第7列，空，笔记 …」).
    static let explainKillerFilledCell: String = "第4行第7列，5"

    /// 「教学」 (teach E4b): launch on the lesson list.
    static let learnArguments: [String] = ["-uitest-tab", "learn"]
    /// Fixture clocks run (`-uitest-clock run`, teach E4b), for the lesson-sheet pause check.
    static let clockRunArguments: [String] = ["-uitest-clock", "run"]
    /// Cards per lesson as the list rows say them (「区块，4 张卡片」). E4c: rules card 5 (mini board) and one practice
    /// card at the end of each technique lesson.
    /// Teach E5: the six 数学 lessons (COPY-E5-E6-FINAL §3.1); E5c: four more (§3.3); E5b: the two 杀手数独 lessons
    /// (§3.2), each ending on a practice card; E6: three more 杀手数独 lessons (§3.4: 5, 4 and 5 cards).
    static let lessonCardCounts: [String: Int] = ["rules": 5, "singles": 4, "locked": 4, "pairs": 5, "xwing": 4,
                                                  "sum45": 5, "cages": 5, "pair45": 5, "cageLock": 4, "cageClash": 5,
                                                  "latin": 5, "count": 4, "seventeen": 3, "coloring": 4,
                                                  "killerMath": 5, "gauss": 4, "exactCover": 5,
                                                  "integerProgram": 4, "symmetry": 4, "growth": 4]
    /// The lesson rows top to bottom (`LessonCatalog.lessons` order), so a test can scroll down through the list.
    /// Teach E5b: the 杀手数独 section lists between 技巧 and 数学.
    static let lessonOrder: [String] = ["rules", "singles", "locked", "pairs", "xwing", "sum45", "cages",
                                        "pair45", "cageLock", "cageClash", "latin", "count", "seventeen", "coloring", "killerMath", "gauss",
                                        "exactCover", "integerProgram", "symmetry", "growth"]
    /// 拉丁方与 36 军官 (teach E5): card 1 is a drawn figure (two key frames, "2/2"), card 2 the 4 x 4 board without
    /// boxes (`LatinExercise.latin4`, pinned by `LatinExerciseTests.testLatin4IsUniqueWithoutBoxes`): cell 0 = r1c1
    /// is empty; 2 repeats the given r1c2 in row 1 (「同一行有两个 2。」); 1 is its digit in the solution.
    static let mathLesson: String = "latin"
    static let drawnFigureFinal: String = "2/2"
    static let latinEmptyCell: Int = 0
    static let latinConflictDigit: Int = 2
    static let latinRightDigit: Int = 1
    /// `S.miniConflict(house: .row(0), digit: 2)`.
    static let latinConflictText: String = "同一行有两个 2。"
    /// 换个样子 (teach E5c): card 1 is the 4 x 4 board `SymmetryExercise.sym4` (1 2 3 4 / 3 4 1 2 / 2 1 4 3 /
    /// 4 3 2 1). 「换行」 swaps rows 1 and 2 → r1c1 = 3; then 「镜像」 (transpose) → r1c2 = 1; 「重来」 → r1c1 = 1
    /// (pinned by `SymmetryExerciseTests.testMovesAndReset`).
    static let symmetryLesson: String = "symmetry"
    static let symmetryStartText: String = "点一个键，看看棋盘怎么变。"
    static let symmetryChangedText: String = "变了样，还是一个数独。"
    static let symmetryStartCell0: String = "第 1 行第 1 列，1"
    static let symmetrySwappedCell0: String = "第 1 行第 1 列，3"
    static let symmetryMirroredCell1: String = "第 1 行第 2 列，1"
    /// 笼子：凑数 (teach E5b): card 1 is the combination explorer preset 2 cells / 3 (one chip 「12」); 格数 + → 3 cells,
    /// the sum re-clamped to 6 (「123」); 总和 + → 7 (「124」); 总和 − → 6 again, where 总和 − is disabled (the bottom of
    /// 6–24). Card 3 is the preset 2 cells / 10: the 4 chips FINAL's card 3 counts (「2 格凑 10 有 4 组」). Pinned by
    /// `CageExplorerTests.testStepsReclampAndLimits` and `testPresetsAndCounts`.
    static let cagesLesson: String = "cages"
    static let cageStartChip: String = "cage_combo_12"
    static let cageThreeCellChip: String = "cage_combo_123"
    static let cageRaisedChip: String = "cage_combo_124"
    static let cageThreeCellLabel: String = "格数，3 格"
    static let cageSumSevenLabel: String = "总和 7"
    static let cageTenChips: [String] = ["cage_combo_19", "cage_combo_28", "cage_combo_37", "cage_combo_46"]
    static let cageTenTotal: String = "4 组"
    /// 为什么总是 45 (teach E5b): the practice card (5) is the killer fixture's (`SamplePuzzles.killerFixture`) first
    /// ruleOf45 / innie step, step 31 of 158: box 2 minus the cages wholly inside it (13, 9, 15) leaves r2c6, the only
    /// such cell on that board (0-based row-major 14). `LessonPracticeTests.testKillerTargets` pins the same cell.
    static let sum45Lesson: String = "sum45"
    static let practiceSum45Targets: [Int] = [14]
    /// A cell that is not an answer there: r2c5, its left neighbour.
    static let practiceSum45Miss: Int = 13
    /// 两格的 45 (teach E6): the practice card (5) is the first 45 法则（两格） sum step of `SamplePuzzles.killerE6`
    /// (shipped killer 专家 84, explained with the explain-only techniques), step 32 of 176: box 3 minus its cages 9 and
    /// 20 leaves r2c8 and r3c8 (16 = 7+9), the only such pair on that board (0-based 16, 25).
    /// `LessonPracticeTests.testKillerExtrasTargets` pins the same cells.
    static let pair45Lesson: String = "pair45"
    static let practicePair45Targets: [Int] = [16, 25]
    /// A cell that is not an answer there: r2c7, the left neighbour of r2c8.
    static let practicePair45Miss: Int = 15
    /// Spoken card counters (`S.lessonCounterSpoken`: 「第 2 张，共 4 张」).
    static let lessonFirstCard: String = "第 1 张，"
    static let lessonSecondCard: String = "第 2 张，"
    static let lessonThirdCard: String = "第 3 张，"
    static let lessonFourthCard: String = "第 4 张，"
    static let lessonFifthCard: String = "第 5 张，"

    /// Where in the frame of 「分享」 the lost taps of `test20` went: (342.0, 130.7) in (337.0, 125.8, 49, 49). Outside
    /// the circle (`checkShareCorner`).
    static let shareCorner: CGVector = CGVector(dx: 0.1, dy: 0.1)
    /// `-uitest-motion 1` (teach E4c): lesson figures animate (time path) in UI-test mode.
    static let motionArguments: [String] = ["-uitest-motion", "1"]
    /// Victory screen (APP-8): the `completion_time` label of a time record (first clear, or an earlier best
    /// beaten) contains 「新纪录」 (`S.newRecord`); `completion_stars` reads 「3 颗星中的 n 颗」 (`S.starsSpoken`).
    static let recordWord: String = "新纪录"
    static let threeStarsLabel: String = "3 颗星中的 3 颗"
    /// `classic-almost` uses one hint: a two-star finish (drawn ★★☆ since Y3c, earned first).
    static let twoStarsLabel: String = "3 颗星中的 2 颗"
    /// `killer-almost` (killer 简单 level 2, 402 s; seeded best 689 s with `-uitest-progress 1`): the one empty cell
    /// r9c9 and its solution digit (the last digit of `SamplePuzzles.killerSolution`).
    static let killerAlmostCell: String = "cell_9_9"
    static let killerAlmostDigit: String = "pad_9"
    /// The UI-test victory probe (`-uitest-motion 1` only, `VictoryProbeLabel` in the app; `VictoryProbeRecord`).
    static let victoryProbe: String = "uitest_victory_probe"
    /// Beside it: how many taps on 「分享」 reached the victory screen, how many had a card, and how many taps the skip
    /// layer took (`waitForSharePage`).
    static let shareProbe: String = "uitest_share_probe"
    /// And the touches the app's window got since the victory screen came, however little they did (`TouchRecord` in the
    /// app): `screens=1 touches=1 last=ended after 62ms at 361.5,150.3 on _UIHostingView`.
    static let touchProbe: String = "uitest_touch_probe"
    /// Part of the probe label once the settled stage (15) follows an earlier one: `stages=…,15 skip=…`.
    static let victoryProbeSettledMarker: String = ",15 skip="
    /// The board must not move when the victory overlay appears (APP-8 review fixes): frame tolerance in points.
    static let victoryBoardSlack: Double = 0.5
    /// Share page seam check (`checkShareSeam`): limits on colour differences, the largest difference of one sRGB
    /// channel (0...1). They are estimated from the nine mesh colours of each mode, not measured: they may need tuning
    /// after the first macOS run. A failure prints the measured value next to its limit.
    /// Across a corner of the preview (1.5 pt inside, 2 pt outside): at most this, or the card's own frame shows.
    static let shareCornerMaxStep: Double = 0.03
    /// Largest minus smallest channel of the page beside the panel: at least this, or the page has no mode tint.
    static let sharePageMinTint: Double = 0.06
    /// Between 2 pt and 20 pt left of the panel: at most this, or the panel casts a shadow. Only the light page can
    /// tell: on the dark mesh a black shadow stays below the limit.
    static let shareShadowMaxStep: Double = 0.04
    /// Between 3 pt inside and 3 pt outside the panel's left edge: at least this, or the `share_card` frame is not the
    /// panel's (and the other checks looked at the wrong points).
    static let sharePanelMinStep: Double = 0.03

    /// `checkDimmed` (polish P1, A1). A disabled key draws its content at 35 % (`Theme.disabledKeyContentOpacity`),
    /// so its ink is about 0.35 of an enabled key's. At most this share of the enabled ink:
    static let dimmedMaxInkRatio: Double = 0.6
    /// The enabled key must show its content at least this strongly (otherwise the reading is not of a key).
    static let enabledMinInk: Double = 0.25
    /// The dimmed content is still there.
    static let dimmedMinInk: Double = 0.04
    /// Smallest contrast of white against the fill of a prominent button, measured on the screen (A2). The colour
    /// itself is 4.55:1 (`ControlStyleTests`); the glass lightens it a little.
    static let prominentFillMinContrast: Double = 4.0

    /// The part of a key's frame that `checkDimmed` reads: inset by 18 % of the shorter side, clear of the glass rim
    /// and the rounded corners.
    static func keyInterior(_ frame: CGRect) -> CGRect {
        let inset: CGFloat = min(frame.width, frame.height) * 0.18
        return frame.insetBy(dx: inset, dy: inset)
    }

    /// Final key frame of the 数独是什么 card 1 figure (two stages: givens → solved), `S.lessonFigureStage`.
    static let rulesFigureFinal: String = "2/2"
    /// With `-uitest-motion 1` the figure's value also counts the plays that ran to the end (`FigurePlayer` probe,
    /// e4c review fix 3): "2/2 #1" after the first play, "2/2 #2" after a replay.
    static func rulesFigurePlayed(_ plays: Int) -> String {
        return rulesFigureFinal + " #" + String(plays)
    }
    /// Mini board (`LatinExercise.rules4`, pinned by `LatinExerciseTests.testRules4IsUnique`): cell 0 = r1c1 is empty;
    /// 2 repeats the given 2 at r1c2 (row first: 「同一行有两个 2。」); 1 is its digit in the solution.
    static let miniEmptyCell: Int = 0
    static let miniConflictDigit: Int = 2
    static let miniRightDigit: Int = 1
    /// `S.miniCellLabel` of `miniEmptyCell` (r1c1) holding `miniRightDigit`, and empty again after 「重来」.
    static let miniCellRightLabel: String = "第 1 行第 1 列，1"
    static let miniCellEmptyLabel: String = "第 1 行第 1 列，空"
    /// Part of the mini board's conflict status (`S.miniConflict`).
    static let miniConflictWord: String = "两个"
    /// `S.miniStart`.
    static let miniStartText: String = "点一个空格，再点数字。"
    /// Practice statuses (`S.practiceStart`, `S.practiceWrong`, `S.practicePartial` prefix, `S.practiceDone`).
    static let practiceStartText: String = "点出要找的格子。"
    static let practiceWrongText: String = "不是这一格。"
    static let practicePartialPrefix: String = "对了，还有 "
    static let practiceDoneText: String = "找到了。"
    /// X翼 practice (g6 X-wing step 23/62: 1 in rows 3, 4 only in columns 6, 9): r5c6, r5c9, r8c6 lose 1, as 0-based
    /// row-major cell indices. `LessonPracticeTests.testTargetsOfTheFourFixtures` pins the same cells in Core.
    static let practiceXWingTargets: [Int] = [41, 44, 68]
    /// A cell that is not a target there: r3c6, a corner of the X-wing.
    static let practiceXWingMiss: Int = 23

    /// Hidden clock probes, built only with `-uitest-clock run` (teach E4b-fix, PLAN-e4b-fix §2.3): on the game screen
    /// and inside the lesson sheet. Label: 「<running|paused> base=<ms> elapsed=<ms>」.
    static let clockProbeIdentifier: String = "uitest_clock_probe"
    static let clockProbeSheetIdentifier: String = "uitest_clock_probe_sheet"
    /// Label prefixes of the probe's two states.
    static let probeRunning: String = "running "
    static let probePaused: String = "paused "

    /// `-uitest-animations on` (APP-11, PLAN-app11 §2.6): UIView animations stay on in UI-test mode, so the push and
    /// pop transitions really run, and with them the zooms of polish P11 (`ZoomMotion` in the app). `test18_TabBarPop`,
    /// `test33_HomeCardZoom` and the pushed launch of `test24_HomeLayoutProbe` use it; every other test keeps
    /// animations off, so its screenshots see no transition.
    static let animationsOnArguments: [String] = ["-uitest-animations", "on"]
    /// `-uitest-nav-probe on` (APP-11): hidden pop probes on the 「游戏」 and 「教学」 stack roots (`NavPopProbe` in the
    /// app). Label: 「n=<pops> h=<usable root height> empty=<ms> ev=<ms>:<h>,…」, times in ms since 1970.
    static let navProbeArguments: [String] = ["-uitest-nav-probe", "on"]
    static let navProbePlayIdentifier: String = "uitest_nav_probe_play"
    static let navProbeLearnIdentifier: String = "uitest_nav_probe_learn"
    /// Budget from "the stack path became empty" to "the root's usable height has settled at its bar-visible value",
    /// both measured in the app (PLAN-app11 §2.6, R4). Starting budget 0.4 s; raise it only on measured CI lag, never
    /// to anything near `defaultTimeout`. The reported bug was a 1-2 s late tab bar.
    static let popSettleBudgetMilliseconds: Int = 400
    /// Slack (points) when comparing probe heights (they are printed with one decimal).
    static let probeHeightSlack: Double = 0.5

    /// `-uitest-home-probe on` (Y3c plan §1.4): the hidden home layout probe `uitest_home_probe` on `HomeView`
    /// (`HomeProbeLabel` in the app; parsed by `HomeProbeRecord`).
    static let homeProbeArguments: [String] = ["-uitest-home-probe", "on"]
    static let homeProbeIdentifier: String = "uitest_home_probe"
    /// `-uitest-home-title hidden` (Y3c): the home without its navigation bar (pre-F1a chrome), so the title-bar
    /// allowance is measured directly. The home then has no title to wait on: wait for `difficulty_easy`.
    static let homeTitleHiddenArguments: [String] = ["-uitest-home-title", "hidden"]
    /// How far a measured title-bar delta (`hidden.h − shown.h`) may be from the expected value (`shown.ta` = 54 on
    /// compact width; `measuredRegularTitleBarDelta` = 42 on regular width), in points.
    static let homeAllowanceTolerance: Double = 8
    /// Compact-width allowance in use (`HomeMetrics.compactTitleBarAllowance`): the bar row, with the large title in
    /// it. A title in a row of its own (106) would push the whole home down by 52 pt again.
    static let compactTitleBarAllowance: Double = 54
    /// Regular-width allowance in use (`HomeMetrics.regularTitleBarAllowance`): KT design choice (Dec 9 15:46, Y3d)
    /// that restores the pre-Y3c iPad portrait hero, not the measured bar delta.
    static let regularTitleBarAllowance: Double = 96
    /// Physically measured iPad title-bar delta (`hidden.h − shown.h`), from CI run 48239935711 (portrait
    /// 1260 − 1218 = 42, landscape 916 − 874 = 42).
    static let measuredRegularTitleBarDelta: Double = 42
    /// Every frame change after a commit must land within this budget (= `HomeLayoutLatch.maxHoldSeconds`, 1.5 s, in
    /// ms): the cap can then never adopt a transient (invariant A2).
    static let homeSettleBudgetMs: Int = 1500
    /// Slack (points) when comparing home probe heights and edges (printed with one decimal).
    static let homeLayoutSlack: Double = 0.5
    /// Vertical balance of the home in portrait (`checkHomeBalance`): the clear height between the title bar and the
    /// cards is at most this share of the clear height between the cards and the tab bar (iPad: the screen's edge).
    /// The layout gives 0.24 to 0.48 on the CI devices; it gave 1 on the iPhone 17 and 17e and 0.87 on iPad.
    static let homeMaxSpaceAbove: CGFloat = 0.6
    /// iPhone: how far the middle of the cards may lie below and above the middle of the screen, in points. The layout
    /// gives 2 pt below (iPhone 17) to 19 pt above (Pro Max); it gave up to 43 pt below.
    static let homeMaxBelowMiddle: CGFloat = 8
    static let homeMaxAboveMiddle: CGFloat = 24
    /// iPhone: how far the middle of the glyphs of a root tab's title lies below the status bar (`readRootTitle`), in
    /// points. The system puts a title in the bar row at 22.7; KT wanted it "a little lower" (「"数独"需要在略微往下一点」),
    /// taken as 10 to 18 pt. `RootTabTitle.drop` (12) gives 34.7.
    static let rootTitleMiddle: ClosedRange<CGFloat> = 32.7...40.7
    /// The glyphs of those titles are 30 pt high at the default text size; less means that they are cut off.
    static let rootTitleMinHeight: CGFloat = 28
    /// The largest change of the bar row between a list at its top and the scrolled list (`ScreenPixels.change`). With
    /// only the system's edge effect it was 0.18 in 「记录」 on the iPhone 17.
    static let rootTitleMaxChange: Double = 0.05
    /// The least clear height between the glyphs of 「数独」 and the hero. The layout gives 17.7 pt (17e) to 27.3 pt (Pro Max).
    static let homeTitleMinGap: CGFloat = 16

    /// A short device name for log lines ("iPhone-17e"): the simulator's name without spaces.
    @MainActor
    static var deviceSlug: String {
        return UIDevice.current.name.replacingOccurrences(of: " ", with: "-")
    }

    /// The text after `key=` in a probe label (`probeToken("n=1 h=712.0", "h")` = "712.0"); nil if missing.
    static func probeToken(_ label: String, _ key: String) -> String? {
        let prefix: String = key + "="
        for part in label.split(separator: " ") {
            let word: String = String(part)
            if word.hasPrefix(prefix) {
                return String(word.dropFirst(prefix.count))
            }
        }
        return nil
    }

    /// The `ev=` list of a nav probe label as (time in ms, height) pairs, oldest first; entries that do not parse are
    /// skipped.
    static func navProbeEvents(_ label: String) -> [(time: Int, height: Double)] {
        guard let list = probeToken(label, "ev"), !list.isEmpty else { return [] }
        var result: [(time: Int, height: Double)] = []
        for entry in list.split(separator: ",") {
            let pair: [Substring] = entry.split(separator: ":")
            guard pair.count == 2, let time = Int(String(pair[0])), let height = Double(String(pair[1])) else {
                continue
            }
            result.append((time: time, height: height))
        }
        return result
    }

    /// Wall time in ms since 1970 (the probe's clock: the simulator app and the runner share the host clock).
    static func nowMilliseconds() -> Int {
        return Int((Date().timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// The integer after `key=` in a clock probe label (`probeField("paused base=12 elapsed=12", "base")` = 12);
    /// nil if the field is missing or not an integer.
    static func probeField(_ label: String, _ key: String) -> Int? {
        let prefix: String = key + "="
        for part in label.split(separator: " ") {
            let word: String = String(part)
            if word.hasPrefix(prefix) {
                return Int(String(word.dropFirst(prefix.count)))
            }
        }
        return nil
    }

    /// Seconds of a 「mm:ss」 or 「h:mm:ss」 timer label; nil if it is not one.
    static func timerSeconds(_ text: String) -> Int? {
        let parts: [Substring] = text.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var total: Int = 0
        for part in parts {
            guard let value = Int(part.trimmingCharacters(in: CharacterSet.whitespaces)) else { return nil }
            total = total * 60 + value
        }
        return total
    }

    /// Returns the PNG rotated to upright landscape when the device is in landscape but the pixels are
    /// still portrait (taller than wide); nil when no rotation is needed or anything fails.
    /// Observed with `.landscapeLeft`: the top of the UI sits on the right edge of the portrait PNG,
    /// so the image is turned 90 degrees counter-clockwise (right edge -> top); `.landscapeRight` the other way.
    @MainActor
    static func uprightPNG(_ data: Data, orientation: UIDeviceOrientation) -> Data? {
        let clockwise: Bool
        switch orientation {
        case .landscapeLeft:
            clockwise = false
        case .landscapeRight:
            clockwise = true
        default:
            return nil
        }
        guard let image = UIImage(data: data), let cg = image.cgImage else { return nil }
        let pixelWidth = CGFloat(cg.width)
        let pixelHeight = CGFloat(cg.height)
        guard pixelHeight > pixelWidth else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let target = CGSize(width: pixelHeight, height: pixelWidth)
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let rotated: UIImage = renderer.image { rendererContext in
            let context: CGContext = rendererContext.cgContext
            context.translateBy(x: target.width / 2, y: target.height / 2)
            // UIKit coordinates (y down): a negative angle turns the drawing counter-clockwise on screen.
            context.rotate(by: clockwise ? CGFloat.pi / 2 : -CGFloat.pi / 2)
            let source = UIImage(cgImage: cg, scale: 1, orientation: .up)
            source.draw(in: CGRect(x: -pixelWidth / 2, y: -pixelHeight / 2, width: pixelWidth, height: pixelHeight))
        }
        return rotated.pngData()
    }
}

/// One `<ms>:<h>` entry of a nav probe's `ev=` list.
struct NavProbeEvent: Equatable {
    let time: Int
    let height: Double
}

/// A nav probe label (`NavPopProbe` in the app), parsed strictly (fix-review M1): the nine fields
/// `n h empty push ph ap dis mv ev`, in this order, each well-formed (integers >= 0, heights with one decimal,
/// `ev` = comma-separated `<ms>:<h>` in time order). Anything else, including the pre-fix-review four-field label,
/// is rejected, so a missing or garbled probe can never let a timing check pass.
struct NavProbeRecord: Equatable {
    let pops: Int
    let height: Double
    let emptyAt: Int
    let pushAt: Int
    let popHeight: Double
    let appears: Int
    let disappears: Int
    let moves: Int
    let events: [NavProbeEvent]

    static let keys: [String] = ["n", "h", "empty", "push", "ph", "ap", "dis", "mv", "ev"]

    /// nil unless `label` has exactly the probe's shape.
    static func parse(_ label: String) -> NavProbeRecord? {
        let words: [String] = label.components(separatedBy: " ")
        guard words.count == keys.count else { return nil }
        var values: [String] = []
        for (index, word) in words.enumerated() {
            let prefix: String = keys[index] + "="
            guard word.hasPrefix(prefix) else { return nil }
            values.append(String(word.dropFirst(prefix.count)))
        }
        guard let pops = wholeNumber(values[0]), let height = points(values[1]), let emptyAt = wholeNumber(values[2]),
              let pushAt = wholeNumber(values[3]), let popHeight = points(values[4]), let appears = wholeNumber(values[5]),
              let disappears = wholeNumber(values[6]), let moves = wholeNumber(values[7]) else {
            return nil
        }
        var events: [NavProbeEvent] = []
        if !values[8].isEmpty {
            for entry in values[8].components(separatedBy: ",") {
                let pair: [String] = entry.components(separatedBy: ":")
                guard pair.count == 2, let time = wholeNumber(pair[0]), let h = points(pair[1]) else { return nil }
                if let previous = events.last, previous.time > time { return nil }
                events.append(NavProbeEvent(time: time, height: h))
            }
        }
        return NavProbeRecord(pops: pops, height: height, emptyAt: emptyAt, pushAt: pushAt, popHeight: popHeight,
                              appears: appears, disappears: disappears, moves: moves, events: events)
    }

    /// A non-negative decimal integer (digits only).
    private static func wholeNumber(_ text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ (c: Character) -> Bool in c.isASCII && c.isNumber }) else { return nil }
        return Int(text)
    }

    /// A non-negative height with exactly one decimal (`%.1f`), e.g. "712.0".
    private static func points(_ text: String) -> Double? {
        let halves: [String] = text.components(separatedBy: ".")
        guard halves.count == 2, wholeNumber(halves[0]) != nil, halves[1].count == 1, wholeNumber(halves[1]) != nil else {
            return nil
        }
        return Double(text)
    }

    /// Why this record does not show a timely pop to a bar-visible root, or nil if it does (fix-review M1). Requires:
    /// a pop recorded by the probe after the runner tapped Back (`emptyAt >= tappedAt`, after the last push); the
    /// probe's own height `h` and the last point of its timeline (the `ev` changes plus the pop sample `ph` at
    /// `emptyAt`) at the bar-visible height; the start of the final run of bar-height points within `budget` ms of
    /// `emptyAt`; and no height change above the bar height at or after `tappedAt` (no grow-then-shrink).
    /// `rootDrawsUnderBar` (「教学」): the root is a `List` that draws under the tab bar, its frame never changes and
    /// the bar is only its bottom inset. When the pop starts, the root is re-inserted for the transition while the
    /// path is still non-empty (bar hidden), so the probe reports the no-bar inset once, ~35 ms before the path
    /// empties and the bar returns. That sample is not a visible relayout (CI 47116911620 screen recording: the rows
    /// stay put, the bar is on screen 3 frames into the slide), so for such a root the grow-then-shrink check starts
    /// at `emptyAt` (the commit) instead of `tappedAt`. The settle budget and every other check are unchanged.
    func popProblem(barHeight bar: Double, tappedAt: Int, budget: Int, slack: Double,
                    rootDrawsUnderBar: Bool = false) -> String? {
        if pops < 1 { return "no pop recorded (n=0)" }
        if emptyAt < tappedAt { return "the last pop (\(emptyAt)) is older than the Back tap (\(tappedAt))" }
        if pushAt >= emptyAt { return "the last push (\(pushAt)) is not before the pop (\(emptyAt))" }
        if abs(height - bar) > slack { return "h=\(height) is not the bar height \(bar)" }
        var timeline: [NavProbeEvent] = []
        var sampleAdded = false
        for event in events {
            if !sampleAdded && event.time > emptyAt {
                timeline.append(NavProbeEvent(time: emptyAt, height: popHeight))
                sampleAdded = true
            }
            timeline.append(event)
        }
        if !sampleAdded {
            timeline.append(NavProbeEvent(time: emptyAt, height: popHeight))
        }
        guard let last = timeline.last, abs(last.height - bar) <= slack else {
            return "the last recorded height is not the bar height \(bar)"
        }
        var settledAt: Int? = nil
        for point in timeline {
            if abs(point.height - bar) <= slack {
                if settledAt == nil {
                    settledAt = point.time
                }
            } else {
                settledAt = nil
            }
        }
        guard let settled = settledAt else { return "the height never settled at the bar height \(bar)" }
        if settled - emptyAt > budget {
            return "the height settled \(settled - emptyAt) ms after the path became empty (budget \(budget) ms)"
        }
        let growFrom: Int = rootDrawsUnderBar ? emptyAt : tappedAt
        for event in events where event.time >= growFrom && event.height > bar + slack {
            return "the root grew to \(event.height) (no-bar height) after Back at \(event.time)"
        }
        return nil
    }
}

/// One `<kind><empty>:<ms>:<h>@<y>><vh>` entry of a home probe's `ev=` list (`HomeProbeTrace` in the app): kind `F`
/// (frame report), `N` (navigation), `S` (the quiet wait ended the hold) or `X` (the cap ended it); the path empty or
/// not; the wall time in ms; the frame (`0.0@0.0` = none) and the viewport height the page was laid out in for it.
struct HomeProbeEvent: Equatable {
    let kind: Character
    let empty: Bool
    let time: Int
    let height: Double
    let minY: Double
    let viewportHeight: Double

    /// True for an event that carries a frame (the launch navigation has none).
    var hasFrame: Bool {
        return height > 0
    }
}

/// A home probe label (`HomeProbe.label` in the app, Y3c plan §1.4), parsed strictly: the eleven fields
/// `w h y ta wide hero tile mini hold lat ev`, in this order, numbers with one decimal (`y` and the event edges may be
/// negative), flags `0` / `1`, `lat` = `<h>@<y>`, `ev` = comma-separated events in time order. Anything else is
/// rejected, so a missing or garbled probe can never let a check pass. The checkers return nil when the record is fine
/// and a description otherwise. UI tests cannot import app types: the constants live in `UITestSupport`.
struct HomeProbeRecord: Equatable {
    let width: Double
    let height: Double
    let minY: Double
    let allowance: Double
    let wide: Bool
    let hero: Double
    let tile: Double
    let mini: Double
    let holding: Bool
    let latchedHeight: Double
    let latchedMinY: Double
    let events: [HomeProbeEvent]

    static let keys: [String] = ["w", "h", "y", "ta", "wide", "hero", "tile", "mini", "hold", "lat", "ev"]
    static let kinds: [Character] = ["F", "N", "S", "X"]

    /// nil unless `label` has exactly the probe's shape.
    static func parse(_ label: String) -> HomeProbeRecord? {
        let words: [String] = label.components(separatedBy: " ")
        guard words.count == keys.count else { return nil }
        var values: [String] = []
        for (index, word) in words.enumerated() {
            let prefix: String = keys[index] + "="
            guard word.hasPrefix(prefix) else { return nil }
            values.append(String(word.dropFirst(prefix.count)))
        }
        guard let width = points(values[0]), let height = points(values[1]), let minY = signedPoints(values[2]),
              let allowance = points(values[3]), let wide = flag(values[4]), let hero = points(values[5]),
              let tile = points(values[6]), let mini = points(values[7]), let holding = flag(values[8]),
              let latched = frame(values[9]) else {
            return nil
        }
        var events: [HomeProbeEvent] = []
        if !values[10].isEmpty {
            for entry in values[10].components(separatedBy: ",") {
                guard let parsed = HomeProbeRecord.event(entry) else { return nil }
                if let previous = events.last, previous.time > parsed.time { return nil }
                events.append(parsed)
            }
        }
        return HomeProbeRecord(width: width, height: height, minY: minY, allowance: allowance, wide: wide, hero: hero,
                               tile: tile, mini: mini, holding: holding, latchedHeight: latched.height,
                               latchedMinY: latched.minY, events: events)
    }

    /// One `ev` entry, or nil.
    static func event(_ text: String) -> HomeProbeEvent? {
        let chars: [Character] = Array(text)
        guard chars.count > 2, kinds.contains(chars[0]), chars[1] == "0" || chars[1] == "1" else { return nil }
        let parts: [String] = String(chars.dropFirst(2)).components(separatedBy: ":")
        guard parts.count == 3, parts[0].isEmpty, let time = wholeNumber(parts[1]) else { return nil }
        let tail: [String] = parts[2].components(separatedBy: ">")
        guard tail.count == 2, let shown = frame(tail[0]), let viewportHeight = points(tail[1]) else { return nil }
        return HomeProbeEvent(kind: chars[0], empty: chars[1] == "1", time: time, height: shown.height,
                              minY: shown.minY, viewportHeight: viewportHeight)
    }

    /// `<h>@<y>`.
    private static func frame(_ text: String) -> (height: Double, minY: Double)? {
        let halves: [String] = text.components(separatedBy: "@")
        guard halves.count == 2, let height = points(halves[0]), let minY = signedPoints(halves[1]) else { return nil }
        return (height: height, minY: minY)
    }

    /// `0` or `1`.
    private static func flag(_ text: String) -> Bool? {
        if text == "0" { return false }
        if text == "1" { return true }
        return nil
    }

    /// A non-negative decimal integer (digits only).
    private static func wholeNumber(_ text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ (c: Character) -> Bool in c.isASCII && c.isNumber }) else { return nil }
        return Int(text)
    }

    /// A non-negative number with exactly one decimal (`%.1f`), e.g. "609.0".
    private static func points(_ text: String) -> Double? {
        let halves: [String] = text.components(separatedBy: ".")
        guard halves.count == 2, wholeNumber(halves[0]) != nil, halves[1].count == 1, wholeNumber(halves[1]) != nil else {
            return nil
        }
        return Double(text)
    }

    /// `points`, optionally with a leading minus (a top edge above the window's origin).
    private static func signedPoints(_ text: String) -> Double? {
        if text.hasPrefix("-") {
            guard let value = points(String(text.dropFirst())) else { return nil }
            return -value
        }
        return points(text)
    }

    /// Index of the last commit (`N` with an empty path), nil without one.
    private var lastCommit: Int? {
        return events.lastIndex { (e: HomeProbeEvent) -> Bool in e.kind == "N" && e.empty }
    }

    /// A1 (bug 2 on the real frame order): from the first push (`N0`) at or after `fromPush` (ms) to the end, every
    /// event with a frame laid the page out at `restHeight` (± `slack`): Home never relaid out through the push, a
    /// cancelled swipe, game → list or the pop. If the trace no longer reaches back to that push (only the newest events
    /// are kept) but starts after it, every event is checked.
    func layoutProblem(restHeight: Double, fromPush: Int, slack: Double) -> String? {
        var start: Int? = events.firstIndex { (e: HomeProbeEvent) -> Bool in
            e.kind == "N" && !e.empty && e.time >= fromPush
        }
        if start == nil, let first = events.first, first.time >= fromPush {
            start = 0
        }
        guard let begin = start else { return "no push (N0) recorded at or after \(fromPush)" }
        for e in events[begin...] where e.hasFrame && abs(e.viewportHeight - restHeight) > slack {
            return "the page was laid out at \(e.viewportHeight), not the rest height \(restHeight), at \(e.time) "
                + "(\(e.kind), frame \(e.height)@\(e.minY))"
        }
        return nil
    }

    /// The time (ms) from the last commit (`N1`) to the last frame report whose frame differs from the report before
    /// it (0 or negative: nothing changed after the commit); nil without a commit.
    var settleDelay: Int? {
        guard let commit = lastCommit else { return nil }
        var lastChange: Int? = nil
        var previous: HomeProbeEvent? = nil
        for e in events where e.kind == "F" {
            if let p = previous, abs(p.height - e.height) > 0.05 || abs(p.minY - e.minY) > 0.05 {
                lastChange = e.time
            }
            previous = e
        }
        guard let change = lastChange else { return 0 }
        return change - events[commit].time
    }

    /// A2 (N2 / B4-1 timing): the last frame change comes less than `budgetMs` after the last commit, so the cap can
    /// never adopt a transient.
    func settleProblem(budgetMs: Int) -> String? {
        guard let delay = settleDelay else { return "no commit (N1) recorded" }
        if delay >= budgetMs {
            return "the last frame change came \(delay) ms after the commit (budget \(budgetMs) ms)"
        }
        return nil
    }

    /// A3 (the max-chrome invariant behind R1 / B4-3): no frame report with an empty path at or after the last commit
    /// lies strictly inside the rest frame with less height (that would be a frame with MORE chrome than rest).
    func chromeProblem(restHeight: Double, restMinY: Double, slack: Double) -> String? {
        guard let commit = lastCommit else { return "no commit (N1) recorded" }
        let since: Int = events[commit].time
        for e in events where e.kind == "F" && e.empty && e.time >= since {
            if e.height < restHeight - slack && e.minY >= restMinY - slack
                && e.minY + e.height <= restMinY + restHeight + slack {
                return "a frame \(e.height)@\(e.minY) inside the rest frame \(restHeight)@\(restMinY) at \(e.time)"
            }
        }
        return nil
    }

    /// B (B5-2, B3-2, B4-3 on a real provisional pop): from the first commit (`N1`), the laid-out viewport height never
    /// increases (± `slack`): the page never grows back.
    func monotoneProblem(slack: Double) -> String? {
        guard let begin = events.firstIndex(where: { (e: HomeProbeEvent) -> Bool in e.kind == "N" && e.empty }) else {
            return "no commit (N1) recorded"
        }
        var previous: Double? = nil
        for e in events[begin...] where e.hasFrame {
            if let p = previous, e.viewportHeight > p + slack {
                return "the page grew from \(p) to \(e.viewportHeight) at \(e.time) (\(e.kind))"
            }
            previous = e.viewportHeight
        }
        return nil
    }
}

extension XCTestCase {
    /// Launches a fresh app instance in hermetic UI-test mode with the given appearance, pinned to `language`
    /// (APP-7, PLAN-app7 D11: zh-Hans unless a test asks for another one, whatever the simulator's language).
    @MainActor
    func launchApp(appearance: String, language: String = UITestSupport.defaultLanguage,
                   extraArguments: [String] = []) -> XCUIApplication {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .portrait
        }
        let app = XCUIApplication()
        var args: [String] = ["-uitest", "1", "-uitest-appearance", appearance]
        args.append(contentsOf: UITestSupport.languageArguments(language))
        args.append(contentsOf: extraArguments)
        app.launchArguments = args
        app.launch()
        return app
    }

    /// Any element with the given accessibility identifier.
    @MainActor
    func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Waits for an element and fails the test if it does not appear.
    @MainActor
    @discardableResult
    func waitFor(_ app: XCUIApplication, _ identifier: String,
                 timeout: TimeInterval = UITestSupport.defaultTimeout) -> XCUIElement {
        let el = element(app, identifier)
        let found = el.waitForExistence(timeout: timeout)
        XCTAssertTrue(found, "Element '\(identifier)' did not appear within \(timeout) s")
        return el
    }

    /// The home screen is showing: waits for the navigation bar titled `title` (APP-21 F1a; the app title in the launch
    /// language, `UITestSupport.homeTitle` is the zh-Hans one) or, failing that, a static text of that title inside a
    /// navigation bar. A pushed screen has a bar of its own title, so this is only found on the home.
    @MainActor
    @discardableResult
    func waitForHomeTitle(_ app: XCUIApplication, title: String = UITestSupport.homeTitle,
                          timeout: TimeInterval = UITestSupport.defaultTimeout) -> XCUIElement {
        let bar: XCUIElement = app.navigationBars[title].firstMatch
        if bar.waitForExistence(timeout: timeout) {
            return bar
        }
        let text: XCUIElement = app.navigationBars.staticTexts[title].firstMatch
        let found: Bool = text.waitForExistence(timeout: 2)
        XCTAssertTrue(found, "Home title '\(title)' (navigation bar) did not appear within \(timeout) s")
        return text
    }

    /// Waits until no element with the identifier exists any more; fails the test otherwise.
    @MainActor
    func waitForDisappearance(_ app: XCUIApplication, _ identifier: String,
                              timeout: TimeInterval = UITestSupport.defaultTimeout) {
        let el = element(app, identifier)
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, XCTWaiter.Result.completed,
                       "Element '\(identifier)' still exists after \(timeout) s")
    }

    /// Fills the last empty cell of an `*-almost` fixture and waits for the victory screen (CI fixes): taps `cell`,
    /// checks that the board selected it (the cell's selected trait, `CellView`) before the digit goes in, taps
    /// `digit` once, then waits for `completion_title`. A cell tap that did not select the cell (CI run 47307200644,
    /// test15 on the iPhone 17: the digit then had no cell and the victory screen never came) is repeated once;
    /// selecting is idempotent (`GameModel.select`), so a second tap changes nothing else. If the trait is still not
    /// seen, the digit goes in anyway and `completion_title` decides. The digit is never tapped twice: with the
    /// overlay up, a second tap would skip the victory sequence.
    @MainActor
    func completeFixture(_ app: XCUIApplication, cell: String, digit: String) {
        let target: XCUIElement = waitFor(app, cell)
        target.tap()
        if !waitForSelection(target, timeout: 3) {
            target.tap()
            _ = waitForSelection(target, timeout: 3)
        }
        tap(app, digit)
        waitFor(app, "completion_title")
    }

    /// True once the element reports the selected trait within `timeout`.
    @MainActor
    func waitForSelection(_ el: XCUIElement, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "selected == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == XCTWaiter.Result.completed
    }

    /// Waits for an element, then taps it.
    @MainActor
    func tap(_ app: XCUIApplication, _ identifier: String,
             timeout: TimeInterval = UITestSupport.defaultTimeout) {
        let el = waitFor(app, identifier, timeout: timeout)
        el.tap()
    }

    /// Taps the system back button of the top navigation bar (identifier `BackButton`, else the bar's first button).
    @MainActor
    func tapBack(_ app: XCUIApplication) {
        let first: XCUIElement = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: UITestSupport.defaultTimeout), "no navigation bar button")
        let back: XCUIElement = app.navigationBars.buttons["BackButton"]
        if back.exists && back.isHittable {
            back.tap()
        } else {
            first.tap()
        }
    }

    /// Opens the in-game ⋯ menu and taps one of its items: by identifier (3 s), else the button with `label`.
    @MainActor
    func openMenuItem(_ app: XCUIApplication, identifier: String, label: String) {
        tap(app, "game_menu")
        let item: XCUIElement = element(app, identifier)
        if item.waitForExistence(timeout: 3) && item.isHittable {
            item.tap()
            return
        }
        let byLabel: XCUIElement = buttonLabelled(app, label)
        let found: Bool = byLabel.waitForExistence(timeout: UITestSupport.defaultTimeout)
        XCTAssertTrue(found, "Menu item '\(identifier)' / '\(label)' did not appear")
        byLabel.tap()
    }

    /// The first button whose label is exactly `label` (no error if the closing menu still lists the same title).
    @MainActor
    func buttonLabelled(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        return app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Taps a root tab (PLAN-tabbar §6.1): the tab's identifier first (3 s), then the tab bar button with the
    /// title, then any button with the title. Only for root screens (the in-game ⋯ menu is also labelled 「更多」).
    @MainActor
    func tapTab(_ app: XCUIApplication, identifier: String, title: String) {
        let byIdentifier: XCUIElement = element(app, identifier)
        if byIdentifier.waitForExistence(timeout: 3) && byIdentifier.isHittable {
            byIdentifier.tap()
            return
        }
        let barButton: XCUIElement = app.tabBars.buttons[title]
        if barButton.waitForExistence(timeout: 3) && barButton.isHittable {
            barButton.tap()
            return
        }
        let anyButton: XCUIElement = app.buttons[title]
        let found: Bool = anyButton.waitForExistence(timeout: UITestSupport.defaultTimeout)
        XCTAssertTrue(found, "Tab '\(identifier)' / '\(title)' did not appear within \(UITestSupport.defaultTimeout) s")
        anyButton.tap()
    }

    /// Attaches a full-screen screenshot named "<appearance>-<name>" (kept always) and,
    /// when SCREENSHOT_DIR is set in the runner environment, also writes it as a PNG there.
    /// `landscape`: the orientation the device was put in; the simulator still returns the portrait
    /// framebuffer then, so the PNG is rotated upright first.
    @MainActor
    func snap(_ name: String, appearance: String, landscape: UIDeviceOrientation? = nil) {
        let fullName = "\(appearance)-\(name)"
        let screenshot = XCUIScreen.main.screenshot()
        let original: Data = screenshot.pngRepresentation
        var rotated: Data? = nil
        if let orientation = landscape {
            rotated = UITestSupport.uprightPNG(original, orientation: orientation)
        }
        let attachment: XCTAttachment
        if let upright = rotated {
            attachment = XCTAttachment(data: upright, uniformTypeIdentifier: "public.png")
        } else {
            attachment = XCTAttachment(screenshot: screenshot)
        }
        attachment.name = fullName
        attachment.lifetime = .keepAlways
        add(attachment)
        let png: Data = rotated ?? original

        let env = ProcessInfo.processInfo.environment
        if let dir = env["SCREENSHOT_DIR"], !dir.isEmpty {
            let dirURL = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let fileURL = dirURL.appendingPathComponent("\(fullName).png")
            try? png.write(to: fileURL, options: .atomic)
        }
    }

    /// The share page (improvement plan C, slice S2), from a settled victory screen: 「分享」 (`completion_share`) opens
    /// the sheet with the rendered card's panel (`share_card`) and its two buttons; snap; no seam around the panel
    /// (`checkShareSeam`); with `landscapeName` (iPad only) also a landscape snap of the open sheet; ✕ (`share_close`)
    /// → the victory screen again. The two buttons are only checked to exist: the system share sheet and Photos are
    /// never opened.
    @MainActor
    func snapShareCard(_ app: XCUIApplication, _ name: String, appearance: String, landscapeName: String? = nil) {
        tap(app, "completion_share")
        waitForSharePage(app)
        waitFor(app, "share_send")
        waitFor(app, "share_save")
        snap(name, appearance: appearance)
        checkShareSeam(app, appearance + "-" + name)
        if let landscape = landscapeName {
            snapLandscape(app, landscape, appearance: appearance, waitIdentifier: "share_card")
        }
        tap(app, "share_close")
        waitForDisappearance(app, "share_card")
        waitFor(app, "completion_back")
    }

    /// 「分享」 is a circle, but its element is a square, and all of it must take a tap: near a corner, where XCUITest put
    /// its own taps in the runs that `test20` lost (`UITestSupport.shareCorner`), the share page opens as well. Leaves
    /// the victory screen as it was.
    @MainActor
    func checkShareCorner(_ app: XCUIApplication) {
        waitFor(app, "completion_share").coordinate(withNormalizedOffset: UITestSupport.shareCorner).tap()
        waitForSharePage(app)
        tap(app, "share_close")
        waitForDisappearance(app, "share_card")
    }

    /// `waitFor(app, "share_card")` after a tap on 「分享」. A failure also tells how far the tap got: with the probes
    /// (`-uitest-motion 1`) `taps=0` = it never reached the button (`caught=1`: the skip layer took it), `pages=0` =
    /// there was no card, `pages=1` = the system did not show the sheet; `share_close` alone = the page is open without
    /// its card. With `taps=0` the touch probe says where it went: `touches=0` = it never came to the app's window; else
    /// where it landed, on which view, and whether the system `cancelled` it. `screens=2` = the victory screen was made
    /// anew, its counts with it, and has played all its stages again meanwhile (`stages=` cannot tell). Then it taps once
    /// more, only for the message: does the button answer to a second tap, or to none? The test fails either way.
    @MainActor
    func waitForSharePage(_ app: XCUIApplication, timeout: TimeInterval = UITestSupport.defaultTimeout) {
        if element(app, "share_card").waitForExistence(timeout: timeout) { return }
        let button: XCUIElement = element(app, "completion_share")
        let seen: String = probeText(app, UITestSupport.shareProbe) + " " + probeText(app, UITestSupport.touchProbe)
        let sequence: String = probeText(app, UITestSupport.victoryProbe)
        let place: String = button.exists ? "\(button.frame), hittable \(button.isHittable)" : "gone"
        let closeExists: Bool = element(app, "share_close").exists
        let picture: XCTAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "share-page-missing"
        picture.lifetime = .keepAlways
        add(picture)
        var second: String = "not possible"
        if button.exists && button.isHittable {
            button.tap()
            let opened: Bool = element(app, "share_card").waitForExistence(timeout: 5)
            second = "share_card \(opened), " + probeText(app, UITestSupport.shareProbe) + " "
                + probeText(app, UITestSupport.touchProbe)
        }
        XCTFail("Element 'share_card' did not appear within \(timeout) s after the tap on 'completion_share': " + seen
                + "; completion_share " + place + "; share_close exists: \(closeExists); " + sequence
                + "; a second tap: " + second)
    }

    /// The label of a UI-test probe, for a failure message.
    @MainActor
    private func probeText(_ app: XCUIApplication, _ identifier: String) -> String {
        let probe: XCUIElement = element(app, identifier)
        return probe.exists ? probe.label : "no " + identifier
    }

    /// The open share page (portrait) shows the card's panel directly on the page's own mesh. Read from a screenshot
    /// around the frame of `share_card`; the limits are `UITestSupport.shareCornerMaxStep` and the three after it.
    /// 1. No rectangular frame: at each corner, just inside the frame (outside the panel's rounded corner) and just
    ///    outside it are the same background.
    /// 2. The page is tinted: 12 pt left of the panel, a quarter of its height down, is not a grey.
    /// 3. No shadow: 2 pt and 20 pt left of the panel, at half its height, look alike.
    /// 4. The frame is the panel's: there is an edge between 3 pt inside and 3 pt outside its left side.
    @MainActor
    func checkShareSeam(_ app: XCUIApplication, _ what: String) {
        let card: CGRect = waitFor(app, "share_card").frame
        let png: Data = XCUIScreen.main.screenshot().pngRepresentation
        guard let pixels = ScreenPixels(png: png, screen: app.frame) else {
            XCTFail(what + ": the screenshot has no pixels")
            return
        }

        let corners: [(name: String, x: CGFloat, y: CGFloat, outX: CGFloat, outY: CGFloat)] = [
            (name: "top-left", x: card.minX, y: card.minY, outX: -1, outY: -1),
            (name: "top-right", x: card.maxX, y: card.minY, outX: 1, outY: -1),
            (name: "bottom-left", x: card.minX, y: card.maxY, outX: -1, outY: 1),
            (name: "bottom-right", x: card.maxX, y: card.maxY, outX: 1, outY: 1),
        ]
        for corner in corners {
            guard let inside = pixels.color(x: corner.x - 1.5 * corner.outX, y: corner.y - 1.5 * corner.outY),
                  let outside = pixels.color(x: corner.x + 2 * corner.outX, y: corner.y + 2 * corner.outY) else {
                XCTFail(what + ": the " + corner.name + " corner of share_card \(card) is not on the screen")
                return
            }
            XCTAssertLessThanOrEqual(inside.step(to: outside), UITestSupport.shareCornerMaxStep,
                                     what + ": a frame at the " + corner.name + " corner: \(inside) | \(outside)")
        }

        guard let page = pixels.color(x: card.minX - 12, y: card.minY + card.height / 4),
              let near = pixels.color(x: card.minX - 2, y: card.midY),
              let far = pixels.color(x: card.minX - 20, y: card.midY),
              let panel = pixels.color(x: card.minX + 3, y: card.midY),
              let beside = pixels.color(x: card.minX - 3, y: card.midY) else {
            XCTFail(what + ": the left side of share_card \(card) is not on the screen")
            return
        }
        XCTAssertGreaterThanOrEqual(page.tint, UITestSupport.sharePageMinTint,
                                    what + ": the page has no mode tint: \(page)")
        XCTAssertLessThanOrEqual(near.step(to: far), UITestSupport.shareShadowMaxStep,
                                 what + ": a shadow beside the panel: \(near) | \(far)")
        XCTAssertGreaterThanOrEqual(panel.step(to: beside), UITestSupport.sharePanelMinStep,
                                    what + ": the share_card frame \(card) is not the panel's: \(panel) | \(beside)")
    }

    /// Polish P1 (A1): the content of the disabled (or used-up) key `dimmed` is clearly fainter than that of the
    /// enabled key `peer` of the same row, and still visible. Both are read from one portrait screenshot
    /// (`keyInk`); the limits are `UITestSupport.dimmedMaxInkRatio` and the two after it.
    @MainActor
    func checkDimmed(_ app: XCUIApplication, _ dimmed: String, against peer: String, _ what: String) {
        var problem: String? = nil
        // A key may still be fading when its trait has already changed: look again a few times before failing.
        for attempt in 0..<4 {
            if attempt > 0 { pause(0.4) }
            guard let pixels = screenPixels(app) else {
                problem = "the screenshot has no pixels"
                continue
            }
            guard let reference = pixels.ink(in: UITestSupport.keyInterior(waitFor(app, peer).frame)) else {
                problem = peer + " is not on the screen"
                continue
            }
            problem = dimProblem(app, pixels, dimmed, enabledInk: reference, peer: peer)
            if problem == nil { return }
        }
        XCTFail(what + ": " + (problem ?? "not dimmed"))
    }

    /// `checkDimmed` against the ink the same key had while it was enabled (`keyInk`), for a key with no enabled
    /// peer on the screen (「雷」 and 「安全」 dim together).
    @MainActor
    func checkDimmed(_ app: XCUIApplication, _ dimmed: String, enabledInk: Double, _ what: String) {
        var problem: String? = nil
        for attempt in 0..<4 {
            if attempt > 0 { pause(0.4) }
            guard let pixels = screenPixels(app) else {
                problem = "the screenshot has no pixels"
                continue
            }
            problem = dimProblem(app, pixels, dimmed, enabledInk: enabledInk, peer: "itself when enabled")
            if problem == nil { return }
        }
        XCTFail(what + ": " + (problem ?? "not dimmed"))
    }

    /// How strongly the content (symbol, digit, label) of the key `identifier` stands out from its own surface in a
    /// fresh portrait screenshot: 0 = nothing drawn, about 1 = black on white (`ScreenPixels.ink`). Fails and returns
    /// 0 when it cannot be read.
    @MainActor
    func keyInk(_ app: XCUIApplication, _ identifier: String) -> Double {
        let frame: CGRect = waitFor(app, identifier).frame
        guard let pixels = screenPixels(app), let ink = pixels.ink(in: UITestSupport.keyInterior(frame)) else {
            XCTFail(identifier + " \(frame): no pixels to read")
            return 0
        }
        return ink
    }

    /// Polish P1 (A2): the fill of the prominent button `identifier` (the median colour of its interior, so its
    /// label does not count) has a WCAG contrast of at least `minimum` against white, the colour of its label.
    @MainActor
    func checkFillContrast(_ app: XCUIApplication, _ identifier: String, minimum: Double, _ what: String) {
        let frame: CGRect = waitFor(app, identifier).frame
        guard let pixels = screenPixels(app),
              let fill = pixels.median(in: UITestSupport.keyInterior(frame)) else {
            XCTFail(what + ": " + identifier + " \(frame): no pixels to read")
            return
        }
        let ratio: Double = fill.contrastWithWhite
        XCTAssertGreaterThanOrEqual(ratio, minimum, what + ": white on the fill \(fill) of " + identifier
                                    + " is only " + String(format: "%.2f", ratio) + ":1")
    }

    /// A fresh screenshot of the app's window, read at screen points (portrait only).
    @MainActor
    private func screenPixels(_ app: XCUIApplication) -> ScreenPixels? {
        return ScreenPixels(png: XCUIScreen.main.screenshot().pngRepresentation, screen: app.frame)
    }

    /// nil when `dimmed` is drawn fainter than `enabledInk` but still visible.
    @MainActor
    private func dimProblem(_ app: XCUIApplication, _ pixels: ScreenPixels, _ dimmed: String, enabledInk: Double,
                            peer: String) -> String? {
        let frame: CGRect = waitFor(app, dimmed).frame
        guard let ink = pixels.ink(in: UITestSupport.keyInterior(frame)) else {
            return dimmed + " \(frame) is not on the screen"
        }
        let numbers: String = String(format: "%.3f against %.3f", ink, enabledInk)
        if enabledInk < UITestSupport.enabledMinInk {
            return "the enabled key (" + peer + ") shows no content: " + numbers
        }
        if ink > enabledInk * UITestSupport.dimmedMaxInkRatio {
            return dimmed + " is as strong as " + peer + ": " + numbers
        }
        if ink < UITestSupport.dimmedMinInk {
            return dimmed + " shows no content at all: " + numbers
        }
        return nil
    }

    /// Lets the run loop turn for `seconds` (a fade that is still running).
    @MainActor
    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    /// True when the tests run on an iPad simulator.
    @MainActor
    var isPad: Bool {
        return UIDevice.current.userInterfaceIdiom == .pad
    }

    /// iPad only: rotates to landscape, waits until the element resolves again (the query waits for
    /// the app to idle after the rotation), snaps, and rotates back to portrait.
    @MainActor
    func snapLandscape(_ app: XCUIApplication, _ name: String, appearance: String, waitIdentifier: String) {
        XCUIDevice.shared.orientation = .landscapeLeft
        let el = waitFor(app, waitIdentifier)
        XCTAssertFalse(el.frame.isEmpty, "\(waitIdentifier) has no frame after rotation")
        snap(name, appearance: appearance, landscape: .landscapeLeft)
        XCUIDevice.shared.orientation = .portrait
        _ = waitFor(app, waitIdentifier).frame
    }

    /// `snapLandscape` for the home, whose title is the system navigation bar and has no identifier (APP-21 F1a).
    @MainActor
    func snapLandscapeHome(_ app: XCUIApplication, _ name: String, appearance: String) {
        XCUIDevice.shared.orientation = .landscapeLeft
        let title = waitForHomeTitle(app)
        XCTAssertFalse(title.frame.isEmpty, "home title has no frame after rotation")
        snap(name, appearance: appearance, landscape: .landscapeLeft)
        XCUIDevice.shared.orientation = .portrait
        _ = waitForHomeTitle(app).frame
    }

    /// 「更多」: the 「隐私政策」 and 「技术支持」 rows (`settings_privacy`, `settings_support`) must exist and be
    /// in view for the `13-more` shots. The form is lazy, so a row below the screen may not exist yet: while
    /// 技术支持 is missing, not hittable or (iPhone) under the floating tab bar, at most 2 slow drags near the left
    /// edge (clear of the segmented 外观 picker) scroll the form up. Nothing is tapped: the rows open the browser.
    @MainActor
    func revealSettingsLinks(_ app: XCUIApplication) {
        let support: XCUIElement = element(app, "settings_support")
        for _ in 0..<2 {
            if support.waitForExistence(timeout: 3) && support.isHittable
                && (isPad || support.frame.maxY <= tabBarTop(app) + 1) {
                break
            }
            let start: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.7))
            let end: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity.slow,
                        thenHoldForDuration: 0.1)
        }
        waitFor(app, "settings_privacy")
        waitFor(app, "settings_support")
        XCTAssertTrue(support.isHittable, "settings_support is not hittable")
    }

    /// Top edge of the tab bar: the tab bar element, else the 「记录」 tab button (see `tapTab`).
    @MainActor
    func tabBarTop(_ app: XCUIApplication) -> CGFloat {
        let bar: XCUIElement = app.tabBars.firstMatch
        if bar.exists {
            return bar.frame.minY
        }
        return element(app, "tab_history").frame.minY
    }
}

/// One sRGB colour of a screenshot, channels 0...1 (`ScreenPixels`).
struct ScreenColor: CustomStringConvertible {
    let red: Double
    let green: Double
    let blue: Double

    /// The largest difference of one channel.
    func step(to other: ScreenColor) -> Double {
        return max(abs(red - other.red), max(abs(green - other.green), abs(blue - other.blue)))
    }

    /// Largest minus smallest channel: 0 for a grey.
    var tint: Double {
        return max(red, max(green, blue)) - min(red, min(green, blue))
    }

    /// WCAG 2.x relative luminance.
    var luminance: Double {
        return 0.2126 * ScreenColor.linear(red) + 0.7152 * ScreenColor.linear(green)
            + 0.0722 * ScreenColor.linear(blue)
    }

    /// WCAG 2.x contrast ratio of white text on this colour (1...21).
    var contrastWithWhite: Double {
        return 1.05 / (luminance + 0.05)
    }

    private static func linear(_ channel: Double) -> Double {
        return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    var description: String {
        return String(format: "(%.3f, %.3f, %.3f)", red, green, blue)
    }
}

/// A portrait screenshot redrawn as sRGB RGBA8 (row 0 = top), read at screen points (the coordinates of element
/// frames).
struct ScreenPixels {
    private let width: Int
    private let height: Int
    private let bytes: [UInt8]
    private let origin: CGPoint
    /// Pixels per point.
    private let scale: CGFloat

    /// `screen`: the frame, in points, that the screenshot covers. nil if the PNG cannot be decoded or drawn.
    init?(png: Data, screen: CGRect) {
        guard screen.width > 0, let image = UIImage(data: png)?.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let columns: Int = image.width
        let rows: Int = image.height
        var buffer: [UInt8] = [UInt8](repeating: 0, count: columns * rows * 4)
        let drawn: Bool = buffer.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
                                          bytesPerRow: columns * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        if !drawn { return nil }
        width = columns
        height = rows
        bytes = buffer
        origin = screen.origin
        scale = CGFloat(columns) / screen.width
    }

    /// The pixel at a screen point; nil outside the screenshot.
    func color(x: CGFloat, y: CGFloat) -> ScreenColor? {
        let column: Int = Int(((x - origin.x) * scale).rounded(.down))
        let row: Int = Int(((y - origin.y) * scale).rounded(.down))
        guard column >= 0, column < width, row >= 0, row < height else { return nil }
        let o: Int = (row * width + column) * 4
        return ScreenColor(red: Double(bytes[o]) / 255, green: Double(bytes[o + 1]) / 255,
                           blue: Double(bytes[o + 2]) / 255)
    }

    /// The pixel columns and rows of a rectangle given in screen points; nil if no pixel of it is in the screenshot.
    private func pixelArea(of rect: CGRect) -> (columns: Range<Int>, rows: Range<Int>)? {
        let left: Int = max(0, Int(((rect.minX - origin.x) * scale).rounded(.up)))
        let right: Int = min(width, Int(((rect.maxX - origin.x) * scale).rounded(.down)))
        let top: Int = max(0, Int(((rect.minY - origin.y) * scale).rounded(.up)))
        let bottom: Int = min(height, Int(((rect.maxY - origin.y) * scale).rounded(.down)))
        guard left < right, top < bottom else { return nil }
        return (columns: left..<right, rows: top..<bottom)
    }

    /// Every pixel of a rectangle given in screen points, as RGB bytes; nil if no pixel of it is in the screenshot.
    private func samples(in rect: CGRect) -> [(r: UInt8, g: UInt8, b: UInt8)]? {
        guard let area = pixelArea(of: rect) else { return nil }
        var list: [(r: UInt8, g: UInt8, b: UInt8)] = []
        list.reserveCapacity(area.columns.count * area.rows.count)
        for row in area.rows {
            for column in area.columns {
                let o: Int = (row * width + column) * 4
                list.append((r: bytes[o], g: bytes[o + 1], b: bytes[o + 2]))
            }
        }
        return list
    }

    private static func median(_ values: [UInt8]) -> Double {
        let sorted: [UInt8] = values.sorted()
        return Double(sorted[sorted.count / 2]) / 255
    }

    /// The median colour (channel by channel) of a rectangle: the surface of a control whose content covers less
    /// than half of it.
    func median(in rect: CGRect) -> ScreenColor? {
        guard let list = samples(in: rect), !list.isEmpty else { return nil }
        return ScreenColor(red: ScreenPixels.median(list.map { $0.r }), green: ScreenPixels.median(list.map { $0.g }),
                           blue: ScreenPixels.median(list.map { $0.b }))
    }

    /// How strongly the content of a rectangle stands out from its surface: the step (largest channel difference,
    /// 0...1, in display values, so it is proportional to the content's opacity) from the median colour to the
    /// 99.5th-percentile pixel. The percentile ignores a few stray pixels (a glass highlight) but keeps a thin glyph.
    func ink(in rect: CGRect) -> Double? {
        guard let list = samples(in: rect), !list.isEmpty, let surface = median(in: rect) else { return nil }
        var steps: [Double] = []
        steps.reserveCapacity(list.count)
        for sample in list {
            let color: ScreenColor = ScreenColor(red: Double(sample.r) / 255, green: Double(sample.g) / 255,
                                                 blue: Double(sample.b) / 255)
            steps.append(surface.step(to: color))
        }
        return ScreenPixels.strongest(steps)
    }

    /// The 99.5th percentile of the steps of a rectangle's pixels.
    private static func strongest(_ steps: [Double]) -> Double {
        let sorted: [Double] = steps.sorted()
        return sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.995).rounded(.down)))]
    }

    /// How much a rectangle has changed since an `earlier` screenshot of the same screen: the step (as in `ink`) from
    /// each pixel to the same pixel there, at the 99.5th percentile. nil if the rectangle is not in both.
    func change(from earlier: ScreenPixels, in rect: CGRect) -> Double? {
        guard let now = samples(in: rect), let before = earlier.samples(in: rect), !now.isEmpty,
              now.count == before.count else { return nil }
        var steps: [Double] = []
        steps.reserveCapacity(now.count)
        for (a, b) in zip(now, before) {
            let step: Int = max(abs(Int(a.r) - Int(b.r)), max(abs(Int(a.g) - Int(b.g)), abs(Int(a.b) - Int(b.b))))
            steps.append(Double(step) / 255)
        }
        return ScreenPixels.strongest(steps)
    }

    /// The upper and the lower edge, in screen points, of what is drawn on the surface of a rectangle: its first and
    /// its last pixel row with a pixel more than `step` (largest channel difference, 0...1) from the median colour. nil
    /// if nothing is drawn there.
    func inkEdges(in rect: CGRect, step: Double) -> (top: CGFloat, bottom: CGFloat)? {
        guard let area = pixelArea(of: rect), let list = samples(in: rect), let surface = median(in: rect) else {
            return nil
        }
        var first: Int? = nil
        var last: Int = 0
        for (index, sample) in list.enumerated() {
            let color: ScreenColor = ScreenColor(red: Double(sample.r) / 255, green: Double(sample.g) / 255,
                                                 blue: Double(sample.b) / 255)
            guard surface.step(to: color) > step else { continue }
            // `samples` lists the pixels row by row.
            let row: Int = area.rows.lowerBound + index / area.columns.count
            first = first ?? row
            last = row
        }
        guard let start = first else { return nil }
        return (top: origin.y + CGFloat(start) / scale, bottom: origin.y + CGFloat(last + 1) / scale)
    }
}

/// The victory probe label (`VictoryProbeLabel` in the app, APP-8 review fixes), parsed strictly:
/// `stages=<n>[,<n>…] skip=<ms|-1> board=<x>,<y>,<w>,<h>`: every stage the overlay showed (the initial one, then
/// each change; `VictoryStage` raw values 0…15), the tap-to-skip time (-1 = none), and the board's global frame with
/// one decimal. Anything else is rejected, so a missing or garbled probe can never let the checks pass.
struct VictoryProbeRecord: Equatable {
    let stages: [Int]
    let skippedAtMs: Int
    let board: CGRect

    /// `VictoryStage.backdrop` / `.settled` raw values (SudokuCore).
    static let backdropStage: Int = 0
    static let settledStage: Int = 15

    /// nil unless `label` has exactly the probe's shape.
    static func parse(_ label: String) -> VictoryProbeRecord? {
        let words: [String] = label.components(separatedBy: " ")
        guard words.count == 3, words[0].hasPrefix("stages="), words[1].hasPrefix("skip="),
              words[2].hasPrefix("board=") else { return nil }
        let stageText: String = String(words[0].dropFirst("stages=".count))
        guard !stageText.isEmpty else { return nil }
        var stages: [Int] = []
        for part in stageText.components(separatedBy: ",") {
            guard let n = wholeNumber(part), n <= settledStage else { return nil }
            stages.append(n)
        }
        let skipText: String = String(words[1].dropFirst("skip=".count))
        let skip: Int
        if skipText == "-1" {
            skip = -1
        } else if let ms = wholeNumber(skipText) {
            skip = ms
        } else {
            return nil
        }
        let boardParts: [String] = String(words[2].dropFirst("board=".count)).components(separatedBy: ",")
        guard boardParts.count == 4 else { return nil }
        var values: [Double] = []
        for part in boardParts {
            guard let v = points(part) else { return nil }
            values.append(v)
        }
        let frame = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
        return VictoryProbeRecord(stages: stages, skippedAtMs: skip, board: frame)
    }

    /// Why this record does not show a sequence that really played, or nil if it does: not skipped, starting at the
    /// backdrop, every stage at most once in strictly ascending order, ending at the settled stage, and at least one
    /// stage strictly between the backdrop and the final frame before it. A sequence that jumped straight to the
    /// final frame (`stages=15` or `stages=0,15`) fails. The app records each stage where it is assigned (CI fixes),
    /// so a played sequence is exactly `0,1,…,15` (no `.record` stage without a record); gaps are still tolerated.
    var motionProblem: String? {
        if skippedAtMs != -1 { return "the sequence was skipped at \(skippedAtMs) ms" }
        guard let last = stages.last, last == VictoryProbeRecord.settledStage else {
            return "the overlay did not settle: \(stages)"
        }
        guard let first = stages.first, first == VictoryProbeRecord.backdropStage else {
            return "the sequence did not start at the backdrop: \(stages)"
        }
        for i in 1..<stages.count where stages[i] <= stages[i - 1] {
            return "stages out of order: \(stages)"
        }
        let earlier: [Int] = Array(stages.dropLast())
        let intermediate: Bool = earlier.contains { (n: Int) -> Bool in
            return n > VictoryProbeRecord.backdropStage && n < VictoryProbeRecord.settledStage
        }
        if !intermediate { return "no intermediate beat was shown before the final frame: \(stages)" }
        return nil
    }

    /// Why this record is not the full played sequence of a record finish, or nil if it is (review fixes): not
    /// skipped (-1) and exactly every stage `0,1,…,15` once, in order. With a record every beat exists, and the app
    /// records each assignment, so a gap (e.g. `0,4,15`: an interruption jumps to the final frame without a skip
    /// time) means the sequence did not really play.
    var recordPlayProblem: String? {
        if skippedAtMs != -1 { return "the sequence was skipped at \(skippedAtMs) ms" }
        let full: [Int] = Array(VictoryProbeRecord.backdropStage...VictoryProbeRecord.settledStage)
        if stages != full { return "not every stage was shown in order: \(stages)" }
        return nil
    }

    /// Why the board measured under the overlay differs from `before` (the runner's frame of `board` before the last
    /// digit) by more than `slack` points in x, y, width or height, or nil if it does not.
    func boardProblem(before: CGRect, slack: Double) -> String? {
        if board.width <= 0 || board.height <= 0 { return "no board frame in the probe" }
        let deltas: [Double] = [Double(board.minX - before.minX), Double(board.minY - before.minY),
                                Double(board.width - before.width), Double(board.height - before.height)]
        for d in deltas where abs(d) > slack {
            return "the board moved under the victory overlay: \(before) -> \(board)"
        }
        return nil
    }

    /// A non-negative decimal integer (digits only).
    private static func wholeNumber(_ text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ (c: Character) -> Bool in c.isASCII && c.isNumber }) else { return nil }
        return Int(text)
    }

    /// A value with exactly one decimal (`%.1f`), optionally negative, e.g. "118.0" or "-0.0".
    private static func points(_ text: String) -> Double? {
        let body: String = text.hasPrefix("-") ? String(text.dropFirst()) : text
        let halves: [String] = body.components(separatedBy: ".")
        guard halves.count == 2, wholeNumber(halves[0]) != nil, halves[1].count == 1, wholeNumber(halves[1]) != nil else {
            return nil
        }
        return Double(text)
    }
}
