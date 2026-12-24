import XCTest
import Foundation
import SudokuCore

/// Minefield technique ladder and grader (plan §7.1 `MineGraderTests`, §7.2 monotonicity, slice M3).
///
/// Technique fixtures: positions where L1…L(k−1) are stuck and the pinned step is the first step. They were found and
/// pinned with a line-by-line Python port of the grader (M3 prototype); the oracle (`MineStepOracle`) re-checks each
/// one independently. Dug puzzles: `MineGraderFixtures.dig`, levels and clue counts pinned from the same prototype.
/// Everything here runs by default and is deterministic; `[perf]` prints use small sizes unless
/// MINEFIELD_EXPERIMENTS=1.
final class MineGraderTests: XCTestCase {

    static var fullRun: Bool {
        return ProcessInfo.processInfo.environment["MINEFIELD_EXPERIMENTS"] == "1"
    }

    struct Fixture {
        let name: String
        let n: Int
        let picture: String
        let technique: MineTechnique
        let variant: MineStepVariant
        let mines: [Int]
        let safes: [Int]
        let premises: [MinePremise]
        let firstGroup: Int
        let region: [Int]
        let regionMines: Int
        let regionMaxMines: Int
        let arrangements: Int
    }

    static func P(_ ref: MineConstraintRef, _ total: Int, _ known: Int, _ unknown: [Int]) -> MinePremise {
        return MinePremise(ref: ref, total: total, knownMines: known, unknown: unknown)
    }

