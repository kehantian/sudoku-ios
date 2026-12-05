import Foundation
import Observation
import SudokuCore

/// Highlight role of one explain-board cell (PLAN-teach §3.7), highest priority first.
enum ExplainFill: Equatable {
    /// Wrong player digit (mistake card) or the dead cell of a trial: red 20 %.
    case wrong
    /// T: the cell the step fills (or assumes, in a trial).
    case target
    /// P: pattern cells (pair, locked cells, X-Wing corners, cage cells, the digits that block a hidden single).
    case pattern
    /// H: the houses or cages the step reasons about.
    case house
    case none
}

/// What the explain board draws in one cell.
struct ExplainCell: Equatable {
    /// Digit on the board before the step (0 = empty).
    var value: UInt8 = 0
    var isGiven: Bool = false
    /// The player's wrong digit, drawn red in an empty cell that shows no candidates (0 = none).
    var wrongDigit: UInt8 = 0
    /// The digit this step places, drawn large in the accent colour (0 = none).
    var placing: UInt8 = 0
    var fill: ExplainFill = ExplainFill.none
    /// Not involved in the step: digits at `Theme.explainDimOpacity`.
    var dimmed: Bool = false
    /// Engine candidates drawn in this cell (only in cells the step involves).
    var candidates: UInt16 = 0
    /// Kept candidates: accent, bold.
    var kept: UInt16 = 0
    /// Eliminated candidates: red with a stroke.
    var struck: UInt16 = 0
}

/// Everything the explain board draws for one position: 81 cells and the cages outlined in the accent colour.
struct ExplainScene: Equatable {
    var cells: [ExplainCell]
    /// Indices into `Puzzle.cages`.
    var outlined: [Int]
    /// Cells named by the board's accessibility label (targets first, then pattern cells).
    var spoken: [Int]
    /// 笼间组合 only (COPY-E5-E6-FINAL §5.3, Q-E6-5): the other cage («另一个笼子»), outlined dashed in the accent colour;
    /// the changed cage («这个笼子») stays in `outlined`. [] on every other scene, which then draws exactly as before.
    var secondaryOutlined: [Int] = []

    /// Plain board: digits of `values`, givens marked, optional wrong digits in red; nothing dimmed.
    static func plain(values: [UInt8], givens: [Bool], wrong: [Int], wrongValues: [UInt8]) -> ExplainScene {
        var cells: [ExplainCell] = [ExplainCell](repeating: ExplainCell(), count: 81)
        for i in 0..<81 {
            cells[i].value = i < values.count ? values[i] : 0
            cells[i].isGiven = i < givens.count ? givens[i] : false
        }
        for w in wrong where w >= 0 && w < 81 {
            cells[w].value = 0
            cells[w].wrongDigit = w < wrongValues.count ? wrongValues[w] : 0
            cells[w].fill = ExplainFill.wrong
        }
        return ExplainScene(cells: cells, outlined: [], spoken: wrong)
    }

