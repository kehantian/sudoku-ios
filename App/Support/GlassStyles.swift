import SwiftUI

// The ONLY file in the app that calls Liquid Glass APIs (iOS 26).
// Screens use these wrappers so that a wrong API spelling is fixed in one place.

extension View {
    /// Non-interactive glass surface (progress capsule, small chips).
    /// `nil` corner radius gives a capsule.
    @ViewBuilder
    func glassSurface(cornerRadius: CGFloat? = nil) -> some View {
        if let radius = cornerRadius {
            self.glassEffect(Glass.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self.glassEffect(Glass.regular, in: Capsule())
        }
    }

    /// Tappable glass control; `selected` tints it with `Theme.prominentTint` (white content keeps 4.5:1 on it in
    /// both appearances). `interactive: false` (a disabled key) keeps the same surface but it no longer reacts to
    /// touch.
    func glassControl(selected: Bool = false, cornerRadius: CGFloat = 14, interactive: Bool = true) -> some View {
        var glass: Glass = Glass.regular
        if selected { glass = glass.tint(Theme.prominentTint) }
        if interactive { glass = glass.interactive() }
        return self.glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Identity for glass morphing inside a `GlassGroup`.
    func glassMorphID(_ id: String, in namespace: Namespace.ID) -> some View {
        return self.glassEffectID(id, in: namespace)
    }

    /// Primary action: prominent glass button, filled with `Theme.prominentTint` (its white label keeps 4.5:1 in
    /// dark mode too; the light-appearance accent is the same colour).
    func primaryGlassButton() -> some View {
        return self.buttonStyle(.glassProminent).tint(Theme.prominentTint).controlSize(.large)
    }

    /// Secondary action: regular glass button.
    func secondaryGlassButton() -> some View {
        return self.buttonStyle(.glass).controlSize(.large)
    }
}

/// Groups glass shapes so they blend and morph together.
struct GlassGroup<Content: View>: View {
    private let spacing: CGFloat?
    private let content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            content
        }
    }
}

// MARK: - v0.2 wrappers (PLAN-v2 §1.2). Fallbacks for each are listed in PLAN-v2 §1.3.

extension View {
    /// Large glass card (home hero, tiles, level header). `tint` nil = neutral glass.
    func glassCard(cornerRadius: CGFloat = 28, tint: Color? = nil, interactive: Bool = false) -> some View {
        var glass: Glass = Glass.regular
        if let color = tint { glass = glass.tint(color) }
        if interactive { glass = glass.interactive() }
        return self.glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Small clear-glass badge that sits on top of content (the play badge on the mini board).
    func glassClearBadge() -> some View {
        return self.glassEffect(Glass.clear, in: Circle())
    }

    /// Glass key of the action bar / number pad (replaces the fixed 14-pt radius where a size-driven one is wanted).
    /// `dimmed` draws the key's content (symbol, digit, label) at `Theme.keyContentOpacity`, inside the glass, so
    /// the surface itself stays as it is (an opacity outside the glass does not show inside a `GlassGroup`).
    /// `interactive: false` stops the glass reacting to touch. A disabled key passes `dimmed: true,
    /// interactive: false`.
    func glassKey(selected: Bool = false, cornerRadius: CGFloat, dimmed: Bool = false,
                  interactive: Bool = true) -> some View {
        return self
            .opacity(Theme.keyContentOpacity(dimmed: dimmed))
            .glassControl(selected: selected, cornerRadius: cornerRadius, interactive: interactive)
    }

    /// `glassKey` of a key that is enabled or not (`isEnabled` of its button): disabled = dimmed content, no touch
    /// reaction.
    func glassKey(selected: Bool = false, cornerRadius: CGFloat, enabled: Bool) -> some View {
        return self.glassKey(selected: selected, cornerRadius: cornerRadius, dimmed: !enabled, interactive: enabled)
    }

    /// Circular glass icon button: 「分享」 on the victory screen, ✕ on the share page (`GlassCircleButtonStyle`).
    /// The point that a tap by XCUITest or an assistive technology goes to is set here: left alone, the system derives
    /// it from what is inside the button, here only a symbol.
    @MainActor
    func glassCircleButton(_ size: GlassCircleSize) -> some View {
        return self
            .buttonStyle(GlassCircleButtonStyle(size: size))
            .accessibilityActivationPoint(UnitPoint.center)
    }

    /// Several glass shapes rendered as one (same id + namespace inside one GlassGroup).
    /// The views must already carry a glass shape (e.g. `glassSurface`) before this is applied.
    @MainActor
    func glassUnion(_ id: String, in namespace: Namespace.ID) -> some View {
        return self.glassEffectUnion(id: id, namespace: namespace)
    }

    /// Glass that materialises when it is inserted / removed inside a GlassGroup (toast).
    @MainActor
    func glassMaterialize() -> some View {
        return self.glassEffectTransition(GlassEffectTransition.materialize)
    }

    /// Soft fade of scroll content under floating bars.
    func softScrollEdges(_ edges: Edge.Set) -> some View {
        return self.scrollEdgeEffectStyle(ScrollEdgeEffectStyle.soft, for: edges)
    }
}

// MARK: - Circular icon buttons

/// How large a circular glass icon button is: the text size of its symbol and a fixed margin of glass around it.
enum GlassCircleSize: CaseIterable {
    /// 「分享」 on the victory screen: 49 pt at the default text size.
    case large
    /// ✕ on the share page: 31 pt.
    case small

