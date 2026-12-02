import Foundation

/// Recorder helpers of the classic techniques (teach E1) and the killer techniques (teach E2), PLAN-teach §2.5.
///
/// Each helper is called only inside `if trace != nil { ... }`, right before the technique mutates, and reads the
/// grid as it is at that moment. It derives the step's facts with the same predicate the technique uses on the next
/// lines, appends at most one `SolveStep`, and changes nothing but `trace`. Helpers for elimination techniques append
/// nothing when the pattern would eliminate nothing (the technique then makes no change either).
extension CandidateGrid {

    /// Naked single: 0-based digit `d` is the only candidate of cell `i`.
    mutating func recordNakedSingle(cell i: Int, digit d: Int) {
        let houses: [House] = [.row(Board.rowOf[i]), .column(Board.colOf[i]), .box(Board.boxOf[i])]
        let step = SolveStep(technique: .nakedSingle, variant: .plain,
                             placements: [CellDigit(cell: i, digit: UInt8(d + 1))], eliminations: [],
                             cells: [i], digits: digitMask(d), houses: houses)
        trace?.append(step)
    }

    /// Hidden single: in `Board.units[u]`, 0-based digit `d` fits only cell `i`.
    mutating func recordHiddenSingle(unit u: Int, cell i: Int, digit d: Int) {
        let step = SolveStep(technique: .hiddenSingle, variant: .plain,
                             placements: [CellDigit(cell: i, digit: UInt8(d + 1))], eliminations: [],
                             cells: [i], digits: digitMask(d), houses: [House.unit(u)])
        trace?.append(step)
    }

    /// Locked candidates: every candidate `d` of unit `primary` lies in unit `secondary`, so `d` goes from the rest
    /// of `secondary`. Pointing: primary = box, secondary = line. Claiming: primary = line, secondary = box.
    mutating func recordLocked(_ variant: StepVariant, primary: Int, secondary: Int, digit d: Int) {
        let bit: UInt16 = digitMask(d)
        let digit = UInt8(d + 1)
        let primaryCells: [Int] = Board.units[primary]
        var cells: [Int] = []
        for i in primaryCells where cand[i] & bit != 0 {
            cells.append(i)
        }
        var eliminations: [CellDigit] = []
        for i in Board.units[secondary] where !primaryCells.contains(i) && cand[i] & bit != 0 {
            eliminations.append(CellDigit(cell: i, digit: digit))
        }
        if eliminations.isEmpty { return }
        let step = SolveStep(technique: .lockedCandidates, variant: variant, placements: [],
                             eliminations: eliminations, cells: cells, digits: bit,
                             houses: [House.unit(primary), House.unit(secondary)])
        trace?.append(step)
    }

    /// Naked subset: the cells at positions `cellMask` of `unit` hold exactly `digits` (k digits in k cells), so
    /// those digits go from the unit's other cells.
    mutating func recordNakedSubset(size k: Int, unit: [Int], cellMask: UInt16, digits: UInt16) {
        var cells: [Int] = []
        var eliminations: [CellDigit] = []
        for x in 0..<9 {
            let i: Int = unit[x]
            if cellMask & digitMask(x) != 0 {
                cells.append(i)
            } else {
                appendDigits(of: cand[i] & digits, cell: i, to: &eliminations)
            }
        }
        if eliminations.isEmpty { return }
        let step = SolveStep(technique: k == 2 ? .pair : .triple, variant: .naked, placements: [],
                             eliminations: eliminations, cells: cells, digits: digits,
                             houses: [House.of(unitCells: unit)])
        trace?.append(step)
    }

    /// Hidden subset: `digits` (k digits) fit only the cells at positions `cellMask` of `unit` (k cells), so the
    /// other digits go from those cells.
    mutating func recordHiddenSubset(size k: Int, unit: [Int], digits: UInt16, cellMask: UInt16) {
        var cells: [Int] = []
        var eliminations: [CellDigit] = []
        for x in 0..<9 where cellMask & digitMask(x) != 0 {
            let i: Int = unit[x]
            cells.append(i)
            appendDigits(of: cand[i] & ~digits, cell: i, to: &eliminations)
        }
        if eliminations.isEmpty { return }
        let step = SolveStep(technique: k == 2 ? .pair : .triple, variant: .hidden, placements: [],
                             eliminations: eliminations, cells: cells, digits: digits,
                             houses: [House.of(unitCells: unit)])
        trace?.append(step)
    }

    /// X-Wing on 0-based digit `d`: base lines `base1`, `base2` (rows if `lines == 0`, else columns) hold `d` only
    /// in the two cover lines of `cover`, so `d` goes from the rest of the cover lines.
    mutating func recordXWing(lines t: Int, digit d: Int, base1 a1: Int, base2 a2: Int, cover: UInt16) {
        let bit: UInt16 = digitMask(d)
        let digit = UInt8(d + 1)
        var eliminations: [CellDigit] = []
        for a in 0..<9 where a != a1 && a != a2 {
            for b in 0..<9 where cover & digitMask(b) != 0 {
                let i: Int = t == 0 ? a * 9 + b : b * 9 + a
                if cand[i] & bit != 0 {
                    eliminations.append(CellDigit(cell: i, digit: digit))
                }
            }
        }
        if eliminations.isEmpty { return }
        eliminations.sort { (x: CellDigit, y: CellDigit) -> Bool in
            if x.cell != y.cell { return x.cell < y.cell }
            return x.digit < y.digit
        }
        let b1: Int = cover.trailingZeroBitCount
        let b2: Int = (cover & ~digitMask(b1)).trailingZeroBitCount
        var corners: [Int] = []
        for a in [a1, a2] {
            for b in [b1, b2] {
                corners.append(t == 0 ? a * 9 + b : b * 9 + a)
            }
        }
        corners.sort()
        let houses: [House] = t == 0
            ? [.row(a1), .row(a2), .column(b1), .column(b2)]
            : [.column(a1), .column(a2), .row(b1), .row(b2)]
        let step = SolveStep(technique: .xWing, variant: .plain, placements: [], eliminations: eliminations,
                             cells: corners, digits: bit, houses: houses)
        trace?.append(step)
    }