    /// The board before `step` with the step's roles. A hidden single's blockers are the digits of
    /// `evidence.blockers` (one per house the sentence names, PLAN-e4 §4.2).
    static func make(step: SolveStep, board: BoardSnapshot, givens: [Bool], wrong: [Int], wrongValues: [UInt8],
                     cages: [Cage], evidence: StepEvidence) -> ExplainScene {
        var cells: [ExplainCell] = [ExplainCell](repeating: ExplainCell(), count: 81)
        let values: [UInt8] = board.values.count == 81 ? board.values : [UInt8](repeating: 0, count: 81)
        let cands: [UInt16] = board.candidates.count == 81 ? board.candidates : [UInt16](repeating: 0, count: 81)
        for i in 0..<81 {
            cells[i].value = values[i]
            cells[i].isGiven = i < givens.count ? givens[i] : false
        }

        var targets: [Int] = []
        for p in step.placements where p.cell >= 0 && p.cell < 81 {
            targets.append(p.cell)
            cells[p.cell].placing = p.digit
        }
        if let trial = step.trial, trial.assumption.cell >= 0, trial.assumption.cell < 81 {
            targets.append(trial.assumption.cell)
        }
        var pattern: [Int] = []
        for c in step.cells where c >= 0 && c < 81 && !targets.contains(c) {
            pattern.append(c)
        }
        var houseCells: Set<Int> = []
        for h in step.houses {
            for c in h.cells {
                houseCells.insert(c)
            }
        }
        var outlined: [Int] = []
        for k in step.cages where k >= 0 && k < cages.count {
            outlined.append(k)
            for c in cages[k].cells where c >= 0 && c < 81 {
                houseCells.insert(c)
            }
        }
        var blockers: [Int] = []
        if step.technique == Technique.hiddenSingle {
            blockers = ExplainScene.blockerCells(evidence.blockers, values: values)
        }

        var involved: Set<Int> = houseCells
        for c in targets { involved.insert(c) }
        for c in pattern { involved.insert(c) }
        for c in blockers { involved.insert(c) }

        // Candidates: pattern cells (kept = the pattern digits), trial targets, cells that lose candidates.
        for c in pattern where values[c] == 0 {
            cells[c].candidates = cands[c]
            cells[c].kept = cands[c] & step.digits
        }
        for c in targets where cells[c].placing == 0 && values[c] == 0 {
            cells[c].candidates = cands[c]
        }
        for e in step.eliminations where e.cell >= 0 && e.cell < 81 && e.digit >= 1 && e.digit <= 9 {
            let bit: UInt16 = Board.bit(e.digit)
            involved.insert(e.cell)
            if values[e.cell] == 0 {
                cells[e.cell].candidates = cands[e.cell] | bit
                cells[e.cell].struck |= bit
            }
        }
        for c in 0..<81 {
            cells[c].kept &= ~cells[c].struck
        }

        // Fills, lowest priority first.
        for c in houseCells where c >= 0 && c < 81 {
            cells[c].fill = ExplainFill.house
        }
        for c in pattern { cells[c].fill = ExplainFill.pattern }
        for c in blockers { cells[c].fill = ExplainFill.pattern }
        for c in targets { cells[c].fill = ExplainFill.target }
        if let dead = step.trial?.deadCell, dead >= 0, dead < 81 {
            cells[dead].fill = ExplainFill.wrong
            involved.insert(dead)
            if values[dead] == 0 {
                cells[dead].candidates = cands[dead]
            }
        }

        // The player's wrong digits stay visible (red) where the engine shows nothing else.
        for w in wrong where w >= 0 && w < 81 {
            if values[w] == 0 && cells[w].candidates == 0 && cells[w].placing == 0 {
                cells[w].wrongDigit = w < wrongValues.count ? wrongValues[w] : 0
            }
        }
        for c in 0..<81 {
            cells[c].dimmed = !involved.contains(c)
        }
        var spoken: [Int] = targets
        for c in pattern where !spoken.contains(c) {
            spoken.append(c)
        }
        var scene: ExplainScene = ExplainScene(cells: cells, outlined: outlined, spoken: spoken)
        if step.technique == Technique.cageClash {
            scene.splitClashOutlines()
        }
        return scene
    }

    /// The player's wrong cells that are still empty on `values` (a trace snapshot). A later snapshot may already
    /// hold the right digit in a wrong cell (an earlier chapter placed it): that cell must show it, not the old
    /// wrong digit (APP-19 review B2).
    static func openWrong(_ wrong: [Int], values: [UInt8]) -> [Int] {
        var result: [Int] = []
        for w in wrong where w >= 0 && w < 81 {
            if w >= values.count || values[w] == 0 {
                result.append(w)
            }
        }
        return result
    }

