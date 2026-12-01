import SwiftUI
import UIKit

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

    static let homeMaxWidth: CGFloat = 520
    static let boardCornerRadius: CGFloat = 10
}

/// Grouped background with a faint accent gradient so glass controls have something to refract.
struct PageBackground: View {
    var body: some View {
        ZStack {
            Theme.groupedBackground
            LinearGradient(colors: [Color.accentColor.opacity(0.10), Color.clear],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}
