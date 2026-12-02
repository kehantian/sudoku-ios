import Foundation
import SudokuCore

/// Test-only re-derivation of classic tier-1 explain steps (teach E1, PLAN-teach §6.1, R4).
///
/// It keeps its own board (digits + candidates), computes peers and houses itself and shares no code with the
/// engine (`CandidateGrid`). For every step it checks, on the board before the step:
/// - the shape (technique, variant, counts of placements / eliminations / cells / houses);
/// - the pattern really holds (a naked single's cell has exactly that candidate, a pair's cells hold exactly its
///   digits, an X-Wing's base lines hold the digit only in the corners, ...);
/// - the eliminations are exactly the full set the pattern implies (so a missed or extra elimination fails), and
///   are not empty;
/// - with a solution: every placement is the solution digit and no elimination removes it.
/// Then it applies the step its own way. At the end the replayed board must equal `trace.end`.
enum StepChecker {

    static let allDigits: UInt16 = 0x1FF

    /// Own replay state.
    struct State: Equatable {
        var values: [UInt8]
        var candidates: [UInt16]
    }

    // MARK: - Entry points

    /// Every problem found in `trace` (empty = all steps check out). `solution` nil skips the soundness checks.
    static func problems(_ trace: SolveTrace, solution: [UInt8]?) -> [String] {
        var result: [String] = []
        let start: State = State(values: trace.start.values, candidates: trace.start.candidates)
        result.append(contentsOf: checkStart(start))
        if !result.isEmpty { return result }
        if trace.gradedStepCount != trace.steps.count {
            result.append("gradedStepCount \(trace.gradedStepCount) != steps \(trace.steps.count) (E1 has tier 1 only)")
        }
        var state: State = start
        for (n, step) in trace.steps.enumerated() {
            let label: String = "step \(n) \(step.technique.rawValue)/\(step.variant.rawValue)"
            for p in checkStep(step, state: state) {
                result.append(label + ": " + p)
            }
            if let sol = solution {
                for p in checkSound(step, solution: sol) {
                    result.append(label + ": " + p)
                }
            }
            apply(step, to: &state)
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
        var state: State = State(values: trace.start.values, candidates: trace.start.candidates)
        var result: [BoardSnapshot] = [BoardSnapshot(values: state.values, candidates: state.candidates)]
        for step in trace.steps {
            apply(step, to: &state)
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

    static func checkStart(_ s: State) -> [String] {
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
                for j in 0..<81 where sees(i, j) {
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
            if !trace.gradedSolved { result.append("outcome solved but gradedSolved false") }
            return result
        case .unfinished, .invalid:
            var result: [String] = []
            if filled { result.append("outcome \(trace.outcome) but the board is full") }
            if trace.gradedSolved { result.append("outcome \(trace.outcome) but gradedSolved true") }
            return result
        }
    }

    static func apply(_ step: SolveStep, to s: inout State) {
        for p in step.placements where isValidCell(p.cell) {
            let b: UInt16 = bit(p.digit)
            s.values[p.cell] = p.digit
            s.candidates[p.cell] = 0
            for j in 0..<81 where sees(p.cell, j) {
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

    static func checkStep(_ step: SolveStep, state: State) -> [String] {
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
        if !step.cages.isEmpty || step.sum != nil || step.trial != nil {
            return ["classic step carries killer or trial facts"]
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
        case .cageCombination, .ruleOf45, .cageEnumeration, .ruleOf45Multi, .trial, .reveal:
            return ["not a classic tier-1 technique"]
        }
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
