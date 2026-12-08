import SwiftUI
import SudokuCore

/// Colours of the lesson figures (learn-infinite plan v2 §4.3). visionOS windows have no light or dark appearance
/// and the iOS `Theme` resolves UIKit colours, so the figure board uses its own vibrancy-friendly tints over glass,
/// in the family of the spatial board (`VisionPalette`). The overlay marks keep the colours of the copied
/// `FigureMarks.draw` (accent, red).
enum VisionLearnPalette {
    /// The board square behind the cells.
    static let board: Color = Color.black.opacity(0.22)
    /// Thin cell lines and the thick box lines.
    static let cellLine: Color = Color.white.opacity(0.16)
    static let boxLine: Color = Color.white.opacity(0.55)
    /// Digits: givens, entered digits and the digit a step places, candidates (kept, struck, plain).
    static let given: Color = Color.white
    static let entered: Color = Color.accentColor
    static let placing: Color = Color.accentColor
    static let note: Color = Color.white.opacity(0.72)
    static let kept: Color = Color.accentColor
    static let struck: Color = Color.red
    static let wrongDigit: Color = Color.red
    /// The opacity of digits in cells the step does not involve (iOS `Theme.explainDimOpacity`).
    static let dimOpacity: Double = 0.35
    static let cornerRadius: CGFloat = 16

    /// The highlight of an explain role (iOS `ExplainBoardView.fillColor`): nil for `.none`.
    static func fill(_ fill: ExplainFill) -> Color? {
        switch fill {
        case .wrong:
            return Color.red.opacity(0.24)
        case .target:
            return Color.accentColor.opacity(0.36)
        case .pattern:
            return Color.accentColor.opacity(0.22)
        case .house:
            return Color.white.opacity(0.10)
        case .none:
            return nil
        }
    }
}
