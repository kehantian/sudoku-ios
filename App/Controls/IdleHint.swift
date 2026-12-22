import SwiftUI
import UIKit
import SudokuCore

// The idle hint (APP-18, PLAN-idle-hint; KT t159u): after two minutes without input on the game screen a small glass
// capsule names where to look (「试试第 2 行第 2 列」, or 「还有错误」) and the named cell flashes. Showing or hiding it
// counts as nothing; a tap on it is 提示. Only `GameContent` builds these views, so lessons and practice boards never
// show them.

/// When the idle-hint countdown may run (PLAN-idle-hint §2.3). Losing eligibility hides the capsule and stops the
/// countdown; gaining it starts a fresh one (`IdleHintTimer`).
enum IdleHintGate {
    /// - `setting`: 自动提示 in 更多.
    /// - `isUITest`, `uiTestSeconds`: in UI tests the hint is off unless `-uitest-idle-hint <seconds>` is passed.
    /// - `sceneActive`: not in the background, the app switcher, Control Center or a call.
    /// - `visible`: the game screen is on screen (its view can stay alive in a hidden tab).
    /// - `explainOpen`, `lessonOpen`, `dialogOpen` (重新开始 / 跳过), `completed` (or the victory screen).
    static func isEligible(setting: Bool, isUITest: Bool, uiTestSeconds: Double?, sceneActive: Bool, visible: Bool,
                           explainOpen: Bool, lessonOpen: Bool, dialogOpen: Bool, completed: Bool) -> Bool {
        if !setting { return false }
        if isUITest && uiTestSeconds == nil { return false }
        if !sceneActive || !visible { return false }
        if explainOpen || lessonOpen || dialogOpen || completed { return false }
        return true
    }
}

/// Key of `GameContent`'s idle-hint task: any input (`GameModel.idleSerial`) or a change of eligibility restarts it.
struct IdleTaskKey: Hashable {
    let serial: Int
    let eligible: Bool
}

/// Where the capsule goes (PLAN-idle-hint §4.3). Nothing is inserted into the layout, so the board never moves.
enum IdleHintPlacement: Equatable {
    /// iPhone: centred in the board → action row gap (the slot of 「还有错误」), directly above the action row.
    case gap
    /// Wide (iPad landscape): above the action keys in the controls column, its bottom 10 pt above them.
    case aboveControls
    /// Inside the board, 16 pt from its bottom edge, or from its top edge when the bottom spot would cover a
    /// flashed cell (and the top one would not).
    case insideBoard(top: Bool)

    /// The smallest usable capsule height in the iPhone gap.
    static let minGapHeight: CGFloat = 28
    /// Distance from the board's edge in `insideBoard`.
    static let boardInset: CGFloat = 16
    /// Space between the capsule and the action keys in `aboveControls`.
    static let controlsGap: CGFloat = 10

    /// `height`: the capsule's height (`GameContent.idleBannerHeight`); `flashed`: the cells that flash.
    static func choose(metrics: GameMetrics, height: CGFloat, flashed: [Int]) -> IdleHintPlacement {
        if metrics.topAligned && !metrics.isWide {
            if metrics.boardToActions - 4 >= IdleHintPlacement.minGapHeight {
                return IdleHintPlacement.gap
            }
            return inside(boardSide: metrics.boardSide, height: height, flashed: flashed)
        }
        if metrics.isWide && (metrics.boardSide - metrics.controlsHeight) / 2 >= height + 12 {
            return IdleHintPlacement.aboveControls
        }
        return inside(boardSide: metrics.boardSide, height: height, flashed: flashed)
    }

    /// The placements `choose` can return for this layout, whatever flashes: where `GameContent` keeps a slot for the
    /// capsule to come and go in (polish P6, B2). In the board the edge depends on the flashed cells, so both count.
    static func possible(metrics: GameMetrics, height: CGFloat) -> [IdleHintPlacement] {
        let usual: IdleHintPlacement = choose(metrics: metrics, height: height, flashed: [])
        if case .insideBoard = usual {
            return [IdleHintPlacement.insideBoard(top: false), IdleHintPlacement.insideBoard(top: true)]
        }
        return [usual]
    }

    /// Capsule height: the scaled 32 pt (`base`), at most 4 pt less than the iPhone gap (at least 20); elsewhere at
    /// most 44 pt (PLAN-idle-hint §4.2). `GameContent` passes its `@ScaledMetric`.
    static func bannerHeight(metrics: GameMetrics, base: CGFloat) -> CGFloat {
        if metrics.topAligned && !metrics.isWide {
            return max(20, min(base, metrics.boardToActions - 4))
        }
        return min(base, 44)
    }

