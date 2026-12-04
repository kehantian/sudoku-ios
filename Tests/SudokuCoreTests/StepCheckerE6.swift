import Foundation
import SudokuCore

/// Teach E6: independent re-derivation of the three explain-only killer steps (COPY-E5-E6-FINAL §5). Uses only the
/// checker's own geometry and cage state (no engine code); mirrors orch scratch/e6/checker.py.
extension StepChecker {

    /// Every digit set of the cage's empty-cell count summing to its remaining sum, without a placed digit of the
    /// cage, inside the union of the empty cells' candidates (ascending masks).
    static func allowedCombos(_ k: Int, state: State, layout: Layout) -> (empty: [Int], combos: [UInt16]) {
        let cage = cageState(k, state: state, layout: layout)
        let remaining: Int = layout.cages[k].sum - cage.placed
        var union: UInt16 = 0
        for i in cage.empty {
            union |= state.candidates[i]
        }
        var combos: [UInt16] = []
        for m in 0..<512 {
            let mask = UInt16(m)
            if mask.nonzeroBitCount != cage.empty.count || digitSum(mask) != remaining { continue }
            if mask & cage.used != 0 || mask & ~union & allDigits != 0 { continue }
            combos.append(mask)
        }
        return (cage.empty, combos)
    }

    /// 45 法则（两格）: one house or two adjacent rows / columns; `innie` = the two empty loose cells make 45 x units minus
    /// the cages wholly inside and the filled loose cells (shared house: the candidates outside the fitting 2-digit
    /// combinations go; otherwise the candidates without a partner); `outie` = the used cages cover all region cells
    /// but one and stick out one cell, whose difference is fixed; the candidates without a partner go.
    static func checkPairOf45(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        guard step.placements.isEmpty, step.houses.count >= 1, step.houses.count <= 2, step.cells.count == 2,
              let sum = step.sum else {
            return ["shape"]
        }
        var result: [String] = []
        if step.houses.count == 2 {
            let a: House = step.houses[0]
            let b: House = step.houses[1]
            let lines: Bool = (isRow(a) && isRow(b)) || (isColumn(a) && isColumn(b))
            if !lines || houseIndex(b) != houseIndex(a) + 1 { result.append("two houses must be adjacent lines") }
        }
        var region: Set<Int> = []
        for h in step.houses {
            region.formUnion(cells(of: h))
        }
        let total: Int = 45 * step.houses.count
        if sum.target != total { result.append("target \(sum.target) != \(total)") }
        let a: Int = step.cells[0]
        let b: Int = step.cells[1]
        if a >= b || state.values[a] != 0 || state.values[b] != 0 { return result + ["cells \(step.cells)"] }
        var inside: [Int] = []
        for (k, cage) in layout.cages.enumerated() where cage.cells.allSatisfy({ (c: Int) -> Bool in region.contains(c) }) {
            inside.append(k)
        }
        var covered: Set<Int> = []
        for k in inside {
            covered.formUnion(layout.cages[k].cells)
        }
        var keepA: UInt16 = 0
        var keepB: UInt16 = 0
        switch step.variant {
        case .innie:
            if step.cages != inside { result.append("cages \(step.cages) != cages inside \(inside)") }
            var known: Int = 0
            for k in inside {
                known += layout.cages[k].sum
            }
            var empties: [Int] = []
            for i in region.sorted() where !covered.contains(i) {
                if state.values[i] == 0 { empties.append(i) } else { known += Int(state.values[i]) }
            }
            if empties != [a, b] { result.append("empty loose cells \(empties) != \(step.cells)") }
            if sum.known != known { result.append("known \(sum.known) != \(known)") }
            let value: Int = total - known
            if sees(a, b) {
                var fit: [UInt16] = []
                for m in 0..<512 {
                    let mask = UInt16(m)
                    if mask.nonzeroBitCount != 2 || digitSum(mask) != value { continue }
                    let ds: [UInt8] = digits(of: mask)
                    let ca: UInt16 = state.candidates[a]
                    let cb: UInt16 = state.candidates[b]
                    let straight: Bool = ca & bit(ds[0]) != 0 && cb & bit(ds[1]) != 0
                    let crossed: Bool = ca & bit(ds[1]) != 0 && cb & bit(ds[0]) != 0
                    if straight || crossed { fit.append(mask) }
                }
                if sum.combos != fit { result.append("combos \(sum.combos) != \(fit)") }
                var union: UInt16 = 0
                for m in fit {
                    union |= m
                }
                keepA = state.candidates[a] & union
                keepB = state.candidates[b] & union
            } else {
                if !sum.combos.isEmpty { result.append("split form lists combinations") }
                keepA = partners(a, b, state: state) { (x: Int) -> Int in value - x }
                keepB = partners(b, a, state: state) { (x: Int) -> Int in value - x }
            }
        case .outie:
            if !Set(inside).isSubset(of: Set(step.cages)) { result.append("used cages miss a cage inside") }
            var used: Set<Int> = []
            var usedSum: Int = 0
            for k in step.cages {
                if !layout.cages[k].cells.contains(where: { (c: Int) -> Bool in region.contains(c) }) {
                    result.append("cage \(k) does not touch the region")
                }
                used.formUnion(layout.cages[k].cells)
                usedSum += layout.cages[k].sum
            }
            let missing: [Int] = region.filter { (c: Int) -> Bool in !used.contains(c) }.sorted()
            let out: [Int] = used.filter { (c: Int) -> Bool in !region.contains(c) }.sorted()
            if missing.count != 1 || out.count != 1 || Set(missing + out) != Set([a, b]) {
                return result + ["innie \(missing) / outie \(out) != \(step.cells)"]
            }
            if sum.known != usedSum { result.append("known \(sum.known) != used sum \(usedSum)") }
            if !sum.combos.isEmpty { result.append("difference form lists combinations") }
            let v: Int = usedSum - total
            let innie: Int = missing[0]
            let distinct: Bool = sees(a, b)
            let keepInnie: UInt16 = partners(innie, out[0], state: state, distinct: distinct) { (x: Int) -> Int in x + v }
            let keepOutie: UInt16 = partners(out[0], innie, state: state, distinct: distinct) { (x: Int) -> Int in x - v }
            keepA = innie == a ? keepInnie : keepOutie
            keepB = innie == a ? keepOutie : keepInnie
        case .plain, .naked, .hidden, .pointing, .claiming:
            return result + ["variant must be innie or outie"]
        }
        var expected: [CellDigit] = []
        for (c, keep) in [(a, keepA), (b, keepB)] {
            for d in digits(of: state.candidates[c] & ~keep & allDigits) {
                expected.append(CellDigit(cell: c, digit: d))
            }
        }
        if step.digits != keepA | keepB { result.append("digits \(step.digits) != kept \(keepA | keepB)") }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }

