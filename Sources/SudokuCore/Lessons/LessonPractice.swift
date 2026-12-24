import Foundation

/// What the player taps on a technique lesson's practice card (teach E4c, KT Q2). Each goal reads the answer from
/// the real fixture step (never hard-coded) and also knows the other answers the card text allows on that board.
public enum LessonPracticeGoal: String, Hashable, Sendable, CaseIterable {
    /// 最后一个数: the naked single's cell (「哪一格的行、列、宫里已经有 8 个不同的数？」).
    case nakedSingle
    /// 区块: the cells of the pointing line that lose the digit.
    case pointingLine
    /// 数对与数组: the two pair cells, then the cells of the same row that lose the pair's digits.
    case nakedPairRow
    /// X翼: the cells of the two cover columns that lose the digit.
    case xWingRows
    /// 为什么总是 45 (teach E5b): the one cell of a row, column or box that no cage lying wholly inside it covers
    /// (「只有一格不在整块的笼子里」), when that cell is empty. Needs the puzzle's cages.
    case innieCell
    /// 笼子：凑数 (teach E5b): the empty cells of one cage that hold a digit none of the cage's combinations has (「每一组
    /// 里都没有某个数」). Needs the puzzle's cages.
    case cageEliminations
    /// 两格的 45 (teach E6): the two cells of a row, column or box that no cage lying wholly inside it covers (「只有两格不在
    /// 整块的笼子里」), both empty. Needs a one-house 45 法则（两格） sum step and the puzzle's cages.
    case pairCells
    /// 每组都有的数 (teach E6): the cells outside a cage that lose its digit d (in every combination of the cage, the cage
    /// cells holding it in one row, column or box). Needs a 笼子必有数 step and the puzzle's cages.
    case cageLockCells
    /// 两个笼子抢数 (teach E6): the cells of the cage that loses combinations to the other cage of the same unit
    /// (`outlined` = the two cages). Needs a 笼间组合 step in a shared form and the puzzle's cages.
    case cageClashCells
}

/// Result of one tap on a practice board.
public enum LessonPracticeTap: Hashable, Sendable {
    case hit
    case miss
    case alreadyFound
}

/// A practice card's state (teach E4c): the board of one real step, read-only; the player taps the cells the card
/// asks for. Pure value; the app keeps it in `LessonModel` while the lesson is open and never saves it.
///
/// `targets` are the cells of the fixture step itself. `answers` starts with `targets` and adds every other cell set
/// that answers the card's question equally well on this board (on g1 at step 1, four cells already see 8 different
/// digits; on g4, the pair r9c1/r9c2 also clears r9c3 and r9c7). A tap is a hit when it is in some answer that still
/// contains every found cell, so a correct cell is never called wrong, and answers are never mixed.
public struct LessonPractice: Hashable, Sendable {
    public let goal: LessonPracticeGoal
    /// The step's own answer (KT's cells).
    public let targets: Set<Int>
    /// `targets` first, then the other complete answers on this board (never empty, no duplicates).
    public let answers: [Set<Int>]
    /// The digit the card speaks of (区块, X翼); 0 when there is none.
    public let digit: UInt8
    /// The board before the step (values and engine candidates).
    public let board: BoardSnapshot
    /// Cages the board outlines in the accent colour (teach E6: the two cages of 两个笼子抢数); [] otherwise.
    public let outlined: [Int]
    public private(set) var found: Set<Int> = []
    /// The last tap, when it was wrong; cleared by the next tap and by `reset()`.
    public private(set) var lastMiss: Int? = nil

    public init(goal: LessonPracticeGoal, targets: Set<Int>, alternatives: [Set<Int>] = [], digit: UInt8 = 0,
                board: BoardSnapshot, outlined: [Int] = []) {
        self.goal = goal
        self.targets = targets
        var list: [Set<Int>] = [targets]
        for other in alternatives where !other.isEmpty && !list.contains(other) {
            list.append(other)
        }
        self.answers = list
        self.digit = digit
        self.board = board
        self.outlined = outlined
    }

