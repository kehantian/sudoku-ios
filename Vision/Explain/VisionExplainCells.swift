import SwiftUI
import SudokuCore

/// The slab's reading of one `ExplainCell` (learn-infinite plan v2 §3.3.0, slice S6): what a cell of the layered board
/// draws while 讲解 is open. The shared `GameModel` and `ExplainModel` own the flow and compute the scene
/// (`ExplainModel.scene(cages:)`, once per board update in `SpatialBoardView`); this is the Vision drawing input only.
/// Classic boards have no cages, so `ExplainScene.outlined` and `secondaryOutlined` are always empty here.
struct VisionExplainCellLook: Equatable {
    /// The cell's wash, from `ExplainCell.fill`.
    enum Wash: Equatable {
        case none
        /// The player's wrong digit or a trial's dead cell.
        case wrong
        /// The cell the step fills (it also gets the 3 pt accent ring).
        case target
        case pattern
        case house
    }

    /// One candidate mark drawn in the cell.
    enum Mark: Equatable {
        case plain
        /// Kept by the step: accent, bold.
        case kept
        /// Eliminated by the step: red, struck through.
        case struck
    }

    var wash: Wash = Wash.none
    /// The digit on the board before the step (0 = empty).
    var digit: UInt8 = 0
    var isGiven: Bool = false
    /// The player's wrong digit, drawn with the slab's error treatment (the red chip); 0 = none.
    var errorDigit: UInt8 = 0
    /// The digit the step places, large in the accent colour; 0 = none.
    var placing: UInt8 = 0
    /// The 3 pt accent ring of a target cell.
    var ringed: Bool = false
    /// Not involved in the step: drawn at `VisionExplainCells.dimOpacity`.
    var dimmed: Bool = false
    /// The candidate marks by digit (index 0 = digit 1); nil = no mark. Always empty in a cell with a wrong digit.
    var marks: [Mark?] = [Mark?](repeating: nil, count: 9)

    /// Any candidate mark is drawn.
    var hasMarks: Bool {
        return marks.contains { (mark: Mark?) -> Bool in mark != nil }
    }
}

/// The mapping from the shared explain scene to the slab's cell looks (pure, tested in `VisionExplainTests`).
enum VisionExplainCells {
    /// Opacity of a dimmed cell's digits (iOS uses its theme's explain dim opacity; this is the slab's own).
    static let dimOpacity: Double = 0.35
    /// Width of the accent ring of a target cell.
    static let ringWidth: CGFloat = 3

    /// The look of one cell.
    static func look(_ cell: ExplainCell) -> VisionExplainCellLook {
        var result: VisionExplainCellLook = VisionExplainCellLook()
        switch cell.fill {
        case .wrong:
            result.wash = VisionExplainCellLook.Wash.wrong
        case .target:
            result.wash = VisionExplainCellLook.Wash.target
        case .pattern:
            result.wash = VisionExplainCellLook.Wash.pattern
        case .house:
            result.wash = VisionExplainCellLook.Wash.house
        case .none:
            result.wash = VisionExplainCellLook.Wash.none
        }
        result.ringed = cell.fill == ExplainFill.target
        result.dimmed = cell.dimmed
        result.digit = cell.value
        result.isGiven = cell.isGiven
        result.placing = cell.placing
        result.errorDigit = cell.wrongDigit
        // A wrong digit is shown with the error treatment and no candidates in that cell.
        if cell.wrongDigit == 0 && cell.value == 0 && cell.placing == 0 {
            for digit in 1...9 {
                let bit: UInt16 = UInt16(1) << UInt16(digit - 1)
                if cell.struck & bit != 0 {
                    result.marks[digit - 1] = VisionExplainCellLook.Mark.struck
                } else if cell.kept & bit != 0 {
                    result.marks[digit - 1] = VisionExplainCellLook.Mark.kept
                } else if cell.candidates & bit != 0 {
                    result.marks[digit - 1] = VisionExplainCellLook.Mark.plain
                }
            }
        }
        return result
    }

    /// The looks of the 81 cells of `scene` (missing cells look empty).
    static func looks(_ scene: ExplainScene) -> [VisionExplainCellLook] {
        var list: [VisionExplainCellLook] = []
        list.reserveCapacity(81)
        for i in 0..<81 {
            if i < scene.cells.count {
                list.append(VisionExplainCells.look(scene.cells[i]))
            } else {
                list.append(VisionExplainCellLook())
            }
        }
        return list
    }

    /// The looks of what the slab shows for `game` now: nil when 讲解 is closed. The scene is computed once per call
    /// (`ExplainModel.scene(cages: [])`, classic boards only).
    @MainActor
    static func looks(for game: GameModel) -> [VisionExplainCellLook]? {
        guard let explain = game.explain else { return nil }
        return VisionExplainCells.looks(explain.scene(cages: []))
    }

    /// The colour of a wash.
    static func washColor(_ wash: VisionExplainCellLook.Wash) -> Color {
        switch wash {
        case .none:
            return Color.clear
        case .wrong:
            return VisionPalette.error.opacity(0.20)
        case .target:
            return VisionPalette.accent.opacity(0.30)
        case .pattern:
            return VisionPalette.accent.opacity(0.16)
        case .house:
            return Color.white.opacity(0.08)
        }
    }

    /// The VoiceOver label of a cell while 讲解 is open, from the existing cell label: the digit shown (a wrong digit
    /// with 「错误」), no notes.
    static func accessibilityLabel(row: Int, col: Int, look: VisionExplainCellLook) -> String {
        if look.errorDigit != 0 {
            return S.cellLabel(row: row, col: col, value: Int(look.errorDigit), notes: [], isError: true)
        }
        return S.cellLabel(row: row, col: col, value: Int(look.digit), notes: [], isError: false)
    }
}
