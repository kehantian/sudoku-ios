import XCTest
import SudokuCore
@testable import Sudoku

/// Every explain sentence form in every language (APP-7, PLAN-app7 §4.5 step 2, §8.1): the traces of the shipped
/// sample puzzles (classic g1 and g3 on `SamplePuzzles.s1` (APP-7 review fixes; g2 is `classicFixture`), g4-g6, wiki,
/// inkala with trial / reveal steps, the killer fixture) are rendered visible and spoken in zh-Hans, zh-Hant and en.
/// Each text must be non-empty with no leftover placeholder or key, and the English one must have no CJK (a missing
/// or uncompiled English table would fall back to the zh-Hans source).
/// zh-Hans byte identity itself is proven by the orchestrator's port and by `L10nTests.testZhHansGoldens`.
final class ExplainL10nTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    /// (name, puzzle) of the corpus.
    private static func corpus() -> [(String, Puzzle)] {
        return [
            ("g1", SamplePuzzles.classic(puzzle: SamplePuzzles.g1Puzzle, solution: SamplePuzzles.s1)),
            ("g3", SamplePuzzles.classic(puzzle: SamplePuzzles.g3Puzzle, solution: SamplePuzzles.s1)),
            ("g4", SamplePuzzles.classic(puzzle: SamplePuzzles.g4Puzzle, solution: SamplePuzzles.g4Solution)),
            ("g5", SamplePuzzles.classic(puzzle: SamplePuzzles.g5Puzzle, solution: SamplePuzzles.g5Solution)),
            ("g6", SamplePuzzles.classic(puzzle: SamplePuzzles.g6Puzzle, solution: SamplePuzzles.g6Solution)),
            ("wiki", SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution)),
            ("inkala", SamplePuzzles.classic(puzzle: SamplePuzzles.inkalaPuzzle, solution: SamplePuzzles.inkalaSolution)),
            ("classicFixture", SamplePuzzles.classicFixture),
            ("killerFixture", SamplePuzzles.killerFixture),
        ]
    }

    func testEveryExplainFormRendersInEveryLanguage() {
        var facts: [(String, SolveStep, StepEvidence, [Cage])] = []
        var techniques: Set<String> = []
        for (name, puzzle) in ExplainL10nTests.corpus() {
            guard let trace = Explainer.trace(puzzle: puzzle) else {
                XCTFail(name + ": no trace")
                continue
            }
            XCTAssertFalse(trace.steps.isEmpty, name + ": empty trace")
            for (index, step) in trace.steps.enumerated() {
                let board: BoardSnapshot = trace.board(before: index)
                let evidence: StepEvidence = StepEvidence.make(step: step, board: board, cages: puzzle.cages)
                facts.append((name + "#\(index)", step, evidence, puzzle.cages))
                techniques.insert(step.technique.rawValue)
            }
        }
        // The hand-built goldens add the forms a sample trace may not reach.
        facts.append(("golden.cage", L10nGoldens.cageStep, L10nGoldens.cageEvidence, []))
        facts.append(("golden.naked", L10nGoldens.nakedStep, L10nGoldens.nakedEvidence, []))
        facts.append(("golden.hidden", L10nGoldens.hiddenStep, L10nGoldens.plainEvidence([26]), []))
        facts.append(("golden.trial", L10nGoldens.trialStep, L10nGoldens.plainEvidence([15]), []))

        var longestEnglish: String = ""
        for language in L10n.supported {
            L10n.use(language: language)
            XCTAssertEqual(L10n.language, language)
            var failures: Int = 0
            for (name, step, evidence, cages) in facts {
                let visible: String = S.explainSentence(step, evidence: evidence, cages: cages)
                let spoken: String = S.explainSpokenSentence(step, evidence: evidence, cages: cages)
                for text in [visible, spoken] {
                    if let problem = ExplainL10nTests.problem(text, language: language) {
                        failures += 1
                        if failures <= 20 {
                            XCTFail(language + " " + name + " (" + step.technique.rawValue + "): " + problem + ": '"
                                    + text + "'")
                        }
                    }
                }
                if language == "en" && visible.count > longestEnglish.count {
                    longestEnglish = visible
                }
            }
            XCTAssertEqual(failures, 0, language + ": \(failures) bad explain texts")
        }
        print("[l10n] explain steps per language: \(facts.count); techniques: "
              + techniques.sorted().joined(separator: " "))
        print("[l10n] max en length \(longestEnglish.count): " + longestEnglish)
    }

    /// Why `text` is not a finished sentence in `language`, or nil.
    private static func problem(_ text: String, language: String) -> String? {
        if text.isEmpty {
            return "empty"
        }
        if text.contains("%") {
            return "placeholder left"
        }
        if text.contains("explain.") || text.contains("list.") {
            return "key left"
        }
        if language == "en" && L10nGoldens.hasCJK(text) {
            return "CJK in English"
        }
        if language != "en" && !L10nGoldens.hasCJK(text) {
            return "no CJK in Chinese"
        }
        return nil
    }
}
