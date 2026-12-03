import Foundation

/// A house and the digits it already holds (explain evidence, PLAN-e4 §4.2).
public struct HouseDigits: Hashable, Sendable {
    public let house: House
    /// Ascending.
    public let digits: [UInt8]

    public init(house: House, digits: [UInt8]) {
        self.house = house
        self.digits = digits
    }
}

/// Cage facts of a cage-combination or cage-enumeration step: where the cage's numbers come from.
public struct CageFacts: Hashable, Sendable {
    /// Index into `Puzzle.cages`.
    public let cage: Int
    public let cellCount: Int
    public let total: Int
    /// Digits already in the cage, ascending.
    public let filled: [UInt8]
    /// Empty cells of the cage, ascending.
    public let emptyCells: [Int]
    /// `total` minus the filled digits.
    public let remaining: Int
    /// Union of the candidates of `emptyCells`.
    public let candidates: UInt16
    /// Digit sets of `emptyCells.count` digits summing to `remaining` that reuse no filled digit and use only
    /// `candidates` (ascending masks); equal to `step.sum.combos` for a cage-combination step.
    public let allowed: [UInt16]
    /// Sets of the same size and sum that reuse a filled digit.
    public let excludedByFilled: [UInt16]
    /// Sets that reuse no filled digit but need a digit no empty cell of the cage can hold.
    public let excludedByCandidates: [UInt16]

    public init(cage: Int, cellCount: Int, total: Int, filled: [UInt8], emptyCells: [Int], remaining: Int,
                candidates: UInt16, allowed: [UInt16], excludedByFilled: [UInt16], excludedByCandidates: [UInt16]) {
        self.cage = cage
        self.cellCount = cellCount
        self.total = total
        self.filled = filled
        self.emptyCells = emptyCells
        self.remaining = remaining
        self.candidates = candidates
        self.allowed = allowed
        self.excludedByFilled = excludedByFilled
        self.excludedByCandidates = excludedByCandidates
    }

    /// Digits that `excludedByCandidates` need and no empty cell of the cage can hold (a mask).
    public var unplaceable: UInt16 {
        var mask: UInt16 = 0
        for m in excludedByCandidates {
            mask |= m
        }
        return mask & ~candidates & Board.allDigits
    }
}

/// Region facts of a rule-of-45 step (one house, or 2...4 adjacent rows or columns).
public struct RegionFacts: Hashable, Sendable {
    public let houses: [House]
    /// 45 x the number of houses.
    public let total: Int
    /// Cages wholly inside the region (indices into `Puzzle.cages`, ascending) and the sum of their totals.
    public let insideCages: [Int]
    public let insideSum: Int
    /// Cages with at least one cell in the region (ascending) and the sum of their totals.
    public let touchingCages: [Int]
    public let touchingSum: Int
    /// Placed digits of region cells outside `insideCages`, summed.
    public let filledInside: Int
    /// Placed digits of `touchingCages` cells outside the region, summed.
    public let filledOutside: Int

    public init(houses: [House], total: Int, insideCages: [Int], insideSum: Int, touchingCages: [Int],
                touchingSum: Int, filledInside: Int, filledOutside: Int) {
        self.houses = houses
        self.total = total
        self.insideCages = insideCages
        self.insideSum = insideSum
        self.touchingCages = touchingCages
        self.touchingSum = touchingSum
        self.filledInside = filledInside
        self.filledOutside = filledOutside
    }
}

/// Facts an explain sentence states besides the step itself (PLAN-e4 §4.2): where the step's numbers come from and
/// which cells change. Derived only from the step, the board before it and the cages; no engine change.
///
/// - Naked single: `seen` = one house that already holds all 8 other digits (row, then column, then box), else the
///   row's digits, then only the digits new in the column, then in the box (empty entries left out); `cageSeen` =
///   killer cage digits not seen in those houses; `earlierRemoved` = the other digits that are seen nowhere but
///   are no longer candidates (removed by earlier steps).
/// - Hidden single: for each other empty cell of the unit (index order), the first house that already holds the
///   digit; row or column unit: the cell's box, then the crossing line; box unit: the cell's row, then its column.
///   `blockers` = those houses, deduplicated in order of first use; `blockedEarlier` = cells with no such house
///   (their candidate went in an earlier step).
/// - Cage combination / cage enumeration: `cage`. Rule of 45: `region`.
/// - Every step: `changed` = cells that receive a digit or lose a candidate, ascending.
public struct StepEvidence: Hashable, Sendable {
    public let seen: [HouseDigits]
    public let cageSeen: [UInt8]
    public let earlierRemoved: [UInt8]
    public let blockers: [HouseDigits]
    public let blockedEarlier: [Int]
    public let changed: [Int]
    public let cage: CageFacts?
    public let region: RegionFacts?