    /// The answer card (APP-19, PLAN-explain-flow-v2 §2.2, D8): the plain board before the chapter's placing step,
    /// with the chapter's cell in the target fill and its digit drawn large in the accent colour; nothing dimmed.
    /// Wrong digits are drawn only in cells the snapshot still has empty (`openWrong`).
    static func goal(board: BoardSnapshot, cell: Int, digit: UInt8, givens: [Bool], wrong: [Int],
                     wrongValues: [UInt8]) -> ExplainScene {
        let openCells: [Int] = ExplainScene.openWrong(wrong, values: board.values)
        var scene: ExplainScene = ExplainScene.plain(values: board.values, givens: givens, wrong: openCells,
                                                     wrongValues: wrongValues)
        guard cell >= 0 && cell < 81 else { return scene }
        scene.cells[cell].value = 0
        scene.cells[cell].wrongDigit = 0
        scene.cells[cell].placing = digit
        scene.cells[cell].fill = ExplainFill.target
        scene.cells[cell].dimmed = false
        scene.spoken = [cell]
        return scene
    }

    /// Support cards of a chapter (APP-19, D8): the chapter's cell always has the target fill (also when a trial's
    /// dead cell is that cell: the accent fill wins on every card of the chapter, APP-19 review B4), is never dimmed
    /// and is named first. Its candidates (and a trial's candidate markings) stay as the step draws them.
    mutating func markGoal(_ cell: Int) {
        guard cell >= 0 && cell < cells.count else { return }
        cells[cell].fill = ExplainFill.target
        cells[cell].dimmed = false
        spoken.removeAll { (c: Int) -> Bool in c == cell }
        spoken.insert(cell, at: 0)
    }

    /// 笼间组合 (`step.cages` = [changed, other]): the first cage keeps the solid outline, the others move to
    /// `secondaryOutlined` (dashed). Explain board, demo figures and the 两个笼子抢数 practice board alike.
    mutating func splitClashOutlines() {
        guard outlined.count >= 2 else { return }
        secondaryOutlined = Array(outlined.dropFirst())
        outlined = [outlined[0]]
    }

    /// The cells of the blocker houses that hold the blocking digit, ascending.
    private static func blockerCells(_ blockers: [HouseDigits], values: [UInt8]) -> [Int] {
        var result: [Int] = []
        for blocker in blockers {
            for c in blocker.house.cells where blocker.digits.contains(values[c]) && !result.contains(c) {
                result.append(c)
            }
        }
        return result.sorted()
    }
}

/// One card of an explanation (APP-19, PLAN-explain-flow-v2 §2.1): the mistake card, a chapter's answer card (only
/// when the chapter has support steps), or one of the chapter's step cards (its support steps, oldest first, then the
/// step that places the digit). `chapter` indexes `ExplainData.chapters`, `step` the trace; `ordinal` is 1...`count`
/// and `count` = support steps + 1.
enum ExplainCard: Equatable {
    case mistake
    case goal(chapter: Int)
    case step(chapter: Int, step: Int, ordinal: Int, count: Int)

    /// The chapter of the card (nil for the mistake card).
    var chapter: Int? {
        switch self {
        case .mistake:
            return nil
        case .goal(let chapter):
            return chapter
        case .step(let chapter, _, _, _):
            return chapter
        }
    }
}

/// A card VoiceOver was told about: the load (`ExplainModel.loadKey` when it was loaded) and the card index.
struct AnnouncedCard: Equatable {
    let load: Int
    let position: Int
}

/// The evidence of one position of one trace (`ExplainModel`'s cache).
struct EvidenceCacheEntry {
    let key: Int
    let position: Int
    let evidence: StepEvidence
}

/// State of explain mode (PLAN-teach §3.4, §3.7). Never saved (D9); dropped on close.
/// Since APP-19 (PLAN-explain-flow-v2 §2, §4) the explanation is a list of `cards`: the mistake card first (only from
/// the current board with wrong digits), then per chapter (one per placed digit) the answer card when the digit needs
/// earlier steps, those steps and the step that places it. `position` indexes `cards`; 提示 opens on card 0.
@MainActor
@Observable
final class ExplainModel {
    let puzzle: Puzzle
    /// Given flags of the 81 cells.
    let givens: [Bool]
    /// The player's digits when the mode was opened.
    let playerValues: [UInt8]
    /// Cells whose player digit is wrong, ascending.
    let wrongCells: [Int]
    /// UI-test hook (`-uitest-explain <Technique>`): open on the first card whose step uses this technique.
    let focus: Technique?

