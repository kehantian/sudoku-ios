import Foundation

/// Fixed minefield puzzles for UI-test fixtures and screenshots (plan §6.1, §7.4). They are written out here instead
/// of generated, so the screenshots never move when the generator's tuning changes. `MineSamplePuzzleTests` pins
/// that each one is a valid board with exactly one solution.
public enum MineSamplePuzzles {
    /// N = 2 (the medium mine count), 24 open cells. Mines (cell indices, row-major):
    /// ```
    /// 1 * . . . 1 1 . *
    /// 1 2 * . 2 * . 2 .
    /// . . 2 . * . 2 2 *
    /// 1 * 2 3 2 . . * 2
    /// . . * . * 3 3 . .
    /// 0 . 2 . . * * . 1
    /// . . . * 3 . . * .
    /// * . . * . . . 2 .
    /// * . . . 1 . * . 0
    /// ```
    /// (`*` mine, a digit an open cell and its clue, `.` a closed safe cell.) Saturation (L1) alone solves it.
    public static let fixtureMines: [Int] = [1, 8, 11, 14, 22, 26, 28, 34, 38, 40, 50, 51, 57, 61, 63, 66, 72, 78]

    /// The open (clue) cells of `fixture`.
    public static let fixtureOpen: [Int] = [0, 5, 6, 9, 10, 13, 16, 20, 24, 25, 27, 29, 30, 31, 35, 41, 42, 45, 47,
                                            53, 58, 70, 76, 80]

    /// The fixture board (N = 2).
    public static var fixture: MinefieldBoard {
        return MinefieldBoard(n: 2, mines: MineBits(cells: fixtureMines), open: MineBits(cells: fixtureOpen))
    }

    /// `fixture` in the `Puzzle` encoding (mode `.minefield`).
    public static var fixturePuzzle: Puzzle {
        return fixture.puzzle
    }
}
