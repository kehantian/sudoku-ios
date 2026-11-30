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
    static let cageLine: Color = Color.primary.opacity(0.55)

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
