import SwiftUI
import UIKit
import SudokuCore

/// Semantic colours and metrics (light + dark via system colours only).
enum Theme {
    static let boardBackground: Color = Color(uiColor: .systemBackground)
    static let tileBackground: Color = Color(uiColor: .secondarySystemGroupedBackground)
    static let groupedBackground: Color = Color(uiColor: .systemGroupedBackground)

    static let selectedFill: Color = Color.accentColor.opacity(0.32)
    static let sameDigitFill: Color = Color.accentColor.opacity(0.20)
    static let peerFill: Color = Color.primary.opacity(0.07)

    static let thinLine: Color = Color.primary.opacity(0.18)
    static let boxLine: Color = Color.primary.opacity(0.85)

    /// Killer cage dashes; brighter in dark mode so they read on black.
    static func cageLine(dark: Bool) -> Color {
        return dark ? Color.white.opacity(0.72) : Color.black.opacity(0.55)
    }

    /// Killer cage sums: secondary to placed digits, but high contrast in both appearances.
    static func cageSum(dark: Bool) -> Color {
        return dark ? Color.white.opacity(0.92) : Color.black.opacity(0.72)
    }

    /// Pencil marks: visibly lighter than placed digits, readable in dark mode.
    static func noteText(dark: Bool) -> Color {
        return dark ? Color.white.opacity(0.80) : Color.black.opacity(0.65)
    }

