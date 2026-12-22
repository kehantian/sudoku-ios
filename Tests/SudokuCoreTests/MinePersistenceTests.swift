import XCTest
import Foundation
import SudokuCore

/// Minefield M5a (plan §6.3, §6.5, §7.1 `MinePersistenceTests`): `GameMode.minefield` and
/// `Difficulty.customMinefield` (classic and killer encodings unchanged), the `Puzzle` encoding and the
/// `MinefieldBoard` bridge, `SaveCodec` round trip and validity rules, the `mine` / `mf-` save slots (K-M8), the
/// `GameState` minefield operations, and the generator, tuning and explainer routing. Fixed boards only, no timing.
final class MinePersistenceTests: XCTestCase {

    // MARK: - Fixtures

    /// An N=1 layout: one mine per row, column and box at (r, 3·(r mod 3) + r/3).
    static let n1Mines: [Int] = [0, 12, 24, 28, 40, 52, 56, 68, 80]
    /// Open (clue) cells of the fixture, all safe.
    static let n1Open: [Int] = [1, 9, 10, 30, 79]

    static var n1Board: MinefieldBoard {
        return MinefieldBoard(n: 1, mines: MineBits(cells: n1Mines), open: MineBits(cells: n1Open))
    }

    static var n1Puzzle: Puzzle {
        return n1Board.puzzle
    }

