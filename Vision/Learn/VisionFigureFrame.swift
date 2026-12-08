import Foundation
import SudokuCore

/// One frame of a lesson board figure (learn-infinite plan v2 §3.2.3), as plain data: what `VisionFigureBoard`
/// draws at `progress`. Built only from the iOS timing functions copied into `VisionFigureTiming` (stage selection,
/// cross-fade, reveal), so the visionOS figure shows what the iOS figure shows at the same progress:
/// - `base`: the stage drawn below; `next` with `opacity`: the stage cross-fading in above it (nil at a key frame);
/// - `revealing`: the last stage with only the part of its result reached so far (strikes one by one, placed
///   digits), drawn instead of `base` and `next` inside the reveal window; never at progress 1;
/// - `marks`, `progress`, `revealFrom`, `last`: what the copied `FigureMarks.draw` / `drawPlaces` draw on top;
/// - `tag`: 「第 n 个答案」 above the board (至少 17 个数), exactly when `marks.stageTags` is non-empty.
///
/// A still figure is the frame at progress 1 (the last key frame: the last stage with its marks); a playing figure
/// (`VisionFigurePlayer`, slice S4) asks for one frame per display update while its play runs. A practice board
/// (`VisionPracticeLayer`) is a one-stage frame without marks.
struct VisionFigureFrame: Equatable {
    let base: ExplainScene
    let next: ExplainScene?
    let opacity: Double
    let revealing: ExplainScene?
    /// The figure's last stage (`FigureMarks.drawPlaces` draws the placed digits from it).
    let last: ExplainScene
    let marks: FigureMarks
    let progress: Double
    let revealFrom: Double
    let tag: String?

    /// The frame of `stages` with `marks` at `progress` (clamped to 0...1); nil when there is no stage (a trace
    /// figure before its trace is loaded).
    static func make(stages: [ExplainScene], marks: FigureMarks, progress: Double) -> VisionFigureFrame? {
        guard let lastStage = stages.last else { return nil }
        let p: Double = min(max(progress, 0), 1)
        let count: Int = stages.count
        let shown: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: count, progress: p)
        let from: Double = VisionFigureTiming.revealFrom(count)
        var revealing: ExplainScene? = nil
        if VisionFigureTiming.isRevealing(count: count, marks: marks, progress: p) {
            let before: ExplainScene? = count >= 2 ? stages[count - 2] : nil
            revealing = VisionFigureTiming.revealed(lastStage, before: before, marks: marks, progress: p, from: from)
        }
        let baseIndex: Int = min(max(shown.base, 0), count - 1)
        var nextScene: ExplainScene? = nil
        var opacity: Double = 0
        if let k = shown.next, k >= 0, k < count, shown.opacity > 0 {
            nextScene = stages[k]
            opacity = shown.opacity
        }
        var tag: String? = nil
        if !marks.stageTags.isEmpty {
            tag = S.seventeenAnswer(VisionFigureTiming.tag(count: count, stageTags: marks.stageTags, progress: p))
        }
        return VisionFigureFrame(base: stages[baseIndex], next: nextScene, opacity: opacity, revealing: revealing,
                                 last: lastStage, marks: marks, progress: p, revealFrom: from, tag: tag)
    }

    /// The scene the board shows underneath the marks when nothing cross-fades: the revealing scene inside the
    /// reveal window, else `base`.
    var shownScene: ExplainScene {
        return revealing ?? base
    }

    /// The overlay `Canvas` has something to draw (the iOS condition of `BoardAnimationView.boardLayer`).
    var drawsOverlay: Bool {
        return marks.hasOverlay || (revealing != nil && !marks.places.isEmpty)
    }
}

extension VisionFigureTiming {
    /// The stage whose answer tag is shown at `progress` (native, the one-expression logic of iOS
    /// `BoardAnimationView.tagText`): the base stage, or the next one once its opacity is at least 0.5.
    static func tagIndex(count: Int, stageTags: [Int], progress: Double) -> Int {
        let shown: (base: Int, next: Int?, opacity: Double) = VisionFigureTiming.layers(count: count,
                                                                                         progress: progress)
        var index: Int = shown.base
        if let next = shown.next, shown.opacity >= 0.5 {
            index = next
        }
        return index
    }

    /// The answer number of that stage (`stageTags[index]`, else the last tag, else 1), as iOS `tagText` picks it.
    static func tag(count: Int, stageTags: [Int], progress: Double) -> Int {
        let index: Int = VisionFigureTiming.tagIndex(count: count, stageTags: stageTags, progress: progress)
        return index >= 0 && index < stageTags.count ? stageTags[index] : (stageTags.last ?? 1)
    }
}
