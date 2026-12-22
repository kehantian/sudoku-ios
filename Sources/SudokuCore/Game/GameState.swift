import Foundation

/// One board cell as seen by the player.
public struct CellState: Codable, Hashable, Sendable {
    /// 0 = empty.
    public var value: UInt8
    /// 9-bit pencil-mark mask (bit d-1 = digit d).
    public var notes: UInt16
    public var isGiven: Bool
    public var isHinted: Bool

    public init(value: UInt8 = 0, notes: UInt16 = 0, isGiven: Bool = false, isHinted: Bool = false) {
        self.value = value
        self.notes = notes
        self.isGiven = isGiven
        self.isHinted = isHinted
    }
}

/// Previous content of one cell, recorded for undo.
public struct CellChange: Codable, Hashable, Sendable {
    public let index: Int
    public let oldValue: UInt8
    public let oldNotes: UInt16

    public init(index: Int, oldValue: UInt8, oldNotes: UInt16) {
        self.index = index
        self.oldValue = oldValue
        self.oldNotes = oldNotes
    }
}

/// One user action; the primary cell comes first.
public struct UndoEntry: Codable, Hashable, Sendable {
    public let changes: [CellChange]

    public init(changes: [CellChange]) {
        self.changes = changes
    }
}

/// Complete, codable state of a game in progress (PLAN 2.10).
public struct GameState: Codable, Hashable, Sendable {
    public static let undoLimit: Int = 500

    public let puzzle: Puzzle
    public private(set) var cells: [CellState]
    public private(set) var undoStack: [UndoEntry]
    public private(set) var hintsUsed: Int
    public private(set) var mistakes: Int

    public init(puzzle: Puzzle) {
        self.puzzle = puzzle
        var initial: [CellState] = []
        initial.reserveCapacity(81)
        for i in 0..<81 {
            let g: UInt8 = i < puzzle.givens.count ? puzzle.givens[i] : 0
            initial.append(CellState(value: g, notes: 0, isGiven: g != 0, isHinted: false))
        }
        self.cells = initial
        self.undoStack = []
        self.hintsUsed = 0
        self.mistakes = 0
    }

    // MARK: - Queries

    /// Every cell shows its solution digit. Minefield (plan D7, §1.6): the mine marks are exactly the mines (safe
    /// marks are optional), see `MineRules.isComplete`.
    public var isComplete: Bool {
        guard cells.count == 81, puzzle.solution.count == 81 else { return false }
        if puzzle.mode == .minefield {
            guard let board = minefieldBoard else { return false }
            return MineRules.isComplete(mineMarks, board: board)
        }
        for i in 0..<81 where cells[i].value != puzzle.solution[i] {
            return false
        }
        return true
    }

    /// Every cell shows a digit (right or wrong).
    public var isFull: Bool {
        guard cells.count == 81 else { return false }
        for cell in cells where cell.value == 0 {
            return false
        }
        return true
    }

    public func isEditable(_ i: Int) -> Bool {
        guard isIndex(i) else { return false }
        return !cells[i].isGiven && !cells[i].isHinted
    }

    /// A value is present and differs from the solution.
    public func isWrong(_ i: Int) -> Bool {
        guard isIndex(i), i < puzzle.solution.count else { return false }
        let v = cells[i].value
        return v != 0 && v != puzzle.solution[i]
    }

    /// Non-given cells whose digit repeats in their row, column or box (or cage in killer). All false in minefield.
    public func conflictMask() -> [Bool] {
        var result = [Bool](repeating: false, count: 81)
        guard cells.count == 81, puzzle.mode != .minefield else { return result }
        let owners = puzzle.cageIndexByCell()
        for i in 0..<81 {
            let v = cells[i].value
            if v == 0 || cells[i].isGiven { continue }
            for q in related(i, owners: owners) where cells[q].value == v {
                result[i] = true
                break
            }
        }
        return result
    }

    /// 9 minus the number of cells currently showing `digit` (never below 0).
    public func remaining(of digit: UInt8) -> Int {
        guard digit >= 1 && digit <= 9 else { return 0 }
        var n = 0
        for cell in cells where cell.value == digit { n += 1 }
        return max(0, 9 - n)
    }

