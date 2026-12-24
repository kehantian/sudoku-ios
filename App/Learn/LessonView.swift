import SwiftUI
import SudokuCore

/// One lesson (PLAN-e4 §7.6): the figure (a square of at most 520 pt on iPhone, 720 pt on iPad), the engine sentence
/// under trace figures, on the demo card an inline ‹ 4/51 › row that steps the real trace, the card text, and at the
/// bottom the dots and ◀ ▶, which always step cards. Read-only: no 填入, no route into a game, nothing saved.
/// Pushed on the 「教学」 stack (tab bar hidden by the destination) or shown in the explain sheet (`close` set: a ✕
/// in the toolbar, `lesson_close`). `LessonMetrics` has the sizes, `LessonPage` puts the parts in their places.
/// Cards and demo steps cross-fade (polish P11, B12): the figure on its own stage (`LessonFigureStage`), the texts in
/// place (`textFade`).
@MainActor
struct LessonView: View {
    let link: LessonLink
    let close: (() -> Void)?

    @State private var model: LessonModel
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// iPad: the room for the card text at the current text size (`LessonMetrics.textRoom` at the default one).
    @ScaledMetric(relativeTo: .title3) private var textRoom: CGFloat = LessonMetrics.textRoom
    /// Width of one digit of a combination chip: the 9 pt of `ExplainPanel.fittingChips` at the default text size.
    @ScaledMetric(relativeTo: .subheadline) private var chipDigit: CGFloat = LessonMetrics.chipDigit

    init(link: LessonLink, close: (() -> Void)? = nil) {
        self.link = link
        self.close = close
        _model = State(initialValue: LessonModel(link: link))
    }

