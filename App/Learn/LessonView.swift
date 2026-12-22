import SwiftUI
import SudokuCore

/// One lesson (PLAN-e4 §7.6): the figure (a square of at most 520 pt), the engine sentence under trace figures, on
/// the demo card an inline ‹ 4/51 › row that steps the real trace, the card text, and at the bottom the dots, the
/// counter 「2/4」 and ◀ ▶, which always step cards. Read-only: no 填入, no route into a game, nothing saved.
/// Pushed on the 「教学」 stack (tab bar hidden by the destination) or shown in the explain sheet (`close` set: a ✕
/// in the toolbar, `lesson_close`).
@MainActor
struct LessonView: View {
    let link: LessonLink
    let close: (() -> Void)?

    @State private var model: LessonModel
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(link: LessonLink, close: (() -> Void)? = nil) {
        self.link = link
        self.close = close
        _model = State(initialValue: LessonModel(link: link))
    }

    var body: some View {
        GeometryReader { geo in
            let metrics: LessonMetrics = LessonMetrics(size: geo.size)
            layout(metrics)
                .frame(width: geo.size.width, height: geo.size.height, alignment: Alignment.top)
        }
        .background { PageBackground(mode: app.selectedMode, style: BackgroundStyle.list) }
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(LessonCloseButton(close: close))
        .task {
            await model.load()
        }
    }

    /// Frozen path (final key frame at once) with Reduce Motion, or in UI tests unless `-uitest-motion 1`
    /// (PLAN-e4 §9.1).
    private var frozen: Bool {
        return reduceMotion || (app.config.isUITest && !app.config.motion)
    }

    @ViewBuilder
    private func layout(_ metrics: LessonMetrics) -> some View {
        if let card = model.currentCard {
            let figure: LessonFigure = model.figure(for: card)
            if metrics.isWide {
                HStack(alignment: .center, spacing: LessonMetrics.columnGap) {
                    figureView(card, figure, side: metrics.figureSide)
                    column(card, figure, width: metrics.columnWidth)
                        .frame(width: metrics.columnWidth, height: metrics.figureSide)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("lesson_card")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: LessonMetrics.rowSpacing) {
                    figureView(card, figure, side: metrics.figureSide)
                        .frame(maxWidth: .infinity)
                    column(card, figure, width: metrics.columnWidth)
                }
                .frame(width: metrics.columnWidth)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("lesson_card")
                .padding(.top, LessonMetrics.topInset)
                .padding(.bottom, LessonMetrics.bottomInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment.top)
            }
        }
    }

    /// The figure square: the mini board (exercise), the practice board, or the animated figure.
    @ViewBuilder
    private func figureView(_ card: DeckCard, _ figure: LessonFigure, side: CGFloat) -> some View {
        switch card.card.kind {
        case .exercise(let name):
            if let explorer = model.explorer(for: card) {
                // 笼子：凑数 (teach E5b): the combination explorer.
                CageExplorerView(explorer: explorer, side: side,
                                 change: { (c: CageExplorerChange) -> Void in model.changeExplorer(card, c) })
            } else if SymmetryExercise.named(name) != nil {
                // 换个样子 (teach E5c): keys move the whole board.
                SymmetryExerciseView(exercise: model.symmetry, side: side,
                                     apply: { (move: SymmetryMove) -> Void in model.applySymmetry(move) },
                                     reset: { () -> Void in model.resetSymmetry() })
            } else {
                MiniExerciseView(exercise: model.exercise, selected: model.miniSelected, side: side,
                                 select: { (cell: Int) -> Void in model.selectMini(cell) },
                                 enter: { (digit: Int) -> Void in model.enterMini(digit) },
                                 reset: { () -> Void in model.resetMini() })
            }
        case .practice:
            practiceView(card, side: side)
                .boardShadow()
        case .board, .pattern, .demo, .figure:
            if let drawing = model.drawing(for: card) {
                drawnView(card, drawing, side: side)
            } else {
                playerView(card, figure, side: side)
            }
        }
    }

