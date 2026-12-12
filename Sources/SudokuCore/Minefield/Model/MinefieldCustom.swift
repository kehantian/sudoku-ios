import Foundation

/// Custom minefield difficulty (plan §4.3, D39): mines per unit, target clue count and highest technique.
///
/// K-M12, decided by KT on 2026-12-11/12 after the M4 E4 experiment: mines per unit 1...3 (no N=4), the clue ranges
/// per mine count below and techniques up to L5. `Difficulty.customMinefield` carries it (M5a) and
/// `SettingsData.minefieldCustom` stores the last one (M5b).
public struct MinefieldCustom: Codable, Hashable, Sendable {
    public static let minesRange: ClosedRange<Int> = 1...3
    public static let techniqueRange: ClosedRange<Int> = 1...5
    public static let defaultMines: Int = 2
    public static let defaultClues: Int = 24
    public static let defaultTechnique: Int = 3

    /// Clue range for `mines` (clamped into `minesRange` first): N=1 12...40, N=2 14...44, N=3 16...44.
    public static func cluesRange(mines: Int) -> ClosedRange<Int> {
        switch clampInt(mines, minesRange) {
        case 1:
            return 12...40
        case 2:
            return 14...44
        default:
            return 16...44
        }
    }

    public var mines: Int
    public var clues: Int
    public var maxTechnique: Int

    /// Clamps the mines first, then the clues into the range of those mines (as `ClassicCustom.clamped`).
    public init(mines: Int = MinefieldCustom.defaultMines, clues: Int = MinefieldCustom.defaultClues,
                maxTechnique: Int = MinefieldCustom.defaultTechnique) {
        let m = clampInt(mines, MinefieldCustom.minesRange)
        self.mines = m
        self.clues = clampInt(clues, MinefieldCustom.cluesRange(mines: m))
        self.maxTechnique = clampInt(maxTechnique, MinefieldCustom.techniqueRange)
    }

    /// The same values clamped into their ranges (decoded values are not clamped automatically).
    public var clamped: MinefieldCustom {
        return MinefieldCustom(mines: mines, clues: clues, maxTechnique: maxTechnique)
    }

    /// Stable difficulty key for seed strings, "custom-n2-c24-t3" (cannot collide with the classic "custom-c32-t3"
    /// or the killer "custom-m4-g0"). `Difficulty.key` returns it for `.customMinefield`.
    public var key: String {
        let c = clamped
        return "custom-n\(c.mines)-c\(c.clues)-t\(c.maxTechnique)"
    }
}
