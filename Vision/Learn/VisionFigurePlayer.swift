import SwiftUI
import SudokuCore

/// What a tap on a lesson figure does (iOS `FigurePlayer.tapped`): step to the next key frame on the frozen path
/// (after the last: the first again), replay on the time path, nothing when there is nothing to show.
enum VisionFigureTap: Equatable {
    case step(Int)
    case replay
    case none
}

/// The pure rules of the lesson figure player (learn-infinite plan v2 §4.3, KT decision D-L5, slice S4), the timing of
/// iOS `FigurePlayer`. The stage selection, cross-fade and reveal of each frame come from the copied iOS statics in
/// `VisionFigureTiming` through `VisionFigureFrame.make`.
enum VisionFigurePlayback {
    /// Length of one play (iOS `FigurePlayer.duration`).
    static let duration: Double = 2.4

    /// The frozen rule (§4.3): the figure shows its last key frame (progress 1) with Reduce Motion, with VoiceOver,
    /// or in a UI-test launch without `-uitest-motion 1`, so screenshots are deterministic.
    static func isFrozen(reduceMotion: Bool, voiceOver: Bool, isUITest: Bool, motion: Bool) -> Bool {
        return reduceMotion || voiceOver || (isUITest && !motion)
    }

    /// The frozen rule for `config` (`isUITest`, `motion`).
    static func isFrozen(reduceMotion: Bool, voiceOver: Bool, config: UITestConfig) -> Bool {
        return VisionFigurePlayback.isFrozen(reduceMotion: reduceMotion, voiceOver: voiceOver,
                                             isUITest: config.isUITest, motion: config.motion)
    }

    /// The figure has something to play: more than one stage, or one stage with marks (iOS `FigurePlayer.animates`).
    static func animates(stageCount: Int, marks: FigureMarks, frozen: Bool) -> Bool {
        return !frozen && stageCount > 0 && (stageCount > 1 || !marks.isEmpty)
    }

    /// The key frames of a figure of `stageCount` stages (iOS `BoardAnimationView.keyFrames`).
    static func frames(stageCount: Int) -> [Double] {
        return VisionFigureTiming.keyFrames(stageCount)
    }

    /// The key frame shown first: the start of the play on the time path, else the last key frame.
    static func initialKey(stageCount: Int, marks: FigureMarks, frozen: Bool) -> Int {
        let last: Int = max(0, VisionFigurePlayback.frames(stageCount: stageCount).count - 1)
        let moves: Bool = VisionFigurePlayback.animates(stageCount: stageCount, marks: marks, frozen: frozen)
        return moves ? 0 : last
    }

    /// `key` clamped to the key frames.
    static func shownKey(_ key: Int, frames: [Double]) -> Int {
        return min(max(key, 0), max(0, frames.count - 1))
    }

    /// The progress of the still frame (no play running): the key frame on the frozen path (and for a figure without
    /// anything to play); on the time path the end once the last key frame is reached, else the start.
    static func stillProgress(frozen: Bool, animates: Bool, key: Int, frames: [Double]) -> Double {
        guard !frames.isEmpty else { return 1 }
        let shown: Int = VisionFigurePlayback.shownKey(key, frames: frames)
        if frozen || !animates {
            return frames[shown]
        }
        return shown >= frames.count - 1 ? 1.0 : 0.0
    }

    /// The progress `elapsed` seconds into a play, clamped to 0...1.
    static func progress(elapsed: Double) -> Double {
        return min(max(elapsed / VisionFigurePlayback.duration, 0), 1)
    }

    /// What a tap does.
    static func tap(frozen: Bool, animates: Bool, key: Int, frames: [Double]) -> VisionFigureTap {
        if frozen {
            guard frames.count > 1 else { return VisionFigureTap.none }
            let shown: Int = VisionFigurePlayback.shownKey(key, frames: frames)
            return VisionFigureTap.step((shown + 1) % frames.count)
        }
        return animates ? VisionFigureTap.replay : VisionFigureTap.none
    }
}