    /// Digits not used by the current values of the cell's row, column and box (and cage in killer).
    public func candidates(at i: Int) -> UInt16 {
        guard isIndex(i) else { return 0 }
        let owners = puzzle.cageIndexByCell()
        var used: UInt16 = 0
        for q in related(i, owners: owners) {
            used |= Board.bit(cells[q].value)
        }
        return ~used & Board.allDigits
    }

    /// Units that show nine different digits and contain cell `i` (improvement plan A1-2, the unit sweep): indices
    /// into `Board.units` (row 0...8, column 9...17, box 18...26), ascending. Call it right after a digit was placed
    /// in `i`; [] when `i` is no cell or shows no digit. The rule is "nine distinct digits" on what the board shows
    /// and never reads the solution, so a row finished with wrong digits counts like any other and paper mode
    /// (错误提示 off) reveals nothing; a full unit with a repeated digit does not count.
    /// [] in minefield (its sweep is `resolvedUnits(afterMarking:)`).
    public func completedUnits(afterPlacing i: Int) -> [Int] {
        guard cells.count == 81, puzzle.mode != .minefield, isIndex(i), cells[i].value != 0 else { return [] }
        let own: [Int] = [Board.rowOf[i], 9 + Board.colOf[i], 18 + Board.boxOf[i]]
        var result: [Int] = []
        for u in own {
            var seen: UInt16 = 0
            for q in Board.units[u] {
                seen |= Board.bit(cells[q].value)
            }
            if seen == Board.allDigits {
                result.append(u)
            }
        }
        return result
    }

    // MARK: - Mutations

    /// Sets digit `d` in an editable cell (toggles it off if already shown). Clears the cell's
    /// notes and removes `d` from the notes of related cells, all in one undo entry.
    /// A wrong digit increments `mistakes` when `countMistake` is true. Always false in minefield (`setMark`).
    @discardableResult
    public mutating func setValue(_ d: UInt8, at i: Int, countMistake: Bool) -> Bool {
        guard puzzle.mode != .minefield, d >= 1 && d <= 9, isEditable(i) else { return false }
        var changes: [CellChange] = [CellChange(index: i, oldValue: cells[i].value, oldNotes: cells[i].notes)]
        if cells[i].value == d {
            cells[i].value = 0
            pushUndo(UndoEntry(changes: changes))
            return true
        }
        cells[i].value = d
        cells[i].notes = 0
        let bit = Board.bit(d)
        let owners = puzzle.cageIndexByCell()
        for q in related(i, owners: owners) where cells[q].notes & bit != 0 {
            changes.append(CellChange(index: q, oldValue: cells[q].value, oldNotes: cells[q].notes))
            cells[q].notes &= ~bit
        }
        pushUndo(UndoEntry(changes: changes))
        if countMistake && i < puzzle.solution.count && d != puzzle.solution[i] {
            mistakes += 1
        }
        return true
    }

    /// Toggles pencil mark `d` on an editable, empty cell. Always false in minefield (no notes there).
    @discardableResult
    public mutating func toggleNote(_ d: UInt8, at i: Int) -> Bool {
        guard puzzle.mode != .minefield, d >= 1 && d <= 9, isEditable(i), cells[i].value == 0 else { return false }
        pushUndo(UndoEntry(changes: [CellChange(index: i, oldValue: cells[i].value, oldNotes: cells[i].notes)]))
        cells[i].notes ^= Board.bit(d)
        return true
    }

    /// Clears value and notes of an editable cell; no-op if it is already empty. Minefield: clears the mark.
    @discardableResult
    public mutating func erase(at i: Int) -> Bool {
        guard isEditable(i) else { return false }
        if cells[i].value == 0 && cells[i].notes == 0 { return false }
        pushUndo(UndoEntry(changes: [CellChange(index: i, oldValue: cells[i].value, oldNotes: cells[i].notes)]))
        cells[i].value = 0
        cells[i].notes = 0
        return true
    }

