import Foundation

/// Size-limited, solution-aware random cage partition (PLAN 2.8.3).
/// Guarantees: cages partition the grid, are 4-connected, contain no repeated
/// solution digit and have at most `weights.count - 1` cells.
public enum CagePartitioner {
    /// `weights[s]` = relative weight of cage size `s` (index 0 unused). Cages are
    /// returned normalised (cells ascending, cages sorted by first cell) with their sums.
    public static func partition(solution: [UInt8], rng: inout SplitMix64, weights: [Int]) -> [Cage] {
        let lists = cellLists(solution: solution, rng: &rng, weights: weights)
        return makeCages(lists, solution: solution)
    }

    /// Partition as normalised cell lists.
    static func cellLists(solution: [UInt8], rng: inout SplitMix64, weights: [Int]) -> [[Int]] {
        let w: [Int] = weights.count >= 2 ? weights : [0, 1]
        let maxCage = w.count - 1
        var total = 0
        for x in w { total += max(0, x) }
        let neighbors = Board.neighbors4
        var cageOf = [Int](repeating: -1, count: 81)
        var lists: [[Int]] = []
        var order: [Int] = Array(0..<81)
        rng.shuffle(&order)
        for cell in order where cageOf[cell] == -1 {
            var target = 1
            if total > 0 {
                var r = rng.below(total)
                for s in 1...maxCage {
                    let ws = max(0, w[s])
                    if r < ws {
                        target = s
                        break
                    }
                    r -= ws
                }
            }
            let id = lists.count
            var members: [Int] = [cell]
            var mask: UInt16 = Board.bit(solution[cell])
            cageOf[cell] = id
            while members.count < target {
                var frontier: [Int] = []
                for q in 0..<81 where cageOf[q] == -1 && (mask & Board.bit(solution[q])) == 0 {
                    var adjacent = false
                    for nb in neighbors[q] where cageOf[nb] == id {
                        adjacent = true
                        break
                    }
                    if adjacent { frontier.append(q) }
                }
                if frontier.isEmpty { break }
                let q = frontier[rng.below(frontier.count)]
                members.append(q)
                cageOf[q] = id
                mask |= Board.bit(solution[q])
            }
            lists.append(members)
        }
        // Merge accidental singletons into a neighbouring cage, in creation order.
        for id in 0..<lists.count {
            if lists[id].count != 1 { continue }
            let cell = lists[id][0]
            var options: [Int] = []
            for nb in neighbors[cell] {
                let o = cageOf[nb]
                if o == id || options.contains(o) { continue }
                let other = lists[o]
                if other.isEmpty || other.count >= maxCage { continue }
                var clash = false
                for x in other where solution[x] == solution[cell] {
                    clash = true
                    break
                }
                if clash { continue }
                options.append(o)
            }
            if options.isEmpty { continue }
            options.sort()
            let o = options[rng.below(options.count)]
            lists[o].append(cell)
            cageOf[cell] = o
            lists[id] = []
        }
        return normalize(lists)
    }

    /// Sorts each cage's cells, drops empty cages and sorts cages by their first cell.
    static func normalize(_ lists: [[Int]]) -> [[Int]] {
        var out: [[Int]] = []
        for list in lists where !list.isEmpty {
            out.append(list.sorted())
        }
        out.sort { (a: [Int], b: [Int]) -> Bool in a[0] < b[0] }
        return out
    }

    /// 4-connected components of a cell set.
    static func components(_ cells: [Int]) -> [[Int]] {
        var member = [Bool](repeating: false, count: 81)
        for c in cells { member[c] = true }
        var seen = [Bool](repeating: false, count: 81)
        var result: [[Int]] = []
        let neighbors = Board.neighbors4
        for c in cells where !seen[c] {
            var component: [Int] = []
            var stack: [Int] = [c]
            seen[c] = true
            while let x = stack.popLast() {
                component.append(x)
                for nb in neighbors[x] where member[nb] && !seen[nb] {
                    seen[nb] = true
                    stack.append(nb)
                }
            }
            result.append(component)
        }
        return result
    }

    /// Builds cages (with sums from the solution) from cell lists.
    static func makeCages(_ lists: [[Int]], solution: [UInt8]) -> [Cage] {
        var cages: [Cage] = []
        cages.reserveCapacity(lists.count)
        for list in lists {
            var sum = 0
            for c in list { sum += Int(solution[c]) }
            cages.append(Cage(cells: list, sum: sum))
        }
        return cages
    }
}
