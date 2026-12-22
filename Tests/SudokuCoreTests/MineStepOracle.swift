import Foundation
import SudokuCore

/// Independent step-validity oracle for minefield traces (plan §7.1 `MineStepOracle`, tests only).
///
/// It re-derives everything from row/column arithmetic and the board's public data (no `MineGeometry`, no grader
/// code): premises are recomputed from the marks before the step, conclusions are checked by exhaustive search over
/// the premises' undecided cells, L5 arrangement counts are re-enumerated, and the replay must end on the answer.
enum MineStepOracle {
    struct Report {
        var failures: [String] = []
        var steps = 0
        var maxNodes = 0
        var techniques: [MineTechnique: Int] = [:]
    }

    static func neighbours(_ i: Int) -> [Int] {
        let r = i / 9
        let c = i % 9
        var out: [Int] = []
        for rr in max(0, r - 1)...min(8, r + 1) {
            for cc in max(0, c - 1)...min(8, c + 1) where rr != r || cc != c {
                out.append(rr * 9 + cc)
            }
        }
        return out
    }

    static func houseCells(_ house: House) -> [Int] {
        switch house {
        case .row(let r): return (0..<9).map { r * 9 + $0 }
        case .column(let c): return (0..<9).map { $0 * 9 + c }
        case .box(let b):
            let r0 = (b / 3) * 3
            let c0 = (b % 3) * 3
            var out: [Int] = []
            for dr in 0..<3 {
                for dc in 0..<3 { out.append((r0 + dr) * 9 + c0 + dc) }
            }
            return out
        }
    }

    static func kind(_ house: House) -> Int {
        switch house {
        case .row: return 0
        case .column: return 1
        case .box: return 2
        }
    }

    /// The premise of `ref` recomputed from `before` (81 marks).
    static func recompute(_ ref: MineConstraintRef, board: MinefieldBoard, before: [MineMark]) -> MinePremise {
        let cells: [Int]
        let total: Int
        switch ref {
        case .unit(let house):
            cells = houseCells(house)
            total = board.n
        case .clue(let cell):
            cells = neighbours(cell)
            total = Int(board.clues[cell])
        }
        var known = 0
        var unknown: [Int] = []
        for i in cells {
            if before[i] == .mine { known += 1 }
            if before[i] == .unknown { unknown.append(i) }
        }
        return MinePremise(ref: ref, total: total, knownMines: known, unknown: unknown)
    }

    /// Whether the premises (each: exactly `remaining` mines among its `unknown` cells) admit an assignment with
    /// `fixed` cells at the given values. Depth-first search with count bounds; fixed cells first.
    static func satisfiable(_ premises: [MinePremise], fixed: [(cell: Int, mine: Bool)]) -> (sat: Bool, nodes: Int) {
        var order: [Int] = []
        var position: [Int] = Array(repeating: -1, count: 81)
        var forced: [Int] = Array(repeating: -1, count: 81)
        for f in fixed where position[f.cell] < 0 {
            position[f.cell] = order.count
            order.append(f.cell)
            forced[f.cell] = f.mine ? 1 : 0
        }
        for p in premises {
            for i in p.unknown where position[i] < 0 {
                position[i] = order.count
                order.append(i)
            }
        }
        var of: [[Int]] = Array(repeating: [], count: order.count)
        var free: [Int] = []
        var target: [Int] = []
        for (k, p) in premises.enumerated() {
            for i in p.unknown { of[position[i]].append(k) }
            free.append(p.unknown.count)
            target.append(p.remaining)
        }
        var placed: [Int] = Array(repeating: 0, count: premises.count)
        var nodes = 0
        func dfs(_ j: Int) -> Bool {
            nodes += 1
            if j == order.count { return true }
            let cell = order[j]
            let values: [Int] = forced[cell] >= 0 ? [forced[cell]] : [0, 1]
            for v in values {
                var ok = true
                for k in of[j] {
                    placed[k] += v
                    free[k] -= 1
                    if placed[k] > target[k] || placed[k] + free[k] < target[k] { ok = false }
                }
                let found = ok && dfs(j + 1)
                for k in of[j] {
                    placed[k] -= v
                    free[k] += 1
                }
                if found { return true }
            }
            return false
        }
        let sat = dfs(0)
        return (sat, nodes)
    }

    /// Assignments of `region` under L5 semantics: a premise whose undecided cells all lie in the region places
    /// exactly `remaining` mines there, one reaching outside places between max(0, remaining - outside) and
    /// min(remaining, inside). Plain enumeration of all 2^|region| assignments.
    static func caseCount(region: [Int], premises: [MinePremise]) -> Int {
        let m = region.count
        if m > 20 { return -1 }
        var count = 0
        for mask in 0..<(1 << m) {
            var ok = true
            for p in premises {
                var inside = 0
                var mines = 0
                for (j, cell) in region.enumerated() where p.unknown.contains(cell) {
                    inside += 1
                    if mask & (1 << j) != 0 { mines += 1 }
                }
                let outside = p.unknown.count - inside
                if outside == 0 {
                    if mines != p.remaining { ok = false }
                } else if mines > p.remaining || mines < p.remaining - outside {
                    ok = false
                }
                if !ok { break }
            }
            if ok { count += 1 }
        }
        return count
    }