    /// The capsule's tappable slot inside its host, placed with edge padding only, so the button (`idle_hint`) always
    /// lies within its host's layout bounds and nothing is moved by an `.offset` (APP-18 re-review 4 R5-1: an
    /// interactive overlay translated outside its host is not reliably hit-tested or reported to XCTest there).
    /// Hosts (`GameContent`):
    /// - `.gap`: the action row with its `boardToActions` top padding (iPhone). That padding is the board → action row
    ///   gap, so the slot is the whole gap: inset 0 from the host's top edge, height `max(gap, height)`.
    /// - `.insideBoard`: the board; `boardInset` from its bottom (or top) edge.
    /// - `.aboveControls`: the controls column centred in a board-high container (iPad landscape); the slot ends
    ///   `controlsGap` above the column's top (the action keys), in the container's clearance above the column.
    /// `height`: `bannerHeight`. The capsule is centred vertically in the slot.
    func slot(metrics: GameMetrics, height: CGFloat) -> IdleHintSlot {
        switch self {
        case .gap:
            return IdleHintSlot(fromTop: true, inset: 0, height: max(metrics.boardToActions, height))
        case .insideBoard(let top):
            return IdleHintSlot(fromTop: top, inset: IdleHintPlacement.boardInset, height: height)
        case .aboveControls:
            let clearance: CGFloat = (metrics.boardSide - metrics.controlsHeight) / 2
            let inset: CGFloat = max(0, clearance - IdleHintPlacement.controlsGap - height)
            return IdleHintSlot(fromTop: true, inset: inset, height: height)
        }
    }

    /// Bottom unless a flashed cell's row meets the bottom band and none meets the top band.
    static func inside(boardSide: CGFloat, height: CGFloat, flashed: [Int]) -> IdleHintPlacement {
        let side: CGFloat = floor(boardSide / 9 * 2) / 2
        let total: CGFloat = side * 9
        let inset: CGFloat = IdleHintPlacement.boardInset
        let coversBottom: Bool = covers(flashed, side: side, from: total - inset - height, to: total - inset)
        if !coversBottom {
            return IdleHintPlacement.insideBoard(top: false)
        }
        let coversTop: Bool = covers(flashed, side: side, from: inset, to: inset + height)
        return IdleHintPlacement.insideBoard(top: !coversTop)
    }

    /// True when the row of any of `cells` overlaps the band [from, to] (board coordinates, points).
    private static func covers(_ cells: [Int], side: CGFloat, from low: CGFloat, to high: CGFloat) -> Bool {
        for cell in cells where cell >= 0 && cell < 81 {
            let top: CGFloat = CGFloat(cell / 9) * side
            let bottom: CGFloat = top + side
            if top < high && bottom > low {
                return true
            }
        }
        return false
    }
}

/// Where the capsule's tappable slot lies in its host (`IdleHintPlacement.slot`): `inset` from the host's top edge
/// (`fromTop`) or from its bottom edge, `height` the slot's height. `GameContent` applies it as edge padding in an
/// overlay aligned to the same edge, so the slot never leaves the host.
struct IdleHintSlot: Equatable {
    let fromTop: Bool
    let inset: CGFloat
    let height: CGFloat

    /// The edge `GameContent` pads (and aligns its overlay to).
    var paddedEdge: Edge.Set {
        return fromTop ? Edge.Set.top : Edge.Set.bottom
    }

    /// The slot's top in the coordinates of a host `hostHeight` high (y down from its top edge).
    func top(hostHeight: CGFloat) -> CGFloat {
        if fromTop {
            return inset
        }
        return hostHeight - inset - height
    }
}

/// The capsule's words (PLAN-idle-hint §3.3): where to look, or 「还有错误」; never a digit or a technique.
enum IdleHintCopy {
    static func text(_ hint: NextHint, voice: S.ExplainVoice) -> String {
        switch hint {
        case .placement(_, let cell, _):
            return S.idleHintTry(cell, voice: voice)
        case .mistakes:
            return S.stillWrong
        case .none:
            return ""
        }
    }
}

