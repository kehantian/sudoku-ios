import SwiftUI
import UIKit
import SudokuCore

enum VictoryPresentation: Equatable {
    case waitingForSweep
    case animated
    case settled

    /// `sweepSkipped`: the player tapped during the final sweep (follow-up F1). The victory screen is then the
    /// settled one, and stays so after the sweep has gone (the choreography never starts late).
    static func make(hasActiveSweep: Bool, sweepSkipped: Bool = false, reduceMotion: Bool, voiceOverEnabled: Bool,
                     config: UITestConfig) -> VictoryPresentation {
        if sweepSkipped || reduceMotion || voiceOverEnabled || (config.isUITest && !config.motion) {
            return VictoryPresentation.settled
        }
        return hasActiveSweep ? VictoryPresentation.waitingForSweep : VictoryPresentation.animated
    }
}

/// Leaving the victory screen (polish P11, B11): it fades for 0.2 s while the next screen comes in. `on` is
/// `BoardMotion.isOn`; off, it is gone at once.
enum VictoryExit {
    static let duration: Double = 0.2

    static func animation(_ on: Bool) -> Animation? {
        return on ? Animation.easeOut(duration: duration) : nil
    }

    /// The finished game and the next one, when they change places inside one screen (`GameScreen`).
    @MainActor
    static func transition(_ on: Bool) -> AnyTransition {
        return on ? AnyTransition.opacity : AnyTransition.identity
    }
}

/// Animated victory waits for the final sweep. Reduce Motion, VoiceOver and UI tests without `-uitest-motion 1`
/// get the settled screen immediately while the board manages its sweep independently. A tap during the wait
/// (follow-up F1) ends the sweep and opens the settled screen with its one success haptic, as a tap during the
/// choreography jumps to the final frame (`VictoryOverlay.skip`); the game layout takes no taps once completed.
/// Both taps land on a `VictoryTapCatcher`.
struct VictoryHost: View {
    let model: GameModel
    /// The board's global frame (`GameContent`, UI-test probe only; `.zero` otherwise).
    let boardFrame: CGRect

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    /// The final sweep was skipped by a tap. This host lives only while the victory screen shows, so 重新开始 or the
    /// next game starts from false.
    @State private var sweepSkipped: Bool = false

    var body: some View {
        let presentation: VictoryPresentation = VictoryPresentation.make(
            hasActiveSweep: !model.unitSweeps.isEmpty, sweepSkipped: sweepSkipped, reduceMotion: reduceMotion,
            voiceOverEnabled: voiceOverEnabled, config: app.config)
        if presentation != VictoryPresentation.waitingForSweep {
            VictoryOverlay(model: model, motion: presentation == VictoryPresentation.animated,
                           probe: VictoryHost.probe(app.config), boardFrame: boardFrame)
        } else {
            // Over the whole game content while the final sweep runs.
            VictoryTapCatcher {
                skipSweep()
            }
            .accessibilityHidden(true)
        }
    }

    private func skipSweep() {
        sweepSkipped = true
        model.skipUnitSweeps()
    }

    /// The UI-test victory probe (`uitest_victory_probe`): only in UI tests with `-uitest-motion 1`, never otherwise.
    static func probe(_ config: UITestConfig) -> Bool {
        return config.isUITest && config.motion
    }
}

/// Invisible, in front of everything while a tap skips something: the final sweep, then the celebration. It takes every
/// tap for as long as it is there; its owner removes it when there is nothing left to skip. Never there with VoiceOver:
/// that presentation is settled from the start.
///
/// A UIKit control, not a view with `onTapGesture`. It comes in while the last key is still handling its own tap and goes
/// untouched, twice per completion. A control takes a touch only if UIKit hits it when the touch begins, and has no
/// gesture recognizer, so nothing of it can be left for the next tap, the player's first on the buttons.
struct VictoryTapCatcher: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> VictoryTapControl {
        return VictoryTapControl(frame: CGRect.zero)
    }

    func updateUIView(_ control: VictoryTapControl, context: Context) {
        control.action = action
    }

    static func dismantleUIView(_ control: VictoryTapControl, coordinator: ()) {
        control.action = nil
        control.isUserInteractionEnabled = false
    }
}