    /// Answers that still contain every found cell.
    private var openAnswers: [Set<Int>] {
        let have: Set<Int> = found
        return answers.filter { (a: Set<Int>) -> Bool in have.isSubset(of: a) }
    }

    /// Cells still to find (in the smallest answer that fits what was found).
    public var remaining: Int {
        let open: [Set<Int>] = openAnswers
        guard !open.isEmpty else { return 0 }
        var best: Int = Int.max
        for a in open {
            best = min(best, a.count - found.count)
        }
        return best
    }

    /// Some answer is found completely.
    public var isDone: Bool {
        guard !found.isEmpty else { return false }
        return answers.contains { (a: Set<Int>) -> Bool in a == found }
    }

    /// Taps `cell`: a found cell → `.alreadyFound`; a cell of an open answer → `.hit` (found); else `.miss`
    /// (`lastMiss`). Once done, nothing changes any more: found cells report `.alreadyFound`, others `.miss`.
    @discardableResult
    public mutating func tap(_ cell: Int) -> LessonPracticeTap {
        if found.contains(cell) {
            if !isDone { lastMiss = nil }
            return LessonPracticeTap.alreadyFound
        }
        if isDone {
            return LessonPracticeTap.miss
        }
        let open: [Set<Int>] = openAnswers
        if open.contains(where: { (a: Set<Int>) -> Bool in a.contains(cell) }) {
            found.insert(cell)
            lastMiss = nil
            return LessonPracticeTap.hit
        }
        lastMiss = cell
        return LessonPracticeTap.miss
    }

    /// Nothing found, no miss shown.
    public mutating func reset() {
        found = []
        lastMiss = nil
    }

    // MARK: - Factories

    /// The practice of the demo step of `demo` in `trace`; nil when the step is not in the trace or does not give
    /// this goal an answer (the deck then drops the card).
    public static func make(_ demo: LessonDemo, goal: LessonPracticeGoal, trace: SolveTrace) -> LessonPractice? {
        guard let index = LessonCatalog.demoIndex(demo, in: trace), index < trace.steps.count else { return nil }
        return LessonPractice.make(goal: goal, step: trace.steps[index], board: trace.board(before: index),
                                   cages: trace.cages)
    }