    /// Picture legend (`MineGraderFixtures.position`): digit open cell, `*` undecided mine, `.` undecided safe cell,
    /// `M` marked mine, `s` marked safe. L3 has no "allSafe"/"allMines" fixture: when L1 is stuck an overlap that
    /// makes one side's own cells safe always makes the other side's own cells mines (see the M3 report).
    static let fixtures: [Fixture] = [
        Fixture(name: "unitSaturation.allSafe", n: 2, picture: """
            .*2.1.*..
            ..*.*.1..
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            MM....2..
            ...*..2*.
            ..*..1.*.
            *.111*..1
            """,
                technique: .unitSaturation, variant: .allSafe, mines: [], safes: [47, 48, 49, 50, 52, 53],
                premises: [P(.unit(.row(5)), 2, 2, [47, 48, 49, 50, 52, 53])],
                firstGroup: 1, region: [], regionMines: -1, regionMaxMines: -1, arrangements: 0),
        Fixture(name: "unitSaturation.allMines", n: 2, picture: """
            s*2s1.*s.
            s.Ms*.1s.
            ss2.*3.s*
            s01*.*.s.
            2ss..2*s*
            MMssss2ss
            sss*s.2Ms
            .s*.s1s*s
            *s111*s.1
            """,
                technique: .unitSaturation, variant: .allMines, mines: [65], safes: [],
                premises: [P(.unit(.column(2)), 2, 1, [65])],
                firstGroup: 1, region: [], regionMines: -1, regionMaxMines: -1, arrangements: 0),
        Fixture(name: "clueSaturation.allSafe", n: 2, picture: """
            s*2s1.*s.
            s.Ms*.1s.
            ss2.*3.s*
            s01*.*.s.
            2ss..2*s*
            MMssss2ss
            sss*s.2Ms
            .sM.s1s*s
            *s111*s.1
            """,
                technique: .clueSaturation, variant: .allSafe, mines: [], safes: [66],
                premises: [P(.clue(cell: 74), 1, 1, [66])],
                firstGroup: 1, region: [], regionMines: -1, regionMaxMines: -1, arrangements: 0),
        Fixture(name: "clueSaturation.allMines", n: 2, picture: """
            .*2.1.*..
            ..*.*.1..
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            **....2..
            ...*..2*.
            ..*..1.*.
            *.111*..1
            """,
                technique: .clueSaturation, variant: .allMines, mines: [45, 46], safes: [],
                premises: [P(.clue(cell: 36), 2, 0, [45, 46])],
                firstGroup: 1, region: [], regionMines: -1, regionMaxMines: -1, arrangements: 0),
        Fixture(name: "clueZero", n: 2, picture: """
            .*2.1.*..
            ..*.*.1..
            ..2.*3..*
            .01*.*...
            2....2*.*
            **....2..
            ...*..2*.
            ..*..1.*.
            *.111*..1
            """,
                technique: .clueSaturation, variant: .allSafe, mines: [], safes: [18, 19, 27, 37, 38],
                premises: [P(.clue(cell: 28), 0, 0, [18, 19, 27, 37, 38])],
                firstGroup: 1, region: [], regionMines: -1, regionMaxMines: -1, arrangements: 0),
        Fixture(name: "subset.clueInUnit", n: 2, picture: """
            .*2s1.*..
            ..*s*.1..
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            MMssss2ss
            ...*..2*.
            .s*..1.*.
            *.111*..1
            """,
                technique: .subset, variant: .clueInUnit, mines: [], safes: [0, 9],
                premises: [P(.clue(cell: 2), 2, 0, [1, 10, 11]),
                      P(.unit(.box(0)), 2, 0, [0, 1, 9, 10, 11])],
                firstGroup: 1, region: [0, 9], regionMines: 0, regionMaxMines: 0, arrangements: 0),
        Fixture(name: "subset.unitInClue", n: 2, picture: """
            s*2s1.*s.
            s.Ms*.1s.
            ss2.*3.s*
            s01*.*ss.
            2ss..2Ms*
            MMssss2ss
            sssMss2Ms
            ssMss1sMs
            Ms111Mss1
            """,
                technique: .subset, variant: .unitInClue, mines: [], safes: [5, 14],
                premises: [P(.unit(.column(6)), 2, 1, [6, 24]),
                      P(.clue(cell: 15), 1, 0, [5, 6, 14, 24])],
                firstGroup: 1, region: [5, 14], regionMines: 0, regionMaxMines: 0, arrangements: 0),
        Fixture(name: "subset.clueInClue", n: 2, picture: """
            s*2s1.*..
            s.Ms*.1..
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            MMssss2ss
            .s.*..2*.
            .s*..1.*.
            *s111*..1
            """,
                technique: .subset, variant: .clueInClue, mines: [], safes: [67],
                premises: [P(.clue(cell: 74), 1, 0, [65, 66]),
                      P(.clue(cell: 75), 1, 0, [65, 66, 67])],
                firstGroup: 1, region: [67], regionMines: 0, regionMaxMines: 0, arrangements: 0),
        Fixture(name: "subset.unitInUnit", n: 2, picture: """
            s*2s1.*..
            s.Ms*.1s.
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            MMssss2ss
            .s.*s.2Ms
            .s*.s1s*s
            *s111*s.1
            """,
                technique: .subset, variant: .unitInUnit, mines: [], safes: [7, 25, 34, 43],
                premises: [P(.unit(.box(8)), 2, 1, [70, 79]),
                      P(.unit(.column(7)), 2, 1, [7, 25, 34, 43, 70, 79])],
                firstGroup: 1, region: [7, 25, 34, 43], regionMines: 0, regionMaxMines: 0, arrangements: 0),
        Fixture(name: "overlap.both", n: 2, picture: """
            s*2s1.*..
            s.*s*.1..
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            MMssss2ss
            ...*..2*.
            .s*..1.*.
            *.111*..1
            """,
                technique: .overlap, variant: .both, mines: [11], safes: [55, 73],
                premises: [P(.unit(.column(1)), 2, 1, [1, 10, 55, 73]),
                      P(.unit(.box(0)), 2, 0, [1, 10, 11])],
                firstGroup: 1, region: [1, 10], regionMines: 1, regionMaxMines: 1, arrangements: 0),
        Fixture(name: "region.band", n: 3, picture: """
            .*MssMsss
            sMs.*ssMs
            sss.s*MMs
            *.**..sss
            ss.sM.*.*
            M..Mss*..
            *...s.s**
            s*Ms*....
            .ssM.*.s*
            """,
                technique: .region, variant: .band, mines: [], safes: [38, 41, 46, 47],
                premises: [P(.unit(.row(0)), 3, 2, [0, 1]),
                      P(.unit(.row(3)), 3, 0, [27, 28, 29, 30, 31, 32]),
                      P(.unit(.box(0)), 3, 2, [0, 1]),
                      P(.unit(.box(3)), 3, 1, [27, 28, 29, 38, 46, 47]),
                      P(.unit(.box(4)), 3, 2, [30, 31, 32, 41])],
                firstGroup: 2, region: [38, 41, 46, 47], regionMines: 0, regionMaxMines: 0, arrangements: 0),
        Fixture(name: "region.stack", n: 3, picture: """
            MssMsssMs
            *.s.*s.M.
            .Ms.sM.s*
            *..sMs..*
            .s**.sM.s
            ..Ms*sM..
            s*sssM*.s
            sMMssMsss
            .ssMss.*M
            """,
                technique: .region, variant: .stack, mines: [], safes: [15, 24, 33, 34, 43, 52],
                premises: [P(.unit(.column(5)), 3, 3, []),
                      P(.unit(.column(8)), 3, 1, [17, 26, 35, 53]),
                      P(.unit(.box(2)), 3, 2, [15, 17, 24, 26]),
                      P(.unit(.box(5)), 3, 2, [33, 34, 35, 43, 52, 53])],
                firstGroup: 2, region: [15, 24, 33, 34, 43, 52], regionMines: 0, regionMaxMines: 0, arrangements: 0),
        Fixture(name: "region.fish", n: 3, picture: """
            *.sssMssM
            .s*s*.ssM
            sM..*sMss
            .*sssMMss
            sss..*sMM
            MsMsMssss
            MssMssMss
            sMsMsssMs
            ssM*s.sMs
            """,
                technique: .region, variant: .fish, mines: [], safes: [9],
                premises: [P(.unit(.row(0)), 3, 2, [0, 1]),
                      P(.unit(.row(3)), 3, 2, [27, 28]),
                      P(.unit(.column(0)), 3, 2, [0, 9, 27]),
                      P(.unit(.column(1)), 3, 2, [1, 28])],
                firstGroup: 2, region: [9], regionMines: 0, regionMaxMines: 0, arrangements: 0),
        Fixture(name: "cases.allSafe", n: 2, picture: """
            .*2.1.*..
            ..*.*.1..
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            MMssss2ss
            ...*..2*.
            ..*..1.*.
            *.111*..1
            """,
                technique: .cases, variant: .allSafe, mines: [], safes: [64],
                premises: [P(.unit(.row(7)), 2, 0, [63, 64, 65, 66, 67, 69, 70, 71]),
                      P(.clue(cell: 60), 2, 0, [59, 61, 69, 70]),
                      P(.clue(cell: 68), 1, 0, [58, 59, 67, 69, 77, 78]),
                      P(.clue(cell: 74), 1, 0, [64, 65, 66, 73]),
                      P(.clue(cell: 75), 1, 0, [65, 66, 67])],
                firstGroup: 5, region: [58, 59, 63, 64, 65, 66, 67, 69, 70, 71, 77], regionMines: -1, regionMaxMines: -1, arrangements: 15),
        Fixture(name: "cases.allMines", n: 2, picture: """
            s1*2.1.*s
            1..*2*sss
            *.....M21
            ....2*s3M
            ....*sssM
            **.3.s0ss
            ..**21sss
            123.*..*s
            .*....*.s
            """,
                technique: .cases, variant: .allMines, mines: [12], safes: [],
                premises: [P(.unit(.row(1)), 2, 0, [10, 11, 12, 14]),
                      P(.clue(cell: 1), 1, 0, [2, 10, 11]),
                      P(.clue(cell: 3), 2, 0, [2, 4, 11, 12]),
                      P(.clue(cell: 5), 1, 0, [4, 6, 14])],
                firstGroup: 4, region: [2, 4, 10, 11, 12, 14], regionMines: -1, regionMaxMines: -1, arrangements: 3),
        Fixture(name: "cases.both", n: 2, picture: """
            s*2s1.*..
            s.Ms*.1s.
            ss2.*3..*
            s01*.*...
            2ss..2*.*
            MMssss2ss
            .s.*..2*.
            .s*.s1.*.
            *s111*s.1
            """,
                technique: .cases, variant: .both, mines: [61], safes: [58, 62, 69, 71],
                premises: [P(.unit(.row(8)), 2, 0, [72, 77, 79]),
                      P(.unit(.box(8)), 2, 0, [61, 62, 69, 70, 71, 79]),
                      P(.clue(cell: 60), 2, 0, [59, 61, 69, 70]),
                      P(.clue(cell: 68), 1, 0, [58, 59, 69, 77]),
                      P(.clue(cell: 80), 1, 0, [70, 71, 79])],
                firstGroup: 5, region: [58, 59, 61, 62, 69, 70, 71, 77, 79], regionMines: -1, regionMaxMines: -1, arrangements: 2),    ]

