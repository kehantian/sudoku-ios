import Foundation

/// The technique ladder L1–L5 of the minefield mode (plan §2.3) on top of `MineConstraintState`, shared by
/// `MineGrader` (recording off) and `MineExplainer` (recording on).
///
/// A "constraint" is (undecided cells S, mines still needed r). After L1 is stuck every live constraint has
/// 0 < r < |S|. Every technique is sound (each conclusion holds in every layout that meets the constraints) and
/// monotone (more decided cells, or more clues, only keep or strengthen what it can conclude), so the grader solving
/// a spec proves the solution unique, and adding right information never raises the grade (plan §2.3, §7.2).
///
/// - L1 saturation: one scan over all constraints in index order; each constraint with r = 0 (all safe) or r = |S|
///   (all mines) is recorded as one step and applied at once.
/// - L2 subset: the first ordered pair (A, B) of live constraints, A outer loop, in index order, with S_A ⊊ S_B whose
///   derived constraint (S_B∖S_A, r_B − r_A) is saturated.
/// - L3 overlap: the first unordered pair (A, B), A < B, with I = S_A ∩ S_B non-empty and neither set inside the
///   other. The mines x in I lie in [max(0, r_A − |S_A∖I|, r_B − |S_B∖I|), min(r_A, r_B, |I|)]; a side's own cells
///   are all safe (all mines) when that side's own mine count is 0 (full) at both ends of the range; I is all safe
///   when x can only be 0 and all mines when x can only be |I|. This is every conclusion the pair implies.
/// - L4 region: family P = 2 or 3 units of one kind, Q = 2 or 3 units of another kind (rows, columns, boxes; units of
///   one kind are disjoint). When ∪S_P ⊊ ∪S_Q, the derived constraint (∪S_Q∖∪S_P, Σr_Q − Σr_P) is checked for
///   saturation. Families are all unit pairs / triples (solved units included, which keeps the rule monotone); P runs
///   over rows, columns, boxes, then pairs before triples in lexicographic order, then Q the same way.
/// - L5 cases: windows W of at most `maxCaseCells` undecided cells: first S_A of each live constraint A, then
///   S_A ∪ S_B for live pairs A < B whose full cell sets touch. Every constraint with an undecided cell in W takes
///   part: one whose undecided cells all lie in W places exactly r mines there; one reaching outside places between
///   max(0, r − |S∖W|) and min(r, |S ∩ W|) there. A cell that is a mine (safe) in every feasible assignment of W is a
///   conclusion. The recorded premises are then pruned to an irreducible subset that still forces every conclusion.
///   (The plan sketched "a seed plus intersecting constraints, at most 5 constraints and 12 cells"; windows spanned by
///   one or two constraints keep the 12-cell bound and make the rule monotone. See the M3 report.)
///
/// Work units (plan §2.4) are spent from `budget`: 1 per constraint looked at in an L1 scan, 1 per propagation update
/// (`MineConstraintState.updates`), 1 per pair (L2, L3, L5 pairs) or family pair (L4) checked, 1 per constraint
/// gathered and 1 per search node in L5. Once the budget is below zero `exhausted` is set and every technique stops;
/// the grade is then "beyond", deterministically.
///
/// Deterministic: arrays in fixed orders only, no `Set` / `Dictionary` iteration, integers only.
struct MineDeducer {
    /// Largest L5 window (undecided cells).
    static let maxCaseCells = 12

    var state: MineConstraintState
    /// Work units left; negative once exhausted.
    var budget: Int
    /// Set when the budget went below zero.
    var exhausted: Bool
    /// When true every step is appended to `steps`.
    var recording: Bool
    var steps: [MineStep] = []
    /// `state.updates` already paid for.
    private var paidUpdates: Int

    /// The constraints of `spec` with `known` marks (81 entries, `.unknown` ignored) applied as decided cells.
    /// A contradictory `known` leaves `state.contradiction` set.
    init(spec: MineSpec, known: [MineMark]?, budget: Int, recording: Bool) {
        var state = MineConstraintState(spec: spec)
        if let known = known {
            state.apply(known)
        }
        self.state = state
        self.budget = budget
        self.exhausted = budget < 0
        self.recording = recording
        self.paidUpdates = state.updates
    }