/// The glass capsule (PLAN-idle-hint §4.2, §4.6): the `lightbulb` of the 提示 key and one line. A tap opens 讲解 (as
/// 提示); VoiceOver escape dismisses it. `slot` ≥ `height` is the tappable height (the whole iPhone gap). Its glass
/// materialises when it comes and goes in a `GlassCapsuleSlot` (polish P6, B2).
struct IdleHintBanner: View {
    let text: String
    let spoken: String
    let height: CGFloat
    let slot: CGFloat
    /// UI tests only: the shown hint's serial as the accessibility value, so `test23` can tell one shown hint from
    /// the next (APP-18 review N2); "" (no value) outside UI tests.
    let testValue: String
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        Button {
            onOpen()
        } label: {
            capsule
                .frame(height: max(slot, height))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityHint(S.idleHintA11yHint)
        .accessibilityValue(testValue)
        .accessibilityIdentifier("idle_hint")
        .accessibilityAction(.escape) {
            onDismiss()
        }
    }

    private var capsule: some View {
        HStack(spacing: 6) {
            Image(systemName: "lightbulb")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 14)
        .frame(height: height)
        .glassCard(cornerRadius: height / 2, interactive: true)
        .glassMaterialize()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The pulse sequence of the idle hint's flash (PLAN-idle-hint §5; APP-18 re-review 2 F1): three fill pulses (about
/// 2.7 s) once per shown capsule, then a static 22 % fill until it hides. A pure value owned by `GameContent`, above the
/// portrait / landscape layout branches, and keyed by the capsule's serial, so a rotation (which rebuilds the board in
/// another branch) never plays the pulses again; a new capsule (a new serial) does. Nothing repeats forever.
struct HintFlashSequence: Equatable {
    static let restLevel: Double = 0.22
    static let lowLevel: Double = 0.10
    static let highLevel: Double = 0.40
    /// Seconds per half pulse.
    static let halfPulse: Double = 0.45
    static let pulses: Int = 3
    /// Half pulses before the rest fill: low → high → low, `pulses` times.
    static let halfSteps: Int = 2 * HintFlashSequence.pulses

    /// The capsule this sequence belongs to; 0 = none yet.
    private(set) var serial: Int = 0
    /// Half pulses done (odd: high, even: low).
    private(set) var step: Int = 0
    /// The rest fill is reached (or the frame is still); no more pulses for `serial`.
    private(set) var finished: Bool = true

    init() {}

    /// Starts the sequence of the capsule `newSerial` (> 0). True when pulses are to be played: a new serial and not
    /// `still`. The same serial again (its task started once more) never restarts them; an unfinished sequence goes
    /// straight to the rest fill.
    mutating func begin(serial newSerial: Int, still: Bool) -> Bool {
        if newSerial <= 0 {
            return false
        }
        if newSerial == serial {
            finished = true
            return false
        }
        serial = newSerial
        step = 0
        finished = still
        return !still
    }

    /// The next frame of the capsule `current` (the caller animates the change). True while another half pulse
    /// follows (the caller waits `halfPulse` and calls again); false once the rest fill is reached, or for another
    /// serial, or when finished.
    mutating func advance(serial current: Int) -> Bool {
        if current != serial || finished {
            return false
        }
        step += 1
        if step > HintFlashSequence.halfSteps {
            finished = true
            return false
        }
        return true
    }

    /// The fill level to draw for the capsule `current`: the rest fill when `still` (Reduce Motion, UI tests without
    /// `-uitest-motion 1`) or finished; the low level before the capsule's sequence has begun; else the pulse level.
    func level(serial current: Int, still: Bool) -> Double {
        if still {
            return HintFlashSequence.restLevel
        }
        if current != serial {
            return HintFlashSequence.lowLevel
        }
        if finished {
            return HintFlashSequence.restLevel
        }
        return step % 2 == 1 ? HintFlashSequence.highLevel : HintFlashSequence.lowLevel
    }
}

/// The flashing cells (PLAN-idle-hint §5), drawn above the board's overlay inside its clip; translucent, so digits,
/// cage dashes and sums stay readable; never hit-tested, hidden from VoiceOver (the capsule speaks). An accent ring
/// and a fill at `level`. Stateless: the pulses are `HintFlashSequence`, run by `GameContent` (APP-18 re-review 2 F1),
/// so rebuilding this layer (a rotation) changes nothing.
struct HintFlashLayer: View {
    let cells: [Int]
    let side: CGFloat
    /// The fill's opacity (`HintFlashSequence.level`).
    let level: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(cells, id: \.self) { (cell: Int) in
                ring(cell)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ring(_ cell: Int) -> some View {
        let inset: CGFloat = 0.75
        let size: CGFloat = max(0, side - 2 * inset)
        let x: CGFloat = CGFloat(cell % 9) * side + inset
        let y: CGFloat = CGFloat(cell / 9) * side + inset
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color.accentColor.opacity(level))
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
            .frame(width: size, height: size)
            .offset(x: x, y: y)
    }
}

/// The countdown task's sleeps and loop (`IdleHintHost.run`; APP-18 re-review 3 R4-3, re-review 4 R5-3). The clock and
/// the sleep are parameters, so both are unit-testable.
enum IdleWake {
    /// Margin added to every sleep of the countdown.
    static let margin: TimeInterval = 0.05

    /// Seconds still to sleep before the hint is due at `deadline`: nil without a deadline (nothing to wait for), 0
    /// once `now` has reached it (fire now), else the rest plus `margin`, so the deadline has passed when `idleFire`
    /// checks it (`IdleHintTimer.isDue`).
    static func remainingWait(deadline: Date?, now: Date) -> TimeInterval? {
        guard let due = deadline else { return nil }
        if now >= due {
            return 0
        }
        return due.timeIntervalSince(now) + IdleWake.margin
    }

    /// The countdown loop of `IdleHintHost` (APP-18 re-review 3 R4-3, re-review 4 R5-3): each round samples the wall
    /// clock once (`now`) and uses that one sample both for the due check (`remainingWait`) and for `idleFire`, so a
    /// clock set back between the two cannot make `idleFire` refuse a hint the check found due and end the task with
    /// no wakeup. Not due yet: sleeps the rest (`sleep`) and samples again, until the countdown has no deadline or the
    /// task is cancelled. `now` and `sleep` are parameters so tests can script the clock.
    @MainActor
    static func drive(_ model: GameModel, now: () -> Date, sleep: (TimeInterval) async -> Void) async {
        while true {
            let sampled: Date = now()
            guard let wait = IdleWake.remainingWait(deadline: model.idleDeadline, now: sampled) else { return }
            if wait <= 0 {
                await model.idleFire(now: sampled)
                return
            }
            await sleep(wait)
            if Task.isCancelled { return }
        }
    }
}

/// Invisible host of the idle hint's work on the game screen (in `GameContent`'s background): the countdown task, the
/// ⋯ menu's 错误提示 toggle as activity, the VoiceOver announcement, and the game screen's visibility
/// (`GameModel.idleScreenVisible`).
struct IdleHintHost: View {
    let model: GameModel
    let key: IdleTaskKey
    let highlightErrors: Bool

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onAppear {
                model.idleScreenAppeared()
            }
            .onDisappear {
                // APP-18 review B1: tell the model at once. A cancelled task never reports, so without this a game
                // that is left (and kept alive) could come back with a stale capsule or an overdue deadline.
                model.idleScreenDisappeared(at: Date())
            }
            .task(id: key) {
                await run(key)
            }
            .onChange(of: highlightErrors) { _, _ in
                model.noteActivity()
            }
            .onChange(of: model.idleHint?.serial) { _, serial in
                announce(serial)
            }
    }

    /// Reports the gate, then sleeps until the deadline (cancelled by any key change or the view's disappearance) and
    /// lets the model build the hint (`IdleWake.drive`). The sleep is relative but the deadline is a wall-clock date:
    /// after a wake that came early by the wall clock (it was set back meanwhile) the remaining time is measured again
    /// and the task sleeps again, as long as it is not cancelled and the countdown has a deadline (APP-18 re-review 3
    /// R4-3); the due check and `idleFire` share one sampled date (re-review 4 R5-3).
    private func run(_ current: IdleTaskKey) async {
        // A cancelled task (its view went away, or a newer key took over) reports nothing, neither a gain nor a loss
        // (APP-18 re-review B1): the newer task or `onDisappear` already did.
        guard model.reportIdleEligibility(current.eligible, cancelled: Task.isCancelled, at: Date()) else { return }
        // One sampled date per round for both the due check and `idleFire` (APP-18 re-review 4 R5-3).
        await IdleWake.drive(model, now: { () -> Date in
            return Date()
        }, sleep: { (wait: TimeInterval) async -> Void in
            try? await Task.sleep(for: .seconds(wait))
            return
        })
    }

    /// VoiceOver (PLAN-idle-hint §4.6): one announcement per shown hint; focus is not moved.
    private func announce(_ serial: Int?) {
        guard serial != nil, UIAccessibility.isVoiceOverRunning, let shown = model.idleHint else { return }
        let text: String = IdleHintCopy.text(shown.hint, voice: S.ExplainVoice.spoken)
        UIAccessibility.post(notification: UIAccessibility.Notification.announcement, argument: text)
    }
}
