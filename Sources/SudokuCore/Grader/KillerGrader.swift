import Foundation

/// A region for the rule of 45: `units` adjacent rows or columns (or one unit).
struct Region45 {
    let cells: [Int]
    let units: Int
    /// Membership by cell index (81 entries).
    let inside: [Bool]

    init(cells: [Int], units: Int) {
        self.cells = cells
        self.units = units
        var flags = [Bool](repeating: false, count: 81)
        for c in cells { flags[c] = true }
        self.inside = flags
    }

    /// The 27 single units, then 2, 3 and 4 adjacent rows, then the same for columns.
    static let all: [Region45] = makeAll()

    private static func makeAll() -> [Region45] {
        let units = Board.units
        var result: [Region45] = []
        for u in 0..<27 {
            result.append(Region45(cells: units[u], units: 1))
        }
        for t in 0..<2 {
            for k in 2...4 {
                for s in 0...(9 - k) {
                    var cells: [Int] = []
                    for x in s..<(s + k) {
                        cells.append(contentsOf: units[t * 9 + x])
                    }
                    result.append(Region45(cells: cells, units: k))
                }
            }
        }
        return result
    }
}

/// Killer difficulty grader (PLAN 2.8.6). Works from cage sums and givens only.
/// Malformed cages (not a partition, or a sum no distinct digits can reach) and inconsistent givens grade as 6,
/// `solved == false` (M-13).
public enum KillerGrader {
    /// `maxLevel < 5` restricts the technique set; stuck = level 6, `solved == false`.
    public static func grade(cages: [Cage], givens: [UInt8], maxLevel: Int = 5) -> Grade {
        var counts = [Int](repeating: 0, count: 7)
        let beyond = KillerTechnique.beyond
        // M-13: the layout check rejects infeasible sums (e.g. `Int.min`) before any remainder arithmetic; the start
        // check rejects repeated digits and cage remainders no distinct digits can reach (wrong-sum full cages).
        guard givens.count == 81, CageLayout.isPartition(cages),
              CandidateGrid.startIsConsistent(givens, cages: cages) else {
            return Grade(level: beyond, solved: false, techniqueCounts: counts)
        }
        var grid = CandidateGrid(cages: cages, givens: givens)
        let regions = Region45.all
        var highest = 0
        while grid.empty > 0 {
            if grid.hasContradiction() {
                return Grade(level: beyond, solved: false, techniqueCounts: counts)
            }
            let used = step(&grid, maxLevel: maxLevel, regions: regions)
            if used == 0 {
                return Grade(level: beyond, solved: false, techniqueCounts: counts)
            }
            counts[used] += 1
            if used > highest { highest = used }
        }
        // A single naked-single pass can fill several cells of one cage: only a full grid whose cages all hit their
        // sums is solved. Never fails for consistent input with a solution (every technique is sound).
        guard grid.isCompleteAndValid() else {
            return Grade(level: beyond, solved: false, techniqueCounts: counts)
        }
        return Grade(level: highest, solved: true, techniqueCounts: counts)
    }

    /// Order: mask(1), naked(1), hidden(2), 45-single(3), exact(3), locked(4), pairs(4), 45-multi(4), triples(5).
    /// Internal (not private) since teach E2: `Explainer` runs the same loop with the recorder on.
    static func step(_ grid: inout CandidateGrid, maxLevel: Int, regions: [Region45]) -> Int {
        if grid.cageCombinationMasks() { return KillerTechnique.cageCombination }
        if grid.nakedSingles() { return KillerTechnique.nakedSingle }
        if maxLevel >= 2 {
            if grid.hiddenSingles() { return KillerTechnique.hiddenSingle }
        }
        if maxLevel >= 3 {
            if grid.ruleOf45(regions, maxUnits: 1) { return KillerTechnique.ruleOf45 }
            if grid.exactCageEnumeration() { return KillerTechnique.cageEnumeration }
        }
        if maxLevel >= 4 {
            if grid.lockedCandidates() { return KillerTechnique.lockedCandidates }
            if grid.subsets(2) { return KillerTechnique.pairs }
            if grid.ruleOf45(regions, maxUnits: 4) { return KillerTechnique.ruleOf45Multi }
        }
        if maxLevel >= 5 {
            if grid.subsets(3) { return KillerTechnique.triples }
        }
        return 0
    }
}

// MARK: - Killer techniques on the shared candidate grid