    /// Candidates x of `cell` whose partner `partner(x)` is a candidate of `other` (and differs from x when `distinct`).
    static func partners(_ cell: Int, _ other: Int, state: State, distinct: Bool = false,
                         partner: (Int) -> Int) -> UInt16 {
        var keep: UInt16 = 0
        for d in digits(of: state.candidates[cell]) {
            let y: Int = partner(Int(d))
            if y < 1 || y > 9 { continue }
            if distinct && y == Int(d) { continue }
            if state.candidates[other] & bit(UInt8(y)) != 0 {
                keep |= bit(d)
            }
        }
        return keep
    }

    /// 笼子必有数: the digit is in every combination of the cage; `cells` = the empty cage cells holding it, all in the
    /// unit; eliminations = exactly the unit's other cells (outside the cage) holding it.
    static func checkCageLock(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        guard step.variant == .plain, step.placements.isEmpty, step.houses.count == 1, step.cages.count == 1,
              step.digits.nonzeroBitCount == 1, let sum = step.sum else {
            return ["shape"]
        }
        var result: [String] = []
        let k: Int = step.cages[0]
        let facts = allowedCombos(k, state: state, layout: layout)
        let d: UInt8 = digits(of: step.digits)[0]
        let b: UInt16 = bit(d)
        if facts.combos.isEmpty { result.append("cage \(k) has no combination") }
        for m in facts.combos where m & b == 0 {
            result.append("combination \(m) lacks \(d)")
        }
        if sum.combos != facts.combos { result.append("combos \(sum.combos) != \(facts.combos)") }
        let holders: [Int] = facts.empty.filter { (c: Int) -> Bool in state.candidates[c] & b != 0 }
        if step.cells != holders { result.append("cells \(step.cells) != holders \(holders)") }
        let unit: [Int] = cells(of: step.houses[0])
        for c in holders where !unit.contains(c) {
            result.append("holder \(c) outside the unit")
        }
        var expected: [CellDigit] = []
        for c in unit where layout.cageOf[c] != k && state.values[c] == 0 && state.candidates[c] & b != 0 {
            expected.append(CellDigit(cell: c, digit: d))
        }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }

    /// 笼间组合: both cages wholly in the unit and without a placed digit; a combination of the changed cage
    /// (`cages[0]`) is dropped when every combination of the other shares a digit with it; eliminations = exactly the
    /// changed cage's candidates outside the kept combinations.
    static func checkCageClash(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        guard step.variant == .plain, step.placements.isEmpty, step.houses.count == 1, step.cages.count == 2,
              let sum = step.sum else {
            return ["shape"]
        }
        var result: [String] = []
        let changed: Int = step.cages[0]
        let other: Int = step.cages[1]
        let unit: [Int] = cells(of: step.houses[0])
        for k in [changed, other] {
            for c in layout.cages[k].cells where !unit.contains(c) || state.values[c] != 0 {
                result.append("cage \(k) cell \(c) outside the unit or filled")
            }
        }
        let mine = allowedCombos(changed, state: state, layout: layout)
        let theirs = allowedCombos(other, state: state, layout: layout)
        let kept: [UInt16] = mine.combos.filter { (x: UInt16) -> Bool in
            theirs.combos.contains { (y: UInt16) -> Bool in x & y == 0 }
        }
        if kept.isEmpty || kept.count == mine.combos.count { result.append("nothing or everything dropped") }
        if sum.combos != kept { result.append("kept \(sum.combos) != \(kept)") }
        if step.cells != mine.empty { result.append("cells \(step.cells) != \(mine.empty)") }
        var union: UInt16 = 0
        for m in kept {
            union |= m
        }
        if step.digits != union { result.append("digits \(step.digits) != \(union)") }
        var expected: [CellDigit] = []
        for c in mine.empty {
            for d in digits(of: state.candidates[c] & ~union & allDigits) {
                expected.append(CellDigit(cell: c, digit: d))
            }
        }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }
}
