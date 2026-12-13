import Foundation

/// Bit for a 0-based digit index `d` (0...8).
@inline(__always)
func digitMask(_ d: Int) -> UInt16 {
    return UInt16(1) << UInt16(d)
}

/// Candidate state shared by the classic and killer graders, plus the classic techniques.
/// Digits inside the techniques are 0-based (`d` = digit - 1).
struct CandidateGrid {
    var values: [UInt8]
    /// Candidate mask per cell; 0 for solved cells.
    var cand: [UInt16]
    /// Number of unsolved cells.
    var empty: Int

    // Killer cage state (all empty for classic).
    var cageOf: [Int]
    var cageCells: [[Int]]
    var cageSum: [Int]
    var cageUsed: [UInt16]
    var cageRem: [Int]
    var cageEmpty: [Int]

    /// Explain recorder (teach E1): nil while grading or generating. When non-nil, the classic techniques append one
    /// `SolveStep` per deduction before they mutate; nothing else changes.
    var trace: [SolveStep]? = nil

    /// 2- and 3-element subsets of 0...8 as bitmasks, in lexicographic order.
    static let subsets2: [UInt16] = makeSubsets(size: 2)
    static let subsets3: [UInt16] = makeSubsets(size: 3)

    /// Classic start: candidates of each empty cell = digits not used by its peers.
    init(classicGivens givens: [UInt8]) {
        var vals = [UInt8](repeating: 0, count: 81)
        for i in 0..<min(81, givens.count) {
            let v = givens[i]
            if v >= 1 && v <= 9 { vals[i] = v }
        }
        var cands = [UInt16](repeating: 0, count: 81)
        var emptyCount = 0
        let peers = Board.peers
        for i in 0..<81 where vals[i] == 0 {
            emptyCount += 1
            var used: UInt16 = 0
            for q in peers[i] { used |= Board.bit(vals[q]) }
            cands[i] = ~used & Board.allDigits
        }
        values = vals
        cand = cands
        empty = emptyCount
        cageOf = []
        cageCells = []
        cageSum = []
        cageUsed = []
        cageRem = []
        cageEmpty = []
    }

    /// Killer start: every cell has all candidates, then the givens are placed.
    /// The caller guarantees that `cages` cover every cell exactly once.
    init(cages: [Cage], givens: [UInt8]) {
        values = [UInt8](repeating: 0, count: 81)
        cand = [UInt16](repeating: Board.allDigits, count: 81)
        empty = 81
        var owner = [Int](repeating: -1, count: 81)
        for (k, cage) in cages.enumerated() {
            for c in cage.cells { owner[c] = k }
        }
        cageOf = owner
        cageCells = cages.map { $0.cells }
        cageSum = cages.map { $0.sum }
        cageUsed = [UInt16](repeating: 0, count: cages.count)
        cageRem = cages.map { $0.sum }
        cageEmpty = cages.map { $0.cells.count }
        for i in 0..<min(81, givens.count) {
            let v = givens[i]
            if v >= 1 && v <= 9 && values[i] == 0 {
                place(i, Int(v) - 1)
            }
        }
    }

    private static func makeSubsets(size: Int) -> [UInt16] {
        var result: [UInt16] = []
        for a in 0..<9 {
            for b in (a + 1)..<10 where b < 9 {
                if size == 2 {
                    result.append(digitMask(a) | digitMask(b))
                } else {
                    for c in (b + 1)..<10 where c < 9 {
                        result.append(digitMask(a) | digitMask(b) | digitMask(c))
                    }
                }
            }
        }
        return result
    }

    /// Places 0-based digit `d` in cell `i` and removes it from peers (and cage mates).
    mutating func place(_ i: Int, _ d: Int) {
        let bit = digitMask(d)
        let keep: UInt16 = ~bit
        values[i] = UInt8(d + 1)
        cand[i] = 0
        empty -= 1
        for q in Board.peers[i] { cand[q] &= keep }
        if !cageOf.isEmpty {
            let k = cageOf[i]
            if k >= 0 {
                for q in cageCells[k] { cand[q] &= keep }
                cageUsed[k] |= bit
                cageRem[k] -= d + 1
                cageEmpty[k] -= 1
            }
        }
    }

    // MARK: - Input and completion checks (M-13 / CORE-06, CORE-13)

