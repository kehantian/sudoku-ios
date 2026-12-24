import XCTest
import SudokuCore

final class InfiniteCatalogTests: XCTestCase {

    private func infiniteRequest(_ mode: GameMode, _ difficulty: Difficulty, _ index: Int) -> GenerationRequest {
        return GenerationRequest(mode: mode, difficulty: difficulty, source: .infinite(index))
    }

    private func solutionFingerprint(_ seed: UInt64) -> UInt64 {
        return Fingerprint.solution(GridFiller.fill(SplitMix64(seed: seed)))
    }

    // MARK: - Seeds

    func testInfiniteSeedMatchesSeedDerivation() {
        let expected: UInt64 = 0x68CA_FEBA_892E_0F1C
        let key = SeedDerivation.infiniteKey(mode: "classic", difficultyKey: "easy", index: 1, sub: 0)
        XCTAssertEqual(key, "sudoku-v1|inf|classic|easy|1|0")
        XCTAssertEqual(SeedDerivation.baseSeed(forKey: key), expected)
        XCTAssertEqual(InfiniteCatalog.seed(mode: .classic, difficultyKey: "easy", index: 1, sub: 0), expected)

        let resolved = InfiniteCatalog.baseSeed(mode: .classic, difficulty: .preset(.easy), index: 1)
        XCTAssertEqual(resolved.subSeed, 0)
        XCTAssertEqual(resolved.seed, expected)

        // F6: indices below 1 are treated as index 1 (no out-of-bounds access).
        let zero = InfiniteCatalog.baseSeed(mode: .classic, difficulty: .preset(.easy), index: 0)
        let negative = InfiniteCatalog.baseSeed(mode: .classic, difficulty: .preset(.easy), index: -5)
        XCTAssertEqual(zero.seed, expected)
        XCTAssertEqual(zero.subSeed, resolved.subSeed)
        XCTAssertEqual(negative.seed, expected)
        XCTAssertEqual(negative.subSeed, resolved.subSeed)
        XCTAssertEqual(InfiniteCatalog.subSeeds(mode: .classic, difficulty: .preset(.easy), through: 0), [])

        let seeds = PuzzleGenerator.seeds(for: infiniteRequest(.classic, .preset(.easy), 1))
        XCTAssertEqual(seeds.baseSeed, expected)
        XCTAssertEqual(seeds.subSeed, 0)
        let seedsZero = PuzzleGenerator.seeds(for: infiniteRequest(.classic, .preset(.easy), 0))
        XCTAssertEqual(seedsZero.baseSeed, expected)

        let gp = PuzzleGenerator.generate(infiniteRequest(.classic, .preset(.easy), 1))
        XCTAssertNotNil(gp)
        XCTAssertEqual(gp?.baseSeed ?? 0, expected)
        XCTAssertEqual(gp?.subSeed ?? -1, 0)
        XCTAssertEqual(gp?.puzzle.solution ?? [], GridFiller.fill(SplitMix64(seed: expected)))
    }

    func testInfiniteRequestsAreDeterministic() {
        for index in [1, 7] {
            let a = PuzzleGenerator.generate(infiniteRequest(.classic, .preset(.easy), index))
            let b = PuzzleGenerator.generate(infiniteRequest(.classic, .preset(.easy), index))
            XCTAssertNotNil(a)
            XCTAssertEqual(a, b, "classic easy infinite \(index) must be identical twice")
        }
        let first = PuzzleGenerator.generate(infiniteRequest(.classic, .preset(.easy), 1))
        let seventh = PuzzleGenerator.generate(infiniteRequest(.classic, .preset(.easy), 7))
        XCTAssertNotEqual(first?.puzzle, seventh?.puzzle)
    }

    func testInfiniteDiffersFromLevelWithSameNumber() {
        let level = LevelCatalog.baseSeed(mode: .classic, preset: .easy, level: 5)
        let infinite = InfiniteCatalog.baseSeed(mode: .classic, difficulty: .preset(.easy), index: 5)
        XCTAssertNotEqual(level.seed, infinite.seed)
        let levelSolution = GridFiller.fill(SplitMix64(seed: level.seed))
        let infiniteSolution = GridFiller.fill(SplitMix64(seed: infinite.seed))
        XCTAssertNotEqual(levelSolution, infiniteSolution)
        XCTAssertNotEqual(Fingerprint.solution(levelSolution), Fingerprint.solution(infiniteSolution))

        let levelRequest = GenerationRequest(mode: .classic, difficulty: .preset(.easy), source: .level(5))
        XCTAssertNotEqual(PuzzleGenerator.seeds(for: levelRequest).baseSeed,
                          PuzzleGenerator.seeds(for: infiniteRequest(.classic, .preset(.easy), 5)).baseSeed)
    }

