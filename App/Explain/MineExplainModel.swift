import Foundation
import Observation
import SudokuCore

// Minefield explain mode (minefield M7, plan §2.2, §3.2): the model, its cards and what the explain board draws.
// The views (`MineExplainPanel`, `MineExplainBoardView`) come with M7d; nothing here is a view.
//
// KT decisions of 2026-12-21:
// - Decision 1 = option B: routine 「雷已找齐，其余安全」 steps (`MineStep.isRoutine`) get no card. Cards are the mistake
//   card (if any) and one card per hint step (`MineTrace.hintSteps`). What the routine steps before a card concluded is
//   drawn on the board as light hollow rings (`MineExplainOrigin.routine`). 「填入」 writes the current hint step only.
// - Decision 2: the 「从头讲 / 从当前讲」 toggle stays (`fromGivens`, `toggleSource`); 「填入」 is hidden while told from
//   the open cells (`showsApply`).
// - The panel shows the technique name, the toggle, one sentence and ✕ ◀ ▶ ✓: there is no counter, legend, subtitle,
//   ⏭ or lesson link in this model.

/// Where a mark on the explain board comes from.
enum MineExplainOrigin: Equatable {
    /// The player's board: an open cell, a mark the player (or an earlier 「填入」) placed, or no mark at all.
    case board
    /// Concluded by an earlier hint step of this explanation and not on the player's board: a light accent bead or
    /// ring (「讲解推出的」).
    case hint
    /// Concluded safe by a routine step before the shown step and not on the player's board: a light hollow ring
    /// (decision 1 = option B).
    case routine
}

/// What the minefield explain board draws in one cell.
struct MineExplainCell: Equatable {
    /// The cell on the trace board before the step: an open cell's clue, a decided mark, or unknown.
    var kind: MineCellKind = MineCellKind.unknown
    /// How a `.mine` / `.safe` kind is drawn (`.board` for clues and unknown cells).
    var origin: MineExplainOrigin = MineExplainOrigin.board
    /// The mark this step concludes here, drawn as a preview bead or ring (`.unknown` = none).
    var preview: MineMark = MineMark.unknown
    /// The player's wrong mark, drawn red with a slash in a cell that shows nothing else (`.unknown` = none).
    var wrongMark: MineMark = MineMark.unknown
    var fill: ExplainFill = ExplainFill.none
    /// Not involved in the step: drawn at `Theme.explainDimOpacity`.
    var dimmed: Bool = false
}

/// Everything the minefield explain board and its rails draw for one card.
struct MineExplainScene: Equatable {
    /// 81 cells.
    var cells: [MineExplainCell]
    /// Cells the reasoning lands on (`MineStep.region`), outlined dashed; [] when the step has none.
    var outline: [Int]
    /// 27 flags in `Board.units` order (rows, columns, boxes): the unit is a premise of the step (or the constraint a
    /// trial breaks). The rails keep these segments and dim the others; all true on a card without a step.
    var unitEmphasis: [Bool]
    /// 27 mine counts in `Board.units` order, of the board this card shows (the trace board before the step, not
    /// the player's raw marks: wrong marks never count), so the rails agree with the sentence.
    var unitCounts: [Int]
    /// Cells named by the board's accessibility label: the conclusions first, then the clue cells of the premises.
    var spoken: [Int]

    /// Rail emphasis of the nine rows (top to bottom).
    var rowEmphasis: [Bool] {
        return Array(unitEmphasis[0..<9])
    }

    /// Rail emphasis of the nine columns (left to right).
    var columnEmphasis: [Bool] {
        return Array(unitEmphasis[9..<18])
    }

    /// Emphasis of the nine boxes (the box dial is covered by the panel in M7; kept for completeness).
    var boxEmphasis: [Bool] {
        return Array(unitEmphasis[18..<27])
    }

    /// Cells drawn as the light hollow rings of routine steps, ascending.
    var routineRings: [Int] {
        var result: [Int] = []
        for i in 0..<cells.count where cells[i].origin == MineExplainOrigin.routine {
            result.append(i)
        }
        return result
    }

