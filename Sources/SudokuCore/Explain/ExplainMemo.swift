import Foundation

/// Explain-only memo of the two costly killer techniques (teach E4b-fix, PLAN-e4b-fix §5.3). Never used by grading or
/// generation.
///
/// - `enumeration`: exact cage enumeration (`CandidateGrid.enumerateCage`) is a pure function of the ordered candidate
///   masks of a cage's empty cells, the cage's used digits and its remaining sum; the memo stores its support array.
/// - `noSubset`: `subsets(k)` on one unit reads only that unit's 9 cells (candidates and solved flags). A unit whose
///   naked and hidden loops end without an elimination records nothing (the recorder appends no step without
///   eliminations) and changes nothing, so the same unit with the same 9 cells can be skipped.
///
/// One memo per `Explainer.trace` call, shared by tier 1 and every trial copy of the grid (a reference type, so the
/// copies share it). Lookups and the keys depend only on grid contents, so a trace is identical with or without the
/// memo (`ExplainSpeedTests`). Each table is cleared when it reaches `capacity`; that changes only the speed.
final class ExplainMemo {
    /// Largest size of each table before it is cleared.
    static let capacity: Int = 65_536

    /// This memo's table size limit (`capacity` unless a diagnostics run forces evictions, fix-review M2).
    let limit: Int
    /// Counters (fix-review M2, read by `Explainer.traceWithMemoStats`); they never change a lookup.
    var enumerationHits: Int = 0
    var enumerationMisses: Int = 0
    var subsetHits: Int = 0
    var subsetStores: Int = 0
    var clears: Int = 0
    /// Hits made while the recorder was on, on an entry stored while it was off (a trial copy), counted only when
    /// `tracksProvenance`.
    var recordedHitsLearnedUnrecorded: Int = 0
    /// Diagnostics only: remember which entries were stored with the recorder off.
    let tracksProvenance: Bool
    private var enumerationUnrecorded: Set<EnumKey> = []
    private var noSubsetUnrecorded: Set<UnitKey> = []

    /// Packed support (9 bits per empty cell, in `cageCells[k]` order) by enumeration key.
    var enumeration: [EnumKey: UInt64] = [:]
    /// Units (with k and their 9 cells) that have no naked or hidden subset of size k with an elimination.
    var noSubset: Set<UnitKey> = []

    /// The empty cells' candidate masks (9 bits each, in `cageCells[k]` order), their count, `cageUsed`, `cageRem`.
    struct EnumKey: Hashable {
        let masks: UInt64
        let count: Int
        let used: UInt16
        let remaining: Int
    }

    /// `lo`: candidate masks of the unit's cells 0...6 (9 bits each); `hi`: cells 7 and 8 (bits 0-17), solved flags of
    /// the 9 cells (bits 18-26), unit index (bits 27-31), k (bits 32 and up).
    struct UnitKey: Hashable {
        let lo: UInt64
        let hi: UInt64
    }

    /// Most empty cells an enumeration key can hold (6 x 9 bits in a `UInt64`); `exactCageEnumeration` stops at 6.
    static let maxEnumCells: Int = 6

    init(limit: Int = ExplainMemo.capacity, tracksProvenance: Bool = false) {
        self.limit = max(1, limit)
        self.tracksProvenance = tracksProvenance
    }

    /// The stored support of `key`, counting the hit or miss. `recording`: the grid's recorder is on.
    func lookupEnumeration(_ key: EnumKey, recording: Bool) -> UInt64? {
        guard let packed = enumeration[key] else {
            enumerationMisses += 1
            return nil
        }
        enumerationHits += 1
        if tracksProvenance && recording && enumerationUnrecorded.contains(key) {
            recordedHitsLearnedUnrecorded += 1
        }
        return packed
    }

    /// True if `key` is known to have no subset, counting the hit.
    func containsNoSubset(_ key: UnitKey, recording: Bool) -> Bool {
        guard noSubset.contains(key) else { return false }
        subsetHits += 1
        if tracksProvenance && recording && noSubsetUnrecorded.contains(key) {
            recordedHitsLearnedUnrecorded += 1
        }
        return true
    }

    func storeEnumeration(_ key: EnumKey, support: [UInt16], recording: Bool = false) {
        if enumeration.count >= limit {
            enumeration.removeAll(keepingCapacity: true)
            enumerationUnrecorded.removeAll(keepingCapacity: true)
            clears += 1
        }
        if tracksProvenance {
            if recording {
                enumerationUnrecorded.remove(key)
            } else {
                enumerationUnrecorded.insert(key)
            }
        }
        var packed: UInt64 = 0
        for x in 0..<support.count {
            packed |= UInt64(support[x] & Board.allDigits) << UInt64(9 * x)
        }
        enumeration[key] = packed
    }

