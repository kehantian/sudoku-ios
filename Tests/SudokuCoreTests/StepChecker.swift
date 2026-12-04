import Foundation
import SudokuCore

/// Test-only re-derivation of explain steps (teach E1: classic tier 1; teach E2: killer tier 1, `trial`, `reveal`;
/// PLAN-teach §6.1, §3.3, R4).
///
/// It keeps its own board (digits + candidates), computes peers, houses, cage mates and cage combinations itself and
/// shares no code with the engine (`CandidateGrid`, `CageCombinations`). For every step it checks, on the board
/// before the step:
/// - the shape (technique, variant, counts of placements / eliminations / cells / houses);
/// - the pattern really holds (a naked single's cell has exactly that candidate, a pair's cells hold exactly its
///   digits, an X-Wing's base lines hold the digit only in the corners, ...);
/// - the eliminations are exactly the full set the pattern implies (so a missed or extra elimination fails), and
///   are not empty;
/// - killer: cage sums, surviving combinations, the 45 arithmetic and the exact enumeration support;
/// - teach E6 (`StepCheckerE6.swift`): 45 法则（两格）, 笼子必有数, 笼间组合 re-derived from the board and the cages;
/// - `trial`: the assumption was a candidate and is the only elimination, with exactly one dead cell or dead house;
///   `reveal`: the cell is the empty cell with the fewest candidates (lowest index first);
/// - with a solution: every placement is the solution digit and no elimination removes it (this is what makes a
///   `trial` sound; its propagation is not replayed here).
/// Then it applies the step its own way (a placement also clears its digit from the cell's cage mates). At the end
/// the replayed board must equal `trace.end`. Steps before `trace.gradedStepCount` must be graded techniques.
enum StepChecker {

    static let allDigits: UInt16 = 0x1FF

    /// Own replay state.
    struct State: Equatable {
        var values: [UInt8]
        var candidates: [UInt16]
    }

    /// Own cage geometry of a killer trace (`trace.cages`; empty for classic).
    struct Layout {
        let cages: [Cage]
        /// 81 entries, -1 = no cage.
        let cageOf: [Int]

        init(_ cages: [Cage]) {
            self.cages = cages
            var owner = [Int](repeating: -1, count: 81)
            for (k, cage) in cages.enumerated() {
                for c in cage.cells where c >= 0 && c < 81 {
                    owner[c] = k
                }
            }
            self.cageOf = owner
        }

        /// Same row, column or box, or the same cage.
        func related(_ a: Int, _ b: Int) -> Bool {
            if a == b { return false }
            if StepChecker.sees(a, b) { return true }
            return cageOf[a] >= 0 && cageOf[a] == cageOf[b]
        }
    }

    // MARK: - Entry points

    /// Every problem found in `trace` (empty = all steps check out). `solution` nil skips the soundness checks.
    static func problems(_ trace: SolveTrace, solution: [UInt8]?) -> [String] {
        var result: [String] = []
        let layout = Layout(trace.cages)
        let start: State = State(values: trace.start.values, candidates: trace.start.candidates)
        result.append(contentsOf: checkStart(start, layout: layout))
        if !result.isEmpty { return result }
        result.append(contentsOf: checkGradedPrefix(trace))
        var state: State = start
        for (n, step) in trace.steps.enumerated() {
            let label: String = "step \(n) \(step.technique.rawValue)/\(step.variant.rawValue)"
            for p in checkStep(step, state: state, layout: layout) {
                result.append(label + ": " + p)
            }
            if let sol = solution {
                for p in checkSound(step, solution: sol) {
                    result.append(label + ": " + p)
                }
            }
            apply(step, to: &state, layout: layout)
        }
        let end: State = State(values: trace.end.values, candidates: trace.end.candidates)
        if state != end {
            result.append("replayed end differs from the engine's end board")
        }
        result.append(contentsOf: checkOutcome(trace, replayed: state, solution: solution))
        return result
    }

    /// The board before every step and after the last one (`steps.count + 1` entries), replayed independently.
    static func replay(_ trace: SolveTrace) -> [BoardSnapshot] {
        let layout = Layout(trace.cages)
        var state: State = State(values: trace.start.values, candidates: trace.start.candidates)
        var result: [BoardSnapshot] = [BoardSnapshot(values: state.values, candidates: state.candidates)]
        for step in trace.steps {
            apply(step, to: &state, layout: layout)
            result.append(BoardSnapshot(values: state.values, candidates: state.candidates))
        }
        return result
    }