/// The control of `VictoryTapCatcher`.
final class VictoryTapControl: UIControl {
    var action: (() -> Void)? = nil

    override init(frame: CGRect) {
        super.init(frame: frame)
        addAction(UIAction { [weak self] (_: UIAction) in
            self?.action?()
        }, for: UIControl.Event.touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("made in code only")
    }
}

/// The skip layer of the celebration: a `VictoryTapCatcher` over everything while `isOn`. The beat that ends it is
/// animated, and a view on its way out may still be hit, so the catcher is taken out without the animation.
struct VictorySkipLayer: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        ZStack {
            if isOn {
                VictoryTapCatcher(action: action)
                    .accessibilityHidden(true)
                    .transition(AnyTransition.identity)
            }
        }
        .transaction { (transaction: inout Transaction) in
            transaction.animation = nil
        }
    }
}

/// The victory screen (APP-8, PLAN-app8 D1): a full-screen in-place overlay over the dimmed, lightly blurred board:
/// confetti cannons, a glowing gold-tinted glass card whose pieces arrive in sequence with haptics on the same beats
/// (`VictoryScript`), then 下一关 / 下一题 / 再来一局 and 返回. Motion off: the final frame at once and one success
/// haptic. A tap before the buttons are there jumps to the final frame (D12). Leaving fades the overlay (`VictoryExit`)
/// and ends its beats and haptics at once.
///
/// Until the `.buttons` beat every tap goes to the skip layer (`VictorySkipLayer`), and there are no buttons yet, only
/// their space. From that beat on there are the buttons and nothing else that listens (`VictoryStage.tapSkips`). So a tap
/// meets the same buttons after the celebration as on the still screen, which is settled from its first frame. That is on
/// purpose: on iOS 27.2 the first tap after the celebration often got lost (`test20`), on the still screen never
/// (`test07`). A SwiftUI tap gesture that comes and goes here, and buttons that wait unseen, were what set the two apart;
/// neither should come back.
struct VictoryOverlay: View {
    let model: GameModel
    let motion: Bool
    /// UI tests with `-uitest-motion 1` only: the hidden `uitest_victory_probe` (`VictoryProbeLabel`).
    let probe: Bool
    /// The board's global frame, reported by the probe (`.zero` without it).
    let boardFrame: CGRect

    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Current reveal stage; `.settled` from the first frame when motion is off (no transaction to suppress).
    @State private var stage: VictoryStage
    /// Completion time: t = 0 of the beats and of the confetti.
    @State private var start: Date
    /// The confetti layer exists (motion only, until its last piece has ended or the scene leaves `.active`).
    @State private var confettiOn: Bool
    /// Time (ms after `start`) of a tap-to-skip; nil = not skipped. From then on only the pieces in flight at that
    /// moment are drawn, and the layer goes when they end (no later shower).
    @State private var skippedAtMs: Int? = nil
    /// UI-test probe: every stage this overlay set, in order: the initial one (seeded in `init`), then each change,
    /// appended where `stage` is assigned (`run`, `skip`, `interrupt`), never from `onAppear` / `onChange`, whose
    /// order against the beat task is not defined and which can coalesce changes (CI fixes). Empty without `probe`.
    @State private var probeStages: [Int]
    /// Time (ms) of the last beat that played; -1 = none (`VictoryScript.skipHaptic`).
    @State private var firedUpTo: Int = -1
    @State private var hapticTick: Int = 0
    @State private var hapticKind: VictoryHaptic? = nil
    @State private var sealTrigger: Int = 0
    /// The open share page (improvement plan C, slice S2) with its rendered card; nil = closed.
    @State private var shareItem: ShareCardItem? = nil
    /// The card made ahead of the tap (polish P11, C4). Not observed: see `PreparedShareCard`.
    @State private var prepared: PreparedShareCard = PreparedShareCard()
    /// UI-test probe: how often 「分享」 was tapped, and how often it then had a card to open; and the taps that the skip
    /// layer took.
    @State private var probeShareTaps: Int = 0
    @State private var probeSharePages: Int = 0
    @State private var probeCaughtTaps: Int = 0
    /// 下一关 or 返回 was tapped: the screen fades out and takes no more taps.
    @State private var leaving: Bool = false

