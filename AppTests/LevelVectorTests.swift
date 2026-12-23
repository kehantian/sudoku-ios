import XCTest
import SwiftUI
@testable import Sudoku

/// Polish P8 (B6): the arithmetic and the clamping of `LevelVector`, and how the counts of a rail or of the dial are laid
/// out in one (`MineUnitLevels`), so that a mark moves only the levels of its own beads.
final class LevelVectorTests: XCTestCase {

    // MARK: - Arithmetic

    func testAddSubtractScale() {
        let a = LevelVector([1, 0, 0.5])
        let b = LevelVector([0.25, 1, -0.5])
        XCTAssertEqual((a + b).values, [1.25, 1, 0])
        XCTAssertEqual((a - b).values, [0.75, -1, 1])
        var c: LevelVector = a
        c += b
        XCTAssertEqual(c, a + b)
        c -= b
        XCTAssertEqual(c, a)
        c.scale(by: 4)
        XCTAssertEqual(c.values, [4, 0, 2])
        c.scale(by: 0)
        XCTAssertEqual(c, LevelVector.zero)
        XCTAssertEqual(LevelVector([3, 4]).magnitudeSquared, 25)
        XCTAssertEqual(LevelVector.zero.magnitudeSquared, 0)
    }

    /// A missing entry is a 0, so `zero` is neutral for every length and lists of two lengths can be mixed.
    func testMissingEntriesCountAsZero() {
        let a = LevelVector([1, 0, 1])
        XCTAssertEqual(a + LevelVector.zero, a)
        XCTAssertEqual(LevelVector.zero + a, a)
        XCTAssertEqual(a - LevelVector.zero, a)
        XCTAssertEqual((LevelVector.zero - a).values, [-1, 0, -1])
        XCTAssertEqual(a - a, LevelVector.zero)
        XCTAssertEqual(LevelVector.zero, LevelVector([0, 0]))
        XCTAssertNotEqual(LevelVector([1]), LevelVector([1, 0.5]))
        XCTAssertNotEqual(LevelVector([1, 0.5]), LevelVector([1]))
        XCTAssertEqual((LevelVector([1]) + LevelVector([1, 2])).values, [2, 2])
    }

    /// What SwiftUI does with it: from + (to - from) × progress. Both ends are exact, equal entries never move.
    func testMovesFromOneListToAnother() {
        let from = LevelVector([1, 0, 1, 0])
        let to = LevelVector([1, 1, 0, 0])
        func at(_ progress: Double) -> LevelVector {
            var step: LevelVector = to - from
            step.scale(by: progress)
            return from + step
        }
        XCTAssertEqual(at(0), from)
        XCTAssertEqual(at(0.25).values, [1, 0.25, 0.75, 0])
        XCTAssertEqual(at(1), to)
    }

    // MARK: - Clamping

    func testLevelsAreClampedWhereTheyAreRead() {
        let v = LevelVector([-0.2, 0, 0.4, 1, 1.7])
        XCTAssertEqual((0..<5).map { (k: Int) -> Double in v.level(k) }, [0, 0, 0.4, 1, 1])
        XCTAssertEqual(v.raw(0), -0.2)
        XCTAssertEqual(v.raw(4), 1.7, "the stored value is not touched")
        for k in [-1, 5, 100] {
            XCTAssertEqual(v.level(k), 0, "entry \(k)")
            XCTAssertEqual(v.raw(k), 0, "entry \(k)")
        }
    }

    // MARK: - The levels of a rail

    private static func counts(_ marked: [Int], n: Int = 2) -> [MineUnitCount] {
        return marked.map { (m: Int) -> MineUnitCount in MineUnitCount(marked: m, n: n) }
    }

    func testRestingLevelsReadBackAsTheCounts() {
        let counts: [MineUnitCount] = LevelVectorTests.counts([0, 1, 2, 3, 5])
        let flags: [Bool] = [true, false, true, false]
        let units: [MineUnitLevels] = MineUnitLevels.read(MineUnitLevels.resting(counts, emphasized: flags),
                                                          for: counts)
        XCTAssertEqual(units.map(\.slots), [[0, 0], [1, 0], [1, 1], [1, 1], [1, 1]])
        XCTAssertEqual(units.map(\.over), [0, 0, 0, 1, 3])
        XCTAssertEqual(units.map(\.labelLevel), [0, 0, 0, 1, 1])
        XCTAssertEqual(units.map(\.emphasis), [1, 0, 1, 0, 0], "a missing flag is not emphasised, as before")
        XCTAssertEqual(MineUnitLevels.read(MineUnitLevels.resting(counts), for: counts).map(\.emphasis),
                       [1, 1, 1, 1, 1], "the game board")
    }

    /// One mark changes one level of the whole rail, so no other bead can move.
    func testOneMarkMovesOneLevel() {
        let before: LevelVector = MineUnitLevels.resting(LevelVectorTests.counts([2, 0, 1, 2, 0, 1, 1, 2, 0]))
        let filled: LevelVector = MineUnitLevels.resting(LevelVectorTests.counts([2, 0, 2, 2, 0, 1, 1, 2, 0]))
        let over: LevelVector = MineUnitLevels.resting(LevelVectorTests.counts([2, 0, 1, 3, 0, 1, 1, 2, 0]))
        XCTAssertEqual((filled - before).values.filter { (d: Double) -> Bool in d != 0 }, [1])
        XCTAssertEqual((filled - before).raw(2 * 4 + 1), 1, "the second slot of the third unit")
        XCTAssertEqual((over - before).values.filter { (d: Double) -> Bool in d != 0 }, [1])
        XCTAssertEqual((over - before).raw(3 * 4 + 2), 1, "the label of the fourth unit; its beads stay")
    }

    /// The label that leaves keeps its text until it has gone; one that comes has its new text at once.
    func testTheLeavingLabelKeepsItsText() {
        func shown(_ marked: Int, over: Double) -> Int {
            return MineUnitLevels(slots: [1, 1], over: over, emphasis: 1)
                .labelled(MineUnitCount(marked: marked, n: 2)).over
        }
        XCTAssertEqual(shown(3, over: 0.1), 1)
        XCTAssertEqual(shown(5, over: 0.1), 3)
        XCTAssertEqual(shown(2, over: 0.9), 1)
        XCTAssertEqual(shown(0, over: 1.5), 2)
        XCTAssertEqual(shown(2, over: 0), 0)
    }
}