    /// The practice of `step` on `board` (the board before the step); nil when the step does not fit the goal.
    /// `cages`: the puzzle's cages (killer goals only; [] for classic, and the killer goals then give no card).
    public static func make(goal: LessonPracticeGoal, step: SolveStep, board: BoardSnapshot,
                            cages: [Cage] = []) -> LessonPractice? {
        guard board.values.count == 81, board.candidates.count == 81 else { return nil }
        // Direct calls bypass the solver's layout check. Validate before subtracting placed digits.
        for cage in cages {
            guard CageCombinations.isFeasible(count: cage.cells.count, sum: cage.sum) else { return nil }
        }
        switch goal {
        case .nakedSingle:
            guard step.placements.count == 1 else { return nil }
            let cell: Int = step.placements[0].cell
            guard cell >= 0, cell < 81, board.values[cell] == 0 else { return nil }
            var others: [Set<Int>] = []
            for c in LessonPractice.cellsSeeingEight(board) where c != cell {
                others.append([c])
            }
            return LessonPractice(goal: goal, targets: [cell], alternatives: others, digit: 0, board: board)
        case .pointingLine:
            guard let d = LessonPractice.singleDigit(step.digits) else { return nil }
            let cells: Set<Int> = LessonPractice.eliminationCells(step)
            guard !cells.isEmpty else { return nil }
            let others: [Set<Int>] = LessonPractice.pointingAnswers(board, digit: d)
            return LessonPractice(goal: goal, targets: cells, alternatives: others, digit: d, board: board)
        case .nakedPairRow:
            guard step.cells.count == 2 else { return nil }
            let removed: Set<Int> = LessonPractice.eliminationCells(step)
            guard !removed.isEmpty else { return nil }
            let cells: Set<Int> = Set(step.cells).union(removed)
            let others: [Set<Int>] = LessonPractice.pairRowAnswers(board)
            return LessonPractice(goal: goal, targets: cells, alternatives: others, digit: 0, board: board)
        case .xWingRows:
            guard let d = LessonPractice.singleDigit(step.digits) else { return nil }
            let cells: Set<Int> = LessonPractice.eliminationCells(step)
            guard !cells.isEmpty else { return nil }
            let others: [Set<Int>] = LessonPractice.xWingRowAnswers(board, digit: d)
            return LessonPractice(goal: goal, targets: cells, alternatives: others, digit: d, board: board)
        case .innieCell:
            guard step.placements.count == 1, !cages.isEmpty else { return nil }
            let cell: Int = step.placements[0].cell
            guard cell >= 0, cell < 81, board.values[cell] == 0 else { return nil }
            var others: [Set<Int>] = []
            for c in LessonPractice.looseCells(board, cages: cages) where c != cell {
                others.append([c])
            }
            return LessonPractice(goal: goal, targets: [cell], alternatives: others, digit: 0, board: board)
        case .cageEliminations:
            guard !cages.isEmpty else { return nil }
            let cells: Set<Int> = LessonPractice.eliminationCells(step)
            guard !cells.isEmpty else { return nil }
            let others: [Set<Int>] = LessonPractice.cageAnswers(board, cages: cages)
            return LessonPractice(goal: goal, targets: cells, alternatives: others, digit: 0, board: board)
        case .pairCells:
            guard !cages.isEmpty, step.technique == Technique.ruleOf45Pair, step.variant == StepVariant.innie,
                  step.houses.count == 1, step.cells.count == 2 else { return nil }
            let cells: Set<Int> = Set(step.cells)
            guard cells.allSatisfy({ (c: Int) -> Bool in c >= 0 && c < 81 && board.values[c] == 0 }) else { return nil }
            let others: [Set<Int>] = LessonPractice.pairAnswers(board, cages: cages)
            return LessonPractice(goal: goal, targets: cells, alternatives: others, digit: 0, board: board)
        case .cageLockCells:
            guard !cages.isEmpty, step.technique == Technique.cageLock,
                  let d = LessonPractice.singleDigit(step.digits) else { return nil }
            let cells: Set<Int> = LessonPractice.eliminationCells(step)
            guard !cells.isEmpty else { return nil }
            let others: [Set<Int>] = LessonPractice.cageLockAnswers(board, cages: cages, digit: d)
            return LessonPractice(goal: goal, targets: cells, alternatives: others, digit: d, board: board)
        case .cageClashCells:
            guard !cages.isEmpty, step.technique == Technique.cageClash, step.cages.count == 2,
                  LessonPractice.clashRequired(board, cages: cages, cage: step.cages[1]) != 0 else { return nil }
            let cells: Set<Int> = LessonPractice.eliminationCells(step)
            guard !cells.isEmpty else { return nil }
            var others: [Set<Int>] = []
            let back: Set<Int> = LessonPractice.clashCells(board, cages: cages, changed: step.cages[1],
                                                           other: step.cages[0])
            if !back.isEmpty {
                others.append(back)
            }
            return LessonPractice(goal: goal, targets: cells, alternatives: others, digit: 0, board: board,
                                  outlined: step.cages)
        }
    }

    // MARK: - Answers on a board

    /// The digit of a one-digit mask; nil otherwise.
    static func singleDigit(_ mask: UInt16) -> UInt8? {
        guard mask != 0, mask.nonzeroBitCount == 1 else { return nil }
        return UInt8(mask.trailingZeroBitCount + 1)
    }

    static func eliminationCells(_ step: SolveStep) -> Set<Int> {
        var cells: Set<Int> = []
        for e in step.eliminations where e.cell >= 0 && e.cell < 81 {
            cells.insert(e.cell)
        }
        return cells
    }

    /// Empty cells whose row, column and box already show 8 different digits.
    static func cellsSeeingEight(_ board: BoardSnapshot) -> [Int] {
        var result: [Int] = []
        for c in 0..<81 where board.values[c] == 0 {
            var seen: Set<UInt8> = []
            for q in Board.peers[c] where board.values[q] != 0 {
                seen.insert(board.values[q])
            }
            if seen.count == 8 {
                result.append(c)
            }
        }
        return result
    }

