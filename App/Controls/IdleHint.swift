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
/// 提示); VoiceOver escape dismisses it. `slot` ≥ `height` is the tappable height (the whole iPhone gap).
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
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The flashing cells (PLAN-idle-hint §5), drawn above the board's overlay inside its clip; translucent, so digits,
/// cage dashes and sums stay readable; never hit-tested, hidden from VoiceOver (the capsule speaks). An accent ring
/// and fill: three fill pulses (about 2.7 s) once per hint, then a static 22 % fill. `still` (Reduce Motion, UI tests
/// without `-uitest-motion 1`) draws the static frame from the start. Nothing repeats forever.
struct HintFlashLayer: View {
    let cells: [Int]
    let side: CGFloat
    /// The hint's serial: a new hint plays the pulses again.
    let trigger: Int
    let still: Bool

    @State private var level: Double

    static let restLevel: Double = 0.22
    static let lowLevel: Double = 0.10
    static let highLevel: Double = 0.40
    /// Seconds per half pulse.
    static let halfPulse: Double = 0.45
    static let pulses: Int = 3

    init(cells: [Int], side: CGFloat, trigger: Int, still: Bool) {
        self.cells = cells
        self.side = side
        self.trigger = trigger
        self.still = still
        self._level = State(initialValue: still ? HintFlashLayer.restLevel : HintFlashLayer.lowLevel)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(cells, id: \.self) { (cell: Int) in
                ring(cell)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: trigger) {
            await pulse()
        }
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

    private func pulse() async {
        if still {
            level = HintFlashLayer.restLevel
            return
        }
        let half: Animation = Animation.easeInOut(duration: HintFlashLayer.halfPulse)
        level = HintFlashLayer.lowLevel
        for _ in 0..<HintFlashLayer.pulses {
            withAnimation(half) {
                level = HintFlashLayer.highLevel
            }
            try? await Task.sleep(for: .seconds(HintFlashLayer.halfPulse))
            if Task.isCancelled { return }
            withAnimation(half) {
                level = HintFlashLayer.lowLevel
            }
            try? await Task.sleep(for: .seconds(HintFlashLayer.halfPulse))
            if Task.isCancelled { return }
        }
        withAnimation(half) {
            level = HintFlashLayer.restLevel
        }
    }
}

/// Invisible host of the idle hint's work on the game screen (in `GameContent`'s background): the countdown task, the
/// ⋯ menu's 错误提示 toggle as activity, the VoiceOver announcement, and the game screen's visibility.
struct IdleHintHost: View {
    let model: GameModel
    let key: IdleTaskKey
    let highlightErrors: Bool
    let setVisible: (Bool) -> Void

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onAppear {
                setVisible(true)
            }
            .onDisappear {
                setVisible(false)
                // APP-18 review B1: tell the model at once. A cancelled task never reports, so without this a game
                // that is left (and kept alive) could come back with a stale capsule or an overdue deadline.
                model.setIdleEligible(false, at: Date())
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
    /// lets the model build the hint. The small margin makes sure the deadline has passed when `idleFire` checks it.
    private func run(_ current: IdleTaskKey) async {
        // A cancelled task (its view went away, or a newer key took over) must not report eligibility (B1); reporting
        // a loss is always safe.
        if current.eligible && Task.isCancelled { return }
        model.setIdleEligible(current.eligible, at: Date())
        guard current.eligible, let deadline = model.idleDeadline else { return }
        let wait: TimeInterval = deadline.timeIntervalSinceNow + 0.05
        if wait > 0 {
            try? await Task.sleep(for: .seconds(wait))
        }
        if Task.isCancelled { return }
        await model.idleFire(now: Date())
    }

    /// VoiceOver (PLAN-idle-hint §4.6): one announcement per shown hint; focus is not moved.
    private func announce(_ serial: Int?) {
        guard serial != nil, UIAccessibility.isVoiceOverRunning, let shown = model.idleHint else { return }
        let text: String = IdleHintCopy.text(shown.hint, voice: S.ExplainVoice.spoken)
        UIAccessibility.post(notification: UIAccessibility.Notification.announcement, argument: text)
    }
}
