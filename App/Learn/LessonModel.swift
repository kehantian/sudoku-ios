import Foundation
import Observation
import SudokuCore

/// The trace of one demo puzzle with the index of its demo step (nil if the step is not in the trace).
struct LessonTrace {
    let puzzle: Puzzle
    let data: ExplainData
    let demoIndex: Int?
}

/// What a lesson card draws: the figure's stages, the caption under it (trace figures only) and, on a demo card, the
/// step counter of the inline ‹ › row.
struct LessonFigure {
    let stages: [ExplainScene]
    /// Overlay marks of the animated figure (teach E4c); `FigureMarks.none` on demo cards.
    let marks: FigureMarks
    let caption: String?
    let spokenCaption: String?
    /// 1-based step and step count of a demo card; nil elsewhere.
    let demoStep: Int?
    let demoCount: Int?
    /// The puzzle's cages on a killer trace card (teach E5b: drawn as the explain board draws them); [] otherwise.
    var cages: [Cage] = []
    /// Combination chips (E5–E6 review fix): on a trace card the step's own (`S.explainChipCombos`, as the explain
    /// panel shows them), on a hand-built board FINAL's (`BoardFigures.chips`); `struckChips` drawn crossed out.
    var chips: [UInt16] = []
    var struckChips: [UInt16] = []

    static var empty: LessonFigure {
        return LessonFigure(stages: [], marks: FigureMarks.none, caption: nil, spokenCaption: nil, demoStep: nil,
                            demoCount: nil)
    }
}

/// Cache key of a caption / scene: the technique's trace and a step index.
struct LessonStepKey: Hashable {
    let technique: Technique
    let index: Int
}

/// State of one opened lesson (PLAN-e4 §7.6): the card shown, the demo traces (computed off the main actor with
/// `ExplainLoader`, once per lesson view) and the demo card's position. Read-only: no game, no save, no hint count.
@MainActor
@Observable
final class LessonModel {
    let lessonID: LessonID
    let title: String
    /// The deck; after `load()` a practice card whose step does not resolve is dropped (teach E4c).
    private(set) var cards: [DeckCard]
    /// Index into `cards`.
    private(set) var cardIndex: Int
    /// Traces keyed by the demo's technique (each technique has its own puzzle).
    private(set) var traces: [Technique: LessonTrace] = [:]
    private(set) var isLoaded: Bool = false
    /// Step index of each demo card, keyed by the card's index in `cards`; absent = the demo step.
    private(set) var demoPositions: [Int: Int] = [:]
    @ObservationIgnored private var evidenceCache: [LessonStepKey: StepEvidence] = [:]
    /// 数独是什么 card 5 (teach E4c): the 4 x 4 board and its selected cell. Kept while the lesson is open.
    private(set) var exercise: LatinExercise = LatinExercise.rules4
    private(set) var miniSelected: Int? = nil
    /// 换个样子 card 1 (teach E5c): the 4 x 4 board the keys move. Kept while the lesson is open, never saved.
    private(set) var symmetry: SymmetryExercise = SymmetryExercise.sym4
    /// Practice cards (teach E4c), keyed by the card's index in the Core lesson (`DeckCard.index`).
    private(set) var practices: [Int: LessonPractice] = [:]
    /// 笼子：凑数 cards 1–3 (teach E5b): the explorer of each card once changed, keyed like `practices`. Kept while the
    /// lesson is open, never saved; an unchanged card shows its preset (`CageExplorer.named`).
    private(set) var explorers: [Int: CageExplorer] = [:]

    /// `link.card` is the card index in the Core lesson; the deck opens on that card (or the next one shown).
    init(link: LessonLink) {
        lessonID = link.lesson
        title = LessonCopy.title(link.lesson)
        let deck: [DeckCard] = LessonDeck.cards(for: link.lesson)
        cards = deck
        let wanted: Int? = deck.firstIndex { (c: DeckCard) -> Bool in c.index >= link.card }
        cardIndex = wanted ?? 0
        exercise = LessonModel.firstExercise(deck)
    }