    /// Explaining from the givens (「从头讲」) instead of the current board.
    private(set) var fromGivens: Bool = false
    /// Changes whenever a new trace is needed (opening, source switch); drives `GameContent`'s `.task(id:)`.
    private(set) var loadKey: Int
    private(set) var data: ExplainData? = nil
    /// The cards of `data` ([] while loading).
    private(set) var cards: [ExplainCard] = []
    /// Index into `cards`.
    private(set) var position: Int = 0
    @ObservationIgnored private var loadedKey: Int = -1
    /// Evidence of the current step, computed once per (trace, position).
    @ObservationIgnored private var evidenceCache: EvidenceCacheEntry? = nil
    /// `focus` applies to the first trace only (a later 「从当前讲」 must not jump back to the givens).
    @ObservationIgnored private var pendingFocus: Technique?
    /// The card VoiceOver was last told about: (load, card index); nil = none yet (APP-18 review N1, APP-19
    /// re-review R1).
    @ObservationIgnored private var announced: AnnouncedCard? = nil
    /// Wrong cells the player corrected with 「填入」 in this explanation (APP-19 review B2), in order. Every card except
    /// the mistake card leaves their old wrong digit out: a snapshot from before the fill keeps the cell blank, a later
    /// one shows the placed digit. Cleared by a source switch; a new explanation starts empty.
    private(set) var correctedCells: [Int] = []

    /// `preloaded` (APP-18): an explanation of exactly `playerValues` that is already computed (the idle hint's), so it
    /// opens on card 0 with no spinner and `load()` has nothing to do. Ignored with a `focus` hook. The caller must
    /// only pass data computed from these 81 values (`GameModel.openExplain(focus:preloaded:)` checks).
    init(puzzle: Puzzle, playerValues: [UInt8], focus: Technique?, loadKey: Int, preloaded: ExplainData? = nil) {
        self.puzzle = puzzle
        var flags: [Bool] = []
        flags.reserveCapacity(81)
        for i in 0..<81 {
            flags.append(i < puzzle.givens.count && puzzle.givens[i] != 0)
        }
        self.givens = flags
        self.playerValues = playerValues
        switch Explainer.check(playerValues, puzzle: puzzle) {
        case .ok:
            self.wrongCells = []
        case .wrong(let cells):
            self.wrongCells = cells
        }
        self.focus = focus
        self.pendingFocus = focus
        self.loadKey = loadKey
        if let ready = preloaded, focus == nil {
            let list: [ExplainCard] = ExplainModel.cards(chapters: ready.chapters, mistake: !wrongCells.isEmpty)
            self.cards = list
            self.data = ready
            self.position = 0
            self.loadedKey = loadKey
        }
    }

    // MARK: - Cards

    /// The cards of `chapters` (PLAN-explain-flow-v2 §2.1): the mistake card first when `mistake`; per chapter the
    /// answer card only when it has support steps, then its support steps and its target, numbered 1...N.
    nonisolated static func cards(chapters: [ExplainChapter], mistake: Bool) -> [ExplainCard] {
        var result: [ExplainCard] = []
        if mistake {
            result.append(ExplainCard.mistake)
        }
        for (index, chapter) in chapters.enumerated() {
            let count: Int = chapter.support.count + 1
            if !chapter.support.isEmpty {
                result.append(ExplainCard.goal(chapter: index))
            }
            for (k, step) in chapter.support.enumerated() {
                result.append(ExplainCard.step(chapter: index, step: step, ordinal: k + 1, count: count))
            }
            result.append(ExplainCard.step(chapter: index, step: chapter.target, ordinal: count, count: count))
        }
        return result
    }

