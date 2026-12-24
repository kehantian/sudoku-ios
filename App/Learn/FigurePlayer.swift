import SwiftUI
import SudokuCore

/// Where a figure is, a pure value: the key frame shown, and on the time path the play that is running.
struct FigurePlay: Equatable {
    /// Frozen path: the key frame shown. Time path: the last key frame reached.
    private(set) var key: Int
    /// Time path: a play is running.
    private(set) var isRunning: Bool = false
    /// Time path: plays that ran to the end (read only by the UI-test probe).
    private(set) var finished: Int = 0

    init(key: Int) {
        self.key = key
    }

    mutating func begin() {
        key = 0
        isRunning = true
    }

    mutating func reach(_ reached: Int) {
        guard isRunning else { return }
        key = reached
    }

    mutating func end() {
        guard isRunning else { return }
        isRunning = false
        finished += 1
    }

    /// Reduce Motion was switched (polish P11, B12): a running play stops where it would have ended, at once, and does
    /// not count as finished.
    mutating func stop(at last: Int) {
        isRunning = false
        key = last
    }

    /// Frozen path: a tap shows the next key frame, after the last the first again.
    mutating func step(of count: Int) {
        guard count > 1 else { return }
        key = (min(max(key, 0), count - 1) + 1) % count
    }
}

/// A lesson figure (PLAN-e4 §9.1, D9): the stages of a board figure plus its overlay marks, drawn by
/// `BoardAnimationView`.
/// - Frozen path (Reduce Motion, or `-uitest` without `-uitest-motion 1`): the final key frame at once (progress 1),
///   so screenshots are deterministic; a tap steps to the next key frame (after the last: the first again).
/// - Time path: plays once on appear: `TimelineView(.periodic(from:by: 1/30))` drives
///   `progress = (now − start) / duration`; when the play ends the `TimelineView` is replaced by the static final
///   frame, so an idle card does not redraw. A tap replays.
/// One accessibility element `lesson_figure`; its value is the key frame reached, "2/3" (it changes at most once per
/// key frame). With `probe` (UI tests with `-uitest-motion 1` only) the value also counts the finished plays,
/// "2/2 #1", so a test can see that a tap started a new play and that it ran to the end (review fix 3).
/// The owner gives each card (and each demo step) its own identity with `.id`, so the state starts afresh.
struct FigurePlayer: View {
    let stages: [ExplainScene]
    let marks: FigureMarks
    let side: CGFloat
    let frozen: Bool
    /// UI-test probe (`-uitest-motion 1`): the accessibility value carries `plays`. Never set for users.
    let probe: Bool
    /// A drawn figure of the 数学 group (teach E5) instead of board stages; nil for every board figure.
    let drawing: DrawnFigure?
    /// The puzzle's cages on killer trace cards (teach E5b); [] otherwise.
    let cages: [Cage]
    /// A drawn figure's card text, spoken before the figure's summary (the card is one VoiceOver element, FINAL §4.2);
    /// nil for board figures.
    let cardText: String?

    @State private var playState: FigurePlay
    /// +1 per tap on the time path: restarts the play task.
    @State private var replays: Int = 0
    /// Time path: start of the current play.
    @State private var start: Date = Date()

    /// Length of one play (PLAN-e4 §9.1).
    static let duration: Double = 2.4

    init(stages: [ExplainScene], marks: FigureMarks, side: CGFloat, frozen: Bool, probe: Bool, cages: [Cage] = []) {
        self.stages = stages
        self.marks = marks
        self.side = side
        self.frozen = frozen
        self.probe = probe
        self.drawing = nil
        self.cages = cages
        self.cardText = nil
        let last: Int = max(0, BoardAnimationView.keyFrames(stages.count).count - 1)
        let moves: Bool = !frozen && (stages.count > 1 || !marks.isEmpty)
        _playState = State(initialValue: FigurePlay(key: moves ? 0 : last))
    }