    /// Cells that show a conclusion preview, ascending.
    var previews: [Int] {
        var result: [Int] = []
        for i in 0..<cells.count where cells[i].preview != MineMark.unknown {
            result.append(i)
        }
        return result
    }

    /// The marks of `marks` (the board to show) as cells. `shown` = what is on the player's board (open cells and
    /// right marks); a decided cell that `shown` does not have was concluded by the explanation: by a routine step
    /// when it is safe and listed in `routine`, else by an earlier hint step.
    private static func baseCells(marks: [MineMark], shown: [MineMark], routine: [Int],
                                  board: MinefieldBoard) -> [MineExplainCell] {
        var cells: [MineExplainCell] = [MineExplainCell](repeating: MineExplainCell(), count: 81)
        let routineSet: Set<Int> = Set(routine)
        for i in 0..<81 {
            if board.open.contains(i) {
                let clue: Int = i < board.clues.count ? Int(board.clues[i]) : 0
                cells[i].kind = MineCellKind.clue(clue)
                continue
            }
            let mark: MineMark = i < marks.count ? marks[i] : MineMark.unknown
            let onBoard: MineMark = i < shown.count ? shown[i] : MineMark.unknown
            switch mark {
            case .unknown:
                cells[i].kind = MineCellKind.unknown
            case .mine:
                cells[i].kind = MineCellKind.mine
                if onBoard != mark {
                    cells[i].origin = MineExplainOrigin.hint
                }
            case .safe:
                cells[i].kind = MineCellKind.safe
                if onBoard != mark {
                    cells[i].origin = routineSet.contains(i) ? MineExplainOrigin.routine : MineExplainOrigin.hint
                }
            }
        }
        return cells
    }

    private static func counts(_ marks: [MineMark]) -> [Int] {
        guard marks.count == 81 else { return [Int](repeating: 0, count: 27) }
        return MineRules.unitMarkCounts(marks)
    }

    private static func mark(of value: UInt8) -> MineMark {
        return MineMark(rawValue: value) ?? MineMark.unknown
    }

    /// A card without a step (the mistake card, loading, nothing to explain): the board `marks`, nothing dimmed, every
    /// rail segment kept, the player's wrong marks `wrong` red (their values from `wrongValues`, the D25 encoding)
    /// wherever the board shows no mark.
    static func plain(marks: [MineMark], shown: [MineMark], routine: [Int] = [], board: MinefieldBoard, wrong: [Int],
                      wrongValues: [UInt8]) -> MineExplainScene {
        var cells: [MineExplainCell] = baseCells(marks: marks, shown: shown, routine: routine, board: board)
        var spoken: [Int] = []
        for w in wrong where w >= 0 && w < 81 && cells[w].kind == MineCellKind.unknown {
            cells[w].wrongMark = w < wrongValues.count ? mark(of: wrongValues[w]) : MineMark.unknown
            cells[w].fill = ExplainFill.wrong
            spoken.append(w)
        }
        return MineExplainScene(cells: cells, outline: [], unitEmphasis: [Bool](repeating: true, count: 27),
                                unitCounts: counts(marks), spoken: spoken)
    }

