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

    /// KT Q5: zh-HK / zh-TW / zh-MO → zh-Hant, other zh → zh-Hans, en-* → en, de-* → de (S4), fr-* → fr (S5), anything
    /// else → en (when the app has an English table), the first supported entry of the list winning.
    func testLanguageResolution() {
        let all: [String] = ["zh-Hans", "zh-Hant", "en", "de", "fr"]
        let cases: [([String], String)] = [
            (["zh-HK"], "zh-Hant"), (["zh-TW"], "zh-Hant"), (["zh-MO"], "zh-Hant"), (["zh-Hant-TW"], "zh-Hant"),
            (["zh-Hant"], "zh-Hant"), (["zh_TW"], "zh-Hant"),
            (["zh-SG"], "zh-Hans"), (["zh-CN"], "zh-Hans"), (["zh-Hans-CN"], "zh-Hans"), (["zh"], "zh-Hans"),
            (["zh-Hans"], "zh-Hans"),
            (["en-GB"], "en"), (["en-US"], "en"), (["en"], "en"),
            (["de-DE"], "de"), (["de-AT"], "de"), (["de-CH"], "de"), (["de"], "de"), (["nl-NL", "de-DE"], "de"),
            (["fr-FR"], "fr"), (["fr-CA"], "fr"), (["fr-CH"], "fr"), (["fr"], "fr"), (["fr-BE", "de-DE"], "fr"),
            (["nl-NL"], "en"), (["ja-JP"], "en"), (["sv-SE"], "en"), (["ja-JP", "en-US"], "en"),
            (["nl-NL", "zh-Hant-TW"], "zh-Hant"), (["sv-SE", "zh-Hans"], "zh-Hans"), ([], "en"),
        ]
        for (preferred, expected) in cases {
            XCTAssertEqual(L10n.resolve(preferred: preferred, available: all), expected, "resolve \(preferred)")
        }
        // Without an English table (part-A state) an unsupported language stays on the zh-Hans source.
        XCTAssertEqual(L10n.resolve(preferred: ["nl-NL"], available: ["zh-Hans"]), "zh-Hans")
        XCTAssertEqual(L10n.resolve(preferred: ["zh-Hant-TW"], available: ["zh-Hans"]), "zh-Hans")
        XCTAssertNil(L10n.supportedLanguage(for: "nl-NL"))
        XCTAssertNil(L10n.supportedLanguage(for: "sv-SE"))
        XCTAssertEqual(L10n.supportedLanguage(for: "zh-Hant-HK"), "zh-Hant")
        XCTAssertEqual(L10n.supportedLanguage(for: "en-GB"), "en")
        XCTAssertEqual(L10n.supportedLanguage(for: "de-AT"), "de")
        XCTAssertEqual(L10n.supportedLanguage(for: "fr-CA"), "fr")
        XCTAssertEqual(L10n.supportedLanguage(for: "zh-SG"), "zh-Hans")
    }

    /// APP-7 review fixes: the languages come from the compiled tables, not a list in code. A language whose table
    /// exists (e.g. after `scripts/l10n.py add-language ja`) is shown, never forced to English; one without a table
    /// still falls back to English (KT Q5).
    func testDiscoveredLanguageIsUsed() {
        let withJapanese: [String] = ["zh-Hans", "zh-Hant", "en", "ja"]
        let cases: [([String], [String], String)] = [
            (["ja-JP"], withJapanese, "ja"), (["ja"], withJapanese, "ja"), (["ja-JP", "en-US"], withJapanese, "ja"),
            (["nl-NL"], withJapanese, "en"), (["fr-CA"], ["zh-Hans", "en", "fr"], "fr"),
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
        XCTAssertEqual(L10n.availableLanguages(in: Bundle.main), ["zh-Hans", "de", "en", "fr", "zh-Hant"])
        XCTAssertEqual(L10n.supported, ["zh-Hans", "de", "en", "fr", "zh-Hant"])
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
        for language in L10n.supported {
            XCTAssertNotNil(Bundle.main.path(forResource: language, ofType: "lproj"), language + ".lproj missing")
        }
    }

    /// KT Q1: 数独 / 數獨 / Sudoku under the icon.
    func testDisplayNames() {
        let names: [(String, String)] = [("zh-Hans", "数独"), ("zh-Hant", "數獨"), ("en", "Sudoku"), ("de", "Sudoku"),
                                         ("fr", "Sudoku")]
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

    /// The add-only Photos prompt of the share page's 「存储图像」 (improvement plan C, K8) in every language.
    func testPhotoUsageTexts() {
        let texts: [(String, String)] = [("zh-Hans", "用于保存成绩图片。"), ("zh-Hant", "用於儲存成績圖片。"),
                                         ("en", "Used to save your result image."),
                                         ("de", "Damit du dein Ergebnisbild in „Fotos“ sichern kannst."),
                                         ("fr", "Sert à enregistrer l’image de votre résultat dans Photos.")]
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
        XCTAssertFalse(L10n.isChinese)
        XCTAssertEqual(S.tabPlay, "Play")
        L10n.use(language: "zh-Hant")
        XCTAssertEqual(L10n.language, "zh-Hant")
        XCTAssertTrue(L10n.isChinese)
        XCTAssertEqual(S.tabPlay, "遊戲")
        L10n.use(language: "zh-Hans")
        XCTAssertEqual(L10n.language, "zh-Hans")
        XCTAssertTrue(L10n.isChinese)
        XCTAssertEqual(S.tabPlay, "游戏")
        L10n.use(language: "de")
        XCTAssertEqual(L10n.language, "de")
        XCTAssertFalse(L10n.isChinese)
        XCTAssertEqual(S.tabPlay, "Spielen")
        L10n.use(language: "fr")
        XCTAssertEqual(L10n.language, "fr")
        XCTAssertFalse(L10n.isChinese)
        XCTAssertEqual(S.tabPlay, "Jouer")
        // An unsupported language goes to English (KT Q5).
        L10n.use(language: "nl-NL")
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

    // MARK: - Killer by ear (polish P10, A14)

    /// Every language has its own text for the cage sum, with the number in it.
    func testCageSumPhraseInEveryLanguage() {
        let phrases: [String: String] = ["zh-Hans": "笼子总和 17", "zh-Hant": "籠子總和 17", "en": "cage sum 17",
                                         "de": "Käfigsumme 17", "fr": "somme de la cage\u{00A0}: 17"]
        for language in L10n.supported {
            L10n.use(language: language)
            let label: String = S.killerCellLabel(row: 1, col: 9, value: 4, notes: [], cageSum: 17)
            XCTAssertFalse(label.contains("a11y."), "key leaked in " + language + ": " + label)
            XCTAssertFalse(label.contains("%"), "unfilled in " + language + ": " + label)
            XCTAssertNil(L10nGoldens.scriptProblem(label, language: language), language + ": " + label)
            // Position and digit first, unchanged: the UI tests look for that beginning.
            let plain: String = S.cellLabel(row: 1, col: 9, value: 4, notes: [])
            XCTAssertTrue(label.hasPrefix(plain), language + ": " + label)
            XCTAssertTrue(label.dropFirst(plain.count).contains("17"), language + ": " + label)
            if let phrase = phrases[language] {
                XCTAssertEqual(label, L10n.list([plain, phrase], L10nListStyle.label), language)
            }
        }
    }

    /// Each cell of a Killer board says the sum of its own cage; the sums of a cage's cells agree. Classic has none.
    @MainActor
    func testEveryKillerCellKnowsItsCagesSum() {
        let killer: Puzzle = SamplePuzzles.killerFixture
        let cageOf: [Int] = killer.cageIndexByCell()
        var named: Int = 0
        for cage in killer.cages {
            for cell in cage.cells {
                XCTAssertEqual(BoardView.cageSum(of: cell, cages: killer.cages, cageOf: cageOf), cage.sum, "cell \(cell)")
                named += 1
            }
        }
        XCTAssertEqual(named, 81)
        XCTAssertNil(BoardView.cageSum(of: 81, cages: killer.cages, cageOf: cageOf))
        XCTAssertNil(BoardView.cageSum(of: -1, cages: killer.cages, cageOf: cageOf))
        XCTAssertNil(BoardView.cageSum(of: 0, cages: [], cageOf: [Int](repeating: -1, count: 81)))
        XCTAssertNil(BoardView.cageSum(of: 0, cages: [], cageOf: []))
    }

    // MARK: - Scripts and numbers

    /// The per-language script check the explain tests rely on (i18n S3), for every language of the i18n plan:
    /// the zh-Hans source text, which a missing translation shows, is a problem in every language but Chinese.
    func testScriptProblem() {
        let source: String = "第 3 行还差 1 颗雷，所以是雷。"
        let texts: [(String, String)] = [
            ("zh-Hans", source), ("zh-Hant", "第 3 列還差 1 顆雷，所以是雷。"), ("en", "Row 3 needs 1 more mine."),
            ("ja", "行 3 にはあと 1 個の地雷が必要です。"), ("ko", "3행에 지뢰가 1개 더 필요합니다."),
            ("es", "La fila 3 necesita 1 mina más."), ("fr", "Il manque 1 mine à la ligne 3."),
            ("de", "Zeile 3 fehlt noch 1 Mine."),
        ]
        for (language, text) in texts {
            XCTAssertNil(L10nGoldens.scriptProblem(text, language: language), language)
            if !language.hasPrefix("zh") {
                XCTAssertNotNil(L10nGoldens.scriptProblem(source, language: language), language + " accepts zh-Hans")
            }
        }
        XCTAssertNil(L10nGoldens.scriptProblem("地雷", language: "ja"), "a kanji-only name")
        for language in ["zh-Hans", "zh-Hant", "ja", "ko"] {
            XCTAssertNotNil(L10nGoldens.scriptProblem("Row 3", language: language), language + " accepts English")
        }
    }

    /// The numbers the 数学 figures draw (i18n S3): Chinese and English keep the Core text byte for byte, German and French
    /// take their own separators.
    func testFigureNumbersFollowTheLanguage() {
        let numbers: [Int] = [7, 288, 729, 1_296, 4_096, 15_625, 3_359_232, 5_472_730_538, 800_000_000_000]
        for language in ["zh-Hans", "zh-Hant", "en"] {
            L10n.use(language: language)
            for n in numbers {
                XCTAssertEqual(MathFigures.number(n), LessonMath.grouped(n), language)
            }
            XCTAssertEqual(MathFigures.regrouped(LessonMath.filledGridsText), LessonMath.filledGridsText, language)
            XCTAssertEqual(MathFigures.scientific(LessonMath.filledGrids), "≈ 6.7 × 10²¹", language)
        }
        let german: Locale = Locale(identifier: "de")
        XCTAssertEqual(MathFigures.number(1_296, locale: german), "1.296")
        XCTAssertEqual(MathFigures.number(5_472_730_538, locale: german), "5.472.730.538")
        XCTAssertEqual(MathFigures.regrouped(LessonMath.filledGridsText, locale: german),
                       "6.670.903.752.021.072.936.960")
        XCTAssertEqual(MathFigures.scientific(LessonMath.filledGrids, locale: german), "≈ 6,7 × 10²¹")
        // French groups with a (narrow no-break) space, whichever one the system uses.
        let french: Locale = Locale(identifier: "fr")
        let space: String = french.groupingSeparator ?? ""
        XCTAssertTrue(space.count == 1 && space.allSatisfy { (ch: Character) -> Bool in ch.isWhitespace }, space)
        XCTAssertEqual(MathFigures.number(3_359_232, locale: french), "3" + space + "359" + space + "232")
        XCTAssertEqual(MathFigures.scientific(LessonMath.filledGrids, locale: french), "≈ 6,7 × 10²¹")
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
                    XCTAssertNil(L10nGoldens.scriptProblem(text, language: language), "\(id) in " + language + ": " + text)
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