    /// The body text size at the default setting.
    static let baseTextSize: CGFloat = 17

    /// Side of the button's square, and so the diameter of its circle.
    func side(textSize: CGFloat) -> CGFloat {
        switch self {
        case .large:
            return (textSize + 32).rounded()
        case .small:
            return (textSize + 14).rounded()
        }
    }
}

/// A circle of interactive glass that takes a touch anywhere in its square, like the app's other keys (`ActionButton`).
///
/// Not `.buttonStyle(.glass)` with `.buttonBorderShape(.circle)`: that one takes touches in the circle only, while its
/// accessibility element is the square. A touch in one of the four corners goes to whatever lies behind the button.
/// XCUITest aims at the middle of an element, but it can also settle for another point of the frame. On 「分享」 that was
/// a tenth of the way in from the top left corner: 0.57 of the side from the middle, outside the circle at any size. That
/// is how `test20` lost its taps (iOS 27.2).
struct GlassCircleButtonStyle: ButtonStyle {
    let size: GlassCircleSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(GlassCircle(size: size))
    }
}

/// Draws the circle of `GlassCircleButtonStyle` around a symbol.
private struct GlassCircle: ViewModifier {
    let size: GlassCircleSize

    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = GlassCircleSize.baseTextSize

    func body(content: Content) -> some View {
        let side: CGFloat = size.side(textSize: textSize)
        content
            .font(.body)
            .foregroundStyle(Color.primary)
            .frame(width: side, height: side)
            .glassEffect(Glass.regular.interactive(), in: Circle())
            // Outside the glass, so that nothing inside can make the area smaller again.
            .contentShape(Rectangle())
    }
}

// MARK: - Glass sections (polish P3, A6; KT's decision D1 = C)

extension View {
    /// Surface of a whole grouped section (记录, 教学, 更多): in light one real Liquid Glass shape behind all its rows,
    /// in dark the plain fill of `Theme.sectionSurface`. Rows inside carry no glass and no fill of their own (no glass
    /// on glass, one glass shape per section however long it is).
    func glassSection(cornerRadius: CGFloat = Theme.sectionCornerRadius) -> some View {
        return self.modifier(GlassSectionBackground(cornerRadius: cornerRadius, outset: 0,
                                                    surface: Theme.sectionSurface(dark:)))
    }