    // MARK: - Budget

    /// Spends `units`; false once the budget is below zero.
    mutating func spend(_ units: Int) -> Bool {
        if exhausted { return false }
        budget -= units
        if budget < 0 {
            exhausted = true
            return false
        }
        return true
    }

    /// Pays for the propagation updates made since the last payment.
    @discardableResult
    mutating func payUpdates() -> Bool {
        let delta = state.updates - paidUpdates
        paidUpdates = state.updates
        return spend(delta)
    }

    // MARK: - Driver

    /// One pass of the lowest technique (up to `maxLevel`) that makes progress; returns its level, or 0 when every
    /// allowed technique is stuck, the budget is exhausted before progress, or the state is contradictory. After a
    /// return the caller checks `exhausted` and `state.contradiction`.
    mutating func step(maxLevel: Int) -> Int {
        if exhausted || state.contradiction { return 0 }
        if maxLevel >= MineTechniqueLevel.saturation && saturation() { return MineTechniqueLevel.saturation }
        if exhausted || state.contradiction { return 0 }
        if maxLevel >= MineTechniqueLevel.subset && subset() { return MineTechniqueLevel.subset }
        if exhausted || state.contradiction { return 0 }
        if maxLevel >= MineTechniqueLevel.overlap && overlap() { return MineTechniqueLevel.overlap }
        if exhausted || state.contradiction { return 0 }
        if maxLevel >= MineTechniqueLevel.region && region() { return MineTechniqueLevel.region }
        if exhausted || state.contradiction { return 0 }
        if maxLevel >= MineTechniqueLevel.cases && cases() { return MineTechniqueLevel.cases }
        return 0
    }

    /// The grading loop (same shape as `ClassicGrader.grade`): steps until solved, stuck, contradictory or out of
    /// budget. `techniqueCounts` has 7 entries and counts passes per level.
    mutating func runGrade(maxLevel: Int) -> Grade {
        var counts: [Int] = Array(repeating: 0, count: MineTechniqueLevel.beyond + 1)
        var highest = 0
        while true {
            if state.contradiction || exhausted {
                return Grade(level: MineTechniqueLevel.beyond, solved: false, techniqueCounts: counts)
            }
            if state.isSolved {
                return Grade(level: highest, solved: true, techniqueCounts: counts)
            }
            let used = step(maxLevel: maxLevel)
            if used == 0 {
                return Grade(level: MineTechniqueLevel.beyond, solved: false, techniqueCounts: counts)
            }
            counts[used] += 1
            if used > highest { highest = used }
        }
    }

    /// Records `step` (when recording) and decides its conclusions. False on a contradiction.
    @discardableResult
    mutating func apply(_ step: MineStep) -> Bool {
        if recording { steps.append(step) }
        for i in step.mines {
            if !state.assign(i, mine: true) { break }
        }
        if !state.contradiction {
            for i in step.safes {
                if !state.assign(i, mine: false) { break }
            }
        }
        payUpdates()
        return !state.contradiction
    }

    // MARK: - Helpers

    /// Constraints with undecided cells, ascending.
    func liveConstraints() -> [Int] {
        var result: [Int] = []
        let list = state.constraints
        result.reserveCapacity(list.count)
        for k in 0..<list.count where !list[k].unknown.isEmpty {
            result.append(k)
        }
        return result
    }

    /// `constraint` as it stands now.
    static func premise(_ c: MineConstraint) -> MinePremise {
        return MinePremise(ref: c.ref, total: c.total, knownMines: c.total - c.remaining, unknown: c.unknown.cells)
    }

    static func shape(mines: MineBits, safes: MineBits) -> MineStepVariant {
        if mines.isEmpty { return .allSafe }
        if safes.isEmpty { return .allMines }
        return .both
    }

    static func isUnit(_ c: MineConstraint) -> Bool {
        if case .unit = c.ref { return true }
        return false
    }

    // MARK: - L1 saturation

