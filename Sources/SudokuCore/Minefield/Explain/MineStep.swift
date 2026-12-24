import Foundation

/// Minefield technique levels (plan §2.3, §2.4, D14, D15), in the style of `ClassicTechnique` / `KillerTechnique`.
/// They are the values of `Grade.level` for the minefield mode; `Grade` itself is reused unchanged
/// (`techniqueCounts` has 7 entries, index = level, index 0 unused).
public enum MineTechniqueLevel {
    /// L1 饱和: a constraint needs 0 more mines, or exactly as many as it has undecided cells.
    public static let saturation: Int = 1
    /// L2 包含: one constraint's undecided cells lie inside another's.
    public static let subset: Int = 2
    /// L3 交叠: two constraints share cells without either containing the other.
    public static let overlap: Int = 3
    /// L4 区域计数: 2 or 3 disjoint units of one kind inside 2 or 3 units of another kind.
    public static let region: Int = 4
    /// L5 排查: bounded case analysis over a window of at most `MineDeducer.maxCaseCells` cells.
    public static let cases: Int = 5
    /// L1–L5 are stuck (the generator rejects such puzzles).
    public static let beyond: Int = 6
    /// Highest graded level.
    public static let highest: Int = 5
}

/// What a recorded step did (plan §2.5). The first six are graded; `trial` and `reveal` are explain-only and never
/// part of a grade (D14).
public enum MineTechnique: String, Codable, Hashable, Sendable, CaseIterable {
    case unitSaturation
    case clueSaturation
    case subset
    case overlap
    case region
    case cases
    case trial
    case reveal

    /// The grading level (`MineTechniqueLevel`), nil for the explain-only `trial` and `reveal`.
    public var level: Int? {
        switch self {
        case .unitSaturation, .clueSaturation: return MineTechniqueLevel.saturation
        case .subset: return MineTechniqueLevel.subset
        case .overlap: return MineTechniqueLevel.overlap
        case .region: return MineTechniqueLevel.region
        case .cases: return MineTechniqueLevel.cases
        case .trial, .reveal: return nil
        }
    }

    /// Catalog key of the technique title (plan §2.6 `mine.technique.*`). Keys only: the strings themselves live
    /// in the App's catalog, not in Core.
    public var titleKey: String {
        switch self {
        case .unitSaturation, .clueSaturation: return "mine.technique.saturation"
        case .subset: return "mine.technique.subset"
        case .overlap: return "mine.technique.overlap"
        case .region: return "mine.technique.region"
        case .cases: return "mine.technique.cases"
        case .trial: return "mine.technique.trial"
        case .reveal: return "mine.technique.reveal"
        }
    }
}

/// Shape of a step within its technique (plan §2.5).
public enum MineStepVariant: String, Hashable, Sendable {
    /// Every conclusion is "safe".
    case allSafe
    /// Every conclusion is "mine".
    case allMines
    /// Both kinds of conclusion.
    case both
    /// L2: a clue's undecided cells lie inside a unit's (premises: clue, unit).
    case clueInUnit
    /// L2: a unit's undecided cells lie inside a clue's (premises: unit, clue).
    case unitInClue
    /// L2: one clue inside another (premises: inner, outer).
    case clueInClue
    /// L2: one unit inside another, e.g. a row's undecided cells inside a box (premises: inner, outer).
    case unitInUnit
    /// L4 with rows and boxes.
    case band
    /// L4 with columns and boxes.
    case stack
    /// L4 with rows and columns.
    case fish
}

/// One premise of a step: a constraint as it stood when the step was taken (plan §2.5).
public struct MinePremise: Hashable, Sendable {
    public let ref: MineConstraintRef
    /// `n` for a unit, the number for a clue.
    public let total: Int
    /// Cells of the constraint already decided as mines.
    public let knownMines: Int
    /// Undecided cells of the constraint, ascending.
    public let unknown: [Int]

    /// Mines still needed among `unknown`.
    public var remaining: Int { total - knownMines }

    public init(ref: MineConstraintRef, total: Int, knownMines: Int, unknown: [Int]) {
        self.ref = ref
        self.total = total
        self.knownMines = knownMines
        self.unknown = unknown
    }
}

/// Facts of an explain-only `trial` step (plan §2.3 试探, §2.6 `mine.explain.trial.*`): assuming `cell` is a mine
/// (or safe) and propagating with the graded techniques breaks the constraint `broken`, so the cell has the other
/// value.
public struct MineTrialFacts: Hashable, Sendable {
    /// The assumed cell.
    public let cell: Int
    /// True when the assumption was "mine" (the conclusion is then "safe").
    public let assumedMine: Bool
    /// Deduction steps applied after the assumption, including the one that broke a constraint (0 when the
    /// assumption itself broke it). Sentences say "顺着推 k 步" when this is positive.
    public let chainSteps: Int
    /// The broken constraint, as it stood in the assumed position.
    public let broken: MinePremise
    /// True when `broken` got too many mines (`remaining < 0`), false when it can no longer get enough.
    public let tooMany: Bool

