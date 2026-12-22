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
        for version in [99, 0] {
            let save = SaveGame(request: base.request, baseSeed: 7, state: base.state, elapsedSeconds: 5,
                                noteMode: false, selectedCell: nil, schemaVersion: version)
            XCTAssertNil(SaveCodec.decode(try SaveCodec.encode(save)), "schemaVersion \(version)")
        }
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

    // MARK: - Schema 2 (v0.2)

    /// The encoded save as a v0.1 build would have written it: no `assisted`, `schemaVersion` 1.
    private func v1Data(_ save: SaveGame) throws -> Data {
        return try tamper(save) { root in
            root.removeValue(forKey: "assisted")
            root["schemaVersion"] = 1
        }
    }

    func testV1SaveDecodes() throws {
        let save = classicMidGame()
        XCTAssertEqual(save.schemaVersion, 2)
        let decoded = try XCTUnwrap(SaveCodec.decode(try v1Data(save)))
        XCTAssertEqual(decoded.schemaVersion, 2)
        XCTAssertEqual(decoded.schemaVersion, SaveCodec.currentVersion)
        XCTAssertNil(decoded.assisted)
        // Derived from hintsUsed (classicMidGame used one hint).
        XCTAssertTrue(decoded.isAssisted)
        var expected = save
        expected.assisted = nil
        XCTAssertEqual(decoded, expected)
        XCTAssertEqual(decoded.state, save.state)
        XCTAssertEqual(decoded.request, save.request)
        XCTAssertEqual(decoded.baseSeedHex, save.baseSeedHex)
        XCTAssertEqual(decoded.elapsedSeconds, save.elapsedSeconds)
        XCTAssertEqual(decoded.noteMode, save.noteMode)
        XCTAssertEqual(decoded.selectedCell, save.selectedCell)
        // Re-saving writes schema 2.
        let again = try XCTUnwrap(try JSONSerialization.jsonObject(with: try SaveCodec.encode(decoded)) as? [String: Any])
        XCTAssertEqual(again["schemaVersion"] as? Int, 2)
    }

    /// A schema-1 `current.json` in the exact shape v0.1's encoder wrote (sorted keys), for the game
    /// built by `v1LiteralGame()`. Generated by `scratch/v2/b2_v1_literal.py` from `SamplePuzzles`.
    private static let v1Literal: String = #"{"baseSeedHex":"0123456789ABCDEF","elapsedSeconds":312,"noteMode":true,"request":{"difficulty":{"preset":{"_0":"easy"}},"mode":"classic","source":{"kind":"level","level":3}},"schemaVersion":1,"selectedCell":12,"state":{"cells":[{"isGiven":true,"isHinted":false,"notes":0,"value":1},{"isGiven":false,"isHinted":false,"notes":0,"value":8},{"isGiven":false,"isHinted":false,"notes":0,"value":9},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":37,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":1},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":8},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":2},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":true,"isHinted":false,"notes":0,"value":8},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":9},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":7},{"isGiven":true,"isHinted":false,"notes":0,"value":4},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":3},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":1},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":9},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":5},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":6},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":false,"isHinted":false,"notes":0,"value":0},{"isGiven":true,"isHinted":false,"notes":0,"value":1}],"hintsUsed":0,"mistakes":1,"puzzle":{"cages":[],"givens":[1,0,0,3,0,0,0,2,0,2,0,4,0,0,5,0,3,0,0,6,5,0,1,2,0,0,0,8,4,0,0,2,0,0,0,0,0,0,0,6,0,4,0,0,0,0,0,0,0,3,0,0,6,8,0,0,0,9,5,0,7,4,0,0,3,0,1,0,0,6,0,9,0,5,0,0,0,6,0,0,1],"mode":"classic","solution":[1,8,9,3,6,7,5,2,4,2,7,4,8,9,5,1,3,6,3,6,5,4,1,2,8,9,7,8,4,6,5,2,1,9,7,3,7,9,3,6,8,4,2,1,5,5,2,1,7,3,9,4,6,8,6,1,8,9,5,3,7,4,2,4,3,2,1,7,8,6,5,9,9,5,7,2,4,6,3,8,1]},"undoStack":[{"changes":[{"index":4,"oldNotes":0,"oldValue":0}]}]}}"#

    /// classicFixture; cells 1 and 2 filled correctly; notes {1,3,6} on cell 6; a wrong 5 in cell 4
    /// (one undo entry, one mistake); level 3 of classic/easy, 312 s, note mode on, cell 12 selected.
    private func v1LiteralGame() -> SaveGame {
        let p = SamplePuzzles.classicFixture
        var s = GameState(puzzle: p)
        s.fillCorrect([1, 2])
        s.setNotes(37, at: 6)
        s.setValue(5, at: 4, countMistake: true)
        let request = GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(3))
        return SaveGame(request: request, baseSeed: 0x0123_4567_89AB_CDEF, state: s, elapsedSeconds: 312,
                        noteMode: true, selectedCell: 12)
    }

    func testV1LiteralDecodes() throws {
        let decoded = try XCTUnwrap(SaveCodec.decode(Data(SaveCodecTests.v1Literal.utf8)))
        XCTAssertEqual(decoded.schemaVersion, 2)
        XCTAssertNil(decoded.assisted)
        XCTAssertFalse(decoded.isAssisted)
        XCTAssertEqual(decoded.request, GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(3)))
        XCTAssertEqual(decoded.baseSeed, UInt64(0x0123_4567_89AB_CDEF))
        XCTAssertEqual(decoded.elapsedSeconds, 312)
        XCTAssertTrue(decoded.noteMode)
        XCTAssertEqual(decoded.selectedCell, 12)
        XCTAssertEqual(decoded.state.mistakes, 1)
        XCTAssertEqual(decoded.state.hintsUsed, 0)
        XCTAssertEqual(decoded.state.cells[4].value, 5)
        XCTAssertEqual(decoded.state.cells[6].notes, 37)
        XCTAssertEqual(decoded.state.undoStack, [UndoEntry(changes: [CellChange(index: 4, oldValue: 0, oldNotes: 0)])])
        XCTAssertEqual(decoded.state.puzzle, SamplePuzzles.classicFixture)
        var expected = v1LiteralGame()
        expected.assisted = nil
        XCTAssertEqual(decoded, expected)
    }

    func testV1LiteralMatchesEncoderShape() throws {
        let data = try v1Data(v1LiteralGame())
        let object = try JSONSerialization.jsonObject(with: data)
        let printable = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        print("[v1-shape] " + String(decoding: printable, as: UTF8.self))
        let encoded = try XCTUnwrap(object as? NSDictionary)
        let literalObject = try JSONSerialization.jsonObject(with: Data(SaveCodecTests.v1Literal.utf8))
        let literal = try XCTUnwrap(literalObject as? NSDictionary)
        XCTAssertEqual(encoded, literal)
    }

    func testAssistedRoundTrip() throws {
        let base = classicMidGame()
        // New saves store the flag explicitly; an explicit false wins over hintsUsed > 0.
        XCTAssertEqual(base.assisted, false)
        XCTAssertFalse(base.isAssisted)
        let plain = try XCTUnwrap(SaveCodec.decode(try SaveCodec.encode(base)))
        XCTAssertEqual(plain.assisted, false)
        XCTAssertFalse(plain.isAssisted)

        let save = SaveGame(request: base.request, baseSeed: 9, state: base.state, elapsedSeconds: 60,
                            noteMode: false, selectedCell: 3, assisted: true)
        let data = try SaveCodec.encode(save)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["assisted"] as? Bool, true)
        let decoded = try XCTUnwrap(SaveCodec.decode(data))
        XCTAssertEqual(decoded, save)
        XCTAssertEqual(decoded.assisted, true)
        XCTAssertTrue(decoded.isAssisted)
    }

    private func infiniteSave(index: Int) -> SaveGame {
        let base = classicMidGame()
        let request = GenerationRequest(mode: .classic, difficulty: .preset(.medium), source: .infinite(index))
        return SaveGame(request: request, baseSeed: 0xFEED, state: base.state, elapsedSeconds: 75,
                        noteMode: false, selectedCell: 40, assisted: true)
    }

    func testInfiniteSaveRoundTrip() throws {
        let save = infiniteSave(index: 12)
        let data = try SaveCodec.encode(save)
        let decoded = try XCTUnwrap(SaveCodec.decode(data))
        XCTAssertEqual(decoded, save)
        XCTAssertEqual(decoded.request.source, .infinite(12))
        XCTAssertEqual(decoded.request.difficulty, .preset(.medium))
        XCTAssertEqual(try SaveCodec.encode(decoded), data)

        let custom = GenerationRequest(mode: .classic, difficulty: .customClassic(ClassicCustom(clues: 30, maxTechnique: 4)),
                                       source: .infinite(3))
        let customSave = SaveGame(request: custom, baseSeed: 1, state: save.state, elapsedSeconds: 0)
        XCTAssertEqual(SaveCodec.decode(try SaveCodec.encode(customSave)), customSave)
    }

    // MARK: - startedAt (v0.3, still schema 2)

    /// A schema-2 save in the exact shape v0.2's encoder wrote (sorted keys, `assisted`, no `startedAt`):
    /// the pinned v0.1 literal with `"assisted":false` added and `schemaVersion` 2.
    private static var v2LiteralWithoutStartedAt: String {
        return SaveCodecTests.v1Literal
            .replacingOccurrences(of: #"{"baseSeedHex":"#, with: #"{"assisted":false,"baseSeedHex":"#)
            .replacingOccurrences(of: #""schemaVersion":1,"#, with: #""schemaVersion":2,"#)
    }

    func testSchema2LiteralWithoutStartedAtDecodes() throws {
        let literal: String = SaveCodecTests.v2LiteralWithoutStartedAt
        XCTAssertTrue(literal.hasPrefix(#"{"assisted":false,"baseSeedHex":"0123456789ABCDEF","#))
        XCTAssertTrue(literal.contains(#""schemaVersion":2,"#))
        XCTAssertFalse(literal.contains("startedAt"))
        let decoded = try XCTUnwrap(SaveCodec.decode(Data(literal.utf8)))
        XCTAssertEqual(decoded.schemaVersion, 2)
        XCTAssertNil(decoded.startedAt)
        XCTAssertEqual(decoded.assisted, false)
        XCTAssertEqual(decoded, v1LiteralGame())
        // Re-encoding a save without a start date writes no `startedAt` key (same bytes as v0.2).
        let again = try XCTUnwrap(try JSONSerialization.jsonObject(with: try SaveCodec.encode(decoded)) as? [String: Any])
        XCTAssertNil(again["startedAt"])
        XCTAssertEqual(again["schemaVersion"] as? Int, 2)
    }

    func testSchema2LiteralWithoutUpdatedAtDecodes() throws {
        let literal = SaveCodecTests.v2LiteralWithoutStartedAt
            .replacingOccurrences(of: #""state":{"#, with: #""startedAt":1795880000,"state":{"#)
        let data = Data(literal.utf8)
        let decoded = try XCTUnwrap(SaveCodec.decode(data))
        XCTAssertEqual(decoded.schemaVersion, 2)
        XCTAssertEqual(decoded.startedAt, 1_795_880_000)
        XCTAssertNil(decoded.updatedAt)
        XCTAssertEqual(try SaveCodec.encode(decoded), data)
    }

    func testStartedAtRoundTrip() throws {
        let base = classicMidGame()
        XCTAssertNil(base.startedAt)
        let save = SaveGame(request: base.request, baseSeed: 11, state: base.state, elapsedSeconds: 90,
                            noteMode: false, selectedCell: 5, assisted: false, startedAt: 1_795_880_000)
        XCTAssertEqual(save.schemaVersion, SaveCodec.currentVersion)
        XCTAssertEqual(SaveCodec.currentVersion, 2)
        let data = try SaveCodec.encode(save)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["startedAt"] as? Int, 1_795_880_000)
        XCTAssertEqual(root["schemaVersion"] as? Int, 2)
        let decoded = try XCTUnwrap(SaveCodec.decode(data))
        XCTAssertEqual(decoded, save)
        XCTAssertEqual(decoded.startedAt, 1_795_880_000)
        XCTAssertEqual(try SaveCodec.encode(decoded), data)
        // A schema-1 file with the key (never written, but harmless) also keeps it.
        let v1 = try tamper(save) { root in
            root.removeValue(forKey: "assisted")
            root["schemaVersion"] = 1
        }
        XCTAssertEqual(SaveCodec.decode(v1)?.startedAt, 1_795_880_000)
    }

    func testInfiniteIndexZeroDecodesToNil() throws {
        XCTAssertNotNil(SaveCodec.decode(try SaveCodec.encode(infiniteSave(index: 1))))
        XCTAssertNil(SaveCodec.decode(try SaveCodec.encode(infiniteSave(index: 0))))
        XCTAssertNil(SaveCodec.decode(try SaveCodec.encode(infiniteSave(index: -3))))
    }
}
