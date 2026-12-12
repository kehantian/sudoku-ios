import SwiftUI
import SudokuCore

/// Which screen a background sits behind; controls how strong the tint is (PLAN-v2 §1.4).
enum BackgroundStyle {
    case home
    case list
    case game
}

/// Static, opaque, mode-tinted mesh gradient behind every page. It never moves on its own; only a change of `mode`
/// (the home mode switch) cross-fades the nine colours from one static state to the other (`MeshMotion`,
/// improvement plan A3-1).
struct MeshBackground: View {
    let mode: GameMode
    let style: BackgroundStyle

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Optional on purpose: a host without the app model (a preview, an off-screen render) gets the cross-fade.
    @Environment(AppModel.self) private var app: AppModel?

    init(mode: GameMode, style: BackgroundStyle) {
        self.mode = mode
        self.style = style
    }

    /// Fixed 3×3 control points (row-major).
    static let points: [SIMD2<Float>] = [
        SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
        SIMD2<Float>(0, 0.45), SIMD2<Float>(0.55, 0.5), SIMD2<Float>(1, 0.4),
        SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1)
    ]

    private var isDark: Bool {
        return colorScheme == ColorScheme.dark
    }

    var body: some View {
        let fades: Bool = MeshMotion.isOn(reduceMotion: reduceMotion, config: app?.config ?? UITestConfig())
        return ZStack {
            MeshPalette.color(MeshPalette.base(dark: isDark))
            // Only this layer animates, and only on `mode`: an appearance or style change still snaps.
            MeshLayer(blend: MeshMotion.blend(mode: mode), style: style, dark: isDark)
                .animation(MeshMotion.animation(fades), value: mode)
        }
        .ignoresSafeArea()
    }

    /// Fallback of PLAN-v2 §1.3 if `MeshGradient` is rejected by CI: make `body` return this instead
    /// (and delete the `MeshGradient` lines above). Same colours, carried as alpha over the base.
    private var radialFallback: some View {
        let k: Double = MeshPalette.strengthFactor(style: style, dark: isDark)
        let anchors: MeshPalette.Anchors = MeshPalette.anchors(mode: mode)
        return ZStack {
            MeshPalette.color(MeshPalette.base(dark: isDark))
            RadialGradient(colors: [MeshPalette.color(anchors.a).opacity(MeshPalette.s1 * k), Color.clear],
                           center: UnitPoint.topLeading, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [MeshPalette.color(anchors.b).opacity(MeshPalette.s3 * k), Color.clear],
                           center: UnitPoint.center, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [MeshPalette.color(anchors.c).opacity(MeshPalette.s1 * k), Color.clear],
                           center: UnitPoint.bottomTrailing, startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }
}

/// The mesh at a point between the two modes (improvement plan A3-1). `blend` is the animatable value (0 = classic,
/// 1 = killer), so SwiftUI redraws the gradient with the colours mixed here on every frame of the cross-fade; it does
/// not rely on `MeshGradient` interpolating its own colour array.
struct MeshLayer: View, Animatable {
    var blend: Double
    let style: BackgroundStyle
    let dark: Bool

    /// `Animatable`'s requirement is nonisolated while a `View` is main-actor isolated; this touches only the
    /// `Double` it stores, so it is declared nonisolated (follow-up F1).
    nonisolated var animatableData: Double {
        get { return blend }
        set { blend = newValue }
    }

    var body: some View {
        MeshGradient(width: 3, height: 3,
                     points: MeshBackground.points,
                     colors: MeshPalette.meshColors(blend: blend, style: style, dark: dark))
    }
}

/// Gate and timing of the mode cross-fade (the rule of `BoardMotion.isOn`): Reduce Motion, or UI tests without
/// `-uitest-motion 1`, show the new mode's mesh at once.
enum MeshMotion {
    static let duration: Double = 0.35

    static func isOn(reduceMotion: Bool, config: UITestConfig) -> Bool {
        if reduceMotion {
            return false
        }
        if config.isUITest && !config.motion {
            return false
        }
        return true
    }

    static func animation(_ on: Bool) -> Animation? {
        return on ? Animation.easeInOut(duration: duration) : nil
    }

    /// The settled blend of a mode: 0 = classic, 1 = killer. Minefield: 0 (M5a placeholder, the classic mesh; M6
    /// replaces the blend with barycentric weights and gives minefield its own palette).
    static func blend(mode: GameMode) -> Double {
        switch mode {
        case .classic:
            return 0.0
        case .killer:
            return 1.0
        case .minefield:
            return 0.0
        }
    }
}

/// Pure colour math for `MeshBackground` (no view state, no isolation).
enum MeshPalette {
    struct RGB: Sendable {
        let r: Double
        let g: Double
        let b: Double

        init(_ r: Double, _ g: Double, _ b: Double) {
            self.r = r
            self.g = g
            self.b = b
        }
    }

    struct Anchors: Sendable {
        let a: RGB
        let b: RGB
        let c: RGB
    }

    static let s1: Double = 0.30
    static let s2: Double = 0.18
    static let s3: Double = 0.24

    static let blue: RGB = RGB(0.18, 0.44, 0.93)
    static let cyan: RGB = RGB(0.20, 0.72, 0.90)
    static let indigo: RGB = RGB(0.36, 0.34, 0.90)
    static let purple: RGB = RGB(0.62, 0.36, 0.92)
    static let pink: RGB = RGB(0.93, 0.36, 0.62)

    /// Page base: light = systemGroupedBackground (#F2F2F7), dark = near-black blue.
    static func base(dark: Bool) -> RGB {
        if dark {
            return RGB(0.035, 0.043, 0.075)
        }
        return RGB(0.949, 0.949, 0.969)
    }

    /// Hue anchors A (top-left), B (centre), C (bottom-right).
    static func anchors(mode: GameMode) -> Anchors {
        switch mode {
        case .classic:
            return Anchors(a: blue, b: cyan, c: indigo)
        case .killer:
            return Anchors(a: indigo, b: purple, c: pink)
        case .minefield:
            // M5a placeholder: the classic hues until M6 adds the minefield palette (plan §5.1, K-M7).
            return Anchors(a: blue, b: cyan, c: indigo)
        }
    }

    /// Style factor k (home 1.0, list 0.75, game 0.55), ×1.25 in dark appearance.
    static func strengthFactor(style: BackgroundStyle, dark: Bool) -> Double {
        let k: Double
        switch style {
        case .home:
            k = 1.0
        case .list:
            k = 0.75
        case .game:
            k = 0.55
        }
        return dark ? k * 1.25 : k
    }

    /// Linear mix from `a` (t = 0) to `b` (t = 1); `t` is clamped to 0...1.
    static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        let u: Double = min(1.0, max(0.0, t))
        let r: Double = a.r + (b.r - a.r) * u
        let g: Double = a.g + (b.g - a.g) * u
        let bl: Double = a.b + (b.b - a.b) * u
        return RGB(r, g, bl)
    }

    static func color(_ rgb: RGB) -> Color {
        return Color(Color.RGBColorSpace.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1.0)
    }

    /// The nine opaque mesh colours, row-major:
    /// `A·s1, A·s2, B·s1, A·s2, B·s3, C·s2, base, C·s1, C·s2` where `X·s = mix(base, X, s·k)`.
    static func meshRGB(mode: GameMode, style: BackgroundStyle, dark: Bool) -> [RGB] {
        let ground: RGB = MeshPalette.base(dark: dark)
        let k: Double = MeshPalette.strengthFactor(style: style, dark: dark)
        let anchor: Anchors = MeshPalette.anchors(mode: mode)
        let a1: RGB = MeshPalette.mix(ground, anchor.a, MeshPalette.s1 * k)
        let a2: RGB = MeshPalette.mix(ground, anchor.a, MeshPalette.s2 * k)
        let b1: RGB = MeshPalette.mix(ground, anchor.b, MeshPalette.s1 * k)
        let b3: RGB = MeshPalette.mix(ground, anchor.b, MeshPalette.s3 * k)
        let c1: RGB = MeshPalette.mix(ground, anchor.c, MeshPalette.s1 * k)
        let c2: RGB = MeshPalette.mix(ground, anchor.c, MeshPalette.s2 * k)
        return [a1, a2, b1,
                a2, b3, c2,
                ground, c1, c2]
    }

    /// The nine colours at `blend` between classic (0) and killer (1); exactly `meshRGB(mode:)` at either end.
    static func meshRGB(blend: Double, style: BackgroundStyle, dark: Bool) -> [RGB] {
        let classic: [RGB] = meshRGB(mode: GameMode.classic, style: style, dark: dark)
        let killer: [RGB] = meshRGB(mode: GameMode.killer, style: style, dark: dark)
        if blend <= 0.0 {
            return classic
        }
        if blend >= 1.0 {
            return killer
        }
        var out: [RGB] = []
        for i in 0..<classic.count {
            out.append(MeshPalette.mix(classic[i], killer[i], blend))
        }
        return out
    }

    static func meshColors(blend: Double, style: BackgroundStyle, dark: Bool) -> [Color] {
        let rgbs: [RGB] = meshRGB(blend: blend, style: style, dark: dark)
        return rgbs.map { (rgb: RGB) -> Color in MeshPalette.color(rgb) }
    }

    static func meshColors(mode: GameMode, style: BackgroundStyle, dark: Bool) -> [Color] {
        let rgbs: [RGB] = meshRGB(mode: mode, style: style, dark: dark)
        return rgbs.map { (rgb: RGB) -> Color in MeshPalette.color(rgb) }
    }
}
