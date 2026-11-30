import Foundation

/// Verified puzzles used by unit tests and UI fixtures (PLAN 2.11).
/// Grids are 81-character row-major strings, '0' = empty.
public enum SamplePuzzles {
    // MARK: - Classic

    public static let wikiPuzzle = "530070000600195000098000060800060003400803001700020006060000280000419005000080079"
    public static let wikiSolution = "534678912672195348198342567859761423426853791713924856961537284287419635345286179"

    public static let inkalaPuzzle = "800000000003600000070090200050007000000045700000100030001000068008500010090000400"
    public static let inkalaSolution = "812753649943682175675491283154237896369845721287169534521974368438526917796318452"

    /// Two solutions.
    public static let multiPuzzle = "000000000000005000098000060800060003400803001700020006060000280000419005000080079"
    /// No solution (no direct conflict among the givens).
    public static let nonePuzzle = "531070000600195000098000060800060003400803001700020006060000280000419005000080079"

    /// Shared solution of g1, g2 and g3.
    public static let s1 = "189367524274895136365412897846521973793684215521739468618953742432178659957246381"

    public static let g1Puzzle = "180007024070095130360000007006021003003000200500730400600000042032170050950200081"
    public static let g2Puzzle = "100300020204005030065012000840020000000604000000030068000950740030100609050006001"
    public static let g3Puzzle = "009067020000000100060012800800500003003604200500009008008950040002000000050240300"
    public static let g4Puzzle = "300008000400510060050003010520000000036000240000000097090600070040087002000200001"
    public static let g4Solution = "361798425489512763752463819527849136936175248814326597298651374143987652675234981"
    public static let g5Puzzle = "016030000070064003000500200007003005020000040100700900002005000400310050000070390"
    public static let g5Solution = "516237489278964513394581276987143625623859147145726938732495861469318752851672394"
    public static let g6Puzzle = "001008600809045073200030000000520930000000000012086000000060009340950802005800300"
    public static let g6Solution = "431278695869145273257639481674521938583794126912386547128463759346957812795812364"

    /// Parses an 81-character digit string; any non-digit character becomes 0.
    public static func grid(_ s: String) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(81)
        for b in s.utf8 {
            if b >= 48 && b <= 57 {
                out.append(b - 48)
            } else {
                out.append(0)
            }
        }
        return out
    }

    /// Builds a classic puzzle from digit strings.
    public static func classic(puzzle: String, solution: String) -> Puzzle {
        return Puzzle(mode: .classic, givens: grid(puzzle), solution: grid(solution), cages: [])
    }

    /// Grade-2 classic puzzle used by UI fixtures.
    public static var classicFixture: Puzzle {
        return classic(puzzle: g2Puzzle, solution: s1)
    }
}