    var body: some View {
        GeometryReader { geo in
            let metrics: LessonMetrics = LessonMetrics(size: geo.size, textRoom: textRoom)
            layout(metrics)
                .frame(width: geo.size.width, height: geo.size.height, alignment: Alignment.top)
        }
        .overlayPreferenceValue(LevelListBoundsKey.self) { bounds in
            // Larger text: what scrolls under ◀ ▶ fades out above them, as the level list does above 下一关.
            if largeText, let bounds = bounds {
                LevelListFade(mode: app.selectedMode, list: bounds)
            }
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

    /// Text larger than the default: the card scrolls instead of running out of its page.
    private var largeText: Bool {
        return dynamicTypeSize > DynamicTypeSize.large
    }

    /// The accessibility text sizes: the rows below the figure stack.
    private var stacksRows: Bool {
        return dynamicTypeSize.isAccessibilitySize
    }

    /// The labels inside the figure and the symbols on ◀ ▶ belong to shapes of a fixed size, so they stop growing
    /// before they leave those.
    @ViewBuilder
    private func layout(_ metrics: LessonMetrics) -> some View {
        if let card = model.currentCard {
            let figure: LessonFigure = model.figure(for: card)
            let item: LessonFigureItem = LessonFigureItem(
                card: card, figure: figure, look: LessonFigureItem.look(card.card.kind, marks: shownMarks(figure)))
            LessonPage(metrics: metrics, card: card.index, scrolls: metrics.isRegular || largeText) {
                LessonFigureStage(item: item, side: metrics.figureSide, motion: !frozen) {
                    (shown: LessonFigureItem) in
                    figureView(shown.card, shown.figure, side: metrics.figureSide)
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } texts: {
                texts(card, figure, metrics)
            } stepper: {
                stepper
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
    }

    // MARK: - Steps (polish P11, B12)

    /// ◀ ▶ and ‹ ›: everything a step changes, changes in one 0.22 s fade; at once while motion is off.
    private func step(_ change: () -> Void) {
        guard let fade = ExplainMotion.animation(!frozen) else {
            change()
            return
        }
        withAnimation(fade) {
            change()
        }
    }

    /// The texts of a card come and go in place; the old ones take no touches and are gone for VoiceOver at once.
    private var textFade: AnyTransition {
        return ExplainMotion.transition(!frozen)
    }

    /// The figure square: the mini board (exercise), the practice board, or the animated figure. Its shadow is cast by
    /// `LessonFigureStage`.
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
                SymmetryExerciseView(exercise: model.symmetry, side: side, motion: !frozen,
                                     apply: { (move: SymmetryMove) -> Void in model.applySymmetry(move) },
                                     reset: { () -> Void in model.resetSymmetry() })
            } else {
                MiniExerciseView(exercise: model.exercise, selected: model.miniSelected, side: side, motion: !frozen,
                                 select: { (cell: Int) -> Void in model.selectMini(cell) },
                                 enter: { (digit: Int) -> Void in model.enterMini(digit) },
                                 reset: { () -> Void in model.resetMini() })
            }
        case .practice:
            practiceView(card, side: side)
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
    /// itself is hidden from VoiceOver (`texts`).
    private func drawnView(_ card: DeckCard, _ drawing: DrawnFigure, side: CGFloat) -> some View {
        let still: Bool = frozen
        let probe: Bool = app.config.isUITest && app.config.motion && !still
        return FigurePlayer(drawing: drawing, side: side, frozen: still, probe: probe, cardText: card.text)
            .id("drawn-" + String(card.index))
    }

    /// The explain sheet (`close` set) keeps E4b's figure: the final scene, not animated, and of the overlay marks
    /// only the cage outlines and sums of a hand-drawn card (`FigureMarks.cagesOnly`, polish P2 A3); no moving
    /// emphasis (PLAN-e4 §9.2, `27-lesson-sheet`; review fix 4). The marked, animated figures live in the 「教学」
    /// deck only.
    private var inSheet: Bool {
        return close != nil
    }

    private func shownMarks(_ figure: LessonFigure) -> FigureMarks {
        return inSheet ? figure.marks.cagesOnly : figure.marks
    }

    /// The figure player; a new identity per card, demo step and loaded state, so its stages start afresh.
    private func playerView(_ card: DeckCard, _ figure: LessonFigure, side: CGFloat) -> some View {
        let step: Int = figure.demoStep ?? 0
        let identity: String = String(card.index) + "-" + String(step) + "-" + String(figure.stages.count)
        let still: Bool = frozen || inSheet
        let probe: Bool = app.config.isUITest && app.config.motion && !still
        return FigurePlayer(stages: figure.stages, marks: shownMarks(figure), side: side, frozen: still, probe: probe,
                            cages: figure.cages)
            .id(identity)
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
                              cages: puzzle.cages, motion: !frozen)
        } else {
            BoardPlaceholder(boardSide: side)
        }
    }

    /// What stands below the figure (beside it in landscape), top to bottom, above ◀ ▶.
    @ViewBuilder
    private func texts(_ card: DeckCard, _ figure: LessonFigure, _ metrics: LessonMetrics) -> some View {
        let spokenByFigure: Bool = model.drawing(for: card) != nil
        caption(card, figure, metrics)
        demoRow(card, figure, width: metrics.columnWidth)
        boardChips(card, figure, width: metrics.columnWidth)
        practiceRow(card)
        Text(verbatim: card.text)
            .font(metrics.isRegular ? Font.title3 : Font.body)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: Alignment.leading)
            .id(card.index)
            .transition(textFade)
            .accessibilityHidden(spokenByFigure)
    }

    // MARK: - Practice status row (teach E4c)

    /// Under a practice board: the status line and 「重来」, one above the other at the accessibility text sizes.
    @ViewBuilder
    private func practiceRow(_ card: DeckCard) -> some View {
        if let practice = model.practice(for: card) {
            Group {
                if stacksRows {
                    VStack(alignment: .leading, spacing: 4) {
                        practiceStatus(practice)
                            .fixedSize(horizontal: false, vertical: true)
                        practiceReset(card)
                    }
                } else {
                    HStack(spacing: 8) {
                        practiceStatus(practice)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        practiceReset(card)
                    }
                    .frame(height: LessonMetrics.demoRowHeight)
                }
            }
            .id(card.index)
            .transition(textFade)
        }
    }

    private func practiceStatus(_ practice: LessonPractice) -> some View {
        let status: String = PracticeBoardView.status(practice)
        return Text(verbatim: status)
            .font(.subheadline)
            .foregroundStyle(practice.isDone ? Color.accentColor : Color.secondary)
            .accessibilityLabel(status)
            .accessibilityIdentifier("practice_status")
            .onChange(of: status) { (_: String, now: String) in
                MiniExerciseView.announce(now)
            }
    }

    private func practiceReset(_ card: DeckCard) -> some View {
        return Button {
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

    // MARK: - Caption and demo row

    @ViewBuilder
    private func caption(_ card: DeckCard, _ figure: LessonFigure, _ metrics: LessonMetrics) -> some View {
        if let text = figure.caption {
            Text(verbatim: text)
                .font(metrics.isRegular ? Font.body : Font.subheadline)
                .foregroundStyle(Color.secondary)
                .lineLimit(largeText ? nil : 3)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: Alignment.leading)
                .id(String(card.index) + "-" + String(figure.demoStep ?? 0))
                .transition(textFade)
                .accessibilityLabel(figure.spokenCaption ?? text)
                .accessibilityIdentifier("lesson_caption")
        }
    }

    /// Chips of a hand-built board card (两格的 45, 每组都有的数, 两个笼子抢数; E5–E6 review fix), under the figure.
    @ViewBuilder
    private func boardChips(_ card: DeckCard, _ figure: LessonFigure, width: CGFloat) -> some View {
        if figure.demoStep == nil && !figure.chips.isEmpty {
            CageComboChips(combos: figure.chips, struck: figure.struckChips,
                           perRow: LessonMetrics.chipsPerRow(figure.chips, width: width, digit: chipDigit))
                .id(card.index)
                .transition(textFade)
        }
    }

    /// Room for chips in the demo row: the column less ‹ (44), the counter (56), › (44) and four 4-pt gaps.
    static func demoChipRoom(_ width: CGFloat) -> CGFloat {
        return max(0, width - 160)
    }

    /// ‹ 4/51 › and the step's chips (「只能是下面 4 组」), fitted as in the explain panel, then 「+n」. At the
    /// accessibility text sizes the chips have rows of their own, all of them.
    @ViewBuilder
    private func demoRow(_ card: DeckCard, _ figure: LessonFigure, width: CGFloat) -> some View {
        if model.isDemoCard {
            Group {
                if stacksRows {
                    VStack(alignment: .leading, spacing: 8) {
                        demoKeys(figure)
                        if !figure.chips.isEmpty {
                            CageComboChips(combos: figure.chips,
                                           perRow: LessonMetrics.chipsPerRow(figure.chips, width: width,
                                                                             digit: chipDigit))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: Alignment.leading)
                } else {
                    HStack(spacing: 4) {
                        demoKeys(figure)
                        if !figure.chips.isEmpty {
                            // The chips' estimate is made for the default text size: larger chips have less room.
                            let room: CGFloat = LessonView.demoChipRoom(width) * LessonMetrics.chipDigit / chipDigit
                            let shown: Int = ExplainPanel.fittingChips(figure.chips, available: room)
                            CageComboChips(combos: figure.chips, limit: shown, perRow: max(shown, 1))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: LessonMetrics.demoRowHeight)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("lesson_demo")
            .id(card.index)
            .transition(textFade)
        }
    }

    private func demoKeys(_ figure: LessonFigure) -> some View {
        return HStack(spacing: 4) {
            demoButton(icon: "chevron.left", label: S.explainPrev, identifier: "lesson_demo_prev",
                       enabled: model.canStepDemoBack) {
                step { model.stepDemoBack() }
            }
            demoCounter(figure)
            demoButton(icon: "chevron.right", label: S.explainNext, identifier: "lesson_demo_next",
                       enabled: model.canStepDemoForward) {
                step { model.stepDemoForward() }
            }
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
                .frame(minWidth: 44, minHeight: LessonMetrics.demoRowHeight)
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
            Spacer(minLength: 0)
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    ActionButton(icon: "chevron.left", label: S.lessonPrev, identifier: "lesson_prev",
                                 selected: false, height: LessonMetrics.keyHeight,
                                 cornerRadius: LessonMetrics.keyCornerRadius) {
                        step { model.goBack() }
                    }
                    .frame(width: LessonMetrics.keyWidth)
                    .disabled(!model.canGoBack)
                    ActionButton(icon: "chevron.right", label: S.lessonNext, identifier: "lesson_next",
                                 selected: false, height: LessonMetrics.keyHeight,
                                 cornerRadius: LessonMetrics.keyCornerRadius) {
                        step { model.goForward() }
                    }
                    .frame(width: LessonMetrics.keyWidth)
                    .disabled(!model.canGoForward)
                }
            }
        }
        .frame(height: LessonMetrics.stepperHeight)
    }

    /// Which card is shown. For VoiceOver the dots are the counter: one element, 「第 2 张，共 4 张」, as high as a key.
    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.cardCount, id: \.self) { (k: Int) in
                Circle()
                    .fill(k == model.cardIndex ? Color.accentColor : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .frame(height: LessonMetrics.keyHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(S.lessonCounterSpoken(model.cardIndex + 1, of: model.cardCount))
        .accessibilityAddTraits(AccessibilityTraits.isStaticText)
        .accessibilityIdentifier("lesson_counter")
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

/// The parts of a lesson card in the places `LessonMetrics` gives them (`lesson_card`): the figure, the card's texts
/// (`texts`) and ◀ ▶ (`stepper`), which keep their place whatever the texts are.
/// - iPhone at the default text size: one column, the figure on top, ◀ ▶ at the bottom of the page.
/// - `scrolls` (iPad, and any device with larger text): the figure and the texts are a scroll view above ◀ ▶. It moves
///   only when the texts are taller than their room, so nothing is ever cut off or pushed over the keys.
/// - iPad landscape: the figure left; right of it the texts, as a scroll view of their own, above ◀ ▶.
struct LessonPage<Figure: View, Texts: View, Stepper: View>: View {
    let metrics: LessonMetrics
    /// Index of the card: each card starts at its top.
    let card: Int
    let scrolls: Bool
    /// Where the scroll view is. It stays the same view on every card, so that the figure in it can fade.
    @State private var position: ScrollPosition = ScrollPosition(edge: Edge.top)
    private let figure: Figure
    private let texts: Texts
    private let stepper: Stepper

    init(metrics: LessonMetrics, card: Int, scrolls: Bool, @ViewBuilder figure: () -> Figure,
         @ViewBuilder texts: () -> Texts, @ViewBuilder stepper: () -> Stepper) {
        self.metrics = metrics
        self.card = card
        self.scrolls = scrolls
        self.figure = figure()
        self.texts = texts()
        self.stepper = stepper()
    }

    var body: some View {
        arrangement
            .onChange(of: card) { _, _ in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    position.scrollTo(edge: Edge.top)
                }
            }
    }

    @ViewBuilder
    private var arrangement: some View {
        if metrics.isWide {
            beside
        } else if scrolls {
            scrolling
        } else {
            fixed
        }
    }

    private var fixed: some View {
        VStack(alignment: .leading, spacing: LessonMetrics.rowSpacing) {
            figure
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: LessonMetrics.rowSpacing) {
                texts
                Spacer(minLength: 0)
                stepper
            }
        }
        .frame(width: metrics.columnWidth)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lesson_card")
        .padding(.top, LessonMetrics.topInset)
        .padding(.bottom, LessonMetrics.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment.top)
    }

    private var scrolling: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: LessonMetrics.rowSpacing) {
                    figure
                        .frame(maxWidth: .infinity)
                    texts
                }
                .frame(width: metrics.columnWidth)
                .padding(.top, metrics.figureTop)
                .padding(.bottom, LevelListStart.fadeHeight)
                .frame(maxWidth: .infinity)
            }
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize)
            .anchorPreference(key: LevelListBoundsKey.self, value: .bounds) { $0 }
            stepper
                .frame(width: metrics.columnWidth)
                .padding(.bottom, metrics.margin + LessonMetrics.bottomInset)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lesson_card")
    }

    private var beside: some View {
        HStack(alignment: .center, spacing: LessonMetrics.columnGap) {
            figure
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: LessonMetrics.rowSpacing) {
                        texts
                    }
                    .frame(maxWidth: .infinity, alignment: Alignment.leading)
                    .padding(.bottom, LessonMetrics.rowSpacing)
                }
                .scrollPosition($position)
                .scrollBounceBehavior(.basedOnSize)
                stepper
            }
            .frame(width: metrics.columnWidth, height: metrics.figureSide)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lesson_card")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Layout numbers of a lesson card (pure; PLAN-e4 §7.6, iPad: polish P10, A12). No number depends on the card, so ◀ ▶
/// stand at one height on every card of a lesson.
/// - iPhone, and iPad windows as narrow as one: one column, the figure on top,
///   `figureSide = snap(min(column, 520, height − reserved))`, ◀ ▶ at the bottom.
/// - iPad (`isRegular`), and the lesson sheet there: figure and texts share a column of at most 720 pt with larger
///   text. The block of figure, room for the texts and ◀ ▶ is centred on the page.
/// - iPad landscape (`isWide`): the figure, at most 720 pt, left, a column of at most 440 pt right, both centred.
struct LessonMetrics {
    /// The widest iPhone is 440 pt wide (portrait only); the lesson sheet on iPad 580 pt.
    static let regularMinWidth: CGFloat = 500
    static let maxFigure: CGFloat = 520
    /// Largest figure on iPad, and largest column of figure and texts.
    static let maxRegularFigure: CGFloat = 720
    /// The column of texts beside the figure.
    static let maxColumn: CGFloat = 440
    /// Caption 66 + demo row 36 + text 56 + stepper 56 + gaps and insets 60 (PLAN-e4 §7.6). The wider column of an iPad
    /// needs fewer lines, so its larger text fits the same reserve.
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
    /// The part of `reserved` between the figure and ◀ ▶ that holds the texts, at the default text size (170 pt).
    static let textRoom: CGFloat = reserved - stepperHeight - 2 * rowSpacing - topInset - bottomInset
    /// Width of a digit of a combination chip at the default text size, as `ExplainPanel.fittingChips` counts it.
    static let chipDigit: CGFloat = 9

