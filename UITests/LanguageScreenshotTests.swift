import XCTest

/// The screens of the languages added after English and Traditional Chinese (i18n plan §6 and §8, slices S4-S8): ten
/// light shots per language, named `light-<language>-<shot>`, on the iPhone 17e only, the narrowest phone of the CI
/// matrix. A test runs when `UITEST_LANGS` lists its language. This class is shard 3 of `run-ui-tests.sh`; locally:
///
///     LANGS="de,fr" ./scripts/run-ui-tests.sh "iPhone 17e" "iPhone 16e" iPhone-17e 27 3
///
/// A new language needs a `ScreenTexts` row and a test here, its locale in `UITestSupport.languageArguments`, its code
/// in `langs` of shard 3 (ci.yml) and ten lines in `scripts/expected-screenshots.txt`.
final class LanguageScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Catalog values the screens of one language must show. They also prove that its table was used: every other
    /// language, and the English fallback, has other texts.
    private struct ScreenTexts {
        /// The language code (`-AppleLanguages`), also part of the shots' names.
        let language: String
        /// `app.title`, the home's navigation bar.
        let homeTitle: String
        let tabHistory: String
        let tabLearn: String
        let tabMore: String
        /// The start of the answer card of `killer-progress` (`explain.goal` with r4c7 and 5).
        let killerGoal: String
        /// `explain.counter.spoken` on its first support card.
        let killerCounter: String
        /// `lesson.cardCount` for the four cards of 最后一个数.
        let fourCards: String
        /// The start of `lesson.counter.spoken` on card 1.
        let firstCard: String
        /// `completion.title`, and the end of `completion.stars`.
        let completed: String
        let starsSuffix: String
        /// `mine.key.safe`, the label of the 「安全」 key.
        let mineSafeKey: String
        /// Title and cell of the first card of `mine-progress`: 饱和, r4c2.
        let mineTechnique: String
        let mineCell: String
    }

    private static let german: ScreenTexts = ScreenTexts(
        language: "de", homeTitle: "Sudoku", tabHistory: "Verlauf", tabLearn: "Lernen", tabMore: "Mehr",
        killerGoal: "In Zeile 4, Spalte 7 gehört die 5", killerCounter: "Schritt 1 von 2", fourCards: "4 Karten",
        firstCard: "Karte 1 von ", completed: "Geschafft!", starsSuffix: " von 3 Sternen", mineSafeKey: "Sicher",
        mineTechnique: "Sättigung", mineCell: "Zeile 4, Spalte 2")

    private static let french: ScreenTexts = ScreenTexts(
        language: "fr", homeTitle: "Sudoku", tabHistory: "Historique", tabLearn: "Apprendre", tabMore: "Plus",
        killerGoal: "En ligne 4, colonne 7, il faut placer le 5", killerCounter: "Étape 1 sur 2",
        fourCards: "4 cartes", firstCard: "Carte 1 sur ", completed: "Grille réussie", starsSuffix: " sur 3",
        mineSafeKey: "Sûre", mineTechnique: "Saturation", mineCell: "ligne 4, colonne 2")

    /// German (S4).
    @MainActor
    func test34_LanguageGerman() throws {
        try checkScreens(LanguageScreenshotTests.german)
    }

    /// French (S5).
    @MainActor
    func test35_LanguageFrench() throws {
        try checkScreens(LanguageScreenshotTests.french)
    }

    // MARK: - The ten shots

    /// Three light launches in the language of `texts`:
    /// A. `killer-progress`, a real tap on 提示: the answer card, ▶ to step 1 of 2, the 24-cage with one cell left →
    ///    `23-explain-killer`; ✕, Back → `01-home`; 「教学」 → `24-learn`; 最后一个数 card 1 → `25-lesson`; Back,
    ///    「更多」 → `13-more`.
    /// B. `classic-almost`, finished → `09-completion`; 分享 → `41-share-card`; 返回, the custom sheet →
    ///    `04-custom-classic`.
    /// C. `mine-progress` → `46-mine-board`; 提示 → `48-mine-explain`.
    @MainActor
    private func checkScreens(_ texts: ScreenTexts) throws {
        try XCTSkipUnless(UITestSupport.extraLanguages.contains(texts.language),
                          texts.language + " launches run in shard 3 of the iPhone 17e only")
        checkKillerAndTabs(texts)
        checkVictoryAndCustomSheet(texts)
        checkMinefield(texts)
    }

    @MainActor
    private func checkKillerAndTabs(_ texts: ScreenTexts) {
        let app = launchApp(appearance: "light", language: texts.language,
                            extraArguments: UITestSupport.fixtureArguments("killer-progress"))
        tap(app, "action_hint")
        waitFor(app, "explain_panel")
        waitFor(app, "explain_text", timeout: 60)
        waitForText(app, "explain_text", containing: texts.killerGoal)
        tap(app, "explain_next")
        waitForText(app, "explain_counter", containing: texts.killerCounter)
        waitForText(app, "explain_text", containing: UITestSupport.explainKillerSentence)
        waitFor(app, "explain_board")
        snapLanguage("23-explain-killer", texts)
        tap(app, "explain_close")
        waitForDisappearance(app, "explain_panel")
        waitFor(app, "pad_9")
        tapBack(app)
        waitForHomeTitle(app, title: texts.homeTitle)
        waitFor(app, "difficulty_easy")
        for title in [texts.tabHistory, texts.tabLearn, texts.tabMore] {
            let shown: Bool = app.tabBars.buttons[title].waitForExistence(timeout: 5) || app.buttons[title].exists
            XCTAssertTrue(shown, texts.language + ": no tab titled '" + title + "'")
        }
        snapLanguage("01-home", texts)
        tapTab(app, identifier: "tab_learn", title: texts.tabLearn)
        waitFor(app, "learn_lesson_rules")
        waitForText(app, "learn_lesson_singles", containing: texts.fourCards)
        snapLanguage("24-learn", texts)
        tap(app, "learn_lesson_singles")
        waitFor(app, "lesson_card")
        waitForText(app, "lesson_counter", containing: texts.firstCard)
        snapLanguage("25-lesson", texts)
        tapBack(app)
        waitFor(app, "learn_lesson_singles")
        tapTab(app, identifier: "tab_more", title: texts.tabMore)
        waitFor(app, "settings_errors")
        waitFor(app, "settings_timer")
        revealSettingsLinks(app)
        snapLanguage("13-more", texts)
        app.terminate()
    }

    @MainActor
    private func checkVictoryAndCustomSheet(_ texts: ScreenTexts) {
        let app = launchApp(appearance: "light", language: texts.language,
                            extraArguments: UITestSupport.fixtureArguments("classic-almost"))
        completeFixture(app, cell: "cell_9_1", digit: "pad_9")
        waitFor(app, "completion_next")
        waitForText(app, "completion_title", containing: texts.completed)
        waitForText(app, "completion_stars", containing: texts.starsSuffix)
        snapLanguage("09-completion", texts)
        snapShareCard(app, texts.language + "-41-share-card", appearance: "light")
        tap(app, "completion_back")
        waitForHomeTitle(app, title: texts.homeTitle)
        tap(app, "difficulty_custom")
        waitFor(app, "custom_start")
        waitFor(app, "custom_clues")
        snapLanguage("04-custom-classic", texts)
        app.terminate()
    }

    @MainActor
    private func checkMinefield(_ texts: ScreenTexts) {
        let app = launchApp(appearance: "light", language: texts.language,
                            extraArguments: UITestSupport.fixtureArguments("mine-progress"))
        waitFor(app, "cell_5_2")
        waitFor(app, "tool_mine")
        waitFor(app, "mine_box_counter")
        waitForText(app, "tool_safe", containing: texts.mineSafeKey)
        snapLanguage("46-mine-board", texts)
        tap(app, "action_hint")
        waitFor(app, "explain_panel")
        waitFor(app, "explain_text", timeout: 30)
        waitFor(app, "explain_board")
        waitForText(app, "explain_title", containing: texts.mineTechnique)
        waitForText(app, "explain_text", containing: texts.mineCell)
        snapLanguage("48-mine-explain", texts)
        app.terminate()
    }

    // MARK: - Helpers

    /// `light-<language>-<name>`.
    @MainActor
    private func snapLanguage(_ name: String, _ texts: ScreenTexts) {
        snap(texts.language + "-" + name, appearance: "light")
    }

    /// Waits until an element with the identifier has a label that contains `text` (also while the element is replaced,
    /// e.g. by the spinner); fails with the last label otherwise.
    @MainActor
    private func waitForText(_ app: XCUIApplication, _ identifier: String, containing text: String) {
        let predicate = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, text)
        let match: XCUIElement = app.descendants(matching: .any).matching(predicate).firstMatch
        if !match.waitForExistence(timeout: UITestSupport.defaultTimeout) {
            let el: XCUIElement = element(app, identifier)
            XCTFail(identifier + " label lacks '" + text + "': '" + (el.exists ? el.label : "(missing)") + "'")
        }
    }
}
