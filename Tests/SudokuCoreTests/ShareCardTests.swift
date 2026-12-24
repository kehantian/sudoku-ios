import Foundation
import XCTest
import SudokuCore

/// The share card's facts (improvement plan C, slice S1): title parts, values, stars, record and streak flags, the
/// solved grid with its givens, and the killer cages, built from a `GameState` and the completion's `VictoryFacts`.
final class ShareCardTests: XCTestCase {

    private func victory(seconds: Int = 754, hints: Int = 0, mistakes: Int = 0, newBest: Bool = false,
                         hadBest: Bool = false, streak: Int? = nil, newBestStreak: Bool = false) -> VictoryFacts {
        return VictoryFacts(seconds: seconds, hints: hints, mistakes: mistakes, isNewBestTime: newBest,
                            hadBestTime: hadBest, streak: streak, isNewBestStreak: newBestStreak)
    }

    private func classicPuzzle() -> Puzzle {
        return SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution)
    }

    /// A state with every empty cell filled correctly.
    private func solved(_ puzzle: Puzzle) -> GameState {
        var state: GameState = GameState(puzzle: puzzle)
        state.fillCorrect(Array(0..<81))
        return state
    }

    private func levelRequest(_ mode: GameMode, _ preset: Preset, _ level: Int) -> GenerationRequest {
        return GenerationRequest(mode: mode, difficulty: Difficulty.preset(preset), source: SeedSource.level(level))
    }

    func testTitlePartsAndValues() {
        let request: GenerationRequest = levelRequest(.classic, .easy, 3)
        let card: ShareCardFacts = ShareCardFacts(state: solved(classicPuzzle()), request: request,
                                                  facts: victory(seconds: 754, hints: 2, mistakes: 1))
        XCTAssertEqual(card.request, request)
        XCTAssertEqual(card.mode, GameMode.classic)
        XCTAssertEqual(card.request.difficulty, Difficulty.preset(.easy))
        XCTAssertEqual(card.request.source, SeedSource.level(3))
        XCTAssertEqual(card.seconds, 754)
        XCTAssertEqual(card.hints, 2)
        XCTAssertEqual(card.mistakes, 1)
        XCTAssertNil(card.streak)
        XCTAssertFalse(card.celebratesRecord)
        XCTAssertFalse(card.celebratesStreak)
    }

    func testNegativeValuesAreClamped() {
        let card: ShareCardFacts = ShareCardFacts(state: solved(classicPuzzle()), request: levelRequest(.classic, .easy, 1),
                                                  facts: victory(seconds: -5, hints: -1, mistakes: -2))
        XCTAssertEqual(card.seconds, 0)
        XCTAssertEqual(card.hints, 0)
        XCTAssertEqual(card.mistakes, 0)
    }

    func testStarsFollowVictoryFacts() {
        let state: GameState = solved(classicPuzzle())
        let request: GenerationRequest = levelRequest(.classic, .medium, 9)
        let cases: [(Int, Int, [Bool], Int)] = [
            (0, 0, [true, true, true], 3),
            (1, 0, [true, true, false], 2),
            (0, 4, [true, true, false], 2),
            (3, 2, [true, false, false], 1),
        ]
        for (hints, mistakes, stars, earned) in cases {
            let facts: VictoryFacts = victory(hints: hints, mistakes: mistakes)
            let card: ShareCardFacts = ShareCardFacts(state: state, request: request, facts: facts)
            XCTAssertEqual(card.stars, stars)
            XCTAssertEqual(card.stars, facts.stars)
            XCTAssertEqual(card.earnedStars, earned)
        }
    }

    func testRecordFlag() {
        let state: GameState = solved(classicPuzzle())
        let request: GenerationRequest = levelRequest(.classic, .hard, 12)
        XCTAssertFalse(ShareCardFacts(state: state, request: request, facts: victory()).celebratesRecord)
        // First clear and a beaten best both celebrate.
        XCTAssertTrue(ShareCardFacts(state: state, request: request,
                                     facts: victory(newBest: true, hadBest: false)).celebratesRecord)
        XCTAssertTrue(ShareCardFacts(state: state, request: request,
                                     facts: victory(newBest: true, hadBest: true)).celebratesRecord)
        // A stored best that was not beaten does not.
        XCTAssertFalse(ShareCardFacts(state: state, request: request,
                                      facts: victory(newBest: false, hadBest: true)).celebratesRecord)
    }

    func testStreakAndItsFlag() {
        let state: GameState = solved(classicPuzzle())
        let request: GenerationRequest = GenerationRequest(mode: .classic, difficulty: Difficulty.preset(.expert),
                                                           source: SeedSource.infinite(7))
        let plain: ShareCardFacts = ShareCardFacts(state: state, request: request, facts: victory(streak: 4))
        XCTAssertEqual(plain.streak, 4)
        XCTAssertFalse(plain.celebratesStreak)
        let best: ShareCardFacts = ShareCardFacts(state: state, request: request,
                                                  facts: victory(streak: 5, newBestStreak: true))
        XCTAssertEqual(best.streak, 5)
        XCTAssertTrue(best.celebratesStreak)
        // A "best" streak of 1 beat nothing (PLAN-app8 D5).
        let first: ShareCardFacts = ShareCardFacts(state: state, request: request,
                                                   facts: victory(streak: 1, newBestStreak: true))
        XCTAssertEqual(first.streak, 1)
        XCTAssertFalse(first.celebratesStreak)
        let broken: ShareCardFacts = ShareCardFacts(state: state, request: request, facts: victory(streak: 0))
        XCTAssertEqual(broken.streak, 0)
        XCTAssertFalse(broken.celebratesStreak)
    }

    func testClassicGridAndGivens() {
        let puzzle: Puzzle = classicPuzzle()
        let card: ShareCardFacts = ShareCardFacts(state: solved(puzzle), request: levelRequest(.classic, .easy, 3),
                                                  facts: victory())
        XCTAssertEqual(card.digits, SamplePuzzles.grid(SamplePuzzles.wikiSolution))
        XCTAssertTrue(Puzzle.isValidSolution(card.digits))
        XCTAssertEqual(card.givens.count, 81)
        for i in 0..<81 {
            XCTAssertEqual(card.givens[i], puzzle.givens[i] != 0, "cell \(i)")
        }
        XCTAssertEqual(card.playerDigitCount, 81 - puzzle.clueCount)
        XCTAssertTrue(card.cages.isEmpty)
        XCTAssertTrue(card.cageOf.isEmpty)
        XCTAssertFalse(card.hasCages)
    }

    /// Hinted cells are not givens: they take the player's colour.
    func testHintedCellsArePlayerDigits() {
        let puzzle: Puzzle = classicPuzzle()
        var state: GameState = GameState(puzzle: puzzle)
        let hinted: Int? = state.hint(preferred: 2)
        XCTAssertEqual(hinted, 2)
        state.fillCorrect(Array(0..<81))
        XCTAssertTrue(state.isComplete)
        let card: ShareCardFacts = ShareCardFacts(state: state, request: levelRequest(.classic, .easy, 3),
                                                  facts: victory(hints: state.hintsUsed))
        XCTAssertFalse(card.givens[2])
        XCTAssertEqual(card.hints, 1)
        XCTAssertEqual(card.stars, [true, true, false], "drawn earned first (★★☆)")
        XCTAssertEqual(card.playerDigitCount, 81 - puzzle.clueCount)
    }

    /// K9: the card shows the solution, whatever the cells hold (a state that is not finished still gives the
    /// solved grid, and its givens).
    func testGridIsTheSolutionEvenIfTheStateIsNot() {
        let puzzle: Puzzle = classicPuzzle()
        let state: GameState = GameState(puzzle: puzzle)
        XCTAssertFalse(state.isComplete)
        let card: ShareCardFacts = ShareCardFacts(state: state, request: levelRequest(.classic, .easy, 3),
                                                  facts: victory())
        XCTAssertEqual(card.digits, puzzle.solution)
        XCTAssertEqual(card.playerDigitCount, 81 - puzzle.clueCount)
    }

    func testKillerCages() {
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        XCTAssertTrue(puzzle.validate())
        let card: ShareCardFacts = ShareCardFacts(state: solved(puzzle), request: levelRequest(.killer, .expert, 84),
                                                  facts: victory(newBest: true))
        XCTAssertEqual(card.mode, GameMode.killer)
        XCTAssertTrue(card.mineLayout.isEmpty)
        XCTAssertTrue(card.clueNumbers.isEmpty)
        XCTAssertEqual(card.digits, SamplePuzzles.grid(SamplePuzzles.killerSolution))
        XCTAssertEqual(card.cages, puzzle.cages)
        XCTAssertEqual(card.cages.count, 30)
        XCTAssertEqual(card.cageOf, puzzle.cageIndexByCell())
        XCTAssertEqual(card.cageOf.count, 81)
        XCTAssertTrue(card.hasCages)
        XCTAssertTrue(Puzzle.cagesAreValid(card.cages, solution: card.digits))
        // The fixture has no givens: every digit is the player's.
        XCTAssertEqual(card.playerDigitCount, 81)
        XCTAssertFalse(card.givens.contains(true))
        XCTAssertTrue(card.celebratesRecord)
    }

    /// Malformed data never traps: a short solution gives no digits, cages that do not cover the grid are not drawn.
    func testMalformedPuzzleIsSafe() {
        let short: Puzzle = Puzzle(mode: .classic, givens: [1, 2, 3], solution: [1, 2, 3], cages: [])
        let card: ShareCardFacts = ShareCardFacts(state: GameState(puzzle: short), request: levelRequest(.classic, .easy, 1),
                                                  facts: victory())
        XCTAssertTrue(card.digits.isEmpty)
        XCTAssertEqual(card.givens.count, 81)
        XCTAssertFalse(card.hasCages)

        let partial: Puzzle = Puzzle(mode: .killer, givens: [UInt8](repeating: 0, count: 81),
                                     solution: SamplePuzzles.grid(SamplePuzzles.killerSolution),
                                     cages: [Cage(cells: [0, 1], sum: 17)])
        let partialCard: ShareCardFacts = ShareCardFacts(state: GameState(puzzle: partial),
                                                         request: levelRequest(.killer, .easy, 1), facts: victory())
        XCTAssertEqual(partialCard.cageOf.count, 81)
        XCTAssertFalse(partialCard.hasCages)
    }

    func testEqualInputsGiveEqualFacts() {
        let request: GenerationRequest = levelRequest(.classic, .easy, 3)
        let a: ShareCardFacts = ShareCardFacts(state: solved(classicPuzzle()), request: request, facts: victory())
        let b: ShareCardFacts = ShareCardFacts(state: solved(classicPuzzle()), request: request, facts: victory())
        XCTAssertEqual(a, b)
        let c: ShareCardFacts = ShareCardFacts(state: solved(classicPuzzle()), request: request,
                                               facts: victory(mistakes: 1))
        XCTAssertNotEqual(a, c)
    }
}
