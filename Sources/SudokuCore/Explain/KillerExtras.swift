import Foundation

/// The three explain-only killer techniques of teach E6 (COPY-E5-E6-FINAL §5, PLAN-e4 §11.2). `Explainer` tries them
/// (45 法则（两格）, then 笼间组合, then 笼子必有数: a cage-against-cage clash in one unit is explained as such before the
/// cage's required digit clears the rest of the unit, which would otherwise always pre-empt its shared form) only when
/// every graded technique is stuck and only on request (`Explainer.trace(…, killerExtras:)`),
/// before the trial tier; one call finds at most one step. Never used by a grader, the generator or a census grade.
/// Every elimination is implied by the board, the cage sums and the rules alone:
/// - `ruleOf45Pair` (45 法则（两格）), one house or two adjacent rows / columns:
///   - `innie`: the region cells outside the cages lying wholly in it (at least one) are two empty cells (plus filled
///     ones); they sum to 45 x units minus those cages and the filled cells. If the two cells share a row, column or box, they
///     hold one of the 2-digit combinations of that sum that fit their candidates, and lose every candidate outside
///     those combinations (`sum.combos` = the combinations); otherwise each loses the candidates with no partner in
///     the other cell (`sum.combos` = []).
///   - `outie`: the cages lying wholly in the region plus one cage with exactly one cell outside cover all region
///     cells but one; the outside cell is larger than the uncovered cell by (their sums − 45 x units). Both cells
///     lose the candidates with no partner (equal digits are no partner when the cells share a house).
/// - `cageLock` (笼子必有数): a digit in every combination of a cage, whose cage cells holding it lie in one row,
///   column or box, leaves that unit's other cells.
/// - `cageClash` (笼间组合): two cages lying wholly in one unit, both without a filled cell: a combination of the
///   changed cage that leaves the other cage no combination is dropped, and the changed cage's cells lose the
///   candidates outside the kept combinations.
/// Step shapes (all `isKillerOnly`, with cages and sum facts, so `StepChecker` can re-derive them):
/// - pair innie: `cells` = the two loose cells; `houses` = the region; `cages` = the cages wholly inside;
///   `digits` = the kept candidates of both cells; `sum` = (45 x units, inside sums + filled loose cells, 2, combos).
/// - pair outie: `cells` = the uncovered cell and the outside cell (ascending); `cages` = the cages used;
///   `sum` = (45 x units, their sums, 2, []).
/// - cageLock `plain`: `cages` = [k]; `cells` = the cage cells holding the digit; `digits` = its bit; `houses` = [unit];
///   `sum` = (remaining, placed, empty cells, the cage's combinations).
/// - cageClash `plain`: `cages` = [changed, other]; `cells` = the changed cage's cells; `houses` = [unit];
///   `digits` = the union of the kept combinations; `sum` = (total, 0, cells, kept combinations).
/// (The finders themselves are the `CandidateGrid` extension below.)

/// Public entry to the three finders on a given board (teach E6): Core tests check hand-built positions with them.
/// `board` is the position (values and candidates of the empty cells), `cages` a partition of the grid; nil when the
/// board or the cages are malformed, or when the technique finds nothing. The first finder `Explainer` would use is
/// `step(board:cages:)`.
public enum KillerExtras {
    public static func step(board: BoardSnapshot, cages: [Cage]) -> SolveStep? {
        return grid(board, cages: cages)?.killerExtraStep()
    }

    public static func pairOf45(board: BoardSnapshot, cages: [Cage]) -> SolveStep? {
        return grid(board, cages: cages)?.pairOf45Step()
    }

    public static func cageClash(board: BoardSnapshot, cages: [Cage]) -> SolveStep? {
        return grid(board, cages: cages)?.cageClashStep()
    }

    public static func cageLock(board: BoardSnapshot, cages: [Cage]) -> SolveStep? {
        return grid(board, cages: cages)?.cageLockStep()
    }

