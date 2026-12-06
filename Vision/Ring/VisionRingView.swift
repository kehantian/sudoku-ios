import SwiftUI
import SudokuCore

/// The digit ring (PLAN-visionos §5): nine glass beads and the notes clasp around the selected cell, in a plane
/// parallel to the board at L6. It replaces the iOS number pad (§5.7): a bead is `GameModel.input(digit:)`.
///
/// Drawn in the scene's coordinate space (a square of `metrics.sceneSide`); the container itself takes no input,
/// so cells between and around the beads stay reachable.
struct VisionRingView: View {
    let game: GameModel
    let session: VisionGameSession
    let cell: Int
    let metrics: VisionMetrics
    let reduceMotion: Bool

    /// False for the first frame, so the beads travel out from the cell when the ring opens.
    @State private var isOpen: Bool = false

    var body: some View {
        let noteMode: Bool = game.noteMode
        let state: GameState = game.state
        let value: Int = cell < state.cells.count ? Int(state.cells[cell].value) : 0
        let notes: UInt16 = cell < state.cells.count ? state.cells[cell].notes : 0
        let center: CGPoint = VisionRingGeometry.cellCenter(cell, metrics: metrics)
        let hit: CGFloat = max(metrics.beadHitSize, metrics.beadSize)
        ZStack(alignment: .topLeading) {
            ForEach(VisionRingSlot.all, id: \.self) { (slot: VisionRingSlot) in
                let target: CGPoint = VisionRingGeometry.slotCenter(slot, cell: cell, metrics: metrics)
                // With Reduce Motion the beads cross-fade in place, with no travel (§5.6).
                let point: CGPoint = (isOpen || reduceMotion) ? target : center
                slotView(slot, noteMode: noteMode, state: state, value: value, notes: notes)
                    .frame(width: hit, height: hit)
                    .opacity(isOpen ? 1 : 0)
                    .offset(x: point.x - hit / 2, y: point.y - hit / 2)
                    .animation(openAnimation(order: VisionRingView.order(slot)), value: isOpen)
            }
        }
        .frame(width: metrics.sceneSide, height: metrics.sceneSide, alignment: .topLeading)
        .offset(z: metrics.depth(metrics.zRing))
        // The ring glides to another empty cell as one object (§5.3).
        .animation(reduceMotion ? nil : Animation.spring(duration: 0.25), value: cell)
        .onAppear {
            isOpen = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) {
            session.closeRing()
        }
        .accessibilityIdentifier("vision_ring")
    }

    /// Clockwise order from digit 1 (0) to digit 9 (8), the clasp last: the slight stagger of the opening (§5.6).
    static func order(_ slot: VisionRingSlot) -> Int {
        switch slot {
        case .digit(let d):
            return d - 1
        case .clasp:
            return 9
        }
    }

    /// About 200 ms with a spring and a slight clockwise stagger; a plain fade with Reduce Motion.
    private func openAnimation(order: Int) -> Animation {
        if reduceMotion {
            return Animation.easeInOut(duration: 0.15)
        }
        return Animation.spring(duration: metrics.ringOpenSeconds).delay(Double(order) * 0.012)
    }

    @ViewBuilder
    private func slotView(_ slot: VisionRingSlot, noteMode: Bool, state: GameState, value: Int,
                          notes: UInt16) -> some View {
        switch slot {
        case .digit(let digit):
            let remaining: Int = state.remaining(of: UInt8(clamping: digit))
            VisionBeadView(digit: digit, remaining: remaining, noteMode: noteMode,
                           isOn: VisionRingRules.beadOn(digit: digit, value: value, notes: notes,
                                                        noteMode: noteMode),
                           isEnabled: VisionRingRules.beadEnabled(remaining: remaining, noteMode: noteMode),
                           metrics: metrics, action: { session.tapBead(digit) })
        case .clasp:
            VisionClaspView(noteMode: noteMode, metrics: metrics, action: { session.toggleNotes() })
        }
    }
}

