import SwiftUI
import SudokuCore

/// One lesson (learn-infinite plan v2 §4.3, slice S3): the shared, read-only `LessonModel` (no game, no save, no hint
/// count), shown in one two-column layout at every window size. Left, the figure square (`figureSide`: 440 pt, a
/// practice board 540 pt) over a 60 pt row; right, the card text in `.title3`, scrolling inside its column (never
/// truncated, at least 292 pt wide at the 960 pt minimum); below, ‹ and › (60 × 60) step the cards. The title is
/// `LessonCopy.title`, the counter 「3 / 7」 (`S.lessonCounter`, `lesson_counter`) sits in the navigation bar.
///
/// Slice S7-layout: more room around the card text. The figure, the text's trailing edge and ‹ / › sit 40 pt
/// (`padding`) from the window edge, and 48 pt (`columnGap`) separate the figure and its row from the text; the text
/// column is 392 pt next to a 440 pt figure and 292 pt next to the 540 pt practice board at the 960 pt minimum.
///
/// Slice S4: board and trace figures play (`VisionFigurePlayer`, frozen at the last key frame with Reduce Motion,
/// VoiceOver or a UI-test launch without `-uitest-motion 1`); trace figures draw an empty grid until the lesson's
/// traces are loaded. The 60 pt row under the figure holds, on a demo card, ‹ 「4/51」 › stepping the real trace
/// (`S.explainCounter`); on a practice card (`VisionPracticeLayer`, 60 pt cells) and on the mini exercise
/// (`VisionMiniExerciseView`) the status line and 「重来」 (`S.miniReset`). Every state lives in the shared
/// `LessonModel`: nothing is saved and no game is touched.
///
/// Slice S5 (数学): a drawn figure (`LessonModel.drawing`, including the 4 x 4 board `count.swap4`) plays in the same
/// player (`VisionFigurePlayer(drawing:...)`, drawn by the `VisionMathFigures` port); the 数学 boards draw their
/// marks and the answer tag through the copied `FigureMarks` (no separate cage layer); `latin4` uses the S4 mini
/// exercise; `sym4` is `VisionSymmetryExerciseView`, with its status line and 「重来」 in the row under the square.
/// Every card maps to one `VisionLessonFigureKind`.
struct VisionLessonView: View {
    let link: LessonLink

    @State private var model: LessonModel
    @Environment(AppModel.self) private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver: Bool

    /// §4.3 measures (S7-layout: padding 28 → 40, column gap 32 → 48).
    static let padding: CGFloat = 40
    static let columnGap: CGFloat = 48
    static let boardFigure: CGFloat = 440
    static let practiceFigure: CGFloat = 540
    static let figureRowHeight: CGFloat = 60
    static let stepperHeight: CGFloat = 76
    static let keySide: CGFloat = 60
    /// The progress of a still figure: the last key frame (the frozen rule, `VisionFigurePlayback.isFrozen`).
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
                        figureRow(card)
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
                // A drawn 数学 figure (S5): drawn by `VisionDrawnFigureView`, not a board frame.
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

    /// What the figure square of `card` shows (S5). Every card of the shipped groups has a kind other than `.empty`;
    /// only the hidden 杀手数独 explorers would be `.empty`. A trace card is `.board` before its trace is loaded too,
    /// and draws the empty grid until then.
    static func figureKind(_ card: DeckCard, model: LessonModel) -> VisionLessonFigureKind {
        switch card.card.kind {
        case .exercise(let name):
            if LatinExercise.named(name) != nil {
                return VisionLessonFigureKind.latinExercise
            }
            if SymmetryExercise.named(name) != nil {
                return VisionLessonFigureKind.symmetryExercise
            }
            return VisionLessonFigureKind.empty
        case .practice:
            return VisionLessonFigureKind.practice
        case .board, .pattern, .demo, .figure:
            if model.drawing(for: card) != nil {
                return VisionLessonFigureKind.drawing
            }
            if case .figure = card.card.kind {
                return VisionLessonFigureKind.empty
            }
            return VisionLessonFigureKind.board
        }
    }

    /// The frozen rule of this window (§4.3).
    private var frozen: Bool {
        return VisionFigurePlayback.isFrozen(reduceMotion: reduceMotion, voiceOver: voiceOver, config: app.config)
    }

    /// The figure square by `figureKind`: the mini exercise, the symmetry board, the practice board, a drawn 数学 figure
    /// or the playing board / trace figure. A card without a figure draws the empty grid.
    @ViewBuilder
    private func figure(_ card: DeckCard, side: CGFloat) -> some View {
        switch VisionLessonView.figureKind(card, model: model) {
        case .latinExercise:
            VisionMiniExerciseView(exercise: model.exercise, selected: model.miniSelected, side: side,
                                   select: { (cell: Int) -> Void in model.selectMini(cell) },
                                   enter: { (digit: Int) -> Void in model.enterMini(digit) })
        case .symmetryExercise:
            VisionSymmetryExerciseView(exercise: model.symmetry, side: side,
                                       apply: { (move: SymmetryMove) -> Void in model.applySymmetry(move) })
        case .practice:
            if let practice = model.practice(for: card), let puzzle = model.practicePuzzle(for: card) {
                VisionPracticeLayer(practice: practice, scene: VisionPracticeLayer.scene(practice, puzzle: puzzle),
                                    side: side, tap: { (cell: Int) -> Void in model.tapPractice(card, cell: cell) })
            } else {
                emptyFigure(card, side: side)
            }
        case .drawing:
            if let drawing = model.drawing(for: card) {
                drawnPlayer(card, drawing, side: side)
            } else {
                emptyFigure(card, side: side)
            }
        case .board:
            player(card, side: side)
        case .empty:
            emptyFigure(card, side: side)
        }
    }

