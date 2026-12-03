import XCTest
import SudokuCore

/// Fix-review H1: a cancelled or superseded game load must not touch the stored game, and generation polls its
/// cancellation flag during the seed resolution without changing any result.
final class GameLoadGateTests: XCTestCase {

    /// Fix-review H1: before the fix `GameView.load()` applied a generated puzzle whenever the await returned, so a
    /// load that was cancelled (the user backed out) or superseded by a newer launch still recorded the stored game as
    /// abandoned and overwrote its save. The gate lets only the newest, uncancelled load that still owns its
    /// destination apply; every other one leaves the stored game and the history unchanged.
    func testCancelledOrSupersededLoadLeavesStoredGameUnchanged() {
        var gate = GameLoadGate()
        var stored: String = "unfinished level 3"
        var history: [String] = []
        let apply: (String) -> () -> Void = { (game: String) -> () -> Void in
            return {
                history.append("abandoned " + stored)
                stored = game
            }
        }

        let first: GameLoadGate.Ticket = gate.begin()
        let second: GameLoadGate.Ticket = gate.begin()
        XCTAssertFalse(gate.isCurrent(first))
        XCTAssertTrue(gate.isCurrent(second))

        // The first load returns after a newer launch began: superseded.
        XCTAssertFalse(gate.commit(first, isCancelled: false, ownsDestination: true, apply("level 4")))
        // The newer load returns but its task was cancelled (back out during generation).
        XCTAssertFalse(gate.commit(second, isCancelled: true, ownsDestination: true, apply("level 5")))
        // Not cancelled, but its game screen is no longer the active destination.
        XCTAssertFalse(gate.commit(second, isCancelled: false, ownsDestination: false, apply("level 5")))
        XCTAssertEqual(stored, "unfinished level 3", "a cancelled or superseded load must not replace the save")
        XCTAssertEqual(history, [], "a cancelled or superseded load must not record the stored game as abandoned")

        // The current load applies once.
        XCTAssertTrue(gate.mayCommit(second, isCancelled: false, ownsDestination: true))
        XCTAssertTrue(gate.commit(second, isCancelled: false, ownsDestination: true, apply("level 5")))
        XCTAssertEqual(stored, "level 5")
        XCTAssertEqual(history, ["abandoned unfinished level 3"])
        // A later launch supersedes it as well.
        _ = gate.begin()
        XCTAssertFalse(gate.mayCommit(second, isCancelled: false, ownsDestination: true))
    }

    /// Fix-review H1: `PuzzleGenerator.generate` polls `isCancelled` during the seed resolution of an infinite stream
    /// (once per resolved index; before the fix only once per generator attempt), stops there when cancelled, and a
    /// later generation of the same puzzle is unchanged (the partly resolved stream is a valid prefix).
    func testGenerationPollsCancellationDuringSeedResolution() throws {
        // A stream no other test uses, so its sub-seeds are not resolved yet in this process.
        let difficulty = Difficulty.customClassic(ClassicCustom(clues: 47, maxTechnique: 1))
        let first = GenerationRequest(mode: .classic, difficulty: difficulty, source: .infinite(25))
        var polls: Int = 0
        let counting: () -> Bool = {
            polls += 1
            return false
        }
        let generated = try XCTUnwrap(PuzzleGenerator.generate(first, isCancelled: counting))
        XCTAssertGreaterThan(polls, generated.attempts + 25,
                             "the 25 stream indices must be polled as well as the generator attempts")

        // Cancelled while indices 26...40 are being resolved: nil, although the generator itself would succeed.
        let later = GenerationRequest(mode: .classic, difficulty: difficulty, source: .infinite(40))
        var laterPolls: Int = 0
        let cancelAfterTen: () -> Bool = {
            laterPolls += 1
            return laterPolls > 10
        }
        XCTAssertNil(PuzzleGenerator.generate(later, isCancelled: cancelAfterTen))
        XCTAssertEqual(laterPolls, 11, "the generation stops at the first poll that reports cancellation")

        // Same result as a fresh, uncached resolution of the stream.
        let excluded: Set<UInt64> = LevelCatalog.allFingerprints(mode: .classic)
        let key: String = difficulty.key
        let reference: [Int] = LevelCatalog.resolveSubSeeds(count: 40, excluded: excluded) { (i: Int, k: Int) -> UInt64 in
            return InfiniteCatalog.seed(mode: .classic, difficultyKey: key, index: i, sub: k)
        }
        let resumed = try XCTUnwrap(PuzzleGenerator.generate(later))
        XCTAssertEqual(resumed.subSeed, reference[39])
        XCTAssertEqual(resumed.baseSeed, InfiniteCatalog.seed(mode: .classic, difficultyKey: key, index: 40,
                                                              sub: reference[39]))
        XCTAssertEqual(generated.subSeed, reference[24])
        XCTAssertEqual(PuzzleGenerator.generate(first), generated, "polling never changes a generated puzzle")
    }
}
