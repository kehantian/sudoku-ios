import SwiftUI
import UIKit
import SudokuCore

/// Builds the victory screen with its motion switch (PLAN-app8 §5.2): the still final frame from the first frame with
/// Reduce Motion, VoiceOver, or in UI tests unless `-uitest-motion 1` (the same switch as the lesson figures).
struct VictoryHost: View {
    let model: GameModel

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VictoryOverlay(model: model, motion: motion)
    }

    private var motion: Bool {
        if reduceMotion || UIAccessibility.isVoiceOverRunning {
            return false
        }
        return !(app.config.isUITest && !app.config.motion)
    }
}

/// The victory screen (APP-8, PLAN-app8 D1): a full-screen in-place overlay over the dimmed, lightly blurred board:
/// confetti cannons, a glowing gold-tinted glass card whose pieces arrive in sequence with haptics on the same beats
/// (`VictoryScript`), then 下一关 / 下一题 / 再来一局 and 返回. Motion off: the final frame at once and one success
/// haptic. A tap before the end jumps to the final frame (D12). Leaving removes the overlay (and its task / haptics).
struct VictoryOverlay: View {
    let model: GameModel
    let motion: Bool

    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Current reveal stage; `.settled` from the first frame when motion is off (no transaction to suppress).
    @State private var stage: VictoryStage
    /// Completion time: t = 0 of the beats and of the confetti.
    @State private var start: Date
    /// The confetti layer exists (motion only, until the settled beat or the scene leaves `.active`).
    @State private var confettiOn: Bool
    /// Time (ms) of the last beat that played; -1 = none (`VictoryScript.skipHaptic`).
    @State private var firedUpTo: Int = -1
    @State private var hapticTick: Int = 0
    @State private var hapticKind: VictoryHaptic? = nil
    @State private var sealTrigger: Int = 0

    init(model: GameModel, motion: Bool) {
        self.model = model
        self.motion = motion
        _stage = State(initialValue: motion ? VictoryStage.backdrop : VictoryStage.settled)
        _start = State(initialValue: Date())
        _confettiOn = State(initialValue: motion)
    }

    private var dark: Bool {
        return colorScheme == ColorScheme.dark
    }

    private var facts: VictoryFacts {
        return VictoryOverlay.facts(model)
    }

    /// The facts of `model.summary` (computed once at completion); the live game values as a fallback.
    static func facts(_ model: GameModel) -> VictoryFacts {
        if let s = model.summary {
            return VictoryFacts(seconds: s.seconds, hints: s.hints, mistakes: s.mistakes,
                                isNewBestTime: s.isNewBestTime, hadBestTime: s.hadBestTime, streak: s.streak,
                                isNewBestStreak: s.isNewBestStreak)
        }
        return VictoryFacts(seconds: model.finalSeconds, hints: model.state.hintsUsed, mistakes: model.state.mistakes,
                            isNewBestTime: false, hadBestTime: false, streak: nil, isNewBestStreak: false)
    }

    var body: some View {
        ZStack {
            backdrop
            content
            confetti
        }
        .background {
            hapticsCarrier
        }
        .contentShape(Rectangle())
        .gesture(TapGesture().onEnded { skip() },
                 including: stage < VictoryStage.settled ? GestureMask.all : GestureMask.subviews)
        .accessibilityAddTraits(.isModal)
        .task(id: model.completionTick) {
            await run()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != ScenePhase.active {
                interrupt()
            }
        }
        .onChange(of: reduceMotion) { _, on in
            if on {
                skip()
                confettiOn = false
            }
        }
    }

    // MARK: - Layers