    func storeNoSubset(_ key: UnitKey, recording: Bool = false) {
        if noSubset.count >= limit {
            noSubset.removeAll(keepingCapacity: true)
            noSubsetUnrecorded.removeAll(keepingCapacity: true)
            clears += 1
        }
        subsetStores += 1
        if tracksProvenance {
            if recording {
                noSubsetUnrecorded.remove(key)
            } else {
                noSubsetUnrecorded.insert(key)
            }
        }
        noSubset.insert(key)
    }

    static func enumKey(masks: [UInt16], used: UInt16, remaining: Int) -> EnumKey {
        var packed: UInt64 = 0
        for x in 0..<masks.count {
            packed |= UInt64(masks[x]) << UInt64(9 * x)
        }
        return EnumKey(masks: packed, count: masks.count, used: used, remaining: remaining)
    }

    static func unpackSupport(_ packed: UInt64, count: Int) -> [UInt16] {
        var support = [UInt16](repeating: 0, count: count)
        for x in 0..<count {
            support[x] = UInt16(truncatingIfNeeded: packed >> UInt64(9 * x)) & Board.allDigits
        }
        return support
    }
}

// MARK: - Memoised copies of two shared killer techniques (explain engine only)

extension CandidateGrid {
    /// `exactCageEnumeration()` (`KillerGrader.swift`) with the enumeration looked up in `memo` first.
    ///
    /// MIRROR: this is a copy of `exactCageEnumeration()`; the loop, the recorder call and the mutation must stay
    /// identical to it. A change to `exactCageEnumeration` or `enumerateCage` must be made here too
    /// (`ExplainSpeedTests` compares whole traces with and without the memo).
    mutating func exactCageEnumerationMemo(_ memo: ExplainMemo) -> Bool {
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
            let fits: Bool = cells.count <= ExplainMemo.maxEnumCells
            let key: ExplainMemo.EnumKey = ExplainMemo.enumKey(masks: fits ? masks : [], used: cageUsed[k],
                                                               remaining: cageRem[k])
            if fits, let packed = memo.lookupEnumeration(key, recording: trace != nil) {
                support = ExplainMemo.unpackSupport(packed, count: cells.count)
            } else {
                var current = [Int](repeating: 0, count: cells.count)
                CandidateGrid.enumerateCage(0, masks: masks, current: &current, support: &support,
                                            used: cageUsed[k], remaining: cageRem[k])
                if fits { memo.storeEnumeration(key, support: support, recording: trace != nil) }
            }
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

    /// `subsets(k)` (`CandidateGrid.swift`) that skips a unit found in `memo.noSubset` and adds a unit after its naked
    /// and hidden loops end without returning.
    ///
    /// MIRROR: apart from the skip and the insert this is a copy of `subsets(_:)`; a change to `subsets` must be made
    /// here too (`ExplainSpeedTests` compares whole traces with and without the memo).
    mutating func subsetsMemo(_ k: Int, _ memo: ExplainMemo) -> Bool {
        let list: [UInt16] = k == 2 ? CandidateGrid.subsets2 : CandidateGrid.subsets3
        let units = Board.units
        for u in 0..<units.count {
            let unit = units[u]
            let key: ExplainMemo.UnitKey = unitKey(k, unit: u)
            if memo.containsNoSubset(key, recording: trace != nil) { continue }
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
            memo.storeNoSubset(key, recording: trace != nil)
        }
        return false
    }

    /// The `noSubset` key of unit `u` (index into `Board.units`) for subsets of size `k`.
    func unitKey(_ k: Int, unit u: Int) -> ExplainMemo.UnitKey {
        let unit: [Int] = Board.units[u]
        var lo: UInt64 = 0
        for x in 0..<7 {
            lo |= UInt64(cand[unit[x]] & Board.allDigits) << UInt64(9 * x)
        }
        var hi: UInt64 = UInt64(cand[unit[7]] & Board.allDigits) | (UInt64(cand[unit[8]] & Board.allDigits) << 9)
        var solved: UInt64 = 0
        for x in 0..<9 where values[unit[x]] != 0 {
            solved |= UInt64(1) << UInt64(x)
        }
        hi |= solved << 18
        hi |= UInt64(u) << 27
        hi |= UInt64(k) << 32
        return ExplainMemo.UnitKey(lo: lo, hi: hi)
    }
}