    /// Empty cells of `cells` whose candidates hold `digit`.
    static func holding(_ board: BoardSnapshot, _ cells: [Int], digit: UInt8) -> [Int] {
        let bit: UInt16 = Board.bit(digit)
        return cells.filter { (c: Int) -> Bool in board.values[c] == 0 && board.candidates[c] & bit != 0 }
    }

    /// For every box where `digit` fits exactly two cells of one column: that column's other cells holding it
    /// (when there are any).
    static func pointingAnswers(_ board: BoardSnapshot, digit: UInt8) -> [Set<Int>] {
        var result: [Set<Int>] = []
        for b in 0..<9 {
            let inBox: [Int] = LessonPractice.holding(board, Board.units[18 + b], digit: digit)
            guard inBox.count == 2, Board.colOf[inBox[0]] == Board.colOf[inBox[1]] else { continue }
            let column: [Int] = Board.units[9 + Board.colOf[inBox[0]]]
            let rest: [Int] = LessonPractice.holding(board, column, digit: digit).filter { (c: Int) -> Bool in
                Board.boxOf[c] != b
            }
            if !rest.isEmpty {
                result.append(Set(rest))
            }
        }
        return result
    }

    /// For every row with two empty cells that hold the same two candidates and nothing else: the two cells and
    /// the row's other cells holding one of those digits (when there are any).
    static func pairRowAnswers(_ board: BoardSnapshot) -> [Set<Int>] {
        var result: [Set<Int>] = []
        for r in 0..<9 {
            let row: [Int] = Board.units[r]
            for i in 0..<row.count {
                let a: Int = row[i]
                let mask: UInt16 = board.candidates[a]
                guard board.values[a] == 0, mask.nonzeroBitCount == 2 else { continue }
                for j in (i + 1)..<row.count where j < row.count {
                    let b: Int = row[j]
                    guard board.values[b] == 0, board.candidates[b] == mask else { continue }
                    let rest: [Int] = row.filter { (c: Int) -> Bool in
                        c != a && c != b && board.values[c] == 0 && board.candidates[c] & mask != 0
                    }
                    if !rest.isEmpty {
                        var answer: Set<Int> = Set(rest)
                        answer.insert(a)
                        answer.insert(b)
                        result.append(answer)
                    }
                }
            }
        }
        return result
    }

    /// For every two rows where `digit` fits exactly the same two columns: the other cells of those columns holding
    /// it (when there are any).
    static func xWingRowAnswers(_ board: BoardSnapshot, digit: UInt8) -> [Set<Int>] {
        var columnsOfRow: [[Int]] = []
        for r in 0..<9 {
            let cells: [Int] = LessonPractice.holding(board, Board.units[r], digit: digit)
            columnsOfRow.append(cells.map { (c: Int) -> Int in Board.colOf[c] })
        }
        var result: [Set<Int>] = []
        for r1 in 0..<9 {
            guard columnsOfRow[r1].count == 2 else { continue }
            for r2 in (r1 + 1)..<9 where r2 < 9 && columnsOfRow[r2] == columnsOfRow[r1] {
                var rest: Set<Int> = []
                for col in columnsOfRow[r1] {
                    for c in LessonPractice.holding(board, Board.units[9 + col], digit: digit)
                    where Board.rowOf[c] != r1 && Board.rowOf[c] != r2 {
                        rest.insert(c)
                    }
                }
                if !rest.isEmpty {
                    result.append(rest)
                }
            }
        }
        return result
    }

    // MARK: - Killer answers (teach E5b)

    /// Cage index per cell (-1 = no cage); [] when a cage cell is out of range.
    static func cageOwners(_ cages: [Cage]) -> [Int] {
        var owner: [Int] = [Int](repeating: -1, count: 81)
        for (k, cage) in cages.enumerated() {
            for c in cage.cells {
                guard c >= 0 && c < 81 else { return [] }
                owner[c] = k
            }
        }
        return owner
    }