    /// 自动笔记 (improvement plan A4-1): sets the notes of every editable, empty cell to its candidates
    /// (`candidates(at:)`: the digits not shown in its row, column and box, and cage in killer), replacing the notes
    /// that were there. Only the cells whose notes change are recorded, all in ONE undo entry, `primary` first if it
    /// is one of them (so undo selects it), the rest in index order. Values, hints and counters are untouched.
    /// Returns false, with no undo entry, when no cell changes. Always false in minefield (`fillAutoSafe`).
    @discardableResult
    public mutating func fillAllNotes(primary: Int? = nil) -> Bool {
        guard cells.count == 81, puzzle.mode != .minefield else { return false }
        let owners = puzzle.cageIndexByCell()
        var order: [Int] = []
        order.reserveCapacity(81)
        if let p = primary, isIndex(p) {
            order.append(p)
        }
        for i in 0..<81 where i != primary {
            order.append(i)
        }
        var changes: [CellChange] = []
        var filled: [(index: Int, mask: UInt16)] = []
        for i in order where isEditable(i) && cells[i].value == 0 {
            var used: UInt16 = 0
            for q in related(i, owners: owners) {
                used |= Board.bit(cells[q].value)
            }
            let mask: UInt16 = ~used & Board.allDigits
            if mask != cells[i].notes {
                changes.append(CellChange(index: i, oldValue: cells[i].value, oldNotes: cells[i].notes))
                filled.append((index: i, mask: mask))
            }
        }
        if changes.isEmpty { return false }
        for item in filled {
            cells[item.index].notes = item.mask
        }
        pushUndo(UndoEntry(changes: changes))
        return true
    }

    /// Reverts the last user action (hinted and given cells are left untouched).
    /// Returns the primary cell of the reverted action, or nil if there is nothing to undo.
    public mutating func undo() -> Int? {
        guard let entry = undoStack.popLast() else { return nil }
        for change in entry.changes {
            let i = change.index
            if !isIndex(i) { continue }
            if cells[i].isHinted || cells[i].isGiven { continue }
            cells[i].value = change.oldValue
            cells[i].notes = change.oldNotes
        }
        return entry.changes.first?.index
    }

    /// Fills one editable, not-yet-correct cell with its solution digit: `preferred` if
    /// eligible, else the eligible cell with the fewest candidates (lowest index on ties).
    /// Hints are counted and cannot be undone. Returns the filled cell.
    ///
    /// The hint removes its digit from the notes of the related cells; the same digit is also removed from those
    /// cells' notes in every undo snapshot (fix-review M4), so an undo can never bring back a pencil mark the
    /// permanent hint made impossible. Nothing else in the undo stack changes.
    /// Always nil in minefield (`applyMineHint`).
    public mutating func hint(preferred: Int?) -> Int? {
        guard puzzle.mode != .minefield, puzzle.solution.count == 81, cells.count == 81 else { return nil }
        var target = -1
        if let p = preferred, needsHint(p) {
            target = p
        } else {
            var bestCount = Int.max
            for i in 0..<81 where needsHint(i) {
                let c = candidates(at: i).nonzeroBitCount
                if c < bestCount {
                    bestCount = c
                    target = i
                }
            }
        }
        if target < 0 { return nil }
        let d = puzzle.solution[target]
        cells[target].value = d
        cells[target].notes = 0
        cells[target].isHinted = true
        let bit = Board.bit(d)
        let owners = puzzle.cageIndexByCell()
        let affected: [Int] = related(target, owners: owners)
        for q in affected where cells[q].notes & bit != 0 {
            cells[q].notes &= ~bit
        }
        rebaseUndo(removing: bit, fromNotesOf: affected)
        hintsUsed += 1
        return target
    }

    /// Back to the initial state: no user values, notes or hints; counters 0; empty undo.
    public mutating func restart() {
        self = GameState(puzzle: puzzle)
    }

    /// The same state with only the newest `limit` undo entries (the synced copy of a save, sync plan B2).
    /// Cells, counters and the puzzle are unchanged; a `limit` below 0 counts as 0.
    public func keepingNewestUndo(_ limit: Int) -> GameState {
        let keep: Int = max(0, limit)
        if undoStack.count <= keep { return self }
        var copy: GameState = self
        copy.undoStack.removeFirst(copy.undoStack.count - keep)
        return copy
    }

    // MARK: - Test / fixture helpers

    /// Sets the solution digit in the given non-given cells (no undo entries, notes cleared).
    public mutating func fillCorrect(_ indices: [Int]) {
        for i in indices where isIndex(i) && i < puzzle.solution.count && !cells[i].isGiven {
            cells[i].value = puzzle.solution[i]
            cells[i].notes = 0
        }
    }