    /// The lesson's tappable board (数独是什么: rules4; 拉丁方与 36 军官: latin4, teach E5); rules4 if none.
    static func firstExercise(_ deck: [DeckCard]) -> LatinExercise {
        for card in deck {
            if case .exercise(let name) = card.card.kind, let found = LatinExercise.named(name) {
                return found
            }
        }
        return LatinExercise.rules4
    }

    /// Name of a hand-built board or drawn figure card; nil for the other kinds.
    static func figureName(_ kind: LessonCardKind) -> String? {
        switch kind {
        case .board(let name):
            return name
        case .figure(let name):
            return name
        default:
            return nil
        }
    }

    /// How many earlier cards of the lesson use the same figure name (0 = the first; teach E5).
    func occurrence(of card: DeckCard) -> Int {
        guard let name = LessonModel.figureName(card.card.kind), let lesson = LessonCatalog.lesson(lessonID) else {
            return 0
        }
        var count: Int = 0
        for (k, other) in lesson.cards.enumerated() where k < card.index {
            if LessonModel.figureName(other.kind) == name {
                count += 1
            }
        }
        return count
    }

    /// The drawn figure of `card` (a `figure` card, or a board drawn outside the 9 x 9 board); nil otherwise.
    func drawing(for card: DeckCard) -> DrawnFigure? {
        switch card.card.kind {
        case .figure(let name):
            return DrawnFigure(name: name, occurrence: occurrence(of: card))
        case .board(let name):
            if DrawnFigure.isDrawnBoard(name) {
                return DrawnFigure(name: name, occurrence: occurrence(of: card))
            }
            return nil
        default:
            return nil
        }
    }

    // MARK: - Loading

    /// Computes the traces of every demo of the lesson (no-op when loaded). Classic fixture traces take about a
    /// millisecond; this still runs off the main actor, like explain mode.
    func load() async {
        if isLoaded { return }
        var loaded: [Technique: LessonTrace] = [:]
        for deckCard in cards {
            guard let demo = deckCard.card.demo, loaded[demo.technique] == nil,
                  let puzzle = LessonCatalog.demoPuzzle(demo) else { continue }
            let result: ExplainData? = await ExplainLoader.load(puzzle: puzzle, values: nil)
            if Task.isCancelled { return }
            guard let data = result else { continue }
            let index: Int? = LessonCatalog.demoIndex(demo, in: data.trace)
            loaded[demo.technique] = LessonTrace(puzzle: puzzle, data: data, demoIndex: index)
        }
        traces = loaded
        var built: [Int: LessonPractice] = [:]
        for deckCard in cards {
            // The step comes from the practice card's own demo (technique and variant), not from the index cached
            // for the technique's first demo card (review fix 6).
            guard case .practice(let demo, let goal) = deckCard.card.kind, let trace = loaded[demo.technique],
                  let index = LessonCatalog.demoIndex(demo, in: trace.data.trace), index >= 0,
                  index < trace.data.trace.steps.count, index < trace.data.boards.count else { continue }
            let step: SolveStep = trace.data.trace.steps[index]
            if let practice = LessonPractice.make(goal: goal, step: step, board: trace.data.boards[index],
                                                  cages: trace.puzzle.cages) {
                built[deckCard.index] = practice
            }
        }
        practices = built
        let kept: [DeckCard] = cards.filter { (c: DeckCard) -> Bool in
            if case .practice = c.card.kind {
                return built[c.index] != nil
            }
            return true
        }
        if kept.count != cards.count {
            cards = kept
            cardIndex = min(cardIndex, max(0, kept.count - 1))
        }
        isLoaded = true
    }

    // MARK: - Cards

    var cardCount: Int {
        return cards.count
    }

    var currentCard: DeckCard? {
        guard cardIndex >= 0, cardIndex < cards.count else { return nil }
        return cards[cardIndex]
    }

    var canGoBack: Bool {
        return cardIndex > 0
    }

    var canGoForward: Bool {
        return cardIndex < cards.count - 1
    }

    func goBack() {
        guard canGoBack else { return }
        cardIndex -= 1
    }

    func goForward() {
        guard canGoForward else { return }
        cardIndex += 1
    }

    /// The card is drawn from a trace (pattern or demo).
    func usesTrace(_ card: DeckCard) -> Bool {
        return card.card.demo != nil
    }

