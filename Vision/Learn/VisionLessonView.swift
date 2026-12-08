import SwiftUI
import SudokuCore

/// One lesson (learn-infinite plan v2 §4.3, slice S3): the shared, read-only `LessonModel` (no game, no save, no hint
/// count), shown in one two-column layout at every window size. Left, the figure square (`figureSide`: 440 pt, a
/// practice board 540 pt) over a 60 pt row; right, the card text in `.title3`, scrolling inside its column (never
/// truncated, at least 332 pt wide at the 960 pt minimum); below, ‹ and › (60 × 60) step the cards. The title is
/// `LessonCopy.title`, the counter 「3 / 7」 (`S.lessonCounter`, `lesson_counter`) sits in the navigation bar.
///
/// S3 draws every figure still, at its last key frame (progress 1): trace figures once the lesson's traces are
/// loaded (an empty grid until then), a practice card as its puzzle's start, an exercise card as an empty grid.
/// Animation, demo stepping, practice taps and the exercises come in S4; the 60 pt row under the figure is kept
/// empty for them so the layout does not move.
struct VisionLessonView: View {
    let link: LessonLink

    @State private var model: LessonModel

    /// §4.3 measures.
    static let padding: CGFloat = 28
    static let columnGap: CGFloat = 32
    static let boardFigure: CGFloat = 440
    static let practiceFigure: CGFloat = 540
    static let figureRowHeight: CGFloat = 60
    static let stepperHeight: CGFloat = 76
    static let keySide: CGFloat = 60
    /// The progress every S3 figure is drawn at: the last key frame.
    static let stillProgress: Double = 1

    init(link: LessonLink) {
        self.link = link
        _model = State(initialValue: LessonModel(link: link))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let card = model.currentCard {
                let side: CGFloat = VisionLessonView.figureSide(card.card.kind)
                HStack(alignment: .top, spacing: VisionLessonView.columnGap) {
                    VStack(spacing: 0) {
                        figure(card, side: side)
                            .frame(width: side, height: side)
                        Color.clear
                            .frame(width: side, height: VisionLessonView.figureRowHeight)
                    }
                    ScrollView {
                        Text(verbatim: card.text)
                            .font(.title3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: Alignment.leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: side + VisionLessonView.figureRowHeight,
                           alignment: Alignment.top)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("lesson_card")
            }
            Spacer(minLength: 0)
            stepper
        }
        .padding(.horizontal, VisionLessonView.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment.top)
        .navigationTitle(model.title)
        .toolbar {
            ToolbarItem(placement: ToolbarItemPlacement.topBarTrailing) {
                Text(verbatim: S.lessonCounter(model.cardIndex + 1, of: model.cardCount))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel(S.lessonCounterSpoken(model.cardIndex + 1, of: model.cardCount))
                    .accessibilityIdentifier("lesson_counter")
            }
        }
        .visionLearnReturnButton()
        .task {
            await model.load()
        }
    }

    /// The figure square of a card kind: 540 pt for a practice board (60 pt cells, KT decision D-L8), else 440 pt.
    static func figureSide(_ kind: LessonCardKind) -> CGFloat {
        if case .practice = kind {
            return VisionLessonView.practiceFigure
        }
        return VisionLessonView.boardFigure
    }

    /// The still frame of `card` (nil: draw the empty grid), as `VisionFigureBoard` draws it.
    static func stillFrame(_ card: DeckCard, model: LessonModel) -> VisionFigureFrame? {
        switch card.card.kind {
        case .board, .pattern, .demo:
            if model.drawing(for: card) != nil {
                // A drawn 数学 figure (S5): not in the shipped groups.
                return nil
            }
            let figure: LessonFigure = model.figure(for: card)
            return VisionFigureFrame.make(stages: figure.stages, marks: figure.marks,
                                          progress: VisionLessonView.stillProgress)
        case .practice:
            guard let puzzle = model.practicePuzzle(for: card) else { return nil }
            return VisionFigureFrame.make(stages: [BoardFigures.plainStart(puzzle)], marks: FigureMarks.none,
                                          progress: VisionLessonView.stillProgress)
        case .exercise, .figure:
            return nil
        }
    }

    /// The spoken label of the figure: the step's spoken caption on a trace card, else the drawn figure's label,
    /// else 「图示」 (`S.lessonFigure`).
    static func figureLabel(_ card: DeckCard, model: LessonModel) -> String {
        if let drawing = model.drawing(for: card) {
            return drawing.label
        }
        return model.figure(for: card).spokenCaption ?? S.lessonFigure
    }

    private func figure(_ card: DeckCard, side: CGFloat) -> some View {
        return VisionFigureBoard(figure: VisionLessonView.stillFrame(card, model: model), side: side,
                                 label: VisionLessonView.figureLabel(card, model: model))
            .id(String(card.index) + "-" + String(model.isLoaded))
    }

    private var stepper: some View {
        HStack(spacing: 0) {
            key(icon: "chevron.left", label: S.lessonPrev, identifier: "lesson_prev", enabled: model.canGoBack) {
                model.goBack()
            }
            Spacer(minLength: 0)
            key(icon: "chevron.right", label: S.lessonNext, identifier: "lesson_next", enabled: model.canGoForward) {
                model.goForward()
            }
        }
        .frame(height: VisionLessonView.stepperHeight)
    }

    private func key(icon: String, label: String, identifier: String, enabled: Bool,
                     action: @escaping () -> Void) -> some View {
        return Button(action: action) {
            Image(systemName: icon)
                .font(.title2.weight(.semibold))
                .frame(width: VisionLessonView.keySide, height: VisionLessonView.keySide)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