    /// Opaque board background for the given appearance (for patches drawn inside the Canvas overlay).
    @MainActor
    static func solidBoardBackground(dark: Bool) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: dark ? UIUserInterfaceStyle.dark : UIUserInterfaceStyle.light)
        return Color(uiColor: UIColor.systemBackground.resolvedColor(with: traits))
    }

    /// Highlight colour for a cell fill (`nil` = no highlight).
    static func fillColor(_ fill: CellFill) -> Color? {
        switch fill {
        case .selected:
            return selectedFill
        case .sameDigit:
            return sameDigitFill
        case .peer:
            return peerFill
        case .none:
            return nil
        }
    }

    // MARK: Section and tile surfaces (polish P3, A6; KT's decision D1 = C)

    /// What a grouped section sits on. Drawn by `glassSection` / `glassTray` (GlassStyles.swift).
    enum SectionSurface: Equatable, Sendable {
        /// One real Liquid Glass shape behind the whole section.
        case glass
        /// A plain white fill of this opacity.
        case frost(Double)
        /// Nothing.
        case clear
    }

    /// Opacity of the white fill of rows and untouched level tiles in dark mode.
    static let darkRowFrost: Double = 0.08

    /// Sections of 记录, 教学 and 更多: glass in light; in dark the plain 8 % white the rows always had, which reads
    /// more clearly there than dark glass.
    static func sectionSurface(dark: Bool) -> SectionSurface {
        return dark ? SectionSurface.frost(darkRowFrost) : SectionSurface.glass
    }

    /// The tray behind the level tiles: the same glass section in light; in dark the tiles sit on the page itself.
    static func levelTraySurface(dark: Bool) -> SectionSurface {
        return dark ? SectionSurface.clear : SectionSurface.glass
    }

    /// Corner radius of a grouped section: the one iOS 26 gives (and clips) an inset-grouped list section.
    static let sectionCornerRadius: CGFloat = 26

    /// Level tile fill (plain: the tiles sit on the glass tray, no glass on glass): completed = accent 14 %;
    /// otherwise white, 55 % on the light tray and 8 % in dark.
    static func levelTileFill(completed: Bool, dark: Bool) -> Color {
        if completed {
            return Color.accentColor.opacity(0.14)
        }
        return Color.white.opacity(dark ? darkRowFrost : 0.55)
    }

    /// Hairline that sets a white untouched tile off the near-white light tray; none on completed or dark tiles.
    static func levelTileRim(completed: Bool, dark: Bool) -> Color {
        return completed || dark ? Color.clear : Color.black.opacity(0.08)
    }

    // MARK: One colour per meaning (polish P3, A9)

    // Counted figures of 记录, 无限 and the victory card: a streak is orange, an award (trophy, best, new record)
    // gold, a count of zero grey. The light tones are deeper than the system orange and the victory gold, which stay
    // under 3:1 on light glass. The share card keeps its own colours.

    /// Streak (flame).
    static func streakColor(dark: Bool) -> Color {
        return dark ? Color.orange : Color(red: 0xD6 / 255.0, green: 0x5F / 255.0, blue: 0x00 / 255.0)
    }

    /// Award: trophy, best streak, new best.
    static func awardColor(dark: Bool) -> Color {
        return dark ? VictoryPalette.goldDark : Color(red: 0xB2 / 255.0, green: 0x78 / 255.0, blue: 0x00 / 255.0)
    }

    /// Zero or empty count.
    static let zeroColor: Color = Color.secondary

    /// Icon of a solved count.
    static func solvedTint(_ count: Int) -> Color {
        return count > 0 ? Color.accentColor : zeroColor
    }

    /// Icon of a streak count.
    static func streakTint(_ count: Int, dark: Bool) -> Color {
        return count > 0 ? streakColor(dark: dark) : zeroColor
    }

    /// Icon of a best-streak count.
    static func awardTint(_ count: Int, dark: Bool) -> Color {
        return count > 0 ? awardColor(dark: dark) : zeroColor
    }

    static let homeMaxWidth: CGFloat = 520

    /// Deep accent (the light-appearance accent, #2F6FED) for prominent tinted capsules that carry white text
    /// (home mode thumb, 无限 tile): about 4.5:1 against white in both appearances. The dark-appearance accent
    /// (#6EA0FF) is too light for white text.
    static let prominentTint: Color = Color(red: 0x2F / 255.0, green: 0x6F / 255.0, blue: 0xED / 255.0)

    /// Opacity of the content (symbol, digit, label) of a disabled or used-up glass key; the glass keeps its own.
    static let disabledKeyContentOpacity: Double = 0.35

    /// Content opacity of a glass key (`glassKey(…dimmed:)`).
    static func keyContentOpacity(dimmed: Bool) -> Double {
        return dimmed ? disabledKeyContentOpacity : 1
    }

    /// Fill of a flat key on a glass card (讲解 panel, polish P7, A11): no glass on glass. Stronger in dark mode, where
    /// the card is nearly black and a faint fill disappears in it.
    static func flatKeyFill(dark: Bool) -> Color {
        return Color.primary.opacity(flatKeyFillOpacity(dark: dark))
    }

    static func flatKeyFillOpacity(dark: Bool) -> Double {
        return dark ? 0.16 : 0.08
    }

    /// Widest single column on iPad-sized (regular) screens: home (tall variant) and the infinite picker share it,
    /// so cards are not stretched across a 13" iPad.
    static let regularColumnMaxWidth: CGFloat = 720

    /// Column width for a viewport `width >= 700`: 48-pt margins, at most `regularColumnMaxWidth`.
    static func regularColumnWidth(_ width: CGFloat) -> CGFloat {
        return max(0, min(width - 96, regularColumnMaxWidth))
    }
    static let boardCornerRadius: CGFloat = 10

    /// Explain board (teach E3, PLAN-teach §3.7): wrong cell / dead cell of a trial, and the opacity of digits in
    /// cells a step does not involve.
    static let explainWrongFill: Color = Color.red.opacity(0.20)
    static let explainDimOpacity: Double = 0.35
}

