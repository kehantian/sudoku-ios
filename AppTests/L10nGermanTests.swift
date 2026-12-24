import XCTest
import SudokuCore
@testable import Sudoku

/// German at run time (i18n plan §5 and §8, slice S4): sample sentences for the points where German grammar meets the
/// way the app builds its texts. Case and gender of the inserted fragments, the verb after 「Dann」 / 「Nach … Schritten」,
/// one / other, the spaces of joined texts, large numbers and dates. The samples are catalog values with the facts
/// filled in; the drafts are `needs_review` until KT approves the language, so a reviewed wording changes here too. The
/// form of every sentence in every language is checked by `ExplainL10nTests`, `ExplainE6Tests` and `MineL10nTests`, the
/// length by `L10nFitTests`.
final class L10nGermanTests: XCTestCase {

    override func setUp() {
        super.setUp()
        L10n.use(language: "de")
    }

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - Joined texts

    /// Every explain sentence of the sample puzzles, shown and spoken, and every minefield form: no double space, none
    /// before punctuation or at the ends, one after it, a capital letter (or a number: 「4er-Käfig」) first and a full
    /// stop last.
    func testJoinedSentencesAreClean() {
        var texts: Set<String> = [S.explainMistake([37]), S.explainMistake([1, 2, 3]), S.mineExplainMistake([28]),
                                  S.mineExplainMistake([19, 28, 30]), S.explainUnavailable]
        for cell in [0, 40, 80] {
            texts.insert(S.explainGoal(cell, digit: 5, voice: S.ExplainVoice.visible))
        }
        for (name, puzzle) in ExplainL10nTests.corpus() + [("killerE6", SamplePuzzles.killerE6)] {
            guard let trace = Explainer.trace(puzzle: puzzle, killerExtras: true) else {
                XCTFail(name + ": no trace")
                continue
            }
            for (index, step) in trace.steps.enumerated() {
                let evidence: StepEvidence = StepEvidence.make(step: step, board: trace.board(before: index),
                                                               cages: puzzle.cages)
                texts.insert(S.explainSentence(step, evidence: evidence, cages: puzzle.cages))
                texts.insert(S.explainSpokenSentence(step, evidence: evidence, cages: puzzle.cages))
            }
        }
        for sample in MineL10nTests.samples() {
            texts.insert(S.mineExplainSentence(sample.step))
        }
        XCTAssertGreaterThan(texts.count, 500)
        var failures: [String] = []
        for text in texts {
            if let problem = L10nGermanTests.spacingProblem(text) {
                failures.append(problem + ": '" + text + "'")
            } else if !L10nGermanTests.isSentence(text) {
                failures.append("not a sentence: '" + text + "'")
            }
        }
        XCTAssertEqual(failures.count, 0, failures.sorted().prefix(10).joined(separator: "\n"))
    }