    /// A drawn figure of the 数学 group (teach E5) through the same player (time path / frozen path). The card is one
    /// VoiceOver element (FINAL §4.2, E5–E6 review fix): the figure speaks the card text and its summary; the text
    /// itself is hidden from VoiceOver (`column`).
    private func drawnView(_ card: DeckCard, _ drawing: DrawnFigure, side: CGFloat) -> some View {
        let still: Bool = frozen
        let probe: Bool = app.config.isUITest && app.config.motion && !still
        return FigurePlayer(drawing: drawing, side: side, frozen: still, probe: probe, cardText: card.text)
            .id("drawn-" + String(card.index))
            .boardShadow()
    }

    /// The explain sheet (`close` set) keeps E4b's figure: the final scene, not animated, and of the overlay marks
    /// only the cage outlines and sums of a hand-drawn card (`FigureMarks.cagesOnly`, polish P2 A3); no moving
    /// emphasis (PLAN-e4 §9.2, `27-lesson-sheet`; review fix 4). The marked, animated figures live in the 「教学」
    /// deck only.
    private var inSheet: Bool {
        return close != nil
    }

    /// The figure player; a new identity per card, demo step and loaded state, so its stages start afresh.
    private func playerView(_ card: DeckCard, _ figure: LessonFigure, side: CGFloat) -> some View {
        let step: Int = figure.demoStep ?? 0
        let identity: String = String(card.index) + "-" + String(step) + "-" + String(figure.stages.count)
        let sheet: Bool = inSheet
        let marks: FigureMarks = sheet ? figure.marks.cagesOnly : figure.marks
        let still: Bool = frozen || sheet
        let probe: Bool = app.config.isUITest && app.config.motion && !still
        return FigurePlayer(stages: figure.stages, marks: marks, side: side, frozen: still, probe: probe,
                            cages: figure.cages)
            .id(identity)
            .boardShadow(insets: LessonView.figureBoardInsets(tagged: !marks.stageTags.isEmpty, side: side))
    }

    /// Where the board sits inside a `FigurePlayer` of side `side` (polish P5, C1: the static board shadow goes
    /// behind the board only). A figure without stage tags is the board. With stage tags `BoardAnimationView` is a
    /// `side` square holding the tag line (`BoardAnimationView.tagHeight`), a 6-pt gap and a smaller board, centred;
    /// this mirrors that layout.
    static func figureBoardInsets(tagged: Bool, side: CGFloat) -> EdgeInsets {
        guard tagged else { return EdgeInsets() }
        let lead: CGFloat = BoardAnimationView.tagHeight + 6
        let cell: CGFloat = floor(max(120, side - lead) / 9 * 2) / 2
        let total: CGFloat = cell * 9
        let across: CGFloat = (side - total) / 2
        let down: CGFloat = (side - lead - total) / 2
        return EdgeInsets(top: down + lead, leading: across, bottom: down, trailing: across)
    }

    @ViewBuilder
    private func practiceView(_ card: DeckCard, side: CGFloat) -> some View {
        if let practice = model.practice(for: card), let puzzle = model.practicePuzzle(for: card) {
            PracticeBoardView(practice: practice, scene: PracticeBoardView.scene(practice, puzzle: puzzle),
                              side: side, tap: { (cell: Int) -> Void in model.tapPractice(card, cell: cell) },
                              cages: puzzle.cages)
        } else {
            BoardPlaceholder(boardSide: side)
        }
    }

    private func column(_ card: DeckCard, _ figure: LessonFigure, width: CGFloat) -> some View {
        let spokenByFigure: Bool = model.drawing(for: card) != nil
        return VStack(alignment: .leading, spacing: LessonMetrics.rowSpacing) {
            caption(figure)
            demoRow(figure, width: width)
            boardChips(figure)
            practiceRow(card)
            Text(verbatim: card.text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: Alignment.leading)
                .accessibilityHidden(spokenByFigure)
            Spacer(minLength: 0)
            stepper
        }
    }

