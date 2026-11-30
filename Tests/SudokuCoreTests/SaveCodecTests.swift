import XCTest
import SudokuCore

final class SaveCodecTests: XCTestCase {

    private func emptyCells(_ p: Puzzle) -> [Int] {
        var out: [Int] = []
        for i in 0..<81 where p.givens[i] == 0 { out.append(i) }
        return out
    }

    private func classicMidGame() -> SaveGame {
        let p = SamplePuzzles.classicFixture
        var s = GameState(puzzle: p)
        let empties = emptyCells(p)
        s.fillCorrect(Array(empties.prefix(10)))
        s.setValue(p.solution[empties[10]], at: empties[10], countMistake: true)
        let wrong: UInt8 = p.solution[empties[11]] == 1 ? 2 : 1
        s.setValue(wrong, at: empties[11], countMistake: true)
        s.toggleNote(3, at: empties[12])
        s.toggleNote(8, at: empties[12])
        s.setNotes(0b1_0101_0101, at: empties[13])
        _ = s.hint(preferred: empties[14])
        XCTAssertEqual(s.mistakes, 1)
        XCTAssertEqual(s.hintsUsed, 1)
        XCTAssertGreaterThan(s.undoStack.count, 0)
        let request = GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(3))
        return SaveGame(request: request, baseSeed: 0x0123_4567_89AB_CDEF, state: s, elapsedSeconds: 312,
                        noteMode: true, selectedCell: empties[12])
    }

    private func killerMidGame() -> SaveGame {
        let p = SamplePuzzles.killerFixture
        var s = GameState(puzzle: p)
        s.fillCorrect(Array(0..<27))
        for i in 27..<36 {
            s.setNotes(s.candidates(at: i), at: i)
        }
        s.setValue(5, at: 40, countMistake: false)
        let custom = KillerCustom(maxCageSize: 4, givens: 0)
        let request = GenerationRequest(mode: .killer, difficulty: .customKiller(custom), source: .random(UInt64.max))
        return SaveGame(request: request, baseSeed: 42, state: s, elapsedSeconds: 421, noteMode: false, selectedCell: nil)
    }

    func testClassicRoundTrip() throws {
        let save = classicMidGame()
        let data = try SaveCodec.encode(save)
        let decoded = try XCTUnwrap(SaveCodec.decode(data))
        XCTAssertEqual(decoded, save)
        XCTAssertEqual(decoded.state.undoStack, save.state.undoStack)
        XCTAssertEqual(decoded.state.cells, save.state.cells)
        XCTAssertEqual(decoded.selectedCell, save.selectedCell)
        XCTAssertTrue(decoded.noteMode)
        XCTAssertEqual(decoded.baseSeed ?? 0, UInt64(0x0123_4567_89AB_CDEF))
        XCTAssertEqual(decoded.baseSeedHex, "0123456789ABCDEF")
        // Encoding is stable (sorted keys).
        XCTAssertEqual(try SaveCodec.encode(decoded), data)
    }

    func testKillerRoundTrip() throws {
        let save = killerMidGame()
        let data = try SaveCodec.encode(save)
        let decoded = try XCTUnwrap(SaveCodec.decode(data))
        XCTAssertEqual(decoded, save)
        XCTAssertEqual(decoded.state.puzzle.cages, SamplePuzzles.killerFixture.cages)
        XCTAssertEqual(decoded.request.source, .random(UInt64.max))
        XCTAssertNil(decoded.selectedCell)
    }

    func testBaseSeedHexRoundTripsMax() throws {
        var save = classicMidGame()
        save = SaveGame(request: save.request, baseSeed: UInt64.max, state: save.state, elapsedSeconds: 1)
        XCTAssertEqual(save.baseSeedHex, "FFFFFFFFFFFFFFFF")
        let decoded = try XCTUnwrap(SaveCodec.decode(try SaveCodec.encode(save)))
        XCTAssertEqual(decoded.baseSeed, UInt64.max)
        XCTAssertEqual(SaveGame.hex(0), "0000000000000000")
        XCTAssertEqual(SaveGame.hex(255), "00000000000000FF")
    }

    func testGarbageDecodesToNil() {
        XCTAssertNil(SaveCodec.decode(Data()))
        XCTAssertNil(SaveCodec.decode(Data("not json".utf8)))
        XCTAssertNil(SaveCodec.decode(Data("{}".utf8)))
        XCTAssertNil(SaveCodec.decode(Data("[1,2,3]".utf8)))
    }

    func testWrongSchemaVersionDecodesToNil() throws {
        let base = classicMidGame()
        let save = SaveGame(request: base.request, baseSeed: 7, state: base.state, elapsedSeconds: 5,
                            noteMode: false, selectedCell: nil, schemaVersion: 2)
        XCTAssertNil(SaveCodec.decode(try SaveCodec.encode(save)))
    }

    func testNegativeElapsedDecodesToNil() throws {
        let base = classicMidGame()
        let save = SaveGame(request: base.request, baseSeed: 7, state: base.state, elapsedSeconds: -1)
        XCTAssertNil(SaveCodec.decode(try SaveCodec.encode(save)))
    }

    // MARK: - Tampered JSON

    private func tamper(_ save: SaveGame, _ edit: (inout [String: Any]) -> Void) throws -> Data {
        let data = try SaveCodec.encode(save)
        var root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        edit(&root)
        return try JSONSerialization.data(withJSONObject: root)
    }

    func testUntamperedReserialisationStillDecodes() throws {
        let save = classicMidGame()
        let data = try tamper(save) { _ in }
        XCTAssertEqual(SaveCodec.decode(data), save)
    }

    func testTruncatedCellsDecodeToNil() throws {
        let data = try tamper(classicMidGame()) { root in
            guard var state = root["state"] as? [String: Any], var cells = state["cells"] as? [Any] else { return }
            cells.removeLast()
            state["cells"] = cells
            root["state"] = state
        }
        XCTAssertNil(SaveCodec.decode(data))
    }

    func testChangedGivenDecodesToNil() throws {
        let save = classicMidGame()
        var givenIndex = -1
        for i in 0..<81 where save.state.puzzle.givens[i] != 0 {
            givenIndex = i
            break
        }
        XCTAssertGreaterThanOrEqual(givenIndex, 0)
        let original = Int(save.state.puzzle.givens[givenIndex])
        let data = try tamper(save) { root in
            guard var state = root["state"] as? [String: Any], var cells = state["cells"] as? [Any],
                  var cell = cells[givenIndex] as? [String: Any] else { return }
            cell["value"] = original == 9 ? 1 : original + 1
            cells[givenIndex] = cell
            state["cells"] = cells
            root["state"] = state
        }
        XCTAssertNil(SaveCodec.decode(data))
    }

    /// Replaces keys of one encoded cell.
    private func tamperCell(_ save: SaveGame, at index: Int, _ fields: [String: Any]) throws -> Data {
        return try tamper(save) { root in
            guard var state = root["state"] as? [String: Any], var cells = state["cells"] as? [Any],
                  index >= 0, index < cells.count, var cell = cells[index] as? [String: Any] else { return }
            for (key, value) in fields {
                cell[key] = value
            }
            cells[index] = cell
            state["cells"] = cells
            root["state"] = state
        }
    }

    /// F7: hinted cells must be non-given and show their solution digit.
    func testInvalidHintedCellsDecodeToNil() throws {
        let save = classicMidGame()
        let puzzle = save.state.puzzle
        var hinted = -1
        var given = -1
        for i in 0..<81 {
            if hinted < 0 && save.state.cells[i].isHinted { hinted = i }
            if given < 0 && save.state.cells[i].isGiven { given = i }
        }
        XCTAssertGreaterThanOrEqual(hinted, 0)
        XCTAssertGreaterThanOrEqual(given, 0)
        guard hinted >= 0, given >= 0 else { return }

        // The valid hinted cell survives a plain re-serialisation.
        XCTAssertEqual(SaveCodec.decode(try tamperCell(save, at: hinted, [:])), save)

        let right = Int(puzzle.solution[hinted])
        let wrong: Int = right == 9 ? 1 : right + 1
        let wrongValue = try tamperCell(save, at: hinted, ["value": wrong])
        XCTAssertNil(SaveCodec.decode(wrongValue))

        let emptied = try tamperCell(save, at: hinted, ["value": 0])
        XCTAssertNil(SaveCodec.decode(emptied))

        let hintedGiven = try tamperCell(save, at: given, ["isHinted": true])
        XCTAssertNil(SaveCodec.decode(hintedGiven))
    }

    func testMissingKeyDecodesToNil() throws {
        let data = try tamper(classicMidGame()) { root in
            root.removeValue(forKey: "state")
        }
        XCTAssertNil(SaveCodec.decode(data))
    }
}