    /// One scan: every saturated constraint is one step, applied at once. True when anything was decided.
    mutating func saturation() -> Bool {
        var progressed = false
        var k = 0
        while k < state.constraints.count {
            if !spend(1) { return progressed }
            let c = state.constraints[k]
            k += 1
            let size = c.unknown.count
            if size == 0 { continue }
            let mine: Bool
            if c.remaining == 0 {
                mine = false
            } else if c.remaining == size {
                mine = true
            } else {
                continue
            }
            let cells = c.unknown.cells
            let step = MineStep(technique: MineDeducer.isUnit(c) ? .unitSaturation : .clueSaturation,
                                variant: mine ? .allMines : .allSafe,
                                premises: [MineDeducer.premise(c)], firstGroup: 1,
                                mines: mine ? cells : [], safes: mine ? [] : cells)
            progressed = true
            if !apply(step) || exhausted { return true }
        }
        return progressed
    }

    // MARK: - L2 subset

    mutating func subset() -> Bool {
        let live = liveConstraints()
        for a in live {
            let ca = state.constraints[a]
            for b in live where b != a {
                if !spend(1) { return false }
                let cb = state.constraints[b]
                if ca.unknown == cb.unknown || !ca.unknown.isSubset(of: cb.unknown) { continue }
                let diff = cb.unknown.subtracting(ca.unknown)
                let d = cb.remaining - ca.remaining
                let mine: Bool
                if d == 0 {
                    mine = false
                } else if d == diff.count {
                    mine = true
                } else {
                    continue
                }
                let variant: MineStepVariant
                switch (MineDeducer.isUnit(ca), MineDeducer.isUnit(cb)) {
                case (false, true): variant = .clueInUnit
                case (true, false): variant = .unitInClue
                case (false, false): variant = .clueInClue
                case (true, true): variant = .unitInUnit
                }
                let cells = diff.cells
                let step = MineStep(technique: .subset, variant: variant,
                                    premises: [MineDeducer.premise(ca), MineDeducer.premise(cb)], firstGroup: 1,
                                    mines: mine ? cells : [], safes: mine ? [] : cells,
                                    region: cells, regionMines: d, regionMaxMines: d)
                apply(step)
                return true
            }
        }
        return false
    }

    // MARK: - L3 overlap

    mutating func overlap() -> Bool {
        let live = liveConstraints()
        var ia = 0
        while ia < live.count {
            let ca = state.constraints[live[ia]]
            var ib = ia + 1
            while ib < live.count {
                if !spend(1) { return false }
                let cb = state.constraints[live[ib]]
                ib += 1
                let shared = ca.unknown.intersection(cb.unknown)
                if shared.isEmpty { continue }
                let aOnly = ca.unknown.subtracting(shared)
                let bOnly = cb.unknown.subtracting(shared)
                if aOnly.isEmpty || bOnly.isEmpty { continue }
                let ra = ca.remaining
                let rb = cb.remaining
                let lo = max(0, max(ra - aOnly.count, rb - bOnly.count))
                let hi = min(shared.count, min(ra, rb))
                if lo > hi { continue }
                var mines = MineBits.empty
                var safes = MineBits.empty
                var aSafe = false
                var aMine = false
                var bSafe = false
                var bMine = false
                if lo == ra {
                    safes = safes.union(aOnly)
                    aSafe = true
                } else if hi == ra - aOnly.count {
                    mines = mines.union(aOnly)
                    aMine = true
                }
                if lo == rb {
                    safes = safes.union(bOnly)
                    bSafe = true
                } else if hi == rb - bOnly.count {
                    mines = mines.union(bOnly)
                    bMine = true
                }
                if hi == 0 {
                    safes = safes.union(shared)
                } else if lo == shared.count {
                    mines = mines.union(shared)
                }
                if mines.isEmpty && safes.isEmpty { continue }
                // Sentence order: the side whose own cells become safe first; otherwise the mine side second.
                let flip = (bSafe && !aSafe) || (!aSafe && !bSafe && aMine && !bMine)
                let first = flip ? cb : ca
                let second = flip ? ca : cb
                let step = MineStep(technique: .overlap, variant: MineDeducer.shape(mines: mines, safes: safes),
                                    premises: [MineDeducer.premise(first), MineDeducer.premise(second)],
                                    firstGroup: 1, mines: mines.cells, safes: safes.cells,
                                    region: shared.cells, regionMines: lo, regionMaxMines: hi)
                apply(step)
                return true
            }
            ia += 1
        }
        return false
    }