    // MARK: - Practice status row (teach E4c)

    /// Under a practice board: the status line and 「重来」.
    @ViewBuilder
    private func practiceRow(_ card: DeckCard) -> some View {
        if let practice = model.practice(for: card) {
            let status: String = PracticeBoardView.status(practice)
            HStack(spacing: 8) {
                Text(verbatim: status)
                    .font(.subheadline)
                    .foregroundStyle(practice.isDone ? Color.accentColor : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityLabel(status)
                    .accessibilityIdentifier("practice_status")
                    .onChange(of: status) { (_: String, now: String) in
                        MiniExerciseView.announce(now)
                    }
                Spacer(minLength: 0)
                Button {
                    model.resetPractice(card)
                } label: {
                    Text(verbatim: S.miniReset)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(minWidth: 44, minHeight: LessonMetrics.demoRowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(S.miniReset)
                .accessibilityIdentifier("practice_reset")
            }
            .frame(height: LessonMetrics.demoRowHeight)
        }
    }

    // MARK: - Caption and demo row

    @ViewBuilder
    private func caption(_ figure: LessonFigure) -> some View {
        if let text = figure.caption {
            Text(verbatim: text)
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: Alignment.leading)
                .accessibilityLabel(figure.spokenCaption ?? text)
                .accessibilityIdentifier("lesson_caption")
        }
    }

    /// Chips of a hand-built board card (两格的 45, 每组都有的数, 两个笼子抢数; E5–E6 review fix), under the figure.
    @ViewBuilder
    private func boardChips(_ figure: LessonFigure) -> some View {
        if figure.demoStep == nil && !figure.chips.isEmpty {
            CageComboChips(combos: figure.chips, struck: figure.struckChips)
        }
    }

    /// Room for chips in the demo row: the column less ‹ (44), the counter (56), › (44) and four 4-pt gaps.
    static func demoChipRoom(_ width: CGFloat) -> CGFloat {
        return max(0, width - 160)
    }

    @ViewBuilder
    private func demoRow(_ figure: LessonFigure, width: CGFloat) -> some View {
        if model.isDemoCard {
            HStack(spacing: 4) {
                demoButton(icon: "chevron.left", label: S.explainPrev, identifier: "lesson_demo_prev",
                           enabled: model.canStepDemoBack) {
                    model.stepDemoBack()
                }
                demoCounter(figure)
                demoButton(icon: "chevron.right", label: S.explainNext, identifier: "lesson_demo_next",
                           enabled: model.canStepDemoForward) {
                    model.stepDemoForward()
                }
                if !figure.chips.isEmpty {
                    // The step's chips (「只能是下面 4 组」), fitted as in the explain panel, then 「+n」.
                    let room: CGFloat = LessonView.demoChipRoom(width)
                    let shown: Int = ExplainPanel.fittingChips(figure.chips, available: room)
                    CageComboChips(combos: figure.chips, limit: shown, perRow: max(shown, 1))
                }
                Spacer(minLength: 0)
            }
            .frame(height: LessonMetrics.demoRowHeight)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("lesson_demo")
        }
    }

    @ViewBuilder
    private func demoCounter(_ figure: LessonFigure) -> some View {
        if let step = figure.demoStep, let count = figure.demoCount {
            Text(verbatim: S.explainCounter(step, of: count))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 56)
                .accessibilityLabel(S.explainCounterSpoken(step, of: count))
                .accessibilityIdentifier("lesson_demo_counter")
        } else {
            ProgressView()
                .frame(minWidth: 56)
        }
    }

    private func demoButton(icon: String, label: String, identifier: String, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        return Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: LessonMetrics.demoRowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Card stepper

    private var stepper: some View {
        HStack(spacing: 12) {
            dots
            Text(verbatim: S.lessonCounter(model.cardIndex + 1, of: model.cardCount))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(S.lessonCounterSpoken(model.cardIndex + 1, of: model.cardCount))
                .accessibilityIdentifier("lesson_counter")
            Spacer(minLength: 0)
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    ActionButton(icon: "chevron.left", label: S.lessonPrev, identifier: "lesson_prev",
                                 selected: false, height: LessonMetrics.keyHeight,
                                 cornerRadius: LessonMetrics.keyCornerRadius) {
                        model.goBack()
                    }
                    .frame(width: LessonMetrics.keyWidth)
                    .disabled(!model.canGoBack)
                    ActionButton(icon: "chevron.right", label: S.lessonNext, identifier: "lesson_next",
                                 selected: false, height: LessonMetrics.keyHeight,
                                 cornerRadius: LessonMetrics.keyCornerRadius) {
                        model.goForward()
                    }
                    .frame(width: LessonMetrics.keyWidth)
                    .disabled(!model.canGoForward)
                }
            }
        }
        .frame(height: LessonMetrics.stepperHeight)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.cardCount, id: \.self) { (k: Int) in
                Circle()
                    .fill(k == model.cardIndex ? Color.accentColor : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The ✕ of the explain sheet (only when `close` is set).
struct LessonCloseButton: ViewModifier {
    let close: (() -> Void)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let action = close {
            content
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            action()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel(S.lessonClose)
                        .accessibilityIdentifier("lesson_close")
                    }
                }
        } else {
            content
        }
    }
}

