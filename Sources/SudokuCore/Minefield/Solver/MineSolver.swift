import Foundation

/// Result of `MineSolver.count`.
public struct MineCountResult: Hashable, Sendable {
    /// Solutions found, at most the requested limit. Exact only when `capped` is false.
    public let count: Int
    /// Search nodes visited (deterministic work measure).
    public let nodes: Int
    /// The node cap stopped the search before `limit` solutions were found or the search space was exhausted; the
    /// count is then a lower bound and the spec counts as "not proven unique".
    public let capped: Bool
    /// The first solution found (mines), nil when none was found.
    public let first: MineBits?

    public init(count: Int, nodes: Int, capped: Bool, first: MineBits?) {
        self.count = count
        self.nodes = nodes
        self.capped = capped
        self.first = first
    }
}

/// Solution counter of the minefield mode (plan §2.2, D13): propagating DFS that stops at `limit` solutions.
public enum MineSolver {
    /// Suggested node cap for callers that need a bounded answer (plan §2.2: reaching it counts as "not unique").
    public static let defaultNodeCap = 100_000

    /// Counts solutions of `spec`, stopping at `limit` (>= 1).
    ///
    /// - `known`: optional 81 marks taken as facts (`.mine` / `.safe`; `.unknown` ignored). A known mark that
    ///   contradicts the spec gives 0 solutions.
    /// - `nodeCap`: maximum search nodes; when the search needs more, it stops with `capped == true`.
    /// - `prefer`: a known answer. It only orders the branches (the value opposite to the answer is tried first, so a
    ///   second solution, if any, tends to show up on the first branch); it never changes the count.
    ///
    /// Search: propagate saturation (a constraint with 0 mines left makes its cells safe, one with as many mines left
    /// as undecided cells makes them mines); on a contradiction backtrack; when every cell is decided count a
    /// solution; otherwise branch on the lowest undecided cell of the constraint with the fewest completions
    /// C(|unknown|, remaining), lowest constraint index on ties. Without `prefer` the mine branch is tried first.
    /// Deterministic.
    public static func count(_ spec: MineSpec, known: [MineMark]? = nil, limit: Int = 2,
                             nodeCap: Int = Int.max, prefer: MineBits? = nil) -> MineCountResult {
        precondition(limit >= 1, "MineSolver.count: limit must be at least 1")
        var state = MineConstraintState(spec: spec)
        if let known = known {
            state.apply(known)
        }
        if state.contradiction {
            return MineCountResult(count: 0, nodes: 0, capped: false, first: nil)
        }
        var search = MineSearch(limit: limit, nodeCap: nodeCap, prefer: prefer)
        search.run(state)
        return MineCountResult(count: search.count, nodes: search.nodes, capped: search.capped, first: search.first)
    }
}

/// Mutable bookkeeping of one `MineSolver.count` call.
private struct MineSearch {
    let limit: Int
    let nodeCap: Int
    let prefer: MineBits?
    var count = 0
    var nodes = 0
    var capped = false
    var first: MineBits?

    init(limit: Int, nodeCap: Int, prefer: MineBits?) {
        self.limit = limit
        self.nodeCap = nodeCap
        self.prefer = prefer
    }

    /// One node: propagate `start`, then count it as a solution or branch. Recursion depth is at most the number of
    /// undecided cells (< 81).
    mutating func run(_ start: MineConstraintState) {
        if count >= limit || capped { return }
        if nodes >= nodeCap {
            capped = true
            return
        }
        nodes += 1
        var state = start
        if !state.propagate() { return }
        guard let k = state.branchConstraint() else {
            if state.isSolved {
                count += 1
                if first == nil { first = state.mines }
            }
            return
        }
        guard let cell = state.constraints[k].unknown.first else { return }
        let mineFirst: Bool
        if let prefer = prefer {
            mineFirst = !prefer.contains(cell)
        } else {
            mineFirst = true
        }
        for attempt in 0..<2 {
            if count >= limit || capped { return }
            let mine = attempt == 0 ? mineFirst : !mineFirst
            var child = state
            if child.assign(cell, mine: mine) {
                run(child)
            }
        }
    }
}