    /// Replaces the notes of an editable, empty cell (no undo entry). No-op in minefield.
    public mutating func setNotes(_ mask: UInt16, at i: Int) {
        guard puzzle.mode != .minefield, isEditable(i), cells[i].value == 0 else { return }
        cells[i].notes = mask & Board.allDigits
    }

    // MARK: - Minefield

    // Plan §1.4–§1.6, §6.3, D25: a minefield cell's `value` is its mark (0 undecided, 1 mine, 2 safe; open cells are
    // givens with value 2) and `notes` stays 0. Marks are answers, not notes: a wrong mine or safe mark counts as a
    // mistake (D8). Marking a cell safe reveals nothing (K-M1). The rules are the pure functions of `MineRules`; the
    // mutators live in this file because the stored properties are `private(set)`.

    /// The typed minefield view of the puzzle; nil in the sudoku modes or for a puzzle that fails
    /// `MineRules.isValidPuzzle`.
    public var minefieldBoard: MinefieldBoard? {
        guard puzzle.mode == .minefield else { return nil }
        return MinefieldBoard(puzzle: puzzle)
    }

    /// The 81 cells as marks (open cells `.safe`, any value other than 1 or 2 `.unknown`); [] in the sudoku modes.
    public var mineMarks: [MineMark] {
        guard puzzle.mode == .minefield, cells.count == 81 else { return [] }
        return cells.map { (cell: CellState) -> MineMark in MineMark(rawValue: cell.value) ?? MineMark.unknown }
    }

    /// Cells whose mark contradicts the answer (`MineRules.wrongMarks`), ascending; [] in the sudoku modes.
    public var wrongMarks: [Int] {
        guard let board = minefieldBoard, cells.count == 81 else { return [] }
        return MineRules.wrongMarks(mineMarks, board: board)
    }

    /// Mine marks in each of the 27 units (`Board.units` order; reads only the marks); [] in the sudoku modes.
    public var unitMineCounts: [Int] {
        guard puzzle.mode == .minefield, cells.count == 81 else { return [] }
        return MineRules.unitMarkCounts(mineMarks)
    }

    /// Units containing `i` that are resolved after `i` was marked (D35, the minefield sweep): exactly `n` mine
    /// marks and every other cell open or marked safe. Indices into `Board.units`, ascending. Never reads the answer,
    /// so paper mode reveals nothing. [] when `i` is no cell or undecided, and in the sudoku modes.
    public func resolvedUnits(afterMarking i: Int) -> [Int] {
        guard let board = minefieldBoard, cells.count == 81, isIndex(i) else { return [] }
        return MineRules.resolvedUnits(containing: i, marks: mineMarks, n: board.n)
    }

    /// Marks an editable minefield cell (plan §1.4): `.mine` or `.safe` set that mark, or clear it when the cell
    /// already carries it (toggle); `.unknown` clears the mark (as `erase`). One undo entry. A placed mark that
    /// contradicts the answer increments `mistakes` when `countMistake` is true (every time, like `setValue`).
    /// False, with no change, in the sudoku modes, on open or hinted cells, and when nothing changes.
    @discardableResult
    public mutating func setMark(_ mark: MineMark, at i: Int, countMistake: Bool) -> Bool {
        guard puzzle.mode == .minefield, puzzle.solution.count == 81, isEditable(i) else { return false }
        if mark == .unknown {
            return erase(at: i)
        }
        let newValue: UInt8 = cells[i].value == mark.rawValue ? 0 : mark.rawValue
        pushUndo(UndoEntry(changes: [CellChange(index: i, oldValue: cells[i].value, oldNotes: cells[i].notes)]))
        cells[i].value = newValue
        cells[i].notes = 0
        if countMistake && newValue != 0 && newValue != puzzle.solution[i] {
            mistakes += 1
        }
        return true
    }