    /// A drawn figure (teach E5): the same two paths, over the figure's own key frames. `cardText`: spoken first.
    init(drawing: DrawnFigure, side: CGFloat, frozen: Bool, probe: Bool, cardText: String? = nil) {
        self.stages = []
        self.marks = FigureMarks.none
        self.side = side
        self.frozen = frozen
        self.probe = probe
        self.drawing = drawing
        self.cages = []
        self.cardText = cardText
        let last: Int = max(0, drawing.keyFrames.count - 1)
        _playState = State(initialValue: FigurePlay(key: frozen ? last : 0))
    }

    /// The time path has something to play.
    private var animates: Bool {
        if drawing != nil {
            return !frozen
        }
        return !frozen && !stages.isEmpty && (stages.count > 1 || !marks.isEmpty)
    }

    private var frames: [Double] {
        if let figure = drawing {
            return figure.keyFrames
        }
        return BoardAnimationView.keyFrames(stages.count)
    }

    private var shownKey: Int {
        return min(max(playState.key, 0), frames.count - 1)
    }

    var body: some View {
        board
            .contentShape(Rectangle())
            .onTapGesture {
                tapped()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityAddTraits(AccessibilityTraits.isButton)
            .accessibilityIdentifier("lesson_figure")
            .task(id: replays) {
                await play()
            }
            .onChange(of: frozen) { _, _ in
                playState.stop(at: frames.count - 1)
            }
    }

    @ViewBuilder
    private var board: some View {
        if let figure = drawing {
            if playState.isRunning {
                TimelineView(.periodic(from: start, by: 1.0 / 30)) { context in
                    DrawnFigureView(figure: figure, progress: progress(at: context.date), side: side)
                }
            } else {
                DrawnFigureView(figure: figure, progress: stillProgress, side: side)
            }
        } else if stages.isEmpty {
            BoardPlaceholder(boardSide: side)
        } else if playState.isRunning {
            TimelineView(.periodic(from: start, by: 1.0 / 30)) { context in
                BoardAnimationView(stages: stages, marks: marks, progress: progress(at: context.date), side: side,
                                   cages: cages)
            }
        } else {
            BoardAnimationView(stages: stages, marks: marks, progress: stillProgress, side: side, cages: cages)
        }
    }

    /// Progress of the still frame: the key frame on the frozen path; on the time path the end (or the start, just
    /// before the first play begins).
    private var stillProgress: Double {
        if frozen || !animates {
            return frames[shownKey]
        }
        return shownKey >= frames.count - 1 ? 1.0 : 0.0
    }

    private func progress(at date: Date) -> Double {
        let elapsed: Double = date.timeIntervalSince(start)
        return min(max(elapsed / FigurePlayer.duration, 0), 1)
    }

    /// "2/3"; with the UI-test probe "2/3 #1" (finished plays).
    private var value: String {
        let stage: String = S.lessonFigureStage(shownKey + 1, of: frames.count)
        if probe {
            return stage + " #" + String(playState.finished)
        }
        return stage
    }

    private var label: String {
        if let figure = drawing {
            if let text = cardText, !text.isEmpty {
                return text + " " + figure.label
            }
            return figure.label
        }
        guard !stages.isEmpty else { return S.lessonFigure }
        let spoken: [Int] = stages[stages.count - 1].spoken
        if spoken.isEmpty {
            return S.lessonFigure
        }
        return S.explainBoardLabel(spoken)
    }

    private func tapped() {
        if frozen {
            playState.step(of: frames.count)
        } else if animates {
            replays += 1
        }
    }

    /// Time path: one play from progress 0 to 1; `playState` follows the key frames. Cancelled with the view or by
    /// a replay (the new task starts over); stopped when Reduce Motion is turned on.
    private func play() async {
        guard animates else { return }
        let begin: Date = Date()
        let keys: [Double] = frames
        start = begin
        playState.begin()
        for (k, frame) in keys.enumerated() {
            let wait: Double = begin.addingTimeInterval(frame * FigurePlayer.duration).timeIntervalSinceNow
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
            }
            if Task.isCancelled || !playState.isRunning { return }
            playState.reach(k)
        }
        playState.end()
    }
}
