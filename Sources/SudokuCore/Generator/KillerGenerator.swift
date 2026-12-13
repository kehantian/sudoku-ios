import Foundation

struct KillerGenerationResult {
    let cages: [Cage]
    let givens: [UInt8]
    let solution: [UInt8]
    let grade: Grade
    let attempts: Int
    let inBand: Bool
    let nodes: Int
}

/// Killer generator (PLAN 2.8.4 / 2.8.5): fixed solution per seed; per attempt a random
/// partition (+ optional symmetric givens) repaired towards uniqueness; graded; deterministic
/// fallbacks. Every result is unique.
enum KillerGenerator {
    /// Returns nil only if `isCancelled` returned true.
    static func generate(baseSeed: UInt64, config: KillerConfig, isCancelled: (() -> Bool)?) -> KillerGenerationResult? {
        let solution = GridFiller.fill(SplitMix64(seed: baseSeed))
        var nodes = 0
        var attemptsUsed = 0
        var bestLists: [[Int]] = []
        var bestGivens: [UInt8] = []
        var bestGrade: Grade? = nil
        var bestDistance = Int.max

        for attempt in 0..<max(0, config.maxAttempts) {
            if nodes > Tuning.killerLevelNodeBudget { break }
            if let cancelled = isCancelled, cancelled() { return nil }
            attemptsUsed = attempt + 1
            var rng = SplitMix64(seed: SeedDerivation.attemptSeed(base: baseSeed, attempt: attempt))
            let lists = CagePartitioner.cellLists(solution: solution, rng: &rng, weights: config.weights)
            var givens = [UInt8](repeating: 0, count: 81)
            if config.givens > 0 {
                var order: [Int] = Array(0...40)
                rng.shuffle(&order)
                var placed = 0
                for i in order {
                    if placed >= config.givens { break }
                    givens[i] = solution[i]
                    placed += 1
                    if i != 40 && placed < config.givens {
                        givens[80 - i] = solution[80 - i]
                        placed += 1
                    }
                }
            }
            guard let unique = tryUnique(solution: solution, lists: lists, givens: givens,
                                         mode: config.repair, maxCage: config.maxCage, nodes: &nodes) else {
                continue
            }
            let cages = CagePartitioner.makeCages(unique, solution: solution)
            let grade = KillerGrader.grade(cages: cages, givens: givens)
            let distance = config.levelDistance(grade.level)
            if distance == 0 {
                return KillerGenerationResult(cages: cages, givens: givens, solution: solution, grade: grade,
                                              attempts: attempt + 1, inBand: true, nodes: nodes)
            }
            if bestGrade == nil || distance < bestDistance {
                bestLists = unique
                bestGivens = givens
                bestGrade = grade
                bestDistance = distance
            }
        }

        if let grade = bestGrade {
            let cages = CagePartitioner.makeCages(bestLists, solution: solution)
            return KillerGenerationResult(cages: cages, givens: bestGivens, solution: solution, grade: grade,
                                          attempts: attemptsUsed, inBand: false, nodes: nodes)
        }

        // Last resort: the unrepaired partition of attempt 0, made unique by revealing digits.
        // Known deviation (review M-26 / CORE-10, unchanged pending a product decision): this path starts from no
        // givens and reveals as many as uniqueness needs, so its givens count can differ from `config.givens`
        // (the result is marked `inBand == false`). Whether custom requests must keep the exact count is undecided.
        if let cancelled = isCancelled, cancelled() { return nil }
        var rng0 = SplitMix64(seed: SeedDerivation.attemptSeed(base: baseSeed, attempt: 0))
        let lists0 = CagePartitioner.cellLists(solution: solution, rng: &rng0, weights: config.weights)
        let givens = guaranteedUnique(solution: solution, lists: lists0, nodes: &nodes)
        let cages = CagePartitioner.makeCages(lists0, solution: solution)
        let grade = KillerGrader.grade(cages: cages, givens: givens)
        return KillerGenerationResult(cages: cages, givens: givens, solution: solution, grade: grade,
                                      attempts: attemptsUsed, inBand: false, nodes: nodes)
    }

