import Foundation
import SudokuCore

/// APP-19 (PLAN-explain-flow-v2 §5.1): independent check of one explanation chapter. It never calls
/// `SolveTrace.premises`: it replays the trace's start, every placement before the target and the chapter's support
/// steps (in trace order) on the checker's own board, then re-derives each support step and the target there. So a
/// premise the slice missed shows up as a pattern that does not hold. Port: orch scratch/app19/chapters.py
/// (`check_chapter`).
extension StepChecker {

    /// Problems of `chapter` (empty = sound). `replayed`: `replay(trace)` when the caller has it (the real board
    /// before every step; the E6 steps compare against it), else computed here. `solution` nil skips the soundness
    /// checks.
    static func checkChapter(trace: SolveTrace, chapter: ExplainChapter, solution: [UInt8]?,
                             replayed: [BoardSnapshot]? = nil) -> [String] {
        let t: Int = chapter.target
        guard t >= 0, t < trace.steps.count, !trace.steps[t].placements.isEmpty else {
            return ["target \(t) is not a placement step"]
        }
        var previous: Int = -1
        for k in chapter.support {
            if k <= previous || k >= t || trace.steps[k].placements.count > 0 {
                return ["support \(chapter.support) is not ascending elimination steps before the target"]
            }
            previous = k
        }
        let real: [BoardSnapshot] = replayed ?? replay(trace)
        guard real.count == trace.steps.count + 1 else { return ["replayed boards do not match the trace"] }
        let layout = Layout(trace.cages)
        let wanted: Set<Int> = Set(chapter.support)
        var state: State = State(values: trace.start.values, candidates: trace.start.candidates)
        var result: [String] = []
        for i in 0..<t {
            let step: SolveStep = trace.steps[i]
            if !step.placements.isEmpty {
                apply(step, to: &state, layout: layout)
            } else if wanted.contains(i) {
                let label: String = "support step \(i) \(step.technique.rawValue)"
                for p in supportProblems(step, state: state, layout: layout, real: real[i]) {
                    result.append(label + ": " + p)
                }
                if let sol = solution {
                    for p in checkSound(step, solution: sol) {
                        result.append(label + ": " + p)
                    }
                }
                apply(step, to: &state, layout: layout)
            }
        }
        let target: SolveStep = trace.steps[t]
        for p in targetProblems(target, state: state, layout: layout) {
            result.append("target \(t) \(target.technique.rawValue): " + p)
        }
        if let sol = solution {
            for p in checkSound(target, solution: sol) {
                result.append("target \(t): " + p)
            }
        }
        return result
    }