    /// The first card whose step uses `technique` (the `-uitest-explain` hook), nil if none.
    nonisolated static func cardIndex(of technique: Technique, in cards: [ExplainCard], trace: SolveTrace) -> Int? {
        for (index, card) in cards.enumerated() {
            if case .step(_, let step, _, _) = card, step >= 0, step < trace.steps.count,
               trace.steps[step].technique == technique {
                return index
            }
        }
        return nil
    }

    // MARK: - Loading

    var isLoading: Bool {
        return data == nil
    }

    /// Computes the trace for the current `loadKey` (no-op when it is already there, e.g. after a rotation recreated
    /// the views). Cancelled with the calling task.
    func load() async {
        let key: Int = loadKey
        if loadedKey == key && data != nil { return }
        let givensOnly: Bool = fromGivens
        let values: [UInt8]? = givensOnly ? nil : playerValues
        let first: ExplainData? = await ExplainLoader.load(puzzle: puzzle, values: values)
        guard var result = first, !Task.isCancelled, key == loadKey else { return }
        var useGivens: Bool = givensOnly
        let wanted: Technique? = pendingFocus
        if let technique = wanted, !givensOnly {
            let mistake: Bool = !wrongCells.isEmpty
            let here: [ExplainCard] = ExplainModel.cards(chapters: result.chapters, mistake: mistake)
            if ExplainModel.cardIndex(of: technique, in: here, trace: result.trace) == nil {
                // UI-test hook only: no card of the current board shows such a step; take the explanation from the
                // givens if one of its cards does.
                let alternative: ExplainData? = await ExplainLoader.load(puzzle: puzzle, values: nil)
                guard !Task.isCancelled, key == loadKey else { return }
                if let alt = alternative {
                    let there: [ExplainCard] = ExplainModel.cards(chapters: alt.chapters, mistake: false)
                    if ExplainModel.cardIndex(of: technique, in: there, trace: alt.trace) != nil {
                        result = alt
                        useGivens = true
                    }
                }
            }
        }
        fromGivens = useGivens
        loadedKey = key
        pendingFocus = nil
        let list: [ExplainCard] = ExplainModel.cards(chapters: result.chapters, mistake: hasMistakeCard)
        cards = list
        data = result
        position = initialPosition(list, trace: result.trace, focus: wanted)
    }

    /// Card 0 (the mistake card or chapter 1's first card, PLAN-explain-flow-v2 D4); the hook's card if it has one.
    private func initialPosition(_ list: [ExplainCard], trace: SolveTrace, focus wanted: Technique?) -> Int {
        if let technique = wanted, let index = ExplainModel.cardIndex(of: technique, in: list, trace: trace) {
            return index
        }
        return 0
    }

    /// The one path of the panel's VoiceOver announcements: true exactly once per shown card identity (the load and
    /// the card index), when data is there. The panel asks on appearing, on a position change and when loading
    /// ends, so a panel that mounts already loaded (the idle hint's preloaded explanation) announces card 0 once
    /// (APP-18 review N1), a focused load that changes both the position and the loading state announces its card
    /// once, a rebuilt panel (rotation) announces nothing again, and every ◀ ▶ ⏭ ✓ move announces the new card once
    /// (APP-19 re-review R1).
    func claimAnnouncement() -> Bool {
        guard data != nil, position >= 0, position < cards.count else { return false }
        let card: AnnouncedCard = AnnouncedCard(load: loadedKey, position: position)
        if announced == card { return false }
        announced = card
        return true
    }

    // MARK: - Position

    var hasMistakeCard: Bool {
        return !fromGivens && !wrongCells.isEmpty
    }

    /// Steps of the trace (not cards).
    var stepCount: Int {
        return data?.stepCount ?? 0
    }

    /// The current card (nil while loading or when there is none).
    var currentCard: ExplainCard? {
        guard data != nil, position >= 0, position < cards.count else { return nil }
        return cards[position]
    }

    var isMistakeCard: Bool {
        return currentCard == ExplainCard.mistake
    }

    /// The chapter of the current card (nil on the mistake card or while loading).
    var chapterIndex: Int? {
        return currentCard?.chapter
    }

