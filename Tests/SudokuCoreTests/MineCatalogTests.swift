import XCTest
import Foundation
import SudokuCore

/// Minefield M5b (plan §3.5, §6.3, §7.1 `MineCatalogTests`): the minefield levels and infinite streams go through
/// `LevelCatalog` / `InfiniteCatalog` with the D4 layout dedupe (`MineGenerator.layoutFingerprint`, retry limit
/// `MineTuning.dedupeMaxTries`), their seeds use the "minefield.v1" namespace, and the classic and killer catalogs are
/// unchanged. The large corpora need only layouts: equivalent puzzles must also have equivalent layouts.
/// Only the two routing fixtures below generate puzzles.
final class MineCatalogTests: XCTestCase {

    /// Indices of the N=1 (easy) infinite stream checked for distinctness: 2,000 per plan §7.1 on the Core job, fewer
    /// on the iOS simulator step (same pattern as `LevelCorpus`).
    #if os(iOS)
    static let easyStreamCount: Int = 500
    #else
    static let easyStreamCount: Int = 2000
    #endif

    private func layoutFingerprint(_ preset: Preset, _ seed: UInt64) -> UInt64 {
        return MineGenerator.layoutFingerprint(n: MineTuning.band(preset).n, baseSeed: seed)
    }

    private func sudokuFingerprint(_ seed: UInt64) -> UInt64 {
        return Fingerprint.solution(GridFiller.fill(SplitMix64(seed: seed)))
    }

    // MARK: - Seeds

    func testMinefieldSeedsUseTheMinefieldNamespace() {
        XCTAssertEqual(SeedDerivation.levelKey(mode: GameMode.minefield.seedName, difficultyKey: "easy", level: 1, sub: 0),
                       "sudoku-v1|minefield.v1|easy|1|0")
        for preset in Preset.allCases {
            for (level, sub) in [(1, 0), (7, 0), (300, 2)] {
                XCTAssertEqual(LevelCatalog.levelSeed(mode: .minefield, preset: preset, level: level, sub: sub),
                               MineTuning.levelSeed(difficultyKey: preset.rawValue, level: level, sub: sub),
                               "\(preset.rawValue) \(level) \(sub)")
            }
            for (index, sub) in [(1, 0), (5, 2)] {
                XCTAssertEqual(InfiniteCatalog.seed(mode: .minefield, difficultyKey: preset.rawValue, index: index,
                                                    sub: sub),
                               MineTuning.infiniteSeed(difficultyKey: preset.rawValue, index: index, sub: sub))
            }
            // Never the raw-value ("minefield") key and never a sudoku seed.
            let raw = SeedDerivation.baseSeed(forKey: SeedDerivation.levelKey(mode: "minefield",
                                                                             difficultyKey: preset.rawValue,
                                                                             level: 1, sub: 0))
            let seed = LevelCatalog.levelSeed(mode: .minefield, preset: preset, level: 1, sub: 0)
            XCTAssertNotEqual(seed, raw)
            for mode in GameMode.sudokuModes {
                XCTAssertNotEqual(seed, LevelCatalog.levelSeed(mode: mode, preset: preset, level: 1, sub: 0))
            }
        }
    }