    static func applied(_ marks: [MineMark], _ step: MineStep) -> [MineMark] {
        var out = marks
        for i in step.mines { out[i] = .mine }
        for i in step.safes { out[i] = .safe }
        return out
    }

    /// Checks every step of `trace` (see the type comment) and the final replay. Trial steps are checked against the
    /// whole puzzle: the marks before the step plus the assumed value have no solution (`MineSolver`, and the
    /// exhaustive N=1 filter when n == 1). Reveal steps must agree with the answer.
    static func check(_ trace: MineTrace, board: MinefieldBoard) -> Report {
        var report = Report()
        var before = trace.start
        for (index, step) in trace.steps.enumerated() {
            report.steps += 1
            report.techniques[step.technique, default: 0] += 1
            let tag = "step \(index) \(step.technique.rawValue)/\(step.variant.rawValue)"
            if step.mines.isEmpty && step.safes.isEmpty { report.failures.append("\(tag): no conclusion") }
            // ③ conclusions are undecided before the step and agree with the answer.
            for i in step.mines where before[i] != .unknown || !board.mines.contains(i) {
                report.failures.append("\(tag): mine conclusion \(i) wrong or already decided")
            }
            for i in step.safes where before[i] != .unknown || board.mines.contains(i) {
                report.failures.append("\(tag): safe conclusion \(i) wrong or already decided")
            }
            switch step.technique {
            case .trial:
                guard let facts = step.trial else {
                    report.failures.append("\(tag): no trial facts")
                    break
                }
                let concluded = step.mines.contains(facts.cell) || step.safes.contains(facts.cell)
                if !concluded || step.mines.count + step.safes.count != 1 {
                    report.failures.append("\(tag): trial must conclude exactly its cell")
                }
                if step.safes.contains(facts.cell) != facts.assumedMine {
                    report.failures.append("\(tag): trial conclusion is not the opposite of the assumption")
                }
                if facts.tooMany != (facts.broken.remaining < 0) {
                    report.failures.append("\(tag): tooMany disagrees with the broken constraint")
                }
                var assumed = before
                assumed[facts.cell] = facts.assumedMine ? .mine : .safe
                let solutions = MineSolver.count(board.spec, known: assumed, limit: 1)
                if solutions.count != 0 || solutions.capped {
                    report.failures.append("\(tag): the assumption has a solution")
                }
                if board.n == 1 && !MineN1Layouts.matching(board.spec, known: assumed).isEmpty {
                    report.failures.append("\(tag): the assumption has a solution (N=1 filter)")
                }
            case .reveal:
                if !step.premises.isEmpty || step.mines.count + step.safes.count != 1 {
                    report.failures.append("\(tag): reveal must have no premise and one conclusion")
                }
            default:
                // ① premises recomputed from the marks before the step.
                for p in step.premises {
                    let again = recompute(p.ref, board: board, before: before)
                    if again != p { report.failures.append("\(tag): premise \(p.ref) differs from the board") }
                }
                // ② each conclusion with the opposite value contradicts the premises.
                var targets: [(cell: Int, mine: Bool)] = []
                for i in step.mines { targets.append((cell: i, mine: false)) }
                for i in step.safes { targets.append((cell: i, mine: true)) }
                for t in targets {
                    let result = satisfiable(step.premises, fixed: [t])
                    report.maxNodes = max(report.maxNodes, result.nodes)
                    if result.sat {
                        report.failures.append("\(tag): premises allow cell \(t.cell) = \(t.mine ? "mine" : "safe")")
                    }
                }
                checkStructure(step, tag: tag, report: &report)
            }
            if step.technique.level != nil && step.trial != nil {
                report.failures.append("\(tag): graded step with trial facts")
            }
            before = applied(before, step)
        }
        // ④ the replay ends on the answer.
        if trace.outcome == .solved {
            if before != board.answer { report.failures.append("replay does not end on the answer") }
            if trace.board(before: trace.steps.count) != before {
                report.failures.append("MineTrace.board(before:) disagrees with the replay")
            }
        }
        return report
    }