    /// Repairs a partition until it is unique (PLAN 2.8.4). Nil = reject this attempt
    /// (node cap hit or repairs exhausted).
    static func tryUnique(solution: [UInt8], lists initial: [[Int]], givens: [UInt8],
                          mode: CageRepairMode, maxCage: Int, nodes: inout Int) -> [[Int]]? {
        var lists = initial
        let maxRepairs = Tuning.killerMaxRepairs
        for check in 0...maxRepairs {
            let cages = CagePartitioner.makeCages(lists, solution: solution)
            let r = KillerSolver.solve(cages: cages, givens: givens, limit: 2, nodeCap: Tuning.killerNodeCap)
            nodes += r.nodes
            if r.capped { return nil }
            if r.count == 1 { return lists }
            if r.count == 0 || check == maxRepairs { return nil }
            guard let other = r.solutions.first(where: { $0 != solution }) else { return nil }
            var x = -1
            for i in 0..<81 where other[i] != solution[i] {
                x = i
                break
            }
            if x < 0 { return nil }
            var cageOf = [Int](repeating: -1, count: 81)
            for (k, list) in lists.enumerated() {
                for c in list { cageOf[c] = k }
            }
            let a = cageOf[x]
            let rest: [Int] = lists[a].filter { $0 != x }
            var moved = false
            if mode == .move {
                var options: [Int] = []
                for nb in Board.neighbors4[x] {
                    let o = cageOf[nb]
                    if o == a || options.contains(o) { continue }
                    if lists[o].count >= maxCage { continue }
                    var clash = false
                    for c in lists[o] where solution[c] == solution[x] {
                        clash = true
                        break
                    }
                    if clash { continue }
                    options.append(o)
                }
                let sizes: [Int] = lists.map { $0.count }
                options.sort { (p: Int, q: Int) -> Bool in
                    if sizes[p] != sizes[q] { return sizes[p] < sizes[q] }
                    return p < q
                }
                if let target = options.first {
                    lists[target].append(x)
                    lists[a] = []
                    lists.append(contentsOf: CagePartitioner.components(rest))
                    lists = CagePartitioner.normalize(lists)
                    moved = true
                }
            }
            if !moved {
                lists[a] = [x]
                lists.append(contentsOf: CagePartitioner.components(rest))
                lists = CagePartitioner.normalize(lists)
            }
        }
        return nil
    }

    /// Reveals solution digits until the layout is unique; terminates in at most 81 rounds.
    static func guaranteedUnique(solution: [UInt8], lists: [[Int]], nodes: inout Int) -> [UInt8] {
        var givens = [UInt8](repeating: 0, count: 81)
        let cages = CagePartitioner.makeCages(lists, solution: solution)
        for _ in 0...81 {
            let r = KillerSolver.solve(cages: cages, givens: givens, limit: 2, nodeCap: Tuning.killerNodeCap)
            nodes += r.nodes
            if !r.capped && r.count == 1 { return givens }
            var c = -1
            if r.capped {
                var bestCage = -1
                var bestOpen = 0
                for (k, list) in lists.enumerated() {
                    var open = 0
                    for x in list where givens[x] == 0 { open += 1 }
                    if open > bestOpen {
                        bestOpen = open
                        bestCage = k
                    }
                }
                if bestCage >= 0 {
                    for x in lists[bestCage] where givens[x] == 0 {
                        c = x
                        break
                    }
                }
            } else if let other = r.solutions.first(where: { $0 != solution }) {
                for i in 0..<81 where other[i] != solution[i] {
                    c = i
                    break
                }
            }
            if c < 0 { break }
            givens[c] = solution[c]
        }
        return solution
    }
}
