import XCTest
import SudokuCore
@testable import Sudoku

/// French at run time (i18n plan §4, §5 and §8, slice S5): sample sentences for the points where French grammar and
/// typography meet the way the app builds its texts. 0 and 1 share the form `one`, which therefore shows its number;
/// units bring their own article (「la ligne 3」, 「les lignes 1 et 2」), so no sentence puts 「à」 or 「de」 before one that
/// can be plural or masculine; 「ni」 in negative lists; the no-break space before : ; ! ?; the spaces of joined texts,
/// large numbers and dates. The samples are catalog values with the facts filled in; the drafts are `needs_review`
/// until KT approves the language, so a reviewed wording changes here too. The form of every sentence in every
/// language is checked by `ExplainL10nTests`, `ExplainE6Tests` and `MineL10nTests`, the length by `L10nFitTests`.
final class L10nFrenchTests: XCTestCase {

    override func setUp() {
        super.setUp()
        L10n.use(language: "fr")
    }

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    /// `text` with the no-break space (U+00A0) French needs before : ; ! ?, so the expected texts below stay readable.
    static func typeset(_ text: String) -> String {
        var result: String = text
        for mark in [":", ";", "!", "?"] {
            result = result.replacingOccurrences(of: " " + mark, with: "\u{00A0}" + mark)
        }
        return result
    }

    private func check(_ text: String, _ expected: String, _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(text, L10nFrenchTests.typeset(expected), message, line: line)
    }

    // MARK: - Joined texts