    /// Per-technique structure (plan §7.1).
    static func checkStructure(_ step: MineStep, tag: String, report: inout Report) {
        let p = step.premises
        func set(_ x: MinePremise) -> Set<Int> { Set(x.unknown) }
        switch step.technique {
        case .unitSaturation, .clueSaturation:
            if p.count != 1 || step.firstGroup != 1 { report.failures.append("\(tag): L1 needs one premise") }
            if let first = p.first {
                let isUnit: Bool
                if case .unit = first.ref { isUnit = true } else { isUnit = false }
                if isUnit != (step.technique == .unitSaturation) { report.failures.append("\(tag): L1 kind") }
                let all = Set(step.mines).union(step.safes)
                if all != set(first) { report.failures.append("\(tag): L1 must decide all its cells") }
            }
        case .subset:
            if p.count != 2 || !set(p[0]).isStrictSubset(of: set(p[1])) {
                report.failures.append("\(tag): L2 needs a strict inclusion")
            } else if Set(step.region) != set(p[1]).subtracting(set(p[0])) {
                report.failures.append("\(tag): L2 region")
            } else if step.regionMines != p[1].remaining - p[0].remaining {
                report.failures.append("\(tag): L2 region mines")
            }
        case .overlap:
            if p.count != 2 {
                report.failures.append("\(tag): L3 needs two premises")
            } else {
                let a = set(p[0])
                let b = set(p[1])
                if a.isDisjoint(with: b) || a.isSubset(of: b) || b.isSubset(of: a) {
                    report.failures.append("\(tag): L3 premises must overlap without inclusion")
                }
                if Set(step.region) != a.intersection(b) { report.failures.append("\(tag): L3 region") }
            }
        case .region:
            let first = Array(p.prefix(step.firstGroup))
            let second = Array(p.dropFirst(step.firstGroup))
            var kinds: [Int] = []
            for family in [first, second] {
                if family.count < 2 || family.count > 3 { report.failures.append("\(tag): L4 family size") }
                var cells = Set<Int>()
                var familyKinds = Set<Int>()
                for x in family {
                    guard case .unit(let house) = x.ref else {
                        report.failures.append("\(tag): L4 premise is not a unit")
                        continue
                    }
                    familyKinds.insert(kind(house))
                    let hc = Set(houseCells(house))
                    if !cells.isDisjoint(with: hc) { report.failures.append("\(tag): L4 family not disjoint") }
                    cells.formUnion(hc)
                }
                if familyKinds.count != 1 { report.failures.append("\(tag): L4 family mixes kinds") }
                kinds.append(familyKinds.first ?? -1)
            }
            if kinds.count == 2 && kinds[0] == kinds[1] { report.failures.append("\(tag): L4 families of one kind") }
            var pCells = Set<Int>()
            var qCells = Set<Int>()
            for x in first { pCells.formUnion(x.unknown) }
            for x in second { qCells.formUnion(x.unknown) }
            if !pCells.isStrictSubset(of: qCells) { report.failures.append("\(tag): L4 needs P inside Q") }
        case .cases:
            if step.region.count > 12 { report.failures.append("\(tag): L5 window too large") }
            let count = caseCount(region: step.region, premises: p)
            if count != step.arrangements { report.failures.append("\(tag): L5 arrangements \(count) != \(step.arrangements)") }
            if step.firstGroup != p.count { report.failures.append("\(tag): L5 firstGroup") }
        case .trial, .reveal:
            break
        }
    }
}

/// Test-side helpers for minefield grader tests.
enum MineGraderFixtures {
    /// A position from a picture: digit = open cell (its clue), `*` = undecided mine, `.` = undecided safe cell,
    /// `M` = mine already marked, `s` = safe cell already marked. Whitespace is ignored. Returns the board (clues
    /// computed from the mines; checked against the picture by the caller) and the player values (D25 encoding).
    static func position(_ picture: String, n: Int) -> (board: MinefieldBoard, values: [UInt8], picturedClues: [Int8]) {
        let symbols = picture.filter { !$0.isWhitespace }
        precondition(symbols.count == 81, "picture needs 81 cells")
        var mines = MineBits.empty
        var open = MineBits.empty
        var clues: [Int8] = Array(repeating: -1, count: 81)
        var values: [UInt8] = Array(repeating: 0, count: 81)
        for (i, ch) in symbols.enumerated() {
            switch ch {
            case "*":
                mines.insert(i)
            case "M":
                mines.insert(i)
                values[i] = 1
            case "s":
                values[i] = 2
            default:
                if let d = ch.wholeNumberValue {
                    open.insert(i)
                    clues[i] = Int8(d)
                }
            }
        }
        return (MinefieldBoard(n: n, mines: mines, open: open), values, clues)
    }

    /// Marks from player values (0 unknown, 1 mine, 2 safe), open cells as `.safe`.
    static func known(_ values: [UInt8], board: MinefieldBoard) -> [MineMark] {
        var marks: [MineMark] = Array(repeating: .unknown, count: 81)
        for i in 0..<81 {
            if board.open.contains(i) {
                marks[i] = .safe
            } else {
                marks[i] = MineMark(rawValue: values[i]) ?? .unknown
            }
        }
        return marks
    }

    /// Generator-style dig used by the tests (mirrors the plan §3.2 loop without bands): a uniform layout from `seed`,
    /// every safe cell open, then the safe cells in seeded shuffled order are closed one by one while
    /// `MineGrader.grade(maxLevel:)` still solves the spec.
    static func dig(n: Int, seed: UInt64, maxLevel: Int) -> MinefieldBoard {
        var rng = SplitMix64(seed: seed)
        let mines = MineLayoutSampler.sample(n: n, using: &rng)
        var order = (0..<81).filter { !mines.contains($0) }
        rng.shuffle(&order)
        var open = mines.complement
        for cell in order {
            let candidate = open.removing(cell)
            if MineGrader.grade(MineSpec(n: n, mines: mines, open: candidate), maxLevel: maxLevel).solved {
                open = candidate
            }
        }
        return MinefieldBoard(n: n, mines: mines, open: open)
    }
}
