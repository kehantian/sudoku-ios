import Foundation

/// Everything the share card shows about one finished game (improvement plan C, slice S1), as pure values: the App
/// only maps them to text (`S`), colours and a Canvas. Game facts only: no name, no account, no device, no date.
///
/// The grid is the puzzle's solution (KT K9: the card shows the solved board), so the card is the same whether it is
/// built at the moment of completion or later from a restored state.
public struct ShareCardFacts: Hashable, Sendable {
    // Title parts (the App's `S.historyTitle(request)`: mode · difficulty · level).
    public let request: GenerationRequest

    public let seconds: Int
    public let hints: Int
    public let mistakes: Int
    /// The three stars of `VictoryFacts.stars`, as drawn: earned first (★★☆ for two), not per criterion.
    public let stars: [Bool]
    /// `VictoryFacts.celebratesRecord`: the time is drawn gold with the trophy.
    public let celebratesRecord: Bool
    /// Streak after this puzzle (infinite games only; nil hides the streak).
    public let streak: Int?
    /// `VictoryFacts.celebratesStreak`: the flame is filled and gold.
    public let celebratesStreak: Bool

    /// 81 solution digits, row-major (empty if the puzzle's solution is malformed: the card then draws no digit).
    public let digits: [UInt8]
    /// 81 flags: true = a given of the puzzle (primary colour), false = filled in by the player or by a hint
    /// (accent colour).
    public let givens: [Bool]
    /// Killer cages ([] for classic).
    public let cages: [Cage]
    /// `Puzzle.cageIndexByCell()`: 81 cage indices for killer, [] for classic.
    public let cageOf: [Int]
    /// Minefield (M5b, plan §5.9): 81 flags, true = a mine of the answer (drawn as an ink bead). [] for the sudoku
    /// modes and for a malformed minefield puzzle.
    public let mineLayout: [Bool]
    /// Minefield: 81 entries, the clue (0...8) of every open cell and -1 elsewhere (`MinefieldBoard.clues`); the card
    /// writes the number on open cells and leaves the other safe cells blank. [] for the sudoku modes and for a
    /// malformed minefield puzzle. Memory only, like every field here.
    public let clueNumbers: [Int8]

    public init(state: GameState, request: GenerationRequest, facts: VictoryFacts) {
        self.request = request
        self.seconds = max(0, facts.seconds)
        self.hints = max(0, facts.hints)
        self.mistakes = max(0, facts.mistakes)
        self.stars = facts.stars
        self.celebratesRecord = facts.celebratesRecord
        self.streak = facts.streak
        self.celebratesStreak = facts.celebratesStreak

        let puzzle: Puzzle = state.puzzle
        self.digits = puzzle.solution.count == 81 ? puzzle.solution : []
        var flags: [Bool] = [Bool](repeating: false, count: 81)
        for i in 0..<81 {
            if i < state.cells.count {
                flags[i] = state.cells[i].isGiven
            } else if i < puzzle.givens.count {
                flags[i] = puzzle.givens[i] != 0
            }
        }
        self.givens = flags
        self.cages = puzzle.cages
        self.cageOf = puzzle.cageIndexByCell()
        if puzzle.mode == .minefield, let board = MinefieldBoard(puzzle: puzzle) {
            var layout: [Bool] = [Bool](repeating: false, count: 81)
            for i in board.mines.cells {
                layout[i] = true
            }
            self.mineLayout = layout
            self.clueNumbers = board.clues
        } else {
            self.mineLayout = []
            self.clueNumbers = []
        }
    }

    public var mode: GameMode {
        return request.mode
    }

    public var earnedStars: Int {
        var n: Int = 0
        for lit in stars where lit {
            n += 1
        }
        return n
    }

    /// Cages can be drawn: killer data that covers the grid (every cell owned by a cage).
    public var hasCages: Bool {
        if cages.isEmpty || cageOf.count != 81 {
            return false
        }
        for k in cageOf where k < 0 {
            return false
        }
        return true
    }

    /// Number of digits the player (or a hint) filled in.
    public var playerDigitCount: Int {
        var n: Int = 0
        for given in givens where !given {
            n += 1
        }
        return n
    }
}
