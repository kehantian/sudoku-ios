import SwiftUI

/// Glass progress capsule shown while a puzzle is generated.
struct GeneratingOverlay: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(S.generating)
                .font(.headline)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("generating")
    }
}
