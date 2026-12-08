import SwiftUI

/// The debug tuning panel (PLAN-visionos risk R2), debug builds only: KT adjusts ring radius, bead size and the
/// layer gaps live on the device and reports the numbers. It edits `VisionTuning.metrics`, a copy of the one
/// metrics file (`VisionMetrics`). Closed at launch; the slider button in the top ornament opens it. Its labels are
/// developer text, not user-facing copy, and do not exist in release builds.
///
/// S6 (learn-infinite plan v2 §3.3.4): the 讲解 panel owns the trailing edge. While it shows (`suppressed`) the tuning
/// panel is hidden; its toggle state is kept, so it comes back when 讲解 closes.
struct VisionTuningOrnament: ViewModifier {
    let tuning: VisionTuning
    var suppressed: Bool = false

    func body(content: Content) -> some View {
        #if DEBUG
        return content
            .ornament(visibility: tuning.showsPanel && !suppressed ? Visibility.visible : Visibility.hidden,
                      attachmentAnchor: .scene(UnitPoint.trailing)) {
                VisionTuningPanel(tuning: tuning)
            }
        #else
        return content
        #endif
    }
}

#if DEBUG
struct VisionTuningPanel: View {
    @Bindable var tuning: VisionTuning

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Tuning (debug)")
                .font(.headline)
            row("ring radius", value: $tuning.metrics.ringRadius, range: 84...128)
            row("bead size", value: $tuning.metrics.beadSize, range: 44...60)
            row("ornament gap", value: $tuning.metrics.ornamentGap, range: 0...140)
            row("depth scale", value: $tuning.metrics.depthScale, range: 0...2.5)
            row("z plates", value: $tuning.metrics.zPlates, range: 0...20)
            row("z entries", value: $tuning.metrics.zEntries, range: 0...40)
            row("z selection", value: $tuning.metrics.zSelection, range: 0...60)
            row("z notices", value: $tuning.metrics.zNotices, range: 0...80)
            row("z ring", value: $tuning.metrics.zRing, range: 0...100)
            row("z modal", value: $tuning.metrics.zModal, range: 0...140)
            HStack {
                Button {
                    tuning.reset()
                } label: {
                    Text(verbatim: "Reset")
                }
                Button {
                    tuning.showsPanel = false
                } label: {
                    Text(verbatim: "Close")
                }
            }
        }
        .padding(24)
        .frame(width: 360)
        .glassBackgroundEffect()
        .accessibilityIdentifier("vision_tuning_panel")
    }

    private func row(_ name: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name + "  " + String(format: "%.1f", Double(value.wrappedValue)))
                .font(.callout)
                .monospacedDigit()
            Slider(value: value, in: range)
        }
    }
}
#endif
