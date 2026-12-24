import XCTest
import Foundation
import SudokuCore

/// Minefield counter, spec and board model, and answer/mark rules (plan §7.1 `MineSolverTests`, slice M2).
/// Correctness tests run by default with fixed seeds. The `[perf]` test prints timings; it runs a small size by
/// default and the full size with MINEFIELD_EXPERIMENTS=1.
final class MineSolverTests: XCTestCase {

    static var fullRun: Bool {
        return ProcessInfo.processInfo.environment["MINEFIELD_EXPERIMENTS"] == "1"
    }

    // MARK: - Fixtures

    /// Unique N=1 puzzle with 7 clues (found by a greedy dig; uniqueness pinned by both counters below).
    static let uniqueN1 = """
        ...*.....
        1.....*..
        *.0...2.0
        .....*...
        ..*...1..
        ........*
        ..0.*....
        .......*.
        .*.0.....
        """

    /// Unique N=2 puzzle with 13 clues.
    static let uniqueN2 = """
        .....*22*
        ....*3*..
        **.1.4..0
        ...2.**..
        ..**.....
        ..*..1.*1
        .*.2*....
        *..2...*2
        ..1*....*
        """

    /// Unique N=3 puzzle with 17 clues.
    static let uniqueN3 = """
        .*....**2
        *3..3*..*
        .*.*4*3..
        12*.*..*.
        ...**.23*
        *4*4..*2.
        **.4*....
        ..**.333*
        0....***.
        """

    /// Each fixture with its lowest open cell closed again, and the exact solution count of that weaker puzzle
    /// (counted by the prototype of both counters while writing the test; both Swift counters re-count it here).
    static let weakened: [(picture: String, n: Int, count: Int)] = [
        (uniqueN1, 1, 2),
        (uniqueN2, 2, 19),
        (uniqueN3, 3, 2),
    ]

