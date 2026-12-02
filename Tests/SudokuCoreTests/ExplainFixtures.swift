import Foundation
import SudokuCore

/// Shared explain fixtures of the test target (teach E2).
///
/// Since E2, inkala's trace goes through tiers 2-3 (a few seconds in a debug build), so it is computed once per test
/// process and shared. The two extra killer layouts were generated (unique) with the repository's JS prototype
/// (`sudoku-orch-20261201/proto`, orch scratch/e2/gen.js) and checked with the E2 Python port of the engine
/// (orch scratch/e2/port2.py); `SamplePuzzles.killerFixture` has no multi-row 45 and needs no trial, these do.
enum ExplainFixtures {

    static var inkala: Puzzle {
        return SamplePuzzles.classic(puzzle: SamplePuzzles.inkalaPuzzle, solution: SamplePuzzles.inkalaSolution)
    }

    /// `Explainer.trace(puzzle: inkala)`, computed on first use.
    static let inkalaTrace: SolveTrace? = Explainer.trace(puzzle: ExplainFixtures.inkala)

    /// Killer, no givens, unique, tier-1 level 4 (27 cages). Has every rule-of-45 shape: one-unit innie and outie,
    /// two-row innie and outie (port: steps 23, 24, 32, 33).
    static let killer45Map: String = "AAABBCCDDEFFBBCGDDHIIIIJGKKHLLMMJJNKOOLMMPNNQROOSSPPQQRTTSUVVVQTTWWUXXYYZZZWaaaaY"
    static let killer45Solution: String = "834651729561792438972438615745826193198374562326915847413287956257169384689543271"

    static var killer45: Puzzle {
        return SamplePuzzles.killer(map: killer45Map, solution: killer45Solution)
    }

    /// Killer, no givens, unique, tier 1 stuck after 84 steps (level 6); three trial steps (port: steps 84, 90, 95;
    /// the first ends in a dead house, the others in dead cells) and no reveal.
    static let killerTrialMap: String = "AABCCDDEEBBBCFFGEHBIIJJJGKHLIIMMNOKPLQRMSNOKPQQRRSNOKTUUUSSVWWTUUXXXVWWTYYZZZaabb"
    static let killerTrialSolution: String = "419726538578493621362581749783269415291845376645317982924638157856174293137952864"

    static var killerTrial: Puzzle {
        return SamplePuzzles.killer(map: killerTrialMap, solution: killerTrialSolution)
    }

    /// Steps of `technique` in `trace`, in order.
    static func steps(_ trace: SolveTrace, _ technique: Technique) -> [SolveStep] {
        return trace.steps.filter { (s: SolveStep) -> Bool in s.technique == technique }
    }

    static func placementCount(_ trace: SolveTrace) -> Int {
        return trace.steps.filter { (s: SolveStep) -> Bool in !s.placements.isEmpty }.count
    }

    static func cd(_ cell: Int, _ digit: UInt8) -> CellDigit {
        return CellDigit(cell: cell, digit: digit)
    }
}
