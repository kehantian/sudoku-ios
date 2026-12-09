import XCTest
import SudokuCore

final class GameStateTests: XCTestCase {

    private var classic: Puzzle {
        return SamplePuzzles.classicFixture
    }

    private func emptyCells(_ p: Puzzle) -> [Int] {
        var out: [Int] = []
        for i in 0..<81 where p.givens[i] == 0 { out.append(i) }
        return out
    }

    private func firstGiven(_ p: Puzzle) -> Int {
        for i in 0..<81 where p.givens[i] != 0 { return i }
        return -1
    }

    private func bit(_ d: UInt8) -> UInt16 {
        return UInt16(1) << UInt16(d - 1)
    }

    /// A wrong digit for cell `i` (anything but the solution digit).
    private func wrongDigit(_ p: Puzzle, _ i: Int) -> UInt8 {
        return p.solution[i] == 1 ? 2 : 1
    }

    /// First pair (a, b) of empty cells in the same row, plus an empty cell c that is no peer of a.
    private func rowPairAndStranger(_ p: Puzzle) -> (Int, Int, Int)? {
        let empties = emptyCells(p)
        for a in empties {
            for b in empties where b > a && Board.rowOf[b] == Board.rowOf[a] {
                for c in empties where c != a && c != b && !Board.peers[a].contains(c) {
                    return (a, b, c)
                }
            }
        }
        return nil
    }

    // MARK: - Basics

    func testInitialState() {
        let p = classic
        let s = GameState(puzzle: p)
        XCTAssertEqual(s.cells.count, 81)
        XCTAssertTrue(s.undoStack.isEmpty)
        XCTAssertEqual(s.hintsUsed, 0)
        XCTAssertEqual(s.mistakes, 0)
        XCTAssertFalse(s.isComplete)
        for i in 0..<81 {
            XCTAssertEqual(s.cells[i].value, p.givens[i])
            XCTAssertEqual(s.cells[i].isGiven, p.givens[i] != 0)
            XCTAssertEqual(s.isEditable(i), p.givens[i] == 0)
            XCTAssertFalse(s.isWrong(i))
        }
        XCTAssertFalse(s.isEditable(-1))
        XCTAssertFalse(s.isEditable(81))
        XCTAssertEqual(s.conflictMask(), [Bool](repeating: false, count: 81))
    }

