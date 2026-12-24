import SwiftUI
import SudokuCore

/// Shows its content from `shown` on: opacity, scale and offset only (layout never changes, D11); hidden from
/// accessibility until then.
struct VictoryReveal: ViewModifier {
    let shown: Bool
    /// Scale before the reveal.
    let scale: CGFloat
    /// Vertical offset before the reveal (points).
    let offset: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : scale)
            .offset(y: shown ? 0 : offset)
            .accessibilityHidden(!shown)
    }
}

/// The count-up of the time (PLAN-app8 §5.1): from 00:00 to the final time between the `.timeCount` beat and the
/// `.timeLands` beat, fast first, then easing out. Driven by a 30 Hz `TimelineView` (the FigurePlayer spelling) only
/// while counting; the owner draws it over an invisible final-value placeholder, so its frame never moves.
enum ClockCount {
    /// Seconds shown `elapsed` seconds after completion.
    static func value(total: Int, elapsed: Double) -> Int {
        let from: Double = 1.25
        let length: Double = 0.6
        let f: Double = min(max((elapsed - from) / length, 0), 1)
        let eased: Double = 1 - (1 - f) * (1 - f) * (1 - f)
        return Int((Double(total) * eased).rounded(.down))
    }
}

/// Size numbers of the card (iPhone / iPad, PLAN-app8 §2.7).
struct VictoryCardMetrics {
    let width: CGFloat
    let regular: Bool

    var seal: CGFloat { return regular ? 64 : 56 }
    var star: CGFloat { return regular ? 40 : 34 }
    var time: CGFloat { return regular ? 64 : 56 }
}

/// A static glint around the card edge (unit position in the card frame, size in points).
struct GlintSpot: Sendable {
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
}

/// The glass card of the victory screen (APP-8, PLAN-app8 §2.1, §3): seal, 「恭喜完成」, three stars, the time (gold +
/// trophy for a record), three chips; a gold glow behind it and ten static glints around it. Everything is laid out
/// from frame 0; `stage` only reveals. Values come from `facts` (the completion summary).
struct VictoryCard: View {
    let facts: VictoryFacts
    let stage: VictoryStage
    let motion: Bool
    let dark: Bool
    let metrics: VictoryCardMetrics
    /// Difficulty · level (「简单 · 3」, 「简单 · 随机」) for the first chip of non-infinite games.
    let gameTitle: String
    /// Bumped once at the seal beat (motion only): one bounce.
    let sealTrigger: Int
    /// Completion time (t = 0 of the beats), for the count-up.
    let start: Date

    static let glints: [GlintSpot] = [
        GlintSpot(x: 0.06, y: -0.02, size: 14), GlintSpot(x: 0.34, y: -0.035, size: 9),
        GlintSpot(x: 0.78, y: -0.025, size: 12), GlintSpot(x: 1.02, y: 0.16, size: 10),
        GlintSpot(x: 1.03, y: 0.58, size: 14), GlintSpot(x: 0.9, y: 1.025, size: 9),
        GlintSpot(x: 0.52, y: 1.035, size: 12), GlintSpot(x: 0.12, y: 1.02, size: 10),
        GlintSpot(x: -0.03, y: 0.72, size: 12), GlintSpot(x: -0.02, y: 0.3, size: 9)
    ]

    private var gold: Color {
        return VictoryPalette.gold(dark: dark)
    }

    /// Gold of the chips: the award colour of 记录 and 无限 (polish P3, A9).
    private var award: Color {
        return Theme.awardColor(dark: dark)
    }