    private static func spacingProblem(_ text: String) -> String? {
        if text.contains("  ") {
            return "double space"
        }
        if text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines) != text {
            return "space at an end"
        }
        for mark in [" .", " ,", " ;", " :", " !", " ?", " )", "( ", "..", ".,", ",."] {
            if text.contains(mark) {
                return "'" + mark + "'"
            }
        }
        if text.range(of: "[.,;:!?)][A-Za-zÄÖÜäöü]", options: String.CompareOptions.regularExpression) != nil {
            return "no space after punctuation"
        }
        return nil
    }

    private static func isSentence(_ text: String) -> Bool {
        guard let first = text.first, let last = text.last else { return false }
        return (first.isUppercase || first.isNumber) && last == "."
    }

    /// The parts of a Killer sentence: cage and filled digits, the reason, the combinations, what goes. 「darin schon 7」
    /// and not 「26, 7 …」, which reads as a decimal number.
    func testCageSentence() {
        XCTAssertEqual(S.explainSentence(L10nGoldens.cageStep, evidence: L10nGoldens.cageEvidence, cages: []),
                       "4er-Käfig, Summe 26, darin schon 7: Rest 19. Möglich ist ohne 7 nur 5+6+8, 4+6+9 oder 2+8+9. "
                       + "Nichts davon hat 1 oder 3: Streiche 1 und 3 in den 3 Zellen.")
    }

    // MARK: - Case and gender

    /// 「derselben Zeile」, 「derselben Spalte」, but 「demselben Block」 (`explain.cageClash.kind.*`), from the shared cage
    /// clash of `killerE6` (step 47, a box) told for all three kinds of unit.
    func testCageClashInTheSameUnit() throws {
        let puzzle: Puzzle = SamplePuzzles.killerE6
        let trace = try XCTUnwrap(Explainer.trace(puzzle: puzzle, killerExtras: true))
        XCTAssertGreaterThan(trace.steps.count, 47)
        let step: SolveStep = trace.steps[47]
        XCTAssertEqual(step.technique, Technique.cageClash)
        let made: StepEvidence = StepEvidence.make(step: step, board: trace.board(before: 47), cages: puzzle.cages)
        let clash: CageClashFacts = try XCTUnwrap(made.cageClash)
        let units: [(House, String)] = [(House.row(0), "derselben Zeile"), (House.column(0), "derselben Spalte"),
                                        (House.box(0), "demselben Block")]
        for (unit, words) in units {
            let facts = CageClashFacts(cage: clash.cage, other: clash.other, unit: unit, required: clash.required,
                                       dropped: clash.dropped, kept: clash.kept)
            let evidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                        changed: made.changed, cage: made.cage, region: nil, cageClash: facts)
            XCTAssertEqual(S.explainSentence(step, evidence: evidence, cages: puzzle.cages),
                           "Ein 4er-Käfig (Summe 20) in " + words + " ist nur 3+4+5+8 oder 1+5+6+8, immer mit 5. "
                           + "Also ist dieser 3er-Käfig (Summe 9) nicht 1+3+5: Streiche 5 in 2 Zellen.")
        }
    }

    /// 「in dieser Zeile」, 「in dieser Spalte」, 「in diesem Block」, 「in diesen zwei Zeilen」 (`explain.region.this.*`) in
    /// the rule of 45.
    func testRuleOf45NamesItsRegion() {
        let line: [Int] = [14, 9, 15]
        let regions: [([House], [Int], String)] = [
            ([House.row(3)], line, "Die 9 Zellen von Zeile 4 ergeben 45. Ganz in dieser Zeile: "
             + "Käfige 14, 9 und 15 (Summe 38). Für Zeile 4, Spalte 7 bleibt 45 − 38 = 7."),
            ([House.column(6)], line, "Die 9 Zellen von Spalte 7 ergeben 45. Ganz in dieser Spalte: "
             + "Käfige 14, 9 und 15 (Summe 38). Für Zeile 4, Spalte 7 bleibt 45 − 38 = 7."),
            ([House.box(5)], line, "Die 9 Zellen von Block 6 ergeben 45. Ganz in diesem Block: "
             + "Käfige 14, 9 und 15 (Summe 38). Für Zeile 4, Spalte 7 bleibt 45 − 38 = 7."),
            ([House.row(2), House.row(3)], [21, 20, 19, 13, 10],
             "Die 18 Zellen von Zeilen 3–4 ergeben 90. Ganz in diesen zwei Zeilen: "
             + "5 Käfige (Summe 83). Für Zeile 4, Spalte 7 bleibt 90 − 83 = 7."),
        ]
        for (houses, sums, text) in regions {
            // Only the sums are named; which cells the cages have does not matter here.
            let cages: [Cage] = sums.enumerated().map { (k: Int, sum: Int) -> Cage in Cage(cells: [k], sum: sum) }
            let step = SolveStep(technique: Technique.ruleOf45, variant: StepVariant.innie,
                                 placements: [CellDigit(cell: 33, digit: 7)], eliminations: [], cells: [33],
                                 digits: L10nGoldens.mask([7]), houses: houses)
            let region = RegionFacts(houses: houses, total: 45 * houses.count, insideCages: Array(cages.indices),
                                     insideSum: sums.reduce(0, +), touchingCages: [], touchingSum: 0, filledInside: 0,
                                     filledOutside: 0)
            let evidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                        changed: [33], cage: nil, region: region)
            XCTAssertEqual(S.explainSentence(step, evidence: evidence, cages: cages), text)
        }
    }

    /// Units have no article (「Zeile 3」, 「Spalte 7」, 「Block 5」), lists take the plural, and the subject of a minefield
    /// sentence sets its verb.
    func testMinefieldSentences() throws {
        let expected: [(String, String)] = [
            ("unit.mines column",
             "Spalte 1 braucht noch 2 Minen und hat genau so viele ungeklärte Zellen (Zeilen 8 und 9). Jede davon ist "
             + "also eine Mine."),
            ("clue.mines one",
             "Die 2 in Zeile 3, Spalte 3 braucht noch 1 Mine und hat genau so viele ungeklärte Nachbarzellen (Zeile 4, "
             + "Spalte 2). Jede davon ist also eine Mine."),
            ("overlap both",
             "Zeile 3 und die Umgebung von Zeile 2, Spalte 2 teilen sich Zeile 3, Spalten 1 und 2 mit genau 1 Mine. "
             + "Rest: erste Gruppe sicher (Spalte 6), zweite Mine (Zeile 1, Spalte 2)."),
            ("region band safe",
             "Zeilen 1 und 2 brauchen noch 2 Minen; Blöcke 1 und 2 enthalten alle möglichen Plätze dafür und brauchen "
             + "selbst nicht mehr. Der Rest dort ist also sicher: Zeile 3, Spalte 1."),
        ]
        for (name, text) in expected {
            XCTAssertEqual(try L10nGermanTests.mineSentence(name), text, name)
        }
        XCTAssertEqual(S.explainHouseName(House.row(2)), "Zeile 3")
        XCTAssertEqual(S.explainHouseName(House.column(6)), "Spalte 7")
        XCTAssertEqual(S.explainHouseName(House.box(4)), "Block 5")
    }

    private static func mineSentence(_ name: String) throws -> String {
        let sample = try XCTUnwrap(MineL10nTests.samples().first { (s: MineL10nTests.Sample) -> Bool in s.name == name },
                                   name)
        return S.mineExplainSentence(sample.step)
    }

    // MARK: - Verb position

    /// The failure fragments start with their verb, which follows 「Dann」 (nothing derived) or 「Nach … Schritten」.
    func testTrialVerbComesFirst() throws {
        XCTAssertEqual(S.explainSentence(L10nGoldens.trialStep, evidence: L10nGoldens.plainEvidence([15]), cages: []),
                       "Angenommen, Zeile 2, Spalte 7 ist 9: Nach 12 Schritten hat Zeile 5, Spalte 4 keine mögliche Zahl "
                       + "mehr. Also war die Annahme falsch: Streiche die 9.")
        XCTAssertEqual(L10nGermanTests.trial(chain: 1, cell: nil, house: House.row(2)),
                       "Angenommen, Zeile 2, Spalte 7 ist 9: Nach 1 Schritt hat Zeile 3 für eine Zahl keinen Platz mehr. "
                       + "Also war die Annahme falsch: Streiche die 9.")
        XCTAssertEqual(L10nGermanTests.trial(chain: 0, cell: 39, house: nil),
                       "Angenommen, Zeile 2, Spalte 7 ist 9: Dann hat Zeile 5, Spalte 4 sofort keine mögliche Zahl mehr. "
                       + "Also war die Annahme falsch: Streiche die 9.")
        XCTAssertEqual(L10nGermanTests.trial(chain: 0, cell: nil, house: nil),
                       "Angenommen, Zeile 2, Spalte 7 ist 9: Dann entsteht sofort ein Widerspruch. "
                       + "Also war die Annahme falsch: Streiche die 9.")
        XCTAssertEqual(try L10nGermanTests.mineSentence("trial asMine now"),
                       "Angenommen, Zeile 3, Spalte 2 ist eine Mine: Dann hat Zeile 3 zu viele Minen. "
                       + "Also war die Annahme falsch: Die Zelle ist sicher.")
        XCTAssertEqual(try L10nGermanTests.mineSentence("trial asMine chain"),
                       "Angenommen, Zeile 3, Spalte 2 ist eine Mine: Nach 3 Schritten bekommt die Umgebung von Zeile 2, "
                       + "Spalte 2 nicht mehr genug Minen. Also war die Annahme falsch: Die Zelle ist sicher.")
    }

    /// r2c7 = 9 tried: what breaks, after `chain` derived steps.
    private static func trial(chain: Int, cell: Int?, house: House?) -> String {
        let facts = TrialFacts(assumption: CellDigit(cell: 15, digit: 9), chain: chain, deadCell: cell, deadHouse: house)
        let step = SolveStep(technique: Technique.trial, variant: StepVariant.plain, placements: [],
                             eliminations: [CellDigit(cell: 15, digit: 9)], cells: [15],
                             digits: L10nGoldens.mask([9]), houses: [], trial: facts)
        return S.explainSentence(step, evidence: L10nGoldens.plainEvidence([15]), cages: [])
    }

    // MARK: - One and other

    /// 「1 weiteren Zelle」 / 「3 weiteren Zellen」 (dative, after 「in」), and the plain counts.
    func testPlurals() {
        XCTAssertEqual(L10nGermanTests.pair(removedColumns: [5]),
                       "In Zeile 7, Spalten 7 und 9 bleiben nur 3 und 4. Sie füllen diese beiden Zellen, also streiche "
                       + "3 und 4 in 1 weiteren Zelle von Zeile 7 (Spalte 6).")
        XCTAssertEqual(L10nGermanTests.pair(removedColumns: [2, 4, 5]),
                       "In Zeile 7, Spalten 7 und 9 bleiben nur 3 und 4. Sie füllen diese beiden Zellen, also streiche "
                       + "3 und 4 in 3 weiteren Zellen von Zeile 7 (Spalten 3, 5 und 6).")
        XCTAssertEqual(S.lessonCardCount(1), "1 Karte")
        XCTAssertEqual(S.lessonCardCount(3), "3 Karten")
        XCTAssertEqual(S.lessonRowLabel("Paar", cards: 1), "Paar, 1 Karte")
        XCTAssertEqual(S.lessonRowLabel("Paar", cards: 5), "Paar, 5 Karten")
        XCTAssertEqual(S.practicePartial(1), "Richtig, noch 1 Zelle.")
        XCTAssertEqual(S.practicePartial(3), "Richtig, noch 3 Zellen.")
        XCTAssertEqual(S.explainCounterSpoken(0, of: 1), "1 Schritt")
        XCTAssertEqual(S.explainCounterSpoken(0, of: 41), "41 Schritte")
    }

    /// The naked pair 3, 4 in r7c7 and r7c9; the cells of row 7 in these columns (0-based) lose both digits.
    private static func pair(removedColumns: [Int]) -> String {
        var eliminations: [CellDigit] = []
        for column in removedColumns {
            eliminations.append(CellDigit(cell: 54 + column, digit: 3))
            eliminations.append(CellDigit(cell: 54 + column, digit: 4))
        }
        let step = SolveStep(technique: Technique.pair, variant: StepVariant.naked, placements: [],
                             eliminations: eliminations, cells: [60, 62], digits: L10nGoldens.mask([3, 4]),
                             houses: [House.row(6)])
        return S.explainSentence(step, evidence: L10nGoldens.plainEvidence([]), cages: [])
    }

    // MARK: - Numbers and dates

    /// 10¹² is a Billion and 10²¹ a Trilliarde in German; digits are grouped with a point, decimals take a comma.
    func testLargeNumbers() throws {
        let count: [String] = LessonCopy.texts(LessonID.count)
        XCTAssertEqual(count.count, 4)
        XCTAssertTrue(count[0].contains("6,7 Trilliarden"), count[0])
        XCTAssertTrue(count[1].contains("800 Milliarden") && count[1].contains("15.000"), count[1])
        XCTAssertTrue(count[2].contains("1,2 Billionen"), count[2])
        XCTAssertTrue(count[3].contains("5,5 Milliarden"), count[3])
        XCTAssertEqual(S.figureSummary("count.ess"), "5.472.730.538 Gitter")
        XCTAssertEqual(S.solvedCount(1_000), "Gelöst: 1.000")
        XCTAssertEqual(MathFigures.number(1_296), "1.296")
        XCTAssertEqual(MathFigures.scientific(LessonMath.filledGrids), "≈ 6,7 × 10²¹")
        // No number keeps the English grouping, which German reads as a decimal.
        for id in LessonID.allCases {
            for text in LessonCopy.texts(id) {
                XCTAssertNil(text.range(of: "[0-9],[0-9]{3}", options: String.CompareOptions.regularExpression), text)
            }
        }
    }

    /// 「d. MMM」: day first, with a point. How the system shortens a month (「Nov.」) is not pinned here.
    func testDates() {
        var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? TimeZone.current
        let day: Date = L10nGoldens.date(calendar, 2025, 11, 28, 0)
        let sameYear: Date = L10nGoldens.date(calendar, 2025, 12, 4, 12)
        let nextYear: Date = L10nGoldens.date(calendar, 2026, 12, 4, 12)
        let short: String = S.historyDayTitle(day, now: sameYear, calendar: calendar)
        let long: String = S.historyDayTitle(day, now: nextYear, calendar: calendar)
        print("[l10n] German dates: '" + short + "', '" + long + "'")
        XCTAssertTrue(short.hasPrefix("28. Nov"), short)
        XCTAssertFalse(short.contains("2025"), short)
        XCTAssertTrue(long.hasPrefix("28. Nov") && long.hasSuffix(" 2025"), long)
        XCTAssertEqual(S.historyDayTitle(L10nGoldens.date(calendar, 2025, 12, 4, 0), now: sameYear, calendar: calendar),
                       "Heute")
        XCTAssertEqual(S.historyDayTitle(L10nGoldens.date(calendar, 2025, 12, 3, 0), now: sameYear, calendar: calendar),
                       "Gestern")
    }
}