    /// iPad sizes and fonts.
    let isRegular: Bool
    let isWide: Bool
    let figureSide: CGFloat
    let columnWidth: CGFloat
    /// Equal space above and below the block of an iPad page in portrait; 0 on iPhone, where it fills the page.
    let margin: CGFloat
    private let height: CGFloat

    /// `chinese`: the shown language is zh-Hans or zh-Hant (the reserve stays 274 pt). `textRoom`: the room for the
    /// texts at the current text size; it only moves the block of an iPad page, never the size of the figure.
    init(size: CGSize, chinese: Bool = L10n.isChinese, textRoom: CGFloat = LessonMetrics.textRoom) {
        let width: CGFloat = max(size.width, 1)
        let height: CGFloat = max(size.height, 1)
        let regular: Bool = width >= LessonMetrics.regularMinWidth
        let wide: Bool = width >= 700 && width > height * 1.1
        self.height = height
        isRegular = regular
        isWide = wide
        if wide {
            let pad: CGFloat = 24
            let column: CGFloat = min(LessonMetrics.maxColumn, max(240, width * 0.36))
            let room: CGFloat = width - 2 * pad - LessonMetrics.columnGap - column
            let raw: CGFloat = min(height - 2 * pad, LessonMetrics.maxRegularFigure, room)
            figureSide = GameMetrics.snap(max(raw, 120))
            columnWidth = column
            margin = 0
        } else {
            let largest: CGFloat = regular ? LessonMetrics.maxRegularFigure : LessonMetrics.maxFigure
            let column: CGFloat = max(120, min(width - 32, LessonMetrics.maxRegularFigure))
            let reserve: CGFloat = LessonMetrics.reserved + (chinese ? 0 : LessonMetrics.extraTextLine)
            let side: CGFloat = GameMetrics.snap(max(min(column, largest, height - reserve), 120))
            let block: CGFloat = side + reserve + textRoom - LessonMetrics.textRoom
            figureSide = side
            columnWidth = column
            margin = regular ? floor(max(0, height - block)) / 2 : 0
        }
    }

    /// Top edge of the figure on the page.
    var figureTop: CGFloat {
        return isWide ? (height - figureSide) / 2 : margin + LessonMetrics.topInset
    }

    /// Top edge of ◀ ▶ on the page.
    var stepperTop: CGFloat {
        let bottom: CGFloat = isWide ? (height + figureSide) / 2 : height - margin - LessonMetrics.bottomInset
        return bottom - LessonMetrics.stepperHeight
    }

    /// Combination chips per row, at most the four of the explorer: as many as fit `width` with `digit` pt per digit.
    static func chipsPerRow(_ combos: [UInt16], width: CGFloat, digit: CGFloat) -> Int {
        let digits: Int = combos.map { (mask: UInt16) -> Int in mask.nonzeroBitCount }.max() ?? 1
        // 16 pt of padding in the chip, 6 pt between two chips.
        let chip: CGFloat = 16 + CGFloat(max(digits, 1)) * digit + 6
        return min(max(1, Int((width + 6) / chip)), CageExplorerView.chipsPerRow)
    }
}
