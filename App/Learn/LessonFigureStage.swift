import SwiftUI
import SudokuCore

/// What the figure square of a lesson shows: a card, or one step of its demo, before or after its trace is there. Two
/// items are equal when they show the same picture; the taps on an exercise or practice board change that picture in
/// place and start no fade.
struct LessonFigureItem: Equatable {
    /// How a figure can take part in a fade.
    enum Look: Equatable {
        /// An opaque square without glass: a 9 × 9 board, a drawn figure, a practice board.
        case board
        /// A board that does not fill the square, under a line of text (`FigureMarks.stageTags`).
        case taggedBoard
        /// An exercise with keys of its own (Liquid Glass, which must not be flattened into a picture).
        case exercise
    }

    let card: DeckCard
    let figure: LessonFigure
    let look: Look

    /// `marks`: the overlay marks the figure is drawn with (the lesson sheet leaves some out).
    static func look(_ kind: LessonCardKind, marks: FigureMarks) -> Look {
        switch kind {
        case .exercise:
            return Look.exercise
        case .practice, .figure:
            return Look.board
        case .board, .pattern, .demo:
            return marks.stageTags.isEmpty ? Look.board : Look.taggedBoard
        }
    }

    /// One picture: the card, the demo step and whether the trace is there.
    var identity: String {
        return String(card.index) + "-" + String(figure.demoStep ?? 0) + "-" + String(figure.stages.count)
    }

    static func == (a: LessonFigureItem, b: LessonFigureItem) -> Bool {
        return a.identity == b.identity && a.look == b.look
    }
}

extension FadeStage where Board == LessonFigureItem {
    /// How strongly the figure of `layer` shows. A board under a new board stays as it is, as in 讲解: the new one covers
    /// it, and the digits both show never flicker. Anything else does not cover what is below, so that fades out as the
    /// new figure fades in.
    func figureOpacity(_ layer: Layer) -> Double {
        return above(layer).reduce(layer.opacity) { (shown: Double, next: Layer) -> Double in
            let covers: Bool = layer.board.look == LessonFigureItem.Look.board
                && next.board.look == LessonFigureItem.Look.board
            return covers ? shown : shown * (1 - next.opacity)
        }
    }

    /// How strongly its shadow shows. The shadows lie on the page, below every figure, and always change places, so two
    /// equal ones look like one.
    func shadowOpacity(_ layer: Layer) -> Double {
        return above(layer).reduce(layer.opacity) { (shown: Double, next: Layer) -> Double in
            return shown * (1 - next.opacity)
        }
    }

    private func above(_ layer: Layer) -> ArraySlice<Layer> {
        guard let k = layers.firstIndex(where: { (other: Layer) -> Bool in other.id == layer.id }) else { return [] }
        return layers[(k + 1)...]
    }
}

/// The figure square of a lesson (polish P11, B12): a new card or demo step fades in over the old one in 0.22 s, with
/// the layers of 讲解 (`FadeStage`). `figure` draws an item without its shadow, which is cast here once per layer.
struct LessonFigureStage<Figure: View>: View {
    let item: LessonFigureItem
    /// Side of the figure square.
    let side: CGFloat
    /// `BoardMotion.isOn`; off, a step is there at once.
    let motion: Bool
    private let figure: (LessonFigureItem) -> Figure

    init(item: LessonFigureItem, side: CGFloat, motion: Bool,
         @ViewBuilder figure: @escaping (LessonFigureItem) -> Figure) {
        self.item = item
        self.side = side
        self.motion = motion
        self.figure = figure
    }

    var body: some View {
        FadeStageView(board: item, motion: motion) { (stage: FadeStage<LessonFigureItem>) in
            ExplainStageLayers(stage: stage) { (layer: FadeStage<LessonFigureItem>.Layer) in
                picture(layer.board, opacity: stage.figureOpacity(layer))
            }
            .background {
                shadows(stage)
            }
        }
    }

    @ViewBuilder
    private func picture(_ shown: LessonFigureItem, opacity: Double) -> some View {
        switch shown.look {
        case .board, .taggedBoard:
            figure(shown)
                .stageFade(opacity: opacity)
        case .exercise:
            figure(shown)
                .opacity(opacity)
                .stageElement()
        }
    }

    private func shadows(_ stage: FadeStage<LessonFigureItem>) -> some View {
        return ZStack {
            ForEach(stage.layers) { (layer: FadeStage<LessonFigureItem>.Layer) in
                if let insets = LessonFigureStage<Figure>.shadowInsets(layer.board.look, side: side) {
                    BoardShadowPlate()
                        .padding(insets)
                        .opacity(stage.shadowOpacity(layer))
                        .transition(AnyTransition.identity)
                }
            }
        }
    }

    /// Where the board that casts the shadow sits in the square; nil = no shadow.
    static func shadowInsets(_ look: LessonFigureItem.Look, side: CGFloat) -> EdgeInsets? {
        switch look {
        case .board:
            return EdgeInsets()
        case .taggedBoard:
            return LessonView.figureBoardInsets(tagged: true, side: side)
        case .exercise:
            return nil
        }
    }
}