    /// 「自动标安全」 (D11, K-M5): marks safe every cell of `MineRules.autoSafeCells` (undecided cells of units with
    /// `n` mine marks and of clues whose mine-marked neighbours equal the clue) in ONE undo entry, `primary` first if
    /// it is one of them (so undo selects it), the rest ascending. Reads only the marks; each safe mark placed on a
    /// mine increments `mistakes` when `countMistake` is true (as a manual mark). Not a hint. False, with no undo
    /// entry, when no cell changes, and in the sudoku modes.
    @discardableResult
    public mutating func fillAutoSafe(primary: Int? = nil, countMistake: Bool = true) -> Bool {
        guard let board = minefieldBoard, cells.count == 81 else { return false }
        let targets: MineBits = MineRules.autoSafeCells(mineMarks, spec: board.spec)
        var order: [Int] = []
        if let p = primary, isIndex(p), targets.contains(p), isEditable(p) {
            order.append(p)
        }
        for i in targets.cells where i != primary && isEditable(i) {
            order.append(i)
        }
        if order.isEmpty { return false }
        var changes: [CellChange] = []
        for i in order {
            changes.append(CellChange(index: i, oldValue: cells[i].value, oldNotes: cells[i].notes))
            cells[i].value = MineRules.safeValue
            cells[i].notes = 0
            if countMistake && puzzle.solution[i] != MineRules.safeValue {
                mistakes += 1
            }
        }
        pushUndo(UndoEntry(changes: changes))
        return true
    }

    /// Applies a minefield hint (the 「填入」 of an explain step, plan §1.6): every listed editable cell whose mark is
    /// not yet its answer gets the answer (`solution[i]`: 1 mine, 2 safe) and is flagged hinted. Hints cannot be
    /// undone (`undo` skips hinted cells) and count once per call in `hintsUsed`. Returns the changed cells in the
    /// order given (duplicates and ineligible cells skipped); [] with no change in the sudoku modes or when no cell
    /// needs it.
    @discardableResult
    public mutating func applyMineHint(cells targets: [Int]) -> [Int] {
        guard puzzle.mode == .minefield, puzzle.solution.count == 81, cells.count == 81 else { return [] }
        var changed: [Int] = []
        for i in targets where isEditable(i) && !changed.contains(i) && cells[i].value != puzzle.solution[i] {
            cells[i].value = puzzle.solution[i]
            cells[i].notes = 0
            cells[i].isHinted = true
            changed.append(i)
        }
        if !changed.isEmpty {
            hintsUsed += 1
        }
        return changed
    }

    // MARK: - Private

    private func isIndex(_ i: Int) -> Bool {
        return i >= 0 && i < cells.count
    }

    private func needsHint(_ i: Int) -> Bool {
        return isEditable(i) && cells[i].value != puzzle.solution[i]
    }

    /// Peers of `i` plus (killer) the other cells of its cage, without duplicates.
    private func related(_ i: Int, owners: [Int]) -> [Int] {
        var result = Board.peers[i]
        if owners.count == 81 {
            let k = owners[i]
            if k >= 0 && k < puzzle.cages.count {
                let peerRow = Board.rowOf[i]
                let peerCol = Board.colOf[i]
                let peerBox = Board.boxOf[i]
                for q in puzzle.cages[k].cells where q != i && q >= 0 && q < 81 {
                    let isPeer = Board.rowOf[q] == peerRow || Board.colOf[q] == peerCol || Board.boxOf[q] == peerBox
                    if !isPeer { result.append(q) }
                }
            }
        }
        return result
    }

    /// Clears `bit` from the recorded notes (`oldNotes`) of every undo change of a cell in `indices` (fix-review M4).
    /// Values, cell order and entry count are unchanged.
    private mutating func rebaseUndo(removing bit: UInt16, fromNotesOf indices: [Int]) {
        if undoStack.isEmpty { return }
        var affected = [Bool](repeating: false, count: 81)
        for q in indices where q >= 0 && q < 81 {
            affected[q] = true
        }
        for k in 0..<undoStack.count {
            var changes: [CellChange] = undoStack[k].changes
            var touched = false
            for j in 0..<changes.count {
                let c: CellChange = changes[j]
                guard c.index >= 0, c.index < 81, affected[c.index], c.oldNotes & bit != 0 else { continue }
                changes[j] = CellChange(index: c.index, oldValue: c.oldValue, oldNotes: c.oldNotes & ~bit)
                touched = true
            }
            if touched {
                undoStack[k] = UndoEntry(changes: changes)
            }
        }
    }

    private mutating func pushUndo(_ entry: UndoEntry) {
        undoStack.append(entry)
        if undoStack.count > GameState.undoLimit {
            undoStack.removeFirst(undoStack.count - GameState.undoLimit)
        }
    }
}