    // MARK: - Geometry (own tables)

    static func row(_ i: Int) -> Int { return i / 9 }
    static func column(_ i: Int) -> Int { return i % 9 }
    static func box(_ i: Int) -> Int { return (i / 27) * 3 + (i % 9) / 3 }

    static func sees(_ a: Int, _ b: Int) -> Bool {
        return a != b && (row(a) == row(b) || column(a) == column(b) || box(a) == box(b))
    }

    static func bit(_ digit: UInt8) -> UInt16 {
        if digit < 1 || digit > 9 { return 0 }
        return UInt16(1) << UInt16(digit - 1)
    }

    static func isValidCell(_ i: Int) -> Bool {
        return i >= 0 && i < 81
    }

    static func houseIndex(_ h: House) -> Int {
        switch h {
        case .row(let r): return r
        case .column(let c): return c
        case .box(let b): return b
        }
    }

    static func isRow(_ h: House) -> Bool {
        if case .row = h { return true }
        return false
    }

    static func isColumn(_ h: House) -> Bool {
        if case .column = h { return true }
        return false
    }

    static func isBox(_ h: House) -> Bool {
        if case .box = h { return true }
        return false
    }

    /// The nine cells of `h`, ascending; [] for an index outside 0...8.
    static func cells(of h: House) -> [Int] {
        let n: Int = houseIndex(h)
        if n < 0 || n > 8 { return [] }
        var result: [Int] = []
        switch h {
        case .row(let r):
            for c in 0..<9 { result.append(r * 9 + c) }
        case .column(let c):
            for r in 0..<9 { result.append(r * 9 + c) }
        case .box(let b):
            let r0: Int = (b / 3) * 3
            let c0: Int = (b % 3) * 3
            for r in r0..<(r0 + 3) {
                for c in c0..<(c0 + 3) { result.append(r * 9 + c) }
            }
        }
        return result
    }

    /// Digits 1...9 of `mask`, ascending.
    static func digits(of mask: UInt16) -> [UInt8] {
        var result: [UInt8] = []
        for d in 1...9 where mask & bit(UInt8(d)) != 0 {
            result.append(UInt8(d))
        }
        return result
    }

    static func sortedList(_ list: [CellDigit]) -> [CellDigit] {
        return list.sorted { (a: CellDigit, b: CellDigit) -> Bool in
            if a.cell != b.cell { return a.cell < b.cell }
            return a.digit < b.digit
        }
    }

    // MARK: - Start, outcome, apply

    static func checkStart(_ s: State, layout: Layout) -> [String] {
        guard s.values.count == 81, s.candidates.count == 81 else {
            return ["start board is not 81 cells"]
        }
        var result: [String] = []
        for i in 0..<81 {
            let v: UInt8 = s.values[i]
            if v > 9 {
                result.append("start cell \(i) has digit \(v)")
            } else if v != 0 {
                if s.candidates[i] != 0 { result.append("start cell \(i) is filled but has candidates") }
            } else {
                var used: UInt16 = 0
                for j in 0..<81 where layout.related(i, j) {
                    used |= bit(s.values[j])
                }
                let expected: UInt16 = ~used & allDigits
                if s.candidates[i] != expected {
                    result.append("start cell \(i) candidates \(s.candidates[i]) != \(expected)")
                }
            }
        }
        return result
    }

    static func checkOutcome(_ trace: SolveTrace, replayed: State, solution: [UInt8]?) -> [String] {
        let filled: Bool = !replayed.values.contains(0)
        switch trace.outcome {
        case .solved:
            var result: [String] = []
            if !filled { result.append("outcome solved but the board has empty cells") }
            if let sol = solution, replayed.values != sol { result.append("outcome solved but the board is not the solution") }
            let fallback: Bool = trace.steps.contains { (s: SolveStep) -> Bool in !s.technique.isGraded }
            if !trace.gradedSolved && !fallback { result.append("outcome solved by tier 1 but gradedSolved false") }
            if trace.gradedSolved && fallback { result.append("gradedSolved true but the trace uses trial or reveal") }
            return result
        case .unfinished, .invalid:
            var result: [String] = []
            if filled { result.append("outcome \(trace.outcome) but the board is full") }
            if trace.gradedSolved { result.append("outcome \(trace.outcome) but gradedSolved true") }
            return result
        }
    }