    /// Dug puzzles (n, seed, dig maxLevel) with the grade level and clue count of the Python prototype.
    struct Dug {
        let n: Int
        let seed: UInt64
        let maxLevel: Int
        let level: Int
        let clues: Int
    }

    static let dugList: [Dug] = {
        let all: [Dug] = [
            Dug(n: 1, seed: 1000, maxLevel: 5, level: 5, clues: 10),
            Dug(n: 1, seed: 1001, maxLevel: 4, level: 3, clues: 9),
            Dug(n: 2, seed: 2000, maxLevel: 5, level: 5, clues: 16),
            Dug(n: 2, seed: 2001, maxLevel: 4, level: 3, clues: 14),
            Dug(n: 2, seed: 2003, maxLevel: 3, level: 2, clues: 12),
            Dug(n: 3, seed: 3000, maxLevel: 5, level: 5, clues: 18),
            Dug(n: 3, seed: 3001, maxLevel: 4, level: 3, clues: 16),
            Dug(n: 3, seed: 3003, maxLevel: 5, level: 5, clues: 15),
        ]
        #if os(iOS)
        return [all[1], all[2], all[4]]
        #else
        return all
        #endif
    }()

    /// The dug boards, computed once per test process.
    static let dugBoards: [(dug: Dug, board: MinefieldBoard)] = dugList.map { dug in
        (dug: dug, board: MineGraderFixtures.dig(n: dug.n, seed: dug.seed, maxLevel: dug.maxLevel))
    }