    func testGeneratorSeedsComeFromTheCatalogs() {
        for preset in Preset.allCases {
            for level in [1, 9, 300] {
                let request = GenerationRequest(mode: .minefield, difficulty: .preset(preset), source: .level(level))
                let seeds = PuzzleGenerator.seeds(for: request)
                let resolved = LevelCatalog.baseSeed(mode: .minefield, preset: preset, level: level)
                XCTAssertEqual(seeds.baseSeed, resolved.seed, "\(preset.rawValue) level \(level)")
                XCTAssertEqual(seeds.subSeed, resolved.subSeed, "\(preset.rawValue) level \(level)")
                XCTAssertEqual(resolved.seed, MineTuning.levelSeed(difficultyKey: preset.rawValue, level: level,
                                                                   sub: resolved.subSeed))
            }
            let infinite = GenerationRequest(mode: .minefield, difficulty: .preset(preset), source: .infinite(12))
            let seeds = PuzzleGenerator.seeds(for: infinite)
            let resolved = InfiniteCatalog.baseSeed(mode: .minefield, difficulty: .preset(preset), index: 12)
            XCTAssertEqual(seeds.baseSeed, resolved.seed)
            XCTAssertEqual(seeds.subSeed, resolved.subSeed)
            XCTAssertEqual(resolved.seed, MineTuning.infiniteSeed(difficultyKey: preset.rawValue, index: 12,
                                                                  sub: resolved.subSeed))
        }
        // Level 1 has nothing to collide with: sub-seed 0, the M5a seed.
        let first = LevelCatalog.baseSeed(mode: .minefield, preset: .easy, level: 1)
        XCTAssertEqual(first.subSeed, 0)
        XCTAssertEqual(first.seed, MineTuning.levelSeed(difficultyKey: "easy", level: 1, sub: 0))
        // Custom levels and random games keep sub-seed 0 in the minefield namespace.
        let custom = Difficulty.customMinefield(MinefieldCustom(mines: 2, clues: 26, maxTechnique: 4))
        let customLevel = PuzzleGenerator.seeds(for: GenerationRequest(mode: .minefield, difficulty: custom,
                                                                       source: .level(3)))
        XCTAssertEqual(customLevel.baseSeed, MineTuning.levelSeed(difficultyKey: "custom-n2-c26-t4", level: 3, sub: 0))
        XCTAssertEqual(customLevel.subSeed, 0)
        let random = PuzzleGenerator.seeds(for: GenerationRequest(mode: .minefield, difficulty: .preset(.hard),
                                                                  source: .random(0xBEEF)))
        XCTAssertEqual(random.baseSeed, MineTuning.randomSeed(difficultyKey: "hard", randomSeed: 0xBEEF))
        XCTAssertEqual(random.subSeed, 0)
    }

    /// The first easy collisions in minefield.v1. A generator that always uses sub-seed zero would otherwise
    /// agree with the catalog for all the requests sampled in testGeneratorSeedsComeFromTheCatalogs.
    func testGeneratorUsesRetriedSeeds() throws {
        let cases: [(SeedSource, UInt64)] = [
            (.level(40), MineTuning.levelSeed(difficultyKey: "easy", level: 40, sub: 1)),
            (.infinite(3), MineTuning.infiniteSeed(difficultyKey: "easy", index: 3, sub: 1))
        ]
        for (source, expected) in cases {
            let request = GenerationRequest(mode: .minefield, difficulty: .preset(.easy), source: source)
            let seeds = PuzzleGenerator.seeds(for: request)
            XCTAssertEqual(seeds.subSeed, 1)
            XCTAssertEqual(seeds.baseSeed, expected)
            let generated = try XCTUnwrap(PuzzleGenerator.generate(request, isCancelled: { false }))
            XCTAssertEqual(generated.subSeed, 1)
            XCTAssertEqual(generated.baseSeed, expected)
            let board = try XCTUnwrap(MinefieldBoard(puzzle: generated.puzzle))
            XCTAssertEqual(board.mines, MineGenerator.layout(n: 1, baseSeed: expected))
        }
    }

    // MARK: - Levels