    /// Relaxed form of `checkStep` for a support step on the chapter's board: the pattern holds and the recorded
    /// eliminations are a subset of what it implies there (the chapter's board may keep candidates the full trace
    /// removed, so the exact set can be larger).
    static func supportProblems(_ step: SolveStep, state: State, layout: Layout, real: BoardSnapshot) -> [String] {
        var allowed: Set<CellDigit> = []
        switch step.technique {
        case .lockedCandidates:
            guard step.houses.count == 2, step.digits.nonzeroBitCount == 1 else { return ["shape"] }
            let b: UInt16 = step.digits
            let digit: UInt8 = digits(of: b)[0]
            let primary: [Int] = cells(of: step.houses[0])
            let secondary: [Int] = cells(of: step.houses[1])
            for i in primary where !secondary.contains(i) && state.values[i] == 0 && state.candidates[i] & b != 0 {
                return ["\(digit) still fits cell \(i) of \(step.houses[0]) outside \(step.houses[1])"]
            }
            for i in secondary where !primary.contains(i) {
                allowed.insert(CellDigit(cell: i, digit: digit))
            }
        case .pair, .triple:
            guard step.houses.count == 1 else { return ["shape"] }
            let unit: [Int] = cells(of: step.houses[0])
            if step.variant == StepVariant.naked {
                var union: UInt16 = 0
                for i in step.cells {
                    if state.values[i] != 0 { return ["pattern cell \(i) is filled"] }
                    union |= state.candidates[i]
                }
                if union & ~step.digits & allDigits != 0 {
                    return ["pattern cells hold \(union), more than \(step.digits)"]
                }
                for i in unit where !step.cells.contains(i) {
                    for d in digits(of: step.digits) {
                        allowed.insert(CellDigit(cell: i, digit: d))
                    }
                }
            } else if step.variant == StepVariant.hidden {
                for d in digits(of: step.digits) {
                    for i in unit where !step.cells.contains(i) && state.values[i] == 0
                        && state.candidates[i] & bit(d) != 0 {
                        return ["digit \(d) also fits cell \(i) outside the pattern"]
                    }
                }
                for i in step.cells {
                    for d in digits(of: allDigits & ~step.digits) {
                        allowed.insert(CellDigit(cell: i, digit: d))
                    }
                }
            } else {
                return ["variant must be naked or hidden"]
            }
        case .xWing:
            guard step.houses.count == 4, step.digits.nonzeroBitCount == 1 else { return ["shape"] }
            let b: UInt16 = step.digits
            let digit: UInt8 = digits(of: b)[0]
            var cover: Set<Int> = Set(cells(of: step.houses[2]))
            cover.formUnion(cells(of: step.houses[3]))
            var base: Set<Int> = Set(cells(of: step.houses[0]))
            base.formUnion(cells(of: step.houses[1]))
            for i in base.sorted() where !cover.contains(i) && state.values[i] == 0 && state.candidates[i] & b != 0 {
                return ["\(digit) still fits base cell \(i) outside the cover lines"]
            }
            for i in cover where !base.contains(i) {
                allowed.insert(CellDigit(cell: i, digit: digit))
            }
        case .cageCombination:
            guard step.cages.count == 1, step.cages[0] >= 0, step.cages[0] < layout.cages.count else {
                return ["shape"]
            }
            let found = allowedCombos(step.cages[0], state: state, layout: layout)
            var union: UInt16 = 0
            for m in found.combos {
                union |= m
            }
            for i in found.empty {
                for d in digits(of: allDigits & ~union) {
                    allowed.insert(CellDigit(cell: i, digit: d))
                }
            }
        case .cageEnumeration:
            guard step.cages.count == 1, step.cages[0] >= 0, step.cages[0] < layout.cages.count else {
                return ["shape"]
            }
            let k: Int = step.cages[0]
            let cage = cageState(k, state: state, layout: layout)
            let remaining: Int = layout.cages[k].sum - cage.placed
            var support = [UInt16](repeating: 0, count: cage.empty.count)
            var chosen = [UInt8](repeating: 0, count: cage.empty.count)
            chapterEnumerate(0, cells: cage.empty, state: state, used: cage.used, left: remaining, chosen: &chosen,
                             support: &support)
            for (x, i) in cage.empty.enumerated() {
                for d in digits(of: allDigits & ~support[x]) {
                    allowed.insert(CellDigit(cell: i, digit: d))
                }
            }
        case .ruleOf45Pair, .cageLock, .cageClash:
            // No re-derivation of a given E6 step on a partial board: every candidate the step reads (its cells and
            // the cells of its cages; houses only bound where eliminations go) must be as on the real board.
            var read: Set<Int> = Set(step.cells)
            for k in step.cages where k >= 0 && k < layout.cages.count {
                read.formUnion(layout.cages[k].cells)
            }
            for i in read.sorted() where isValidCell(i) {
                if state.values[i] != real.values[i] || state.candidates[i] != real.candidates[i] {
                    return ["cell \(i) differs from the real board before the step"]
                }
            }
            return []
        case .trial:
            // An axiom: its sentence states the contradiction on the board shown (its propagation is not replayed).
            return []
        case .nakedSingle, .hiddenSingle, .ruleOf45, .ruleOf45Multi, .reveal:
            return ["a placement step cannot support a chapter"]
        }
        var result: [String] = []
        for e in step.eliminations where !allowed.contains(e) {
            result.append("elimination \(e.cell):\(e.digit) is not implied on the chapter's board")
        }
        return result
    }

    /// The target's pattern on the chapter's board: a naked single's only candidate, a hidden single's only place in
    /// its house, 45 arithmetic over the placed digits (`checkRuleOf45`); `reveal` needs nothing.
    static func targetProblems(_ step: SolveStep, state: State, layout: Layout) -> [String] {
        guard let p = step.placements.first, isValidCell(p.cell) else { return ["no placement"] }
        if state.values[p.cell] != 0 { return ["cell \(p.cell) is already filled"] }
        switch step.technique {
        case .nakedSingle:
            if state.candidates[p.cell] != bit(p.digit) {
                return ["cell \(p.cell) keeps candidates \(digits(of: state.candidates[p.cell]))"]
            }
            return []
        case .hiddenSingle:
            guard let house = step.houses.first else { return ["no house"] }
            var result: [String] = []
            if state.candidates[p.cell] & bit(p.digit) == 0 { result.append("\(p.digit) is not a candidate") }
            for i in cells(of: house) where i != p.cell && state.values[i] == 0
                && state.candidates[i] & bit(p.digit) != 0 {
                result.append("\(p.digit) also fits cell \(i)")
            }
            return result
        case .ruleOf45, .ruleOf45Multi:
            return checkRuleOf45(step, state: state, layout: layout)
        case .reveal:
            return []
        case .lockedCandidates, .pair, .triple, .xWing, .cageCombination, .cageEnumeration, .ruleOf45Pair,
             .cageLock, .cageClash, .trial:
            return ["\(step.technique.rawValue) does not place a digit"]
        }
    }

    /// Exact enumeration support (as `checkCageEnumeration`, own copy: that helper is private).
    private static func chapterEnumerate(_ t: Int, cells: [Int], state: State, used: UInt16, left: Int,
                                         chosen: inout [UInt8], support: inout [UInt16]) {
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
            chapterEnumerate(t + 1, cells: cells, state: state, used: used | bit(d), left: left - Int(d),
                             chosen: &chosen, support: &support)
        }
    }
}