    /// Black scrim (25 % light, 50 % dark) over an ultra-thin material, fading in with the cannons.
    private var backdrop: some View {
        let on: Bool = stage >= VictoryStage.cannons
        return ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
            Color.black.opacity(dark ? 0.5 : 0.25)
        }
        .ignoresSafeArea()
        .opacity(on ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: on)
        .accessibilityHidden(true)
    }

    /// Card and buttons, vertically centred; the scroll view is only a safety net for large Dynamic Type.
    private var content: some View {
        GeometryReader { geo in
            ScrollView {
                column(width: geo.size.width)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func column(width: CGFloat) -> some View {
        let regular: Bool = width >= 700
        let cardWidth: CGFloat = max(200, min(regular ? 460 : 400, width - 48))
        let metrics = VictoryCardMetrics(width: cardWidth, regular: regular)
        return VStack(spacing: 28) {
            VictoryCard(facts: facts, stage: stage, motion: motion, dark: dark, metrics: metrics,
                        gameTitle: S.gameTitle(model.request), sealTrigger: sealTrigger, start: start)
            buttons
                .frame(width: cardWidth)
        }
        .padding(.vertical, 24)
    }

    @ViewBuilder
    private var confetti: some View {
        if motion && confettiOn {
            let f: VictoryFacts = facts
            ConfettiLayer(pieces: Confetti.plan(f, seed: Confetti.seed(f)),
                          colors: VictoryPalette.confetti(mode: model.request.mode), start: start)
                .ignoresSafeArea()
        }
    }

    /// Haptics carrier: exists only while 触感反馈 is on (the `GameHaptics` pattern).
    @ViewBuilder
    private var hapticsCarrier: some View {
        if app.settings.haptics {
            VictoryHaptics(tick: hapticTick, kind: hapticKind)
        }
    }

    // MARK: - Buttons

    private var hasNext: Bool {
        switch model.request.source {
        case .level(let n):
            return n < LevelCatalog.levelCount
        case .random:
            return true
        case .infinite:
            return true
        }
    }

    private var nextTitle: String {
        switch model.request.source {
        case .level:
            return S.nextLevel
        case .random:
            return S.playAgain
        case .infinite:
            return S.nextPuzzle
        }
    }

    /// 下一关 (prominent glass) and 返回 (glass): fade up at the buttons beat and take taps from then on; they join the
    /// accessibility tree when the screen has settled (so `completion_next` existing means "final frame").
    private var buttons: some View {
        let on: Bool = stage >= VictoryStage.buttons
        return VStack(spacing: 12) {
            if hasNext {
                Button {
                    goNext()
                } label: {
                    Text(nextTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .primaryGlassButton()
                .accessibilityIdentifier("completion_next")
            }
            Button {
                goBack()
            } label: {
                Text(S.back)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .secondaryGlassButton()
            .accessibilityIdentifier("completion_back")
        }
        .opacity(on ? 1 : 0)
        .offset(y: on ? 0 : 12)
        .allowsHitTesting(on)
        .accessibilityHidden(stage < VictoryStage.settled)
    }

    private func goNext() {
        let request = model.request
        model.showsCompletion = false
        app.playNext(after: request)
    }

    private func goBack() {
        model.showsCompletion = false
        app.leaveGame()
    }

    // MARK: - Choreography

    /// Spring of every reveal (the count-up has its own timeline, the shimmer its own animation).
    private static let reveal: Animation = Animation.spring(response: 0.42, dampingFraction: 0.72)

    /// Walks the beats once per completion. Motion off: the one success haptic. A skip or an interruption leaves the
    /// stage at `.settled`; later beats then play nothing, and the settled beat still removes the confetti.
    private func run() async {
        let script: VictoryScript = VictoryScript.make(facts, motion: motion)
        if !script.motion {
            fire(VictoryHaptic.success, at: 0)
            return
        }
        let begin: Date = start
        for beat in script.beats {
            let wait: Double = begin.addingTimeInterval(Double(beat.ms) / 1000.0).timeIntervalSinceNow
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
            }
            if Task.isCancelled { return }
            if beat.stage == VictoryStage.settled {
                confettiOn = false
            }
            if stage >= beat.stage { continue }
            withAnimation(VictoryOverlay.reveal) {
                stage = beat.stage
            }
            if beat.stage == VictoryStage.seal {
                sealTrigger += 1
            }
            if let haptic = beat.haptic {
                fire(haptic, at: beat.ms)
            } else {
                firedUpTo = beat.ms
            }
        }
    }

    private func fire(_ haptic: VictoryHaptic, at ms: Int) {
        firedUpTo = ms
        hapticKind = haptic
        hapticTick &+= 1
    }

    /// Tap before the end (or Reduce Motion turned on): the final frame at once; the success haptic if it has not
    /// played yet. Confetti already falling keeps falling until the settled beat.
    private func skip() {
        guard stage < VictoryStage.settled else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            stage = VictoryStage.settled
        }
        let script: VictoryScript = VictoryScript.make(facts, motion: motion)
        if let haptic = script.skipHaptic(firedUpTo: firedUpTo) {
            fire(haptic, at: firedUpTo)
        }
    }

    /// The scene left `.active` (home button, lock): the still final frame, no haptic, no confetti; never replayed.
    private func interrupt() {
        confettiOn = false
        guard stage < VictoryStage.settled else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            stage = VictoryStage.settled
        }
    }
}

/// Invisible carrier of the victory haptics (present only while 触感反馈 is on): each `tick` plays `kind`.
struct VictoryHaptics: View {
    let tick: Int
    let kind: VictoryHaptic?

    var body: some View {
        let current: VictoryHaptic? = kind
        Color.clear
            .sensoryFeedback(trigger: tick) { (_: Int, _: Int) -> SensoryFeedback? in
                return VictoryHaptics.feedback(current)
            }
            .accessibilityHidden(true)
    }

    nonisolated static func feedback(_ haptic: VictoryHaptic?) -> SensoryFeedback? {
        guard let h = haptic else { return nil }
        switch h {
        case .heavy(let intensity):
            return SensoryFeedback.impact(weight: SensoryFeedback.Weight.heavy, intensity: intensity)
        case .rigid(let intensity):
            return SensoryFeedback.impact(flexibility: SensoryFeedback.Flexibility.rigid, intensity: intensity)
        case .success:
            return SensoryFeedback.success
        }
    }
}