/// Layout numbers of a lesson card (pure; PLAN-e4 §7.6). Tall: one column, the figure on top,
/// `figureSide = snap(min(column, 520, height − reserved))`. Wide (iPad landscape): the figure left, a column of at
/// most 440 pt right, both centred.
struct LessonMetrics {
    static let maxFigure: CGFloat = 520
    static let maxColumn: CGFloat = 440
    /// Caption 66 + demo row 36 + text 56 + stepper 56 + gaps and insets 60 (PLAN-e4 §7.6).
    static let reserved: CGFloat = 274
    /// A third card-text line outside Chinese (APP-7, PLAN-app7 §9.3: English card texts take up to 3 lines);
    /// taken from the figure in the tall arrangement only.
    static let extraTextLine: CGFloat = 22
    static let columnGap: CGFloat = 32
    static let rowSpacing: CGFloat = 12
    static let topInset: CGFloat = 12
    static let bottomInset: CGFloat = 12
    static let demoRowHeight: CGFloat = 36
    static let stepperHeight: CGFloat = 56
    static let keyHeight: CGFloat = 52
    static let keyWidth: CGFloat = 64
    static let keyCornerRadius: CGFloat = 18

    let isWide: Bool
    let figureSide: CGFloat
    let columnWidth: CGFloat

    /// `chinese`: the shown language is zh-Hans or zh-Hant (the reserve stays 274 pt).
    init(size: CGSize, chinese: Bool = L10n.isChinese) {
        let width: CGFloat = max(size.width, 1)
        let height: CGFloat = max(size.height, 1)
        let wide: Bool = width >= 700 && width > height * 1.1
        isWide = wide
        if wide {
            let pad: CGFloat = 24
            let column: CGFloat = min(LessonMetrics.maxColumn, max(240, width * 0.36))
            let room: CGFloat = width - 2 * pad - LessonMetrics.columnGap - column
            let raw: CGFloat = min(height - 2 * pad, LessonMetrics.maxFigure, room)
            figureSide = GameMetrics.snap(max(raw, 120))
            columnWidth = column
        } else {
            let column: CGFloat = max(120, min(width - 32, 560))
            let reserve: CGFloat = LessonMetrics.reserved + (chinese ? 0 : LessonMetrics.extraTextLine)
            let raw: CGFloat = min(column, LessonMetrics.maxFigure, height - reserve)
            figureSide = GameMetrics.snap(max(raw, 120))
            columnWidth = column
        }
    }
}
