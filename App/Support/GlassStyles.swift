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