extension CandidateGrid {
    /// Level 1: restrict each empty cage cell to the union of the digit combinations
    /// that fit the remaining sum, avoid placed cage digits and use only available candidates.
    mutating func cageCombinationMasks() -> Bool {
        let flat = CageCombinations.flat
        var found = false
        for k in 0..<cageCells.count {
            let e = cageEmpty[k]
            if e == 0 { continue }
            let cells = cageCells[k]
            var union: UInt16 = 0
            for i in cells where values[i] == 0 {
                union |= cand[i]
            }
            let rem = cageRem[k]
            let used = cageUsed[k]
            var allowed: UInt16 = 0
            if rem >= 0 && rem <= 45 && e <= 9 {
                let key = e * 46 + rem
                for t in flat.start[key]..<flat.start[key + 1] {
                    let c = flat.masks[t]
                    if c & used == 0 && c & ~union == 0 { allowed |= c }
                }
            }
            if trace != nil { recordCageCombination(cage: k, union: union, allowed: allowed) }
            for i in cells where values[i] == 0 && (cand[i] & ~allowed) != 0 {
                cand[i] &= allowed
                found = true
            }
        }
        return found
    }

    /// Levels 3 / 4: rule of 45 on regions of at most `maxUnits` units (innies and outies).
    mutating func ruleOf45(_ regions: [Region45], maxUnits: Int) -> Bool {
        let cageCount = cageCells.count
        for region in regions where region.units <= maxUnits {
            var found = false
            var seenCage = [Bool](repeating: false, count: cageCount)
            var covered = [Bool](repeating: false, count: 81)
            var sumInside = 0
            var sumAll = 0
            var outies: [Int] = []
            for i in region.cells {
                let k = cageOf[i]
                if seenCage[k] { continue }
                seenCage[k] = true
                let cells = cageCells[k]
                var fullyInside = true
                for x in cells where !region.inside[x] {
                    fullyInside = false
                    break
                }
                sumAll += cageSum[k]
                if fullyInside {
                    sumInside += cageSum[k]
                    for x in cells { covered[x] = true }
                } else {
                    for x in cells where !region.inside[x] { outies.append(x) }
                }
            }
            // Innies: region cells not covered by fully-inside cages.
            var unknown = -1
            var unknownCount = 0
            var placedSum = 0
            for i in region.cells where !covered[i] {
                if values[i] != 0 {
                    placedSum += Int(values[i])
                } else {
                    unknownCount += 1
                    unknown = i
                }
            }
            if unknownCount == 1 {
                let value = 45 * region.units - sumInside - placedSum
                if value >= 1 && value <= 9 && (cand[unknown] & digitMask(value - 1)) != 0 {
                    if trace != nil {
                        recordRuleOf45(region, .innie, cell: unknown, digit: value - 1, target: 45 * region.units,
                                       known: sumInside + placedSum)
                    }
                    place(unknown, value - 1)
                    found = true
                }
            }
            // Outies: cells of intersecting cages outside the region.
            unknown = -1
            unknownCount = 0
            placedSum = 0
            for i in outies {
                if values[i] != 0 {
                    placedSum += Int(values[i])
                } else {
                    unknownCount += 1
                    unknown = i
                }
            }
            if unknownCount == 1 {
                let value = sumAll - 45 * region.units - placedSum
                if value >= 1 && value <= 9 && (cand[unknown] & digitMask(value - 1)) != 0 {
                    if trace != nil {
                        recordRuleOf45(region, .outie, cell: unknown, digit: value - 1, target: sumAll,
                                       known: 45 * region.units + placedSum)
                    }
                    place(unknown, value - 1)
                    found = true
                }
            }
            if found { return true }
        }
        return false
    }

    /// Level 3: exact enumeration of cages with 2...6 empty cells; each cell keeps only
    /// digits that appear in some complete assignment matching the remaining sum.
    mutating func exactCageEnumeration() -> Bool {
        var found = false
        for k in 0..<cageCells.count {
            let e = cageEmpty[k]
            if e < 2 || e > 6 { continue }
            var cells: [Int] = []
            var masks: [UInt16] = []
            for i in cageCells[k] where values[i] == 0 {
                cells.append(i)
                masks.append(cand[i])
            }
            var support = [UInt16](repeating: 0, count: cells.count)
            var current = [Int](repeating: 0, count: cells.count)
            CandidateGrid.enumerateCage(0, masks: masks, current: &current, support: &support,
                                        used: cageUsed[k], remaining: cageRem[k])
            if trace != nil { recordCageEnumeration(cage: k, cells: cells, support: support) }
            for x in 0..<cells.count {
                let i = cells[x]
                if cand[i] & ~support[x] != 0 {
                    cand[i] &= support[x]
                    found = true
                }
            }
        }
        return found
    }

    static func enumerateCage(_ t: Int, masks: [UInt16], current: inout [Int], support: inout [UInt16],
                              used: UInt16, remaining: Int) {
        if t == masks.count {
            if remaining == 0 {
                for x in 0..<t { support[x] |= digitMask(current[x]) }
            }
            return
        }
        let m: UInt16 = masks[t] & ~used
        for d in 0..<9 where m & digitMask(d) != 0 {
            if d + 1 > remaining { break }
            current[t] = d
            enumerateCage(t + 1, masks: masks, current: &current, support: &support,
                          used: used | digitMask(d), remaining: remaining - d - 1)
        }
    }
}