    // MARK: - Killer (teach E2)

    /// Cage combination (killer level 1): the empty cells of cage `k` keep only `allowed`, the union of the digit
    /// combinations that fit the remaining sum, avoid the cage's placed digits and use only digits of `union` (the
    /// candidates of its empty cells). `cells` = the empty cells; `digits` = `allowed`; `sum.combos` = the surviving
    /// combinations (ascending masks).
    mutating func recordCageCombination(cage k: Int, union: UInt16, allowed: UInt16) {
        let e: Int = cageEmpty[k]
        let rem: Int = cageRem[k]
        let used: UInt16 = cageUsed[k]
        var cells: [Int] = []
        var eliminations: [CellDigit] = []
        for i in cageCells[k].sorted() where values[i] == 0 {
            cells.append(i)
            appendDigits(of: cand[i] & ~allowed & Board.allDigits, cell: i, to: &eliminations)
        }
        if eliminations.isEmpty { return }
        var combos: [UInt16] = []
        if rem >= 0 && rem <= 45 && e >= 0 && e <= 9 {
            for c in CageCombinations.table[e][rem] where c & used == 0 && c & ~union == 0 {
                combos.append(c)
            }
        }
        let sum = SumFacts(target: rem, known: cageSum[k] - rem, emptyCells: e, combos: combos)
        let step = SolveStep(technique: .cageCombination, variant: .plain, placements: [], eliminations: eliminations,
                             cells: cells, digits: allowed, houses: [], cages: [k], sum: sum)
        trace?.append(step)
    }

    /// Rule of 45 (killer levels 3 / 4): 0-based digit `d` is the value of `cell`, the only unknown innie or outie of
    /// `region`. `target - known` = the digit. Innie: target 45 x units, known = sums of the cages fully inside plus
    /// the placed digits of the other region cells; `cages` = the cages fully inside. Outie: target = sums of every
    /// cage touching the region, known = 45 x units plus the placed digits outside; `cages` = every touching cage.
    /// `houses` = the region's units (one unit, or 2...4 adjacent rows or columns); one unit is `ruleOf45`, more are
    /// `ruleOf45Multi`.
    mutating func recordRuleOf45(_ region: Region45, _ variant: StepVariant, cell: Int, digit d: Int, target: Int,
                                 known: Int) {
        var houses: [House] = []
        var start: Int = 0
        while start + 9 <= region.cells.count {
            houses.append(House.of(unitCells: Array(region.cells[start..<(start + 9)])))
            start += 9
        }
        var touching: [Int] = []
        for i in region.cells {
            let k: Int = cageOf[i]
            if k >= 0 && !touching.contains(k) { touching.append(k) }
        }
        touching.sort()
        var cages: [Int] = []
        for k in touching {
            if variant == .innie && !cageIsInside(k, region: region) { continue }
            cages.append(k)
        }
        let technique: Technique = region.units == 1 ? .ruleOf45 : .ruleOf45Multi
        let sum = SumFacts(target: target, known: known, emptyCells: 1)
        let step = SolveStep(technique: technique, variant: variant,
                             placements: [CellDigit(cell: cell, digit: UInt8(d + 1))], eliminations: [],
                             cells: [cell], digits: digitMask(d), houses: houses, cages: cages, sum: sum)
        trace?.append(step)
    }

    /// Exact cage enumeration (killer level 3): each empty cell `cells[x]` of cage `k` keeps only `support[x]`, the
    /// digits it takes in some complete assignment of distinct digits matching the remaining sum. `cells` ascending;
    /// `digits` = the union of the supports.
    mutating func recordCageEnumeration(cage k: Int, cells: [Int], support: [UInt16]) {
        var order: [Int] = Array(0..<min(cells.count, support.count))
        order.sort { (a: Int, b: Int) -> Bool in cells[a] < cells[b] }
        var sortedCells: [Int] = []
        var digits: UInt16 = 0
        var eliminations: [CellDigit] = []
        for x in order {
            let i: Int = cells[x]
            sortedCells.append(i)
            digits |= support[x]
            appendDigits(of: cand[i] & ~support[x] & Board.allDigits, cell: i, to: &eliminations)
        }
        if eliminations.isEmpty { return }
        let rem: Int = cageRem[k]
        let sum = SumFacts(target: rem, known: cageSum[k] - rem, emptyCells: cells.count)
        let step = SolveStep(technique: .cageEnumeration, variant: .plain, placements: [], eliminations: eliminations,
                             cells: sortedCells, digits: digits, houses: [], cages: [k], sum: sum)
        trace?.append(step)
    }

    /// True if every cell of cage `k` lies in `region`.
    private func cageIsInside(_ k: Int, region: Region45) -> Bool {
        for c in cageCells[k] where !region.inside[c] {
            return false
        }
        return true
    }

    /// Appends one `CellDigit` per digit of `mask` (ascending) for `cell`.
    private func appendDigits(of mask: UInt16, cell: Int, to list: inout [CellDigit]) {
        if mask == 0 { return }
        for d in 0..<9 where mask & digitMask(d) != 0 {
            list.append(CellDigit(cell: cell, digit: UInt8(d + 1)))
        }
    }

    /// The grid's digits and candidates.
    var snapshot: BoardSnapshot {
        return BoardSnapshot(values: values, candidates: cand)
    }
}