    static func apply(_ step: SolveStep, to s: inout State, layout: Layout) {
        for p in step.placements where isValidCell(p.cell) {
            let b: UInt16 = bit(p.digit)
            s.values[p.cell] = p.digit
            s.candidates[p.cell] = 0
            for j in 0..<81 where layout.related(p.cell, j) {
                s.candidates[j] &= ~b
            }
        }
        for e in step.eliminations where isValidCell(e.cell) {
            s.candidates[e.cell] &= ~bit(e.digit)
        }
    }

    static func checkSound(_ step: SolveStep, solution: [UInt8]) -> [String] {
        var result: [String] = []
        if solution.count != 81 { return ["solution is not 81 cells"] }
        for p in step.placements where isValidCell(p.cell) && solution[p.cell] != p.digit {
            result.append("places \(p.digit) in cell \(p.cell), solution has \(solution[p.cell])")
        }
        for e in step.eliminations where isValidCell(e.cell) && solution[e.cell] == e.digit {
            result.append("eliminates the solution digit \(e.digit) of cell \(e.cell)")
        }
        return result
    }

    // MARK: - Steps

    static func checkStep(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        for p in step.placements where !isValidCell(p.cell) || bit(p.digit) == 0 {
            return ["placement out of range"]
        }
        for e in step.eliminations where !isValidCell(e.cell) || bit(e.digit) == 0 {
            return ["elimination out of range"]
        }
        for c in step.cells where !isValidCell(c) {
            return ["pattern cell out of range"]
        }
        for h in step.houses where cells(of: h).isEmpty {
            return ["house out of range"]
        }
        for k in step.cages where k < 0 || k >= layout.cages.count {
            return ["cage index out of range"]
        }
        if step.technique.isKillerOnly {
            if step.trial != nil || step.sum == nil || step.cages.isEmpty {
                return ["killer step without sum and cage facts, or with trial facts"]
            }
        } else if step.technique == .trial {
            if !step.cages.isEmpty || step.sum != nil || step.trial == nil {
                return ["trial step without trial facts, or with killer facts"]
            }
        } else if !step.cages.isEmpty || step.sum != nil || step.trial != nil {
            return ["step carries killer or trial facts"]
        }
        switch step.technique {
        case .nakedSingle:
            return checkNakedSingle(step, state: state)
        case .hiddenSingle:
            return checkHiddenSingle(step, state: state)
        case .lockedCandidates:
            return checkLocked(step, state: state)
        case .pair:
            return checkSubset(step, size: 2, state: state)
        case .triple:
            return checkSubset(step, size: 3, state: state)
        case .xWing:
            return checkXWing(step, state: state)
        case .cageCombination:
            return checkCageCombination(step, state: state, layout: layout)
        case .ruleOf45, .ruleOf45Multi:
            return checkRuleOf45(step, state: state, layout: layout)
        case .cageEnumeration:
            return checkCageEnumeration(step, state: state, layout: layout)
        case .ruleOf45Pair:
            return checkPairOf45(step, state: state, layout: layout)
        case .cageLock:
            return checkCageLock(step, state: state, layout: layout)
        case .cageClash:
            return checkCageClash(step, state: state, layout: layout)
        case .trial:
            return checkTrial(step, state: state)
        case .reveal:
            return checkReveal(step, state: state)
        }
    }

    /// `steps[0..<gradedStepCount]` are graded (tier-1) steps; the step right after them, if any, is a fallback step
    /// (tier 1 was stuck there); a tier-1 solve has no fallback step at all.
    static func checkGradedPrefix(_ trace: SolveTrace) -> [String] {
        let n: Int = trace.gradedStepCount
        if n < 0 || n > trace.steps.count { return ["gradedStepCount \(n) out of 0...\(trace.steps.count)"] }
        var result: [String] = []
        for k in 0..<n where !trace.steps[k].technique.isGraded {
            result.append("step \(k) \(trace.steps[k].technique.rawValue) before the frozen grade is not graded")
        }
        if n < trace.steps.count && trace.steps[n].technique.isGraded {
            result.append("step \(n) right after the frozen grade is a graded technique")
        }
        if trace.gradedSolved && n != trace.steps.count {
            result.append("gradedSolved but gradedStepCount \(n) != steps \(trace.steps.count)")
        }
        return result
    }