    public init(cell: Int, assumedMine: Bool, chainSteps: Int, broken: MinePremise, tooMany: Bool) {
        self.cell = cell
        self.assumedMine = assumedMine
        self.chainSteps = chainSteps
        self.broken = broken
        self.tooMany = tooMany
    }
}

/// One deduction (plan §2.5). Every premise was on the board before the step (no support steps, D17); applying the
/// step decides `mines` and `safes`.
public struct MineStep: Hashable, Sendable {
    public let technique: MineTechnique
    public let variant: MineStepVariant
    /// The constraints the step uses, in sentence order: L1 one; L2 inner then outer; L3 A then B (A is the side whose
    /// own cells become safe when there is one); L4 the units of family P then those of family Q; L5 every constraint
    /// the case analysis needs (ascending constraint order: units first, then clues by cell). Trial and reveal: none.
    public let premises: [MinePremise]
    /// `premises[0..<firstGroup]` is the first group: 1 for L1, L2 and L3, |P| for L4, all premises for L5, 0 for
    /// trial and reveal.
    public let firstGroup: Int
    /// Cells this step decides as mines, ascending.
    public let mines: [Int]
    /// Cells this step decides as safe, ascending.
    public let safes: [Int]
    /// Cells the reasoning lands on, ascending: L2 the outer constraint's other cells, L3 the shared cells, L4 the
    /// cells of Q outside P, L5 the enumerated cells. Empty for L1, trial and reveal.
    public let region: [Int]
    /// Mines in `region`: exact for L2 and L4; the lower bound for L3 (`regionMaxMines` is the upper bound); -1 for
    /// L1, L5, trial and reveal.
    public let regionMines: Int
    /// Upper bound of the mines in `region` (equal to `regionMines` when exact); -1 where `regionMines` is -1.
    public let regionMaxMines: Int
    /// L5: number of feasible assignments of `region` under the premises; 0 for every other technique.
    public let arrangements: Int
    /// Trial facts (`technique == .trial` only).
    public let trial: MineTrialFacts?

    public init(technique: MineTechnique, variant: MineStepVariant, premises: [MinePremise], firstGroup: Int,
                mines: [Int], safes: [Int], region: [Int] = [], regionMines: Int = -1, regionMaxMines: Int = -1,
                arrangements: Int = 0, trial: MineTrialFacts? = nil) {
        self.technique = technique
        self.variant = variant
        self.premises = premises
        self.firstGroup = firstGroup
        self.mines = mines
        self.safes = safes
        self.region = region
        self.regionMines = regionMines
        self.regionMaxMines = regionMaxMines
        self.arrangements = arrangements
        self.trial = trial
    }

    /// True for a routine "整理步" (M7, decision 1 = option B): an L1 saturation step (`unitSaturation` or
    /// `clueSaturation`) that decides no mine, i.e. "every mine of this unit / clue is already found (or the clue is
    /// 0), so its other undecided cells are safe". Such steps stay in the trace, but they are not hint steps
    /// (`MineTrace.hintSteps`): hints and the idle hint skip them. A saturation step that decides mines, and every
    /// step of another technique (L2–L5, trial, reveal) whatever it concludes, is not routine.
    public var isRoutine: Bool {
        switch technique {
        case .unitSaturation, .clueSaturation:
            return mines.isEmpty
        case .subset, .overlap, .region, .cases, .trial, .reveal:
            return false
        }
    }

    /// Catalog key of the sentence that explains this step (plan §2.6). Keys only; the App (M7) owns the strings
    /// and fills the arguments from the step's structured data. The App does not need a string for every key:
    /// routine steps (`isRoutine`: `unit.safe`, `clue.zero`, `clue.safe`) get no card of their own, and L3 steps in
    /// real traces always conclude on both sides, so only `overlap.both` has its own wording (`overlap.safe` /
    /// `overlap.mines` are named here by shape only).
    public var templateKey: String {
        let shape: String
        if mines.isEmpty {
            shape = "safe"
        } else if safes.isEmpty {
            shape = "mines"
        } else {
            shape = "both"
        }
        switch technique {
        case .unitSaturation:
            return "mine.explain.unit." + shape
        case .clueSaturation:
            if let first = premises.first, first.total == 0 { return "mine.explain.clue.zero" }
            return "mine.explain.clue." + shape
        case .subset:
            return "mine.explain.subset." + shape
        case .overlap:
            return "mine.explain.overlap." + shape
        case .region:
            return "mine.explain.region." + shape
        case .cases:
            return "mine.explain.cases." + shape
        case .trial:
            if let trial = trial, !trial.assumedMine { return "mine.explain.trial.asSafe" }
            return "mine.explain.trial.asMine"
        case .reveal:
            return mines.isEmpty ? "mine.explain.reveal.safe" : "mine.explain.reveal.mine"
        }
    }
}