    /// Shared start check of `ClassicGrader`, `KillerGrader` and the explainer: 81 entries, each 0...9, no digit
    /// twice in a row, column or box. For killer (`cages` non-empty; the caller has already checked
    /// `CageLayout.isPartition`, so every sum is in 0...45 and every cage has 1...9 cells), additionally no digit twice
    /// in a cage and every cage's remainder reachable by distinct digits (not already in the cage) in its empty cells;
    /// a cage filled by givens must hit its sum exactly. Valid puzzles (givens taken from a solution) always pass.
    static func startIsConsistent(_ givens: [UInt8], cages: [Cage]) -> Bool {
        guard givens.count == 81 else { return false }
        for unit in Board.units {
            var seen: UInt16 = 0
            for i in unit {
                let v: UInt8 = givens[i]
                if v == 0 { continue }
                if v > 9 { return false }
                let bit: UInt16 = Board.bit(v)
                if seen & bit != 0 { return false }
                seen |= bit
            }
        }
        for cage in cages {
            // Range-check the sum before any subtraction (no overflow for malformed direct input).
            guard cage.sum >= 0 && cage.sum <= CageCombinations.maxSum else { return false }
            var used: UInt16 = 0
            var placed: Int = 0
            var open: Int = 0
            for c in cage.cells {
                guard c >= 0 && c < 81 else { return false }
                let v: UInt8 = givens[c]
                if v == 0 {
                    open += 1
                    continue
                }
                let bit: UInt16 = Board.bit(v)
                if used & bit != 0 { return false }
                used |= bit
                placed += Int(v)
            }
            let remaining: Int = cage.sum - placed
            if open == 0 {
                if remaining != 0 { return false }
                continue
            }
            var reachable: Bool = false
            for m in CageCombinations.masks(count: open, sum: remaining) where m & used == 0 {
                reachable = true
                break
            }
            if !reachable { return false }
        }
        return true
    }

    /// Shared completion check: no empty cell, every row, column and box holds 1...9 exactly once and (killer) every
    /// cage holds distinct digits whose sum equals its cage sum. A grade or trace is "solved" only if this holds.
    func isCompleteAndValid() -> Bool {
        guard empty == 0, Puzzle.isValidSolution(values) else { return false }
        for k in 0..<cageCells.count {
            if cageRem[k] != 0 { return false }
            if cageUsed[k].nonzeroBitCount != cageCells[k].count { return false }
        }
        return true
    }

    /// True if an unsolved cell has no candidate left.
    func hasContradiction() -> Bool {
        for i in 0..<81 where values[i] == 0 && cand[i] == 0 {
            return true
        }
        return false
    }

    // MARK: - Level 1: naked singles (places every one found in this pass)

    mutating func nakedSingles() -> Bool {
        var found = false
        for i in 0..<81 {
            let m = cand[i]
            if values[i] == 0 && m.nonzeroBitCount == 1 {
                if trace != nil { recordNakedSingle(cell: i, digit: m.trailingZeroBitCount) }
                place(i, m.trailingZeroBitCount)
                found = true
            }
        }
        return found
    }

    // MARK: - Level 2: hidden singles

    mutating func hiddenSingles() -> Bool {
        let units = Board.units
        var found = false
        for u in 0..<27 {
            let unit = units[u]
            for d in 0..<9 {
                let bit = digitMask(d)
                let digit = UInt8(d + 1)
                var n = 0
                var pos = -1
                var has = false
                for i in unit {
                    if values[i] == digit { has = true }
                    if cand[i] & bit != 0 {
                        n += 1
                        pos = i
                    }
                }
                if !has && n == 1 {
                    if trace != nil { recordHiddenSingle(unit: u, cell: pos, digit: d) }
                    place(pos, d)
                    found = true
                }
            }
        }
        return found
    }

    // MARK: - Level 3: locked candidates (pointing, then claiming)