/// One bead: a glass disc with its digit, and on its rim one segment per digit still to place (§5.2). Entry mode:
/// solid; note mode: hollow with the pencil tint, filled when the digit is pencilled in the cell (§5.4). An
/// exhausted digit loses its segments and dims; it is disabled for entries and enabled for notes, as on the iOS pad.
struct VisionBeadView: View {
    let digit: Int
    let remaining: Int
    let noteMode: Bool
    let isOn: Bool
    let isEnabled: Bool
    let metrics: VisionMetrics
    let action: () -> Void

    var body: some View {
        let tint: Color = noteMode ? VisionPalette.note : VisionPalette.accent
        let hit: CGFloat = max(metrics.beadHitSize, metrics.beadSize)
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(fill(tint))
                if noteMode {
                    Circle()
                        .strokeBorder(tint.opacity(0.55), lineWidth: 1.5)
                        .padding(5)
                }
                Text(verbatim: String(digit))
                    .font(.system(size: metrics.beadSize * 0.46, weight: noteMode ? .regular : .semibold,
                                  design: .rounded))
                    .foregroundStyle(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.primary))
                VisionRimSegments(count: VisionRingRules.rimSegments(remaining: remaining))
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            .frame(width: metrics.beadSize, height: metrics.beadSize)
            .glassBackgroundEffect(in: Circle())
            .frame(width: hit, height: hit)
            .contentShape(Circle())
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.lift)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? (remaining == 0 ? 0.6 : 1) : 0.35)
        .accessibilityLabel(String(digit))
        .accessibilityValue(String(remaining))
        .accessibilityAddTraits(isOn ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityIdentifier("vision_bead_" + String(digit))
    }

    private func fill(_ tint: Color) -> Color {
        if isOn {
            return tint.opacity(0.85)
        }
        return noteMode ? Color.clear : Color.white.opacity(0.16)
    }
}

/// The notes clasp at 6 o'clock (§5.2, §5.4): mirrors the 「笔记」 toggle of the bottom ornament, bound to the same
/// `GameModel.noteMode`.
struct VisionClaspView: View {
    let noteMode: Bool
    let metrics: VisionMetrics
    let action: () -> Void

    var body: some View {
        let hit: CGFloat = max(metrics.beadHitSize, metrics.beadSize)
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(noteMode ? VisionPalette.note.opacity(0.85) : Color.clear)
                Circle()
                    .strokeBorder(VisionPalette.note.opacity(0.7), lineWidth: 2)
                    .padding(3)
                Image(systemName: "pencil")
                    .font(.system(size: metrics.beadSize * 0.42, weight: .semibold))
                    .foregroundStyle(noteMode ? AnyShapeStyle(Color.black.opacity(0.8))
                                              : AnyShapeStyle(HierarchicalShapeStyle.primary))
            }
            .frame(width: metrics.beadSize, height: metrics.beadSize)
            .glassBackgroundEffect(in: Circle())
            .frame(width: hit, height: hit)
            .contentShape(Circle())
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.lift)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.notes)
        .accessibilityAddTraits(noteMode ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityIdentifier("vision_ring_clasp")
    }
}

/// Up to nine short arcs around a bead's rim, clockwise from 12 o'clock: one per digit still to place.
struct VisionRimSegments: Shape {
    var count: Int

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        let segments: Int = min(9, max(0, count))
        guard segments > 0 else { return path }
        let radius: CGFloat = min(rect.width, rect.height) / 2 - 2.5
        let center: CGPoint = CGPoint(x: rect.midX, y: rect.midY)
        for k in 0..<segments {
            // Nine places of 40 degrees, each a 26 degree arc centred in its place.
            let startDegrees: Double = -90 + Double(k) * 40 + 7
            let endDegrees: Double = startDegrees + 26
            let startRadians: Double = startDegrees * Double.pi / 180
            path.move(to: CGPoint(x: center.x + radius * CGFloat(cos(startRadians)),
                                  y: center.y + radius * CGFloat(sin(startRadians))))
            path.addArc(center: center, radius: radius, startAngle: Angle.degrees(startDegrees),
                        endAngle: Angle.degrees(endDegrees), clockwise: false)
        }
        return path
    }
}