    // MARK: - Dedupe

    func testFirst300InfiniteFingerprintsDistinctForEveryModeAndPreset() {
        // Sudoku fingerprints: sudoku modes only; minefield is checked in MineCatalogTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            for preset in Preset.allCases {
                let ks = InfiniteCatalog.subSeeds(mode: mode, difficulty: .preset(preset), through: 300)
                XCTAssertEqual(ks.count, 300)
                var fps = Set<UInt64>()
                for index in 1...300 {
                    let resolved = InfiniteCatalog.baseSeed(mode: mode, difficulty: .preset(preset), index: index)
                    XCTAssertEqual(resolved.subSeed, ks[index - 1])
                    fps.insert(solutionFingerprint(resolved.seed))
                }
                XCTAssertEqual(fps.count, 300, "\(mode.rawValue)/\(preset.rawValue)")
            }
        }
    }

    func testInfiniteNeverCollidesWithFixedLevels() {
        // Sudoku fingerprints: sudoku modes only; minefield is checked in MineCatalogTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            let fixed = LevelCatalog.allFingerprints(mode: mode)
            for preset in Preset.allCases {
                var fps = Set<UInt64>()
                for index in 1...300 {
                    let seed = InfiniteCatalog.baseSeed(mode: mode, difficulty: .preset(preset), index: index).seed
                    fps.insert(solutionFingerprint(seed))
                }
                XCTAssertTrue(fps.isDisjoint(with: fixed), "\(mode.rawValue)/\(preset.rawValue)")
            }
        }
    }

    func testAllFingerprintsHas1200PerMode() {
        // Sudoku fingerprints: sudoku modes only; minefield is checked in MineCatalogTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            var union = Set<UInt64>()
            for preset in Preset.allCases {
                let fps = LevelCatalog.fingerprints(mode: mode, preset: preset)
                XCTAssertEqual(fps.count, LevelCatalog.levelCount, "\(mode.rawValue)/\(preset.rawValue)")
                // The fingerprints are those of the resolved levels 1...300.
                let first = LevelCatalog.baseSeed(mode: mode, preset: preset, level: 1).seed
                let last = LevelCatalog.baseSeed(mode: mode, preset: preset, level: LevelCatalog.levelCount).seed
                XCTAssertTrue(fps.contains(solutionFingerprint(first)))
                XCTAssertTrue(fps.contains(solutionFingerprint(last)))
                union.formUnion(fps)
            }
            let all = LevelCatalog.allFingerprints(mode: mode)
            XCTAssertEqual(all.count, 4 * LevelCatalog.levelCount, mode.rawValue)
            XCTAssertEqual(all, union, mode.rawValue)
            XCTAssertEqual(LevelCatalog.allFingerprints(mode: mode), all, "memoised value is stable")
        }
    }

    func testForcedCollisionWithExcludedAdvancesSubSeed() {
        func seedOf(_ index: Int, _ k: Int) -> UInt64 {
            return InfiniteCatalog.seed(mode: .classic, difficultyKey: "easy", index: index, sub: k)
        }
        let excludedSeed: UInt64 = LevelCatalog.levelSeed(mode: .classic, preset: .easy, level: 1, sub: 0)
        let excluded: Set<UInt64> = [solutionFingerprint(excludedSeed)]
        let ks = LevelCatalog.resolveSubSeeds(count: 3, excluded: excluded) { (index: Int, k: Int) -> UInt64 in
            if index == 2 && k == 0 { return excludedSeed }
            if index == 3 && k == 0 { return seedOf(1, 0) }
            return seedOf(index, k)
        }
        XCTAssertEqual(ks, [0, 1, 1])

        // Without the exclusion set only the repeat of index 1 advances.
        let plain = LevelCatalog.resolveSubSeeds(count: 3, excluded: []) { (index: Int, k: Int) -> UInt64 in
            if index == 2 && k == 0 { return excludedSeed }
            if index == 3 && k == 0 { return seedOf(1, 0) }
            return seedOf(index, k)
        }
        XCTAssertEqual(plain, [0, 0, 1])
    }

    func testCustomParametersKeyTheStream() {
        let a = Difficulty.customClassic(ClassicCustom(clues: 32, maxTechnique: 3))
        let b = Difficulty.customClassic(ClassicCustom(clues: 33, maxTechnique: 3))
        let a2 = Difficulty.customClassic(ClassicCustom(clues: 32, maxTechnique: 3))
        XCTAssertEqual(InfiniteCatalog.streamKey(mode: .classic, difficulty: a), "classic/custom-c32-t3")
        XCTAssertEqual(InfiniteCatalog.streamKey(mode: .classic, difficulty: b), "classic/custom-c33-t3")
        XCTAssertNotEqual(InfiniteCatalog.streamKey(mode: .classic, difficulty: a),
                          InfiniteCatalog.streamKey(mode: .classic, difficulty: b))
        XCTAssertEqual(InfiniteCatalog.streamKey(mode: .classic, difficulty: a),
                       InfiniteCatalog.streamKey(mode: .classic, difficulty: a2))
        XCTAssertEqual(InfiniteCatalog.streamKey(mode: .killer, difficulty: .preset(.easy)), "killer/easy")

        let seedA = InfiniteCatalog.baseSeed(mode: .classic, difficulty: a, index: 1).seed
        let seedB = InfiniteCatalog.baseSeed(mode: .classic, difficulty: b, index: 1).seed
        let seedA2 = InfiniteCatalog.baseSeed(mode: .classic, difficulty: a2, index: 1).seed
        XCTAssertNotEqual(seedA, seedB)
        XCTAssertEqual(seedA, seedA2)
        let keyA = SeedDerivation.infiniteKey(mode: "classic", difficultyKey: "custom-c32-t3", index: 1, sub: 0)
        XCTAssertEqual(seedA, SeedDerivation.baseSeed(forKey: keyA))
    }

    // MARK: - Generated puzzles

    func testInfiniteClassicEasyAndKillerEasyAreValidAndUnique() {
        guard let classic = PuzzleGenerator.generate(infiniteRequest(.classic, .preset(.easy), 1)) else {
            XCTFail("nil for classic easy infinite 1")
            return
        }
        XCTAssertEqual(classic.puzzle.mode, .classic)
        XCTAssertTrue(classic.puzzle.validate())
        let classicResult = ClassicSolver.solve(classic.puzzle.givens, limit: 2)
        XCTAssertFalse(classicResult.capped)
        XCTAssertEqual(classicResult.count, 1)
        XCTAssertEqual(classicResult.firstSolution ?? [], classic.puzzle.solution)

        guard let killer = PuzzleGenerator.generate(infiniteRequest(.killer, .preset(.easy), 1)) else {
            XCTFail("nil for killer easy infinite 1")
            return
        }
        XCTAssertEqual(killer.puzzle.mode, .killer)
        XCTAssertTrue(killer.puzzle.validate())
        let killerResult = KillerSolver.solve(cages: killer.puzzle.cages, givens: killer.puzzle.givens,
                                              limit: 2, nodeCap: 5_000_000)
        XCTAssertFalse(killerResult.capped)
        XCTAssertEqual(killerResult.count, 1)
        XCTAssertEqual(killerResult.solutions.first ?? [], killer.puzzle.solution)
    }

    // MARK: - Performance

    func testInfiniteResolutionPerf() {
        // The exclusion set is warmed first so that the timed window measures the stream prefix only.
        let warmStart = Date()
        let excluded = LevelCatalog.allFingerprints(mode: .classic)
        let warmMs = Int(Date().timeIntervalSince(warmStart) * 1000)
        XCTAssertEqual(excluded.count, 4 * LevelCatalog.levelCount)

        // Cold: a stream no other test touches, resolved without any cache.
        let difficultyKey = "custom-c41-t2"
        var fills = 0
        let start = Date()
        let ks = LevelCatalog.resolveSubSeeds(count: 3000, excluded: excluded) { (index: Int, k: Int) -> UInt64 in
            fills += 1
            return InfiniteCatalog.seed(mode: .classic, difficultyKey: difficultyKey, index: index, sub: k)
        }
        let elapsed = Date().timeIntervalSince(start)
        let ms = Int(elapsed * 1000)
        let fillMicros = Int(elapsed * 1_000_000 / Double(max(1, fills)))
        print("[perf] infinite resolve 3000: \(ms) ms, fill \(fillMicros) µs (\(fills) fills; exclusion set \(warmMs) ms)")
        XCTAssertEqual(ks.count, 3000)
        XCTAssertLessThan(elapsed, 2.0)

        // The catalog resolves the same stream to the same sub-seeds.
        let difficulty = Difficulty.customClassic(ClassicCustom(clues: 41, maxTechnique: 2))
        XCTAssertEqual(difficulty.key, difficultyKey)
        let catalogStart = Date()
        let resolved = InfiniteCatalog.baseSeed(mode: .classic, difficulty: difficulty, index: 3000)
        let catalogMs = Int(Date().timeIntervalSince(catalogStart) * 1000)
        print("[perf] infinite catalog index 3000 (cold stream): \(catalogMs) ms")
        XCTAssertEqual(resolved.subSeed, ks[2999])
        XCTAssertEqual(resolved.seed, InfiniteCatalog.seed(mode: .classic, difficultyKey: difficultyKey,
                                                           index: 3000, sub: ks[2999]))
    }
}
