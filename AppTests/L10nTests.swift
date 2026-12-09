import XCTest
import SudokuCore
@testable import Sudoku

/// The String Catalog at run time (APP-7, PLAN-app7 §8.1): the compiled tables in the built app, the language
/// resolution (KT Q5: unsupported languages fall back to English), display names (KT Q1), zh-Hans byte identity of
/// the formatters (D5), the English and Traditional drafts (KT Q3, Q4) and English plurals. Every expected text was
/// rendered from `App/Localization/Localizable.xcstrings` by the orchestrator's ports of `S` (scratch/app7c).
/// Each test forces its language with `L10n.use(language:)`; `tearDown` restores the system choice.
final class L10nTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - Resolution and bundle

    /// KT Q5: zh-HK / zh-TW / zh-MO → zh-Hant, other zh → zh-Hans, en-* → en, anything else → en (when the app has
    /// an English table), the first supported entry of the list winning.
    func testLanguageResolution() {
        let all: [String] = ["zh-Hans", "zh-Hant", "en"]
        let cases: [([String], String)] = [
            (["zh-HK"], "zh-Hant"), (["zh-TW"], "zh-Hant"), (["zh-MO"], "zh-Hant"), (["zh-Hant-TW"], "zh-Hant"),
            (["zh-Hant"], "zh-Hant"), (["zh_TW"], "zh-Hant"),
            (["zh-SG"], "zh-Hans"), (["zh-CN"], "zh-Hans"), (["zh-Hans-CN"], "zh-Hans"), (["zh"], "zh-Hans"),
            (["zh-Hans"], "zh-Hans"),
            (["en-GB"], "en"), (["en-US"], "en"), (["en"], "en"),
            (["fr-FR"], "en"), (["ja-JP"], "en"), (["de-DE"], "en"), (["ja-JP", "en-US"], "en"),
            (["fr-FR", "zh-Hant-TW"], "zh-Hant"), (["de-DE", "zh-Hans"], "zh-Hans"), ([], "en"),
        ]
        for (preferred, expected) in cases {
            XCTAssertEqual(L10n.resolve(preferred: preferred, available: all), expected, "resolve \(preferred)")
        }
        // Without an English table (part-A state) an unsupported language stays on the zh-Hans source.
        XCTAssertEqual(L10n.resolve(preferred: ["fr-FR"], available: ["zh-Hans"]), "zh-Hans")
        XCTAssertEqual(L10n.resolve(preferred: ["zh-Hant-TW"], available: ["zh-Hans"]), "zh-Hans")
        XCTAssertNil(L10n.supportedLanguage(for: "fr-FR"))
        XCTAssertNil(L10n.supportedLanguage(for: "ja-JP"))
        XCTAssertEqual(L10n.supportedLanguage(for: "zh-Hant-HK"), "zh-Hant")
        XCTAssertEqual(L10n.supportedLanguage(for: "en-GB"), "en")
        XCTAssertEqual(L10n.supportedLanguage(for: "zh-SG"), "zh-Hans")
    }

    /// APP-7 review fixes: the languages come from the compiled tables, not a list in code. A language whose table
    /// exists (e.g. after `scripts/l10n.py add-language ja`) is shown, never forced to English; one without a table
    /// still falls back to English (KT Q5).
    func testDiscoveredLanguageIsUsed() {
        let withJapanese: [String] = ["zh-Hans", "zh-Hant", "en", "ja"]
        let cases: [([String], [String], String)] = [
            (["ja-JP"], withJapanese, "ja"), (["ja"], withJapanese, "ja"), (["ja-JP", "en-US"], withJapanese, "ja"),
            (["fr-FR"], withJapanese, "en"), (["fr-CA"], ["zh-Hans", "en", "fr"], "fr"),
            (["pt-BR"], ["zh-Hans", "en", "pt-BR", "pt-PT"], "pt-BR"), (["pt-PT"], ["zh-Hans", "en", "pt"], "pt"),
            (["zh-HK"], ["zh-Hans", "zh-Hant", "en", "zh-HK"], "zh-HK"), (["zh-HK"], ["zh-Hans", "en"], "en"),
            (["zh-TW"], withJapanese, "zh-Hant"), (["zh-SG"], withJapanese, "zh-Hans"),
        ]
        for (preferred, available, expected) in cases {
            XCTAssertEqual(L10n.resolve(preferred: preferred, available: available), expected,
                           "resolve \(preferred) among \(available)")
        }
        // Every language the built app has a table for resolves to itself (and to the shown language when forced).
        let built: [String] = L10n.availableLanguages(in: Bundle.main)
        for language in built {
            XCTAssertEqual(L10n.resolve(preferred: [language], available: built), language, language + " forced away")
            L10n.use(language: language)
            XCTAssertEqual(L10n.language, language, "use(language:) " + language)
            XCTAssertEqual(L10n.receivedLanguage, language)
        }
    }

    /// The built app has a compiled table for every shipped language and English as its development region.
    func testCompiledTables() {
        // Discovered from the bundle: the source language first, the others sorted.
        XCTAssertEqual(L10n.availableLanguages(in: Bundle.main), ["zh-Hans", "en", "zh-Hant"])
        XCTAssertEqual(L10n.supported, ["zh-Hans", "en", "zh-Hant"])
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
        for language in L10n.supported {
            XCTAssertNotNil(Bundle.main.path(forResource: language, ofType: "lproj"), language + ".lproj missing")
        }
    }

    /// KT Q1: 数独 / 數獨 / Sudoku under the icon.
    func testDisplayNames() {
        let names: [(String, String)] = [("zh-Hans", "数独"), ("zh-Hant", "數獨"), ("en", "Sudoku")]
        for (language, name) in names {
            guard let path = Bundle.main.path(forResource: language, ofType: "lproj"),
                  let bundle = Bundle(path: path) else {
                XCTFail(language + ".lproj missing")
                continue
            }
            let value: String = bundle.localizedString(forKey: "CFBundleDisplayName", value: "?", table: "InfoPlist")
            XCTAssertEqual(value, name, "CFBundleDisplayName in " + language)
        }
    }

    /// The add-only Photos prompt of the share page's 「存储图像」 (improvement plan C, K8) in the three languages.
    func testPhotoUsageTexts() {
        let texts: [(String, String)] = [("zh-Hans", "用于保存成绩图片。"), ("zh-Hant", "用於儲存成績圖片。"),
                                         ("en", "Used to save your result image.")]
        for (language, text) in texts {
            guard let path = Bundle.main.path(forResource: language, ofType: "lproj"),
                  let bundle = Bundle(path: path) else {
                XCTFail(language + ".lproj missing")
                continue
            }
            let value: String = bundle.localizedString(forKey: "NSPhotoLibraryAddUsageDescription", value: "?",
                                                       table: "InfoPlist")
            XCTAssertEqual(value, text, "NSPhotoLibraryAddUsageDescription in " + language)
        }
    }

    /// The override the tests rely on (and an in-app picker would use): the shown language switches at once.
    func testOverrideSwitchesLanguage() {
        L10n.use(language: "en")
        XCTAssertEqual(L10n.language, "en")
        XCTAssertFalse(L10n.isCJK)
        XCTAssertEqual(S.tabPlay, "Play")
        L10n.use(language: "zh-Hant")
        XCTAssertEqual(L10n.language, "zh-Hant")
        XCTAssertTrue(L10n.isCJK)
        XCTAssertEqual(S.tabPlay, "遊戲")
        L10n.use(language: "zh-Hans")
        XCTAssertEqual(L10n.language, "zh-Hans")
        XCTAssertTrue(L10n.isCJK)
        XCTAssertEqual(S.tabPlay, "游戏")
        // An unsupported language goes to English (KT Q5).
        L10n.use(language: "fr-FR")
        XCTAssertEqual(L10n.language, "en")
        XCTAssertEqual(S.tabPlay, "Play")
    }

    // MARK: - Goldens

    /// D5: zh-Hans output byte-identical to the pre-catalog literals.
    func testZhHansGoldens() {
        L10n.use(language: "zh-Hans")
        checkGoldens(L10nGoldens.texts(), column: 0, language: "zh-Hans")
        XCTAssertEqual(S.appTitle, "数独")
        XCTAssertEqual(S.tabHistory, "记录")
        XCTAssertEqual(S.more, "更多")
        XCTAssertEqual(S.explainTitle, "讲解")
        XCTAssertEqual(S.completedTitle, "恭喜完成")
        XCTAssertEqual(S.techniques, ["唯余", "排除", "区块", "数对", "数组", "X翼", "不限"])
        XCTAssertEqual(S.lessonCounter(2, of: 4), "2/4")
        XCTAssertEqual(S.explainCounter(3, of: 41), "3/41")
    }

    /// D5 (APP-7 review fixes): counts of 1,000 and more stay ungrouped in zh-Hans, exactly as `String(Int)` printed
    /// them before the catalog (no 「已完成 1,000」 from a locale-aware format).
    func testZhHansLargeCountsUngrouped() {
        L10n.use(language: "zh-Hans")
        XCTAssertEqual(S.solvedCount(1_000), "已完成 1000")
        XCTAssertEqual(S.solvedCount(1_234_567), "已完成 1234567")
        XCTAssertEqual(S.streakCount(1_000), "连胜 1000")
        XCTAssertEqual(S.bestStreakCount(12_345), "最佳连胜 12345")
        XCTAssertEqual(S.progressLabel(done: 1_000, total: 10_000), "已完成 1000/10000")
        XCTAssertEqual(S.hintsLabel(1_000), "提示 1000")
        XCTAssertEqual(S.mistakesLabel(1_000), "错误 1000")
        XCTAssertEqual(S.nextLevelButton(1_000), "下一关 · 1000")
        XCTAssertEqual(S.infiniteTileLabel(streak: 1_000, completed: 2_500), "无限，连胜 1000，已完成 2500")
        XCTAssertEqual(S.explainCounterSpoken(0, of: 1_000), "共 1000 步")
    }

    /// KT Q3: Taiwan 列 = row, 行 = column in every cell name and house word.
    func testTraditionalGoldens() {
        L10n.use(language: "zh-Hant")
        checkGoldens(L10nGoldens.texts(), column: 1, language: "zh-Hant")
        XCTAssertEqual(S.appTitle, "數獨")
    }

    /// KT Q4: English spells cell names out ("row 5, column 2") on screen and when spoken.
    func testEnglishGoldens() {
        L10n.use(language: "en")
        checkGoldens(L10nGoldens.texts(), column: 2, language: "en")
        XCTAssertEqual(S.appTitle, "Sudoku")
        XCTAssertEqual(S.explainCellName(37, voice: S.ExplainVoice.spoken), "row 5, column 2")
    }

    /// English plural variants (catalog `variations.plural` and `substitutions`) applied at run time.
    func testEnglishPlurals() {
        L10n.use(language: "en")
        XCTAssertEqual(S.lessonCardCount(1), "1 card")
        XCTAssertEqual(S.lessonCardCount(3), "3 cards")
        XCTAssertEqual(S.lessonRowLabel("Pair", cards: 1), "Pair, 1 card")
        XCTAssertEqual(S.lessonRowLabel("Pair", cards: 5), "Pair, 5 cards")
        XCTAssertEqual(S.practicePartial(1), "Right, 1 more cell.")
        XCTAssertEqual(S.practicePartial(3), "Right, 3 more cells.")
        XCTAssertEqual(S.explainCounterSpoken(0, of: 1), "1 step")
        XCTAssertEqual(S.explainCounterSpoken(0, of: 41), "41 steps")
        XCTAssertEqual(S.explainMistake([37]), "The entry in row 5, column 2 is wrong; the explanation treats it as empty.")
        XCTAssertEqual(S.explainMistake([1, 2, 3]), "3 entries are wrong; the explanation treats them as empty.")
        // A substitution inside a sentence (explain.cage.lead.filled, "the rest make" for 3 cells).
        let cage: String = S.explainSentence(L10nGoldens.cageStep, evidence: L10nGoldens.cageEvidence, cages: [])
        XCTAssertTrue(cage.contains("the rest make 19"), cage)
        XCTAssertFalse(cage.contains("%"), cage)
    }

    /// 「11月28日」 / 「2025年11月28日」 (catalog ICU patterns), 今天 / 昨天; English "Nov 28" / "Nov 28, 2025".
    func testHistoryDayTitle() {
        var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei") ?? TimeZone.current
        let day: Date = L10nGoldens.date(calendar, 2025, 11, 28, 0)
        let sameYear: Date = L10nGoldens.date(calendar, 2025, 12, 4, 12)
        let nextYear: Date = L10nGoldens.date(calendar, 2026, 12, 4, 12)
        let today: Date = L10nGoldens.date(calendar, 2025, 12, 4, 0)
        let yesterday: Date = L10nGoldens.date(calendar, 2025, 12, 3, 0)

        L10n.use(language: "zh-Hans")
        XCTAssertEqual(S.historyDayTitle(day, now: sameYear, calendar: calendar), "11月28日")
        XCTAssertEqual(S.historyDayTitle(day, now: nextYear, calendar: calendar), "2025年11月28日")
        XCTAssertEqual(S.historyDayTitle(today, now: sameYear, calendar: calendar), "今天")
        XCTAssertEqual(S.historyDayTitle(yesterday, now: sameYear, calendar: calendar), "昨天")

        L10n.use(language: "en")
        XCTAssertEqual(S.historyDayTitle(day, now: sameYear, calendar: calendar), "Nov 28")
        XCTAssertEqual(S.historyDayTitle(day, now: nextYear, calendar: calendar), "Nov 28, 2025")
        XCTAssertEqual(S.historyDayTitle(today, now: sameYear, calendar: calendar), "Today")
    }

    // MARK: - Lessons

    /// Every lesson has one text per card in every language (`LessonDeck` would silently drop a card otherwise).
    func testLessonTextsMatchCardCount() {
        for language in L10n.supported {
            L10n.use(language: language)
            for id in LessonID.allCases {
                guard let lesson = LessonCatalog.lesson(id) else {
                    continue
                }
                let texts: [String] = LessonCopy.texts(id)
                XCTAssertEqual(texts.count, lesson.cards.count, "\(id) texts in " + language)
                XCTAssertFalse(LessonCopy.title(id).isEmpty, "\(id) title in " + language)
                for text in texts {
                    XCTAssertFalse(text.isEmpty, "\(id) empty text in " + language)
                    XCTAssertFalse(text.contains("lesson."), "\(id) key leaked in " + language + ": " + text)
                    if language == "en" {
                        XCTAssertFalse(L10nGoldens.hasCJK(text), "\(id) CJK in en: " + text)
                    }
                }
            }
            for group in LessonGroup.allCases {
                XCTAssertFalse(LessonCopy.groupTitle(group).isEmpty, "\(group) in " + language)
            }
        }
    }

    // MARK: - Helpers

    private func checkGoldens(_ rows: [(String, String, String, String)], column: Int, language: String) {
        XCTAssertEqual(L10n.language, language)
        for (name, zhHans, zhHant, en) in rows {
            let expected: String = column == 0 ? zhHans : (column == 1 ? zhHant : en)
            let got: String = L10nGoldens.render(name)
            XCTAssertEqual(got, expected, name + " in " + language)
        }
    }
}