    /// Every explain sentence of the sample puzzles, shown and spoken, and every minefield form: no double space, none
    /// at the ends, a no-break space before : ; ! ? and none before other marks, one after each, no 「à le」 or 「de les」,
    /// a capital letter (or a number: 「3 saisies …」) first and a full stop last.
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
            if let problem = L10nFrenchTests.typographyProblem(text) {
                failures.append(problem + ": '" + text + "'")
            } else if !L10nFrenchTests.isSentence(text) {
                failures.append("not a sentence: '" + text + "'")
            }
        }
        XCTAssertEqual(failures.count, 0, failures.sorted().prefix(10).joined(separator: "\n"))
    }

    private static func typographyProblem(_ text: String) -> String? {
        if text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines) != text {
            return "space at an end"
        }
        for mark in [" .", " ,", " )", "( ", "\u{00A0}.", "\u{00A0},", "\u{00A0})", "..", ".,", ",."] {
            if text.contains(mark) {
                return "'" + mark + "'"
            }
        }
        let patterns: [(String, String)] = [
            ("double space", "[ \u{00A0}]{2}"),
            ("no no-break space before : ; ! ?", "[^\u{00A0}][:;!?]"),
            ("no space after punctuation", "[.,;:!?)][A-Za-zÀ-ÿ]"),
            ("'à' or 'de' before 'le' or 'les'", "\\b(à|de) (le|les)\\b"),
        ]
        for (name, pattern) in patterns
        where text.range(of: pattern, options: String.CompareOptions.regularExpression) != nil {
            return name
        }
        return nil
    }

    private static func isSentence(_ text: String) -> Bool {
        guard let first = text.first, let last = text.last else { return false }
        return (first.isUppercase || first.isNumber) && last == "."
    }

    /// The no-break space of the interface: before a colon, the percent sign, and ! ? in titles.
    func testNoBreakSpaces() {
        XCTAssertEqual(S.timeLabel("05:12"), "Temps\u{00A0}: 05:12")
        XCTAssertEqual(S.percent(0.62), "62\u{00A0}%")
        XCTAssertEqual(S.completedTitle, "Grille réussie\u{00A0}!")
        XCTAssertEqual(S.restartConfirmTitle, "Recommencer cette partie\u{00A0}?")
        XCTAssertEqual(S.mineRemaining(27), "Restantes\u{00A0}: 27")
        for id in LessonID.allCases {
            for text in LessonCopy.texts(id) + [LessonCopy.title(id)] {
                XCTAssertNil(L10nFrenchTests.typographyProblem(text), "\(id): " + text)
            }
        }
    }

    /// The parts of a Killer sentence: cage and filled digits, the reason, the combinations, what goes. The cells and
    /// the sum are named apart, and the digits go 「dans les 3 cases」: 「1 des 3 cases」 reads as a number of cells.
    func testCageSentence() {
        check(S.explainSentence(L10nGoldens.cageStep, evidence: L10nGoldens.cageEvidence, cages: []),
              "Cage de 4 cases (somme 26) avec déjà 7 : reste 19 pour 3 cases. Seuls choix hors 7 : 5+6+8, 4+6+9 ou "
              + "2+8+9. Aucun n’a 1 ni 3 : éliminez 1 et 3 dans les 3 cases.")
    }

    /// 「ni」 in the negative lists (`list.or.*`), which reads right after 「aucun n’a」 for one digit, two and more; 「et」
    /// and 「ou」 elsewhere.
    func testLists() {
        XCTAssertEqual(S.explainDigitPhraseOr([4]), "4")
        XCTAssertEqual(S.explainDigitPhraseOr([1, 3]), "1 ni 3")
        XCTAssertEqual(S.explainDigitPhraseOr([4, 8, 9]), "4, 8 ni 9")
        XCTAssertEqual(S.explainDigitPhrase([1, 3]), "1 et 3")
        XCTAssertEqual(S.explainDigitList([2, 5, 7]), "2, 5 et 7")
        XCTAssertEqual(S.explainComboList([L10nGoldens.mask([1, 9]), L10nGoldens.mask([2, 8])]), "1+9 ou 2+8")
        XCTAssertEqual(S.explainHouseList([House.row(0), House.column(6), House.box(4)]),
                       "la ligne 1, la colonne 7 et la région 5")
    }

    // MARK: - Articles and gender

    /// 「la même ligne」, 「la même colonne」, 「la même région」 (`explain.cageClash.kind.*`), from the shared cage clash of
    /// `killerE6` (step 47, a box) told for all three kinds of unit.
    func testCageClashInTheSameUnit() throws {
        let puzzle: Puzzle = SamplePuzzles.killerE6
        let trace = try XCTUnwrap(Explainer.trace(puzzle: puzzle, killerExtras: true))
        XCTAssertGreaterThan(trace.steps.count, 47)
        let step: SolveStep = trace.steps[47]
        XCTAssertEqual(step.technique, Technique.cageClash)
        let made: StepEvidence = StepEvidence.make(step: step, board: trace.board(before: 47), cages: puzzle.cages)
        let clash: CageClashFacts = try XCTUnwrap(made.cageClash)
        let units: [(House, String)] = [(House.row(0), "la même ligne"), (House.column(0), "la même colonne"),
                                        (House.box(0), "la même région")]
        for (unit, words) in units {
            let facts = CageClashFacts(cage: clash.cage, other: clash.other, unit: unit, required: clash.required,
                                       dropped: clash.dropped, kept: clash.kept)
            let evidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                        changed: made.changed, cage: made.cage, region: nil, cageClash: facts)
            check(S.explainSentence(step, evidence: evidence, cages: puzzle.cages),
                  "Dans " + words + ", une autre cage (4 cases, somme 20) n’a que 3+4+5+8 ou 1+5+6+8, toujours avec 5. "
                  + "Cette cage (3 cases, somme 9) n’est donc pas 1+3+5 : éliminez 5 dans 2 cases.")
        }
    }

    /// 「dans cette ligne」, 「dans cette colonne」, 「dans cette région」, 「dans ces deux lignes」 (`explain.region.this.*`)
    /// in the rule of 45, and the article of the region: 「la région 6」, 「les lignes 3 à 4」.
    func testRuleOf45NamesItsRegion() {
        let line: [Int] = [14, 9, 15]
        let cages: String = "cages de 14, 9 et 15 (total 38). En ligne 4, colonne 7, il reste 45 − 38 = 7."
        let regions: [([House], [Int], String)] = [
            ([House.row(3)], line, "Dans la ligne 4, les 9 cases font 45. Entièrement dans cette ligne : " + cages),
            ([House.column(6)], line,
             "Dans la colonne 7, les 9 cases font 45. Entièrement dans cette colonne : " + cages),
            ([House.box(5)], line, "Dans la région 6, les 9 cases font 45. Entièrement dans cette région : " + cages),
            ([House.row(2), House.row(3)], [21, 20, 19, 13, 10],
             "Dans les lignes 3 à 4, les 18 cases font 90. Entièrement dans ces deux lignes : 5 cages (total 83). "
             + "En ligne 4, colonne 7, il reste 90 − 83 = 7."),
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
            check(S.explainSentence(step, evidence: evidence, cages: cages), text)
        }
    }

    /// Units have their article (「la ligne 3」, 「les régions 1 et 2」), a clue is masculine (「le 2」, 「autour de lui」,
    /// 「qu’il a」), and the subject sets the verb and 「ses」 / 「leurs」. 交叠 names the shared cells and each side's own.
    func testMinefieldSentences() throws {
        let expected: [(String, String)] = [
            ("unit.mines column",
             "La colonne 1 demande encore 2 mines, exactement autant qu’elle a de cases indéterminées (lignes 8 et 9). "
             + "Chacune est donc une mine."),
            ("clue.mines one",
             "Le 2 en ligne 3, colonne 3 demande encore 1 mine autour de lui, exactement autant qu’il a de voisines "
             + "indéterminées (ligne 4, colonne 2). Chacune est donc une mine."),
            ("overlap both",
             "A : la ligne 3. B : le voisinage de la case ligne 2, colonne 2. En commun (1 mine en tout) : ligne 3, "
             + "colonnes 1 et 2. A seul (sûr) : colonne 6. B seul (mine) : ligne 1, colonne 2."),
            ("region band safe",
             "Les lignes 1 et 2 demandent encore 2 mines, forcément dans les régions 1 et 2, qui n’en demandent pas "
             + "plus. Les autres cases indéterminées y sont donc sûres : ligne 3, colonne 1."),
            ("cases safe, one constraint",
             "Si l’on ne regarde que le 2 en ligne 5, colonne 5, il y a seulement 3 façons de placer les mines ici "
             + "(ces 4 cases). Toujours sûr : ligne 6, colonne 4."),
        ]
        for (name, text) in expected {
            check(try L10nFrenchTests.mineSentence(name), text, name)
        }
        XCTAssertEqual(S.explainHouseName(House.row(2)), "la ligne 3")
        XCTAssertEqual(S.explainHouseName(House.column(6)), "la colonne 7")
        XCTAssertEqual(S.explainHouseName(House.box(4)), "la région 5")
    }

    private static func mineSentence(_ name: String) throws -> String {
        let sample = try XCTUnwrap(MineL10nTests.samples().first { (s: MineL10nTests.Sample) -> Bool in s.name == name },
                                   name)
        return S.mineExplainSentence(sample.step)
    }

    // MARK: - Which cell, how many (lessons of the S4 review)

    /// 笼内枚举 of one candidate names the cell that loses it; the filled cage says how many cells are left, one or
    /// several.
    func testCageEnumerationNamesTheCell() {
        check(L10nFrenchTests.enumeration(filled: [2], empty: [20, 29, 30, 38], left: 21, removed: [8]),
              "Cage de 5 cases (somme 23) avec déjà 2 : reste 21 pour 4 cases. Éliminez le 8 en ligne 3, colonne 3 : "
              + "avec ce 8, il resterait 13 pour 3 autres cases, c’est impossible.")
        check(L10nFrenchTests.enumeration(filled: [], empty: [20, 29], left: 14, removed: [7]),
              "Cage de 2 cases, somme 14. Éliminez le 7 en ligne 3, colonne 3 : "
              + "avec ce 7, il resterait 7 pour 1 autre case, c’est impossible.")
        check(L10nFrenchTests.enumeration(filled: [2, 5], empty: [20], left: 9, removed: [7, 8]),
              "Cage de 3 cases (somme 16) avec déjà 2 et 5 : reste 9 pour 1 case. "
              + "Aucune combinaison avec un candidat rouge ne donne 9 : 2 candidats à éliminer.")
    }

    /// A cage with `filled` digits and `empty` cells that make `left`; the first empty cell loses `removed`.
    private static func enumeration(filled: [UInt8], empty: [Int], left: Int, removed: [UInt8]) -> String {
        let placed: Int = filled.reduce(0) { (sum: Int, d: UInt8) -> Int in sum + Int(d) }
        let facts = CageFacts(cage: 0, cellCount: filled.count + empty.count, total: placed + left, filled: filled,
                              emptyCells: empty, remaining: left, candidates: 0x1FF, allowed: [],
                              excludedByFilled: [], excludedByCandidates: [])
        let step = SolveStep(technique: Technique.cageEnumeration, variant: StepVariant.plain, placements: [],
                             eliminations: removed.map { (d: UInt8) -> CellDigit in CellDigit(cell: empty[0], digit: d) },
                             cells: empty, digits: 0, houses: [], cages: [0])
        let evidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                    changed: [empty[0]], cage: facts, region: nil)
        return S.explainSentence(step, evidence: evidence, cages: [])
    }

    /// 笼子必有数 of a partly filled cage: only the digit is tied to the unit, not all the cells that are left.
    func testCageLockOfAFilledCage() {
        let mask: ([Int]) -> UInt16 = L10nGoldens.mask
        let samples: [([UInt16], String)] = [
            ([mask([1, 2, 6])], ", seulement 1+2+6, donc avec 1. "),
            ([mask([1, 3, 5]), mask([1, 2, 6])], ", seulement 1+3+5 ou 1+2+6, toujours avec 1. "),
            ([mask([1, 3, 5]), mask([1, 2, 6]), mask([1, 8])], " (les 3 combinaisons ci-dessous), toujours avec 1. "),
        ]
        for (combos, words) in samples {
            let cage = CageFacts(cage: 0, cellCount: 5, total: 22, filled: [4, 9], emptyCells: [70, 78, 79], remaining: 9,
                                 candidates: 0x1FF, allowed: combos, excludedByFilled: [], excludedByCandidates: [])
            let lock = CageLockFacts(cage: cage, digit: 1, holders: [78, 79], unit: House.row(8))
            let step = SolveStep(technique: Technique.cageLock, variant: StepVariant.plain, placements: [],
                                 eliminations: [CellDigit(cell: 72, digit: 1), CellDigit(cell: 73, digit: 1)],
                                 cells: [78, 79], digits: mask([1]), houses: [House.row(8)], cages: [0])
            let evidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                        changed: [72, 73], cage: cage, region: nil, cageLock: lock)
            check(S.explainSentence(step, evidence: evidence, cages: []),
                  "Cage de 5 cases (somme 22) avec déjà 4 et 9 : reste 9 pour 3 cases" + words
                  + "Ce 1 ne va que dans la ligne 9 : éliminez-y le 1 dans 2 autres cases.")
        }
    }

    /// 45 法则（两格）, difference forms: the cells are counted first, then the sums compared; 「une en dehors」 is written
    /// out, because 「la ligne 1, 1 en dehors」 would run two numbers together.
    func testPairOf45Difference() {
        let samples: [(Int, String)] = [
            (2, "soit 45 + 2. La case en dehors vaut 2 de plus que la case restante. "),
            (-3, "soit 45 − 3. La case en dehors vaut 3 de moins que la case restante. "),
            (0, "soit 45. La case en dehors est égale à la case restante. "),
        ]
        for (value, words) in samples {
            let sums: [Int] = [14, 9, 22 + value]
            let cages: [Cage] = sums.enumerated().map { (k: Int, sum: Int) -> Cage in Cage(cells: [k], sum: sum) }
            let facts = Pair45Facts(houses: [House.row(3)], total: 45, size: 9, insideCages: [], insideSum: 0,
                                    filledLoose: 0, pair: [31, 44], sharesHouse: false, allowed: [],
                                    usedCages: [0, 1, 2], usedSum: 45 + value, covered: 8, innie: 31, outie: 44,
                                    value: value)
            let step = SolveStep(technique: Technique.ruleOf45Pair, variant: StepVariant.outie, placements: [],
                                 eliminations: [CellDigit(cell: 31, digit: 1)], cells: [31, 44], digits: 0,
                                 houses: [House.row(3)])
            let evidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                        changed: [31], cage: nil, region: nil, pair45: facts)
            check(S.explainSentence(step, evidence: evidence, cages: cages),
                  "Prenons les cages de 14, 9 et \(22 + value) (total \(45 + value)) : 8 cases dans la ligne 4, une en "
                  + "dehors, " + words + "1 candidat sans partenaire à éliminer.")
        }
        // The short titles of the rule's variants (20 characters at most).
        XCTAssertEqual(S.techniqueName(Technique.ruleOf45, houses: []), "Règle des 45")
        XCTAssertEqual(S.techniqueName(Technique.ruleOf45Pair, houses: []), "Règle 45 (2 cases)")
        XCTAssertEqual(S.techniqueName(Technique.ruleOf45Multi, houses: [House.column(0)]), "Règle 45 (colonnes)")
    }

    /// 排除: the blocked cells are the empty ones; earlier steps removed the digit from cells, not the cells.
    func testHiddenSingleNamesWhatWentAway() {
        let block: [HouseDigits] = [HouseDigits(house: House.box(2), digits: [5])]
        let samples: [([HouseDigits], [Int], String)] = [
            (block, [], " : déjà dans la région 3, il bloque les autres cases vides de cette ligne."),
            (block, [18, 19], " : il est déjà dans la région 3. Il a été éliminé plus tôt ici : "
             + "ligne 3, colonnes 1 et 2."),
            ([], [18, 19], ". Des étapes précédentes l’ont éliminé ici : ligne 3, colonnes 1 et 2."),
        ]
        for (blockers, earlier, words) in samples {
            let step = SolveStep(technique: Technique.hiddenSingle, variant: StepVariant.plain,
                                 placements: [CellDigit(cell: 22, digit: 5)], eliminations: [], cells: [22],
                                 digits: L10nGoldens.mask([5]), houses: [House.row(2)])
            let evidence = StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: blockers,
                                        blockedEarlier: earlier, changed: [22], cage: nil, region: nil)
            check(S.explainSentence(step, evidence: evidence, cages: []),
                  "Dans la ligne 3, le 5 ne va qu’en ligne 3, colonne 5" + words)
        }
    }

    // MARK: - Trials

    /// The failure fragments are whole clauses that follow 「…: 」 (nothing derived) or 「après … étapes, 」.
    func testTrials() throws {
        check(S.explainSentence(L10nGoldens.trialStep, evidence: L10nGoldens.plainEvidence([15]), cages: []),
              "Supposons un 9 en ligne 2, colonne 7 : après 12 étapes, la case ligne 5, colonne 4 n’a plus aucun "
              + "chiffre possible. C’est donc impossible : éliminez ce 9.")
        check(L10nFrenchTests.trial(chain: 1, cell: nil, house: House.row(2)),
              "Supposons un 9 en ligne 2, colonne 7 : après 1 étape, un chiffre n’a plus de place dans la ligne 3. "
              + "C’est donc impossible : éliminez ce 9.")
        check(L10nFrenchTests.trial(chain: 0, cell: 39, house: nil),
              "Supposons un 9 en ligne 2, colonne 7 : la case ligne 5, colonne 4 n’a aussitôt plus aucun chiffre "
              + "possible. C’est donc impossible : éliminez ce 9.")
        check(L10nFrenchTests.trial(chain: 0, cell: nil, house: nil),
              "Supposons un 9 en ligne 2, colonne 7 : une contradiction apparaît aussitôt. "
              + "C’est donc impossible : éliminez ce 9.")
        check(try L10nFrenchTests.mineSentence("trial asMine now"),
              "Supposons une mine en ligne 3, colonne 2 : la ligne 3 a trop de mines. "
              + "C’est donc impossible : la case est sûre.")
        check(try L10nFrenchTests.mineSentence("trial asMine chain"),
              "Supposons une mine en ligne 3, colonne 2 : après 3 étapes, le voisinage de la case ligne 2, colonne 2 "
              + "ne peut plus avoir assez de mines. C’est donc impossible : la case est sûre.")
    }

    /// r2c7 = 9 tried: what breaks, after `chain` derived steps.
    private static func trial(chain: Int, cell: Int?, house: House?) -> String {
        let facts = TrialFacts(assumption: CellDigit(cell: 15, digit: 9), chain: chain, deadCell: cell, deadHouse: house)
        let step = SolveStep(technique: Technique.trial, variant: StepVariant.plain, placements: [],
                             eliminations: [CellDigit(cell: 15, digit: 9)], cells: [15],
                             digits: L10nGoldens.mask([9]), houses: [], trial: facts)
        return S.explainSentence(step, evidence: L10nGoldens.plainEvidence([15]), cages: [])
    }

    // MARK: - 0, 1 and 2

    /// 0 and 1 take `one` in French, with the actual number in it (「0 carte」, 「1 carte」); from 2 on `other`. Plain
    /// plurals (`variations`) and parts of a sentence (`substitutions`).
    func testPluralsOfZeroOneAndTwo() {
        let forms: [(String, (Int) -> String, [String])] = [
            ("lesson.cardCount", { (n: Int) -> String in S.lessonCardCount(n) }, ["0 carte", "1 carte", "2 cartes"]),
            ("completion.stars", { (n: Int) -> String in S.starsSpoken(earned: n) },
             ["0 étoile sur 3", "1 étoile sur 3", "2 étoiles sur 3"]),
            ("practice.partial", { (n: Int) -> String in S.practicePartial(n) },
             ["Exact, encore 0 case.", "Exact, encore 1 case.", "Exact, encore 2 cases."]),
            ("explain.counter.total", { (n: Int) -> String in S.explainCounterSpoken(0, of: n) },
             ["0 étape", "1 étape", "2 étapes"]),
            ("combo.cells.value", { (n: Int) -> String in S.comboCellsValue(n) }, ["0 case", "1 case", "2 cases"]),
            ("lesson.row.a11y", { (n: Int) -> String in S.lessonRowLabel("Paire", cards: n) },
             ["Paire, 0 carte", "Paire, 1 carte", "Paire, 2 cartes"]),
        ]
        for (key, render, expected) in forms {
            for n in 0...2 {
                XCTAssertEqual(render(n), expected[n], key + " with \(n)")
            }
        }
        // A label with its number needs no plural.
        for n in 0...2 {
            check(S.solvedCount(n), "Grilles résolues : \(n)")
            check(S.hintsLabel(n), "Indices : \(n)")
        }
    }

    /// 「1 autre case」 / 「3 autres cases」 inside a sentence, the unit after 「de」 with its article.
    func testPluralsInASentence() {
        let start: String = "Dans deux cases (ligne 7, colonnes 7 et 9), il ne reste que 3 et 4, "
            + "qui les occupent donc. "
        check(L10nFrenchTests.pair(removedColumns: [5]),
              start + "Éliminez 3 et 4 dans 1 autre case de la ligne 7 (colonne 6).")
        check(L10nFrenchTests.pair(removedColumns: [2, 4, 5]),
              start + "Éliminez 3 et 4 dans 3 autres cases de la ligne 7 (colonnes 3, 5 et 6).")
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

    /// 10¹² is written 「1 000 milliards」 and 10²¹ 「1 000 milliards de milliards」; digits are grouped with the narrow
    /// no-break space (U+202F) the system uses, decimals take a comma, and 「milliards」 stays on the line of its number.
    func testLargeNumbers() throws {
        let count: [String] = LessonCopy.texts(LessonID.count)
        XCTAssertEqual(count.count, 4)
        XCTAssertTrue(count[0].contains("6\u{202F}700\u{00A0}milliards de milliards"), count[0])
        XCTAssertTrue(count[1].contains("800\u{00A0}milliards") && count[1].contains("15\u{202F}000 fois"), count[1])
        XCTAssertTrue(count[2].contains("1\u{202F}200\u{00A0}milliards"), count[2])
        XCTAssertTrue(count[3].contains("5,5\u{00A0}milliards"), count[3])
        XCTAssertEqual(S.figureSummary("count.ess"), "5\u{202F}472\u{202F}730\u{202F}538 grilles")
        // Numbers the system formats: its own (narrow) no-break space.
        let space: String = L10n.locale.groupingSeparator ?? ""
        XCTAssertTrue(["\u{202F}", "\u{00A0}"].contains(space), "group separator '" + space + "'")
        check(S.solvedCount(1_000), "Grilles résolues : 1" + space + "000")
        XCTAssertEqual(MathFigures.number(1_296), "1" + space + "296")
        XCTAssertEqual(MathFigures.scientific(LessonMath.filledGrids), "≈ 6,7 × 10²¹")
        // No number keeps the English or the German grouping.
        for id in LessonID.allCases {
            for text in LessonCopy.texts(id) {
                XCTAssertNil(text.range(of: "[0-9][.,][0-9]{3}", options: String.CompareOptions.regularExpression), text)
            }
        }
    }

    /// 「d MMM」: day first, no point after it. How the system shortens a month (「nov.」) is not pinned here.
    func testDates() {
        var calendar: Calendar = Calendar(identifier: Calendar.Identifier.gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? TimeZone.current
        let day: Date = L10nGoldens.date(calendar, 2025, 11, 28, 0)
        let sameYear: Date = L10nGoldens.date(calendar, 2025, 12, 4, 12)
        let nextYear: Date = L10nGoldens.date(calendar, 2026, 12, 4, 12)
        let short: String = S.historyDayTitle(day, now: sameYear, calendar: calendar)
        let long: String = S.historyDayTitle(day, now: nextYear, calendar: calendar)
        print("[l10n] French dates: '" + short + "', '" + long + "'")
        XCTAssertTrue(short.hasPrefix("28 nov"), short)
        XCTAssertFalse(short.contains("2025"), short)
        XCTAssertTrue(long.hasPrefix("28 nov") && long.hasSuffix(" 2025"), long)
        XCTAssertEqual(S.historyDayTitle(L10nGoldens.date(calendar, 2025, 12, 4, 0), now: sameYear, calendar: calendar),
                       "Aujourd’hui")
        XCTAssertEqual(S.historyDayTitle(L10nGoldens.date(calendar, 2025, 12, 3, 0), now: sameYear, calendar: calendar),
                       "Hier")
    }
}