    /// The killer grid of `board`: the values placed (cage state included), then the candidates of `board`.
    static func grid(_ board: BoardSnapshot, cages: [Cage]) -> CandidateGrid? {
        guard board.values.count == 81, board.candidates.count == 81, CageLayout.isPartition(cages) else { return nil }
        var grid = CandidateGrid(cages: cages, givens: board.values)
        for i in 0..<81 {
            grid.cand[i] = grid.values[i] == 0 ? board.candidates[i] & Board.allDigits : 0
        }
        return grid
    }
}

extension CandidateGrid {

    /// The first step of the three techniques (45 法则（两格）, 笼间组合, 笼子必有数), or nil.
    func killerExtraStep() -> SolveStep? {
        if cageOf.count != 81 || cageCells.isEmpty { return nil }
        if let s = pairOf45Step() { return s }
        if let s = cageClashStep() { return s }
        if let s = cageLockStep() { return s }
        return nil
    }

    /// Removes the step's eliminations.
    mutating func applyEliminations(_ step: SolveStep) {
        for e in step.eliminations where e.cell >= 0 && e.cell < 81 && e.digit >= 1 && e.digit <= 9 {
            cand[e.cell] &= ~Board.bit(e.digit)
        }
    }

    // MARK: - Helpers

    /// True if the two cells share a row, column or box.
    static func sameHouse(_ a: Int, _ b: Int) -> Bool {
        return Board.rowOf[a] == Board.rowOf[b] || Board.colOf[a] == Board.colOf[b] || Board.boxOf[a] == Board.boxOf[b]
    }

    /// The cage's empty cells (ascending) and its combinations: `emptyCells.count` digits summing to the remaining sum,
    /// none filled in the cage, all inside the union of the empty cells' candidates (ascending masks; as
    /// `CageFacts.allowed`).
    func cageAllowed(_ k: Int) -> (empty: [Int], allowed: [UInt16]) {
        let empty: [Int] = cageCells[k].filter { (c: Int) -> Bool in values[c] == 0 }.sorted()
        var union: UInt16 = 0
        for c in empty {
            union |= cand[c]
        }
        var allowed: [UInt16] = []
        for m in CageCombinations.masks(count: empty.count, sum: cageRem[k]) {
            if m & cageUsed[k] == 0 && m & ~union & Board.allDigits == 0 {
                allowed.append(m)
            }
        }
        return (empty: empty, allowed: allowed)
    }

    /// Eliminations of `cells` (ascending): every candidate outside `keep[x]` of cell `cells[x]`.
    func eliminations(_ cells: [Int], keep: [UInt16]) -> [CellDigit] {
        var result: [CellDigit] = []
        for (x, c) in cells.enumerated() where x < keep.count {
            let gone: UInt16 = cand[c] & ~keep[x] & Board.allDigits
            for d in 0..<9 where gone & digitMask(d) != 0 {
                result.append(CellDigit(cell: c, digit: UInt8(d + 1)))
            }
        }
        return result
    }

    /// Candidates of `cell` that have a partner in `other`: a candidate y of `other` with y = x + `offset`; equal
    /// digits are no partner when `distinct`.
    func partnered(_ cell: Int, _ other: Int, offset: Int, distinct: Bool) -> UInt16 {
        var keep: UInt16 = 0
        for d in 0..<9 where cand[cell] & digitMask(d) != 0 {
            let y: Int = d + 1 + offset
            if y < 1 || y > 9 { continue }
            if distinct && y == d + 1 { continue }
            if cand[other] & digitMask(y - 1) != 0 {
                keep |= digitMask(d)
            }
        }
        return keep
    }

    // MARK: - 45 法则（两格）

    func pairOf45Step() -> SolveStep? {
        for region in Region45.all where region.units <= 2 {
            if let s = pairOf45(region) { return s }
        }
        return nil
    }