    /// The same glass section as a tray behind a grid of plain tiles (levels), `outset` points larger than the grid
    /// on every side, so the tiles keep their frames. Light only (`Theme.levelTraySurface`).
    func glassTray(cornerRadius: CGFloat, outset: CGFloat) -> some View {
        return self.modifier(GlassSectionBackground(cornerRadius: cornerRadius, outset: outset,
                                                    surface: Theme.levelTraySurface(dark:)))
    }
}

/// Draws a `Theme.SectionSurface` behind its content. The surface is a background, so a change of appearance (the
/// picker in 更多 sits on such a section) swaps only the surface and the content keeps its identity.
struct GlassSectionBackground: ViewModifier {
    let cornerRadius: CGFloat
    let outset: CGFloat
    let surface: (_ dark: Bool) -> Theme.SectionSurface

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.background {
            shape(surface(colorScheme == ColorScheme.dark))
                .padding(-outset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func shape(_ surface: Theme.SectionSurface) -> some View {
        switch surface {
        case .glass:
            Color.clear
                .glassEffect(Glass.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        case .frost(let opacity):
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.white.opacity(opacity))
        case .clear:
            Color.clear
        }
    }
}

// MARK: - APP-11: Liquid Glass segmented switch (home classic / killer, PLAN-app11 §3.3 option B)

/// One segment of `GlassModeSwitch`: the value it selects, its title and the accessibility identifier of its button.
struct GlassSwitchSegment<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let identifier: String

    var id: String {
        return identifier
    }
}

/// Large custom segmented switch built from Liquid Glass (the home mode switch; its height stays the caller's, 48 /
/// 60 pt in `HomeMetrics`):
/// - track: a neutral glass capsule behind the whole control;
/// - thumb: tinted, interactive glass in a capsule, applied to the selected segment's label itself and carrying one
///   shared `glassEffectID` inside a `GlassEffectContainer`, so a selection change morphs the thumb from one segment
///   to the other.
/// The label is the content of its own glass effect, so it is drawn above the glass (the B6 bug was a separate thumb
/// layer that covered the label). Selected label white on the tint, others primary. Each segment is a plain `Button`
/// with the given identifier and the selected trait; `select` gets the tapped value.
struct GlassModeSwitch<Value: Hashable>: View {
    let segments: [GlassSwitchSegment<Value>]
    let selection: Value
    let height: CGFloat
    let font: Font
    let tint: Color
    let select: (Value) -> Void
    @Namespace private var namespace

    init(segments: [GlassSwitchSegment<Value>], selection: Value, height: CGFloat, font: Font, tint: Color,
         select: @escaping (Value) -> Void) {
        self.segments = segments
        self.selection = selection
        self.height = height
        self.font = font
        self.tint = tint
        self.select = select
    }

    var body: some View {
        let thumbHeight: CGFloat = max(0, height - 8)
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(segments) { (segment: GlassSwitchSegment<Value>) in
                    segmentButton(segment, thumbHeight: thumbHeight)
                }
            }
            .padding(4)
        }
        .frame(height: height)
        .background {
            Color.clear
                .glassEffect(Glass.regular, in: Capsule())
                .accessibilityHidden(true)
        }
    }

    private func segmentButton(_ segment: GlassSwitchSegment<Value>, thumbHeight: CGFloat) -> some View {
        let selected: Bool = segment.value == selection
        return Button {
            select(segment.value)
        } label: {
            segmentLabel(segment.title, selected: selected, height: thumbHeight)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(segment.identifier)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    @ViewBuilder
    private func segmentLabel(_ title: String, selected: Bool, height: CGFloat) -> some View {
        if selected {
            segmentText(title, selected: true, height: height)
                .glassEffect(Glass.regular.tint(tint).interactive(), in: Capsule())
                .glassEffectID("mode_thumb", in: namespace)
        } else {
            segmentText(title, selected: false, height: height)
        }
    }

    private func segmentText(_ title: String, selected: Bool, height: CGFloat) -> some View {
        return Text(verbatim: title)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Capsule())
    }
}