    /// Every preset's 300 levels have pairwise different D4 layout classes, each level takes the smallest sub-seed
    /// whose layout class is new (below the retry limit), and the catalog's fingerprint set is exactly theirs.
    func testMinefieldLevelsAreDeterministicAndUniqueWithinEachPreset() {
        let start = Date()
        var union = Set<UInt64>()
        for preset in Preset.allCases {
            let count = LevelCatalog.levelCount
            let ks = LevelCatalog.subSeeds(mode: .minefield, preset: preset, through: count)
            XCTAssertEqual(ks.count, count)
            XCTAssertEqual(LevelCatalog.subSeeds(mode: .minefield, preset: preset, through: count), ks, "memoised")
            var seen = Set<UInt64>()
            var advanced = 0
            for level in 1...count {
                let k = ks[level - 1]
                XCTAssertGreaterThanOrEqual(k, 0)
                XCTAssertLessThan(k, MineTuning.dedupeMaxTries, "\(preset.rawValue) level \(level)")
                // Every smaller sub-seed repeats an earlier level's layout class.
                for smaller in 0..<k {
                    let seed = LevelCatalog.levelSeed(mode: .minefield, preset: preset, level: level, sub: smaller)
                    XCTAssertTrue(seen.contains(layoutFingerprint(preset, seed)),
                                  "\(preset.rawValue) level \(level) sub \(smaller)")
                }
                if k > 0 { advanced += 1 }
                let resolved = LevelCatalog.baseSeed(mode: .minefield, preset: preset, level: level)
                XCTAssertEqual(resolved.subSeed, k)
                let fp = layoutFingerprint(preset, resolved.seed)
                XCTAssertFalse(seen.contains(fp), "\(preset.rawValue) level \(level) repeats a layout class")
                seen.insert(fp)
            }
            XCTAssertEqual(seen.count, count, preset.rawValue)
            XCTAssertEqual(LevelCatalog.fingerprints(mode: .minefield, preset: preset), seen, preset.rawValue)
            print("[catalog] minefield \(preset.rawValue) levels 1-\(count): \(advanced) with sub-seed > 0")
            union.formUnion(seen)
        }
        // N differs between easy, medium and hard/expert, so those never collide; hard and expert (both N=3) are
        // checked here as well.
        let all = LevelCatalog.allFingerprints(mode: .minefield)
        XCTAssertEqual(all, union)
        XCTAssertEqual(all.count, 4 * LevelCatalog.levelCount)
        XCTAssertEqual(LevelCatalog.allFingerprints(mode: .minefield), all, "memoised value is stable")
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        print("[perf] minefield level catalog 4 x 300: \(ms) ms")
    }

    func testMinefieldLayoutsFollowTheirPresetBand() {
        for preset in Preset.allCases {
            let n = MineTuning.band(preset).n
            for level in [1, 150, 300] {
                let seed = LevelCatalog.baseSeed(mode: .minefield, preset: preset, level: level).seed
                let mines = MineGenerator.layout(n: n, baseSeed: seed)
                XCTAssertTrue(MineRules.isValidLayout(mines, n: n), "\(preset.rawValue) level \(level)")
                XCTAssertEqual(MineGenerator.layoutFingerprint(n: n, baseSeed: seed), MineFingerprint.layout(mines))
            }
        }
    }

    // MARK: - Infinite streams