    var currentChapter: ExplainChapter? {
        guard let d = data, let index = chapterIndex, index >= 0, index < d.chapters.count else { return nil }
        return d.chapters[index]
    }

    /// The digit of the current chapter: what the answer card names and what 「填入」 fills (nil on the mistake card).
    var chapterTarget: CellDigit? {
        guard let d = data, let chapter = currentChapter, chapter.target >= 0,
              chapter.target < d.trace.steps.count else { return nil }
        return d.trace.steps[chapter.target].placements.first
    }

    /// 「k/N」 of the current step card, only when its chapter has two or more steps (PLAN-explain-flow-v2 D5); nil on
    /// the mistake card, the answer card and one-step chapters.
    var counter: (ordinal: Int, count: Int)? {
        guard let card = currentCard else { return nil }
        if case .step(_, _, let ordinal, let count) = card, count >= 2 {
            return (ordinal, count)
        }
        return nil
    }

    /// Where ⏭ goes: the first card of the next chapter (from the mistake card: chapter 1); nil on the last chapter.
    var nextChapterCardIndex: Int? {
        guard data != nil, !cards.isEmpty else { return nil }
        let current: Int = chapterIndex ?? -1
        var index: Int = position + 1
        while index < cards.count {
            if let chapter = cards[index].chapter, chapter > current {
                return index
            }
            index += 1
        }
        return nil
    }

    /// The current step (nil on the mistake card, an answer card, while loading, or for an empty trace).
    var currentStep: SolveStep? {
        guard let d = data, let card = currentCard else { return nil }
        if case .step(_, let step, _, _) = card, step >= 0, step < d.trace.steps.count {
            return d.trace.steps[step]
        }
        return nil
    }

    /// The board the current card shows: before its step, before the chapter's placing step on an answer card, the
    /// start board on the mistake card.
    var currentBoard: BoardSnapshot? {
        guard let d = data, !d.boards.isEmpty else { return nil }
        var index: Int = 0
        if let card = currentCard {
            switch card {
            case .mistake:
                index = 0
            case .goal:
                index = currentChapter?.target ?? 0
            case .step(_, let step, _, _):
                index = step
            }
        }
        return d.boards[min(max(index, 0), d.boards.count - 1)]
    }

    /// The loaded trace has nothing to show (invalid start or no steps).
    var isUnavailable: Bool {
        guard let d = data else { return false }
        return d.trace.steps.isEmpty
    }

    var canGoBack: Bool {
        return data != nil && position > 0 && position < cards.count
    }

    var canGoForward: Bool {
        return data != nil && position + 1 < cards.count
    }

    func goBack() {
        guard canGoBack else { return }
        position -= 1
    }

    func goForward() {
        guard canGoForward else { return }
        position += 1
    }

    /// ⏭: the next chapter's first card.
    func goToNextDigit() {
        guard let index = nextChapterCardIndex else { return }
        position = index
    }

    /// After 「填入」: the next chapter's first card (PLAN-explain-flow-v2 §2.6); stays on the last chapter.
    func advanceAfterApply() {
        if let index = nextChapterCardIndex {
            position = index
        }
    }

    /// 「填入」 filled `cell` (APP-19 review B2): if the player had a wrong digit there, later cards stop drawing it.
    func noteCorrected(_ cell: Int) {
        guard wrongCells.contains(cell), !correctedCells.contains(cell) else { return }
        correctedCells.append(cell)
    }

    /// The wrong cells the current card may draw in red: all of them on the mistake card (unchanged, the list at
    /// open), else those not corrected with 「填入」 since (APP-19 review B2); none when explaining from the givens.
    var drawnWrongCells: [Int] {
        if fromGivens { return [] }
        if isMistakeCard || correctedCells.isEmpty { return wrongCells }
        let corrected: [Int] = correctedCells
        return wrongCells.filter { (c: Int) -> Bool in !corrected.contains(c) }
    }

    /// 「从头讲」 / 「从当前讲」: a new trace from the givens or from the current board.
    func toggleSource(newKey: Int) {
        fromGivens.toggle()
        correctedCells = []
        data = nil
        cards = []
        position = 0
        loadKey = newKey
    }

