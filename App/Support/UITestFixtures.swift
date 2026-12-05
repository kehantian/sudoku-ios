import Foundation
import SudokuCore

/// Deterministic game states for UI tests (`-uitest-fixture <name>`, PLAN 4.2).
/// Labelled as classic 简单 level 3 / killer 简单 level 2 (`infinite-almost`: classic 简单 infinite index 13;
/// `killer-almost`: killer 简单 level 2);
/// frozen clock (running with `-uitest-clock run`, teach E4b); never saved, unless `-uitest-record 1` builds them with
/// `persists: true` (PLAN-tabbar §6.1).
@MainActor
enum UITestFixtures {
    static let names: [String] = ["classic-progress", "classic-notes", "killer-progress", "classic-almost",
                                  "infinite-almost", "killer-almost", "classic-idle"]

    static func model(named name: String, app: AppModel) -> GameModel? {
        switch name {
        case "classic-progress":
            return classicProgress(app: app)
        case "classic-notes":
            return classicNotes(app: app)
        case "killer-progress":
            return killerProgress(app: app)
        case "classic-almost":
            return classicAlmost(app: app)
        case "infinite-almost":
            return infiniteAlmost(app: app)
        case "killer-almost":
            return killerAlmost(app: app)
        case "classic-idle":
            return classicIdle(app: app)
        default:
            return nil
        }
    }

    /// Cell index from 1-based row and column.
    private static func cell(_ row: Int, _ col: Int) -> Int {
        return (row - 1) * 9 + (col - 1)
    }

    /// Empty cells of the given 1-based rows, excluding `except`.
    private static func emptyCells(_ puzzle: Puzzle, rows: ClosedRange<Int>, except: [Int]) -> [Int] {
        var list: [Int] = []
        for row in rows {
            for col in 1...9 {
                let i = cell(row, col)
                if puzzle.givens[i] == 0 && !except.contains(i) {
                    list.append(i)
                }
            }
        }
        return list
    }

    private static func make(_ state: GameState, mode: GameMode, level: Int, elapsed: Int,
                             noteMode: Bool, selected: Int?, app: AppModel) -> GameModel {
        let request = AppModel.levelRequest(mode: mode, preset: Preset.easy, level: level)
        return GameModel(state: state, request: request, baseSeed: 0, startedAt: nil, elapsedSeconds: elapsed,
                         noteMode: noteMode, selected: selected, frozenClock: !app.config.runClock,
                         persists: app.config.recordFixtures, assisted: false, app: app)
    }

    /// Rows 1-4 filled except r2c2; r5c2 holds a wrong 5 (mistakes 1). Also the state of the `-uitest-save` slot.
    static func classicProgressState() -> GameState {
        let puzzle = SamplePuzzles.classicFixture
        var state = GameState(puzzle: puzzle)
        state.fillCorrect(emptyCells(puzzle, rows: 1...4, except: [cell(2, 2)]))
        state.setValue(5, at: cell(5, 2), countMistake: true)
        return state
    }

    /// APP-18: `classicProgressState` without the wrong 5 (rows 1-4 filled except r2c2, no mistake). Its next digit is
    /// the naked single r2c2 = 7 (chapter 1, no support step), the cell the idle hint names.
    static func classicIdleState() -> GameState {
        let puzzle = SamplePuzzles.classicFixture
        var state = GameState(puzzle: puzzle)
        state.fillCorrect(emptyCells(puzzle, rows: 1...4, except: [cell(2, 2)]))
        return state
    }

    /// Rows 1-2 filled; every empty cell of rows 4-6 carries its candidates as notes. Also the state of the
    /// `-uitest-infinite` classic 中等 slot.
    static func classicNotesState() -> GameState {
        let puzzle = SamplePuzzles.classicFixture
        var state = GameState(puzzle: puzzle)
        state.fillCorrect(emptyCells(puzzle, rows: 1...2, except: []))
        let noteCells = emptyCells(puzzle, rows: 4...6, except: [])
        for i in noteCells {
            let mask: UInt16 = state.candidates(at: i)
            state.setNotes(mask, at: i)
        }
        return state
    }