    /// For every row, column and box: when the cells not covered by the cages lying wholly inside it are exactly one
    /// cell and that cell is empty, that cell (ascending, each once).
    static func looseCells(_ board: BoardSnapshot, cages: [Cage]) -> [Int] {
        let owner: [Int] = LessonPractice.cageOwners(cages)
        guard owner.count == 81 else { return [] }
        var result: Set<Int> = []
        for unit in Board.units {
            let inUnit: Set<Int> = Set(unit)
            var inside: Set<Int> = []
            for c in unit where owner[c] >= 0 {
                let k: Int = owner[c]
                if cages[k].cells.allSatisfy({ (x: Int) -> Bool in inUnit.contains(x) }) {
                    inside.insert(k)
                }
            }
            let loose: [Int] = unit.filter { (c: Int) -> Bool in !inside.contains(owner[c]) }
            if loose.count == 1 && board.values[loose[0]] == 0 {
                result.insert(loose[0])
            }
        }
        return result.sorted()
    }

    /// For every cage: its empty cells holding a candidate that no combination of the cage contains. A combination
    /// has as many digits as the cage has empty cells, makes the rest of the sum, repeats no placed digit of the cage
    /// and puts each digit in some empty cell's candidates (cages with none of these cells give no answer).
    static func cageAnswers(_ board: BoardSnapshot, cages: [Cage]) -> [Set<Int>] {
        var result: [Set<Int>] = []
        for cage in cages {
            var empty: [Int] = []
            var placed: UInt16 = 0
            var placedSum: Int = 0
            for c in cage.cells where c >= 0 && c < 81 {
                let v: UInt8 = board.values[c]
                if v == 0 {
                    empty.append(c)
                } else {
                    placed |= Board.bit(v)
                    placedSum += Int(v)
                }
            }
            guard !empty.isEmpty else { continue }
            var union: UInt16 = 0
            for mask in CageCombinations.masks(count: empty.count, sum: cage.sum - placedSum) where mask & placed == 0 {
                var fits: Bool = true
                for d in 1...9 where mask & Board.bit(UInt8(d)) != 0 {
                    let b: UInt16 = Board.bit(UInt8(d))
                    let somewhere: Bool = empty.contains { (c: Int) -> Bool in board.candidates[c] & b != 0 }
                    if !somewhere {
                        fits = false
                        break
                    }
                }
                if fits {
                    union |= mask
                }
            }
            let lose: [Int] = empty.filter { (c: Int) -> Bool in board.candidates[c] & ~union & Board.allDigits != 0 }
            if !lose.isEmpty {
                result.append(Set(lose))
            }
        }
        return result
    }

    // MARK: - Teach E6 answers

    /// The cage's empty cells (ascending) and its combinations on the board: `empty.count` digits making the rest of
    /// the sum, no placed digit of the cage, every digit inside the union of the empty cells' candidates (ascending
    /// masks, as `CageFacts.allowed`).
    static func cageCombos(_ board: BoardSnapshot, cage: Cage) -> (empty: [Int], combos: [UInt16]) {
        var empty: [Int] = []
        var placed: UInt16 = 0
        var placedSum: Int = 0
        var union: UInt16 = 0
        for c in cage.cells.sorted() where c >= 0 && c < 81 {
            let v: UInt8 = board.values[c]
            if v == 0 {
                empty.append(c)
                union |= board.candidates[c]
            } else {
                placed |= Board.bit(v)
                placedSum += Int(v)
            }
        }
        guard !empty.isEmpty else { return (empty: [], combos: []) }
        let combos: [UInt16] = CageCombinations.masks(count: empty.count, sum: cage.sum - placedSum).filter {
            (m: UInt16) -> Bool in m & placed == 0 && m & ~union & Board.allDigits == 0
        }
        return (empty: empty, combos: combos)
    }

