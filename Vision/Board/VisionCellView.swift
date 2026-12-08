import SwiftUI
import SudokuCore

/// Colours of the spatial board. visionOS windows have no light or dark appearance, so these are vibrancy-friendly
/// tints over glass, not the iOS theme (PLAN-visionos §7.3).
enum VisionPalette {
    static let accent: Color = Color.accentColor
    static let error: Color = Color.red
    /// Pencil tint: note mode on the ring, the clasp and the selected cell's rim (§5.4).
    static let note: Color = Color.yellow
    static let plate: Color = Color.white.opacity(0.10)
    static let hairline: Color = Color.white.opacity(0.14)
    static let peerWash: Color = Color.white.opacity(0.10)
    static let sameDigitWash: Color = Color.accentColor.opacity(0.28)
    static let selectedWash: Color = Color.accentColor.opacity(0.20)
}

/// One cell of the layered board (§4.3): a standard button (gaze and pinch, direct touch, Dwell Control, VoiceOver)
/// whose label stacks the cell's pieces at their depths. The button itself sits on the box plate (L1); the peer
/// wash (L2), the entry chip (L3) and the selection rim (L4) are brought forward from there.
///
/// Compared by value (`CellDisplay` and the few flags below), so unchanged cells are skipped (risk R6).
struct VisionCellView: View, Equatable {
    let display: CellDisplay
    let metrics: VisionMetrics
    /// Note mode is on: the selected cell's rim takes the pencil tint (§5.4).
    let noteMode: Bool
    let reduceMotion: Bool
    /// 讲解 is open (learn-infinite plan v2 §3.3.0, slice S6): the cell draws this look of the explain scene instead of
    /// the game's own pieces, and the board ignores its taps. nil: the ordinary cell.
    var explain: VisionExplainCellLook? = nil
    let action: () -> Void

    /// Advances by one per shake of a wrong entry (§5.5).
    @State private var shakes: CGFloat = 0

    nonisolated static func == (a: VisionCellView, b: VisionCellView) -> Bool {
        return a.display == b.display && a.metrics == b.metrics && a.noteMode == b.noteMode
            && a.reduceMotion == b.reduceMotion && a.explain == b.explain
    }

    var body: some View {
        if let look = explain {
            explainBody(look)
        } else {
            playBody
        }
    }