    /// Everything correct except r9c1 (solution 9); one hint used (r9c3).
    static func classicAlmostState() -> GameState {
        let puzzle = SamplePuzzles.classicFixture
        var state = GameState(puzzle: puzzle)
        _ = state.hint(preferred: cell(9, 3))
        state.fillCorrect(emptyCells(puzzle, rows: 1...9, except: [cell(9, 1), cell(9, 3)]))
        return state
    }

    /// `classicProgressState`; r5c4 (given 6) selected; 312 s.
    static func classicProgress(app: AppModel) -> GameModel {
        return make(classicProgressState(), mode: GameMode.classic, level: 3, elapsed: 312, noteMode: false,
                    selected: cell(5, 4), app: app)
    }

    /// `classicIdleState`; r5c4 (given 6) selected; 312 s (APP-18, `test23_IdleHint`).
    static func classicIdle(app: AppModel) -> GameModel {
        return make(classicIdleState(), mode: GameMode.classic, level: 3, elapsed: 312, noteMode: false,
                    selected: cell(5, 4), app: app)
    }

    /// `classicNotesState`; note mode on; r5c5 selected; 97 s.
    static func classicNotes(app: AppModel) -> GameModel {
        return make(classicNotesState(), mode: GameMode.classic, level: 3, elapsed: 97, noteMode: true,
                    selected: cell(5, 5), app: app)
    }

    /// Killer fixture: rows 1-3 filled; row 4 carries candidates as notes; r4c4 selected; 421 s.
    static func killerProgress(app: AppModel) -> GameModel {
        let puzzle = SamplePuzzles.killerFixture
        var state = GameState(puzzle: puzzle)
        state.fillCorrect(emptyCells(puzzle, rows: 1...3, except: []))
        let noteCells = emptyCells(puzzle, rows: 4...4, except: [])
        for i in noteCells {
            let mask: UInt16 = state.candidates(at: i)
            state.setNotes(mask, at: i)
        }
        return make(state, mode: GameMode.killer, level: 2, elapsed: 421, noteMode: false,
                    selected: cell(4, 4), app: app)
    }

    /// `classicAlmostState`; 754 s.
    static func classicAlmost(app: AppModel) -> GameModel {
        return make(classicAlmostState(), mode: GameMode.classic, level: 3, elapsed: 754, noteMode: false,
                    selected: nil, app: app)
    }

    /// `classicAlmostState` as classic 简单 infinite index 13 (`assisted: false` like every fixture, so the
    /// victory screen shows the seeded streak + 1); 754 s. Not persisted (the summary is a preview) unless
    /// `-uitest-record 1`.
    static func infiniteAlmost(app: AppModel) -> GameModel {
        let request = GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy),
                                        source: SeedSource.infinite(13))
        return GameModel(state: classicAlmostState(), request: request, baseSeed: 0, startedAt: nil,
                         elapsedSeconds: 754, noteMode: false, selected: nil, frozenClock: !app.config.runClock,
                         persists: app.config.recordFixtures, assisted: false, app: app)
    }

    /// Killer fixture with every cell correct except r9c9 (its solution digit is 9: the last digit of
    /// `SamplePuzzles.killerSolution`); no hint, no mistake; killer 简单 level 2; 402 s (APP-8). With
    /// `-uitest-progress 1` the seeded best of that level is 689 s, so finishing it beats an earlier best: a record with
    /// three stars (`test20_VictoryRecordAndMotion`).
    static func killerAlmost(app: AppModel) -> GameModel {
        let puzzle = SamplePuzzles.killerFixture
        var state = GameState(puzzle: puzzle)
        state.fillCorrect(emptyCells(puzzle, rows: 1...9, except: [cell(9, 9)]))
        return make(state, mode: GameMode.killer, level: 2, elapsed: 402, noteMode: false, selected: nil, app: app)
    }
}