    private func pairOf45(_ region: Region45) -> SolveStep? {
        let total: Int = 45 * region.units
        var touching: [Int] = []
        for c in region.cells {
            let k: Int = cageOf[c]
            if k >= 0 && !touching.contains(k) {
                touching.append(k)
            }
        }
        touching.sort()
        var inside: [Int] = []
        var insideSum: Int = 0
        var covered = [Bool](repeating: false, count: 81)
        for k in touching where cageCells[k].allSatisfy({ (c: Int) -> Bool in region.inside[c] }) {
            inside.append(k)
            insideSum += cageSum[k]
            for c in cageCells[k] {
                covered[c] = true
            }
        }
        let loose: [Int] = region.cells.filter { (c: Int) -> Bool in !covered[c] }.sorted()
        var filledLoose: Int = 0
        var emptyLoose: [Int] = []
        for c in loose {
            if values[c] != 0 {
                filledLoose += Int(values[c])
            } else {
                emptyLoose.append(c)
            }
        }
        var houses: [House] = []
        for x in 0..<region.units {
            houses.append(House.of(unitCells: Array(region.cells[(9 * x)..<(9 * x + 9)])))
        }
        // Sum form (at least one cage wholly inside, as the sentence names them).
        if emptyLoose.count == 2 && !inside.isEmpty {
            let a: Int = emptyLoose[0]
            let b: Int = emptyLoose[1]
            let value: Int = total - insideSum - filledLoose
            var combos: [UInt16] = []
            var keep: [UInt16] = [0, 0]
            if CandidateGrid.sameHouse(a, b) {
                var union: UInt16 = 0
                for m in CageCombinations.masks(count: 2, sum: value) {
                    let low: Int = m.trailingZeroBitCount
                    let high: Int = 15 - m.leadingZeroBitCount
                    let straight: Bool = cand[a] & digitMask(low) != 0 && cand[b] & digitMask(high) != 0
                    let crossed: Bool = cand[a] & digitMask(high) != 0 && cand[b] & digitMask(low) != 0
                    if straight || crossed {
                        combos.append(m)
                        union |= m
                    }
                }
                keep = [union, union]
            } else {
                keep = [splitKeep(a, b, sum: value), splitKeep(b, a, sum: value)]
            }
            let removed: [CellDigit] = eliminations([a, b], keep: keep)
            if !removed.isEmpty {
                let sum = SumFacts(target: total, known: insideSum + filledLoose, emptyCells: 2, combos: combos)
                return SolveStep(technique: .ruleOf45Pair, variant: .innie, placements: [], eliminations: removed,
                                 cells: [a, b], digits: keep[0] | keep[1], houses: houses, cages: inside, sum: sum)
            }
        }
        // Difference form: the inside cages plus one cage with exactly one cell outside.
        for k in touching where !inside.contains(k) {
            let outside: [Int] = cageCells[k].filter { (c: Int) -> Bool in !region.inside[c] }
            if outside.count != 1 { continue }
            let o: Int = outside[0]
            let rest: [Int] = loose.filter { (c: Int) -> Bool in !cageCells[k].contains(c) }
            if rest.count != 1 { continue }
            let i: Int = rest[0]
            if values[i] != 0 || values[o] != 0 { continue }
            var used: [Int] = inside
            used.append(k)
            used.sort()
            let usedSum: Int = insideSum + cageSum[k]
            let v: Int = usedSum - total
            let share: Bool = CandidateGrid.sameHouse(i, o)
            if v == 0 && share { continue }
            let keepInnie: UInt16 = partnered(i, o, offset: v, distinct: share)
            let keepOutie: UInt16 = partnered(o, i, offset: -v, distinct: share)
            let cells: [Int] = i < o ? [i, o] : [o, i]
            let keep: [UInt16] = i < o ? [keepInnie, keepOutie] : [keepOutie, keepInnie]
            let removed: [CellDigit] = eliminations(cells, keep: keep)
            if !removed.isEmpty {
                let sum = SumFacts(target: total, known: usedSum, emptyCells: 2, combos: [])
                return SolveStep(technique: .ruleOf45Pair, variant: .outie, placements: [], eliminations: removed,
                                 cells: cells, digits: keepInnie | keepOutie, houses: houses, cages: used, sum: sum)
            }
        }
        return nil
    }