    // MARK: - L4 region counting

    /// Per unit kind (0 rows, 1 columns, 2 boxes): every pair, then every triple, of that kind's unit indices
    /// (`Board.units` order), lexicographic.
    static let families: [[[Int]]] = {
        var result: [[[Int]]] = []
        for kind in 0..<3 {
            var list: [[Int]] = []
            for x in 0..<9 {
                for y in (x + 1)..<9 {
                    list.append([9 * kind + x, 9 * kind + y])
                }
            }
            for x in 0..<9 {
                for y in (x + 1)..<9 {
                    for z in (y + 1)..<9 {
                        list.append([9 * kind + x, 9 * kind + y, 9 * kind + z])
                    }
                }
            }
            result.append(list)
        }
        return result
    }()

    mutating func region() -> Bool {
        var unions: [[MineBits]] = []
        var sums: [[Int]] = []
        for kind in 0..<3 {
            var kindUnions: [MineBits] = []
            var kindSums: [Int] = []
            for family in MineDeducer.families[kind] {
                var bits = MineBits.empty
                var sum = 0
                for u in family {
                    bits = bits.union(state.constraints[u].unknown)
                    sum += state.constraints[u].remaining
                }
                kindUnions.append(bits)
                kindSums.append(sum)
            }
            unions.append(kindUnions)
            sums.append(kindSums)
        }
        for pKind in 0..<3 {
            let pFamilies = MineDeducer.families[pKind]
            for p in 0..<pFamilies.count {
                let pBits = unions[pKind][p]
                if pBits.isEmpty { continue }
                for qKind in 0..<3 where qKind != pKind {
                    let qFamilies = MineDeducer.families[qKind]
                    for q in 0..<qFamilies.count {
                        if !spend(1) { return false }
                        let qBits = unions[qKind][q]
                        if pBits == qBits || !pBits.isSubset(of: qBits) { continue }
                        let diff = qBits.subtracting(pBits)
                        let d = sums[qKind][q] - sums[pKind][p]
                        let mine: Bool
                        if d == 0 {
                            mine = false
                        } else if d == diff.count {
                            mine = true
                        } else {
                            continue
                        }
                        let variant: MineStepVariant
                        if pKind != 2 && qKind != 2 {
                            variant = .fish
                        } else if pKind == 0 || qKind == 0 {
                            variant = .band
                        } else {
                            variant = .stack
                        }
                        var premises: [MinePremise] = []
                        for u in pFamilies[p] { premises.append(MineDeducer.premise(state.constraints[u])) }
                        for u in qFamilies[q] { premises.append(MineDeducer.premise(state.constraints[u])) }
                        let cells = diff.cells
                        let step = MineStep(technique: .region, variant: variant, premises: premises,
                                            firstGroup: pFamilies[p].count,
                                            mines: mine ? cells : [], safes: mine ? [] : cells,
                                            region: cells, regionMines: d, regionMaxMines: d)
                        apply(step)
                        return true
                    }
                }
            }
        }
        return false
    }

    // MARK: - L5 cases

    mutating func cases() -> Bool {
        let live = liveConstraints()
        var stamp: [Int] = Array(repeating: -1, count: state.constraints.count)
        var windowIndex = 0
        for a in live {
            if let step = caseStep(window: state.constraints[a].unknown, stamp: &stamp, windowIndex: windowIndex) {
                apply(step)
                return true
            }
            windowIndex += 1
            if exhausted { return false }
        }
        var ia = 0
        while ia < live.count {
            let ca = state.constraints[live[ia]]
            var ib = ia + 1
            while ib < live.count {
                if !spend(1) { return false }
                let cb = state.constraints[live[ib]]
                ib += 1
                if ca.cells.isDisjoint(with: cb.cells) { continue }
                let window = ca.unknown.union(cb.unknown)
                if window.count > MineDeducer.maxCaseCells || window == ca.unknown || window == cb.unknown {
                    continue
                }
                if let step = caseStep(window: window, stamp: &stamp, windowIndex: windowIndex) {
                    apply(step)
                    return true
                }
                windowIndex += 1
                if exhausted { return false }
            }
            ia += 1
        }
        return false
    }