    static func checkNakedSingle(_ step: SolveStep, state: State) -> [String] {
        guard step.variant == .plain, step.placements.count == 1, step.eliminations.isEmpty else {
            return ["shape"]
        }
        var result: [String] = []
        let p: CellDigit = step.placements[0]
        let c: Int = p.cell
        if state.values[c] != 0 { result.append("cell \(c) is already filled") }
        if state.candidates[c] != bit(p.digit) {
            result.append("cell \(c) candidates \(state.candidates[c]) are not exactly {\(p.digit)}")
        }
        if step.cells != [c] { result.append("cells \(step.cells) != [\(c)]") }
        if step.digits != bit(p.digit) { result.append("digits mask") }
        let houses: [House] = [.row(row(c)), .column(column(c)), .box(box(c))]
        if step.houses != houses { result.append("houses \(step.houses) != row, column, box of the cell") }
        return result
    }

    static func checkHiddenSingle(_ step: SolveStep, state: State) -> [String] {
        guard step.variant == .plain, step.placements.count == 1, step.eliminations.isEmpty,
              step.houses.count == 1 else {
            return ["shape"]
        }
        var result: [String] = []
        let p: CellDigit = step.placements[0]
        let c: Int = p.cell
        let b: UInt16 = bit(p.digit)
        let unit: [Int] = cells(of: step.houses[0])
        if !unit.contains(c) { result.append("cell \(c) is not in \(step.houses[0])") }
        if state.values[c] != 0 { result.append("cell \(c) is already filled") }
        if state.candidates[c] & b == 0 { result.append("cell \(c) does not hold candidate \(p.digit)") }
        for i in unit where state.values[i] == p.digit {
            result.append("\(p.digit) is already placed in the house at \(i)")
        }
        for i in unit where i != c && state.candidates[i] & b != 0 {
            result.append("\(p.digit) also fits cell \(i) of the house")
        }
        if step.cells != [c] { result.append("cells \(step.cells) != [\(c)]") }
        if step.digits != b { result.append("digits mask") }
        return result
    }

    static func checkLocked(_ step: SolveStep, state: State) -> [String] {
        guard step.placements.isEmpty, step.houses.count == 2, step.digits.nonzeroBitCount == 1,
              step.digits & ~allDigits == 0 else {
            return ["shape"]
        }
        let h0: House = step.houses[0]
        let h1: House = step.houses[1]
        switch step.variant {
        case .pointing:
            if !isBox(h0) || isBox(h1) { return ["pointing needs houses [box, line]"] }
        case .claiming:
            if isBox(h0) || !isBox(h1) { return ["claiming needs houses [line, box]"] }
        case .plain, .naked, .hidden, .innie, .outie:
            return ["variant must be pointing or claiming"]
        }
        var result: [String] = []
        let b: UInt16 = step.digits
        let digit: UInt8 = digits(of: b)[0]
        let primary: [Int] = cells(of: h0)
        let secondary: [Int] = cells(of: h1)
        let pattern: [Int] = primary.filter { (i: Int) -> Bool in state.candidates[i] & b != 0 }
        if pattern != step.cells { result.append("cells \(step.cells) != candidates of \(digit) in \(h0) \(pattern)") }
        if pattern.count < 2 { result.append("fewer than 2 pattern cells") }
        for i in pattern where !secondary.contains(i) {
            result.append("pattern cell \(i) is outside \(h1)")
        }
        var expected: [CellDigit] = []
        for i in secondary where !primary.contains(i) && state.candidates[i] & b != 0 {
            expected.append(CellDigit(cell: i, digit: digit))
        }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }

    static func checkSubset(_ step: SolveStep, size k: Int, state: State) -> [String] {
        guard step.placements.isEmpty, step.houses.count == 1, step.cells.count == k,
              step.digits.nonzeroBitCount == k, step.digits & ~allDigits == 0 else {
            return ["shape"]
        }
        let unit: [Int] = cells(of: step.houses[0])
        var result: [String] = []
        if step.cells != step.cells.sorted() || Set(step.cells).count != k {
            result.append("cells not ascending and distinct")
        }
        for i in step.cells {
            if !unit.contains(i) { result.append("cell \(i) is not in \(step.houses[0])") }
            if state.values[i] != 0 { result.append("cell \(i) is filled") }
        }
        if !result.isEmpty { return result }
        switch step.variant {
        case .naked:
            result.append(contentsOf: checkNakedSubset(step, unit: unit, state: state))
        case .hidden:
            result.append(contentsOf: checkHiddenSubset(step, unit: unit, state: state))
        case .plain, .pointing, .claiming, .innie, .outie:
            result.append("variant must be naked or hidden")
        }
        return result
    }

    static func checkNakedSubset(_ step: SolveStep, unit: [Int], state: State) -> [String] {
        var result: [String] = []
        var union: UInt16 = 0
        for i in step.cells {
            union |= state.candidates[i]
        }
        if union != step.digits { result.append("candidate union \(union) != digits \(step.digits)") }
        var expected: [CellDigit] = []
        for i in unit where !step.cells.contains(i) {
            for d in digits(of: state.candidates[i] & step.digits) {
                expected.append(CellDigit(cell: i, digit: d))
            }
        }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }

    static func checkHiddenSubset(_ step: SolveStep, unit: [Int], state: State) -> [String] {
        var result: [String] = []
        var covered: Set<Int> = []
        for d in digits(of: step.digits) {
            let b: UInt16 = bit(d)
            let places: [Int] = unit.filter { (i: Int) -> Bool in state.candidates[i] & b != 0 }
            if places.isEmpty { result.append("digit \(d) has no place in the house") }
            for i in places {
                if !step.cells.contains(i) { result.append("digit \(d) also fits cell \(i) outside the pattern") }
                covered.insert(i)
            }
        }
        if covered != Set(step.cells) { result.append("the digits do not cover exactly the pattern cells") }
        var expected: [CellDigit] = []
        for i in step.cells {
            for d in digits(of: state.candidates[i] & ~step.digits & allDigits) {
                expected.append(CellDigit(cell: i, digit: d))
            }
        }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }

    static func checkXWing(_ step: SolveStep, state: State) -> [String] {
        guard step.variant == .plain, step.placements.isEmpty, step.houses.count == 4, step.cells.count == 4,
              step.digits.nonzeroBitCount == 1, step.digits & ~allDigits == 0 else {
            return ["shape"]
        }
        let h: [House] = step.houses
        let rowBase: Bool = isRow(h[0]) && isRow(h[1]) && isColumn(h[2]) && isColumn(h[3])
        let columnBase: Bool = isColumn(h[0]) && isColumn(h[1]) && isRow(h[2]) && isRow(h[3])
        if !rowBase && !columnBase { return ["houses must be 2 base lines then 2 cover lines of the other kind"] }
        if h[0] == h[1] || h[2] == h[3] { return ["repeated line"] }
        var result: [String] = []
        let b: UInt16 = step.digits
        let digit: UInt8 = digits(of: b)[0]
        let base: [[Int]] = [cells(of: h[0]), cells(of: h[1])]
        let cover: [[Int]] = [cells(of: h[2]), cells(of: h[3])]
        var corners: [Int] = []
        for line in base {
            for i in line where cover[0].contains(i) || cover[1].contains(i) {
                corners.append(i)
            }
        }
        corners.sort()
        if corners != step.cells { result.append("cells \(step.cells) != corners \(corners)") }
        for line in base {
            let places: [Int] = line.filter { (i: Int) -> Bool in state.candidates[i] & b != 0 }
            let inCorners: [Int] = line.filter { (i: Int) -> Bool in corners.contains(i) }
            if places != inCorners {
                result.append("base line places \(places) of \(digit) are not the corners \(inCorners)")
            }
        }
        var expected: [CellDigit] = []
        for line in cover {
            for i in line where !base[0].contains(i) && !base[1].contains(i) && state.candidates[i] & b != 0 {
                expected.append(CellDigit(cell: i, digit: digit))
            }
        }
        result.append(contentsOf: compareEliminations(step.eliminations, sortedList(expected)))
        return result
    }