    /// Candidates x of `cell` with `sum` − x a candidate of `other` (equal digits allowed: the cells share no house).
    private func splitKeep(_ cell: Int, _ other: Int, sum: Int) -> UInt16 {
        var keep: UInt16 = 0
        for d in 0..<9 where cand[cell] & digitMask(d) != 0 {
            let y: Int = sum - (d + 1)
            if y >= 1 && y <= 9 && cand[other] & digitMask(y - 1) != 0 {
                keep |= digitMask(d)
            }
        }
        return keep
    }

    // MARK: - 笼子必有数

    func cageLockStep() -> SolveStep? {
        for k in 0..<cageCells.count {
            let facts: (empty: [Int], allowed: [UInt16]) = cageAllowed(k)
            if facts.empty.isEmpty || facts.allowed.isEmpty { continue }
            var required: UInt16 = Board.allDigits
            for m in facts.allowed {
                required &= m
            }
            for d in 0..<9 where required & digitMask(d) != 0 {
                let bit: UInt16 = digitMask(d)
                let holders: [Int] = facts.empty.filter { (c: Int) -> Bool in cand[c] & bit != 0 }
                guard let first = holders.first else { continue }
                let candidatesUnits: [House] = [House.row(Board.rowOf[first]), House.column(Board.colOf[first]),
                                                House.box(Board.boxOf[first])]
                for unit in candidatesUnits {
                    let cells: [Int] = unit.cells
                    if !holders.allSatisfy({ (c: Int) -> Bool in cells.contains(c) }) { continue }
                    let targets: [Int] = cells.filter { (c: Int) -> Bool in
                        cageOf[c] != k && values[c] == 0 && cand[c] & bit != 0
                    }
                    if targets.isEmpty { continue }
                    let removed: [CellDigit] = targets.map { (c: Int) -> CellDigit in
                        CellDigit(cell: c, digit: UInt8(d + 1))
                    }
                    let sum = SumFacts(target: cageRem[k], known: cageSum[k] - cageRem[k],
                                       emptyCells: facts.empty.count, combos: facts.allowed)
                    return SolveStep(technique: .cageLock, variant: .plain, placements: [], eliminations: removed,
                                     cells: holders, digits: bit, houses: [unit], cages: [k], sum: sum)
                }
            }
        }
        return nil
    }

    // MARK: - 笼间组合

    func cageClashStep() -> SolveStep? {
        let units: [[Int]] = Board.units
        for u in 0..<27 {
            let unit: [Int] = units[u]
            var ks: [Int] = []
            for c in unit {
                let k: Int = cageOf[c]
                if k < 0 || ks.contains(k) { continue }
                let whole: Bool = cageCells[k].allSatisfy { (x: Int) -> Bool in unit.contains(x) && values[x] == 0 }
                if whole {
                    ks.append(k)
                }
            }
            ks.sort()
            for b in ks {
                let changed: (empty: [Int], allowed: [UInt16]) = cageAllowed(b)
                if changed.allowed.isEmpty { continue }
                for a in ks where a != b {
                    let other: [UInt16] = cageAllowed(a).allowed
                    if other.isEmpty { continue }
                    let kept: [UInt16] = CandidateGrid.clashKept(changed.allowed, other: other)
                    if kept.isEmpty || kept.count == changed.allowed.count { continue }
                    var union: UInt16 = 0
                    for m in kept {
                        union |= m
                    }
                    let keep = [UInt16](repeating: union, count: changed.empty.count)
                    let removed: [CellDigit] = eliminations(changed.empty, keep: keep)
                    if removed.isEmpty { continue }
                    let sum = SumFacts(target: cageRem[b], known: 0, emptyCells: changed.empty.count, combos: kept)
                    return SolveStep(technique: .cageClash, variant: .plain, placements: [], eliminations: removed,
                                     cells: changed.empty, digits: union, houses: [House.unit(u)], cages: [b, a],
                                     sum: sum)
                }
            }
        }
        return nil
    }

    /// Combinations of `combos` that leave `other` at least one combination without a shared digit (order kept).
    static func clashKept(_ combos: [UInt16], other: [UInt16]) -> [UInt16] {
        return combos.filter { (x: UInt16) -> Bool in
            other.contains { (y: UInt16) -> Bool in x & y == 0 }
        }
    }
}
