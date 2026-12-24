import SwiftUI

/// Glass progress capsule 「生成中」 over the empty board while a puzzle is generated. `visible` comes from
/// `QuietProgress` (polish P6, B1), so a puzzle that is ready within 0.3 s never shows it; then it materialises as
/// glass, or is there at once when `motion` (`BoardMotion.isOn`) is off. It fills the board it is laid over.
struct GeneratingOverlay: View {
    let visible: Bool
    let motion: Bool

    var body: some View {
        GlassCapsuleSlot(id: visible ? 1 : nil, motion: motion) {
            capsule
        }
        .allowsHitTesting(false)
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
