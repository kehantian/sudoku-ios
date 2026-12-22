import XCTest
import UIKit
import SudokuCore
@testable import Sudoku

/// Text that must fit a fixed slot on the narrowest phone of the CI matrix, the iPhone 17e (390 pt wide), in every
/// shipped language (i18n plan §6, S3): explain sentences (lines) and narrow one-line slots (widths). The slots come
/// from `GameMetrics` / `HomeMetrics` at the 17e sizes and from the paddings of the views, named at each constant; text
/// is measured with UIKit at the default text size (Large), so the numbers do not depend on the simulator's settings.
///
/// A text fits when it fits at the smallest scale its view allows (`minimumScaleFactor`); below that SwiftUI cuts it
/// off with 「…」. UIKit and SwiftUI may differ by a point, so this is a guard, not a replacement for the screenshots.
///
/// English texts over their slot are only printed (`[l10n-fit] … OVER …`): KT reviews the English copy in M10. In every
/// other language they fail, so a new language (S4-S8) is measured as soon as its table is in the app.
final class L10nFitTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - The iPhone 17e

    /// The game screen under the navigation bar (as in `MineLayoutMetricsTests`, `IdleHintTests`).
    private static let gameSize: CGSize = CGSize(width: 390, height: 709)
    /// The home page between the title bar and the tab bar (as in `HomeLayoutLatchTests`).
    private static let homeSize: CGSize = CGSize(width: 390, height: 609)
    /// A row of an inset-grouped list or form: 390 pt less a 16 pt margin and a 16 pt inset on each side (as in the 17e
    /// screenshots 13 and 24).
    private static let listRowWidth: CGFloat = 326
    /// Rounding differences between the measured and the drawn width.
    private static let tolerance: CGFloat = 0.5

    /// Languages whose misfits are printed but do not fail.
    private static let recordedOnly: Set<String> = ["en"]

    // MARK: - Measuring

    /// Point size of a text style at the default text size.
    @MainActor
    private static func size(_ style: UIFont.TextStyle) -> CGFloat {
        let large: UITraitCollection = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory.large)
        return UIFont.preferredFont(forTextStyle: style, compatibleWith: large).pointSize
    }

    /// `Font.headline`: the body size, semibold.
    @MainActor
    private static func headline() -> UIFont {
        return UIFont.systemFont(ofSize: size(UIFont.TextStyle.headline), weight: UIFont.Weight.semibold)
    }

    @MainActor
    private static func width(_ text: String, _ font: UIFont) -> CGFloat {
        return NSAttributedString(string: text, attributes: [NSAttributedString.Key.font: font]).size().width
    }

    /// Lines `text` takes when it wraps at `width`, broken as standard labels break it (Korean between words).
    @MainActor
    private static func lineCount(_ text: String, _ font: UIFont, width: CGFloat) -> Int {
        let paragraph: NSMutableParagraphStyle = NSMutableParagraphStyle()
        paragraph.lineBreakMode = NSLineBreakMode.byWordWrapping
        paragraph.lineBreakStrategy = NSParagraphStyle.LineBreakStrategy.standard
        let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key.font: font,
                                                         NSAttributedString.Key.paragraphStyle: paragraph]
        let storage: NSTextStorage = NSTextStorage(attributedString: NSAttributedString(string: text,
                                                                                        attributes: attributes))
        let manager: NSLayoutManager = NSLayoutManager()
        let container: NSTextContainer = NSTextContainer(size: CGSize(width: width,
                                                                      height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        var lines: Int = 0
        // The layout manager does not retain its storage.
        withExtendedLifetime(storage) {
            manager.ensureLayout(for: container)
            let glyphs: NSRange = manager.glyphRange(for: container)
            manager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in
                lines += 1
            }
        }
        return lines
    }

    // MARK: - Reporting

    /// One text and its slot, for one-line slots.
    private struct Slot {
        let name: String
        let text: String
        /// Width of `text` at full size.
        let natural: CGFloat
        /// Width the view leaves for it.
        let available: CGFloat
        /// The view's `minimumScaleFactor` (1 = none).
        let scale: CGFloat

        var fits: Bool {
            return natural * scale <= available + L10nFitTests.tolerance
        }

        var summary: String {
            let needed: Int = Int((natural * scale).rounded(FloatingPointRoundingRule.up))
            let room: Int = Int(available.rounded(FloatingPointRoundingRule.down))
            return name + " '" + text + "' needs \(needed) pt at scale \(scale), has \(room) pt"
        }
    }

    /// Prints the misfits of one language and fails for them, except in the languages of `recordedOnly`.
    private func report(_ misfits: [String], checked: Int, slot: String, language: String,
                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(checked, 0, slot + ": nothing measured in " + language, file: file, line: line)
        print("[l10n-fit] " + language + " " + slot + ": \(checked) texts, \(misfits.count) over")
        for misfit in misfits.prefix(20) {
            print("[l10n-fit] " + language + " " + slot + " OVER " + misfit)
            if !L10nFitTests.recordedOnly.contains(language) {
                XCTFail(language + " " + slot + ": " + misfit, file: file, line: line)
            }
        }
    }

    /// Measures the slots `make` builds in every shipped language.
    @MainActor
    private func checkSlots(_ slot: String, file: StaticString = #filePath, line: UInt = #line,
                            _ make: () -> [Slot]) {
        for language in L10n.supported {
            L10n.use(language: language)
            let slots: [Slot] = make()
            let misfits: [String] = slots.filter { (s: Slot) -> Bool in !s.fits }
                .map { (s: Slot) -> String in s.summary }
            report(misfits, checked: slots.count, slot: slot, language: language, file: file, line: line)
        }
    }

    // MARK: - Explain sentences

    /// Width of the panel's content: `controlsWidth` minus `ExplainPanelChrome.inset` (14) on both sides.
    private static func panelWidth(minefield: Bool) -> CGFloat {
        let rails: CGFloat = minefield ? MineRailMetrics.thickness(for: gameSize) : 0
        return GameMetrics(size: gameSize, rails: rails).controlsWidth - 2 * 14
    }

    /// Lines of the sentence (`ExplainPanelChrome.compactLines`): 3 in Chinese, 4 otherwise; one more in the minefield
    /// panel, which has no chip row.
    private static func maxLines(minefield: Bool) -> Int {
        return (L10n.isChinese ? 3 : 4) + (minefield ? 1 : 0)
    }

    /// `texts` (rendered in the shown language) at the sentence's smallest scale, 0.85 of the body font.
    @MainActor
    private func checkSentences(_ texts: Set<String>, minefield: Bool, slot: String, language: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        let font: UIFont = UIFont.systemFont(ofSize: L10nFitTests.size(UIFont.TextStyle.body) * 0.85)
        let width: CGFloat = L10nFitTests.panelWidth(minefield: minefield)
        let limit: Int = L10nFitTests.maxLines(minefield: minefield)
        var most: Int = 0
        var misfits: [String] = []
        for text in texts.sorted() {
            let lines: Int = L10nFitTests.lineCount(text, font, width: width)
            most = max(most, lines)
            if lines > limit {
                misfits.append("\(lines) lines (\(text.count) characters): '" + text + "'")
            }
        }
        XCTAssertGreaterThan(most, 1, "no sentence wraps in " + language, file: file, line: line)
        print("[l10n-fit] " + language + " " + slot + ": at most \(most) of \(limit) lines")
        report(misfits, checked: texts.count, slot: slot, language: language, file: file, line: line)
    }

    /// Classic and Killer: every step of the sample traces (`ExplainL10nTests.corpus()`, the E6 fixture), explained with
    /// the killer extras as the app does, the hand-built steps, and the answer and mistake cards.
    @MainActor
    func testExplainSentencesFitThePanel() {
        var facts: [(SolveStep, StepEvidence, [Cage])] = [
            (L10nGoldens.cageStep, L10nGoldens.cageEvidence, []),
            (L10nGoldens.nakedStep, L10nGoldens.nakedEvidence, []),
            (L10nGoldens.hiddenStep, L10nGoldens.plainEvidence([26]), []),
            (L10nGoldens.trialStep, L10nGoldens.plainEvidence([15]), []),
        ]
        for (name, puzzle) in ExplainL10nTests.corpus() + [("killerE6", SamplePuzzles.killerE6)] {
            guard let trace = Explainer.trace(puzzle: puzzle, killerExtras: true) else {
                XCTFail(name + ": no trace")
                continue
            }
            for (index, step) in trace.steps.enumerated() {
                let board: BoardSnapshot = trace.board(before: index)
                facts.append((step, StepEvidence.make(step: step, board: board, cages: puzzle.cages), puzzle.cages))
            }
        }
        for language in L10n.supported {
            L10n.use(language: language)
            var texts: Set<String> = [
                S.explainGoal(80, digit: 5, voice: S.ExplainVoice.visible), S.explainMistake([80]),
                S.explainMistake([1, 2, 3]), S.explainUnavailable,
            ]
            for (step, evidence, cages) in facts {
                texts.insert(S.explainSentence(step, evidence: evidence, cages: cages))
            }
            checkSentences(texts, minefield: false, slot: "explain sentence", language: language)
        }
    }

    /// Minefield: one step per sentence form (`MineL10nTests.samples()`) and the mistake cards.
    @MainActor
    func testMineExplainSentencesFitThePanel() {
        let steps: [MineStep] = MineL10nTests.samples().map { (sample: MineL10nTests.Sample) -> MineStep in sample.step }
        for language in L10n.supported {
            L10n.use(language: language)
            var texts: Set<String> = [S.mineExplainMistake([80]), S.mineExplainMistake([19, 28, 30])]
            for step in steps {
                texts.insert(S.mineExplainSentence(step))
            }
            checkSentences(texts, minefield: true, slot: "minefield explain sentence", language: language)
        }
    }

    // MARK: - Explain title row

    /// Width left for the title in `ExplainPanelChrome.header` (spacing 8, spacer at least 4): the 「教学 ›」 chip (semibold
    /// subheadline, 8 pt padding on both sides), the 36 pt source button and the counter keep their size.
    @MainActor
    private static func titleWidth(minefield: Bool, chip: Bool, counter: String?) -> CGFloat {
        let small: CGFloat = size(UIFont.TextStyle.subheadline)
        // After the title: the spacer and the source button.
        var others: [CGFloat] = [4, 36]
        if chip {
            let font: UIFont = UIFont.systemFont(ofSize: small, weight: UIFont.Weight.semibold)
            others.append(width(S.explainLessonChip, font) + 2 * 8)
        }
        if let text = counter {
            others.append(width(text, UIFont.monospacedDigitSystemFont(ofSize: small, weight: UIFont.Weight.regular)))
        }
        let taken: CGFloat = others.reduce(0, +)
        let gaps: CGFloat = 8 * CGFloat(others.count)
        return panelWidth(minefield: minefield) - taken - gaps
    }

    /// Technique names (headline, down to 0.8) next to the chip, when a lesson teaches the technique, and a two-digit
    /// counter; the cards without a step have neither.
    @MainActor
    func testExplainTitleRowFits() {
        checkSlots("explain title") { () -> [Slot] in
            // (name, title, width left for it)
            var titles: [(String, String, CGFloat)] = []
            for technique in Technique.allCases {
                let room: CGFloat = L10nFitTests.titleWidth(minefield: false,
                                                            chip: LessonCatalog.entry(for: technique) != nil,
                                                            counter: S.explainCounter(88, of: 88))
                titles.append((technique.rawValue, S.techniqueName(technique, houses: [House.row(0)]), room))
                if technique == Technique.ruleOf45Multi {
                    titles.append((technique.rawValue + " columns",
                                   S.techniqueName(technique, houses: [House.column(0)]), room))
                }
            }
            let plain: CGFloat = L10nFitTests.titleWidth(minefield: false, chip: false, counter: nil)
            titles.append(("loading", S.explainTitle, plain))
            titles.append(("mistake", S.explainMistakeTitle, plain))
            titles.append(("answer", S.explainNextDigit, plain))
            let mine: CGFloat = L10nFitTests.titleWidth(minefield: true, chip: false, counter: nil)
            for technique in MineTechnique.allCases {
                titles.append(("mine " + technique.rawValue, S.mineTechniqueName(technique), mine))
            }
            titles.append(("mine mistake", S.mineExplainMistakeTitle, mine))
            let font: UIFont = L10nFitTests.headline()
            return titles.map { (title: (String, String, CGFloat)) -> Slot in
                Slot(name: title.0, text: title.1, natural: L10nFitTests.width(title.1, font), available: title.2,
                     scale: 0.8)
            }
        }
    }

    // MARK: - Learn list

    /// Lesson titles (`LearnLessonRow`: body, one line, no scaling) between the 28 pt number badge and the card count,
    /// with the chevron (at most 10 pt), four gaps of 12 pt and a spacer of at least 8 pt.
    @MainActor
    func testLearnListTitlesFit() {
        let gaps: CGFloat = 4 * 12
        let fixed: CGFloat = 28 + 10 + 8 + gaps
        let room: CGFloat = L10nFitTests.listRowWidth - fixed
        checkSlots("learn list title") { () -> [Slot] in
            let body: UIFont = UIFont.systemFont(ofSize: L10nFitTests.size(UIFont.TextStyle.body))
            let small: UIFont = UIFont.monospacedDigitSystemFont(
                ofSize: L10nFitTests.size(UIFont.TextStyle.subheadline), weight: UIFont.Weight.regular)
            var slots: [Slot] = []
            for section in LearnListView.sections() {
                for row in section.rows {
                    let count: CGFloat = L10nFitTests.width(S.lessonCardCount(row.cardCount), small)
                    slots.append(Slot(name: row.lesson.rawValue, text: row.title,
                                      natural: L10nFitTests.width(row.title, body), available: room - count,
                                      scale: 1))
                }
            }
            return slots
        }
    }

    // MARK: - Home

    private static func homeMetrics() -> HomeMetrics {
        return HomeMetrics(size: homeSize, accessibilitySize: false, compactHero: true)
    }

    /// Mode names in a third of the home switch (`GlassModeSwitch`: headline, down to 0.7; 4 pt padding).
    @MainActor
    func testHomeModeSwitchFits() {
        let segment: CGFloat = (L10nFitTests.homeMetrics().contentWidth - 2 * 4) / 3
        checkSlots("home mode switch") { () -> [Slot] in
            let font: UIFont = L10nFitTests.headline()
            return GameMode.allCases.map { (mode: GameMode) -> Slot in
                let text: String = S.modeName(mode)
                return Slot(name: mode.rawValue, text: text, natural: L10nFitTests.width(text, font),
                            available: segment, scale: 0.7)
            }
        }
    }

    /// Names on the home tiles (headline, down to 0.7), two tiles in a row with 16 pt padding: next to the progress ring
    /// (at most 48 pt), next to the 自定义 icon (about 20 pt), after 「∞」; stack spacing 8 (6 after 「∞」), spacer at least 4.
    @MainActor
    func testHomeTileNamesFit() {
        let metrics: HomeMetrics = L10nFitTests.homeMetrics()
        let tile: CGFloat = (metrics.contentWidth - metrics.rowGap) / 2
        let inner: CGFloat = tile - 2 * 16
        let gaps: CGFloat = 2 * 8 + 4
        let besideRing: CGFloat = inner - gaps - 48
        let besideIcon: CGFloat = inner - gaps - 20
        checkSlots("home tile") { () -> [Slot] in
            let font: UIFont = L10nFitTests.headline()
            let bold: UIFont = UIFont.systemFont(ofSize: font.pointSize, weight: UIFont.Weight.bold)
            var slots: [Slot] = Preset.allCases.map { (preset: Preset) -> Slot in
                let text: String = S.presetName(preset)
                return Slot(name: preset.rawValue, text: text, natural: L10nFitTests.width(text, font),
                            available: besideRing, scale: 0.7)
            }
            slots.append(Slot(name: "custom", text: S.custom, natural: L10nFitTests.width(S.custom, font),
                              available: besideIcon, scale: 0.7))
            let symbol: CGFloat = L10nFitTests.width(S.infinitySymbol, bold)
            slots.append(Slot(name: "infinite", text: S.infinite, natural: L10nFitTests.width(S.infinite, font),
                              available: inner - symbol - 6, scale: 0.7))
            return slots
        }
    }

    // MARK: - More

    /// The appearance row of 「更多」 (`MoreView.appearanceRow`): the segmented picker keeps its size (`fixedSize`, equal
    /// segments as wide as the widest label), so long labels squeeze the row's own title (body, down to 0.7) after the
    /// 28 pt icon; three gaps of 12 pt and a spacer of at least 8 pt.
    @MainActor
    func testAppearanceRowFits() {
        let gaps: CGFloat = 3 * 12
        let fixed: CGFloat = 28 + 8 + gaps
        let room: CGFloat = L10nFitTests.listRowWidth - fixed
        checkSlots("appearance row") { () -> [Slot] in
            let labels: [String] = [S.appearanceAuto, S.appearanceLight, S.appearanceDark]
            let picker: CGFloat = UISegmentedControl(items: labels).intrinsicContentSize.width
            XCTAssertGreaterThan(picker, 0, "no width for the picker in " + L10n.language)
            let body: UIFont = UIFont.systemFont(ofSize: L10nFitTests.size(UIFont.TextStyle.body))
            return [Slot(name: "picker " + labels.joined(separator: " / "), text: S.appearance,
                         natural: L10nFitTests.width(S.appearance, body), available: room - picker, scale: 0.7)]
        }
    }
}