    /// The board before `step` (`marks`) with the step's roles (plan §2.2):
    /// - a unit premise fills its nine cells `.house` and keeps its rail segment;
    /// - a clue premise fills the clue cell `.pattern` and its neighbours `.house`;
    /// - the conclusions are `.target` with a preview mark; `region` is outlined;
    /// - a trial: the assumed cell is the target; a broken clue's cell is `.wrong` (red) with its neighbours `.house`,
    ///   a broken unit is `.house` and keeps its rail segment; a reveal has the target only;
    /// - every other cell is dimmed.
    /// `shown` and `routine` as in `baseCells`; `wrong` are the player's wrong marks still to draw (red, only where
    /// the board shows no mark and the step concludes nothing).
    static func make(step: MineStep, marks: [MineMark], shown: [MineMark], routine: [Int], board: MinefieldBoard,
                     wrong: [Int], wrongValues: [UInt8]) -> MineExplainScene {
        var cells: [MineExplainCell] = baseCells(marks: marks, shown: shown, routine: routine, board: board)
        var emphasis: [Bool] = [Bool](repeating: false, count: 27)
        var houseCells: Set<Int> = []
        var patternCells: [Int] = []
        var redCells: [Int] = []

        func use(_ premise: MinePremise, broken: Bool) {
            switch premise.ref {
            case .unit(let house):
                let u: Int = house.unitIndex
                if u >= 0 && u < 27 {
                    emphasis[u] = true
                }
                for c in house.cells {
                    houseCells.insert(c)
                }
            case .clue(let cell):
                guard cell >= 0 && cell < 81 else { return }
                if broken {
                    redCells.append(cell)
                } else if !patternCells.contains(cell) {
                    patternCells.append(cell)
                }
                for c in MineGeometry.neighbors8[cell] {
                    houseCells.insert(c)
                }
            }
        }
        for premise in step.premises {
            use(premise, broken: false)
        }
        if let trial = step.trial {
            use(trial.broken, broken: true)
        }

        var targets: [Int] = []
        for c in step.mines where c >= 0 && c < 81 && !board.open.contains(c) {
            cells[c].preview = MineMark.mine
            targets.append(c)
        }
        for c in step.safes where c >= 0 && c < 81 && !board.open.contains(c) {
            cells[c].preview = MineMark.safe
            targets.append(c)
        }
        targets.sort()
        let outline: [Int] = step.region.filter { (c: Int) -> Bool in c >= 0 && c < 81 }.sorted()

        var involved: Set<Int> = houseCells
        for c in patternCells { involved.insert(c) }
        for c in redCells { involved.insert(c) }
        for c in targets { involved.insert(c) }
        for c in outline { involved.insert(c) }

        // Fills, lowest priority first.
        for c in houseCells where c >= 0 && c < 81 {
            cells[c].fill = ExplainFill.house
        }
        for c in patternCells { cells[c].fill = ExplainFill.pattern }
        for c in targets { cells[c].fill = ExplainFill.target }
        for c in redCells { cells[c].fill = ExplainFill.wrong }

        for w in wrong where w >= 0 && w < 81 {
            if cells[w].kind == MineCellKind.unknown && cells[w].preview == MineMark.unknown {
                cells[w].wrongMark = w < wrongValues.count ? mark(of: wrongValues[w]) : MineMark.unknown
            }
        }
        for c in 0..<81 {
            cells[c].dimmed = !involved.contains(c)
        }
        var spoken: [Int] = targets
        for c in patternCells.sorted() where !spoken.contains(c) {
            spoken.append(c)
        }
        for c in redCells where !spoken.contains(c) {
            spoken.append(c)
        }
        return MineExplainScene(cells: cells, outline: outline, unitEmphasis: emphasis, unitCounts: counts(marks),
                                spoken: spoken)
    }
}

/// One card of a minefield explanation: the mistake card, or the card of one hint step (`step` indexes
/// `MineTrace.steps`; routine steps have no card).
enum MineExplainCard: Equatable {
    case mistake
    case step(Int)
}

/// State of the minefield explain mode (M7). Never saved; dropped on close. The counterpart of `ExplainModel`, with
/// the same loading, announcement and source-toggle rules; `position` indexes `cards` and 提示 opens on card 0.
@MainActor
@Observable
final class MineExplainModel {
    let board: MinefieldBoard
    /// The player's 81 values when the mode was opened (D25: 0 undecided, 1 mine, 2 safe; open cells hold 2).
    let playerValues: [UInt8]
    /// Cells whose mark was wrong when the mode was opened, ascending.
    let wrongCells: [Int]