    static func fixture(_ picture: String, n: Int, file: StaticString = #filePath, line: UInt = #line)
        -> MinefieldBoard {
        let parsed = MineTestInstances.board(picture, n: n)
        XCTAssertTrue(MineRules.isValidBoard(parsed.board), "fixture is a valid board", file: file, line: line)
        XCTAssertEqual(parsed.board.clues, parsed.picturedClues, "pictured clues match the mines", file: file,
                       line: line)
        return parsed.board
    }

    /// `board` with its lowest open cell closed.
    static func weaken(_ board: MinefieldBoard) -> MinefieldBoard {
        guard let first = board.open.first else { return board }
        return MinefieldBoard(n: board.n, mines: board.mines, open: board.open.removing(first))
    }

    // MARK: - Model and rules

    func testSpecAndBoardModel() {
        let board = MineSolverTests.fixture(MineSolverTests.uniqueN1, n: 1)
        XCTAssertEqual(board.open.count, 7)
        XCTAssertEqual(board.mines.count, 9)
        XCTAssertEqual(board.safes, board.mines.complement)
        let spec = board.spec
        XCTAssertEqual(spec.n, 1)
        XCTAssertEqual(spec.open, board.open)
        XCTAssertEqual(spec.clues, board.clues)
        XCTAssertEqual(spec.openCells, board.open.cells)
        XCTAssertEqual(spec, MineSpec(n: 1, mines: board.mines, open: board.open))
        XCTAssertTrue(MineRules.isValidSpec(spec))
        for i in 0..<81 {
            if board.open.contains(i) {
                XCTAssertEqual(Int(board.clues[i]), MineRules.clue(at: i, mines: board.mines))
            } else {
                XCTAssertEqual(board.clues[i], -1)
            }
        }
        // Clues of closed cells are normalised to -1.
        let raw = MineSpec(n: 1, open: board.open, clues: MineRules.clues(board.mines))
        XCTAssertEqual(raw, spec)
        // The answer as marks.
        let answer = board.answer
        XCTAssertEqual(answer.count, 81)
        XCTAssertEqual(MineRules.cells(answer, marked: .mine), board.mines)
        XCTAssertEqual(MineRules.cells(answer, marked: .safe), board.safes)
        XCTAssertEqual(MineMark.unknown.rawValue, 0)
        XCTAssertEqual(MineMark.mine.rawValue, 1)
        XCTAssertEqual(MineMark.safe.rawValue, 2)
    }

    func testSpecValidation() {
        let board = MineSolverTests.fixture(MineSolverTests.uniqueN2, n: 2)
        XCTAssertTrue(MineRules.isValidSpec(board.spec))
        XCTAssertTrue(MineRules.isValidSpec(MineSpec(n: 3, open: .empty, clues: Array(repeating: -1, count: 81))))
        // n out of range.
        XCTAssertFalse(MineRules.isValidSpec(MineSpec(n: 0, open: .empty, clues: Array(repeating: -1, count: 81))))
        XCTAssertFalse(MineRules.isValidSpec(MineSpec(n: 9, open: .empty, clues: Array(repeating: -1, count: 81))))
        // A corner clue above its 3 neighbours, a negative clue on an open cell.
        var clues: [Int8] = Array(repeating: -1, count: 81)
        clues[0] = 4
        XCTAssertFalse(MineRules.isValidSpec(MineSpec(n: 2, open: MineBits(cells: [0]), clues: clues)))
        clues[0] = 3
        XCTAssertTrue(MineRules.isValidSpec(MineSpec(n: 2, open: MineBits(cells: [0]), clues: clues)))
        clues[0] = -1
        XCTAssertFalse(MineRules.isValidSpec(MineSpec(n: 2, open: MineBits(cells: [0]), clues: clues)))
        // Too many open cells for n: 81 - 9n safe cells at most.
        let allOpen = MineSpec(n: 1, open: .all, clues: Array(repeating: 0, count: 81))
        XCTAssertFalse(MineRules.isValidSpec(allOpen))
    }

    func testBoardValidation() {
        let board = MineSolverTests.fixture(MineSolverTests.uniqueN3, n: 3)
        XCTAssertTrue(MineRules.isValidBoard(board))
        // An open mine.
        let mine = board.mines.first!
        XCTAssertFalse(MineRules.isValidBoard(MinefieldBoard(n: 3, mines: board.mines, open: board.open.inserting(mine))))
        // Wrong n, broken layout.
        XCTAssertFalse(MineRules.isValidBoard(MinefieldBoard(n: 2, mines: board.mines, open: board.open)))
        XCTAssertFalse(MineRules.isValidBoard(MinefieldBoard(n: 3, mines: board.mines.removing(mine), open: board.open)))
    }

    func testIsSolution() {
        for (picture, n) in [(MineSolverTests.uniqueN1, 1), (MineSolverTests.uniqueN2, 2), (MineSolverTests.uniqueN3, 3)] {
            let board = MineSolverTests.fixture(picture, n: n)
            let spec = board.spec
            XCTAssertTrue(MineRules.isSolution(board.mines, of: spec))
            // A valid layout that differs from the answer breaks some clue (the puzzle is unique) or the open set.
            var rng = SplitMix64(seed: 0x5017 + UInt64(n))
            for _ in 0..<50 {
                let other = MineLayoutSampler.sample(n: n, using: &rng)
                if other == board.mines { continue }
                XCTAssertFalse(MineRules.isSolution(other, of: spec))
            }
            // Not a layout at all.
            XCTAssertFalse(MineRules.isSolution(board.mines.removing(board.mines.first!), of: spec))
            XCTAssertFalse(MineRules.isSolution(.empty, of: spec))
        }
        // Without clues every valid layout solves the empty spec; an open mine does not.
        let layout = MineLayoutSampler.sample(n: 2, seed: 77)
        let empty = MineSpec(n: 2, open: .empty, clues: Array(repeating: -1, count: 81))
        XCTAssertTrue(MineRules.isSolution(layout, of: empty))
        let openMine = MineSpec(n: 2, open: MineBits(cells: [layout.first!]), clues: Array(repeating: 0, count: 81))
        XCTAssertFalse(MineRules.isSolution(layout, of: openMine))
    }

    func testMarksAgainstRulesAndAnswer() {
        let board = MineSolverTests.fixture(MineSolverTests.uniqueN2, n: 2)
        let spec = board.spec
        var marks: [MineMark] = Array(repeating: .unknown, count: 81)
        XCTAssertTrue(MineRules.isConsistent(marks, with: spec))
        XCTAssertEqual(MineRules.wrongMarks(marks, board: board), [])
        XCTAssertFalse(MineRules.isComplete(marks, board: board))
        XCTAssertEqual(MineRules.unitMarkCounts(marks), Array(repeating: 0, count: 27))

        // The answer is consistent, complete and has no wrong mark; so are the mines alone (safe marks optional).
        XCTAssertTrue(MineRules.isConsistent(board.answer, with: spec))
        XCTAssertTrue(MineRules.isComplete(board.answer, board: board))
        XCTAssertEqual(MineRules.wrongMarks(board.answer, board: board), [])
        XCTAssertEqual(MineRules.unitMarkCounts(board.answer), Array(repeating: 2, count: 27))
        for i in board.mines.cells { marks[i] = .mine }
        XCTAssertTrue(MineRules.isComplete(marks, board: board))
        XCTAssertTrue(MineRules.isConsistent(marks, with: spec))

        // One wrong safe mark on a mine: not complete, one wrong mark.
        let mine = board.mines.cells[3]
        marks[mine] = .safe
        XCTAssertFalse(MineRules.isComplete(marks, board: board))
        XCTAssertEqual(MineRules.wrongMarks(marks, board: board), [mine])

        // A wrong mine mark on a closed safe cell.
        var wrong: [MineMark] = Array(repeating: .unknown, count: 81)
        let closedSafe = board.safes.subtracting(board.open).first!
        wrong[closedSafe] = .mine
        XCTAssertEqual(MineRules.wrongMarks(wrong, board: board), [closedSafe])
        // Marks on open cells are never reported as wrong, but a mine mark there breaks the rules.
        let openCell = board.open.first!
        wrong[openCell] = .mine
        XCTAssertEqual(MineRules.wrongMarks(wrong, board: board), [closedSafe])
        XCTAssertFalse(MineRules.isConsistent(wrong, with: spec))

        // Rule checks need no answer: three mine marks in row 0 break (U) for n = 2.
        var crowded: [MineMark] = Array(repeating: .unknown, count: 81)
        for c in [0, 1, 2] { crowded[c] = .mine }
        let noClues = MineSpec(n: 2, open: .empty, clues: Array(repeating: -1, count: 81))
        XCTAssertFalse(MineRules.isConsistent(crowded, with: noClues))
        XCTAssertEqual(MineRules.unitMarkCounts(crowded)[0], 3)
        crowded[2] = .unknown
        XCTAssertTrue(MineRules.isConsistent(crowded, with: noClues))
        // Eight safe marks in row 0 leave room for only 1 < n mines.
        var sparse: [MineMark] = Array(repeating: .unknown, count: 81)
        for c in 0..<8 { sparse[c] = .safe }
        XCTAssertFalse(MineRules.isConsistent(sparse, with: noClues))
        sparse[7] = .unknown
        XCTAssertTrue(MineRules.isConsistent(sparse, with: noClues))

        // Clue checks: a 0 clue with a mine-marked neighbour; a 3 in the corner with a safe-marked neighbour.
        var zero: [Int8] = Array(repeating: -1, count: 81)
        zero[40] = 0
        let zeroSpec = MineSpec(n: 2, open: MineBits(cells: [40]), clues: zero)
        var near: [MineMark] = Array(repeating: .unknown, count: 81)
        near[30] = .mine
        XCTAssertFalse(MineRules.isConsistent(near, with: zeroSpec))
        near[30] = .safe
        XCTAssertTrue(MineRules.isConsistent(near, with: zeroSpec))
        var three: [Int8] = Array(repeating: -1, count: 81)
        three[0] = 3
        let cornerSpec = MineSpec(n: 2, open: MineBits(cells: [0]), clues: three)
        var corner: [MineMark] = Array(repeating: .unknown, count: 81)
        XCTAssertTrue(MineRules.isConsistent(corner, with: cornerSpec))
        corner[10] = .safe
        XCTAssertFalse(MineRules.isConsistent(corner, with: cornerSpec))
    }

    // MARK: - Known puzzles

    func testKnownUniquePuzzles() {
        for (picture, n) in [(MineSolverTests.uniqueN1, 1), (MineSolverTests.uniqueN2, 2), (MineSolverTests.uniqueN3, 3)] {
            let board = MineSolverTests.fixture(picture, n: n)
            let result = MineSolver.count(board.spec)
            XCTAssertEqual(result.count, 1, "n=\(n) unique")
            XCTAssertFalse(result.capped)
            XCTAssertEqual(result.first, board.mines, "n=\(n) the solution is the answer")
            XCTAssertGreaterThan(result.nodes, 0)
            let preferred = MineSolver.count(board.spec, prefer: board.mines)
            XCTAssertEqual(preferred.count, 1)
            XCTAssertEqual(preferred.first, board.mines)
            // Exhaustive count agrees.
            let exact = MineSolver.count(board.spec, limit: 1_000)
            XCTAssertEqual(exact.count, 1)
        }
        let n1 = MineSolverTests.fixture(MineSolverTests.uniqueN1, n: 1)
        XCTAssertEqual(MineN1Layouts.matching(n1.spec).map(MineN1Layouts.mines), [n1.mines])
        let n2 = MineSolverTests.fixture(MineSolverTests.uniqueN2, n: 2)
        let brute2 = BruteMineCounter(spec: n2.spec).count(limit: 1_000)
        XCTAssertEqual(brute2.count, 1)
        XCTAssertFalse(brute2.capped)
        #if !os(iOS)
        // Prototype: about 0.6M brute nodes.
        let n3 = MineSolverTests.fixture(MineSolverTests.uniqueN3, n: 3)
        let brute3 = BruteMineCounter(spec: n3.spec).count(limit: 1_000, nodeCap: 50_000_000)
        XCTAssertEqual(brute3.count, 1)
        XCTAssertFalse(brute3.capped)
        #endif
    }

    func testKnownNonUniquePuzzles() {
        for entry in MineSolverTests.weakened {
            let board = MineSolverTests.weaken(MineSolverTests.fixture(entry.picture, n: entry.n))
            let two = MineSolver.count(board.spec)
            XCTAssertEqual(two.count, 2, "n=\(entry.n) not unique")
            XCTAssertFalse(two.capped)
            XCTAssertTrue(MineRules.isSolution(two.first!, of: board.spec))
            let preferred = MineSolver.count(board.spec, prefer: board.mines)
            XCTAssertEqual(preferred.count, 2)
            XCTAssertNotEqual(preferred.first, board.mines, "the branch away from the known answer is tried first")
            let exact = MineSolver.count(board.spec, limit: 1_000)
            XCTAssertEqual(exact.count, entry.count, "n=\(entry.n) exact count")
            XCTAssertFalse(exact.capped)
            if entry.n == 1 {
                XCTAssertEqual(MineN1Layouts.matching(board.spec).count, entry.count)
            } else if entry.n == 2 {
                XCTAssertEqual(BruteMineCounter(spec: board.spec).count(limit: 1_000).count, entry.count)
            }
        }
    }

    func testFullyOpenAndEmptySpecs() {
        // All safe cells open: the closed cells are exactly the mines.
        for n in 1...4 {
            let mines = MineLayoutSampler.sample(n: n, seed: 0xF0 + UInt64(n))
            let spec = MineSpec(n: n, mines: mines, open: mines.complement)
            let result = MineSolver.count(spec)
            XCTAssertEqual(result.count, 1)
            XCTAssertEqual(result.first, mines)
            XCTAssertEqual(result.nodes, 1, "n=\(n) solved by propagation alone")
        }
        // No clue at all: many solutions; limit 2 stops at 2.
        for n in 1...3 {
            let empty = MineSpec(n: n, open: .empty, clues: Array(repeating: -1, count: 81))
            let result = MineSolver.count(empty)
            XCTAssertEqual(result.count, 2)
            XCTAssertFalse(result.capped)
            XCTAssertTrue(MineRules.isValidLayout(result.first!, n: n))
        }
        #if !os(iOS)
        // Without clues the counter enumerates every N=1 layout exactly once.
        let emptyN1 = MineSpec(n: 1, open: .empty, clues: Array(repeating: -1, count: 81))
        let all = MineSolver.count(emptyN1, limit: Int.max)
        XCTAssertEqual(all.count, MineLayoutSampler.count(n: 1))
        XCTAssertEqual(all.count, 46_656)
        XCTAssertFalse(all.capped)
        XCTAssertEqual(MineN1Layouts.all.count, 46_656)
        #endif
    }

    func testContradictionsGiveZero() {
        let board = MineSolverTests.fixture(MineSolverTests.uniqueN2, n: 2)
        // A known mine on an open cell.
        var known: [MineMark] = Array(repeating: .unknown, count: 81)
        known[board.open.first!] = .mine
        let onOpen = MineSolver.count(board.spec, known: known)
        XCTAssertEqual(onOpen.count, 0)
        XCTAssertNil(onOpen.first)
        XCTAssertFalse(onOpen.capped)
        // A wrong known mark: a safe mark on a mine of the unique answer.
        known = Array(repeating: .unknown, count: 81)
        known[board.mines.first!] = .safe
        XCTAssertEqual(MineSolver.count(board.spec, known: known).count, 0)
        // Correct known marks keep the unique answer.
        XCTAssertEqual(MineSolver.count(board.spec, known: board.answer).count, 1)
        XCTAssertEqual(MineSolver.count(board.spec, known: board.answer).nodes, 1)
        // Too many known mines in one row.
        known = Array(repeating: .unknown, count: 81)
        for c in [0, 1, 2] { known[c] = .mine }
        let empty = MineSpec(n: 2, open: .empty, clues: Array(repeating: -1, count: 81))
        XCTAssertEqual(MineSolver.count(empty, known: known).count, 0)
        // A clue larger than its neighbourhood, a clue larger than possible for n = 1 (max 3).
        var big: [Int8] = Array(repeating: -1, count: 81)
        big[0] = 4
        XCTAssertEqual(MineSolver.count(MineSpec(n: 2, open: MineBits(cells: [0]), clues: big)).count, 0)
        big[0] = -1
        big[40] = 4
        XCTAssertEqual(MineSolver.count(MineSpec(n: 1, open: MineBits(cells: [40]), clues: big)).count, 0)
        XCTAssertEqual(BruteMineCounter(spec: MineSpec(n: 1, open: MineBits(cells: [40]), clues: big))
            .count(limit: 2).count, 0)
    }

    func testNodeCapAndDeterminism() {
        let empty = MineSpec(n: 2, open: .empty, clues: Array(repeating: -1, count: 81))
        let capped = MineSolver.count(empty, limit: 1_000, nodeCap: 5)
        XCTAssertTrue(capped.capped)
        XCTAssertEqual(capped.nodes, 5)
        XCTAssertLessThan(capped.count, 1_000)
        let none = MineSolver.count(empty, nodeCap: 0)
        XCTAssertTrue(none.capped)
        XCTAssertEqual(none.nodes, 0)
        XCTAssertEqual(none.count, 0)
        // A search that fits under the cap is not capped, and the cap never changes its result.
        let board = MineSolverTests.fixture(MineSolverTests.uniqueN3, n: 3)
        let free = MineSolver.count(board.spec)
        let bounded = MineSolver.count(board.spec, nodeCap: free.nodes)
        XCTAssertEqual(bounded, free)
        XCTAssertFalse(bounded.capped)
        if free.nodes > 1 {
            XCTAssertTrue(MineSolver.count(board.spec, nodeCap: free.nodes - 1).capped)
        }
        // Same input, same result (nodes included).
        for seed in 0..<20 {
            let inst = MineTestInstances.random(n: 3, seed: 0xDE7 + UInt64(seed), openPercent: 30, knownPercent: 0)
            let a = MineSolver.count(inst.spec, limit: 5, prefer: inst.mines)
            let b = MineSolver.count(inst.spec, limit: 5, prefer: inst.mines)
            XCTAssertEqual(a, b)
        }
    }

    // MARK: - Cross-checks

    /// N=1: the counter against direct filtering of all 46,656 layouts (plan §7.1: 300 random open sets of every size).
    func testN1AgainstExhaustiveLayouts() {
        #if os(iOS)
        let instances = 30
        #else
        let instances = 300
        #endif
        var unique = 0
        var several = 0
        for index in 0..<instances {
            let inst = MineTestInstances.n1(seed: 0x4E31_0000 + UInt64(index), index: index)
            let known: [MineMark]? = index % 3 == 2 ? inst.known : nil
            let matches = MineN1Layouts.matching(inst.spec, known: known)
            XCTAssertTrue(matches.contains(MineN1Layouts.columns(inst.mines)), "the generating layout matches")
            let two = MineSolver.count(inst.spec, known: known)
            XCTAssertFalse(two.capped)
            XCTAssertEqual(two.count, min(matches.count, 2), "instance \(index)")
            if let first = two.first {
                XCTAssertTrue(matches.map(MineN1Layouts.mines).contains(first), "instance \(index) first solution")
            }
            let preferred = MineSolver.count(inst.spec, known: known, prefer: inst.mines)
            XCTAssertEqual(preferred.count, two.count, "prefer never changes the count")
            if matches.count == 1 {
                unique += 1
                XCTAssertEqual(two.first, inst.mines)
            } else {
                several += 1
            }
            if matches.count <= 300 {
                let exact = MineSolver.count(inst.spec, known: known, limit: 1_000)
                XCTAssertEqual(exact.count, matches.count, "instance \(index) exact count")
            }
        }
        // The sample covers both outcomes.
        XCTAssertGreaterThan(unique, 0)
        XCTAssertGreaterThan(several, 0)
    }

    /// N=2 and N=3: the counter against `BruteMineCounter` on reduced instances (many open cells and/or known marks
    /// so the brute force stays fast), at limit 2 and at limit 50.
    func testN2N3AgainstBruteCounter() {
        let settings: [(n: Int, open: Int, known: Int)] = [
            (2, 50, 0), (2, 40, 20), (2, 30, 30), (2, 25, 10), (2, 20, 0),
            (3, 50, 0), (3, 40, 20), (3, 30, 40), (3, 25, 15), (3, 30, 0),
        ]
        #if os(iOS)
        let seedsPerSetting = 1
        #else
        let seedsPerSetting = 10
        #endif
        var outcomes: [Int] = Array(repeating: 0, count: 3)   // unique, 2...49, >= 50
        for (s, setting) in settings.enumerated() {
            for k in 0..<seedsPerSetting {
                let seed = 0xB4_0000 + UInt64(s * 100 + k)
                let inst = MineTestInstances.random(n: setting.n, seed: seed, openPercent: setting.open,
                                                    knownPercent: setting.known)
                let brute = BruteMineCounter(spec: inst.spec, known: inst.known)
                let bruteResult = brute.count(limit: 50, nodeCap: 20_000_000)
                XCTAssertFalse(bruteResult.capped, "seed \(seed): brute force within its cap")
                let exact = MineSolver.count(inst.spec, known: inst.known, limit: 50)
                XCTAssertFalse(exact.capped)
                XCTAssertEqual(exact.count, bruteResult.count, "seed \(seed) n=\(setting.n) count up to 50")
                let two = MineSolver.count(inst.spec, known: inst.known, prefer: inst.mines)
                XCTAssertEqual(two.count, min(bruteResult.count, 2), "seed \(seed) limit 2")
                XCTAssertGreaterThanOrEqual(bruteResult.count, 1, "the generating layout is a solution")
                if let first = exact.first {
                    XCTAssertTrue(MineRules.isSolution(first, of: inst.spec))
                    for i in 0..<81 where inst.known[i] != .unknown {
                        XCTAssertEqual(first.contains(i), inst.known[i] == .mine)
                    }
                }
                if let bruteFirst = bruteResult.first {
                    let bits = MineBits(cells: (0..<81).filter { bruteFirst[$0] })
                    XCTAssertTrue(MineRules.isSolution(bits, of: inst.spec))
                }
                if bruteResult.count == 1 {
                    XCTAssertEqual(exact.first, inst.mines)
                    outcomes[0] += 1
                } else if bruteResult.count < 50 {
                    outcomes[1] += 1
                } else {
                    outcomes[2] += 1
                }
            }
        }
        print("[minefield-exp] M2 brute cross-check outcomes unique \(outcomes[0]), 2...49 \(outcomes[1]), >=50 \(outcomes[2])")
        #if !os(iOS)
        XCTAssertGreaterThan(outcomes[0], 0)
        XCTAssertGreaterThan(outcomes[1], 0)
        #endif
    }

    // MARK: - Performance

    /// `[perf]` lines (plan §2.7): limit-2 counts during a greedy dig (every safe cell open, then closed one by one in
    /// a seeded order while the puzzle stays unique; the counts near the end sit on the uniqueness boundary, the
    /// generator's hardest case). Asserts only on deterministic outcomes.
    func testCounterPerformancePrints() {
        #if os(iOS)
        let layouts = 1
        #else
        let layouts = MineSolverTests.fullRun ? 30 : 3
        #endif
        for n in 1...3 {
            var nodes: [Int] = []
            var micros: [Double] = []
            var clueCounts: [Int] = []
            for k in 0..<layouts {
                var rng = SplitMix64(seed: 0xD16 + UInt64(100 * n + k))
                let mines = MineLayoutSampler.sample(n: n, using: &rng)
                var order = mines.complement.cells
                rng.shuffle(&order)
                var open = mines.complement
                for cell in order {
                    let trial = open.removing(cell)
                    let spec = MineSpec(n: n, mines: mines, open: trial)
                    let start = Date()
                    let result = MineSolver.count(spec, prefer: mines)
                    micros.append(Date().timeIntervalSince(start) * 1_000_000)
                    nodes.append(result.nodes)
                    XCTAssertFalse(result.capped)
                    XCTAssertGreaterThanOrEqual(result.count, 1)
                    if result.count == 1 { open = trial }
                }
                clueCounts.append(open.count)
                XCTAssertEqual(MineSolver.count(MineSpec(n: n, mines: mines, open: open)).count, 1)
            }
            nodes.sort()
            micros.sort()
            let medianNodes = nodes[nodes.count / 2]
            let p99Nodes = nodes[min(nodes.count - 1, nodes.count * 99 / 100)]
            let medianMicros = micros[micros.count / 2]
            let p99Micros = micros[min(micros.count - 1, micros.count * 99 / 100)]
            let line = "[perf] minefield count n=\(n): \(nodes.count) counts over \(layouts) digs; "
                + "nodes median \(medianNodes) p99 \(p99Nodes) max \(nodes.last ?? 0); "
                + "µs median \(String(format: "%.1f", medianMicros)) p99 \(String(format: "%.1f", p99Micros)) "
                + "max \(String(format: "%.1f", micros.last ?? 0)); final clues \(clueCounts)"
            print(line)
        }
    }
}

extension MineN1Layouts {
    /// Column list of an N=1 layout (the mine column of every row).
    static func columns(_ mines: MineBits) -> [Int] {
        var result: [Int] = Array(repeating: -1, count: 9)
        for i in mines.cells { result[i / 9] = i % 9 }
        return result
    }
}