    // MARK: - Killer steps (teach E2)

    /// Sum of the digits of a 9-bit mask.
    static func digitSum(_ mask: UInt16) -> Int {
        var total: Int = 0
        for d in digits(of: mask) {
            total += Int(d)
        }
        return total
    }

    /// Cage `k` on the board: its empty cells (ascending), the mask of its placed digits and their sum.
    static func cageState(_ k: Int, state: State, layout: Layout) -> (empty: [Int], used: UInt16, placed: Int) {
        var empty: [Int] = []
        var used: UInt16 = 0
        var placed: Int = 0
        for c in layout.cages[k].cells.sorted() where isValidCell(c) {
            let v: UInt8 = state.values[c]
            if v == 0 {
                empty.append(c)
            } else {
                used |= bit(v)
                placed += Int(v)
            }
        }
        return (empty, used, placed)
    }

    /// Cage combination: `sum` = (remaining sum, placed sum, empty cells, every digit set of that size and sum that
    /// avoids the placed digits and uses only candidates of the empty cells); eliminations = every candidate of an
    /// empty cell outside the union of those sets.
    static func checkCageCombination(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        guard step.variant == .plain, step.placements.isEmpty, step.houses.isEmpty, step.cages.count == 1,
              let sum = step.sum else {
            return ["shape"]
        }
        var result: [String] = []
        let k: Int = step.cages[0]
        let cage = cageState(k, state: state, layout: layout)
        let remaining: Int = layout.cages[k].sum - cage.placed
        var union: UInt16 = 0
        for i in cage.empty {
            union |= state.candidates[i]
        }
        var combos: [UInt16] = []
        var allowed: UInt16 = 0
        for m in 0..<512 {
            let mask = UInt16(m)
            if mask.nonzeroBitCount != cage.empty.count || digitSum(mask) != remaining { continue }
            if mask & cage.used != 0 || mask & ~union & allDigits != 0 { continue }
            combos.append(mask)
            allowed |= mask
        }
        if cage.empty.isEmpty { result.append("cage \(k) has no empty cell") }
        if sum.target != remaining { result.append("target \(sum.target) != remaining sum \(remaining)") }
        if sum.known != cage.placed { result.append("known \(sum.known) != placed sum \(cage.placed)") }
        if sum.emptyCells != cage.empty.count { result.append("emptyCells \(sum.emptyCells) != \(cage.empty.count)") }
        if sum.combos != combos { result.append("combos \(sum.combos) != \(combos)") }
        if step.cells != cage.empty { result.append("cells \(step.cells) != empty cage cells \(cage.empty)") }
        if step.digits != allowed { result.append("digits \(step.digits) != union of combos \(allowed)") }
        var expected: [CellDigit] = []
        for i in cage.empty {
            for d in digits(of: state.candidates[i] & ~allowed & allDigits) {
                expected.append(CellDigit(cell: i, digit: d))
            }
        }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }

    /// Rule of 45: the houses form the region (one house, or 2...4 adjacent rows or columns); the placed digit is
    /// `target - known`. Innie: target 45 x houses, `cages` = the cages wholly inside, known = their sums plus the
    /// placed digits of the other region cells, of which the cell is the only empty one. Outie: target = the sums of
    /// every cage touching the region (= `cages`), known = 45 x houses plus the placed digits of those cages outside
    /// the region, of which the cell is the only empty one.
    static func checkRuleOf45(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        guard step.placements.count == 1, step.eliminations.isEmpty, !step.houses.isEmpty, step.houses.count <= 4,
              let sum = step.sum else {
            return ["shape"]
        }
        var result: [String] = []
        let units: Int = step.houses.count
        if (units == 1) != (step.technique == .ruleOf45) { result.append("technique does not match \(units) houses") }
        if units > 1 {
            let rows: Bool = step.houses.allSatisfy { (h: House) -> Bool in isRow(h) }
            let columns: Bool = step.houses.allSatisfy { (h: House) -> Bool in isColumn(h) }
            let first: Int = houseIndex(step.houses[0])
            var adjacent: Bool = true
            for (x, h) in step.houses.enumerated() where houseIndex(h) != first + x {
                adjacent = false
            }
            if !(rows || columns) || !adjacent { result.append("houses are not adjacent rows or columns") }
        }
        if sum.emptyCells != 1 || !sum.combos.isEmpty { result.append("sum shape") }
        let p: CellDigit = step.placements[0]
        if step.cells != [p.cell] || step.digits != bit(p.digit) { result.append("cells or digits") }
        if state.values[p.cell] != 0 || state.candidates[p.cell] & bit(p.digit) == 0 {
            result.append("\(p.digit) is not a candidate of cell \(p.cell)")
        }
        var region: Set<Int> = []
        for h in step.houses {
            region.formUnion(cells(of: h))
        }
        var touching: [Int] = []
        for i in region.sorted() where layout.cageOf[i] >= 0 && !touching.contains(layout.cageOf[i]) {
            touching.append(layout.cageOf[i])
        }
        touching.sort()
        switch step.variant {
        case .innie:
            let inside: [Int] = touching.filter { (k: Int) -> Bool in
                layout.cages[k].cells.allSatisfy { (c: Int) -> Bool in region.contains(c) }
            }
            if step.cages != inside { result.append("cages \(step.cages) != cages inside \(inside)") }
            var covered: Set<Int> = []
            var known: Int = 0
            for k in inside {
                covered.formUnion(layout.cages[k].cells)
                known += layout.cages[k].sum
            }
            var empties: [Int] = []
            for i in region.sorted() where !covered.contains(i) {
                if state.values[i] == 0 { empties.append(i) } else { known += Int(state.values[i]) }
            }
            if empties != [p.cell] { result.append("empty innies \(empties) != [\(p.cell)]") }
            if sum.target != 45 * units { result.append("innie target \(sum.target)") }
            if sum.known != known { result.append("innie known \(sum.known) != \(known)") }
        case .outie:
            if step.cages != touching { result.append("cages \(step.cages) != touching cages \(touching)") }
            var target: Int = 0
            var known: Int = 45 * units
            var empties: [Int] = []
            for k in touching {
                target += layout.cages[k].sum
                for c in layout.cages[k].cells.sorted() where !region.contains(c) {
                    if state.values[c] == 0 { empties.append(c) } else { known += Int(state.values[c]) }
                }
            }
            if empties != [p.cell] { result.append("empty outies \(empties) != [\(p.cell)]") }
            if sum.target != target { result.append("outie target \(sum.target) != \(target)") }
            if sum.known != known { result.append("outie known \(sum.known) != \(known)") }
        case .plain, .naked, .hidden, .pointing, .claiming:
            result.append("variant must be innie or outie")
        }
        if Int(p.digit) != sum.target - sum.known { result.append("digit \(p.digit) != target - known") }
        return result
    }

    /// Exact cage enumeration (cages with 2...6 empty cells): each empty cell keeps the digits it takes in some
    /// assignment of distinct digits, none placed in the cage, each a candidate of its cell, summing to the remainder.
    static func checkCageEnumeration(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        guard step.variant == .plain, step.placements.isEmpty, step.houses.isEmpty, step.cages.count == 1,
              let sum = step.sum else {
            return ["shape"]
        }
        var result: [String] = []
        let k: Int = step.cages[0]
        let cage = cageState(k, state: state, layout: layout)
        let remaining: Int = layout.cages[k].sum - cage.placed
        if cage.empty.count < 2 || cage.empty.count > 6 { result.append("\(cage.empty.count) empty cells") }
        if sum.target != remaining || sum.known != cage.placed || sum.emptyCells != cage.empty.count
            || !sum.combos.isEmpty {
            result.append("sum facts \(sum)")
        }
        if step.cells != cage.empty { result.append("cells \(step.cells) != empty cage cells \(cage.empty)") }
        var support = [UInt16](repeating: 0, count: cage.empty.count)
        var chosen = [UInt8](repeating: 0, count: cage.empty.count)
        enumerate(0, cells: cage.empty, state: state, used: cage.used, left: remaining, chosen: &chosen,
                  support: &support)
        var union: UInt16 = 0
        var expected: [CellDigit] = []
        for (x, i) in cage.empty.enumerated() {
            union |= support[x]
            for d in digits(of: state.candidates[i] & ~support[x] & allDigits) {
                expected.append(CellDigit(cell: i, digit: d))
            }
        }
        if step.digits != union { result.append("digits \(step.digits) != union of supports \(union)") }
        result.append(contentsOf: compareEliminations(step.eliminations, expected))
        return result
    }