    // MARK: - Metadata

    func testLevelsAndTechniqueMetadata() {
        XCTAssertEqual(MineTechniqueLevel.saturation, 1)
        XCTAssertEqual(MineTechniqueLevel.subset, 2)
        XCTAssertEqual(MineTechniqueLevel.overlap, 3)
        XCTAssertEqual(MineTechniqueLevel.region, 4)
        XCTAssertEqual(MineTechniqueLevel.cases, 5)
        XCTAssertEqual(MineTechniqueLevel.beyond, 6)
        XCTAssertEqual(MineTechniqueLevel.highest, 5)
        let levels: [MineTechnique: Int?] = [
            .unitSaturation: 1, .clueSaturation: 1, .subset: 2, .overlap: 3, .region: 4, .cases: 5,
            .trial: nil, .reveal: nil,
        ]
        XCTAssertEqual(MineTechnique.allCases.count, 8)
        for t in MineTechnique.allCases {
            XCTAssertEqual(t.level, levels[t] ?? nil, "\(t)")
            XCTAssertTrue(t.titleKey.hasPrefix("mine.technique."))
        }
        XCTAssertEqual(MineTechnique.unitSaturation.titleKey, MineTechnique.clueSaturation.titleKey)
        XCTAssertEqual(MineTechnique(rawValue: "cases"), .cases)
    }

    func testFullyOpenSpecsGradeL1() {
        for n in 1...3 {
            var rng = SplitMix64(seed: UInt64(40 + n))
            let mines = MineLayoutSampler.sample(n: n, using: &rng)
            let spec = MineSpec(n: n, mines: mines, open: mines.complement)
            let grade = MineGrader.grade(spec)
            XCTAssertTrue(grade.solved)
            XCTAssertEqual(grade.level, 1)
            XCTAssertEqual(grade.techniqueCounts.count, 7)
            XCTAssertEqual(grade.techniqueCounts[1], 1, "one L1 scan decides every mine")
            // Known = the full answer: nothing left to do.
            let board = MinefieldBoard(n: n, mines: mines, open: .empty)
            let done = MineGrader.grade(board.spec, known: board.answer)
            XCTAssertEqual(done, Grade(level: 0, solved: true, techniqueCounts: Array(repeating: 0, count: 7)))
        }
    }