    var body: some View {
        VStack(spacing: 0) {
            seal
            title
                .padding(.top, 8)
            stars
                .padding(.top, 14)
            timeRow
                .padding(.top, 14)
            chips
                .padding(.top, 18)
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(width: metrics.width)
        .glassCard(cornerRadius: 32, tint: VictoryPalette.cardTint)
        .background {
            glow
        }
        .overlay {
            glintField
        }
        .modifier(VictoryReveal(shown: stage >= VictoryStage.card, scale: 0.86, offset: 0))
    }

    // MARK: - Pieces

    private var seal: some View {
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: metrics.seal, weight: .regular))
            .foregroundStyle(VictoryPalette.goldGradient(dark: dark))
            .symbolEffect(.bounce, value: sealTrigger)
            .modifier(VictoryReveal(shown: stage >= VictoryStage.seal, scale: 0.5, offset: 0))
            .accessibilityHidden(true)
    }

    private var title: some View {
        Text(S.completedTitle)
            .font(.title.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("completion_title")
            .modifier(VictoryReveal(shown: stage >= VictoryStage.title, scale: 1, offset: 8))
    }

    /// Earned stars pop in gold (with a small sparkle); unearned ones fade in as grey outlines. One element
    /// (`completion_stars`, 「3 颗星中的 n 颗」).
    private var stars: some View {
        HStack(spacing: 14) {
            ForEach(0..<3, id: \.self) { (k: Int) in
                star(k)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.starsSpoken(earned: facts.earnedStars))
        .accessibilityIdentifier("completion_stars")
        .accessibilityHidden(stage < VictoryStage.star1)
    }

    private func star(_ k: Int) -> some View {
        let earned: Bool = facts.stars[k]
        let own: [VictoryStage] = [VictoryStage.star1, VictoryStage.star2, VictoryStage.star3]
        let shown: Bool = stage >= own[k]
        let popping: Bool = motion && earned && stage == own[k]
        let hidden: CGFloat = earned ? 0.2 : 1.0
        let scale: CGFloat = shown ? (popping ? 1.25 : 1.0) : hidden
        let color: Color = earned ? gold : Color.secondary.opacity(0.35)
        return Image(systemName: earned ? "star.fill" : "star")
            .font(.system(size: metrics.star, weight: .semibold))
            .foregroundStyle(color)
            .background {
                Image(systemName: "sparkle")
                    .font(.system(size: metrics.star * 0.9, weight: .regular))
                    .foregroundStyle(gold)
                    .scaleEffect(popping ? 1.7 : 0.6)
                    .opacity(popping ? 0.9 : 0)
            }
            .scaleEffect(scale)
            .opacity(shown ? 1 : 0)
    }

    // MARK: - Time

    private var record: Bool {
        return facts.celebratesRecord
    }

    private var goldTime: Bool {
        return record && stage >= VictoryStage.timeLands
    }

    private var timeStyle: AnyShapeStyle {
        if goldTime {
            return AnyShapeStyle(VictoryPalette.goldGradient(dark: dark))
        }
        return AnyShapeStyle(Color.primary)
    }

    /// Large rounded monospaced time (counting up on the motion path), gold with a trophy for a record
    /// (`completion_time`; 「用时 12:34」, record 「用时 12:34，新纪录」).
    private var timeRow: some View {
        let clock: String = TimeFormat.clock(facts.seconds)
        let spoken: String = S.victoryTimeLabel(clock, record: record)
        let landing: Bool = motion && stage == VictoryStage.timeLands
        return HStack(alignment: .center, spacing: 8) {
            countingDigits
                .foregroundStyle(timeStyle)
                .overlay {
                    shimmer
                }
                .scaleEffect(landing ? 1.04 : 1.0)
            if record {
                trophy
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("completion_time")
        .modifier(VictoryReveal(shown: stage >= VictoryStage.timeCount, scale: 1, offset: 0))
    }

    /// While counting (motion, `.timeCount`): the clock from the timeline; otherwise the final time (or 00:00 before
    /// the count starts, still hidden then).
    @ViewBuilder
    private var countingDigits: some View {
        if motion && stage == VictoryStage.timeCount {
            let origin: Date = start
            let total: Int = facts.seconds
            TimelineView(.periodic(from: origin, by: 1.0 / 30)) { context in
                digits(ClockCount.value(total: total, elapsed: context.date.timeIntervalSince(origin)))
            }
        } else {
            digits(stage >= VictoryStage.timeCount ? facts.seconds : 0)
        }
    }

    /// The clock at `value` seconds over an invisible final-value placeholder (fixed frame).
    private func digits(_ value: Int) -> some View {
        ZStack {
            Text(verbatim: TimeFormat.clock(facts.seconds))
                .hidden()
            Text(verbatim: TimeFormat.clock(value))
        }
        .font(.system(size: metrics.time, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    /// One light band across the digits when a record time lands (motion only, one pass).
    @ViewBuilder
    private var shimmer: some View {
        if record && motion {
            let passed: Bool = stage >= VictoryStage.timeLands
            GeometryReader { geo in
                LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.75), Color.white.opacity(0)],
                               startPoint: UnitPoint.leading, endPoint: UnitPoint.trailing)
                    .frame(width: geo.size.width * 0.4)
                    .offset(x: passed ? geo.size.width : -geo.size.width * 0.4)
                    .animation(.easeInOut(duration: 0.45), value: passed)
            }
            .mask {
                digits(facts.seconds)
            }
            .allowsHitTesting(false)
        }
    }

    /// Record trophy: stamps in at the record beat (160 % → 100 % with a small wobble).
    private var trophy: some View {
        let shown: Bool = stage >= VictoryStage.record
        let stamping: Bool = motion && stage == VictoryStage.record
        return Image(systemName: "trophy.fill")
            .font(.system(size: metrics.time * 0.6, weight: .semibold))
            .foregroundStyle(VictoryPalette.goldGradient(dark: dark))
            .rotationEffect(Angle.degrees(stamping ? 6 : 0))
            .scaleEffect(shown ? 1 : 1.6)
            .opacity(shown ? 1 : 0)
    }

    // MARK: - Chips

    /// Three equal chips: streak (infinite) or difficulty · level, hints, mistakes. A value that earned its star
    /// (0 hints / 0 mistakes) has a gold icon.
    private var chips: some View {
        HStack(spacing: 12) {
            firstChip
                .modifier(VictoryReveal(shown: stage >= VictoryStage.chip1, scale: 0.8, offset: 0))
            chip(icon: "lightbulb", tint: facts.hints == 0 ? award : Color.secondary, text: String(facts.hints),
                 accessibility: S.hintsLabel(facts.hints), rim: false)
                .modifier(VictoryReveal(shown: stage >= VictoryStage.chip2, scale: 0.8, offset: 0))
            chip(icon: "xmark", tint: facts.mistakes == 0 ? award : Color.secondary, text: String(facts.mistakes),
                 accessibility: S.mistakesLabel(facts.mistakes), rim: false)
                .modifier(VictoryReveal(shown: stage >= VictoryStage.chip3, scale: 0.8, offset: 0))
        }
    }

    /// Infinite: the streak (`completion_streak`), rolling from n − 1 to n at its beat; a new best streak (≥ 2) has
    /// a gold filled flame and a gold rim, any other streak an orange flame, 0 a grey one. Otherwise difficulty ·
    /// level.
    @ViewBuilder
    private var firstChip: some View {
        if let streak = facts.streak {
            let best: Bool = facts.celebratesStreak
            let rolling: Bool = motion && streak > 0 && stage < VictoryStage.chip1
            let shown: Int = rolling ? streak - 1 : streak
            let spoken: String = S.victoryStreakLabel(streak, best: best)
            let tint: Color = best ? award : Theme.streakTint(streak, dark: dark)
            chip(icon: best ? "flame.fill" : "flame", tint: tint, text: String(shown), accessibility: spoken,
                 rim: best)
                .accessibilityIdentifier("completion_streak")
        } else {
            chip(icon: "square.grid.3x3", tint: Color.secondary, text: gameTitle, accessibility: gameTitle, rim: false)
        }
    }

    /// Height of the icon slot of a chip: the same for every symbol, so the three values share one baseline
    /// (the flame, grid, lightbulb and xmark symbols differ in height; polish P2, A5).
    static let chipIconSlot: CGFloat = 24

    /// Chip: icon over value on a tinted fill (not glass: no glass on the card's glass), one accessibility element.
    private func chip(icon: String, tint: Color, text: String, accessibility: String, rim: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(height: VictoryCard.chipIconSlot)
            Text(verbatim: text)
                .font(.headline.monospacedDigit())
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(award.opacity(rim ? 0.8 : 0), lineWidth: 1.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }

    // MARK: - Glow and glints

    /// Warm radial glow behind the card (opacity / scale only; never a blur). Dark mode adds light (`plusLighter`).
    private var glow: some View {
        let on: Bool = stage >= VictoryStage.card
        let blooming: Bool = motion && stage == VictoryStage.card
        let color: Color = VictoryPalette.glow(dark: dark)
        let peak: Double = VictoryPalette.glowPeak(dark: dark)
        // Light mode is wider (improvement plan A3-2); radius and outset move together so the edge is never cut.
        let radius: CGFloat = metrics.width * CGFloat(VictoryPalette.glowRadius(dark: dark))
        let outset: CGFloat = metrics.width * CGFloat(VictoryPalette.glowOutset(dark: dark))
        return RadialGradient(colors: [color.opacity(peak), color.opacity(0)], center: UnitPoint.center,
                              startRadius: 0, endRadius: radius)
            .padding(-outset)
            .scaleEffect(blooming ? 1.05 : 1.0)
            .opacity(on ? 1 : 0)
            .blendMode(dark ? BlendMode.plusLighter : BlendMode.normal)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Ten small static gold glints around the card edge; twinkle in once with the buttons, then stay still.
    private var glintField: some View {
        let on: Bool = stage >= VictoryStage.buttons
        let color: Color = gold
        return GeometryReader { geo in
            ForEach(0..<VictoryCard.glints.count, id: \.self) { (i: Int) in
                let spot: GlintSpot = VictoryCard.glints[i]
                Image(systemName: "sparkle")
                    .font(.system(size: spot.size, weight: .regular))
                    .foregroundStyle(color)
                    .position(x: geo.size.width * spot.x, y: geo.size.height * spot.y)
            }
        }
        .scaleEffect(on ? 1 : 0.85)
        .opacity(on ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
