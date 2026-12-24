import Foundation

/// A saved game in progress: the main slot (`current.json`) or an infinite stream's slot.
/// Schema 2 adds the optional `assisted` flag; schema-1 files (v0.1) still decode. The optional `startedAt`
/// (v0.3) is additive within schema 2: files without it decode with nil; so is the optional `updatedAt`.
public struct SaveGame: Codable, Hashable, Sendable {
    public var schemaVersion: Int
    public var request: GenerationRequest
    /// 16 upper-case hex digits (avoids 64-bit JSON number pitfalls).
    public var baseSeedHex: String
    public var state: GameState
    public var elapsedSeconds: Int
    public var noteMode: Bool
    public var selectedCell: Int?
    /// Sticky "a hint was used on this puzzle" flag (survives restart). nil in schema-1 saves.
    public var assisted: Bool?
    /// Unix seconds when the game was first shown (history). nil in saves written before v0.3.
    public var startedAt: Int?
    /// Unix seconds of this snapshot (sync plan B2: the newest save of a slot wins). nil in saves written before
    /// sync existed; additive within schema 2 and omitted from the JSON when nil.
    public var updatedAt: Int?

    public init(request: GenerationRequest, baseSeed: UInt64, state: GameState, elapsedSeconds: Int,
                noteMode: Bool = false, selectedCell: Int? = nil, assisted: Bool = false,
                startedAt: Int? = nil, schemaVersion: Int = SaveCodec.currentVersion, updatedAt: Int? = nil) {
        self.schemaVersion = schemaVersion
        self.request = request
        self.baseSeedHex = SaveGame.hex(baseSeed)
        self.state = state
        self.elapsedSeconds = elapsedSeconds
        self.noteMode = noteMode
        self.selectedCell = selectedCell
        self.assisted = assisted
        self.startedAt = startedAt
        self.updatedAt = updatedAt
    }

    /// `assisted`, or for a schema-1 save whether any hint was used.
    public var isAssisted: Bool {
        return assisted ?? (state.hintsUsed > 0)
    }

    /// The base seed parsed from `baseSeedHex`.
    public var baseSeed: UInt64? {
        return UInt64(baseSeedHex, radix: 16)
    }

    /// 16-digit, zero-padded, upper-case hex.
    public static func hex(_ value: UInt64) -> String {
        let digits = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 16 - digits.count)) + digits
    }
}

/// Versioned JSON codec for `SaveGame`. Invalid or corrupt data decodes to nil ("no saved game").
/// Schema 1 (v0.1) and 2 are read; a decoded save always reports `currentVersion` and is written as such.
public enum SaveCodec {
    public static let currentVersion: Int = 2
    public static let supportedVersions: ClosedRange<Int> = 1...2

    public static func encode(_ save: SaveGame) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(save)
    }

    public static func decode(_ data: Data) -> SaveGame? {
        guard var save = try? JSONDecoder().decode(SaveGame.self, from: data) else { return nil }
        guard isValid(save) else { return nil }
        save.schemaVersion = currentVersion
        return save
    }

    /// Structural validation of a decoded save.
    ///
    /// Minefield saves (plan §6.3, D25; same schema 2) also need: every cell value at most 2 (0 undecided, 1 mine,
    /// 2 safe) and notes 0, open cells (givens) showing 2, hinted marks equal to the answer, and undo snapshots with
    /// old values at most 2 and old notes 0. `puzzle.validate()` routes the puzzle to `MineRules.isValidPuzzle`.
    public static func isValid(_ save: SaveGame) -> Bool {
        guard supportedVersions.contains(save.schemaVersion) else { return false }
        guard save.elapsedSeconds >= 0 else { return false }
        if case .infinite(let n) = save.request.source, n < 1 { return false }
        guard save.baseSeedHex.count >= 1 && save.baseSeedHex.count <= 16, save.baseSeed != nil else { return false }
        if let selected = save.selectedCell, selected < 0 || selected >= 81 { return false }
        let state = save.state
        let puzzle = state.puzzle
        guard puzzle.mode == save.request.mode, puzzle.validate() else { return false }
        let isMinefield: Bool = puzzle.mode == .minefield
        guard state.cells.count == 81 else { return false }
        guard state.hintsUsed >= 0, state.mistakes >= 0 else { return false }
        for i in 0..<81 {
            let cell = state.cells[i]
            if cell.value > 9 || cell.notes > Board.allDigits { return false }
            let given = puzzle.givens[i]
            if cell.isGiven != (given != 0) { return false }
            if cell.isGiven && cell.value != given { return false }
            // Hints only ever fill a non-given cell with its solution digit.
            if cell.isHinted && (cell.isGiven || cell.value != puzzle.solution[i]) { return false }
            if isMinefield {
                if cell.value > MineRules.safeValue || cell.notes != 0 { return false }
                if given != 0 && cell.value != MineRules.safeValue { return false }
            }
        }
        for entry in state.undoStack {
            for change in entry.changes {
                if change.index < 0 || change.index >= 81 { return false }
                if change.oldValue > 9 || change.oldNotes > Board.allDigits { return false }
                if isMinefield && (change.oldValue > MineRules.safeValue || change.oldNotes != 0) { return false }
            }
        }
        return true
    }
}