    // MARK: - Technique fixtures

    func testTechniqueFixtures() {
        var seen: [String] = []
        for f in MineGraderTests.fixtures {
            let parsed = MineGraderFixtures.position(f.picture, n: f.n)
            let board = parsed.board
            XCTAssertTrue(MineRules.isValidBoard(board), f.name)
            XCTAssertEqual(board.clues, parsed.picturedClues, "\(f.name): pictured clues match the mines")
            XCTAssertEqual(MineExplainer.check(parsed.values, board: board), .ok, "\(f.name): marks are right")
            guard let trace = MineExplainer.trace(board, from: parsed.values), let step = trace.steps.first else {
                XCTFail("\(f.name): no trace")
                continue
            }
            XCTAssertEqual(step.technique, f.technique, f.name)
            XCTAssertEqual(step.variant, f.variant, f.name)
            XCTAssertEqual(step.mines, f.mines, f.name)
            XCTAssertEqual(step.safes, f.safes, f.name)
            XCTAssertEqual(step.premises, f.premises, f.name)
            XCTAssertEqual(step.firstGroup, f.firstGroup, f.name)
            XCTAssertEqual(step.region, f.region, f.name)
            XCTAssertEqual(step.regionMines, f.regionMines, f.name)
            XCTAssertEqual(step.regionMaxMines, f.regionMaxMines, f.name)
            XCTAssertEqual(step.arrangements, f.arrangements, f.name)
            XCTAssertNil(step.trial, f.name)
            // Lower levels are stuck at this position; the step's own level makes progress.
            let known = MineGraderFixtures.known(parsed.values, board: board)
            let level = f.technique.level ?? 0
            if level > 1 {
                let lower = MineGrader.grade(board.spec, known: known, maxLevel: level - 1)
                XCTAssertFalse(lower.solved, f.name)
                XCTAssertEqual(lower.level, MineTechniqueLevel.beyond, f.name)
                XCTAssertEqual(lower.techniqueCounts, Array(repeating: 0, count: 7), "\(f.name): stuck at once")
            }
            let own = MineGrader.grade(board.spec, known: known, maxLevel: level)
            XCTAssertGreaterThanOrEqual(own.techniqueCounts[level], 1, f.name)
            // The whole trace from the position passes the oracle.
            let report = MineStepOracle.check(trace, board: board)
            XCTAssertEqual(report.failures, [], f.name)
            XCTAssertEqual(trace.outcome, .solved, f.name)
            seen.append("\(f.technique.rawValue)/\(f.variant.rawValue)")
        }
        // Coverage: L1 unit and clue (both shapes and a 0 clue), the four L2 forms, L3, the three L4 forms, L5 in
        // all three shapes.
        for key in ["unitSaturation/allSafe", "unitSaturation/allMines", "clueSaturation/allSafe",
                    "clueSaturation/allMines", "subset/clueInUnit", "subset/unitInClue", "subset/clueInClue",
                    "subset/unitInUnit", "overlap/both", "region/band", "region/stack", "region/fish",
                    "cases/allSafe", "cases/allMines", "cases/both"] {
            XCTAssertTrue(seen.contains(key), key)
        }
        XCTAssertTrue(MineGraderTests.fixtures.contains { $0.name == "clueZero" && $0.premises.first?.total == 0 })
    }

    // MARK: - Dug puzzles, levels and uniqueness