    /// The ordinary cell.
    private var playBody: some View {
        Button(action: action) {
            ZStack {
                Rectangle()
                    .strokeBorder(VisionPalette.hairline, lineWidth: 0.5)
                wash
                    .offset(z: metrics.depth(metrics.zPeerWash - metrics.zPlates))
                flatContent
                chip
                if display.isSelected {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(noteMode ? VisionPalette.note : VisionPalette.accent, lineWidth: 3)
                        .padding(2)
                        .scaleEffect(1.04)
                        .offset(z: metrics.depth(metrics.zSelection - metrics.zPlates))
                }
            }
            .frame(width: metrics.cellSide, height: metrics.cellSide)
            .contentShape(Rectangle())
            .contentShape(.hoverEffect, Rectangle())
            .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(S.cellLabel(row: display.row, col: display.col, value: Int(display.value),
                                        notes: display.noteDigits, isError: display.isError))
        .accessibilityAddTraits(display.isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .accessibilityIdentifier("vision_cell_" + String(display.index))
        .onChange(of: errorKey) { _, _ in
            // A wrong entry shakes briefly; with Reduce Motion it does not (§5.5, §5.6).
            if display.isError && !reduceMotion {
                withAnimation(.linear(duration: 0.35)) {
                    shakes += 1
                }
            }
        }
    }

    // MARK: - 讲解 (S6)

    /// The cell while 讲解 is open: flat on its plate, no button (the board ignores taps), the explain look's wash,
    /// digit, wrong digit (the red chip of the error treatment), placing digit, candidate marks and the 3 pt accent
    /// ring of a target cell. A cell the step does not involve is dimmed.
    private func explainBody(_ look: VisionExplainCellLook) -> some View {
        ZStack {
            Rectangle()
                .strokeBorder(VisionPalette.hairline, lineWidth: 0.5)
            Rectangle()
                .fill(VisionExplainCells.washColor(look.wash))
                .offset(z: metrics.depth(metrics.zPeerWash - metrics.zPlates))
            explainContent(look)
                .opacity(look.dimmed ? VisionExplainCells.dimOpacity : 1)
            if look.ringed {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(VisionPalette.accent, lineWidth: VisionExplainCells.ringWidth)
                    .padding(2)
                    .offset(z: metrics.depth(metrics.zSelection - metrics.zPlates))
            }
        }
        .frame(width: metrics.cellSide, height: metrics.cellSide)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(VisionExplainCells.accessibilityLabel(row: display.row, col: display.col, look: look))
        .accessibilityIdentifier("vision_cell_" + String(display.index))
    }

    @ViewBuilder
    private func explainContent(_ look: VisionExplainCellLook) -> some View {
        if look.errorDigit != 0 {
            // The slab's error treatment: the red chip.
            Text(verbatim: String(look.errorDigit))
                .font(.system(size: metrics.cellSide * 0.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white)
                .frame(width: metrics.cellSide - 14, height: metrics.cellSide - 14)
                .background {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(VisionPalette.error.opacity(0.88))
                        .shadow(color: VisionPalette.error.opacity(0.75), radius: 9)
                }
                .offset(z: metrics.depth(metrics.zEntries + metrics.zEntryLift / 2 - metrics.zPlates))
        } else if look.placing != 0 {
            Text(verbatim: String(look.placing))
                .font(.system(size: metrics.cellSide * 0.56, weight: .bold, design: .rounded))
                .foregroundStyle(VisionPalette.accent)
                .offset(z: metrics.depth(metrics.zEntries - metrics.zPlates))
        } else if look.digit != 0 {
            Text(verbatim: String(look.digit))
                .font(.system(size: metrics.cellSide * 0.52, weight: look.isGiven ? .bold : .medium,
                              design: .rounded))
                .foregroundStyle(.primary)
        } else if look.hasMarks {
            explainMarks(look)
        }
    }

    /// The candidate marks in the fixed 3 x 3 grid: kept in the accent colour and bold, struck in red with a line
    /// through, the others small and secondary.
    private func explainMarks(_ look: VisionExplainCellLook) -> some View {
        let side: CGFloat = (metrics.cellSide - 10) / 3
        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { (row: Int) in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { (col: Int) in
                        let digit: Int = row * 3 + col + 1
                        markText(digit: digit, mark: look.marks[digit - 1], side: side)
                            .frame(width: side, height: side)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func markText(digit: Int, mark: VisionExplainCellLook.Mark?, side: CGFloat) -> some View {
        if let kind = mark {
            switch kind {
            case .kept:
                Text(verbatim: String(digit))
                    .font(.system(size: side * 0.78, weight: .bold, design: .rounded))
                    .foregroundStyle(VisionPalette.accent)
            case .struck:
                Text(verbatim: String(digit))
                    .font(.system(size: side * 0.72, weight: .regular, design: .rounded))
                    .strikethrough(true, color: VisionPalette.error)
                    .foregroundStyle(VisionPalette.error)
            case .plain:
                Text(verbatim: String(digit))
                    .font(.system(size: side * 0.72, weight: .light, design: .rounded))
                    .foregroundStyle(HierarchicalShapeStyle.secondary)
            }
        } else {
            Text(verbatim: " ")
                .font(.system(size: side * 0.72, weight: .light, design: .rounded))
        }
    }

    /// Changes whenever the digit or its error state changes.
    private var errorKey: Int {
        return Int(display.value) * 2 + (display.isError ? 1 : 0)
    }

    /// L2: the faint tint of the selection's row, column and box, and of equal digits.
    @ViewBuilder
    private var wash: some View {
        switch display.fill {
        case .selected:
            Rectangle().fill(VisionPalette.selectedWash)
        case .sameDigit:
            Rectangle().fill(VisionPalette.sameDigitWash)
        case .peer:
            Rectangle().fill(VisionPalette.peerWash)
        case .none:
            Color.clear
        }
    }

    /// L1: what is printed flat on the plate. Givens are heavy and primary, a hinted digit is printed in the
    /// accent colour, notes are small, light and secondary (§6).
    @ViewBuilder
    private var flatContent: some View {
        if display.value != 0 {
            switch display.style {
            case .given:
                Text(verbatim: String(display.value))
                    .font(.system(size: metrics.cellSide * 0.52, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
            case .hinted:
                Text(verbatim: String(display.value))
                    .font(.system(size: metrics.cellSide * 0.52, weight: .semibold, design: .rounded))
                    .foregroundStyle(VisionPalette.accent)
            case .user:
                EmptyView()
            }
        } else if display.notes != 0 {
            notesGrid
        }
    }

    /// Up to nine small digits in a fixed 3 x 3 grid; the selected cell's digit is accented among them, as on iOS.
    private var notesGrid: some View {
        let side: CGFloat = (metrics.cellSide - 10) / 3
        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { (row: Int) in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { (col: Int) in
                        let digit: Int = row * 3 + col + 1
                        let isOn: Bool = display.notes & (UInt16(1) << UInt16(digit - 1)) != 0
                        let isAccent: Bool = isOn && Int(display.accentDigit) == digit
                        Text(verbatim: isOn ? String(digit) : " ")
                            .font(.system(size: side * 0.72, weight: isAccent ? .semibold : .light,
                                          design: .rounded))
                            .foregroundStyle(isAccent ? AnyShapeStyle(VisionPalette.accent)
                                                      : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                            .frame(width: side, height: side)
                    }
                }
            }
        }
    }

    /// L3: a digit the player placed, on a raised chip. Same-digit entries lift further and glow; a wrong entry
    /// (only while 「错误提示」 is on, `display.isError`) is red, rests higher and has a red glow under it, so depth
    /// repeats what colour says (§5.5). The selected cell's entry rises to the selection layer (L4).
    @ViewBuilder
    private var chip: some View {
        if display.value != 0 && display.style == DigitStyle.user {
            let tint: Color = display.isError ? VisionPalette.error : VisionPalette.accent
            let glows: Bool = display.isError || display.fill == CellFill.sameDigit
            Text(verbatim: String(display.value))
                .font(.system(size: metrics.cellSide * 0.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white)
                .frame(width: metrics.cellSide - 14, height: metrics.cellSide - 14)
                .background {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(tint.opacity(0.88))
                        .shadow(color: glows ? tint.opacity(0.75) : Color.clear, radius: glows ? 9 : 0)
                }
                .modifier(VisionShake(animatableData: shakes))
                .offset(z: metrics.depth(chipDepth - metrics.zPlates))
                .transition(reduceMotion ? AnyTransition.opacity
                                         : AnyTransition.scale(scale: 0.6).combined(with: AnyTransition.opacity))
        }
    }

    /// Depth of the entry chip, from the board's base.
    private var chipDepth: CGFloat {
        if display.isSelected {
            return metrics.zSelection
        }
        if display.isError {
            return metrics.zEntries + metrics.zEntryLift / 2
        }
        if display.fill == CellFill.sameDigit {
            return metrics.zEntries + metrics.zEntryLift
        }
        return metrics.zEntries
    }
}

/// A short horizontal shake: three swings per unit of `animatableData` (§5.5).
struct VisionShake: GeometryEffect {
    var travel: CGFloat = 5
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let x: CGFloat = travel * CGFloat(sin(Double(animatableData) * Double.pi * 6))
        return ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}
