import Foundation

/// One chapter of an explanation (APP-19, PLAN-explain-flow-v2 §3.2): a step that places a digit (`target`) and the
/// elimination steps that digit depends on (`support`).
///
/// - `support` is ascending; every index is below `target` and none of them places a digit.
/// - `complete` is false when the full dependency slice had more than the cap (`maxSupport`: 5 classic, 8 killer)
///   steps: `support` then holds only the direct producers of the target's own premises (depth 1), never fewer.
public struct ExplainChapter: Hashable, Sendable {
    public let target: Int
    public let support: [Int]
    public let complete: Bool

    public init(target: Int, support: [Int], complete: Bool) {
        self.target = target
        self.support = support
        self.complete = complete
    }

    /// Step cards of the chapter: the support steps, then the target (N of the 「k/N」 counter).
    public var stepCount: Int {
        return support.count + 1
    }

    /// Support-step cap of a classic explanation (APP-19).
    public static let classicMaxSupport: Int = 5
    /// Support-step cap of a killer explanation (KT Dec 9): cage reasoning needs a few more steps.
    public static let killerMaxSupport: Int = 8
}

extension SolveTrace {
    /// The support-step cap `chapters(boards:)` uses by default: 8 for a killer trace (it has cages), 5 for classic
    /// (KT Dec 9).
    public var defaultMaxSupport: Int {
        return cages.isEmpty ? ExplainChapter.classicMaxSupport : ExplainChapter.killerMaxSupport
    }

    /// One chapter per placement step, in trace order (APP-19, PLAN-explain-flow-v2 §3.2).
    ///
    /// A fact is "digit d is no longer a candidate of empty cell c". Its producer is the step after which d is gone
    /// (candidates only shrink, so consecutive `boards` give it). The slice of a placement step starts from the
    /// step's premises (`premises(of:before:cages:)`); a fact already true on `start` or produced by a placement
    /// (the digit is on the explain board) stops there; a fact produced by an elimination step adds that step and its
    /// own premises. More than the cap (`maxSupport`; nil = `defaultMaxSupport`: 5 classic, 8 killer) steps: the
    /// depth-1 set (the producers of the target's premises) instead.
    ///
    /// `boards` must be `board(before: k)` for k in 0...steps.count (`ExplainData.boards`); otherwise every chapter
    /// has an empty support and `complete == false`. Pure: reads the trace and the boards only.
    public func chapters(boards: [BoardSnapshot], maxSupport: Int? = nil) -> [ExplainChapter] {
        let cap: Int = maxSupport ?? defaultMaxSupport
        var targets: [Int] = []
        for (k, step) in steps.enumerated() where !step.placements.isEmpty {
            targets.append(k)
        }
        var usable: Bool = boards.count == steps.count + 1
        if usable {
            for b in boards where b.values.count != 81 || b.candidates.count != 81 {
                usable = false
                break
            }
        }
        if !usable {
            return targets.map { (t: Int) -> ExplainChapter in
                ExplainChapter(target: t, support: [], complete: false)
            }
        }
        var slicer: ChapterSlicer = ChapterSlicer(steps: steps, boards: boards, cages: cages)
        var result: [ExplainChapter] = []
        result.reserveCapacity(targets.count)
        for t in targets {
            result.append(slicer.chapter(target: t, maxSupport: cap))
        }
        return result
    }

    /// The absences ("d is not a candidate of empty cell c") that `step`'s pattern reads on `board`, the board before
    /// the step (PLAN-explain-flow-v2 §3.3). Digits already on the board are never premises. The sum steps of teach
    /// E6 and cage enumeration take every absence of their cells (an over-approximation, still sound); 45 法则 singles,
    /// `trial` (an axiom: its sentence states the contradiction) and `reveal` take none. Ascending by cell, then digit;
    /// only facts that hold on `board`. Public for the Core tests (`swift test -c release` has no `@testable`).
    public static func premises(of step: SolveStep, before board: BoardSnapshot, cages: [Cage]) -> [CellDigit] {
        guard board.values.count == 81, board.candidates.count == 81 else { return [] }
        let values: [UInt8] = board.values
        var raw: [CellDigit] = []
        switch step.technique {
        case .nakedSingle:
            if let p = step.placements.first {
                for x in 1...9 where UInt8(x) != p.digit {
                    raw.append(CellDigit(cell: p.cell, digit: UInt8(x)))
                }
            }
        case .hiddenSingle:
            if let p = step.placements.first, let house = step.houses.first {
                for q in house.cells where q != p.cell && values[q] == 0 {
                    raw.append(CellDigit(cell: q, digit: p.digit))
                }
            }
        case .lockedCandidates:
            if step.houses.count >= 2 {
                let inner: Set<Int> = Set(step.houses[1].cells)
                for d in SolveTrace.digitList(step.digits) {
                    for q in step.houses[0].cells where !inner.contains(q) && values[q] == 0 {
                        raw.append(CellDigit(cell: q, digit: d))
                    }
                }
            }
        case .pair, .triple:
            if step.variant == StepVariant.naked {
                for c in step.cells {
                    for x in 1...9 where step.digits & Board.bit(UInt8(x)) == 0 {
                        raw.append(CellDigit(cell: c, digit: UInt8(x)))
                    }
                }
            } else if step.variant == StepVariant.hidden, let house = step.houses.first {
                let pattern: Set<Int> = Set(step.cells)
                for q in house.cells where !pattern.contains(q) && values[q] == 0 {
                    for d in SolveTrace.digitList(step.digits) {
                        raw.append(CellDigit(cell: q, digit: d))
                    }
                }
            }
        case .xWing:
            if step.houses.count >= 4 {
                var cover: Set<Int> = Set(step.houses[2].cells)
                cover.formUnion(step.houses[3].cells)
                for d in SolveTrace.digitList(step.digits) {
                    for h in 0..<2 {
                        for q in step.houses[h].cells where !cover.contains(q) && values[q] == 0 {
                            raw.append(CellDigit(cell: q, digit: d))
                        }
                    }
                }
            }
        case .cageCombination:
            // The union of the cage's candidates decides which combinations survive (KillerGrader).
            if let k = step.cages.first, k >= 0, k < cages.count {
                var empty: [Int] = []
                var union: UInt16 = 0
                for c in cages[k].cells where c >= 0 && c < 81 && values[c] == 0 {
                    empty.append(c)
                    union |= board.candidates[c]
                }
                for c in empty {
                    for x in 1...9 where union & Board.bit(UInt8(x)) == 0 {
                        raw.append(CellDigit(cell: c, digit: UInt8(x)))
                    }
                }
            }
        case .cageEnumeration:
            if let k = step.cages.first, k >= 0, k < cages.count {
                raw = SolveTrace.absences(in: cages[k].cells, board: board)
            }
        case .ruleOf45Pair, .cageLock, .cageClash:
            var cells: [Int] = step.cells
            for k in step.cages where k >= 0 && k < cages.count {
                cells.append(contentsOf: cages[k].cells)
            }
            raw = SolveTrace.absences(in: cells, board: board)
        case .ruleOf45, .ruleOf45Multi, .trial, .reveal:
            raw = []
        }
        var seen: Set<CellDigit> = []
        var result: [CellDigit] = []
        for f in raw where f.cell >= 0 && f.cell < 81 && f.digit >= 1 && f.digit <= 9 {
            if values[f.cell] != 0 || board.candidates[f.cell] & Board.bit(f.digit) != 0 { continue }
            if seen.insert(f).inserted {
                result.append(f)
            }
        }
        result.sort { (a: CellDigit, b: CellDigit) -> Bool in
            if a.cell != b.cell { return a.cell < b.cell }
            return a.digit < b.digit
        }
        return result
    }