    func testSetValueToggleAndErase() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[0]
        let d = p.solution[e]
        XCTAssertTrue(s.setValue(d, at: e, countMistake: true))
        XCTAssertEqual(s.cells[e].value, d)
        XCTAssertFalse(s.isWrong(e))
        XCTAssertTrue(s.setValue(d, at: e, countMistake: true)) // same digit toggles off
        XCTAssertEqual(s.cells[e].value, 0)
        XCTAssertFalse(s.erase(at: e)) // already empty: no-op
        XCTAssertEqual(s.undoStack.count, 2)
        s.setValue(d, at: e, countMistake: true)
        XCTAssertTrue(s.erase(at: e))
        XCTAssertEqual(s.cells[e].value, 0)
        XCTAssertEqual(s.undoStack.count, 4)
        XCTAssertFalse(s.setValue(0, at: e, countMistake: true))
        XCTAssertFalse(s.setValue(10, at: e, countMistake: true))
        XCTAssertEqual(s.mistakes, 0)
    }

    func testNotesToggleAndOnlyOnEmptyCells() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[0]
        XCTAssertTrue(s.toggleNote(3, at: e))
        XCTAssertTrue(s.toggleNote(5, at: e))
        XCTAssertEqual(s.cells[e].notes, bit(3) | bit(5))
        XCTAssertTrue(s.toggleNote(3, at: e))
        XCTAssertEqual(s.cells[e].notes, bit(5))
        s.setValue(p.solution[e], at: e, countMistake: false)
        XCTAssertEqual(s.cells[e].notes, 0, "placing a digit clears the cell's notes")
        XCTAssertFalse(s.toggleNote(4, at: e), "notes only on empty cells")
        XCTAssertTrue(s.erase(at: e))
        s.setNotes(0xFFFF, at: e)
        XCTAssertEqual(s.cells[e].notes, 0x1FF)
        XCTAssertTrue(s.erase(at: e), "erase clears notes")
        XCTAssertEqual(s.cells[e].notes, 0)
    }

    func testGivenCellsAreImmutable() {
        let p = classic
        var s = GameState(puzzle: p)
        let g = firstGiven(p)
        XCTAssertGreaterThanOrEqual(g, 0)
        let before = s
        XCTAssertFalse(s.setValue(wrongDigit(p, g), at: g, countMistake: true))
        XCTAssertFalse(s.toggleNote(1, at: g))
        XCTAssertFalse(s.erase(at: g))
        s.setNotes(0x1FF, at: g)
        s.fillCorrect([g])
        XCTAssertEqual(s, before)
        XCTAssertNil(s.undo())
    }

    // MARK: - Note clean-up and undo

    func testPlacingRemovesNotesFromPeersAndUndoRestoresInOneStep() throws {
        let p = classic
        var s = GameState(puzzle: p)
        let (a, b, c) = try XCTUnwrap(rowPairAndStranger(p))
        let d: UInt8 = 7
        s.toggleNote(d, at: b)
        s.toggleNote(d, at: c)
        s.toggleNote(2, at: a)
        let undoDepth = s.undoStack.count
        s.setValue(d, at: a, countMistake: false)
        XCTAssertEqual(s.cells[a].value, d)
        XCTAssertEqual(s.cells[a].notes, 0)
        XCTAssertEqual(s.cells[b].notes & bit(d), 0, "peer loses the note")
        XCTAssertEqual(s.cells[c].notes, bit(d), "non-peer keeps the note")
        XCTAssertEqual(s.undoStack.count, undoDepth + 1)
        XCTAssertEqual(s.undoStack.last?.changes.first?.index, a, "primary cell first")

        XCTAssertEqual(s.undo(), a)
        XCTAssertEqual(s.cells[a].value, 0)
        XCTAssertEqual(s.cells[a].notes, bit(2))
        XCTAssertEqual(s.cells[b].notes, bit(d))
        XCTAssertEqual(s.cells[c].notes, bit(d))
        XCTAssertEqual(s.undoStack.count, undoDepth)
    }

    func testUndoSequence() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[3]
        s.setValue(1, at: e, countMistake: false)
        s.setValue(2, at: e, countMistake: false)
        s.erase(at: e)
        XCTAssertEqual(s.undo(), e)
        XCTAssertEqual(s.cells[e].value, 2)
        XCTAssertEqual(s.undo(), e)
        XCTAssertEqual(s.cells[e].value, 1)
        XCTAssertEqual(s.undo(), e)
        XCTAssertEqual(s.cells[e].value, 0)
        XCTAssertNil(s.undo())
    }

    func testUndoDoesNotTouchHintedCell() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[0]
        s.setValue(wrongDigit(p, e), at: e, countMistake: true)
        XCTAssertTrue(s.isWrong(e))
        XCTAssertEqual(s.hint(preferred: e), e)
        XCTAssertEqual(s.cells[e].value, p.solution[e])
        XCTAssertTrue(s.cells[e].isHinted)
        XCTAssertFalse(s.isEditable(e))
        XCTAssertEqual(s.undo(), e)
        XCTAssertEqual(s.cells[e].value, p.solution[e], "undo must not revert a hinted cell")
        XCTAssertTrue(s.cells[e].isHinted)
        XCTAssertEqual(s.mistakes, 1)
    }

    func testUndoStackIsCapped() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[0]
        for n in 0..<600 {
            s.toggleNote(UInt8(n % 9 + 1), at: e)
        }
        XCTAssertEqual(s.undoStack.count, GameState.undoLimit)
        XCTAssertEqual(GameState.undoLimit, 500)
    }

    // MARK: - Hints

    func testHintPrefersSelectedCell() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[5]
        XCTAssertEqual(s.hint(preferred: e), e)
        XCTAssertEqual(s.cells[e].value, p.solution[e])
        XCTAssertEqual(s.hintsUsed, 1)
        XCTAssertTrue(s.undoStack.isEmpty, "hints create no undo entry")
    }

    func testHintRemovesNotesFromPeers() throws {
        let p = classic
        var s = GameState(puzzle: p)
        let (a, b, _) = try XCTUnwrap(rowPairAndStranger(p))
        let d = p.solution[a]
        s.toggleNote(d, at: b)
        XCTAssertEqual(s.hint(preferred: a), a)
        XCTAssertEqual(s.cells[b].notes & bit(d), 0)
    }

    func testHintFallsBackToFewestCandidates() {
        let p = classic
        var s = GameState(puzzle: p)
        let g = firstGiven(p)
        var expected = -1
        var bestCount = Int.max
        for i in 0..<81 where s.isEditable(i) && s.cells[i].value != p.solution[i] {
            let c = s.candidates(at: i).nonzeroBitCount
            if c < bestCount {
                bestCount = c
                expected = i
            }
        }
        XCTAssertEqual(s.hint(preferred: g), expected, "a given cell is not eligible")
        XCTAssertEqual(s.hintsUsed, 1)

        // A cell that is already correct is not eligible either.
        let empties = emptyCells(p)
        var t = GameState(puzzle: p)
        t.fillCorrect(Array(empties.dropLast(2)))
        let x = empties[empties.count - 2]
        let y = empties[empties.count - 1]
        XCTAssertEqual(t.candidates(at: x).nonzeroBitCount, 1)
        XCTAssertEqual(t.candidates(at: y).nonzeroBitCount, 1)
        XCTAssertEqual(t.hint(preferred: empties[0]), x, "lowest index wins ties")
        XCTAssertEqual(t.hint(preferred: nil), y)
        XCTAssertNil(t.hint(preferred: nil))
        XCTAssertEqual(t.hintsUsed, 2)
        XCTAssertTrue(t.isComplete)
    }

    // MARK: - Mistakes, remaining, conflicts

    func testMistakesCounting() {
        let p = classic
        var s = GameState(puzzle: p)
        let empties = emptyCells(p)
        let a = empties[0]
        let b = empties[1]
        s.setValue(wrongDigit(p, a), at: a, countMistake: true)
        XCTAssertEqual(s.mistakes, 1)
        XCTAssertTrue(s.isWrong(a))
        s.setValue(wrongDigit(p, b), at: b, countMistake: false)
        XCTAssertEqual(s.mistakes, 1, "not counted when error highlighting is off")
        s.setValue(p.solution[a], at: a, countMistake: true)
        XCTAssertEqual(s.mistakes, 1, "correct digits are never mistakes")
        _ = s.undo()
        _ = s.undo()
        _ = s.undo()
        XCTAssertEqual(s.mistakes, 1, "undo does not revert the mistake counter")
    }

    func testRemaining() {
        let p = classic
        var s = GameState(puzzle: p)
        for d in UInt8(1)...UInt8(9) {
            var shown = 0
            for v in p.givens where v == d { shown += 1 }
            XCTAssertEqual(s.remaining(of: d), 9 - shown)
        }
        let e = emptyCells(p)[0]
        let d = p.solution[e]
        let before = s.remaining(of: d)
        s.setValue(d, at: e, countMistake: false)
        XCTAssertEqual(s.remaining(of: d), before - 1)
        for i in emptyCells(p) {
            s.erase(at: i)
            s.setValue(1, at: i, countMistake: false)
        }
        XCTAssertEqual(s.remaining(of: 1), 0, "never below zero")
        XCTAssertEqual(s.remaining(of: 0), 0)
        s.fillCorrect(emptyCells(p))
        for d in UInt8(1)...UInt8(9) {
            XCTAssertEqual(s.remaining(of: d), 0)
        }
    }

    func testConflictMaskRowColumnBox() {
        let p = classic
        let empties = emptyCells(p)
        // Row: an empty cell takes the digit of a given in its row.
        var s = GameState(puzzle: p)
        var checked = 0
        for e in empties {
            let r = Board.rowOf[e]
            var givenInRow = -1
            for q in Board.units[r] where p.givens[q] != 0 {
                givenInRow = q
                break
            }
            if givenInRow < 0 { continue }
            s.setValue(p.givens[givenInRow], at: e, countMistake: false)
            let mask = s.conflictMask()
            XCTAssertTrue(mask[e])
            XCTAssertFalse(mask[givenInRow], "given cells are never flagged")
            s.erase(at: e)
            checked += 1
            break
        }
        XCTAssertEqual(checked, 1)

        // Column: two empty cells of one column with the same digit.
        var colPair: [Int] = []
        for e in empties where colPair.isEmpty {
            for f in empties where f > e && Board.colOf[f] == Board.colOf[e] {
                colPair = [e, f]
                break
            }
        }
        XCTAssertEqual(colPair.count, 2)
        if colPair.count == 2 {
            var t = GameState(puzzle: p)
            t.setValue(9, at: colPair[0], countMistake: false)
            t.setValue(9, at: colPair[1], countMistake: false)
            let mask = t.conflictMask()
            XCTAssertTrue(mask[colPair[0]])
            XCTAssertTrue(mask[colPair[1]])
        }

        // Box: two empty cells of one box in different rows and columns.
        var boxPair: [Int] = []
        for e in empties where boxPair.isEmpty {
            for f in empties where f > e && Board.boxOf[f] == Board.boxOf[e] && Board.rowOf[f] != Board.rowOf[e] && Board.colOf[f] != Board.colOf[e] {
                boxPair = [e, f]
                break
            }
        }
        XCTAssertEqual(boxPair.count, 2)
        if boxPair.count == 2 {
            var u = GameState(puzzle: p)
            u.setValue(4, at: boxPair[0], countMistake: false)
            u.setValue(4, at: boxPair[1], countMistake: false)
            let mask = u.conflictMask()
            XCTAssertTrue(mask[boxPair[0]])
            XCTAssertTrue(mask[boxPair[1]])
        }
        XCTAssertEqual(GameState(puzzle: p).conflictMask().filter { $0 }.count, 0)
    }

    func testCandidates() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[0]
        let c = s.candidates(at: e)
        XCTAssertNotEqual(c & bit(p.solution[e]), 0, "the solution digit is always a candidate initially")
        for q in Board.peers[e] where p.givens[q] != 0 {
            XCTAssertEqual(c & bit(p.givens[q]), 0)
        }
        s.fillCorrect(emptyCells(p))
        XCTAssertEqual(s.candidates(at: e), bit(p.solution[e]))
    }

    // MARK: - Killer

    /// Two cells of the same cage that are not row/column/box peers.
    private func cageOnlyPair(_ p: Puzzle) -> (Int, Int)? {
        for cage in p.cages {
            for a in cage.cells {
                for b in cage.cells where b > a && !Board.peers[a].contains(b) {
                    return (a, b)
                }
            }
        }
        return nil
    }

    func testKillerCageConflictsAndNotes() throws {
        let p = SamplePuzzles.killerFixture
        var s = GameState(puzzle: p)
        let (a, b) = try XCTUnwrap(cageOnlyPair(p))
        XCTAssertTrue(s.isEditable(a))
        XCTAssertTrue(s.isEditable(b))

        s.toggleNote(6, at: b)
        s.setValue(6, at: a, countMistake: false)
        XCTAssertEqual(s.cells[b].notes & bit(6), 0, "cage mate loses the note")
        XCTAssertEqual(s.candidates(at: b) & bit(6), 0, "cage digits are not candidates")
        s.setValue(6, at: b, countMistake: false)
        let mask = s.conflictMask()
        XCTAssertTrue(mask[a])
        XCTAssertTrue(mask[b])

        // The same two cells are not in conflict in a classic game.
        let classicCopy = Puzzle(mode: .classic, givens: p.givens, solution: p.solution, cages: [])
        var c = GameState(puzzle: classicCopy)
        c.setValue(6, at: a, countMistake: false)
        c.setValue(6, at: b, countMistake: false)
        XCTAssertFalse(c.conflictMask()[a])
        XCTAssertFalse(c.conflictMask()[b])
    }

    // MARK: - Auto notes (improvement plan A4-1)

    /// Every empty cell gets exactly its candidates, in ONE undo entry; values and counters are untouched; one undo
    /// brings back the notes that were there (the player's own marks included).
    func testFillAllNotesIsOneUndoEntryAndUndoRestores() throws {
        let p = classic
        var s = GameState(puzzle: p)
        let empties = emptyCells(p)
        let a = try XCTUnwrap(empties.first)
        let b = try XCTUnwrap(empties.last)
        s.toggleNote(1, at: a)
        s.toggleNote(2, at: a)
        s.setValue(wrongDigit(p, b), at: b, countMistake: true)
        let before = s
        let depth = s.undoStack.count

        XCTAssertTrue(s.fillAllNotes())
        XCTAssertEqual(s.undoStack.count, depth + 1, "one undo entry")
        for i in 0..<81 {
            XCTAssertEqual(s.cells[i].value, before.cells[i].value, "value of cell \(i)")
            XCTAssertEqual(s.cells[i].isGiven, before.cells[i].isGiven)
            XCTAssertEqual(s.cells[i].isHinted, before.cells[i].isHinted)
            if s.cells[i].value == 0 {
                XCTAssertEqual(s.cells[i].notes, s.candidates(at: i), "notes of cell \(i)")
                XCTAssertNotEqual(s.cells[i].notes, 0, "an empty cell of this board has a candidate")
            } else {
                XCTAssertEqual(s.cells[i].notes, 0, "a cell with a digit gets no notes")
            }
        }
        XCTAssertEqual(s.cells[b].value, wrongDigit(p, b), "a wrong digit stays")
        XCTAssertEqual(s.mistakes, before.mistakes)
        XCTAssertEqual(s.hintsUsed, 0)
        // The wrong digit on the board is used like any other: nothing of the solution is revealed.
        for q in Board.peers[b] where s.cells[q].value == 0 {
            XCTAssertEqual(s.cells[q].notes & bit(wrongDigit(p, b)), 0)
        }
        let entry = try XCTUnwrap(s.undoStack.last)
        XCTAssertEqual(entry.changes.count, empties.count - 1, "every empty cell changed (b holds a digit)")
        XCTAssertEqual(entry.changes.first?.index, a, "index order without a primary cell")

        XCTAssertEqual(s.undo(), a)
        XCTAssertEqual(s, before, "undo restores the notes and the undo stack")
    }

    /// Nothing to change: no undo entry, false. The primary cell comes first when it changes.
    func testFillAllNotesNoChangeAndPrimary() throws {
        let p = classic
        var s = GameState(puzzle: p)
        let empties = emptyCells(p)
        let last = try XCTUnwrap(empties.last)
        XCTAssertTrue(s.fillAllNotes(primary: last))
        XCTAssertEqual(s.undoStack.count, 1)
        XCTAssertEqual(s.undoStack.last?.changes.first?.index, last, "primary cell first")
        XCTAssertEqual(s.undoStack.last?.changes.count, empties.count)
        let filled = s
        XCTAssertFalse(s.fillAllNotes(), "already the candidates")
        XCTAssertFalse(s.fillAllNotes(primary: last))
        XCTAssertEqual(s, filled, "no undo entry, nothing changed")

        // Only the cells whose notes differ are recorded; a given or out-of-range primary cell is ignored.
        s.toggleNote(p.solution[last], at: last)
        XCTAssertTrue(s.fillAllNotes(primary: firstGiven(p)))
        XCTAssertEqual(s.undoStack.last?.changes.map { (c: CellChange) -> Int in c.index }, [last])
        XCTAssertFalse(s.fillAllNotes(primary: 99))
        XCTAssertFalse(s.fillAllNotes(primary: -1))

        // A full board has nothing to fill.
        var full = GameState(puzzle: p)
        full.fillCorrect(empties)
        XCTAssertFalse(full.fillAllNotes())
        XCTAssertTrue(full.undoStack.isEmpty)
    }

    /// Killer: a digit shown in the cage is no candidate of a cage mate that is not a row / column / box peer.
    func testFillAllNotesUsesTheCageRule() throws {
        let p = SamplePuzzles.killerFixture
        var s = GameState(puzzle: p)
        let (a, b) = try XCTUnwrap(cageOnlyPair(p))
        s.setValue(6, at: a, countMistake: false)
        XCTAssertTrue(s.fillAllNotes())
        XCTAssertEqual(s.cells[b].notes & bit(6), 0, "cage digits are not candidates")
        XCTAssertEqual(s.cells[b].notes, s.candidates(at: b))
        XCTAssertEqual(s.cells[a].notes, 0)
    }

    /// A hint after auto notes rebases the big undo entry too (fix-review M4): undo cannot bring the digit back.
    func testHintAfterFillAllNotesThenUndo() throws {
        let p = classic
        var s = GameState(puzzle: p)
        let empties = emptyCells(p)
        let a = try XCTUnwrap(empties.first)
        s.toggleNote(p.solution[a], at: empties[1])
        XCTAssertTrue(s.fillAllNotes())
        let hinted = try XCTUnwrap(s.hint(preferred: a))
        XCTAssertEqual(hinted, a)
        _ = s.undo()
        XCTAssertTrue(s.cells[a].isHinted)
        XCTAssertEqual(s.cells[a].value, p.solution[a], "the hinted cell is untouched by undo")
        for q in Board.peers[a] where s.cells[q].value == 0 {
            XCTAssertEqual(s.cells[q].notes & bit(p.solution[a]), 0, "cell \(q)")
        }
    }

    // MARK: - Completion and restart

    // MARK: - Completed units (improvement plan A1-2)

    /// A state with the solution digits in every cell of `units` except `hole`.
    private func filled(_ p: Puzzle, units: [Int], except hole: [Int]) -> GameState {
        var s = GameState(puzzle: p)
        var list: [Int] = []
        for u in units {
            for q in Board.units[u] where !hole.contains(q) { list.append(q) }
        }
        s.fillCorrect(list)
        return s
    }

    func testCompletedUnitsRow() throws {
        let p = classic
        let e = try XCTUnwrap(emptyCells(p).first)
        let row = Board.rowOf[e]
        var s = filled(p, units: [row], except: [e])
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [], "an empty cell completes nothing")
        XCTAssertTrue(s.setValue(p.solution[e], at: e, countMistake: true))
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [row])
        // Every cell of the finished row reports it; a cell outside does not.
        for q in Board.units[row] {
            XCTAssertTrue(s.completedUnits(afterPlacing: q).contains(row))
        }
        XCTAssertEqual(s.completedUnits(afterPlacing: -1), [])
        XCTAssertEqual(s.completedUnits(afterPlacing: 81), [])
        // Erased again: nothing.
        XCTAssertTrue(s.erase(at: e))
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [])
    }

    func testCompletedUnitsColumn() throws {
        let p = classic
        let e = try XCTUnwrap(emptyCells(p).first)
        let column = 9 + Board.colOf[e]
        var s = filled(p, units: [column], except: [e])
        XCTAssertTrue(s.setValue(p.solution[e], at: e, countMistake: true))
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [column])
    }

    func testCompletedUnitsBox() throws {
        let p = classic
        let e = try XCTUnwrap(emptyCells(p).first)
        let box = 18 + Board.boxOf[e]
        var s = filled(p, units: [box], except: [e])
        XCTAssertTrue(s.setValue(p.solution[e], at: e, countMistake: true))
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [box])
    }

    func testCompletedUnitsSeveralAtOnce() throws {
        let p = classic
        let e = try XCTUnwrap(emptyCells(p).first)
        let row = Board.rowOf[e]
        let column = 9 + Board.colOf[e]
        let box = 18 + Board.boxOf[e]
        var s = filled(p, units: [row, box], except: [e])
        XCTAssertTrue(s.setValue(p.solution[e], at: e, countMistake: true))
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [row, box], "ascending: row, then box")
        var all = filled(p, units: [row, column, box], except: [e])
        XCTAssertTrue(all.setValue(p.solution[e], at: e, countMistake: true))
        XCTAssertEqual(all.completedUnits(afterPlacing: e), [row, column, box])
    }

    /// A full unit with a repeated digit is not complete.
    func testCompletedUnitsDuplicates() throws {
        let p = classic
        let e = try XCTUnwrap(emptyCells(p).first)
        let row = Board.rowOf[e]
        var other = -1
        for q in Board.units[row] where q != e {
            other = q
            break
        }
        XCTAssertGreaterThanOrEqual(other, 0)
        var s = filled(p, units: [row], except: [e])
        // The digit of another cell of the row: the row is full, with one digit twice and one missing.
        XCTAssertTrue(s.setValue(p.solution[other], at: e, countMistake: true))
        for q in Board.units[row] {
            XCTAssertNotEqual(s.cells[q].value, 0)
        }
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [])
        // Replaced by the missing digit: complete.
        XCTAssertTrue(s.setValue(p.solution[e], at: e, countMistake: true))
        XCTAssertEqual(s.completedUnits(afterPlacing: e), [row])
    }

    /// Paper mode: the rule is "nine distinct digits", not the solution. Two cells of a row with their solution
    /// digits swapped are both wrong, and the row still counts, exactly as it would with the right digits.
    func testCompletedUnitsDoesNotReadTheSolution() throws {
        let p = classic
        let (a, b, _) = try XCTUnwrap(rowPairAndStranger(p))
        let row = Board.rowOf[a]
        var s = filled(p, units: [row], except: [a, b])
        XCTAssertTrue(s.setValue(p.solution[b], at: a, countMistake: true))
        XCTAssertEqual(s.completedUnits(afterPlacing: a), [], "one cell of the row is still empty")
        XCTAssertTrue(s.setValue(p.solution[a], at: b, countMistake: true))
        XCTAssertTrue(s.isWrong(a))
        XCTAssertTrue(s.isWrong(b))
        XCTAssertEqual(s.mistakes, 2)
        XCTAssertEqual(s.completedUnits(afterPlacing: b), [row])
        XCTAssertEqual(s.completedUnits(afterPlacing: a), [row])
        // The same answer for the correct row.
        var right = filled(p, units: [row], except: [a])
        XCTAssertTrue(right.setValue(p.solution[a], at: a, countMistake: true))
        XCTAssertEqual(right.completedUnits(afterPlacing: a), [row])
    }

    func testCompleteAfterFillCorrect() {
        let p = classic
        var s = GameState(puzzle: p)
        s.fillCorrect(Array(0..<81))
        XCTAssertTrue(s.isComplete)
        XCTAssertTrue(s.undoStack.isEmpty)
        XCTAssertEqual(s.conflictMask().filter { $0 }.count, 0)

        let k = SamplePuzzles.killerFixture
        var ks = GameState(puzzle: k)
        XCTAssertFalse(ks.isComplete)
        ks.fillCorrect(Array(0..<81))
        XCTAssertTrue(ks.isComplete)
    }

    func testCompletionViaSetValueAndHint() {
        let p = classic
        var s = GameState(puzzle: p)
        let empties = emptyCells(p)
        s.fillCorrect(Array(empties.dropLast(2)))
        let x = empties[empties.count - 2]
        let y = empties[empties.count - 1]
        s.setValue(p.solution[x], at: x, countMistake: true)
        XCTAssertFalse(s.isComplete)
        XCTAssertEqual(s.hint(preferred: nil), y)
        XCTAssertTrue(s.isComplete)
    }

    func testRestart() {
        let p = classic
        var s = GameState(puzzle: p)
        let e = emptyCells(p)[0]
        s.setValue(wrongDigit(p, e), at: e, countMistake: true)
        s.toggleNote(1, at: emptyCells(p)[1])
        _ = s.hint(preferred: emptyCells(p)[2])
        s.restart()
        XCTAssertEqual(s, GameState(puzzle: p))
        XCTAssertEqual(s.mistakes, 0)
        XCTAssertEqual(s.hintsUsed, 0)
    }

    func testIsFull() {
        let p = classic
        var s = GameState(puzzle: p)
        XCTAssertFalse(s.isFull)
        let empties = emptyCells(p)
        // Every empty cell gets a wrong digit: full, but not complete.
        for i in empties {
            s.setValue(wrongDigit(p, i), at: i, countMistake: false)
        }
        XCTAssertTrue(s.isFull)
        XCTAssertFalse(s.isComplete)
        s.erase(at: empties[0])
        XCTAssertFalse(s.isFull)
        s.fillCorrect(empties)
        XCTAssertTrue(s.isFull)
        XCTAssertTrue(s.isComplete)

        // Notes do not count as digits.
        var n = GameState(puzzle: p)
        n.fillCorrect(Array(empties.dropFirst()))
        n.setNotes(0b111, at: empties[0])
        XCTAssertFalse(n.isFull)
    }

    // MARK: - Fix-review M4: a permanent hint rebases the undo stack

    /// Cells (b, c, x) for hint target `a`: b related to a, c an empty peer of b (c != a), x an empty peer of c that is
    /// not related to a. `related` gives the cells a hint on `a` clears notes in (peers, plus cage mates in killer).
    private func hintRebaseCells(_ p: Puzzle, a: Int, b: Int) -> (c: Int, x: Int)? {
        let empties = emptyCells(p)
        let relatedToA: Set<Int> = relatedCells(p, a)
        for c in empties where c != a && c != b && Board.peers[b].contains(c) {
            for x in empties where x != a && x != b && x != c && Board.peers[c].contains(x) && !relatedToA.contains(x) {
                return (c, x)
            }
        }
        return nil
    }

    /// Row, column and box peers of `i`, plus its cage mates in killer.
    private func relatedCells(_ p: Puzzle, _ i: Int) -> Set<Int> {
        var result = Set<Int>(Board.peers[i])
        for cage in p.cages where cage.cells.contains(i) {
            for q in cage.cells where q != i {
                result.insert(q)
            }
        }
        return result
    }

    /// Note d (and e) in B, d entered in C (clears B's d), hint on A whose solution is d, undo C: B gets back e but not
    /// d. A cell X that is not related to A gets its d back as before (only the hint's own cells are rebased).
    private func checkHintRebasesUndo(_ p: Puzzle, a: Int, b: Int, label: String) throws {
        let (c, x) = try XCTUnwrap(hintRebaseCells(p, a: a, b: b), label + ": no cells for the scenario")
        var s = GameState(puzzle: p)
        let d: UInt8 = p.solution[a]
        let e: UInt8 = d == 9 ? 1 : d + 1
        XCTAssertTrue(s.toggleNote(d, at: b))
        XCTAssertTrue(s.toggleNote(e, at: b))
        XCTAssertTrue(s.toggleNote(d, at: x))
        XCTAssertTrue(s.setValue(d, at: c, countMistake: false))
        XCTAssertEqual(s.cells[b].notes, bit(e), label + ": entering d in C clears B's d")
        XCTAssertEqual(s.cells[x].notes, 0, label + ": entering d in C clears X's d")
        XCTAssertEqual(s.hint(preferred: a), a)
        XCTAssertEqual(s.cells[a].value, d)
        XCTAssertEqual(s.undo(), c)
        XCTAssertEqual(s.cells[c].value, 0, label + ": C's entry is undone")
        XCTAssertEqual(s.cells[b].notes, bit(e), label + ": undo must not restore B's note d (impossible after the hint)")
        XCTAssertEqual(s.cells[x].notes, bit(d), label + ": X is not related to the hint, its note d comes back")
        XCTAssertEqual(s.cells[a].value, d, label + ": the hint stays")
        XCTAssertTrue(s.cells[a].isHinted)
        // The rest of the stack is untouched: the three note toggles undo as recorded (B's d is gone already).
        XCTAssertEqual(s.undo(), x)
        XCTAssertEqual(s.cells[x].notes, 0)
        XCTAssertEqual(s.undo(), b)
        XCTAssertEqual(s.cells[b].notes, 0, label + ": undoing e on B leaves no d behind")
        XCTAssertEqual(s.undo(), b)
        XCTAssertEqual(s.cells[b].notes, 0)
        XCTAssertNil(s.undo())
    }

    /// Fix-review M4 (classic, row peer): before the fix `undo()` restored B's pencil mark d from the snapshot taken
    /// before the permanent hint on A, so B showed a note that the hinted digit makes impossible.
    func testHintRebasesUndoSnapshotsClassic() throws {
        let p = classic
        let (a, b, _) = try XCTUnwrap(rowPairAndStranger(p))
        try checkHintRebasesUndo(p, a: a, b: b, label: "classic")
    }

    /// Fix-review M4 (killer, cage-only peer): B shares only A's cage (no row, column or box), the hint still clears
    /// its note d, and undo must not bring the note back (fails without the rebase).
    func testHintRebasesUndoSnapshotsKillerCageOnlyPeer() throws {
        let p = SamplePuzzles.killerFixture
        var pair: (Int, Int)? = nil
        for cage in p.cages where pair == nil {
            for a in cage.cells where pair == nil && p.givens[a] == 0 {
                for b in cage.cells where b != a && p.givens[b] == 0 && !Board.peers[a].contains(b) {
                    pair = (a, b)
                    break
                }
            }
        }
        let (a, b) = try XCTUnwrap(pair, "killerFixture has no cage-only pair")
        XCTAssertFalse(Board.peers[a].contains(b))
        try checkHintRebasesUndo(p, a: a, b: b, label: "killer cage-only")
    }
}
