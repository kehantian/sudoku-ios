import Foundation

/// The wave in which one move that changes many cells shows them (polish P8, B7: 「自动标安全」, 「自动笔记」): along the
/// diagonals, from the top left. Only the showing waits. The game state changes at once, as one undo entry.
///
/// Set by `GameModel` with the move, and gone with the next one, so an undo has no wave. The order depends only on
/// where the cells are. It starts with the first diagonal that has a changed cell, so a tap is never followed by a pause.
struct BoardCascade: Equatable, Sendable {
    /// From r1c1 to r9c9, the longest wave there is.
    static let limit: Double = 0.24
    /// Steps between the diagonals of r1c1 and r9c9.
    private static let diagonals: Int = 16

    /// Seconds each changed cell waits.
    private let delays: [Int: Double]
    /// Seconds from the first cell to the last (0...`limit`).
    let length: Double

    /// The wave over `cells` (0...80, in any order); nil when there are none.
    init?(cells: [Int]) {
        let changed: [Int] = cells.filter { (cell: Int) -> Bool in cell >= 0 && cell < 81 }
        guard let first = changed.map(BoardCascade.diagonal).min() else { return nil }
        var delays: [Int: Double] = [:]
        for cell in changed {
            let step: Int = BoardCascade.diagonal(cell) - first
            delays[cell] = BoardCascade.limit * Double(step) / Double(BoardCascade.diagonals)
        }
        self.delays = delays
        length = delays.values.max() ?? 0
    }

    /// Seconds `cell` waits before it shows its change; nil = the move did not change it.
    func delay(of cell: Int) -> Double? {
        return delays[cell]
    }

    private static func diagonal(_ cell: Int) -> Int {
        return cell / 9 + cell % 9
    }
}