    /// For every row, column and box: when the cells not covered by the cages lying wholly inside it are exactly two
    /// cells and both are empty, those two cells.
    static func pairAnswers(_ board: BoardSnapshot, cages: [Cage]) -> [Set<Int>] {
        let owner: [Int] = LessonPractice.cageOwners(cages)
        guard owner.count == 81 else { return [] }
        var result: [Set<Int>] = []
        for unit in Board.units {
            let inUnit: Set<Int> = Set(unit)
            var inside: Set<Int> = []
            for c in unit where owner[c] >= 0 {
                let k: Int = owner[c]
                if cages[k].cells.allSatisfy({ (x: Int) -> Bool in inUnit.contains(x) }) {
                    inside.insert(k)
                }
            }
            let loose: [Int] = unit.filter { (c: Int) -> Bool in !inside.contains(owner[c]) }
            if loose.count == 2 && board.values[loose[0]] == 0 && board.values[loose[1]] == 0 {
                let answer: Set<Int> = Set(loose)
                if !result.contains(answer) {
                    result.append(answer)
                }
            }
        }
        return result
    }

    /// For every cage whose combinations all hold `digit` and whose empty cells holding it lie in one row, column or
    /// box: that unit's other empty cells (outside the cage) holding `digit`, when there are any.
    static func cageLockAnswers(_ board: BoardSnapshot, cages: [Cage], digit: UInt8) -> [Set<Int>] {
        let owner: [Int] = LessonPractice.cageOwners(cages)
        guard owner.count == 81 else { return [] }
        let bit: UInt16 = Board.bit(digit)
        var result: [Set<Int>] = []
        for (k, cage) in cages.enumerated() {
            let facts: (empty: [Int], combos: [UInt16]) = LessonPractice.cageCombos(board, cage: cage)
            guard !facts.combos.isEmpty,
                  facts.combos.allSatisfy({ (m: UInt16) -> Bool in m & bit != 0 }) else { continue }
            let holders: [Int] = LessonPractice.holding(board, facts.empty, digit: digit)
            guard let first = holders.first else { continue }
            let units: [[Int]] = [Board.units[Board.rowOf[first]], Board.units[9 + Board.colOf[first]],
                                  Board.units[18 + Board.boxOf[first]]]
            for unit in units where holders.allSatisfy({ (c: Int) -> Bool in unit.contains(c) }) {
                let rest: [Int] = LessonPractice.holding(board, unit, digit: digit).filter { (c: Int) -> Bool in
                    owner[c] != k
                }
                let answer: Set<Int> = Set(rest)
                if !answer.isEmpty && !result.contains(answer) {
                    result.append(answer)
                }
            }
        }
        return result
    }

    /// The digits in every combination of cage `cage` on the board (0 when it has none).
    static func clashRequired(_ board: BoardSnapshot, cages: [Cage], cage: Int) -> UInt16 {
        guard cage >= 0 && cage < cages.count else { return 0 }
        let combos: [UInt16] = LessonPractice.cageCombos(board, cage: cages[cage]).combos
        guard !combos.isEmpty else { return 0 }
        var required: UInt16 = Board.allDigits
        for m in combos {
            required &= m
        }
        return required
    }

    /// The cells of cage `changed` that lose a candidate because `other` (same unit) leaves some of its combinations
    /// no combination: candidates outside the kept combinations ([] when none is dropped).
    static func clashCells(_ board: BoardSnapshot, cages: [Cage], changed: Int, other: Int) -> Set<Int> {
        guard changed >= 0 && changed < cages.count && other >= 0 && other < cages.count else { return [] }
        let mine: (empty: [Int], combos: [UInt16]) = LessonPractice.cageCombos(board, cage: cages[changed])
        let theirs: [UInt16] = LessonPractice.cageCombos(board, cage: cages[other]).combos
        guard !mine.combos.isEmpty, !theirs.isEmpty else { return [] }
        var union: UInt16 = 0
        var kept: Int = 0
        for x in mine.combos where theirs.contains(where: { (y: UInt16) -> Bool in x & y == 0 }) {
            union |= x
            kept += 1
        }
        guard kept > 0 && kept < mine.combos.count else { return [] }
        var result: Set<Int> = []
        for c in mine.empty where board.candidates[c] & ~union & Board.allDigits != 0 {
            result.insert(c)
        }
        return result
    }
}
