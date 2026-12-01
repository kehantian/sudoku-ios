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

/// Compile canary (PLAN-v2 B3): never instantiated; references every v0.2 wrapper once so the build
/// type-checks them (and their main-actor isolation) before any screen depends on them. Delete in B7.
private struct GlassCanary: View {
    @Namespace private var canaryNamespace

    var body: some View {
        GlassGroup(spacing: 8) {
            VStack(spacing: 8) {
                Text(verbatim: "card")
                    .padding()
                    .glassCard()
                Text(verbatim: "tinted card")
                    .padding()
                    .glassCard(cornerRadius: 24, tint: Color.accentColor, interactive: true)
                Text(verbatim: "badge")
                    .padding()
                    .glassClearBadge()
                Text(verbatim: "key")
                    .padding()
                    .glassKey(selected: true, cornerRadius: 12)
                Button(action: {}) {
                    Image(systemName: "gearshape")
                }
                .glassCircleButton()
                unionRow
                Text(verbatim: "toast")
                    .padding()
                    .glassSurface()
                    .glassMaterialize()
                ScrollView {
                    Text(verbatim: "scroll")
                }
                .softScrollEdges(Edge.Set.bottom)
            }
        }
    }

    private var unionRow: some View {
        HStack(spacing: 0) {
            Text(verbatim: "a")
                .padding()
                .glassSurface(cornerRadius: 20)
                .glassUnion("canary", in: canaryNamespace)
            Text(verbatim: "b")
                .padding()
                .glassSurface(cornerRadius: 20)
                .glassUnion("canary", in: canaryNamespace)
        }
    }
}
