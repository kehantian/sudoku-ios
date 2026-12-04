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

/// The evidence of one position of one trace (`ExplainModel`'s cache).
struct EvidenceCacheEntry {
    let key: Int
    let position: Int
    let evidence: StepEvidence
}

/// State of explain mode (PLAN-teach §3.4, §3.7). Never saved (D9); dropped on close.
/// `position` -1 is the mistake card (only from the current board with wrong digits); 0..<stepCount are steps.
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
    /// UI-test hook (`-uitest-explain <Technique>`): open on the first step of this technique.
    let focus: Technique?

    /// Explaining from the givens (「从头讲」) instead of the current board.
    private(set) var fromGivens: Bool = false
    /// Changes whenever a new trace is needed (opening, source switch); drives `GameContent`'s `.task(id:)`.
    private(set) var loadKey: Int
    private(set) var data: ExplainData? = nil
    private(set) var position: Int = 0
    /// Where ▶ goes from the mistake card: the first placement (PLAN-teach §3.7).
    private(set) var openingIndex: Int = 0
    @ObservationIgnored private var loadedKey: Int = -1
    /// Evidence of the current step, computed once per (trace, position).
    @ObservationIgnored private var evidenceCache: EvidenceCacheEntry? = nil
    /// `focus` applies to the first trace only (a later 「从当前讲」 must not jump back to the givens).
    @ObservationIgnored private var pendingFocus: Technique?

    init(puzzle: Puzzle, playerValues: [UInt8], focus: Technique?, loadKey: Int) {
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
        if let technique = wanted, !givensOnly, result.trace.firstIndex(of: technique) == nil {
            // UI-test hook only: the current board has no such step; take the trace from the givens if it has one.
            let alternative: ExplainData? = await ExplainLoader.load(puzzle: puzzle, values: nil)
            guard !Task.isCancelled, key == loadKey else { return }
            if let alt = alternative, alt.trace.firstIndex(of: technique) != nil {
                result = alt
                useGivens = true
            }
        }
        fromGivens = useGivens
        loadedKey = key
        pendingFocus = nil
        data = result
        position = initialPosition(result, focus: wanted)
    }

    private func initialPosition(_ result: ExplainData, focus wanted: Technique?) -> Int {
        let trace: SolveTrace = result.trace
        let opening: Int = fromGivens ? 0 : (trace.nextPlacement(after: -1) ?? 0)
        openingIndex = min(max(opening, 0), max(0, trace.steps.count - 1))
        if let technique = wanted, let index = trace.firstIndex(of: technique) {
            return index
        }
        if hasMistakeCard {
            return -1
        }
        return openingIndex
    }

    // MARK: - Position

    var hasMistakeCard: Bool {
        return !fromGivens && !wrongCells.isEmpty
    }

    var stepCount: Int {
        return data?.stepCount ?? 0
    }

    var isMistakeCard: Bool {
        return position < 0 && hasMistakeCard
    }

    /// The current step (nil on the mistake card, while loading, or for an empty trace).
    var currentStep: SolveStep? {
        guard let d = data, position >= 0, position < d.trace.steps.count else { return nil }
        return d.trace.steps[position]
    }

    /// The board before the current step (or the start board).
    var currentBoard: BoardSnapshot? {
        guard let d = data, !d.boards.isEmpty else { return nil }
        let index: Int = min(max(position, 0), d.boards.count - 1)
        return d.boards[index]
    }

    /// The loaded trace has nothing to show (invalid start or no steps).
    var isUnavailable: Bool {
        guard let d = data else { return false }
        return d.trace.steps.isEmpty
    }

    private var firstPosition: Int {
        return hasMistakeCard ? -1 : 0
    }

    var canGoBack: Bool {
        return data != nil && stepCount > 0 && position > firstPosition
    }

    var canGoForward: Bool {
        return data != nil && stepCount > 0 && position < stepCount - 1
    }

    /// The step ⏭ jumps to: the next placement after the current position (from the mistake card: the opening).
    var nextDigitIndex: Int? {
        guard let d = data, stepCount > 0 else { return nil }
        if position < 0 {
            return openingIndex
        }
        return d.trace.nextPlacement(after: position)
    }

    func goBack() {
        guard canGoBack else { return }
        position -= 1
    }

    func goForward() {
        guard canGoForward else { return }
        if position < 0 {
            position = openingIndex
        } else {
            position += 1
        }
    }

    func goToNextDigit() {
        guard let index = nextDigitIndex, index >= 0, index < stepCount else { return }
        position = index
    }

    /// After 「填入」: one step on (PLAN-teach §3.7).
    func advanceAfterApply() {
        if position >= 0 && position < stepCount - 1 {
            position += 1
        }
    }

    /// 「从头讲」 / 「从当前讲」: a new trace from the givens or from the current board.
    func toggleSource(newKey: Int) {
        fromGivens.toggle()
        data = nil
        position = 0
        loadKey = newKey
    }

    // MARK: - Presentation

    /// The placement of the current step, if it is a placement step.
    var currentPlacement: CellDigit? {
        return currentStep?.placements.first
    }

    var title: String {
        if data == nil {
            return S.explainTitle
        }
        if isMistakeCard {
            return S.explainMistakeTitle
        }
        guard let step = currentStep else { return S.explainTitle }
        return S.techniqueName(step.technique, houses: step.houses)
    }

    /// Facts of the current step on the board before it (nil on the mistake card or without a step).
    var currentEvidence: StepEvidence? {
        guard !isMistakeCard, let step = currentStep, let board = currentBoard else { return nil }
        if let cached = evidenceCache, cached.key == loadedKey, cached.position == position {
            return cached.evidence
        }
        let evidence: StepEvidence = StepEvidence.make(step: step, board: board, puzzle: puzzle)
        evidenceCache = EvidenceCacheEntry(key: loadedKey, position: position, evidence: evidence)
        return evidence
    }

    var sentence: String {
        if isMistakeCard {
            return S.explainMistake(wrongCells)
        }
        guard let step = currentStep, let evidence = currentEvidence else { return S.explainUnavailable }
        return S.explainSentence(step, evidence: evidence, cages: puzzle.cages)
    }

    var spokenSentence: String {
        if isMistakeCard {
            return S.explainMistake(wrongCells)
        }
        guard let step = currentStep, let evidence = currentEvidence else { return S.explainUnavailable }
        return S.explainSpokenSentence(step, evidence: evidence, cages: puzzle.cages)
    }

    var chips: [UInt16] {
        guard let step = currentStep, !isMistakeCard else { return [] }
        return S.explainChipCombos(step)
    }

    /// The lesson that teaches the current step's technique (teach E4b, PLAN-e4 §8.1): nil while loading, on the
    /// mistake card, without a step, or when no lesson lists the technique. Drives the 「教学 ›」 chip.
    var lessonEntry: LessonEntry? {
        guard !isLoading, !isMistakeCard, let step = currentStep else { return nil }
        return LessonCatalog.entry(for: step.technique)
    }

    /// 1-based counter value (0 on the mistake card).
    var counterValue: Int {
        return isMistakeCard ? 0 : position + 1
    }

    /// What the board draws now.
    func scene(cages: [Cage]) -> ExplainScene {
        let wrong: [Int] = fromGivens ? [] : wrongCells
        if let step = currentStep, let board = currentBoard {
            let evidence: StepEvidence = currentEvidence
                ?? StepEvidence.make(step: step, board: board, cages: cages)
            return ExplainScene.make(step: step, board: board, givens: givens, wrong: wrong,
                                     wrongValues: playerValues, cages: cages, evidence: evidence)
        }
        if let board = currentBoard {
            return ExplainScene.plain(values: board.values, givens: givens, wrong: wrong, wrongValues: playerValues)
        }
        let preview: [UInt8] = fromGivens ? puzzle.givens : playerValues
        return ExplainScene.plain(values: preview, givens: givens, wrong: wrong, wrongValues: playerValues)
    }
}