    var isDemoCard: Bool {
        guard let card = currentCard else { return false }
        if case .demo = card.card.kind {
            return true
        }
        return false
    }

    // MARK: - Demo stepping

    /// Step index shown by the current demo card (nil when not a demo card or not loaded).
    var demoPosition: Int? {
        guard isDemoCard, let card = currentCard, let demo = card.card.demo, let trace = traces[demo.technique] else {
            return nil
        }
        let count: Int = trace.data.stepCount
        guard count > 0 else { return nil }
        let start: Int = trace.demoIndex ?? 0
        let position: Int = demoPositions[cardIndex] ?? start
        return min(max(position, 0), count - 1)
    }

    private var demoStepCount: Int {
        guard let card = currentCard, let demo = card.card.demo, let trace = traces[demo.technique] else { return 0 }
        return trace.data.stepCount
    }

    var canStepDemoBack: Bool {
        guard let position = demoPosition else { return false }
        return position > 0
    }

    var canStepDemoForward: Bool {
        guard let position = demoPosition else { return false }
        return position < demoStepCount - 1
    }

    func stepDemoBack() {
        guard canStepDemoBack, let position = demoPosition else { return }
        demoPositions[cardIndex] = position - 1
    }

    func stepDemoForward() {
        guard canStepDemoForward, let position = demoPosition else { return }
        demoPositions[cardIndex] = position + 1
    }

    // MARK: - Figure

    /// Stages, caption and demo counter of `card`. Trace cards draw nothing until the traces are loaded.
    func figure(for card: DeckCard) -> LessonFigure {
        switch card.card.kind {
        case .board(let name):
            if DrawnFigure.isDrawnBoard(name) {
                return LessonFigure.empty
            }
            let k: Int = occurrence(of: card)
            let chips: (combos: [UInt16], struck: [UInt16]) = BoardFigures.chips(name, occurrence: k)
            return LessonFigure(stages: BoardFigures.handBuilt(name, occurrence: k),
                                marks: FigureMarks.handBuilt(name, occurrence: k),
                                caption: nil, spokenCaption: nil, demoStep: nil, demoCount: nil,
                                chips: chips.combos, struckChips: chips.struck)
        case .exercise, .practice, .figure:
            return LessonFigure.empty
        case .pattern(let demo, let first, let last):
            guard let trace = traces[demo.technique] else { return LessonFigure.empty }
            guard let index = trace.demoIndex else {
                return LessonFigure(stages: [BoardFigures.plainStart(trace.puzzle)], marks: FigureMarks.none,
                                    caption: nil, spokenCaption: nil, demoStep: nil, demoCount: nil)
            }
            return patternFigure(trace, technique: demo.technique, index: index, first: first, last: last,
                                 animated: true)
        case .demo(let demo):
            guard let trace = traces[demo.technique] else { return LessonFigure.empty }
            let count: Int = trace.data.stepCount
            var position: Int = trace.demoIndex ?? 0
            if let shown = currentCard, shown.index == card.index, let current = demoPosition {
                position = current
            }
            guard count > 0, position >= 0, position < count else {
                return LessonFigure(stages: [BoardFigures.plainStart(trace.puzzle)], marks: FigureMarks.none,
                                    caption: nil, spokenCaption: nil, demoStep: nil, demoCount: nil)
            }
            let figure: LessonFigure = patternFigure(trace, technique: demo.technique, index: position,
                                                     first: BoardFigures.traceStageCount - 1,
                                                     last: BoardFigures.traceStageCount - 1, animated: false)
            return LessonFigure(stages: figure.stages, marks: FigureMarks.none, caption: figure.caption,
                                spokenCaption: figure.spokenCaption, demoStep: position + 1, demoCount: count,
                                cages: figure.cages, chips: figure.chips)
        }
    }