    private static func enumerate(_ t: Int, cells: [Int], state: State, used: UInt16, left: Int, chosen: inout [UInt8],
                                  support: inout [UInt16]) {
        if t == cells.count {
            if left == 0 {
                for x in 0..<t {
                    support[x] |= bit(chosen[x])
                }
            }
            return
        }
        for d in digits(of: state.candidates[cells[t]] & ~used & allDigits) where Int(d) <= left {
            chosen[t] = d
            enumerate(t + 1, cells: cells, state: state, used: used | bit(d), left: left - Int(d), chosen: &chosen,
                      support: &support)
        }
    }

    // MARK: - Fallback steps (teach E2)

    /// Trial: the assumption is a candidate of an empty cell and the only elimination; exactly one of dead cell /
    /// dead house; `houses` = [dead house] or []. Soundness (not the solution digit) is `checkSound`'s job.
    static func checkTrial(_ step: SolveStep, state: State) -> [String] {
        guard step.variant == .plain, step.placements.isEmpty, step.eliminations.count == 1,
              let facts = step.trial else {
            return ["shape"]
        }
        var result: [String] = []
        let a: CellDigit = facts.assumption
        if !isValidCell(a.cell) || bit(a.digit) == 0 { return ["assumption out of range"] }
        if step.eliminations[0] != a { result.append("the elimination is not the assumption") }
        if step.cells != [a.cell] || step.digits != bit(a.digit) { result.append("cells or digits") }
        if state.values[a.cell] != 0 || state.candidates[a.cell] & bit(a.digit) == 0 {
            result.append("assumption \(a.digit) is not a candidate of cell \(a.cell)")
        }
        if (facts.deadCell == nil) == (facts.deadHouse == nil) { result.append("needs exactly one of dead cell / house") }
        if let dead = facts.deadCell, !isValidCell(dead) { result.append("dead cell out of range") }
        let houses: [House] = facts.deadHouse.map { (h: House) -> [House] in [h] } ?? []
        if step.houses != houses { result.append("houses \(step.houses) != [dead house]") }
        if facts.chain < 0 { result.append("negative chain") }
        return result
    }

    /// Reveal: one placement in the empty cell with the fewest candidates (lowest index first), digit a candidate.
    static func checkReveal(_ step: SolveStep, state: State) -> [String] {
        guard step.variant == .plain, step.placements.count == 1, step.eliminations.isEmpty, step.houses.isEmpty else {
            return ["shape"]
        }
        var result: [String] = []
        let p: CellDigit = step.placements[0]
        if step.cells != [p.cell] || step.digits != bit(p.digit) { result.append("cells or digits") }
        if state.values[p.cell] != 0 || state.candidates[p.cell] & bit(p.digit) == 0 {
            result.append("\(p.digit) is not a candidate of cell \(p.cell)")
        }
        var best: Int = -1
        var bestCount: Int = 10
        for i in 0..<81 where state.values[i] == 0 && state.candidates[i].nonzeroBitCount < bestCount {
            best = i
            bestCount = state.candidates[i].nonzeroBitCount
        }
        if best != p.cell { result.append("cell \(p.cell) is not the fewest-candidate cell \(best)") }
        return result
    }

    /// The recorded eliminations must be ascending and equal the expected set, which must not be empty.
    static func compareEliminations(_ recorded: [CellDigit], _ expected: [CellDigit]) -> [String] {
        var result: [String] = []
        if expected.isEmpty { result.append("the pattern eliminates nothing") }
        if recorded != sortedList(recorded) { result.append("eliminations not ascending") }
        if sortedList(recorded) != sortedList(expected) {
            result.append("eliminations \(describe(recorded)) != expected \(describe(expected))")
        }
        return result
    }

    static func describe(_ list: [CellDigit]) -> String {
        let parts: [String] = list.map { (e: CellDigit) -> String in "\(e.cell):\(e.digit)" }
        return "[" + parts.joined(separator: " ") + "]"
    }
}
