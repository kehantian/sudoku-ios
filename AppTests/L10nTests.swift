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
        XCTAssertNil(L10n.supportedLanguage(for: "fr-FR"))
        XCTAssertNil(L10n.supportedLanguage(for: "ja-JP"))
        XCTAssertEqual(L10n.supportedLanguage(for: "zh-Hant-HK"), "zh-Hant")
    }

    /// The built app has a compiled table for every shipped language and English as its development region.
    func testCompiledTables() {
        XCTAssertEqual(L10n.availableLanguages(in: Bundle.main), ["zh-Hans", "zh-Hant", "en"])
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