    /// Explaining from the open cells only (「从头讲」) instead of the current board.
    private(set) var fromGivens: Bool = false
    /// Changes whenever a new trace is needed (opening, source switch); drives the game screen's `.task(id:)`.
    private(set) var loadKey: Int
    private(set) var data: MineExplainData? = nil
    /// The cards of `data` ([] while loading).
    private(set) var cards: [MineExplainCard] = []
    /// Index into `cards`.
    private(set) var position: Int = 0
    /// Wrong cells the player corrected with 「填入」 in this explanation, in order: every card except the mistake card
    /// stops drawing their old wrong mark. Cleared by a source switch.
    private(set) var correctedCells: [Int] = []
    /// Every cell 「填入」 wrote in this explanation (now on the player's board as a hinted right mark), in order.
    /// Cleared by a source switch.
    private(set) var appliedCells: [Int] = []
    @ObservationIgnored private var loadedKey: Int = -1
    /// The card VoiceOver was last told about (load, card index); nil = none yet.
    @ObservationIgnored private var announced: AnnouncedCard? = nil

    /// `preloaded` (the idle hint's, M7e): an explanation of exactly `playerValues` that is already computed, so the
    /// mode opens on card 0 with no spinner. The caller must only pass data computed from these 81 values
    /// (`GameModel.openMineExplain(preloaded:)` checks).
    init(board: MinefieldBoard, playerValues: [UInt8], loadKey: Int, preloaded: MineExplainData? = nil) {
        self.board = board
        self.playerValues = playerValues
        switch MineExplainer.check(playerValues, board: board) {
        case .ok:
            self.wrongCells = []
        case .wrong(let cells):
            self.wrongCells = cells
        }
        self.loadKey = loadKey
        if let ready = preloaded {
            self.cards = MineExplainModel.cards(hintSteps: ready.hintSteps, mistake: !wrongCells.isEmpty)
            self.data = ready
            self.position = 0
            self.loadedKey = loadKey
        }
    }

    // MARK: - Cards

    /// The mistake card first when `mistake`, then one card per hint step (decision 1 = option B).
    nonisolated static func cards(hintSteps: [Int], mistake: Bool) -> [MineExplainCard] {
        var result: [MineExplainCard] = []
        if mistake {
            result.append(MineExplainCard.mistake)
        }
        for k in hintSteps {
            result.append(MineExplainCard.step(k))
        }
        return result
    }

    // MARK: - Loading

    var isLoading: Bool {
        return data == nil
    }

    /// Computes the trace for the current `loadKey` (no-op when it is already there). Cancelled with the calling
    /// task.
    func load() async {
        let key: Int = loadKey
        if loadedKey == key && data != nil { return }
        let values: [UInt8]? = fromGivens ? nil : playerValues
        let loaded: MineExplainData? = await ExplainLoader.loadMine(board: board, values: values)
        guard let result = loaded, !Task.isCancelled, key == loadKey else { return }
        loadedKey = key
        cards = MineExplainModel.cards(hintSteps: result.hintSteps, mistake: hasMistakeCard)
        data = result
        position = 0
    }

    /// The one path of the panel's VoiceOver announcements (as `ExplainModel.claimAnnouncement`): true exactly once
    /// per shown card identity (the load and the card index), when data is there.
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

    /// The current card (nil while loading or when there is none).
    var currentCard: MineExplainCard? {
        guard data != nil, position >= 0, position < cards.count else { return nil }
        return cards[position]
    }

    var isMistakeCard: Bool {
        return currentCard == MineExplainCard.mistake
    }

    /// Index into `MineTrace.steps` of the current card's hint step (nil on the mistake card or while loading).
    var currentStepIndex: Int? {
        guard let d = data, case .step(let k)? = currentCard, k >= 0, k < d.trace.steps.count else { return nil }
        return k
    }

    /// The current hint step (nil on the mistake card or while loading).
    var currentStep: MineStep? {
        guard let d = data, let k = currentStepIndex else { return nil }
        return d.trace.steps[k]
    }

    /// The marks the current card shows: the trace board before its step; the start board on the mistake card.
    var currentBoard: [MineMark]? {
        guard let d = data else { return nil }
        return d.board(before: currentStepIndex ?? 0)
    }

