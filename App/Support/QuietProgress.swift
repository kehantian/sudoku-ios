import SwiftUI

/// Progress that stays quiet (polish P6, B1): work that ends within `delay` shows no indicator at all, longer work
/// fades one in. Used by 「生成中」 (`GameView`) and 「正在分析…」 (`ExplainPanelChrome`).
enum QuietProgress {
    /// Seconds of work before an indicator may show.
    static let delay: TimeInterval = 0.3

    /// One round of the indicator, the body of `View.quietProgress`: hidden at once and, while the work is `active`,
    /// shown after `delay`. A cancelled round shows nothing: the work ended (SwiftUI cancels the task when `active`
    /// changes) or the screen went away. `sleep` is a parameter so tests can script the clock.
    @MainActor
    static func run(active: Bool, sleep: (TimeInterval) async -> Void, show: (Bool) -> Void) async {
        if Task.isCancelled { return }
        show(false)
        guard active else { return }
        await sleep(QuietProgress.delay)
        if Task.isCancelled { return }
        show(true)
    }

    /// A panel title while its content loads. In the quiet time the title does not flip: it stays at `held`, the title
    /// of the content that was there before, or keeps its place unseen when there was none (the panel just opened).
    /// Once the indicator is `visible`, or nothing loads, it is `current`.
    static func title(_ current: String, held: String?, loading: Bool, visible: Bool) -> QuietTitle {
        if !loading || visible {
            return QuietTitle(text: current, isShown: true)
        }
        guard let before = held else {
            return QuietTitle(text: current, isShown: false)
        }
        return QuietTitle(text: before, isShown: true)
    }
}

/// What `QuietProgress.title` says to draw.
struct QuietTitle: Equatable {
    let text: String
    let isShown: Bool
}

extension View {
    /// Sets `visible` to true once `active` has been true for `QuietProgress.delay`, and to false as soon as it is not.
    /// Attach it to a view that outlives the indicator: a view on its way out keeps its tasks until its transition
    /// ends, so an indicator that timed itself could still pop up while it fades away.
    @MainActor
    func quietProgress(active: Bool, visible: Binding<Bool>) -> some View {
        return self.task(id: active) {
            await QuietProgress.run(active: active, sleep: { (wait: TimeInterval) async -> Void in
                try? await Task.sleep(for: .seconds(wait))
                return
            }, show: { (value: Bool) in
                if visible.wrappedValue != value {
                    visible.wrappedValue = value
                }
            })
        }
    }
}

/// Timing of the small glass chrome that comes and goes over a board (polish P6, B1 and B2): 「生成中」, the
/// 「还有错误」 toast, the idle hint. `on` is `BoardMotion.isOn`; off, everything is in its end state at once.
enum ChromeMotion {
    static let duration: Double = 0.2

    static func animation(_ on: Bool) -> Animation? {
        return on ? Animation.easeInOut(duration: duration) : nil
    }

    @MainActor
    static func transition(_ on: Bool) -> AnyTransition {
        return on ? AnyTransition.opacity : AnyTransition.identity
    }
}

/// A slot in which one glass capsule comes and goes (polish P6, B2). The slot takes the space it is offered, with or
/// without a capsule, so the glass group around it never changes its frame and the capsule enters and leaves in its
/// final place: only its glass (`glassMaterialize` on the capsule) and its content fade.
struct GlassCapsuleSlot<Capsule: View>: View {
    /// The capsule shown now; nil = none. Another value is another capsule: the old one leaves, the new one enters.
    private let id: Int?
    private let motion: Bool
    private let alignment: Alignment
    private let capsule: Capsule

    init(id: Int?, motion: Bool, alignment: Alignment = Alignment.center, @ViewBuilder capsule: () -> Capsule) {
        self.id = id
        self.motion = motion
        self.alignment = alignment
        self.capsule = capsule()
    }

    var body: some View {
        GlassGroup {
            ZStack(alignment: alignment) {
                Color.clear
                    .allowsHitTesting(false)
                if let current = id {
                    capsule
                        .id(current)
                        .transition(ChromeMotion.transition(motion))
                }
            }
        }
        .animation(ChromeMotion.animation(motion), value: id)
    }
}