    public init(seen: [HouseDigits], cageSeen: [UInt8], earlierRemoved: [UInt8], blockers: [HouseDigits],
                blockedEarlier: [Int], changed: [Int], cage: CageFacts?, region: RegionFacts?) {
        self.seen = seen
        self.cageSeen = cageSeen
        self.earlierRemoved = earlierRemoved
        self.blockers = blockers
        self.blockedEarlier = blockedEarlier
        self.changed = changed
        self.cage = cage
        self.region = region
    }

    /// Evidence of `step` on `board` (the board before the step) of `puzzle` (its cages).
    public static func make(step: SolveStep, board: BoardSnapshot, puzzle: Puzzle) -> StepEvidence {
        return make(step: step, board: board, cages: puzzle.cages)
    }

    /// Evidence of `step` on `board` with the killer `cages` ([] for classic).
    public static func make(step: SolveStep, board: BoardSnapshot, cages: [Cage]) -> StepEvidence {
        let values: [UInt8] = board.values.count == 81 ? board.values : [UInt8](repeating: 0, count: 81)
        let cands: [UInt16] = board.candidates.count == 81 ? board.candidates : [UInt16](repeating: 0, count: 81)
        let changed: [Int] = changedCells(step)
        switch step.technique {
        case .nakedSingle:
            let facts: NakedFacts = nakedSingle(step, values: values, cands: cands, cages: cages)
            return StepEvidence(seen: facts.seen, cageSeen: facts.cageSeen, earlierRemoved: facts.earlier,
                                blockers: [], blockedEarlier: [], changed: changed, cage: nil, region: nil)
        case .hiddenSingle:
            let facts: HiddenFacts = hiddenSingle(step, values: values)
            return StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: facts.blockers,
                                blockedEarlier: facts.earlier, changed: changed, cage: nil, region: nil)
        case .cageCombination, .cageEnumeration:
            var facts: CageFacts? = nil
            if let k = step.cages.first {
                facts = cageFacts(k, values: values, cands: cands, cages: cages)
            }
            return StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                changed: changed, cage: facts, region: nil)
        case .ruleOf45, .ruleOf45Multi:
            let facts: RegionFacts? = regionFacts(step.houses, values: values, cages: cages)
            return StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                changed: changed, cage: nil, region: facts)
        case .lockedCandidates, .pair, .triple, .xWing, .trial, .reveal:
            return StepEvidence(seen: [], cageSeen: [], earlierRemoved: [], blockers: [], blockedEarlier: [],
                                changed: changed, cage: nil, region: nil)
        }
    }

    // MARK: - Helpers

    private struct NakedFacts {
        var seen: [HouseDigits] = []
        var cageSeen: [UInt8] = []
        var earlier: [UInt8] = []
    }

    private struct HiddenFacts {
        var blockers: [HouseDigits] = []
        var earlier: [Int] = []
    }

    /// Digits of a mask, ascending.
    static func digitList(_ mask: UInt16) -> [UInt8] {
        var list: [UInt8] = []
        for d in 1...9 where mask & Board.bit(UInt8(d)) != 0 {
            list.append(UInt8(d))
        }
        return list
    }

    /// Cells of the placements and eliminations, ascending, without repeats.
    private static func changedCells(_ step: SolveStep) -> [Int] {
        var set: Set<Int> = []
        for p in step.placements where p.cell >= 0 && p.cell < 81 {
            set.insert(p.cell)
        }
        for e in step.eliminations where e.cell >= 0 && e.cell < 81 {
            set.insert(e.cell)
        }
        return set.sorted()
    }

    /// Mask of the digits in `cells` other than `skip`.
    private static func heldMask(_ cells: [Int], skip: Int, values: [UInt8]) -> UInt16 {
        var mask: UInt16 = 0
        for q in cells where q != skip && q >= 0 && q < 81 {
            mask |= Board.bit(values[q])
        }
        return mask
    }

    private static func nakedSingle(_ step: SolveStep, values: [UInt8], cands: [UInt16],
                                    cages: [Cage]) -> NakedFacts {
        var facts = NakedFacts()
        guard let p = step.placements.first, p.cell >= 0, p.cell < 81, p.digit >= 1, p.digit <= 9 else {
            return facts
        }
        let cell: Int = p.cell
        let others: UInt16 = Board.allDigits & ~Board.bit(p.digit)
        let houses: [House] = [House.row(Board.rowOf[cell]), House.column(Board.colOf[cell]),
                               House.box(Board.boxOf[cell])]
        var masks: [UInt16] = []
        for h in houses {
            masks.append(heldMask(h.cells, skip: cell, values: values) & others)
        }
        var union: UInt16 = 0
        if let full = masks.firstIndex(of: others) {
            facts.seen = [HouseDigits(house: houses[full], digits: digitList(masks[full]))]
            union = others
        } else {
            for (x, h) in houses.enumerated() {
                let new: UInt16 = masks[x] & ~union
                if new != 0 {
                    facts.seen.append(HouseDigits(house: h, digits: digitList(new)))
                }
                union |= masks[x]
            }
        }
        if union != others {
            for cage in cages where cage.cells.contains(cell) {
                let new: UInt16 = heldMask(cage.cells, skip: cell, values: values) & others & ~union
                facts.cageSeen = digitList(new)
                union |= new
            }
        }
        facts.earlier = digitList(others & ~union & ~cands[cell])
        return facts
    }

    private static func houseHolds(_ house: House, digit: UInt8, values: [UInt8]) -> Bool {
        for q in house.cells where values[q] == digit {
            return true
        }
        return false
    }

    private static func hiddenSingle(_ step: SolveStep, values: [UInt8]) -> HiddenFacts {
        var facts = HiddenFacts()
        guard let p = step.placements.first, let unit = step.houses.first, p.digit >= 1, p.digit <= 9 else {
            return facts
        }
        var found: [House] = []
        for x in unit.cells where x != p.cell && values[x] == 0 {
            let order: [House]
            switch unit {
            case .row:
                order = [House.box(Board.boxOf[x]), House.column(Board.colOf[x])]
            case .column:
                order = [House.box(Board.boxOf[x]), House.row(Board.rowOf[x])]
            case .box:
                order = [House.row(Board.rowOf[x]), House.column(Board.colOf[x])]
            }
            var hit: House? = nil
            for h in order where hit == nil && houseHolds(h, digit: p.digit, values: values) {
                hit = h
            }
            if let h = hit {
                if !found.contains(h) {
                    found.append(h)
                }
            } else {
                facts.earlier.append(x)
            }
        }
        facts.blockers = found.map { (h: House) -> HouseDigits in HouseDigits(house: h, digits: [p.digit]) }
        return facts
    }

    private static func cageFacts(_ k: Int, values: [UInt8], cands: [UInt16], cages: [Cage]) -> CageFacts? {
        guard k >= 0 && k < cages.count else { return nil }
        let cells: [Int] = cages[k].cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 }.sorted()
        var filled: [UInt8] = []
        var empty: [Int] = []
        var used: UInt16 = 0
        var union: UInt16 = 0
        var placed: Int = 0
        for c in cells {
            let v: UInt8 = values[c]
            if v >= 1 && v <= 9 {
                filled.append(v)
                used |= Board.bit(v)
                placed += Int(v)
            } else {
                empty.append(c)
                union |= cands[c]
            }
        }
        filled.sort()
        let remaining: Int = cages[k].sum - placed
        var allowed: [UInt16] = []
        var byFilled: [UInt16] = []
        var byCandidates: [UInt16] = []
        for m in CageCombinations.masks(count: empty.count, sum: remaining) {
            if m & used != 0 {
                byFilled.append(m)
            } else if m & ~union & Board.allDigits != 0 {
                byCandidates.append(m)
            } else {
                allowed.append(m)
            }
        }
        return CageFacts(cage: k, cellCount: cells.count, total: cages[k].sum, filled: filled, emptyCells: empty,
                         remaining: remaining, candidates: union, allowed: allowed, excludedByFilled: byFilled,
                         excludedByCandidates: byCandidates)
    }

    private static func regionFacts(_ houses: [House], values: [UInt8], cages: [Cage]) -> RegionFacts? {
        if houses.isEmpty { return nil }
        var inRegion: [Bool] = [Bool](repeating: false, count: 81)
        for h in houses {
            for c in h.cells {
                inRegion[c] = true
            }
        }
        var inside: [Int] = []
        var touching: [Int] = []
        var insideSum: Int = 0
        var touchingSum: Int = 0
        var filledOutside: Int = 0
        var insideCell: [Bool] = [Bool](repeating: false, count: 81)
        for (k, cage) in cages.enumerated() {
            let cells: [Int] = cage.cells.filter { (c: Int) -> Bool in c >= 0 && c < 81 }
            var touches: Bool = false
            var whole: Bool = !cells.isEmpty
            for c in cells {
                if inRegion[c] {
                    touches = true
                } else {
                    whole = false
                }
            }
            if !touches { continue }
            touching.append(k)
            touchingSum += cage.sum
            for c in cells where !inRegion[c] {
                filledOutside += Int(values[c])
            }
            if whole {
                inside.append(k)
                insideSum += cage.sum
                for c in cells {
                    insideCell[c] = true
                }
            }
        }
        var filledInside: Int = 0
        for c in 0..<81 where inRegion[c] && !insideCell[c] {
            filledInside += Int(values[c])
        }
        return RegionFacts(houses: houses, total: 45 * houses.count, insideCages: inside, insideSum: insideSum,
                           touchingCages: touching, touchingSum: touchingSum, filledInside: filledInside,
                           filledOutside: filledOutside)
    }
}
