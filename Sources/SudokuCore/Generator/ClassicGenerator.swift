import Foundation

struct ClassicGenerationResult {
    let givens: [UInt8]
    let solution: [UInt8]
    let grade: Grade
    let attempts: Int
    let inBand: Bool
    let nodes: Int
}

/// Classic generator (PLAN 2.7): fixed solution per seed, symmetric digging per attempt,
/// deterministic best-candidate fallback. Every candidate is unique by construction.
enum ClassicGenerator {
    /// Returns nil only if `isCancelled` returned true (or the band allows no attempts).
    static func generate(baseSeed: UInt64, band: ClassicBand, isCancelled: (() -> Bool)?) -> ClassicGenerationResult? {
        let solution = GridFiller.fill(SplitMix64(seed: baseSeed))
        var nodes = 0
        var bestGivens: [UInt8] = []
        var bestGrade: Grade? = nil
        var bestScore = Int.max

        for attempt in 0..<max(0, band.maxAttempts) {
            if let cancelled = isCancelled, cancelled() { return nil }
            var rng = SplitMix64(seed: SeedDerivation.attemptSeed(base: baseSeed, attempt: attempt))
            var p = solution
            var clues = 81
            var order: [Int] = Array(0...40)
            rng.shuffle(&order)
            for i in order {
                let j = 80 - i
                let n = (i == 40) ? 1 : 2
                if clues - n < band.minClues { continue }
                let keepI = p[i]
                let keepJ = p[j]
                p[i] = 0
                p[j] = 0
                let r = ClassicSolver.solve(p, limit: 2, nodeCap: Tuning.classicNodeCap)
                nodes += r.nodes
                var ok = !r.capped && r.count == 1
                if ok && band.digMaxLevel < 7 {
                    ok = ClassicGrader.grade(p, maxLevel: band.digMaxLevel).solved
                }
                if ok {
                    clues -= n
                } else {
                    p[i] = keepI
                    p[j] = keepJ
                }
            }
            let grade = ClassicGrader.grade(p)
            if band.accepts(level: grade.level, clues: clues) {
                return ClassicGenerationResult(givens: p, solution: solution, grade: grade,
                                               attempts: attempt + 1, inBand: true, nodes: nodes)
            }
            let score = band.score(level: grade.level, clues: clues)
            if bestGrade == nil || score < bestScore {
                bestGivens = p
                bestGrade = grade
                bestScore = score
            }
        }
        guard let grade = bestGrade else { return nil }
        return ClassicGenerationResult(givens: bestGivens, solution: solution, grade: grade,
                                       attempts: band.maxAttempts, inBand: false, nodes: nodes)
    }
}