    // MARK: - Presentation

    var title: String {
        if data == nil {
            return S.explainTitle
        }
        if isMistakeCard {
            return S.explainMistakeTitle
        }
        if case .goal? = currentCard {
            return S.explainNextDigit
        }
        guard let step = currentStep else { return S.explainTitle }
        return S.techniqueName(step.technique, houses: step.houses)
    }

    /// Facts of the current step on the board before it (nil on the mistake card, an answer card or without a step).
    var currentEvidence: StepEvidence? {
        guard !isMistakeCard, let step = currentStep, let board = currentBoard else { return nil }
        if let cached = evidenceCache, cached.key == loadedKey, cached.position == position {
            return cached.evidence
        }
        let evidence: StepEvidence = StepEvidence.make(step: step, board: board, puzzle: puzzle)
        evidenceCache = EvidenceCacheEntry(key: loadedKey, position: position, evidence: evidence)
        return evidence
    }

    /// The answer card's sentence (nil on any other card).
    private func goalSentence(voice: S.ExplainVoice) -> String? {
        guard case .goal? = currentCard, let target = chapterTarget, let chapter = currentChapter else { return nil }
        return S.explainGoal(target.cell, digit: Int(target.digit), steps: chapter.stepCount, voice: voice)
    }

    var sentence: String {
        if isMistakeCard {
            return S.explainMistake(wrongCells)
        }
        if let goal = goalSentence(voice: S.ExplainVoice.visible) {
            return goal
        }
        guard let step = currentStep, let evidence = currentEvidence else { return S.explainUnavailable }
        return S.explainSentence(step, evidence: evidence, cages: puzzle.cages)
    }

    var spokenSentence: String {
        if isMistakeCard {
            return S.explainMistake(wrongCells)
        }
        if let goal = goalSentence(voice: S.ExplainVoice.spoken) {
            return goal
        }
        guard let step = currentStep, let evidence = currentEvidence else { return S.explainUnavailable }
        return S.explainSpokenSentence(step, evidence: evidence, cages: puzzle.cages)
    }

    var chips: [UInt16] {
        guard let step = currentStep, !isMistakeCard else { return [] }
        return S.explainChipCombos(step)
    }

    /// The lesson that teaches the current step's technique (teach E4b, PLAN-e4 §8.1): nil while loading, on the
    /// mistake card, on an answer card, without a step, or when no lesson lists the technique. Drives 「教学 ›」.
    var lessonEntry: LessonEntry? {
        guard !isLoading, !isMistakeCard, let step = currentStep else { return nil }
        return LessonCatalog.entry(for: step.technique)
    }

    /// What the board draws now.
    func scene(cages: [Cage]) -> ExplainScene {
        let wrong: [Int] = drawnWrongCells
        let target: CellDigit? = chapterTarget
        if case .goal? = currentCard, let goal = target, let board = currentBoard {
            return ExplainScene.goal(board: board, cell: goal.cell, digit: goal.digit, givens: givens, wrong: wrong,
                                     wrongValues: playerValues)
        }
        if let step = currentStep, let board = currentBoard {
            let evidence: StepEvidence = currentEvidence
                ?? StepEvidence.make(step: step, board: board, cages: cages)
            var scene: ExplainScene = ExplainScene.make(step: step, board: board, givens: givens, wrong: wrong,
                                                        wrongValues: playerValues, cages: cages, evidence: evidence)
            if let goal = target, step.placements.first != goal {
                scene.markGoal(goal.cell)
            }
            return scene
        }
        if let board = currentBoard {
            let openCells: [Int] = ExplainScene.openWrong(wrong, values: board.values)
            return ExplainScene.plain(values: board.values, givens: givens, wrong: openCells,
                                      wrongValues: playerValues)
        }
        let preview: [UInt8] = fromGivens ? puzzle.givens : playerValues
        return ExplainScene.plain(values: preview, givens: givens, wrong: wrong, wrongValues: playerValues)
    }
}
