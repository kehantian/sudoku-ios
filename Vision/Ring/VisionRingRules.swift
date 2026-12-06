import Foundation

/// What the ring needs to know about a cell (taken from the shared `GameState`; see `VisionRingRules.facts`).
struct VisionCellFacts: Equatable {
    /// Not a given and not a hinted cell.
    let isEditable: Bool
    /// 0 = empty.
    let value: Int

    var isEmpty: Bool {
        return value == 0
    }
}

/// What a pinch on a cell does to the selection and the ring.
struct VisionCellTapResult: Equatable {
    /// The cell to pass to `GameModel.select`, nil when the selection stays as it is.
    let select: Int?
    /// The cell the ring is open on afterwards, nil = closed.
    let ringCell: Int?
}

/// The digit ring's behaviour as pure functions (PLAN-visionos §5.1, §5.3, §5.4). The views call these and then the
/// shared `GameModel`; nothing here touches the model. Unit-tested in `VisionRingRulesTests`.
enum VisionRingRules {
    /// A pinch on cell `cell`.
    /// - Given or hinted cell: selection only, the ring closes (§5.1).
    /// - Empty editable cell: the ring opens on it, or glides to it when it is open elsewhere; a pinch on the cell
    ///   the ring is already open on closes it (§5.3). The selection stays: iOS never deselects.
    /// - Cell the player filled, entry mode: the first pinch selects with no ring; a pinch on the selected cell
    ///   opens the ring, and another closes it (KT decision D6).
    /// - Cell the player filled, note mode: no ring (§5.4: iOS ignores note input on a filled cell).
    static func tapCell(_ cell: Int, facts: VisionCellFacts, selected: Int?, ringCell: Int?,
                        noteMode: Bool) -> VisionCellTapResult {
        let select: Int? = selected == cell ? nil : cell
        if !facts.isEditable {
            return VisionCellTapResult(select: select, ringCell: nil)
        }
        if ringCell == cell {
            return VisionCellTapResult(select: select, ringCell: nil)
        }
        if facts.isEmpty {
            return VisionCellTapResult(select: select, ringCell: cell)
        }
        if noteMode {
            return VisionCellTapResult(select: select, ringCell: nil)
        }
        if selected == cell {
            return VisionCellTapResult(select: nil, ringCell: cell)
        }
        return VisionCellTapResult(select: select, ringCell: nil)
    }

    /// A bead can be pinched: an exhausted digit is disabled for entries and enabled for notes, the iOS number pad's
    /// rule exactly (`NumberPad`: `remaining == 0 && !noteMode`), with no exception for the cell's own digit.
    static func beadEnabled(remaining: Int, noteMode: Bool) -> Bool {
        return remaining > 0 || noteMode
    }

    /// Rim segments of a bead: how many of the digit are still to place, 0...9 (§5.2).
    static func rimSegments(remaining: Int) -> Int {
        return min(9, max(0, remaining))
    }

    /// The bead shows as "on": in note mode the digit is pencilled in the cell; in entry mode it is the cell's digit.
    static func beadOn(digit: Int, value: Int, notes: UInt16, noteMode: Bool) -> Bool {
        guard digit >= 1, digit <= 9 else { return false }
        if noteMode {
            return value == 0 && notes & (UInt16(1) << UInt16(digit - 1)) != 0
        }
        return value == digit
    }

    /// The ring after a bead pinch (`GameModel.input(digit:)` already ran; `facts` is the cell afterwards).
    /// Entry mode: a placed digit closes the ring; the same digit pinched again cleared the cell and the ring stays
    /// open (§5.3). Note mode: the ring stays open for several marks (§5.4).
    static func ringAfterBead(ringCell: Int?, facts: VisionCellFacts, noteMode: Bool) -> Int? {
        guard let cell = ringCell else { return nil }
        if noteMode {
            return facts.isEmpty && facts.isEditable ? cell : nil
        }
        return facts.isEmpty ? cell : nil
    }

    /// The ring after the note mode changed (ornament toggle or clasp) while it is open: it stays on an empty cell
    /// and changes look in place; on a filled cell it closes when note mode comes on (§5.4).
    static func ringAfterModeChange(ringCell: Int?, facts: VisionCellFacts?, noteMode: Bool) -> Int? {
        guard let cell = ringCell, let cellFacts = facts, cellFacts.isEditable else { return nil }
        if noteMode && !cellFacts.isEmpty {
            return nil
        }
        return cell
    }

    /// Undo, erase, hint, completion, restart and an inactive window all close the ring (§5.3).
    static func ringAfterAction() -> Int? {
        return nil
    }

    /// The cell a `-vision-ring` debug launch opens the ring on (CI board screenshots): an empty editable cell, by
    /// preference. `.selected`: the selected cell if it qualifies, else the one nearest the board's centre.
    /// `.corner`: the one nearest a corner (ties: lowest index), which shows the ring reaching into the halo.
    /// `.cell(i)`: that cell if it qualifies, else as `.selected`. nil when the board has no empty editable cell.
    static func debugRingCell(_ request: VisionRingRequest, selected: Int?, facts: [VisionCellFacts]) -> Int? {
        func qualifies(_ i: Int) -> Bool {
            return i >= 0 && i < facts.count && facts[i].isEditable && facts[i].isEmpty
        }
        func nearest(to targets: [(row: Int, col: Int)]) -> Int? {
            var best: Int? = nil
            var bestDistance: Int = Int.max
            for i in 0..<min(81, facts.count) where qualifies(i) {
                let row: Int = i / 9
                let col: Int = i % 9
                var distance: Int = Int.max
                for target in targets {
                    let dr: Int = row - target.row
                    let dc: Int = col - target.col
                    distance = min(distance, dr * dr + dc * dc)
                }
                if distance < bestDistance {
                    bestDistance = distance
                    best = i
                }
            }
            return best
        }
        switch request {
        case .corner:
            return nearest(to: [(row: 0, col: 0), (row: 0, col: 8), (row: 8, col: 0), (row: 8, col: 8)])
        case .cell(let i):
            if qualifies(i) { return i }
        case .selected:
            break
        }
        if let s = selected, qualifies(s) { return s }
        return nearest(to: [(row: 4, col: 4)])
    }
}

/// Value of the Vision-only debug launch argument `-vision-ring auto|corner|<0...80>` (`VisionLaunchOptions`).
enum VisionRingRequest: Equatable {
    case selected
    case corner
    case cell(Int)
}