    func testMinefieldInfiniteStreamsAreDistinctAndAvoidTheLevels() {
        let start = Date()
        let levels = LevelCatalog.allFingerprints(mode: .minefield)
        for preset in Preset.allCases {
            let count = preset == .easy ? MineCatalogTests.easyStreamCount : 300
            let difficulty = Difficulty.preset(preset)
            let ks = InfiniteCatalog.subSeeds(mode: .minefield, difficulty: difficulty, through: count)
            XCTAssertEqual(ks.count, count)
            var fps = Set<UInt64>()
            for index in 1...count {
                XCTAssertLessThan(ks[index - 1], MineTuning.dedupeMaxTries)
                let seed = InfiniteCatalog.seed(mode: .minefield, difficultyKey: preset.rawValue, index: index,
                                                sub: ks[index - 1])
                if index <= 300 {
                    let resolved = InfiniteCatalog.baseSeed(mode: .minefield, difficulty: difficulty, index: index)
                    XCTAssertEqual(resolved.subSeed, ks[index - 1])
                    XCTAssertEqual(resolved.seed, seed)
                }
                fps.insert(layoutFingerprint(preset, seed))
            }
            XCTAssertEqual(fps.count, count, "minefield/\(preset.rawValue) repeats a layout class")
            XCTAssertTrue(fps.isDisjoint(with: levels), "minefield/\(preset.rawValue) repeats a level")
            let last = InfiniteCatalog.baseSeed(mode: .minefield, difficulty: difficulty, index: count)
            XCTAssertEqual(last.subSeed, ks[count - 1])
        }

        // A custom stream is keyed by its parameters and deduped with its own N.
        let custom = MinefieldCustom(mines: 1, clues: 30, maxTechnique: 2)
        let difficulty = Difficulty.customMinefield(custom)
        XCTAssertEqual(InfiniteCatalog.streamKey(mode: .minefield, difficulty: difficulty), "minefield/custom-n1-c30-t2")
        let ks = InfiniteCatalog.subSeeds(mode: .minefield, difficulty: difficulty, through: 200)
        var fps = Set<UInt64>()
        for index in 1...200 {
            let seed = InfiniteCatalog.seed(mode: .minefield, difficultyKey: difficulty.key, index: index,
                                            sub: ks[index - 1])
            fps.insert(MineGenerator.layoutFingerprint(n: 1, baseSeed: seed))
        }
        XCTAssertEqual(fps.count, 200)
        XCTAssertTrue(fps.isDisjoint(with: levels))
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        print("[perf] minefield infinite streams (easy \(MineCatalogTests.easyStreamCount), others 300, custom 200): \(ms) ms")
    }

    // MARK: - Injected fingerprint and retry limit

    func testMaxTriesAcceptsTheLastTry() {
        func seedOf(_ level: Int, _ k: Int) -> UInt64 {
            return UInt64(level * 1000 + k)
        }
        // Every seed collides: level 1 takes k = 0, the others the last allowed try.
        let constant = LevelCatalog.resolveSubSeeds(count: 3, excluded: [], fingerprintOf: { (_: UInt64) -> UInt64 in 7 },
                                                    maxTries: 64, seedFor: seedOf)
        XCTAssertEqual(constant, [0, 63, 63])
        XCTAssertEqual(MineTuning.dedupeMaxTries, 64)
        let one = LevelCatalog.resolveSubSeeds(count: 3, excluded: [], fingerprintOf: { (_: UInt64) -> UInt64 in 7 },
                                               maxTries: 1, seedFor: seedOf)
        XCTAssertEqual(one, [0, 0, 0])
        // An excluded fingerprint counts as a collision too.
        let excluded = LevelCatalog.resolveSubSeeds(count: 2, excluded: [7],
                                                    fingerprintOf: { (_: UInt64) -> UInt64 in 7 },
                                                    maxTries: 3, seedFor: seedOf)
        XCTAssertEqual(excluded, [2, 2])
        // Two classes (k mod 2): level 2 finds the free class at k = 1, level 3 runs out at k = 4.
        let parity = LevelCatalog.resolveSubSeeds(count: 3, excluded: [],
                                                  fingerprintOf: { (seed: UInt64) -> UInt64 in seed % 2 },
                                                  maxTries: 5) { (level: Int, k: Int) -> UInt64 in
            return UInt64(k)
        }
        XCTAssertEqual(parity, [0, 1, 4])
    }