    /// The L5 step of `window`, or nil (no forced cell, or the budget ran out). `stamp` de-duplicates gathered
    /// constraints (`stamp[k] == windowIndex` once gathered).
    mutating func caseStep(window: MineBits, stamp: inout [Int], windowIndex: Int) -> MineStep? {
        var gathered: [Int] = []
        for cell in window.cells {
            for k in state.cellConstraints[cell] where stamp[k] != windowIndex {
                stamp[k] = windowIndex
                gathered.append(k)
            }
        }
        gathered.sort()
        if !spend(gathered.count) { return nil }
        guard let full = enumerateCases(region: window, constraints: gathered, need: nil,
                                        stopWhenNothingForced: true) else { return nil }
        if full.count == 0 || (full.mines.isEmpty && full.safes.isEmpty) { return nil }
        let mines = full.mines
        let safes = full.safes
        let conclusions = mines.union(safes)
        // Prune to an irreducible premise set that still forces every conclusion (highest index tried first).
        var premises = gathered
        var index = premises.count - 1
        while index >= 0 {
            var candidate = premises
            candidate.remove(at: index)
            var cover = MineBits.empty
            for k in candidate { cover = cover.union(state.constraints[k].unknown) }
            let reduced = window.intersection(cover)
            if conclusions.isSubset(of: reduced) {
                if let result = enumerateCases(region: reduced, constraints: candidate,
                                               need: (mines: mines, safes: safes), stopWhenNothingForced: false),
                   result.count > 0, !result.lost {
                    premises = candidate
                }
                if exhausted { return nil }
            }
            index -= 1
        }
        var cover = MineBits.empty
        for k in premises { cover = cover.union(state.constraints[k].unknown) }
        let region = window.intersection(cover)
        guard let finalCases = enumerateCases(region: region, constraints: premises, need: (mines: mines, safes: safes),
                                         stopWhenNothingForced: false), !finalCases.lost else { return nil }
        var recorded: [MinePremise] = []
        for k in premises { recorded.append(MineDeducer.premise(state.constraints[k])) }
        return MineStep(technique: .cases, variant: MineDeducer.shape(mines: mines, safes: safes),
                        premises: recorded, firstGroup: recorded.count, mines: mines.cells, safes: safes.cells,
                        region: region.cells, arrangements: finalCases.count)
    }

    struct CaseResult {
        /// Feasible assignments seen (all of them unless the search stopped early).
        var count: Int
        /// Cells that are mines (safe) in every assignment seen.
        var mines: MineBits
        var safes: MineBits
        /// Pruning mode: a required conclusion is not forced.
        var lost: Bool
    }

