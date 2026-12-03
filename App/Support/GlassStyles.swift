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

    /// Tappable glass control; `selected` tints it with the accent colour.
    func glassControl(selected: Bool = false, cornerRadius: CGFloat = 14) -> some View {
        let glass: Glass = selected
            ? Glass.regular.tint(Color.accentColor).interactive()
            : Glass.regular.interactive()
        return self.glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Identity for glass morphing inside a `GlassGroup`.
    func glassMorphID(_ id: String, in namespace: Namespace.ID) -> some View {
        return self.glassEffectID(id, in: namespace)
    }

    /// Primary action: prominent glass button.
    func primaryGlassButton() -> some View {
        return self.buttonStyle(.glassProminent).controlSize(.large)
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
    func glassKey(selected: Bool = false, cornerRadius: CGFloat) -> some View {
        return self.glassControl(selected: selected, cornerRadius: cornerRadius)
    }

    /// Circular glass icon button (home header).
    func glassCircleButton() -> some View {
        return self.buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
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
