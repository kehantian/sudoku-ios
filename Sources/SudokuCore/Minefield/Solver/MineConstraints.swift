import Foundation

/// Which rule a constraint comes from (plan §2.1): a unit (row, column, box; constraint (U)) or the clue of an
/// open cell (constraint (C)).
public enum MineConstraintRef: Hashable, Sendable {
    case unit(House)
    case clue(cell: Int)
}

/// One constraint (plan §2.1): its undecided cells and how many mines they still need.
struct MineConstraint: Hashable, Sendable {
    let ref: MineConstraintRef
    /// `n` for a unit, the clue for a clue constraint.
    let total: Int
    /// All cells the constraint counts (the unit, or the clue cell's neighbours).
    let cells: MineBits
    /// Cells of `cells` that are still undecided.
    var unknown: MineBits
    /// Mines still needed among `unknown`: `total` minus the cells of `cells` decided as mines.
    var remaining: Int

    /// The constraint can no longer be met: `remaining < 0` or `remaining > |unknown|`.
    var isBroken: Bool { remaining < 0 || remaining > unknown.count }
}

/// Constraint state and propagation for one spec (plan §2.1, §2.2): 27 unit constraints (indices 0...26 in
/// `Board.units` order) followed by one clue constraint per open cell (ascending cell order). Deciding a cell
/// updates only the constraints that contain it (3 units plus at most 8 clues).
///
/// Value type: copying it is how the counter branches. Deterministic: constraints and queue are arrays processed
/// in a fixed order; no `Set` or `Dictionary` iteration.
struct MineConstraintState: Sendable {
    let n: Int
    private(set) var constraints: [MineConstraint]
    /// For every cell the indices of the constraints containing it, ascending. Never mutated, so copies share it.
    let cellConstraints: [[Int]]
    /// Cells decided as mines.
    private(set) var mines: MineBits
    /// Cells decided as safe (open cells included).
    private(set) var safes: MineBits
    /// Set once any constraint is broken; the state is then dead.
    private(set) var contradiction: Bool
    /// Work units spent on propagation updates (one per constraint update), for later budgets (plan §2.4).
    private(set) var updates: Int

    private var queue: [Int]
    private var queueHead: Int
    private var queued: [Bool]

    /// The constraints of `spec`, with every open cell decided as safe. All constraints start queued, so the first
    /// `propagate()` checks each of them once. Call `propagate()` before reading conclusions.
    init(spec: MineSpec) {
        precondition(spec.clues.count == 81, "MineConstraintState: spec needs 81 clue entries")
        n = spec.n
        var list: [MineConstraint] = []
        list.reserveCapacity(27 + spec.open.count)
        for u in 0..<27 {
            let bits = MineGeometry.unitBits[u]
            list.append(MineConstraint(ref: .unit(House.unit(u)), total: spec.n, cells: bits,
                                       unknown: bits, remaining: spec.n))
        }
        for i in spec.open.cells {
            let bits = MineGeometry.neighborBits[i]
            let clue = Int(spec.clues[i])
            list.append(MineConstraint(ref: .clue(cell: i), total: clue, cells: bits,
                                       unknown: bits, remaining: clue))
        }
        var perCell: [[Int]] = Array(repeating: [], count: 81)
        for (k, c) in list.enumerated() {
            for i in c.cells.cells { perCell[i].append(k) }
        }
        constraints = list
        cellConstraints = perCell
        mines = .empty
        safes = .empty
        contradiction = false
        updates = 0
        queue = Array(0..<list.count)
        queueHead = 0
        queued = Array(repeating: true, count: list.count)
        for c in list where c.isBroken {
            contradiction = true
        }
        if !contradiction {
            for i in spec.open.cells {
                if !assign(i, mine: false) { break }
            }
        }
    }

    /// Undecided cells.
    var unknown: MineBits {
        return MineBits.all.subtracting(mines).subtracting(safes)
    }

    /// True when every cell is decided and nothing is broken (then `mines` satisfies the spec).
    var isSolved: Bool {
        return !contradiction && mines.count + safes.count == 81
    }

    /// The value of `cell`: `.mine`, `.safe`, or `.unknown` while undecided.
    func mark(at cell: Int) -> MineMark {
        if mines.contains(cell) { return .mine }
        if safes.contains(cell) { return .safe }
        return .unknown
    }

    /// Decides `cell`. Deciding it again with the same value is a no-op; with the other value, or when a constraint
    /// containing it breaks, the state records a contradiction and this returns false. Touched constraints are
    /// queued for `propagate()`.
    @discardableResult
    mutating func assign(_ cell: Int, mine: Bool) -> Bool {
        if contradiction { return false }
        if mines.contains(cell) {
            if !mine { contradiction = true }
            return mine
        }
        if safes.contains(cell) {
            if mine { contradiction = true }
            return !mine
        }
        if mine { mines.insert(cell) } else { safes.insert(cell) }
        for k in cellConstraints[cell] {
            updates += 1
            constraints[k].unknown.remove(cell)
            if mine { constraints[k].remaining -= 1 }
            if constraints[k].isBroken {
                contradiction = true
                return false
            }
            if !queued[k] {
                queued[k] = true
                queue.append(k)
            }
        }
        return true
    }

    /// Applies `known` marks (81 entries, `.unknown` ignored) as decided cells. False on a contradiction.
    @discardableResult
    mutating func apply(_ known: [MineMark]) -> Bool {
        precondition(known.count == 81, "MineConstraintState: known marks need 81 entries")
        for i in 0..<81 {
            switch known[i] {
            case .mine: if !assign(i, mine: true) { return false }
            case .safe: if !assign(i, mine: false) { return false }
            case .unknown: break
            }
        }
        return !contradiction
    }

    /// Saturation to a fixed point (plan §2.2): a queued constraint with `remaining == 0` makes all its undecided
    /// cells safe, one with `remaining == |unknown|` makes them all mines. False on a contradiction.
    @discardableResult
    mutating func propagate() -> Bool {
        while !contradiction && queueHead < queue.count {
            let k = queue[queueHead]
            queueHead += 1
            queued[k] = false
            let c = constraints[k]
            if c.unknown.isEmpty { continue }
            let mine: Bool
            if c.remaining == 0 {
                mine = false
            } else if c.remaining == c.unknown.count {
                mine = true
            } else {
                continue
            }
            for i in c.unknown.cells {
                if !assign(i, mine: mine) { return false }
            }
        }
        queue.removeAll(keepingCapacity: true)
        queueHead = 0
        return !contradiction
    }

    /// Branching constraint of the counter (plan §2.2): among constraints with undecided cells, the one with the
    /// fewest completions C(|unknown|, remaining), lowest index on ties. Nil when every cell is decided.
    /// Call after a successful `propagate()` (then 0 < remaining < |unknown| for every open constraint).
    func branchConstraint() -> Int? {
        var best: Int?
        var bestScore = Int.max
        for k in 0..<constraints.count {
            let c = constraints[k]
            let size = c.unknown.count
            if size == 0 { continue }
            let score = MineConstraintState.binomial[size][c.remaining]
            if score < bestScore {
                best = k
                bestScore = score
                if score <= 2 { break }
            }
        }
        return best
    }

    /// `binomial[a][b]` = C(a, b) for 0 <= b <= a <= 9 (0 when b > a).
    static let binomial: [[Int]] = {
        var table: [[Int]] = Array(repeating: Array(repeating: 0, count: 10), count: 10)
        for a in 0..<10 {
            table[a][0] = 1
            if a > 0 {
                for b in 1...a { table[a][b] = table[a - 1][b - 1] + table[a - 1][b] }
            }
        }
        return table
    }()
}