    static var classicPuzzle: Puzzle {
        return SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle, solution: SamplePuzzles.wikiSolution)
    }

    static let levelRequest = GenerationRequest(mode: .minefield, difficulty: .preset(.easy), source: .level(1))

    private func json<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    // MARK: - GameMode and Difficulty

    func testGameModeCasesAndSeedNames() throws {
        XCTAssertEqual(GameMode.allCases, [.classic, .killer, .minefield])
        XCTAssertEqual(GameMode.sudokuModes, [.classic, .killer])
        XCTAssertEqual(GameMode.classic.seedName, "classic")
        XCTAssertEqual(GameMode.killer.seedName, "killer")
        XCTAssertEqual(GameMode.minefield.seedName, MineTuning.seedNamespace)
        XCTAssertEqual(GameMode.minefield.seedName, "minefield.v1")
        XCTAssertEqual(try json([GameMode.classic, GameMode.killer, GameMode.minefield]),
                       #"["classic","killer","minefield"]"#)
        let back = try JSONDecoder().decode([GameMode].self, from: Data(#"["minefield","killer"]"#.utf8))
        XCTAssertEqual(back, [.minefield, .killer])
    }

    /// The classic and killer encodings are the ones the shipped literals (`SaveCodecTests.v1Literal`,
    /// `HistoryTests.schema1Literal`) already pin; the new case only adds the "customMinefield" key.
    func testDifficultyEncodingIsAdditive() throws {
        XCTAssertEqual(try json(Difficulty.preset(.easy)), #"{"preset":{"_0":"easy"}}"#)
        XCTAssertEqual(try json(Difficulty.customClassic(ClassicCustom(clues: 30, maxTechnique: 4))),
                       #"{"customClassic":{"_0":{"clues":30,"maxTechnique":4}}}"#)
        XCTAssertEqual(try json(Difficulty.customKiller(KillerCustom(maxCageSize: 4, givens: 0))),
                       #"{"customKiller":{"_0":{"givens":0,"maxCageSize":4}}}"#)
        let custom = MinefieldCustom(mines: 2, clues: 24, maxTechnique: 3)
        XCTAssertEqual(try json(Difficulty.customMinefield(custom)),
                       #"{"customMinefield":{"_0":{"clues":24,"maxTechnique":3,"mines":2}}}"#)

        let classicLevel = GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(3))
        XCTAssertEqual(try json(classicLevel),
                       #"{"difficulty":{"preset":{"_0":"easy"}},"mode":"classic","source":{"kind":"level","level":3}}"#)
        let killerInfinite = GenerationRequest(mode: .killer, difficulty: .customKiller(KillerCustom(maxCageSize: 4, givens: 0)),
                                               source: .infinite(7))
        XCTAssertEqual(try json(killerInfinite),
                       #"{"difficulty":{"customKiller":{"_0":{"givens":0,"maxCageSize":4}}},"mode":"killer","source":{"index":7,"kind":"infinite"}}"#)

        let all: [Difficulty] = [.preset(.hard), .customClassic(ClassicCustom()), .customKiller(KillerCustom()),
                                 .customMinefield(custom)]
        let decoded = try JSONDecoder().decode([Difficulty].self, from: try JSONEncoder().encode(all))
        XCTAssertEqual(decoded, all)

        XCTAssertEqual(Difficulty.customMinefield(custom).key, "custom-n2-c24-t3")
        XCTAssertEqual(Difficulty.customMinefield(MinefieldCustom(mines: 9, clues: 99, maxTechnique: 9)).key,
                       "custom-n3-c44-t5", "the key is clamped")
        XCTAssertNil(Difficulty.customMinefield(custom).preset)
        XCTAssertEqual(Difficulty.preset(.expert).key, "expert")
        XCTAssertEqual(Difficulty.customClassic(ClassicCustom()).key, "custom-c32-t3")
        XCTAssertEqual(Difficulty.customKiller(KillerCustom()).key, "custom-m4-g0")
    }

    func testClassicGameStateEncodingHasNoNewKeys() throws {
        let state = GameState(puzzle: MinePersistenceTests.classicPuzzle)
        let object = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(state)) as? [String: Any]
        XCTAssertEqual(Set((object ?? [:]).keys), ["cells", "hintsUsed", "mistakes", "puzzle", "undoStack"])
        let puzzle = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(state.puzzle)) as? [String: Any]
        XCTAssertEqual(Set((puzzle ?? [:]).keys), ["cages", "givens", "mode", "solution"])
    }

    // MARK: - Puzzle encoding and the MinefieldBoard bridge

    func testBoardPuzzleRoundTrip() throws {
        let board = MinePersistenceTests.n1Board
        XCTAssertTrue(MineRules.isValidBoard(board))
        let puzzle = board.puzzle
        XCTAssertEqual(puzzle.mode, .minefield)
        XCTAssertEqual(puzzle.cages, [])
        XCTAssertEqual(puzzle.clueCount, MinePersistenceTests.n1Open.count)
        for i in 0..<81 {
            XCTAssertEqual(puzzle.givens[i], MinePersistenceTests.n1Open.contains(i) ? 2 : 0, "given \(i)")
            XCTAssertEqual(puzzle.solution[i], MinePersistenceTests.n1Mines.contains(i) ? 1 : 2, "solution \(i)")
        }
        XCTAssertTrue(MineRules.isValidPuzzle(puzzle))
        XCTAssertTrue(puzzle.validate())
        XCTAssertEqual(MinefieldBoard(puzzle: puzzle), board)
        XCTAssertEqual(try XCTUnwrap(MinefieldBoard(puzzle: puzzle)).n, 1)

        // Sampled N=2 and N=3 layouts with their own open cells.
        for n in 2...3 {
            let mines = MineGenerator.layout(n: n, baseSeed: UInt64(0x5A5A + n))
            let open = MineBits(cells: mines.complement.cells.filter { $0 % 4 == 0 })
            let sampled = MinefieldBoard(n: n, mines: mines, open: open)
            XCTAssertTrue(MineRules.isValidBoard(sampled), "n=\(n)")
            XCTAssertTrue(sampled.puzzle.validate(), "n=\(n)")
            XCTAssertEqual(MinefieldBoard(puzzle: sampled.puzzle), sampled, "n=\(n)")
            XCTAssertEqual(MinefieldBoard(puzzle: sampled.puzzle)?.n, n)
        }
    }

    func testInvalidMinefieldEncodingsAreRejected() {
        let good = MinePersistenceTests.n1Puzzle
        func variant(mode: GameMode = .minefield, givens: [UInt8]? = nil, solution: [UInt8]? = nil,
                     cages: [Cage] = []) -> Puzzle {
            return Puzzle(mode: mode, givens: givens ?? good.givens, solution: solution ?? good.solution, cages: cages)
        }
        func assertRejected(_ puzzle: Puzzle, _ what: String, line: UInt = #line) {
            XCTAssertFalse(MineRules.isValidPuzzle(puzzle), what, line: line)
            XCTAssertFalse(puzzle.validate(), what, line: line)
            XCTAssertNil(MinefieldBoard(puzzle: puzzle), what, line: line)
        }
        var givens = good.givens
        givens[2] = 1
        assertRejected(variant(givens: givens), "a given of 1")
        givens = good.givens
        givens[0] = 2
        assertRejected(variant(givens: givens), "an open cell on a mine")
        var solution = good.solution
        solution[3] = 0
        assertRejected(variant(solution: solution), "a solution value of 0")
        solution = good.solution
        solution[3] = 3
        assertRejected(variant(solution: solution), "a solution value of 3")
        solution = good.solution
        solution[3] = 1
        assertRejected(variant(solution: solution), "10 mines")
        solution = good.solution
        solution[0] = 2
        solution[2] = 1
        assertRejected(variant(solution: solution), "9 mines, but column 1 has none and column 3 two")
        let noMines = [UInt8](repeating: 2, count: 81)
        assertRejected(variant(givens: [UInt8](repeating: 0, count: 81), solution: noMines), "no mines (n = 0)")
        assertRejected(variant(cages: [Cage(cells: Array(0..<81), sum: 405)]), "cages")
        assertRejected(variant(givens: Array(good.givens.prefix(80))), "80 givens")
        assertRejected(variant(solution: Array(good.solution) + [2]), "82 solution values")

        // Mode and encoding must match: a minefield encoding is no classic puzzle and the other way round.
        XCTAssertFalse(variant(mode: .classic).validate())
        XCTAssertFalse(variant(mode: .killer).validate())
        XCTAssertFalse(MineRules.isValidPuzzle(variant(mode: .classic)))
        let classic = MinePersistenceTests.classicPuzzle
        XCTAssertTrue(classic.validate())
        let relabelled = Puzzle(mode: .minefield, givens: classic.givens, solution: classic.solution, cages: [])
        XCTAssertFalse(relabelled.validate())
        XCTAssertNil(MinefieldBoard(puzzle: classic))
    }

    // MARK: - SaveCodec

    /// A minefield game with marks, a wrong mark, a hint and an undo stack.
    static func playedState() -> GameState {
        var state = GameState(puzzle: n1Puzzle)
        state.setMark(.mine, at: 0, countMistake: true)
        state.setMark(.safe, at: 2, countMistake: true)
        state.setMark(.mine, at: 3, countMistake: true)
        state.applyMineHint(cells: [12])
        return state
    }

    static func playedSave() -> SaveGame {
        return SaveGame(request: levelRequest, baseSeed: 0x0123_4567_89AB_CDEF, state: playedState(),
                        elapsedSeconds: 42, selectedCell: 3, assisted: true, startedAt: 1_700_000_000,
                        updatedAt: 1_700_000_100)
    }

    func testMinefieldSaveRoundTrip() throws {
        let save = MinePersistenceTests.playedSave()
        XCTAssertEqual(save.schemaVersion, 2)
        XCTAssertEqual(SaveCodec.currentVersion, 2, "K-M9: no schema bump")
        XCTAssertTrue(SaveCodec.isValid(save))
        let data = try SaveCodec.encode(save)
        let back = try XCTUnwrap(SaveCodec.decode(data))
        XCTAssertEqual(back, save)
        XCTAssertEqual(back.state.mistakes, 1)
        XCTAssertEqual(back.state.hintsUsed, 1)
        XCTAssertEqual(back.state.undoStack.count, 3)
        XCTAssertEqual(back.state.wrongMarks, [3])
        XCTAssertTrue(back.state.cells[12].isHinted)
        XCTAssertEqual(back.state.cells[12].value, 1)
        XCTAssertEqual(try SaveCodec.encode(back), data)

        // A build that does not know the mode (simulated with "future") reads no save at all (plan §6.5).
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains(#""mode":"minefield""#))
        let future = Data(text.replacingOccurrences(of: #""mode":"minefield""#, with: #""mode":"future""#).utf8)
        XCTAssertNil(SaveCodec.decode(future))
    }

    private typealias Object = [String: Any]

    /// `save` encoded, changed as a JSON object, and decoded again.
    private func decodeChanged(_ save: SaveGame, _ change: (inout Object) -> Void) throws -> SaveGame? {
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: try SaveCodec.encode(save)) as? Object)
        change(&object)
        return SaveCodec.decode(try JSONSerialization.data(withJSONObject: object))
    }

    private func changeState(_ object: inout Object, _ change: (inout Object) -> Void) {
        var state = object["state"] as? Object ?? [:]
        change(&state)
        object["state"] = state
    }

    private func changeCell(_ object: inout Object, _ i: Int, _ field: String, _ value: Any) {
        changeState(&object) { (state: inout Object) in
            var cells = state["cells"] as? [Object] ?? []
            cells[i][field] = value
            state["cells"] = cells
        }
    }

    private func changePuzzle(_ object: inout Object, _ field: String, _ i: Int, _ value: Int) {
        changeState(&object) { (state: inout Object) in
            var puzzle = state["puzzle"] as? Object ?? [:]
            var values = puzzle[field] as? [Int] ?? []
            values[i] = value
            puzzle[field] = values
            state["puzzle"] = puzzle
        }
    }

    private func changeUndo(_ object: inout Object, _ field: String, _ value: Int) {
        changeState(&object) { (state: inout Object) in
            var stack = state["undoStack"] as? [Object] ?? []
            var changes = stack[0]["changes"] as? [Object] ?? []
            changes[0][field] = value
            stack[0]["changes"] = changes
            state["undoStack"] = stack
        }
    }

    func testInvalidMinefieldSavesAreRejected() throws {
        let save = MinePersistenceTests.playedSave()
        // The unchanged JSON path decodes (the helpers themselves do not break anything).
        XCTAssertEqual(try decodeChanged(save) { _ in }, save)

        XCTAssertNil(try decodeChanged(save) { self.changeCell(&$0, 5, "value", 3) }, "a cell value of 3")
        XCTAssertNil(try decodeChanged(save) { self.changeCell(&$0, 5, "value", 9) }, "a sudoku digit")
        XCTAssertNil(try decodeChanged(save) { self.changeCell(&$0, 5, "notes", 1) }, "notes")
        XCTAssertNil(try decodeChanged(save) { self.changeCell(&$0, 1, "value", 0) }, "an open cell without its 2")
        XCTAssertNil(try decodeChanged(save) { self.changeCell(&$0, 1, "value", 1) }, "an open cell marked a mine")
        XCTAssertNil(try decodeChanged(save) { self.changeCell(&$0, 12, "value", 2) }, "a hinted mark that is wrong")
        XCTAssertNil(try decodeChanged(save) { (object: inout Object) in
            self.changeCell(&object, 3, "isHinted", true)
        }, "a hinted wrong mark")
        XCTAssertNil(try decodeChanged(save) { self.changeUndo(&$0, "oldValue", 3) }, "an undo value of 3")
        XCTAssertNil(try decodeChanged(save) { self.changeUndo(&$0, "oldNotes", 4) }, "undo notes")
        XCTAssertNil(try decodeChanged(save) { self.changePuzzle(&$0, "solution", 5, 3) }, "a solution value of 3")
        XCTAssertNil(try decodeChanged(save) { self.changePuzzle(&$0, "givens", 5, 1) }, "a given of 1")
        XCTAssertNil(try decodeChanged(save) { (object: inout Object) in
            var request = object["request"] as? Object ?? [:]
            request["mode"] = "classic"
            object["request"] = request
        }, "a classic request around a minefield puzzle")

        // The same values that break a minefield save are fine in a classic one (rules are per mode).
        var classic = GameState(puzzle: MinePersistenceTests.classicPuzzle)
        let empty = try XCTUnwrap((0..<81).first { MinePersistenceTests.classicPuzzle.givens[$0] == 0 })
        XCTAssertTrue(classic.setValue(9, at: empty, countMistake: true))
        XCTAssertTrue(classic.toggleNote(3, at: try XCTUnwrap((0..<81).first {
            MinePersistenceTests.classicPuzzle.givens[$0] == 0 && $0 != empty
        })))
        let classicSave = SaveGame(request: GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(1)),
                                   baseSeed: 1, state: classic, elapsedSeconds: 1)
        XCTAssertTrue(SaveCodec.isValid(classicSave))
        XCTAssertEqual(SaveCodec.decode(try SaveCodec.encode(classicSave)), classicSave)
    }

    // MARK: - Save slots (K-M8)

    func testMinefieldSlotKeysAndFileNames() {
        let level = MinePersistenceTests.levelRequest
        let random = GenerationRequest(mode: .minefield, difficulty: .preset(.hard), source: .random(5))
        let infinite = GenerationRequest(mode: .minefield, difficulty: .preset(.easy), source: .infinite(4))
        let custom = GenerationRequest(mode: .minefield,
                                       difficulty: .customMinefield(MinefieldCustom(mines: 2, clues: 24, maxTechnique: 3)),
                                       source: .infinite(1))
        XCTAssertEqual(SaveSlot.mine, "mine")
        XCTAssertEqual(SaveSlot.key(for: level), SaveSlot.mine)
        XCTAssertEqual(SaveSlot.key(for: random), SaveSlot.mine)
        XCTAssertEqual(SaveSlot.key(for: infinite), "inf-minefield-easy")
        XCTAssertEqual(SaveSlot.key(for: custom), "inf-minefield-custom-n2-c24-t3")
        XCTAssertEqual(SaveSlot.fileName(SaveSlot.mine), "mf-mine.json")
        XCTAssertEqual(SaveSlot.fileName("inf-minefield-easy"), "mf-inf-minefield-easy.json")
        XCTAssertEqual(SaveSlot.fileName("inf-minefield-custom-n2-c24-t3"), "mf-inf-minefield-custom-n2-c24-t3.json")
        XCTAssertEqual(SaveSlot.key(fromFileName: "mf-mine.json"), SaveSlot.mine)
        XCTAssertEqual(SaveSlot.key(fromFileName: "mf-inf-minefield-easy.json"), "inf-minefield-easy")
        XCTAssertEqual(SaveSlot.key(fromFileName: "mf-inf-minefield-custom-n2-c24-t3.json"),
                       "inf-minefield-custom-n2-c24-t3")

        XCTAssertTrue(SaveSlot.isLevelSlot(SaveSlot.main))
        XCTAssertTrue(SaveSlot.isLevelSlot(SaveSlot.mine))
        XCTAssertFalse(SaveSlot.isLevelSlot("inf-minefield-easy"))
        XCTAssertFalse(SaveSlot.isLevelSlot("inf-classic-easy"))
        XCTAssertTrue(SaveSlot.isMinefieldKey("mine"))
        XCTAssertTrue(SaveSlot.isMinefieldKey("inf-minefield-easy"))
        XCTAssertFalse(SaveSlot.isMinefieldKey("inf-minefield-"))
        XCTAssertFalse(SaveSlot.isMinefieldKey("main"))
        XCTAssertFalse(SaveSlot.isMinefieldKey("inf-killer-easy"))

        // mf- only for minefield keys, save- only for the others; nothing else changes.
        for name in ["save-mine.json", "save-inf-minefield-easy.json", "mf-main.json", "mf-inf-classic-easy.json",
                     "mf-inf-killer-custom-m4-g0.json", "mf-.json", "mf-inf-minefield-.json", "mf-mine.json.unreadable",
                     "mf-inf-minefield-a/b.json", "mf-mine.txt", "mine.json", "mf-current.json"] {
            XCTAssertNil(SaveSlot.key(fromFileName: name), name)
        }
    }

    func testSudokuSlotsAreUnchanged() {
        let level = GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(12))
        let killerLevel = GenerationRequest(mode: .killer, difficulty: .preset(.expert), source: .level(300))
        let random = GenerationRequest(mode: .killer, difficulty: .customKiller(KillerCustom()), source: .random(7))
        XCTAssertEqual(SaveSlot.key(for: level), SaveSlot.main)
        XCTAssertEqual(SaveSlot.key(for: killerLevel), SaveSlot.main)
        XCTAssertEqual(SaveSlot.key(for: random), SaveSlot.main)
        XCTAssertEqual(SaveSlot.fileName(SaveSlot.main), "current.json")
        XCTAssertEqual(SaveSlot.key(fromFileName: "current.json"), SaveSlot.main)
        XCTAssertEqual(SaveSlot.fileName("inf-classic-medium"), "save-inf-classic-medium.json")
        XCTAssertEqual(SaveSlot.fileName("inf-killer-custom-m4-g0"), "save-inf-killer-custom-m4-g0.json")
        XCTAssertEqual(SaveSlot.key(fromFileName: "save-inf-classic-medium.json"), "inf-classic-medium")
        XCTAssertEqual(SaveSlot.key(fromFileName: "save-inf-killer-custom-m4-g0.json"), "inf-killer-custom-m4-g0")
        XCTAssertNil(SaveSlot.key(fromFileName: "save-main.json"))

        // Every stream of every mode round-trips through its file name, and the prefixes never mix.
        let difficulties: [Difficulty] = Preset.allCases.map { Difficulty.preset($0) } + [
            .customClassic(ClassicCustom(clues: 22, maxTechnique: 7)), .customKiller(KillerCustom(maxCageSize: 2, givens: 20)),
            .customMinefield(MinefieldCustom(mines: 1, clues: 12, maxTechnique: 1)),
        ]
        for mode in GameMode.allCases {
            for difficulty in difficulties {
                let key = SaveSlot.key(for: GenerationRequest(mode: mode, difficulty: difficulty, source: .infinite(2)))
                let name = SaveSlot.fileName(key)
                XCTAssertEqual(SaveSlot.key(fromFileName: name), key, name)
                XCTAssertEqual(name.hasPrefix("mf-"), mode == .minefield, name)
                XCTAssertEqual(name.hasPrefix("save-"), mode != .minefield, name)
                XCTAssertFalse(SaveSlot.isLevelSlot(key), key)
            }
        }
    }

    // MARK: - GameState: marks, mistakes, undo

    func testSetMarkTogglesCountsMistakesAndUndoes() {
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertNotNil(state.minefieldBoard)
        XCTAssertEqual(state.mineMarks.count, 81)
        XCTAssertEqual(state.mineMarks[1], .safe, "open cells read as safe")
        XCTAssertEqual(state.mineMarks[0], .unknown)

        XCTAssertTrue(state.setMark(.mine, at: 0, countMistake: true))
        XCTAssertEqual(state.cells[0].value, 1)
        XCTAssertEqual(state.mistakes, 0)
        XCTAssertTrue(state.setMark(.mine, at: 0, countMistake: true), "pressing mine again clears the mark")
        XCTAssertEqual(state.cells[0].value, 0)
        XCTAssertEqual(state.mistakes, 0)

        XCTAssertTrue(state.setMark(.mine, at: 2, countMistake: true))
        XCTAssertEqual(state.mistakes, 1, "a mine mark on a safe cell")
        XCTAssertEqual(state.wrongMarks, [2])
        XCTAssertTrue(state.isWrong(2))
        XCTAssertTrue(state.setMark(.safe, at: 2, countMistake: true), "mine to safe in one press")
        XCTAssertEqual(state.cells[2].value, 2)
        XCTAssertEqual(state.mistakes, 1)
        XCTAssertEqual(state.wrongMarks, [])

        XCTAssertTrue(state.setMark(.safe, at: 12, countMistake: true))
        XCTAssertEqual(state.mistakes, 2, "a safe mark on a mine")
        XCTAssertEqual(state.wrongMarks, [12])
        XCTAssertTrue(state.setMark(.safe, at: 12, countMistake: true))
        XCTAssertTrue(state.setMark(.safe, at: 12, countMistake: true))
        XCTAssertEqual(state.mistakes, 3, "every wrong placement counts, as in setValue")
        XCTAssertTrue(state.setMark(.mine, at: 4, countMistake: false))
        XCTAssertEqual(state.mistakes, 3, "countMistake false")
        XCTAssertEqual(state.cells[4].notes, 0)

        XCTAssertFalse(state.setMark(.mine, at: 1, countMistake: true), "open cells cannot be marked")
        XCTAssertFalse(state.setMark(.safe, at: 1, countMistake: true))
        XCTAssertFalse(state.setMark(.mine, at: -1, countMistake: true))
        XCTAssertFalse(state.setMark(.mine, at: 81, countMistake: true))
        XCTAssertEqual(state.cells[1].value, 2)

        XCTAssertEqual(state.undoStack.count, 8, "one entry per press, toggles included")
        XCTAssertTrue(state.setMark(.unknown, at: 4, countMistake: true), "unknown clears like erase")
        XCTAssertEqual(state.cells[4].value, 0)
        XCTAssertFalse(state.setMark(.unknown, at: 4, countMistake: true), "nothing to clear")
        XCTAssertEqual(state.undo(), 4)
        XCTAssertEqual(state.cells[4].value, 1)
        XCTAssertTrue(state.erase(at: 4))
        XCTAssertEqual(state.cells[4].value, 0)
        XCTAssertEqual(state.undo(), 4)
        XCTAssertEqual(state.undo(), 4)
        XCTAssertEqual(state.cells[4].value, 0)
        XCTAssertEqual(state.undo(), 12)
        XCTAssertEqual(state.cells[12].value, 0, "the last safe mark on 12 is undone")
        XCTAssertEqual(state.mistakes, 3, "undo never lowers the mistake count")
    }

    func testSudokuMutatorsRefuseMinefield() throws {
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        let before = state
        XCTAssertFalse(state.setValue(1, at: 2, countMistake: true))
        XCTAssertFalse(state.setValue(2, at: 2, countMistake: true))
        XCTAssertFalse(state.toggleNote(1, at: 2))
        XCTAssertFalse(state.fillAllNotes(primary: 2))
        XCTAssertNil(state.hint(preferred: 2))
        XCTAssertNil(state.hint(preferred: nil))
        state.setNotes(0x1FF, at: 2)
        XCTAssertEqual(state, before)
        XCTAssertEqual(state.conflictMask(), [Bool](repeating: false, count: 81))
        XCTAssertTrue(state.setMark(.safe, at: 2, countMistake: true))
        XCTAssertEqual(state.completedUnits(afterPlacing: 2), [])

        // And the minefield operations refuse the sudoku modes.
        var classic = GameState(puzzle: MinePersistenceTests.classicPuzzle)
        let classicBefore = classic
        let empty: Int = try XCTUnwrap(classic.puzzle.givens.firstIndex(of: 0))
        XCTAssertFalse(classic.setMark(.mine, at: empty, countMistake: true))
        XCTAssertFalse(classic.setMark(.unknown, at: empty, countMistake: true))
        XCTAssertFalse(classic.fillAutoSafe(primary: empty))
        XCTAssertEqual(classic.applyMineHint(cells: [empty]), [])
        XCTAssertEqual(classic, classicBefore)
        XCTAssertNil(classic.minefieldBoard)
        XCTAssertEqual(classic.mineMarks, [])
        XCTAssertEqual(classic.wrongMarks, [])
        XCTAssertEqual(classic.unitMineCounts, [])
        XCTAssertEqual(classic.resolvedUnits(afterMarking: empty), [])
    }

    // MARK: - GameState: completion, counts, sweep

    func testCompletionNeedsExactlyTheMinesAndSafeMarksAreOptional() {
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertFalse(state.isComplete)
        for i in MinePersistenceTests.n1Mines.dropLast() {
            XCTAssertTrue(state.setMark(.mine, at: i, countMistake: true))
        }
        XCTAssertFalse(state.isComplete, "one mine still unmarked")
        XCTAssertTrue(state.setMark(.mine, at: 3, countMistake: true))
        XCTAssertTrue(state.setMark(.mine, at: 80, countMistake: true))
        XCTAssertFalse(state.isComplete, "an extra mine mark on a safe cell")
        XCTAssertTrue(state.setMark(.safe, at: 3, countMistake: true))
        XCTAssertTrue(state.isComplete, "safe marks are optional; a right one does not hurt")
        XCTAssertFalse(state.isFull)
        XCTAssertEqual(state.wrongMarks, [])
    }

    func testUnitMineCountsReadOnlyTheMarks() {
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertEqual(state.unitMineCounts, [Int](repeating: 0, count: 27))
        XCTAssertTrue(state.setMark(.mine, at: 0, countMistake: true))
        XCTAssertTrue(state.setMark(.mine, at: 2, countMistake: true))
        XCTAssertTrue(state.setMark(.safe, at: 3, countMistake: true))
        let counts = state.unitMineCounts
        XCTAssertEqual(counts.count, 27)
        XCTAssertEqual(counts[0], 2, "row 1 has two mine marks (one wrong): over N is shown, never hidden")
        XCTAssertEqual(counts[9], 1, "column 1")
        XCTAssertEqual(counts[11], 1, "column 3")
        XCTAssertEqual(counts[18], 2, "box 1")
        XCTAssertEqual(counts.reduce(0, +), 6)
    }

    func testResolvedUnitsAfterMarking() {
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertTrue(state.setMark(.mine, at: 0, countMistake: true))
        for i in 2...7 {
            XCTAssertTrue(state.setMark(.safe, at: i, countMistake: true))
            XCTAssertEqual(state.resolvedUnits(afterMarking: i), [], "cell \(i): row 1 still has an undecided cell")
        }
        XCTAssertTrue(state.setMark(.safe, at: 8, countMistake: true))
        XCTAssertEqual(state.resolvedUnits(afterMarking: 8), [0], "row 1: one mine mark, the rest open or safe")
        XCTAssertEqual(state.resolvedUnits(afterMarking: 0), [0])
        XCTAssertEqual(state.resolvedUnits(afterMarking: 40), [], "an undecided cell")
        XCTAssertEqual(state.resolvedUnits(afterMarking: 99), [])

        // The rule never reads the answer: row 2 resolved with a wrong mine mark and a wrong safe mark.
        for i in 11...17 where i != 13 {
            XCTAssertTrue(state.setMark(.safe, at: i, countMistake: true))
        }
        XCTAssertTrue(state.setMark(.mine, at: 13, countMistake: true))
        XCTAssertEqual(state.wrongMarks, [12, 13])
        XCTAssertEqual(state.resolvedUnits(afterMarking: 13), [1])

        // Two mine marks in a unit do not resolve it.
        var over = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertTrue(over.setMark(.mine, at: 0, countMistake: true))
        XCTAssertTrue(over.setMark(.mine, at: 2, countMistake: true))
        for i in 3...8 {
            XCTAssertTrue(over.setMark(.safe, at: i, countMistake: true))
        }
        XCTAssertEqual(over.resolvedUnits(afterMarking: 8), [])
    }

    // MARK: - GameState: auto-safe and hints

    func testAutoSafeFromAZeroClueWithoutAnyMineMarks() {
        let board = MinefieldBoard(n: 1, mines: MinePersistenceTests.n1Board.mines, open: MineBits(cells: [8]))
        var state = GameState(puzzle: board.puzzle)
        XCTAssertEqual(board.clues[8], 0)
        XCTAssertTrue(state.fillAutoSafe())
        XCTAssertEqual(state.undoStack.first?.changes.map { $0.index }, [7, 16, 17])
        XCTAssertEqual(state.minefieldBoard?.spec, board.spec, "safe marks never reveal additional clues")
    }

    func testFillAutoSafeIsOneUndoEntryAndReadsOnlyTheMarks() {
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertFalse(state.fillAutoSafe(), "no unit is full and no clue is satisfied yet")
        XCTAssertEqual(state.undoStack.count, 0)

        XCTAssertTrue(state.setMark(.mine, at: 0, countMistake: true))
        // Row 1, column 1 and box 1 hold their one mine mark; the open cells 1, 9 and 10 (clue 1) see it.
        let expected: [Int] = [2, 3, 4, 5, 6, 7, 8, 11, 18, 19, 20, 27, 36, 45, 54, 63, 72]
        XCTAssertEqual(MineRules.autoSafeCells(state.mineMarks, spec: MinePersistenceTests.n1Board.spec).cells,
                       expected)
        XCTAssertTrue(state.fillAutoSafe(primary: 20))
        XCTAssertEqual(state.undoStack.count, 2, "the whole batch is one undo entry")
        let entry = state.undoStack[1]
        XCTAssertEqual(entry.changes.map { $0.index }, [20] + expected.filter { $0 != 20 })
        for i in expected {
            XCTAssertEqual(state.cells[i].value, 2, "cell \(i)")
        }
        XCTAssertEqual(state.mistakes, 0)
        XCTAssertEqual(state.resolvedUnits(afterMarking: 20), [18], "box 1 is resolved; row 3 and column 3 are not")
        XCTAssertEqual(state.resolvedUnits(afterMarking: 0), [0, 9, 18])
        XCTAssertEqual(state.undo(), 20)
        for i in expected {
            XCTAssertEqual(state.cells[i].value, 0, "cell \(i)")
        }
        XCTAssertEqual(state.cells[0].value, 1)

        // A wrong mine mark makes it mark mines safe; each one counts as a mistake (as a manual safe mark).
        var wrong = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertTrue(wrong.setMark(.mine, at: 2, countMistake: true))
        XCTAssertEqual(wrong.mistakes, 1)
        let targets = MineRules.autoSafeCells(wrong.mineMarks, spec: MinePersistenceTests.n1Board.spec)
        let minesHit = targets.intersectionCount(MinePersistenceTests.n1Board.mines)
        XCTAssertTrue(targets.contains(0), "row 1 looks full, so its mine is marked safe")
        XCTAssertGreaterThanOrEqual(minesHit, 1)
        var quiet = wrong
        XCTAssertTrue(wrong.fillAutoSafe())
        XCTAssertEqual(wrong.mistakes, 1 + minesHit)
        XCTAssertEqual(wrong.undoStack.last?.changes.first?.index, targets.cells.first)
        XCTAssertTrue(quiet.fillAutoSafe(primary: nil, countMistake: false))
        XCTAssertEqual(quiet.mistakes, 1)
        XCTAssertEqual(quiet.cells, wrong.cells)

        // Nothing left to do: no entry.
        let count = wrong.undoStack.count
        XCTAssertFalse(wrong.fillAutoSafe())
        XCTAssertEqual(wrong.undoStack.count, count)
    }

    func testMineHintsSetTheAnswerAndCannotBeUndone() {
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertTrue(state.setMark(.safe, at: 0, countMistake: true))
        XCTAssertEqual(state.mistakes, 1)
        XCTAssertEqual(state.applyMineHint(cells: [0, 2, 1, 0, 99]), [0, 2])
        XCTAssertEqual(state.hintsUsed, 1, "one call is one hint")
        XCTAssertEqual(state.cells[0].value, 1)
        XCTAssertEqual(state.cells[2].value, 2)
        XCTAssertTrue(state.cells[0].isHinted)
        XCTAssertTrue(state.cells[2].isHinted)
        XCTAssertFalse(state.cells[1].isHinted, "open cells are never hinted")
        XCTAssertEqual(state.undoStack.count, 1, "a hint adds no undo entry")
        XCTAssertFalse(state.setMark(.mine, at: 0, countMistake: true), "hinted cells are fixed")
        XCTAssertFalse(state.erase(at: 2))
        XCTAssertEqual(state.undo(), 0)
        XCTAssertEqual(state.cells[0].value, 1, "undo leaves the hinted mark")
        XCTAssertEqual(state.mistakes, 1)

        XCTAssertEqual(state.applyMineHint(cells: [0, 2]), [], "already hinted")
        XCTAssertTrue(state.setMark(.mine, at: 12, countMistake: true))
        XCTAssertEqual(state.applyMineHint(cells: [12]), [], "already right: nothing to give")
        XCTAssertEqual(state.hintsUsed, 1)
        XCTAssertFalse(state.cells[12].isHinted)

        state.restart()
        XCTAssertEqual(state, GameState(puzzle: MinePersistenceTests.n1Puzzle))
    }

    // MARK: - Generator, tuning and explainer routing

    func testMinefieldSeedsUseTheMineTuningNamespace() {
        let level = PuzzleGenerator.seeds(for: MinePersistenceTests.levelRequest)
        XCTAssertEqual(level.baseSeed, MineTuning.levelSeed(difficultyKey: "easy", level: 1, sub: 0))
        XCTAssertEqual(level.subSeed, 0)
        let custom = Difficulty.customMinefield(MinefieldCustom(mines: 3, clues: 20, maxTechnique: 5))
        let customLevel = PuzzleGenerator.seeds(for: GenerationRequest(mode: .minefield, difficulty: custom,
                                                                       source: .level(0)))
        XCTAssertEqual(customLevel.baseSeed, MineTuning.levelSeed(difficultyKey: "custom-n3-c20-t5", level: 1, sub: 0))
        // Since M5b the infinite seed comes from `InfiniteCatalog` (layout dedupe); with N=3 a repeated D4 layout class
        // among these few hundred seeds is not expected, so index 17 keeps sub-seed 0 (`MineCatalogTests` checks the
        // catalog itself).
        let infinite = PuzzleGenerator.seeds(for: GenerationRequest(mode: .minefield, difficulty: .preset(.hard),
                                                                    source: .infinite(17)))
        XCTAssertEqual(infinite.baseSeed, MineTuning.infiniteSeed(difficultyKey: "hard", index: 17, sub: 0))
        XCTAssertEqual(infinite.subSeed, 0)
        let random = PuzzleGenerator.seeds(for: GenerationRequest(mode: .minefield, difficulty: .preset(.medium),
                                                                  source: .random(0xABC)))
        XCTAssertEqual(random.baseSeed, MineTuning.randomSeed(difficultyKey: "medium", randomSeed: 0xABC))
        // Never the classic or killer seed of the same level.
        for mode in GameMode.sudokuModes {
            XCTAssertNotEqual(level.baseSeed, LevelCatalog.levelSeed(mode: mode, preset: .easy, level: 1, sub: 0))
        }
    }

    func testTuningRoutesMinefieldDifficulties() {
        let custom = MinefieldCustom(mines: 1, clues: 30, maxTechnique: 2)
        for preset in Preset.allCases {
            XCTAssertEqual(MineTuning.band(for: .preset(preset)), MineTuning.band(preset))
        }
        XCTAssertEqual(MineTuning.band(for: .customMinefield(custom)), MineTuning.band(custom: custom))
        XCTAssertEqual(MineTuning.band(for: .customClassic(ClassicCustom())), MineTuning.band(custom: MinefieldCustom()))
        XCTAssertEqual(MineTuning.band(for: .customKiller(KillerCustom())), MineTuning.band(custom: MinefieldCustom()))
        XCTAssertEqual(Tuning.classicBand(for: .customMinefield(custom)), Tuning.classicBand(custom: ClassicCustom()))
        XCTAssertEqual(Tuning.killerConfig(for: .customMinefield(custom)), Tuning.killerConfig(custom: KillerCustom()))
        // KT confirmed the hard band on 2026-12-12.
        let hard = MineTuning.band(.hard)
        XCTAssertEqual([hard.n, hard.minClues, hard.maxClues, hard.digMaxLevel, hard.minLevel, hard.maxLevel],
                       [3, 21, 32, 5, 3, 5])
    }

    func testPuzzleGeneratorBuildsMinefieldPuzzles() throws {
        let generated = try XCTUnwrap(PuzzleGenerator.generate(MinePersistenceTests.levelRequest))
        XCTAssertEqual(generated.request, MinePersistenceTests.levelRequest)
        XCTAssertEqual(generated.puzzle.mode, .minefield)
        XCTAssertTrue(generated.puzzle.validate())
        let board = try XCTUnwrap(MinefieldBoard(puzzle: generated.puzzle))
        XCTAssertEqual(board.n, MineTuning.band(.easy).n)
        XCTAssertTrue(generated.grade.solved)
        let seeds = PuzzleGenerator.seeds(for: MinePersistenceTests.levelRequest)
        XCTAssertEqual(generated.baseSeed, seeds.baseSeed)
        XCTAssertEqual(generated.subSeed, 0)
        XCTAssertEqual(board.mines, MineGenerator.layout(n: board.n, baseSeed: seeds.baseSeed))
        XCTAssertGreaterThanOrEqual(generated.attempts, 1)
        XCTAssertEqual(generated.puzzle.clueCount, board.open.count)

        // The generated puzzle plays and saves like any other.
        let state = GameState(puzzle: generated.puzzle)
        let save = SaveGame(request: generated.request, baseSeed: generated.baseSeed, state: state, elapsedSeconds: 0)
        XCTAssertEqual(SaveCodec.decode(try SaveCodec.encode(save)), save)
        XCTAssertEqual(SaveSlot.key(for: save.request), SaveSlot.mine)

        XCTAssertNil(PuzzleGenerator.generate(MinePersistenceTests.levelRequest, isCancelled: { true }))
    }

    func testSudokuExplainerGivesMinefieldAnInvalidTrace() throws {
        let trace = try XCTUnwrap(Explainer.trace(puzzle: MinePersistenceTests.n1Puzzle))
        XCTAssertEqual(trace.outcome, .invalid)
        XCTAssertTrue(trace.steps.isEmpty)
        let stats = Explainer.traceWithMemoStats(puzzle: MinePersistenceTests.n1Puzzle)
        XCTAssertEqual(stats.trace?.outcome, .invalid)
        XCTAssertEqual(stats.trace?.steps.isEmpty, true)
    }

    // MARK: - M5b: share card facts and the idle hint

    func testShareCardFactsCarryTheMinefieldLayoutAndClues() {
        let facts = VictoryFacts(seconds: 90, hints: 0, mistakes: 0, isNewBestTime: false, hadBestTime: false,
                                 streak: nil, isNewBestStreak: false)
        let state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        let card = ShareCardFacts(state: state, request: MinePersistenceTests.levelRequest, facts: facts)
        XCTAssertEqual(card.mode, .minefield)
        XCTAssertEqual(card.mineLayout.count, 81)
        XCTAssertEqual(card.clueNumbers.count, 81)
        let board = MinePersistenceTests.n1Board
        for i in 0..<81 {
            XCTAssertEqual(card.mineLayout[i], MinePersistenceTests.n1Mines.contains(i), "cell \(i)")
            if MinePersistenceTests.n1Open.contains(i) {
                XCTAssertEqual(Int(card.clueNumbers[i]), MineRules.clue(at: i, mines: board.mines), "cell \(i)")
            } else {
                XCTAssertEqual(card.clueNumbers[i], -1, "cell \(i)")
            }
        }
        XCTAssertEqual(card.clueNumbers, board.clues)
        XCTAssertEqual(card.cages, [])
        XCTAssertFalse(card.hasCages)

        // Sudoku modes: both empty.
        let classicRequest = GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(1))
        let classic = ShareCardFacts(state: GameState(puzzle: MinePersistenceTests.classicPuzzle),
                                     request: classicRequest, facts: facts)
        XCTAssertEqual(classic.mineLayout, [])
        XCTAssertEqual(classic.clueNumbers, [])
        XCTAssertEqual(classic.digits.count, 81)
    }

    func testMineHintChoosesAcrossBothKindsOfConclusion() throws {
        // Pinned first steps from MineGraderTests. The smaller index belongs to a different mark in each.
        let examples: [(String, Int, UInt8)] = [("overlap.both", 11, 1), ("cases.both", 58, 2)]
        for (name, cell, digit) in examples {
            let fixture = try XCTUnwrap(MineGraderTests.fixtures.first(where: { $0.name == name }))
            let position = MineGraderFixtures.position(fixture.picture, n: fixture.n)
            let trace = try XCTUnwrap(MineExplainer.trace(position.board, from: position.values))
            let hint = NextHint.makeMine(board: position.board, values: position.values, trace: trace)
            XCTAssertEqual(hint, .placement(step: 0, cell: cell, digit: digit), name)
        }
    }

    /// M7a (decision 1 = option B): the hint is the first hint step, i.e. the first step that is not a routine
    /// "all mines found, the rest is safe" saturation step, no longer simply the first step of the trace.
    func testNextHintMakeMineNamesTheLowestCellOfTheFirstHintStep() throws {
        let board = MinePersistenceTests.n1Board
        var state = GameState(puzzle: MinePersistenceTests.n1Puzzle)
        let values: [UInt8] = state.cells.map { (cell: CellState) -> UInt8 in cell.value }
        let trace = try XCTUnwrap(MineExplainer.trace(board, from: values))
        XCTAssertEqual(trace.outcome, .solved)

        // Expected independently: the first step that is not routine (a saturation step without mines), and its
        // lowest cell.
        let k = try XCTUnwrap(trace.steps.firstIndex(where: { (step: MineStep) -> Bool in
            let saturation: Bool = step.technique == .unitSaturation || step.technique == .clueSaturation
            return !(saturation && step.mines.isEmpty)
        }))
        XCTAssertEqual(trace.hintSteps.first, k)
        XCTAssertFalse((trace.steps[k].mines + trace.steps[k].safes).isEmpty)
        let cell: Int = try XCTUnwrap((trace.steps[k].mines + trace.steps[k].safes).min())
        let digit: UInt8 = board.mines.contains(cell) ? MineMark.mine.rawValue : MineMark.safe.rawValue
        let hint = NextHint.makeMine(board: board, values: values, trace: trace)
        XCTAssertEqual(hint, NextHint.placement(step: k, cell: cell, digit: digit))
        XCTAssertEqual(hint.cell, cell)
        XCTAssertEqual(values[cell], 0)
        XCTAssertFalse(board.open.contains(cell))

        // A trace whose first steps are routine: they are skipped, and `step` stays an index into `trace.steps`.
        let routine = MineStep(technique: .unitSaturation, variant: .allSafe,
                               premises: [MinePremise(ref: .unit(.row(0)), total: 1, knownMines: 1, unknown: [2, 3])],
                               firstGroup: 1, mines: [], safes: [2, 3])
        XCTAssertTrue(routine.isRoutine)
        let padded = MineTrace(start: trace.start, steps: [routine, routine] + trace.steps, outcome: .solved,
                               gradedLevel: trace.gradedLevel, gradedSolved: trace.gradedSolved,
                               passCounts: trace.passCounts, gradedStepCount: trace.gradedStepCount + 2)
        XCTAssertEqual(NextHint.makeMine(board: board, values: values, trace: padded),
                       NextHint.placement(step: k + 2, cell: cell, digit: digit))
        // Only routine steps: nothing.
        let routineOnly = MineTrace(start: trace.start, steps: [routine, routine], outcome: .solved,
                                    gradedLevel: MineTechniqueLevel.saturation, gradedSolved: true,
                                    passCounts: trace.passCounts, gradedStepCount: 2)
        XCTAssertEqual(NextHint.makeMine(board: board, values: values, trace: routineOnly), NextHint.none)

        // No trace, or a trace that is not solved: nothing.
        XCTAssertEqual(NextHint.makeMine(board: board, values: values, trace: nil), NextHint.none)
        let invalid = MineTrace(start: trace.start, steps: [], outcome: .invalid, gradedLevel: MineTechniqueLevel.beyond,
                                gradedSolved: false, passCounts: trace.passCounts, gradedStepCount: 0)
        XCTAssertEqual(NextHint.makeMine(board: board, values: values, trace: invalid), NextHint.none)

        // The named cell already marked (an outdated trace): nothing.
        var marked = values
        marked[cell] = digit
        XCTAssertEqual(NextHint.makeMine(board: board, values: marked, trace: trace), NextHint.none)

        // Wrong marks win, with or without a trace (cell 2 is safe, cell 3 is safe).
        XCTAssertFalse(board.mines.contains(2))
        XCTAssertFalse(board.mines.contains(3))
        state.setMark(.mine, at: 2, countMistake: false)
        state.setMark(.mine, at: 3, countMistake: false)
        let wrongValues: [UInt8] = state.cells.map { (cell: CellState) -> UInt8 in cell.value }
        XCTAssertEqual(NextHint.makeMine(board: board, values: wrongValues, trace: nil), NextHint.mistakes([2, 3]))
        XCTAssertEqual(NextHint.makeMine(board: board, values: wrongValues, trace: trace), NextHint.mistakes([2, 3]))
    }
}