    mutating func lockedCandidates() -> Bool {
        let units = Board.units
        let rowOf = Board.rowOf
        let colOf = Board.colOf
        let boxOf = Board.boxOf
        for bx in 0..<9 {
            var found = false
            let unit = units[18 + bx]
            for d in 0..<9 {
                let bit = digitMask(d)
                var rows: UInt16 = 0
                var cols: UInt16 = 0
                var n = 0
                for i in unit where cand[i] & bit != 0 {
                    rows |= digitMask(rowOf[i])
                    cols |= digitMask(colOf[i])
                    n += 1
                }
                if n < 2 { continue }
                if rows.nonzeroBitCount == 1 {
                    let r = rows.trailingZeroBitCount
                    if trace != nil { recordLocked(.pointing, primary: 18 + bx, secondary: r, digit: d) }
                    for i in units[r] where boxOf[i] != bx && cand[i] & bit != 0 {
                        cand[i] &= ~bit
                        found = true
                    }
                }
                if cols.nonzeroBitCount == 1 {
                    let c = cols.trailingZeroBitCount
                    if trace != nil { recordLocked(.pointing, primary: 18 + bx, secondary: 9 + c, digit: d) }
                    for i in units[9 + c] where boxOf[i] != bx && cand[i] & bit != 0 {
                        cand[i] &= ~bit
                        found = true
                    }
                }
            }
            if found { return true }
        }
        for u in 0..<18 {
            var found = false
            let unit = units[u]
            for d in 0..<9 {
                let bit = digitMask(d)
                var boxes: UInt16 = 0
                var n = 0
                for i in unit where cand[i] & bit != 0 {
                    boxes |= digitMask(boxOf[i])
                    n += 1
                }
                if n < 2 || boxes.nonzeroBitCount != 1 { continue }
                let bx = boxes.trailingZeroBitCount
                if trace != nil { recordLocked(.claiming, primary: u, secondary: 18 + bx, digit: d) }
                for i in units[18 + bx] {
                    let inLine: Bool = u < 9 ? (rowOf[i] == u) : (colOf[i] == u - 9)
                    if !inLine && cand[i] & bit != 0 {
                        cand[i] &= ~bit
                        found = true
                    }
                }
            }
            if found { return true }
        }
        return false
    }

    // MARK: - Levels 4 / 5: naked and hidden subsets of size k (2 or 3)

    mutating func subsets(_ k: Int) -> Bool {
        let list: [UInt16] = k == 2 ? CandidateGrid.subsets2 : CandidateGrid.subsets3
        let units = Board.units
        for unit in units {
            // Naked: k unsolved cells whose candidate union has k digits.
            for s in list {
                var union: UInt16 = 0
                var ok = true
                for x in 0..<9 where s & digitMask(x) != 0 {
                    let i = unit[x]
                    if values[i] != 0 {
                        ok = false
                        break
                    }
                    union |= cand[i]
                }
                if !ok || union.nonzeroBitCount != k { continue }
                if trace != nil { recordNakedSubset(size: k, unit: unit, cellMask: s, digits: union) }
                var found = false
                for x in 0..<9 where s & digitMask(x) == 0 {
                    let i = unit[x]
                    if cand[i] & union != 0 {
                        cand[i] &= ~union
                        found = true
                    }
                }
                if found { return true }
            }
            // Hidden: k digits whose positions in the unit are the same k cells.
            var pos = [UInt16](repeating: 0, count: 9)
            for x in 0..<9 {
                let m = cand[unit[x]]
                for d in 0..<9 where m & digitMask(d) != 0 {
                    pos[d] |= digitMask(x)
                }
            }
            for s in list {
                var union: UInt16 = 0
                var ok = true
                for d in 0..<9 where s & digitMask(d) != 0 {
                    if pos[d] == 0 {
                        ok = false
                        break
                    }
                    union |= pos[d]
                }
                if !ok || union.nonzeroBitCount != k { continue }
                if trace != nil { recordHiddenSubset(size: k, unit: unit, digits: s, cellMask: union) }
                var found = false
                for x in 0..<9 where union & digitMask(x) != 0 {
                    let i = unit[x]
                    if cand[i] & ~s != 0 {
                        cand[i] &= s
                        found = true
                    }
                }
                if found { return true }
            }
        }
        return false
    }

    // MARK: - Level 6: X-Wing (rows, then columns)

    mutating func xWing() -> Bool {
        for t in 0..<2 {
            for d in 0..<9 {
                let bit = digitMask(d)
                var pm = [UInt16](repeating: 0, count: 9)
                for a in 0..<9 {
                    for b in 0..<9 {
                        let i = t == 0 ? a * 9 + b : b * 9 + a
                        if cand[i] & bit != 0 { pm[a] |= digitMask(b) }
                    }
                }
                for a1 in 0..<9 where pm[a1].nonzeroBitCount == 2 {
                    for a2 in (a1 + 1)..<10 where a2 < 9 && pm[a2] == pm[a1] {
                        if trace != nil { recordXWing(lines: t, digit: d, base1: a1, base2: a2, cover: pm[a1]) }
                        var found = false
                        for a in 0..<9 where a != a1 && a != a2 {
                            for b in 0..<9 where pm[a1] & digitMask(b) != 0 {
                                let i = t == 0 ? a * 9 + b : b * 9 + a
                                if cand[i] & bit != 0 {
                                    cand[i] &= ~bit
                                    found = true
                                }
                            }
                        }
                        if found { return true }
                    }
                }
            }
        }
        return false
    }
}