    /// A drawn 数学 figure in the player (S5); a new identity per card, so its play starts afresh.
    private func drawnPlayer(_ card: DeckCard, _ drawing: DrawnFigure, side: CGFloat) -> some View {
        return VisionFigurePlayer(drawing: drawing, side: side, label: drawing.label, frozen: frozen)
            .id("drawn-" + String(card.index))
    }

    /// The figure player; a new identity per card, demo step, loaded state and stage count, so its play starts afresh.
    private func player(_ card: DeckCard, side: CGFloat) -> some View {
        let shown: LessonFigure = model.figure(for: card)
        let identity: String = VisionLessonView.playerIdentity(card, figure: shown, loaded: model.isLoaded)
        return VisionFigurePlayer(stages: shown.stages, marks: shown.marks, side: side,
                                  label: VisionLessonView.figureLabel(card, model: model), frozen: frozen)
            .id(identity)
    }

    /// The player's identity: card index, demo step, loaded state and stage count.
    static func playerIdentity(_ card: DeckCard, figure: LessonFigure, loaded: Bool) -> String {
        return String(card.index) + "-" + String(figure.demoStep ?? 0) + "-" + String(loaded) + "-"
            + String(figure.stages.count)
    }

    private func emptyFigure(_ card: DeckCard, side: CGFloat) -> some View {
        return VisionFigureBoard(figure: nil, side: side, label: VisionLessonView.figureLabel(card, model: model))
            .id(String(card.index) + "-" + String(model.isLoaded))
    }

    // MARK: - The 60 pt row under the figure

    @ViewBuilder
    private func figureRow(_ card: DeckCard) -> some View {
        switch card.card.kind {
        case .demo:
            demoRow(card)
        case .practice:
            if let practice = model.practice(for: card) {
                VisionLessonStatusRow(status: VisionPracticeLayer.status(practice), done: practice.isDone,
                                      statusIdentifier: "practice_status", resetIdentifier: "practice_reset",
                                      reset: { () -> Void in model.resetPractice(card) })
            } else {
                Color.clear
            }
        case .exercise(let name):
            if LatinExercise.named(name) != nil {
                VisionLessonStatusRow(status: VisionMiniExerciseView.status(model.exercise),
                                      done: model.exercise.isSolved, statusIdentifier: "mini_status",
                                      resetIdentifier: "mini_reset", reset: { () -> Void in model.resetMini() })
            } else if SymmetryExercise.named(name) != nil {
                VisionLessonStatusRow(status: VisionSymmetryExerciseView.status(model.symmetry),
                                      done: model.symmetry.isChanged, statusIdentifier: "sym_status",
                                      resetIdentifier: "sym_reset", reset: { () -> Void in model.resetSymmetry() })
            } else {
                Color.clear
            }
        case .board, .pattern, .figure:
            Color.clear
        }
    }

    /// ‹ 「4/51」 › on a demo card: steps the real trace (`LessonModel.stepDemoBack` / `stepDemoForward`); a spinner
    /// until the trace is loaded.
    private func demoRow(_ card: DeckCard) -> some View {
        let shown: LessonFigure = model.figure(for: card)
        return HStack(spacing: 16) {
            key(icon: "chevron.left", label: S.explainPrev, identifier: "lesson_demo_prev",
                enabled: model.canStepDemoBack) {
                model.stepDemoBack()
            }
            if let counter = VisionLessonView.demoCounter(shown) {
                Text(verbatim: counter)
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 96)
                    .accessibilityLabel(VisionLessonView.demoCounterSpoken(shown) ?? counter)
                    .accessibilityIdentifier("lesson_demo_counter")
            } else {
                ProgressView()
                    .frame(minWidth: 96)
            }
            key(icon: "chevron.right", label: S.explainNext, identifier: "lesson_demo_next",
                enabled: model.canStepDemoForward) {
                model.stepDemoForward()
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lesson_demo")
    }

    /// 「4/51」 of a demo figure (`S.explainCounter`); nil before the trace is loaded or off a demo card.
    static func demoCounter(_ figure: LessonFigure) -> String? {
        guard let step = figure.demoStep, let count = figure.demoCount else { return nil }
        return S.explainCounter(step, of: count)
    }

    /// The spoken counter (`S.explainCounterSpoken`).
    static func demoCounterSpoken(_ figure: LessonFigure) -> String? {
        guard let step = figure.demoStep, let count = figure.demoCount else { return nil }
        return S.explainCounterSpoken(step, of: count)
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

/// What a lesson card's figure square shows (`VisionLessonView.figureKind`, slice S5).
enum VisionLessonFigureKind: Equatable {
    /// A hand-built 9 x 9 board or a trace figure (pattern, demo), played by `VisionFigurePlayer`.
    case board
    /// A drawn 数学 figure (`DrawnFigure`), played by `VisionFigurePlayer(drawing:...)`.
    case drawing
    /// A practice board (`VisionPracticeLayer`).
    case practice
    /// The tappable small board (`rules4`, `latin4`: `VisionMiniExerciseView`).
    case latinExercise
    /// The 换个样子 board (`sym4`: `VisionSymmetryExerciseView`).
    case symmetryExercise
    /// Nothing to show: the empty grid (the hidden 杀手数独 explorers).
    case empty
}
