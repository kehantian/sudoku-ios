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
    let caption: String?
    let spokenCaption: String?
    /// 1-based step and step count of a demo card; nil elsewhere.
    let demoStep: Int?
    let demoCount: Int?

    static var empty: LessonFigure {
        return LessonFigure(stages: [], caption: nil, spokenCaption: nil, demoStep: nil, demoCount: nil)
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
    let cards: [DeckCard]
    /// Index into `cards`.
    private(set) var cardIndex: Int
    /// Traces keyed by the demo's technique (each technique has its own puzzle).
    private(set) var traces: [Technique: LessonTrace] = [:]
    private(set) var isLoaded: Bool = false
    /// Step index of each demo card, keyed by the card's index in `cards`; absent = the demo step.
    private(set) var demoPositions: [Int: Int] = [:]
    @ObservationIgnored private var evidenceCache: [LessonStepKey: StepEvidence] = [:]

    /// `link.card` is the card index in the Core lesson; the deck opens on that card (or the next one shown).
    init(link: LessonLink) {
        lessonID = link.lesson
        title = LessonCopy.title(link.lesson)
        let deck: [DeckCard] = LessonDeck.cards(for: link.lesson)
        cards = deck
        let wanted: Int? = deck.firstIndex { (c: DeckCard) -> Bool in c.index >= link.card }
        cardIndex = wanted ?? 0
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
            return LessonFigure(stages: BoardFigures.handBuilt(name), caption: nil, spokenCaption: nil,
                                demoStep: nil, demoCount: nil)
        case .pattern(let demo, let first, let last):
            guard let trace = traces[demo.technique] else { return LessonFigure.empty }
            guard let index = trace.demoIndex else {
                return LessonFigure(stages: [BoardFigures.plainStart(trace.puzzle)], caption: nil,
                                    spokenCaption: nil, demoStep: nil, demoCount: nil)
            }
            return patternFigure(trace, technique: demo.technique, index: index, first: first, last: last)
        case .demo(let demo):
            guard let trace = traces[demo.technique] else { return LessonFigure.empty }
            let count: Int = trace.data.stepCount
            var position: Int = trace.demoIndex ?? 0
            if let shown = currentCard, shown.index == card.index, let current = demoPosition {
                position = current
            }
            guard count > 0, position >= 0, position < count else {
                return LessonFigure(stages: [BoardFigures.plainStart(trace.puzzle)], caption: nil,
                                    spokenCaption: nil, demoStep: nil, demoCount: nil)
            }
            let figure: LessonFigure = patternFigure(trace, technique: demo.technique, index: position,
                                                     first: BoardFigures.traceStageCount - 1,
                                                     last: BoardFigures.traceStageCount - 1)
            return LessonFigure(stages: figure.stages, caption: figure.caption, spokenCaption: figure.spokenCaption,
                                demoStep: position + 1, demoCount: count)
        }
    }

    private func patternFigure(_ trace: LessonTrace, technique: Technique, index: Int, first: Int,
                               last: Int) -> LessonFigure {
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
        return LessonFigure(stages: stages, caption: caption, spokenCaption: spoken, demoStep: nil, demoCount: nil)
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