    func testDugPuzzlesAreGradedAndUnique() {
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            XCTAssertTrue(MineRules.isValidBoard(board), tag)
            let grade = MineGrader.grade(board.spec)
            XCTAssertTrue(grade.solved, tag)
            XCTAssertLessThanOrEqual(grade.level, dug.maxLevel, tag)
            XCTAssertEqual(grade.level, dug.level, "\(tag): level of the prototype")
            XCTAssertEqual(board.open.count, dug.clues, "\(tag): clue count of the prototype")
            XCTAssertEqual(grade.techniqueCounts.count, 7, tag)
            XCTAssertEqual(grade.techniqueCounts[6], 0, tag)
            // Solved by sound techniques means unique: both counters agree.
            let count = MineSolver.count(board.spec, limit: 2)
            XCTAssertEqual(count.count, 1, tag)
            XCTAssertFalse(count.capped, tag)
            XCTAssertEqual(count.first, board.mines, tag)
            if dug.n == 1 {
                XCTAssertEqual(MineN1Layouts.matching(board.spec).count, 1, "\(tag): exhaustive N=1 filter")
            }
            // Dug to the limit: closing any further open cell is beyond `maxLevel` (single pass is minimal).
            for cell in board.open.cells.prefix(4) {
                let weaker = MineSpec(n: board.n, mines: board.mines, open: board.open.removing(cell))
                XCTAssertFalse(MineGrader.grade(weaker, maxLevel: dug.maxLevel).solved, "\(tag): cell \(cell)")
            }
        }
    }

    // MARK: - maxLevel

    func testMaxLevelLadder() {
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            let full = MineGrader.grade(board.spec)
            for k in 0...6 {
                let g = MineGrader.grade(board.spec, maxLevel: k)
                if k >= full.level {
                    // (b) allowing more never changes a solved grade.
                    XCTAssertEqual(g, full, "\(tag) k=\(k)")
                } else {
                    XCTAssertFalse(g.solved, "\(tag) k=\(k)")
                    XCTAssertEqual(g.level, MineTechniqueLevel.beyond, "\(tag) k=\(k)")
                    for level in (max(k, 0) + 1)..<7 {
                        XCTAssertEqual(g.techniqueCounts[level], 0, "\(tag) k=\(k) uses only allowed levels")
                    }
                }
            }
        }
        XCTAssertTrue(MineGraderTests.dugBoards.contains { MineGrader.grade($0.board.spec).level == 5 },
                      "an L5 puzzle is covered")
    }

    // MARK: - Budget

    func testBudgetExhaustionIsDeterministic() {
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            let start = 1 << 40
            var budget = start
            let full = MineGrader.grade(board.spec, budget: &budget)
            let used = start - budget
            XCTAssertTrue(full.solved, tag)
            XCTAssertGreaterThan(used, 0, tag)
            var again = start
            XCTAssertEqual(MineGrader.grade(board.spec, budget: &again), full, tag)
            XCTAssertEqual(again, budget, "\(tag): same work every run")
            // Exactly enough: solved with nothing left.
            var exact = used
            XCTAssertEqual(MineGrader.grade(board.spec, budget: &exact), full, tag)
            XCTAssertEqual(exact, 0, tag)
            // One unit short, or much less: beyond, unsolved, the same every run.
            for short in [used - 1, used / 2, 1, 0] {
                var b1 = short
                var b2 = short
                let g1 = MineGrader.grade(board.spec, budget: &b1)
                let g2 = MineGrader.grade(board.spec, budget: &b2)
                XCTAssertFalse(g1.solved, "\(tag) budget \(short)")
                XCTAssertEqual(g1.level, MineTechniqueLevel.beyond, "\(tag) budget \(short)")
                XCTAssertLessThan(b1, 0, "\(tag) budget \(short): exhausted")
                XCTAssertEqual(g1, g2, "\(tag) budget \(short)")
                XCTAssertEqual(b1, b2, "\(tag) budget \(short)")
            }
            var negative = -5
            XCTAssertFalse(MineGrader.grade(board.spec, budget: &negative).solved, tag)
            XCTAssertEqual(negative, -5, "\(tag): an exhausted budget does no work")
        }
    }

    // MARK: - Contradictions

    func testContradictoryKnownIsBeyond() {
        guard let first = MineGraderTests.dugBoards.first else {
            XCTFail("no dug board")
            return
        }
        let board = first.board
        var known = MineGraderFixtures.known(Array(repeating: 0, count: 81), board: board)
        let mine = board.mines.cells[0]
        known[mine] = .safe
        let wrong = MineGrader.grade(board.spec, known: known)
        XCTAssertFalse(wrong.solved)
        XCTAssertEqual(wrong.level, MineTechniqueLevel.beyond)
        known[mine] = .unknown
        if let safe = board.safes.subtracting(board.open).first {
            known[safe] = .mine
            XCTAssertFalse(MineGrader.grade(board.spec, known: known).solved)
        }
        // A spec without any solution (a corner clue of 4) is never "solved".
        let impossible = MineSpec(n: 1, open: MineBits(cells: [0]),
                                  clues: [4] + Array(repeating: Int8(-1), count: 80))
        XCTAssertFalse(MineGrader.grade(impossible).solved)
    }

    // MARK: - Monotonicity (plan §7.2)

    /// (a) adding right marks one at a time never makes the grade worse; (c) opening one more safe cell never makes
    /// it worse. Both follow from every technique being monotone (plan §2.3).
    func testMonotonicity() {
        for (dug, board) in MineGraderTests.dugBoards {
            let tag = "n=\(dug.n) seed=\(dug.seed)"
            let base = MineGrader.grade(board.spec)
            XCTAssertTrue(base.solved, tag)
            var rng = SplitMix64(seed: dug.seed ^ 0x5EED)
            var closed = board.open.complement.cells
            rng.shuffle(&closed)
            var known = MineGraderFixtures.known(Array(repeating: 0, count: 81), board: board)
            var previous = base
            for cell in closed.prefix(12) {
                known[cell] = board.mines.contains(cell) ? .mine : .safe
                let g = MineGrader.grade(board.spec, known: known)
                XCTAssertTrue(g.solved, "\(tag) +\(cell)")
                XCTAssertLessThanOrEqual(g.level, previous.level, "\(tag) +\(cell)")
                previous = g
            }
            for cell in closed.filter({ !board.mines.contains($0) }).prefix(6) {
                let opened = MineSpec(n: board.n, mines: board.mines, open: board.open.inserting(cell))
                let g = MineGrader.grade(opened)
                XCTAssertTrue(g.solved, "\(tag) open \(cell)")
                XCTAssertLessThanOrEqual(g.level, base.level, "\(tag) open \(cell)")
            }
        }
    }

    /// Larger seeded monotonicity sweep: 2 puzzles per n by default, 20 with MINEFIELD_EXPERIMENTS=1.
    func testMonotonicitySweep() {
        #if os(iOS)
        let perN = 1
        #else
        let perN = MineGraderTests.fullRun ? 20 : 2
        #endif
        var checked = 0
        for n in 1...3 {
            for k in 0..<perN {
                let seed = UInt64(77_000 + 100 * n + k)
                let board = MineGraderFixtures.dig(n: n, seed: seed, maxLevel: 4)
                let base = MineGrader.grade(board.spec)
                XCTAssertTrue(base.solved)
                var rng = SplitMix64(seed: seed)
                var closed = board.open.complement.cells
                rng.shuffle(&closed)
                var known = MineGraderFixtures.known(Array(repeating: 0, count: 81), board: board)
                for cell in closed.prefix(8) {
                    known[cell] = board.mines.contains(cell) ? .mine : .safe
                    let g = MineGrader.grade(board.spec, known: known)
                    XCTAssertTrue(g.solved, "seed \(seed) +\(cell)")
                    XCTAssertLessThanOrEqual(g.level, base.level, "seed \(seed) +\(cell)")
                    checked += 1
                }
            }
        }
        print("[minefield-exp] M3 monotonicity sweep: \(checked) marked positions checked")
    }

    // MARK: - [perf]

    func testGraderPerformancePrints() {
        for (dug, board) in MineGraderTests.dugBoards {
            var budget = MineGrader.unlimitedBudget
            let t0 = DispatchTime.now().uptimeNanoseconds
            let grade = MineGrader.grade(board.spec, budget: &budget)
            let t1 = DispatchTime.now().uptimeNanoseconds
            let used = MineGrader.unlimitedBudget - budget
            print("[perf] minefield grade n=\(dug.n) seed=\(dug.seed) level=\(grade.level) work=\(used) "
                  + "us=\((t1 - t0) / 1000)")
            XCTAssertTrue(grade.solved)
        }
    }
}