/// A lesson board figure that plays (learn-infinite plan v2 §4.3, slice S4): the stages of a hand-built or trace
/// figure with its overlay marks, drawn by `VisionFigureBoard` from `VisionFigureFrame.make`, the visionOS
/// counterpart of iOS `FigurePlayer`.
/// - Frozen path (`frozen`, see `VisionFigurePlayback.isFrozen`): the last key frame at once; a tap steps to the next
///   key frame.
/// - Time path: plays once on appear. Only while a play runs is the board inside a `TimelineView(.animation)`; when
///   it ends the still last frame replaces it, so an idle card does not redraw. A tap replays; disappearing cancels
///   the play (the `.task` ends with the view) and stops the timeline.
/// One accessibility element `lesson_figure` (a button), labelled `label`; its value is the key frame reached, 「2/3」.
/// The owner gives each card, demo step and loaded state its own identity with `.id`, so the state starts afresh.
struct VisionFigurePlayer: View {
    let stages: [ExplainScene]
    let marks: FigureMarks
    let side: CGFloat
    let label: String
    let frozen: Bool

    /// Frozen path: the key frame shown. Time path: the last key frame reached.
    @State private var keyIndex: Int
    /// +1 per tap on the time path: restarts the play task.
    @State private var replays: Int = 0
    /// Time path: the start of the current play, and whether it is still running.
    @State private var start: Date = Date()
    @State private var playing: Bool = false

    init(stages: [ExplainScene], marks: FigureMarks, side: CGFloat, label: String, frozen: Bool) {
        self.stages = stages
        self.marks = marks
        self.side = side
        self.label = label
        self.frozen = frozen
        _keyIndex = State(initialValue: VisionFigurePlayback.initialKey(stageCount: stages.count, marks: marks,
                                                                        frozen: frozen))
    }

    private var frames: [Double] {
        return VisionFigurePlayback.frames(stageCount: stages.count)
    }

    private var animates: Bool {
        return VisionFigurePlayback.animates(stageCount: stages.count, marks: marks, frozen: frozen)
    }

    private var stillProgress: Double {
        return VisionFigurePlayback.stillProgress(frozen: frozen, animates: animates, key: keyIndex, frames: frames)
    }

    private var value: String {
        let shown: Int = VisionFigurePlayback.shownKey(keyIndex, frames: frames)
        return S.lessonFigureStage(shown + 1, of: frames.count)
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
            .onDisappear {
                playing = false
            }
    }

    @ViewBuilder
    private var board: some View {
        if playing {
            TimelineView(.animation) { context in
                VisionFigureBoard(figure: playFrame(at: context.date), side: side, label: label, labelled: false)
            }
        } else {
            VisionFigureBoard(figure: VisionFigureFrame.make(stages: stages, marks: marks, progress: stillProgress),
                              side: side, label: label, labelled: false)
        }
    }

    private func playFrame(at date: Date) -> VisionFigureFrame? {
        let p: Double = VisionFigurePlayback.progress(elapsed: date.timeIntervalSince(start))
        return VisionFigureFrame.make(stages: stages, marks: marks, progress: p)
    }

    private func tapped() {
        switch VisionFigurePlayback.tap(frozen: frozen, animates: animates, key: keyIndex, frames: frames) {
        case .step(let next):
            keyIndex = next
        case .replay:
            replays += 1
        case .none:
            break
        }
    }

    /// Time path: one play from progress 0 to 1; `keyIndex` follows the key frames. Cancelled with the view or by a
    /// replay (the new task starts over).
    private func play() async {
        guard animates else { return }
        let begin: Date = Date()
        let keys: [Double] = frames
        start = begin
        keyIndex = 0
        playing = true
        for (k, keyFrame) in keys.enumerated() {
            let wait: Double = begin.addingTimeInterval(keyFrame * VisionFigurePlayback.duration).timeIntervalSinceNow
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
            }
            if Task.isCancelled {
                return
            }
            keyIndex = k
        }
        playing = false
    }
}
