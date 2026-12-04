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

    // MARK: - Killer

    /// Cage map of `killerFixture`: one letter per cell, equal letters = same cage,
    /// cage order = order of first appearance. 30 cages, 2 one-cell cages, unique without givens.
    public static let killerMap = "ABCDDDEEEABCFFGGHIJKLMMMGHIKKLLLNGOOPKQRRNNSOPTQQRUVSSWTTTXUVYZWWabXccYZddaXXccYY"
    public static let killerSolution = "985274163241638957367519284732986541154327896896145372573491628419862735628753419"
    public static let killerSums: [Int] = [11, 12, 6, 13, 10, 9, 24, 13, 11, 3, 21, 26, 15, 21, 11,
                                           9, 11, 9, 18, 23, 6, 9, 10, 27, 15, 13, 17, 8, 16, 8]
    /// Same solution, a layout with exactly two solutions.
    public static let killerNonUniqueMap = "ABCDDDEEEABCFFGGHIJKLMMMGHIJKLLLNGOOJKPQQNNROJSPPQTURRVSSSWTUXYVZabWccXYZZaWWccXX"

    /// Builds a killer puzzle (no givens) from a cage map and a solution; sums come from the solution.
    public static func killer(map: String, solution: String) -> Puzzle {
        let sol = grid(solution)
        let chars: [UInt8] = Array(map.utf8)
        var ids: [UInt8] = []
        var lists: [[Int]] = []
        for i in 0..<min(81, chars.count) {
            let ch = chars[i]
            if let k = ids.firstIndex(of: ch) {
                lists[k].append(i)
            } else {
                ids.append(ch)
                lists.append([i])
            }
        }
        var cages: [Cage] = []
        for cells in lists {
            var sum = 0
            for c in cells where c < sol.count { sum += Int(sol[c]) }
            cages.append(Cage(cells: cells, sum: sum))
        }
        return Puzzle(mode: .killer, givens: [UInt8](repeating: 0, count: 81), solution: sol, cages: cages)
    }

    /// Killer puzzle used by tests and UI fixtures.
    public static var killerFixture: Puzzle {
        return killer(map: killerMap, solution: killerSolution)
    }

    /// Teach E6 lesson fixture: shipped level killer 专家 84 (`killer/expert/84`, no givens, 26 cages), baked as a
    /// literal (PLAN-teach §4.5). Tier 1 is stuck after 31 steps (grade 6); with `killerExtras` its explanation has no
    /// trial: 45 法则（两格） at step 32 (box 3), 笼间组合 at step 48 (shared form) and 笼子必有数 at step 49 (port: orch
    /// scratch/e6/practice_e6.py; Core: `KillerExtrasTests`).
    public static let killerE6Map = "AABBCCDEEAFBGGCDHEFFIJJJDHEKFFJJLLHMKKNNNOPHMQRSSTPPMMQRRUUUUUMVWWWWXXXYVWZZZZXYY"
    public static let killerE6Solution = "619273485378541296425986371961425738257398614843167952132754869584639127796812543"

    public static var killerE6: Puzzle {
        return killer(map: killerE6Map, solution: killerE6Solution)
    }

    /// Grade-2 classic puzzle used by UI fixtures.
    public static var classicFixture: Puzzle {
        return classic(puzzle: g2Puzzle, solution: s1)
    }
}
