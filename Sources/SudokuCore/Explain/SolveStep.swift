import Foundation

/// A cell index (0...80) with a digit (1...9).
public struct CellDigit: Hashable, Sendable {
    public let cell: Int
    public let digit: UInt8

    public init(cell: Int, digit: UInt8) {
        self.cell = cell
        self.digit = digit
    }
}

/// A row, column or box; indices are 0-based (sentences show them 1-based).
public enum House: Hashable, Sendable {
    case row(Int)
    case column(Int)
    case box(Int)

    /// Index into `Board.units`: rows 0...8, columns 9...17, boxes 18...26.
    public var unitIndex: Int {
        switch self {
        case .row(let r): return r
        case .column(let c): return 9 + c
        case .box(let b): return 18 + b
        }
    }

    /// The nine cells of the house, ascending.
    public var cells: [Int] {
        let u: Int = unitIndex
        if u < 0 || u >= 27 { return [] }
        return Board.units[u]
    }

    /// The house of `Board.units[u]` (`u` in 0...26).
    static func unit(_ u: Int) -> House {
        if u < 9 { return .row(u) }
        if u < 18 { return .column(u - 9) }
        return .box(u - 18)
    }

    /// The house whose cells are `unit` (one of `Board.units`, ascending).
    /// A row keeps its row from the first to the last cell, a column its column; otherwise it is a box.
    static func of(unitCells unit: [Int]) -> House {
        let first: Int = unit[0]
        let last: Int = unit[unit.count - 1]
        if Board.rowOf[first] == Board.rowOf[last] { return .row(Board.rowOf[first]) }
        if Board.colOf[first] == Board.colOf[last] { return .column(Board.colOf[first]) }
        return .box(Board.boxOf[first])
    }
}

/// Shape of a step within its technique.
public enum StepVariant: String, Hashable, Sendable {
    case plain
    case naked
    case hidden
    case pointing
    case claiming
    case innie
    case outie
}

/// Sum facts of a killer step (E2). `target`: remaining cage sum, or 45 x units; `known`: sums already accounted for.
public struct SumFacts: Hashable, Sendable {
    public let target: Int
    public let known: Int
    public let emptyCells: Int
    /// Cage combination: surviving digit sets as ascending masks; otherwise [].
    public let combos: [UInt16]

    public init(target: Int, known: Int, emptyCells: Int, combos: [UInt16] = []) {
        self.target = target
        self.known = known
        self.emptyCells = emptyCells
        self.combos = combos
    }
}

/// Facts of an explain-only `trial` step (E2).
public struct TrialFacts: Hashable, Sendable {
    public let assumption: CellDigit
    /// Number of propagation steps until the contradiction.
    public let chain: Int
    /// The cell left without a candidate, if that was the contradiction.
    public let deadCell: Int?
    /// The house left without a place for a digit, if that was the contradiction.
    public let deadHouse: House?

    public init(assumption: CellDigit, chain: Int, deadCell: Int?, deadHouse: House?) {
        self.assumption = assumption
        self.chain = chain
        self.deadCell = deadCell
        self.deadHouse = deadHouse
    }
}

/// One explained deduction (PLAN-teach §3.1, §3.2). Facts only; sentences are built by the app.
///
/// Classic tier-1 shapes (teach E1):
/// - `nakedSingle`, `plain`: one placement; `cells` = [cell]; `digits` = its bit; `houses` = [row, column, box].
/// - `hiddenSingle`, `plain`: one placement; `cells` = [cell]; `digits` = its bit; `houses` = [the unit].
/// - `lockedCandidates`, `pointing`: `houses` = [box, line]; `claiming`: `houses` = [line, box]. `cells` = the cells
///   of `houses[0]` that hold the digit (all inside `houses[1]`); `digits` = the digit's bit; eliminations in
///   `houses[1]` outside `houses[0]`.
/// - `pair` / `triple`, `naked` or `hidden`: `cells` = the 2 or 3 pattern cells; `digits` = the 2 or 3 digits;
///   `houses` = [the unit]. Naked: eliminations of `digits` in the unit's other cells. Hidden: eliminations of the
///   other digits in the pattern cells.
/// - `xWing`, `plain`: `cells` = the 4 corners; `digits` = the digit's bit; `houses` = [base line 1, base line 2,
///   cover line 1, cover line 2] (rows then columns, or columns then rows); eliminations in the cover lines.
/// Killer tier-1 shapes (teach E2; the steps above occur in killer traces too):
/// - `cageCombination`, `plain`: `cages` = [k]; `cells` = the cage's empty cells; `digits` = the union of the surviving
///   combinations; `sum` = (target: remaining sum, known: placed sum, emptyCells, combos: surviving digit sets,
///   ascending masks); eliminations = candidates of those cells outside `digits`.
/// - `ruleOf45` (one house) / `ruleOf45Multi` (2...4 adjacent rows or columns), `innie` or `outie`: one placement;
///   `cells` = [cell]; `houses` = the region; the digit = `sum.target - sum.known`, `sum.emptyCells` 1. Innie: target
///   45 x houses, known = sums of the cages wholly inside (`cages`) + placed digits of the other region cells. Outie:
///   target = sums of every cage touching the region (`cages`), known = 45 x houses + their placed digits outside.
/// - `cageEnumeration`, `plain`: `cages` = [k]; `cells` = its 2...6 empty cells; `digits` = the union of the digits
///   used by some complete assignment; `sum` = (remaining, placed, emptyCells, []); eliminations = the rest.
/// Explain-only (teach E2, never graded):
/// - `trial`, `plain`: one elimination = `trial.assumption`; `cells` = [its cell]; `digits` = its bit; `houses` =
///   [trial.deadHouse] or []; `trial.chain` = propagation passes until `deadCell` (a cell without candidates) or
///   `deadHouse` (a house without a place for some digit) appeared.
/// - `reveal`, `plain`: one placement, the solution digit of the empty cell with the fewest candidates (lowest index
///   first); `cells` = [cell]; `houses` = [].
/// Every list is ascending (`eliminations` by cell, then digit). A placement also removes its digit from the
/// candidates of its peers (and, in killer, of its cage mates); those removals are not listed.
public struct SolveStep: Hashable, Sendable {
    public let technique: Technique
    public let variant: StepVariant
    /// 0 or 1 entries.
    public let placements: [CellDigit]
    public let eliminations: [CellDigit]
    /// Pattern cells: the single's cell, the subset cells, the X-Wing corners, the locked cells, the innie.
    public let cells: [Int]
    /// Digits of the pattern as a mask (bit `d - 1` = digit `d`).
    public let digits: UInt16
    /// Primary house first.
    public let houses: [House]
    /// Indices into `Puzzle.cages` (killer, E2).
    public let cages: [Int]
    public let sum: SumFacts?
    public let trial: TrialFacts?

    public init(technique: Technique, variant: StepVariant, placements: [CellDigit], eliminations: [CellDigit],
                cells: [Int], digits: UInt16, houses: [House], cages: [Int] = [], sum: SumFacts? = nil,
                trial: TrialFacts? = nil) {
        self.technique = technique
        self.variant = variant
        self.placements = placements
        self.eliminations = eliminations
        self.cells = cells
        self.digits = digits
        self.houses = houses
        self.cages = cages
        self.sum = sum
        self.trial = trial
    }
}
