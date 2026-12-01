import SwiftUI
import UIKit
import SudokuCore

/// Semantic colours and metrics (light + dark via system colours only).
enum Theme {
    static let boardBackground: Color = Color(uiColor: .systemBackground)
    static let tileBackground: Color = Color(uiColor: .secondarySystemGroupedBackground)
    static let groupedBackground: Color = Color(uiColor: .systemGroupedBackground)

    static let selectedFill: Color = Color.accentColor.opacity(0.32)
    static let sameDigitFill: Color = Color.accentColor.opacity(0.20)
    static let peerFill: Color = Color.primary.opacity(0.07)

    static let thinLine: Color = Color.primary.opacity(0.18)
    static let boxLine: Color = Color.primary.opacity(0.85)

    /// Killer cage dashes; brighter in dark mode so they read on black.
    static func cageLine(dark: Bool) -> Color {
        return dark ? Color.white.opacity(0.72) : Color.black.opacity(0.55)
    }

    /// Killer cage sums: secondary to placed digits, but high contrast in both appearances.
    static func cageSum(dark: Bool) -> Color {
        return dark ? Color.white.opacity(0.92) : Color.black.opacity(0.72)
    }

    /// Pencil marks: visibly lighter than placed digits, readable in dark mode.
    static func noteText(dark: Bool) -> Color {
        return dark ? Color.white.opacity(0.80) : Color.black.opacity(0.65)
    }

    /// Opaque board background for the given appearance (for patches drawn inside the Canvas overlay).
    @MainActor
    static func solidBoardBackground(dark: Bool) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: dark ? UIUserInterfaceStyle.dark : UIUserInterfaceStyle.light)
        return Color(uiColor: UIColor.systemBackground.resolvedColor(with: traits))
    }

    /// Highlight colour for a cell fill (`nil` = no highlight).
    static func fillColor(_ fill: CellFill) -> Color? {
        switch fill {
        case .selected:
            return selectedFill
        case .sameDigit:
            return sameDigitFill
        case .peer:
            return peerFill
        case .none:
            return nil
        }
    }

    /// Level tile fill (PLAN-v2 §3.2): completed = accent 14 %; otherwise primary 6 % (light) / white 8 % (dark).
    static func levelTileFill(completed: Bool, dark: Bool) -> Color {
        if completed {
            return Color.accentColor.opacity(0.14)
        }
        return dark ? Color.white.opacity(0.08) : Color.primary.opacity(0.06)
    }

    static let homeMaxWidth: CGFloat = 520
    static let boardCornerRadius: CGFloat = 10
}

/// Page background: the static, mode-tinted mesh of `Backgrounds.swift` (fills the safe area).
/// Call sites pass the mode explicitly (home: selected mode, levels: list mode, game: the game's mode).
struct PageBackground: View {
    let mode: GameMode
    let style: BackgroundStyle

    init(mode: GameMode, style: BackgroundStyle) {
        self.mode = mode
        self.style = style
    }

    var body: some View {
        MeshBackground(mode: mode, style: style)
    }
}