    /// Digits 1...9 of `mask`, ascending.
    static func digitList(_ mask: UInt16) -> [UInt8] {
        var result: [UInt8] = []
        for x in 1...9 where mask & Board.bit(UInt8(x)) != 0 {
            result.append(UInt8(x))
        }
        return result
    }

    /// Every absence in the empty cells among `cells` on `board`.
    static func absences(in cells: [Int], board: BoardSnapshot) -> [CellDigit] {
        var result: [CellDigit] = []
        for c in Set(cells).sorted() where c >= 0 && c < 81 && board.values[c] == 0 {
            for x in 1...9 where board.candidates[c] & Board.bit(UInt8(x)) == 0 {
                result.append(CellDigit(cell: c, digit: UInt8(x)))
            }
        }
        return result
    }
}

/// The slicing state of `SolveTrace.chapters`: producers of every fact and the premises of each step, computed once.
private struct ChapterSlicer {
    let steps: [SolveStep]
    let boards: [BoardSnapshot]
    let cages: [Cage]
    /// Producer step of fact (c, d) at index c * 9 + d - 1; -1 = none (true on `start`, or never removed).
    let producer: [Int]
    /// Premise facts (indices c * 9 + d - 1) per step, filled on first use.
    var premiseCache: [Int: [Int]] = [:]

    init(steps: [SolveStep], boards: [BoardSnapshot], cages: [Cage]) {
        self.steps = steps
        self.boards = boards
        self.cages = cages
        var table: [Int] = [Int](repeating: -1, count: 81 * 9)
        for s in 0..<steps.count {
            let before: BoardSnapshot = boards[s]
            let after: BoardSnapshot = boards[s + 1]
            for c in 0..<81 where before.values[c] == 0 && after.values[c] == 0 {
                let gone: UInt16 = before.candidates[c] & ~after.candidates[c] & Board.allDigits
                if gone == 0 { continue }
                for d in 0..<9 where gone & (UInt16(1) << UInt16(d)) != 0 {
                    table[c * 9 + d] = s
                }
            }
        }
        self.producer = table
    }

    mutating func premiseFacts(_ index: Int) -> [Int] {
        if let cached = premiseCache[index] {
            return cached
        }
        let list: [CellDigit] = SolveTrace.premises(of: steps[index], before: boards[index], cages: cages)
        let facts: [Int] = list.map { (f: CellDigit) -> Int in f.cell * 9 + Int(f.digit) - 1 }
        premiseCache[index] = facts
        return facts
    }

    mutating func chapter(target t: Int, maxSupport: Int) -> ExplainChapter {
        var support: Set<Int> = []
        var direct: Set<Int> = []
        var seen: Set<Int> = []
        var frontier: [Int] = premiseFacts(t)
        var depth: Int = 0
        while !frontier.isEmpty {
            var next: [Int] = []
            for f in frontier {
                if !seen.insert(f).inserted { continue }
                let p: Int = producer[f]
                if p < 0 || p >= t || !steps[p].placements.isEmpty { continue }
                if depth == 0 {
                    direct.insert(p)
                }
                if support.insert(p).inserted {
                    next.append(contentsOf: premiseFacts(p))
                }
            }
            frontier = next
            depth += 1
        }
        if support.count > maxSupport {
            return ExplainChapter(target: t, support: direct.sorted(), complete: false)
        }
        return ExplainChapter(target: t, support: support.sorted(), complete: true)
    }
}