    init(model: GameModel, motion: Bool, probe: Bool, boardFrame: CGRect) {
        self.model = model
        self.motion = motion
        self.probe = probe
        self.boardFrame = boardFrame
        let initial: VictoryStage = motion ? VictoryStage.backdrop : VictoryStage.settled
        _stage = State(initialValue: initial)
        _probeStages = State(initialValue: probe ? [initial.rawValue] : [])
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
        .overlay(alignment: Alignment.topLeading) {
            probeLabel
        }
        .overlay(alignment: Alignment.topTrailing) {
            if !stage.tapSkips {
                shareButton
                    .transition(AnyTransition.opacity)
            }
        }
        .overlay {
            VictorySkipLayer(isOn: stage.tapSkips) {
                if probe {
                    probeCaughtTaps += 1
                }
                skip()
            }
        }
        .background {
            hapticsCarrier
        }
        .accessibilityAddTraits(.isModal)
        .task(id: model.completionTick) {
            await run()
        }
        .task(id: skippedAtMs) {
            await removeConfettiAtEnd()
        }
        .task(id: shareKey) { [key = self.shareKey] in
            await prepareShare(key)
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
        .sheet(item: $shareItem) { (item: ShareCardItem) in
            ShareSheet(item: item, saver: PhotoSaver.make(isUITest: app.config.isUITest), motion: motion,
                       close: { shareItem = nil })
                .presentationDetents([.large])
                .zoomDestination(ZoomSource.share)
        }
        .onChange(of: app.quickActionToken) { _, _ in
            // A home-screen quick action closes this screen's presentations before it navigates (APP-14).
            shareItem = nil
        }
        .opacity(leaving ? 0 : 1)
        .allowsHitTesting(!leaving)
    }

    // MARK: - Layers

    /// Scrim over an ultra-thin material, fading in with the cannons: black 50 % in dark, white 45 % in light
    /// (`VictoryPalette.scrim`, improvement plan A3-2).
    private var backdrop: some View {
        let on: Bool = stage >= VictoryStage.cannons
        return ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
            VictoryPalette.scrimColor(dark: dark)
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

    /// The pieces to draw: the whole plan, or after a skip only those in flight at the skip.
    private var confettiPieces: [ConfettiPiece] {
        return Confetti.pieces(facts, skippedAtMs: skippedAtMs)
    }

    @ViewBuilder
    private var confetti: some View {
        if motion && confettiOn {
            let pieces: [ConfettiPiece] = confettiPieces
            if !pieces.isEmpty {
                ConfettiLayer(pieces: pieces, colors: VictoryPalette.confetti(mode: model.request.mode, dark: dark),
                              start: start)
                    .ignoresSafeArea()
            }
        }
    }

    /// UI-test probe (built only with `probe`): invisible, readable by XCUITest inside the modal overlay.
    @ViewBuilder
    private var probeLabel: some View {
        if probe {
            VictoryProbeLabel(text: VictoryProbeLabel.text(stages: probeStages, skippedAtMs: skippedAtMs,
                                                           boardFrame: boardFrame))
            VictoryProbeLabel(text: VictoryProbeLabel.shareText(taps: probeShareTaps, pages: probeSharePages,
                                                                caught: probeCaughtTaps),
                              identifier: "uitest_share_probe")
            TouchProbe()
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
        }
    }

    /// Haptics carrier: exists only while 触感反馈 is on (the `GameHaptics` pattern).
    @ViewBuilder
    private var hapticsCarrier: some View {
        if app.settings.haptics && !leaving {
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

    /// 下一关 (prominent glass) and 返回 (glass). Their space is there from the first frame, so the card never moves; the
    /// buttons are made at the buttons beat, fade up and take taps from then on. They join the accessibility tree when
    /// the screen has settled (so `completion_next` existing means "final frame").
    private var buttons: some View {
        buttonColumn
            .hidden()
            .accessibilityHidden(true)
            .overlay {
                if !stage.tapSkips {
                    buttonColumn
                        .accessibilityHidden(stage < VictoryStage.settled)
                        .transition(AnyTransition.offset(y: 12).combined(with: AnyTransition.opacity))
                }
            }
    }

    private var buttonColumn: some View {
        VStack(spacing: 12) {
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
    }

    /// 「分享」 (improvement plan C, slice S2): one icon-only glass button in the top trailing corner, under the empty
    /// navigation bar. It is part of this overlay, not a toolbar item (the plan's fallback): the overlay is modal
    /// for accessibility, so a bar item would sit outside it, and nothing here can move the board that `test20`
    /// probes. Like 下一关 it is made at the buttons beat, fades in, and joins the accessibility tree when the screen has
    /// settled. Never shown or opened automatically.
    private var shareButton: some View {
        Button {
            openShare()
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .glassCircleButton()
        .accessibilityLabel(S.share)
        .accessibilityIdentifier("completion_share")
        // On the button itself: outside the padding it would stretch the element over it, and VoiceOver and the UI
        // tests, which tap the middle of the element, would miss the middle of the circle.
        .accessibilityHidden(stage < VictoryStage.settled)
        // The circle: the radius is larger than half the button at any text size.
        .zoomSource(ZoomSource.share, cornerRadius: 100)
        .padding(.top, 8)
        .padding(.trailing, 16)
    }

    private var cardFacts: ShareCardFacts {
        return ShareCardFacts(state: model.state, request: model.request, facts: facts)
    }

    /// Opens the share page with the card in the appearance the app is showing: the prepared one, or, right after the
    /// celebration, one made now. The tap always wins over a preparation that is still running (`PreparedShareCard.take`).
    private func openShare() {
        if probe {
            probeShareTaps += 1
        }
        guard shareItem == nil else { return }
        let page: ShareCardItem? = prepared.take(facts: cardFacts, dark: dark)
        if probe && page != nil {
            probeSharePages += 1
        }
        shareItem = page
    }

    /// When the card is made, and for which appearance; a change of either starts `prepareShare` again. Never while the
    /// share page is open or opening.
    private struct ShareKey: Equatable {
        let due: Bool
        let dark: Bool
    }

    private var shareKey: ShareKey {
        let due: Bool = PreparedShareCard.isDue(settled: stage == VictoryStage.settled, confetti: confettiOn,
                                                active: scenePhase == ScenePhase.active && !leaving
                                                    && shareItem == nil)
        return ShareKey(due: due, dark: dark)
    }

    private func prepareShare(_ key: ShareKey) async {
        prepared.appearance(dark: key.dark)
        guard key.due else { return }
        await prepared.prepare(facts: cardFacts, dark: key.dark)
    }

    private func goNext() {
        leave { (exit: Animation?) in
            // The finished game and the next one may change places inside one screen (`GameScreen`).
            withAnimation(exit) {
                app.playNext(after: model.request)
            }
        }
    }

    private func goBack() {
        leave { (_: Animation?) in
            app.leaveGame()
        }
    }

    /// Fades this screen while `go` brings the next one in (polish P11, B11). `showsCompletion` stays set, so the
    /// finished game does not get its bar and its controls back on the way out.
    private func leave(_ go: (Animation?) -> Void) {
        guard !leaving else { return }
        let exit: Animation? = VictoryExit.animation(BoardMotion.isOn(reduceMotion: reduceMotion, config: app.config))
        let before: [Route] = app.path
        withAnimation(exit) {
            leaving = true
        }
        go(exit)
        if app.path == before {
            // Nowhere to go: the finished board.
            model.showsCompletion = false
        }
    }

    // MARK: - Choreography

    /// Spring of every reveal (the count-up has its own timeline, the shimmer its own animation).
    private static let reveal: Animation = Animation.spring(response: 0.42, dampingFraction: 0.72)

    /// Walks the beats once per completion. Motion off: the one success haptic. A skip or an interruption leaves the
    /// stage at `.settled`; later beats then play nothing. The confetti layer is removed on its own clock
    /// (`removeConfettiAtEnd`), not by the settled beat.
    private func run() async {
        // The final board sweep may have ended after the scene became inactive.
        guard scenePhase == ScenePhase.active else {
            interrupt()
            return
        }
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
            if Task.isCancelled || leaving { return }
            if stage >= beat.stage { continue }
            withAnimation(VictoryOverlay.reveal) {
                stage = beat.stage
            }
            recordProbe(beat.stage)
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

    /// UI-test probe: remembers each stage set after the initial one (kept after settling, so a test can see the
    /// beats really ran). Called right after every assignment of `stage`, so the list is exactly the order of the
    /// assignments: strictly ascending, from the initial stage to `.settled`.
    private func recordProbe(_ shown: VictoryStage) {
        guard probe else { return }
        probeStages.append(shown.rawValue)
    }

    private func fire(_ haptic: VictoryHaptic, at ms: Int) {
        firedUpTo = ms
        hapticKind = haptic
        hapticTick &+= 1
    }

    /// Removes the confetti layer when its last piece has ended: by 3.0 s (3.3 s with a record) after completion
    /// whatever the beats do (`Confetti.boundMs`), sooner after a skip. Restarted by a skip (`skippedAtMs`).
    private func removeConfettiAtEnd() async {
        guard motion && confettiOn else { return }
        let endMs: Int = Confetti.endMs(confettiPieces)
        let wait: Double = start.addingTimeInterval(Double(endMs) / 1000.0).timeIntervalSinceNow
        if wait > 0 {
            try? await Task.sleep(for: .seconds(wait))
        }
        if Task.isCancelled { return }
        confettiOn = false
    }

    /// Tap before the end (or Reduce Motion turned on): the final frame at once; the success haptic if it has not
    /// played yet. Only confetti already falling at the tap keeps falling (no later shower); the layer goes when it
    /// ends.
    private func skip() {
        guard stage < VictoryStage.settled else { return }
        let elapsed: Double = Date().timeIntervalSince(start) * 1000.0
        skippedAtMs = max(0, Int(elapsed.rounded(.down)))
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            stage = VictoryStage.settled
        }
        recordProbe(VictoryStage.settled)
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
        recordProbe(VictoryStage.settled)
    }
}

/// UI-test-only victory probe (APP-8 review fixes), placed like `NavProbeLabel`: an invisible 1-pt text inside the
/// modal overlay whose accessibility label is, e.g., `"stages=0,1,2,…,15 skip=-1 board=16.0,118.0,370.0,370.0"`:
/// every stage the overlay showed (the initial one, then each change), the skip time in ms (-1 = none) and the board's
/// global frame (x, y, width, height). Built only with `-uitest-motion 1` in UI tests (`VictoryHost.probe`).
/// A second one, `uitest_share_probe`, reads `"taps=1 pages=1 caught=0"`: the taps on 「分享」 that reached the screen,
/// those that had a card to open, and the taps that went to the skip layer instead of a button.
struct VictoryProbeLabel: View {
    let text: String
    var identifier: String = "uitest_victory_probe"

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 1))
            .foregroundStyle(Color.clear)
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityIdentifier(identifier)
    }

    static func shareText(taps: Int, pages: Int, caught: Int) -> String {
        return "taps=" + String(taps) + " pages=" + String(pages) + " caught=" + String(caught)
    }

    static func text(stages: [Int], skippedAtMs: Int?, boardFrame: CGRect) -> String {
        let list: String = stages.map { (n: Int) -> String in String(n) }.joined(separator: ",")
        let skip: Int = skippedAtMs ?? -1
        let values: [CGFloat] = [boardFrame.minX, boardFrame.minY, boardFrame.width, boardFrame.height]
        let board: String = values.map { (v: CGFloat) -> String in
            String(format: "%.1f", Double(v))
        }.joined(separator: ",")
        return "stages=" + list + " skip=" + String(skip) + " board=" + board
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
