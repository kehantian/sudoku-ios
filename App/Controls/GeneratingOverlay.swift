import SwiftUI

/// Glass progress capsule shown while a puzzle is generated (materialises inside its glass group).
struct GeneratingOverlay: View {
    var body: some View {
        GlassGroup {
            capsule
        }
    }

    private var capsule: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(S.generating)
                .font(.headline)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassSurface()
        .glassMaterialize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("generating")
    }
}