    /// `animated`: the figure gets overlay marks (pattern cards); demo cards are not animated (PLAN-e4 §9.4).
    private func patternFigure(_ trace: LessonTrace, technique: Technique, index: Int, first: Int,
                               last: Int, animated: Bool) -> LessonFigure {
        let steps: [SolveStep] = trace.data.trace.steps
        guard index >= 0, index < steps.count, index < trace.data.boards.count else { return LessonFigure.empty }
        let step: SolveStep = steps[index]
        let board: BoardSnapshot = trace.data.boards[index]
        let evidence: StepEvidence = evidenceFor(LessonStepKey(technique: technique, index: index), step: step,
                                                 board: board, puzzle: trace.puzzle)
        let stages: [ExplainScene] = BoardFigures.patternStages(step: step, board: board, puzzle: trace.puzzle,
                                                                evidence: evidence, first: first, last: last)
        let caption: String = S.explainSentence(step, evidence: evidence, cages: trace.puzzle.cages)
        let spoken: String = S.explainSpokenSentence(step, evidence: evidence, cages: trace.puzzle.cages)
        var marks: FigureMarks = FigureMarks.none
        if animated {
            marks = FigureMarks.make(step: step, evidence: evidence, values: board.values,
                                     showsResult: last >= BoardFigures.traceStageCount - 1)
        }
        return LessonFigure(stages: stages, marks: marks, caption: caption, spokenCaption: spoken, demoStep: nil,
                            demoCount: nil, cages: trace.puzzle.cages, chips: S.explainChipCombos(step))
    }

    // MARK: - Mini board (数独是什么 card 5, teach E4c)

    func selectMini(_ cell: Int) {
        guard cell >= 0, cell < exercise.cellCount, !exercise.isGiven(cell) else { return }
        miniSelected = cell
    }

    /// The digit into the selected cell; the same digit again clears it.
    func enterMini(_ digit: Int) {
        guard let cell = miniSelected, digit >= 1, digit <= exercise.size else { return }
        let value: UInt8 = UInt8(digit)
        if exercise.values[cell] == value {
            exercise.clear(at: cell)
        } else {
            exercise.set(value, at: cell)
        }
    }

    func resetMini() {
        exercise.reset()
        miniSelected = nil
    }

    // MARK: - 换个样子 board (teach E5c)

    func applySymmetry(_ move: SymmetryMove) {
        symmetry.apply(move)
    }

    func resetSymmetry() {
        symmetry.reset()
    }

    // MARK: - 笼子：凑数 explorer (teach E5b)

    /// The explorer of `card` (its preset until changed); nil for a card that is not an explorer.
    func explorer(for card: DeckCard) -> CageExplorer? {
        if let changed = explorers[card.index] {
            return changed
        }
        guard case .exercise(let name) = card.card.kind else { return nil }
        return CageExplorer.named(name)
    }

    func changeExplorer(_ card: DeckCard, _ change: CageExplorerChange) {
        guard let current = self.explorer(for: card) else { return }
        var next: CageExplorer = current
        switch change {
        case .removeCell:
            next.removeCell()
        case .addCell:
            next.addCell()
        case .lowerSum:
            next.lowerSum()
        case .raiseSum:
            next.raiseSum()
        }
        explorers[card.index] = next
    }

    // MARK: - Practice cards (teach E4c)

    /// The practice of `card` (nil until loaded, or for other cards).
    func practice(for card: DeckCard) -> LessonPractice? {
        return practices[card.index]
    }

    /// The practice card's puzzle (for the given flags).
    func practicePuzzle(for card: DeckCard) -> Puzzle? {
        guard let demo = card.card.demo else { return nil }
        return traces[demo.technique]?.puzzle
    }

    /// A tap on the practice board; ignored once the card is done.
    func tapPractice(_ card: DeckCard, cell: Int) {
        guard var practice = practices[card.index], !practice.isDone else { return }
        practice.tap(cell)
        practices[card.index] = practice
    }

    func resetPractice(_ card: DeckCard) {
        guard var practice = practices[card.index] else { return }
        practice.reset()
        practices[card.index] = practice
    }

    private func evidenceFor(_ key: LessonStepKey, step: SolveStep, board: BoardSnapshot,
                             puzzle: Puzzle) -> StepEvidence {
        if let cached = evidenceCache[key] {
            return cached
        }
        let evidence: StepEvidence = StepEvidence.make(step: step, board: board, puzzle: puzzle)
        evidenceCache[key] = evidence
        return evidence
    }
}