    /// The loaded explanation has nothing to show: no hint step and no mistake card (an invalid board, or nothing
    /// left to deduce).
    var isUnavailable: Bool {
        return data != nil && cards.isEmpty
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

    /// After 「填入」: the next card; stays on the last one.
    func advanceAfterApply() {
        if canGoForward {
            position += 1
        }
    }

    /// 「填入」 wrote the answers of `cells`: they are on the player's board from now on, and those that carried a
    /// wrong mark stop being drawn red on every card except the mistake card.
    func noteApplied(_ cells: [Int]) {
        for cell in cells where cell >= 0 && cell < 81 {
            if !appliedCells.contains(cell) {
                appliedCells.append(cell)
            }
            if wrongCells.contains(cell) && !correctedCells.contains(cell) {
                correctedCells.append(cell)
            }
        }
    }

    /// The wrong marks the current card may draw in red: all of them on the mistake card (the list at open), else
    /// those not corrected with 「填入」 since; none when explaining from the open cells.
    var drawnWrongCells: [Int] {
        if fromGivens { return [] }
        if isMistakeCard || correctedCells.isEmpty { return wrongCells }
        let corrected: [Int] = correctedCells
        return wrongCells.filter { (c: Int) -> Bool in !corrected.contains(c) }
    }

    /// 「从头讲」 / 「从当前讲」 (decision 2): a new trace from the open cells or from the board at open. Going back to
    /// the current board is `GameModel.toggleExplainSource`'s job (a new model of the board as it is now).
    func toggleSource(newKey: Int) {
        fromGivens.toggle()
        correctedCells = []
        appliedCells = []
        data = nil
        cards = []
        position = 0
        loadKey = newKey
    }

    /// The panel shows the 「填入」 key: only when told from the current board (decision 2, as in Classic).
    var showsApply: Bool {
        return !fromGivens
    }

    /// The cells 「填入」 is about: every conclusion of the current hint step ([] on the mistake card, while loading
    /// and when told from the open cells). `GameModel.mineExplainApplyCells` keeps those that still need the answer.
    var applyCells: [Int] {
        guard !fromGivens, let step = currentStep else { return [] }
        return step.mines + step.safes
    }

    // MARK: - Presentation

    var title: String {
        if data == nil {
            return S.explainTitle
        }
        if isMistakeCard {
            return S.mineExplainMistakeTitle
        }
        guard let step = currentStep else { return S.explainTitle }
        return S.mineTechniqueName(step.technique)
    }

    var sentence: String {
        if isMistakeCard {
            return S.mineExplainMistake(wrongCells)
        }
        guard let step = currentStep else { return S.explainUnavailable }
        return S.mineExplainSentence(step, voice: S.ExplainVoice.visible)
    }

    var spokenSentence: String {
        if isMistakeCard {
            return S.mineExplainMistake(wrongCells, voice: S.ExplainVoice.spoken)
        }
        guard let step = currentStep else { return S.explainUnavailable }
        return S.mineExplainSentence(step, voice: S.ExplainVoice.spoken)
    }

    /// What is on the player's board as the explanation knows it: the open cells; from the current board also the
    /// player's right marks at open and the cells written with 「填入」 since. Wrong marks are not part of it.
    var shownMarks: [MineMark] {
        if fromGivens {
            return MineExplainer.startMarks(board, from: nil)
        }
        var marks: [MineMark] = MineExplainer.startMarks(board, from: playerValues)
        for cell in appliedCells where cell >= 0 && cell < marks.count {
            marks[cell] = board.mines.contains(cell) ? MineMark.mine : MineMark.safe
        }
        return marks
    }

    /// What the board and the rails draw now.
    var scene: MineExplainScene {
        let wrong: [Int] = drawnWrongCells
        let shown: [MineMark] = shownMarks
        if let d = data, let k = currentStepIndex {
            return MineExplainScene.make(step: d.trace.steps[k], marks: d.board(before: k), shown: shown,
                                         routine: d.routineSafes(before: k), board: board, wrong: wrong,
                                         wrongValues: playerValues)
        }
        let marks: [MineMark] = currentBoard ?? shown
        return MineExplainScene.plain(marks: marks, shown: shown, board: board, wrong: wrong,
                                      wrongValues: playerValues)
    }
}