    /// Feasible assignments of `region` (at most `maxCaseCells` undecided cells) under `constraints` (each must have
    /// an undecided cell in `region`): exact count when the constraint's undecided cells all lie in `region`, bounds
    /// otherwise. With `need`, stops (`lost`) as soon as one of those cells is not forced; with
    /// `stopWhenNothingForced`, stops as soon as no cell can be forced (the result then has no conclusion). Nil when
    /// the budget runs out (1 unit per search node).
    mutating func enumerateCases(region: MineBits, constraints: [Int], need: (mines: MineBits, safes: MineBits)?,
                                 stopWhenNothingForced: Bool) -> CaseResult? {
        let cells = region.cells
        var local: [Int] = Array(repeating: -1, count: 81)
        for (j, cell) in cells.enumerated() { local[cell] = j }
        var cellCons: [[Int]] = Array(repeating: [], count: cells.count)
        var lower: [Int] = []
        var upper: [Int] = []
        var inside: [Int] = []
        for (x, k) in constraints.enumerated() {
            let c = state.constraints[k]
            let t = c.unknown.intersection(region)
            let outside = c.unknown.count - t.count
            for cell in t.cells { cellCons[local[cell]].append(x) }
            if outside == 0 {
                lower.append(c.remaining)
                upper.append(c.remaining)
            } else {
                lower.append(max(0, c.remaining - outside))
                upper.append(min(c.remaining, t.count))
            }
            inside.append(t.count)
        }
        var needMines = 0
        var needSafes = 0
        if let need = need {
            for cell in need.mines.cells where local[cell] >= 0 { needMines |= 1 << local[cell] }
            for cell in need.safes.cells where local[cell] >= 0 { needSafes |= 1 << local[cell] }
        }
        var search = MineCaseSearch(cellCount: cells.count, cellConstraints: cellCons, lower: lower, upper: upper,
                                    free: inside, needMines: needMines, needSafes: needSafes,
                                    stopWhenNothingForced: stopWhenNothingForced,
                                    nodeLimit: max(0, budget))
        search.run(0)
        if search.outOfNodes {
            // The search hit the node limit (= the budget left): one more unit than is left exhausts the budget.
            _ = spend(search.nodes + 1)
            return nil
        }
        if !spend(search.nodes) { return nil }
        var mines = MineBits.empty
        var safes = MineBits.empty
        if search.count > 0 && !search.nothingForced {
            for j in 0..<cells.count {
                if search.always & (1 << j) != 0 { mines.insert(cells[j]) }
                if search.never & (1 << j) != 0 { safes.insert(cells[j]) }
            }
        }
        return CaseResult(count: search.count, mines: mines, safes: safes, lost: search.lost)
    }
}

/// Depth-first enumeration of the 0/1 assignments of up to `MineDeducer.maxCaseCells` local cells under count bounds
/// (L5). Cells are assigned in ascending local order, safe before mine.
struct MineCaseSearch {
    let cellCount: Int
    /// Per local cell: indices of the local constraints containing it.
    let cellConstraints: [[Int]]
    let lower: [Int]
    let upper: [Int]
    let needMines: Int
    let needSafes: Int
    let stopWhenNothingForced: Bool
    let nodeLimit: Int
    /// Per local constraint: mines placed so far, and its cells still unassigned.
    var placed: [Int]
    var free: [Int]
    var mask = 0
    var count = 0
    /// Cells that are mines (safe) in every assignment found so far.
    var always: Int
    var never: Int
    var nodes = 0
    var outOfNodes = false
    var lost = false
    var nothingForced = false

    init(cellCount: Int, cellConstraints: [[Int]], lower: [Int], upper: [Int], free: [Int], needMines: Int,
         needSafes: Int, stopWhenNothingForced: Bool, nodeLimit: Int) {
        self.cellCount = cellCount
        self.cellConstraints = cellConstraints
        self.lower = lower
        self.upper = upper
        self.needMines = needMines
        self.needSafes = needSafes
        self.stopWhenNothingForced = stopWhenNothingForced
        self.nodeLimit = nodeLimit
        self.placed = Array(repeating: 0, count: lower.count)
        self.free = free
        let full = (1 << cellCount) - 1
        self.always = full
        self.never = full
    }

    var stopped: Bool { outOfNodes || lost || nothingForced }

    mutating func run(_ j: Int) {
        if stopped { return }
        if nodes >= nodeLimit {
            outOfNodes = true
            return
        }
        nodes += 1
        if j == cellCount {
            count += 1
            always &= mask
            never &= ~mask
            if needMines & ~always != 0 || needSafes & ~never != 0 { lost = true }
            if stopWhenNothingForced && always == 0 && never == 0 { nothingForced = true }
            return
        }
        for v in 0..<2 {
            var ok = true
            for x in cellConstraints[j] {
                placed[x] += v
                free[x] -= 1
                if placed[x] > upper[x] || placed[x] + free[x] < lower[x] { ok = false }
            }
            if ok {
                if v == 1 { mask |= 1 << j }
                run(j + 1)
                mask &= ~(1 << j)
            }
            for x in cellConstraints[j] {
                placed[x] -= v
                free[x] += 1
            }
            if stopped { return }
        }
    }
}