    /// With the sudoku fingerprint and no limit the new overload is the old dedupe.
    func testInjectedSudokuFingerprintMatchesTheOldDedupe() {
        func seedOf(_ level: Int, _ k: Int) -> UInt64 {
            return LevelCatalog.levelSeed(mode: .classic, preset: .easy, level: level, sub: k)
        }
        let forced: (Int, Int) -> UInt64 = { (level: Int, k: Int) -> UInt64 in
            return (level == 2 && k == 0) ? seedOf(1, 0) : seedOf(level, k)
        }
        let injected = LevelCatalog.resolveSubSeeds(count: 3, excluded: [],
                                                    fingerprintOf: { (seed: UInt64) -> UInt64 in
                                                        return self.sudokuFingerprint(seed)
                                                    },
                                                    maxTries: nil, seedFor: forced)
        XCTAssertEqual(injected, [0, 1, 0])
        XCTAssertEqual(injected, LevelCatalog.resolveSubSeeds(count: 3, excluded: [], seedFor: forced))

        let excludedSeed: UInt64 = seedOf(5, 0)
        let excluded: Set<UInt64> = [sudokuFingerprint(excludedSeed)]
        let withExclusion: (Int, Int) -> UInt64 = { (level: Int, k: Int) -> UInt64 in
            return (level == 3 && k == 0) ? excludedSeed : seedOf(level, k)
        }
        let a = LevelCatalog.resolveSubSeeds(count: 20, excluded: excluded,
                                             fingerprintOf: { (seed: UInt64) -> UInt64 in
                                                 return self.sudokuFingerprint(seed)
                                             },
                                             maxTries: nil, seedFor: withExclusion)
        let b = LevelCatalog.resolveSubSeeds(count: 20, excluded: excluded, seedFor: withExclusion)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a[2], 1)
    }

    // MARK: - Classic and killer unchanged

    func testClassicAndKillerSeedsAreUnchanged() {
        // Pinned values of `LevelCatalogTests` / `InfiniteCatalogTests` (seeds of the raw mode names).
        XCTAssertEqual(LevelCatalog.levelSeed(mode: .classic, preset: .easy, level: 1, sub: 0), 0x82B8_8646_D893_744D)
        XCTAssertEqual(InfiniteCatalog.seed(mode: .classic, difficultyKey: "easy", index: 1, sub: 0),
                       0x68CA_FEBA_892E_0F1C)
        for mode in GameMode.sudokuModes {
            XCTAssertEqual(mode.seedName, mode.rawValue)
            for preset in Preset.allCases {
                let key = SeedDerivation.levelKey(mode: mode.rawValue, difficultyKey: preset.rawValue, level: 42, sub: 1)
                XCTAssertEqual(LevelCatalog.levelSeed(mode: mode, preset: preset, level: 42, sub: 1),
                               SeedDerivation.baseSeed(forKey: key))
                let infiniteKey = SeedDerivation.infiniteKey(mode: mode.rawValue, difficultyKey: preset.rawValue,
                                                             index: 9, sub: 0)
                XCTAssertEqual(InfiniteCatalog.seed(mode: mode, difficultyKey: preset.rawValue, index: 9, sub: 0),
                               SeedDerivation.baseSeed(forKey: infiniteKey))
                // The catalog still dedupes on the sudoku solution fingerprint.
                let first = LevelCatalog.baseSeed(mode: mode, preset: preset, level: 1).seed
                XCTAssertTrue(LevelCatalog.fingerprints(mode: mode, preset: preset).contains(sudokuFingerprint(first)))
            }
            // Random games and custom levels keep the raw mode name.
            let custom: Difficulty = mode == .classic
                ? Difficulty.customClassic(ClassicCustom(clues: 30, maxTechnique: 4))
                : Difficulty.customKiller(KillerCustom(maxCageSize: 3, givens: 2))
            let customSeeds = PuzzleGenerator.seeds(for: GenerationRequest(mode: mode, difficulty: custom,
                                                                           source: .level(4)))
            let customKey = SeedDerivation.levelKey(mode: mode.rawValue, difficultyKey: custom.key, level: 4, sub: 0)
            XCTAssertEqual(customSeeds.baseSeed, SeedDerivation.baseSeed(forKey: customKey))
            XCTAssertEqual(customSeeds.subSeed, 0)
            let random = PuzzleGenerator.seeds(for: GenerationRequest(mode: mode, difficulty: .preset(.medium),
                                                                      source: .random(0x1234)))
            let randomKey = SeedDerivation.randomKey(mode: mode.rawValue, difficultyKey: "medium", randomSeed: 0x1234)
            XCTAssertEqual(random.baseSeed, SeedDerivation.baseSeed(forKey: randomKey))
        }
    }
}
