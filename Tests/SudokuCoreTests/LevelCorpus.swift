import Foundation
import SudokuCore

/// Shipped levels, generated once per test process and shared by the tests that need them
/// (teach E0a goldens; later the E2 census and the E5 baked-census check).
///
/// Layout:
/// - `lists` holds one `LevelCorpus.List` per (mode, preset), in the fixed order
///   classic/easy, classic/medium, classic/hard, classic/expert, killer/easy, killer/medium,
///   killer/hard, killer/expert (`modes` x `presets`, mode outer).
/// - Each list holds levels 1...`levelsPerList` of `GenerationRequest(mode:, difficulty: .preset(preset),
///   source: .level(n))` through `PuzzleGenerator.generate`, in level order. A level for which
///   `generate` returned nil has no entry and is listed in `missingLevels` instead; tests that use
///   the corpus must fail when `missing` is not empty (the initialiser never calls XCTFail).
/// - `levelsPerList` is 300 (`LevelCatalog.levelCount`) on the Core job, SwiftPM and Linux
///   (2 x 4 x 300 = 2400 levels), and 5 on iOS (the 8-minute simulator unit-test step).
/// - Infinite and custom puzzles are never part of the corpus.
///
/// The first access generates everything (Core job: expected 1-2 minutes in release) and prints
/// one `[perf] level corpus <mode>/<preset>: ...` line per list and one total line.
enum LevelCorpus {

    /// One generated shipped level.
    struct Entry: Sendable {
        let mode: GameMode
        let preset: Preset
        /// 1-based level index.
        let level: Int
        let puzzle: Puzzle
        /// `Fingerprint.puzzle(puzzle)`.
        let fingerprint: UInt64
        /// `grade.level`, `grade.solved` and `grade.techniqueCounts` of the generated puzzle.
        let grade: Grade
        let inBand: Bool
    }

    /// Levels 1...`levelsPerList` of one (mode, preset).
    struct List: Sendable {
        let mode: GameMode
        let preset: Preset
        /// Generated levels in level order (without the missing ones).
        let entries: [Entry]
        /// Levels for which `PuzzleGenerator.generate` returned nil.
        let missingLevels: [Int]

        /// "<mode>/<preset>", e.g. "classic/easy".
        var label: String {
            return mode.rawValue + "/" + preset.rawValue
        }

        func entry(level: Int) -> Entry? {
            return entries.first { (e: Entry) -> Bool in e.level == level }
        }
    }

    /// Fixed mode order of `lists`.
    static let modes: [GameMode] = [.classic, .killer]
    /// Fixed preset order of `lists`.
    static let presets: [Preset] = [.easy, .medium, .hard, .expert]

    #if os(iOS)
    static let levelsPerList: Int = 5
    #else
    static let levelsPerList: Int = LevelCatalog.levelCount
    #endif

    /// All lists, generated on first access (Swift runs a static `let` initialiser once, thread-safely).
    static let lists: [List] = buildAll()

    /// The list of (mode, preset); nil only if the pair is not in `modes` x `presets`.
    static func list(mode: GameMode, preset: Preset) -> List? {
        return lists.first { (l: List) -> Bool in l.mode == mode && l.preset == preset }
    }

    /// One level, or nil if it is beyond `levelsPerList` or was not generated.
    static func entry(mode: GameMode, preset: Preset, level: Int) -> Entry? {
        guard let l = list(mode: mode, preset: preset) else { return nil }
        return l.entry(level: level)
    }

    /// Every generated entry, list by list in `lists` order.
    static var allEntries: [Entry] {
        var result: [Entry] = []
        for l in lists {
            result.append(contentsOf: l.entries)
        }
        return result
    }

    /// "<mode>/<preset>/<level>" for every level whose generation returned nil (empty when all exist).
    static var missing: [String] {
        var result: [String] = []
        for l in lists {
            for level in l.missingLevels {
                result.append(l.label + "/" + String(level))
            }
        }
        return result
    }

    // MARK: - Generation

    private static func buildAll() -> [List] {
        let start: Date = Date()
        var result: [List] = []
        for mode in modes {
            for preset in presets {
                result.append(buildList(mode: mode, preset: preset))
            }
        }
        let ms: Int = Int(Date().timeIntervalSince(start) * 1000)
        let count: Int = result.reduce(0) { (sum: Int, l: List) -> Int in sum + l.entries.count }
        print("[perf] level corpus total: \(count) levels in \(ms) ms (\(levelsPerList) per list)")
        return result
    }

    private static func buildList(mode: GameMode, preset: Preset) -> List {
        let start: Date = Date()
        var entries: [Entry] = []
        var missingLevels: [Int] = []
        var nodes: Int = 0
        for level in 1...levelsPerList {
            let request = GenerationRequest(mode: mode, difficulty: .preset(preset), source: .level(level))
            guard let gp = PuzzleGenerator.generate(request) else {
                missingLevels.append(level)
                continue
            }
            nodes += gp.workNodes
            let entry = Entry(mode: mode, preset: preset, level: level, puzzle: gp.puzzle,
                              fingerprint: Fingerprint.puzzle(gp.puzzle), grade: gp.grade, inBand: gp.inBand)
            entries.append(entry)
        }
        let ms: Int = Int(Date().timeIntervalSince(start) * 1000)
        print("[perf] level corpus \(mode.rawValue)/\(preset.rawValue): \(entries.count) levels in \(ms) ms, nodes \(nodes), missing \(missingLevels.count)")
        return List(mode: mode, preset: preset, entries: entries, missingLevels: missingLevels)
    }
}