/// Colours of the victory screen (APP-8, PLAN-app8 §2.6): deep gold on light glass, bright gold in dark mode, a warm
/// glow behind the card, and the confetti palette (3 golds, white, one hue of the mode's mesh, D6). Improvement plan A3-2: the light backdrop is a
/// white wash with a wider glow, and its confetti swaps white for a second mode hue.
enum VictoryPalette {
    static let goldLight: Color = Color(red: 0xC9 / 255.0, green: 0x8A / 255.0, blue: 0x0E / 255.0)
    static let goldDark: Color = Color(red: 0xFF / 255.0, green: 0xD1 / 255.0, blue: 0x5C / 255.0)
    static let glowLight: Color = Color(red: 0xF5 / 255.0, green: 0xB8 / 255.0, blue: 0x3D / 255.0)
    static let goldMid: Color = Color(red: 0xE8 / 255.0, green: 0xA8 / 255.0, blue: 0x2A / 255.0)
    /// 18 % gold tint of the glass card.
    static let cardTint: Color = glowLight.opacity(0.18)

    /// Stars, trophy, gold chip icons, seal.
    static func gold(dark: Bool) -> Color {
        return dark ? goldDark : goldLight
    }

    static func goldGradient(dark: Bool) -> LinearGradient {
        let top: Color = dark ? goldDark : glowLight
        let bottom: Color = dark ? glowLight : goldLight
        return LinearGradient(colors: [top, bottom], startPoint: UnitPoint.top, endPoint: UnitPoint.bottom)
    }

    static func glow(dark: Bool) -> Color {
        return dark ? goldDark : glowLight
    }

    /// Peak opacity of the glow (35 % light, 45 % dark).
    static func glowPeak(dark: Bool) -> Double {
        return dark ? 0.45 : 0.35
    }

    /// End radius of the glow's radial gradient, in card widths. Light is widened (improvement plan A3-2) so the
    /// gold reaches past the card into the white wash; dark keeps 0.8.
    static func glowRadius(dark: Bool) -> Double {
        return dark ? 0.8 : 1.3
    }

    /// How far the glow's frame reaches past the card on every side, in card widths: `glowRadius - 0.5`, so the
    /// gradient ends at the middle of the frame's edges and is never cut.
    static func glowOutset(dark: Bool) -> Double {
        return glowRadius(dark: dark) - 0.5
    }

    /// The wash over the ultra-thin material behind the victory card (A3-2): dark = black 50 % (unchanged);
    /// light = white 45 %, which brightens the screen where the old black 25 % greyed it.
    struct Scrim: Equatable, Sendable {
        let white: Bool
        let opacity: Double
    }

    static func scrim(dark: Bool) -> Scrim {
        return dark ? Scrim(white: false, opacity: 0.5) : Scrim(white: true, opacity: 0.45)
    }

    static func scrimColor(dark: Bool) -> Color {
        let s: Scrim = scrim(dark: dark)
        return (s.white ? Color.white : Color.black).opacity(s.opacity)
    }

    /// Slot 3 of the confetti: nil = white (dark). On the light white wash white pieces would disappear, so light
    /// uses the mode's first mesh hue (slot 4 already carries the centre hue).
    static func confettiAccent(mode: GameMode, dark: Bool) -> MeshPalette.RGB? {
        if dark {
            return nil
        }
        return MeshPalette.anchors(mode: mode).a
    }

    /// Confetti colour slots 0...4 (`ConfettiPiece.colorSlot`): three golds, white (light: a mode hue,
    /// `confettiAccent`), the mode's centre mesh hue.
    static func confetti(mode: GameMode, dark: Bool) -> [Color] {
        let hue: Color = MeshPalette.color(MeshPalette.anchors(mode: mode).b)
        var accent: Color = Color.white
        if let rgb = confettiAccent(mode: mode, dark: dark) {
            accent = MeshPalette.color(rgb)
        }
        return [goldDark, glowLight, goldMid, accent, hue]
    }
}

/// Page background: the static, mode-tinted mesh of `Backgrounds.swift` (fills the safe area).
/// Call sites pass the mode explicitly (home: selected mode, levels: list mode, game: the game's mode).
struct PageBackground: View {
    let mode: GameMode
    let style: BackgroundStyle

    init(mode: GameMode, style: BackgroundStyle) {
        self.mode = mode
        self.style = style
    }

    var body: some View {
        MeshBackground(mode: mode, style: style)
    }
}
