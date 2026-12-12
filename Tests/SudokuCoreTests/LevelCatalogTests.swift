import XCTest
import SudokuCore

final class LevelCatalogTests: XCTestCase {

    private func request(_ mode: GameMode, _ preset: Preset, _ level: Int) -> GenerationRequest {
        return GenerationRequest(mode: mode, difficulty: .preset(preset), source: .level(level))
    }

    // MARK: - Determinism

    func testClassicLevelsAreDeterministic() {
        let cases: [(Preset, Int)] = [(.easy, 3), (.expert, 2)]
        for (preset, level) in cases {
            let a = PuzzleGenerator.generate(request(.classic, preset, level))
            let b = PuzzleGenerator.generate(request(.classic, preset, level))
            XCTAssertNotNil(a)
            XCTAssertEqual(a, b, "classic \(preset.rawValue) level \(level) must be identical twice")
        }
    }

    func testKillerLevelsAreDeterministic() {
        let cases: [(Preset, Int)] = [(.easy, 2), (.expert, 1)]
        for (preset, level) in cases {
            let a = PuzzleGenerator.generate(request(.killer, preset, level))
            let b = PuzzleGenerator.generate(request(.killer, preset, level))
            XCTAssertNotNil(a)
            XCTAssertEqual(a, b, "killer \(preset.rawValue) level \(level) must be identical twice")
        }
    }

    func testDifferentLevelsDiffer() {
        let a = PuzzleGenerator.generate(request(.classic, .easy, 1))
        let b = PuzzleGenerator.generate(request(.classic, .easy, 2))
        XCTAssertNotNil(a)
        XCTAssertNotNil(b)
        XCTAssertNotEqual(a?.puzzle, b?.puzzle)
        XCTAssertNotEqual(a?.baseSeed, b?.baseSeed)
    }

    func testLevelSeedMatchesSeedDerivation() {
        let expected: UInt64 = 0x82B8_8646_D893_744D
        let resolved = LevelCatalog.baseSeed(mode: .classic, preset: .easy, level: 1)
        XCTAssertEqual(resolved.subSeed, 0)
        XCTAssertEqual(resolved.seed, expected)
        let gp = PuzzleGenerator.generate(request(.classic, .easy, 1))
        XCTAssertEqual(gp?.baseSeed ?? 0, expected)
        XCTAssertEqual(gp?.subSeed ?? -1, 0)
        let fill = GridFiller.fill(SplitMix64(seed: expected))
        XCTAssertEqual(gp?.puzzle.solution ?? [], fill)
    }

    // MARK: - Distinctness

    func testFirst30SolutionFingerprintsDistinctForEveryModeAndPreset() {
        // Sudoku fingerprints: sudoku modes only; minefield is checked in MineCatalogTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            for preset in Preset.allCases {
                var fps = Set<UInt64>()
                for level in 1...30 {
                    let seed = LevelCatalog.baseSeed(mode: mode, preset: preset, level: level).seed
                    fps.insert(Fingerprint.solution(GridFiller.fill(SplitMix64(seed: seed))))
                }
                XCTAssertEqual(fps.count, 30, "\(mode.rawValue)/\(preset.rawValue)")
            }
        }
    }

    func testClassicFirst30PuzzlesDistinct() {
        for preset in Preset.allCases {
            let start = Date()
            var fps = Set<UInt64>()
            var nodes = 0
            var inBand = 0
            for level in 1...30 {
                guard let gp = PuzzleGenerator.generate(request(.classic, preset, level)) else {
                    XCTFail("nil for classic \(preset.rawValue) level \(level)")
                    continue
                }
                fps.insert(Fingerprint.puzzle(gp.puzzle))
                nodes += gp.workNodes
                if gp.inBand { inBand += 1 }
            }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            print("[perf] classic \(preset.rawValue) levels 1-30: \(ms) ms, nodes \(nodes), inBand \(inBand)/30")
            XCTAssertEqual(fps.count, 30, "classic \(preset.rawValue)")
        }
    }

    func testKillerFirst10PuzzlesDistinct() {
        for preset in Preset.allCases {
            let start = Date()
            var fps = Set<UInt64>()
            var nodes = 0
            var maxNodes = 0
            var inBand = 0
            for level in 1...10 {
                guard let gp = PuzzleGenerator.generate(request(.killer, preset, level)) else {
                    XCTFail("nil for killer \(preset.rawValue) level \(level)")
                    continue
                }
                fps.insert(Fingerprint.puzzle(gp.puzzle))
                nodes += gp.workNodes
                maxNodes = max(maxNodes, gp.workNodes)
                if gp.inBand { inBand += 1 }
            }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            print("[perf] killer \(preset.rawValue) levels 1-10: \(ms) ms, nodes \(nodes), max \(maxNodes), inBand \(inBand)/10")
            XCTAssertEqual(fps.count, 10, "killer \(preset.rawValue)")
        }
    }

    func testSubSeedsThrough300() {
        // Sudoku fingerprints: sudoku modes only; minefield is checked in MineCatalogTests (plan §6.4).
        for mode in GameMode.sudokuModes {
            for preset in Preset.allCases {
                let ks = LevelCatalog.subSeeds(mode: mode, preset: preset, through: 300)
                XCTAssertEqual(ks.count, 300)
                XCTAssertEqual(ks, [Int](repeating: 0, count: 300), "\(mode.rawValue)/\(preset.rawValue)")
            }
        }
        XCTAssertEqual(LevelCatalog.levelCount, 300)
        XCTAssertEqual(LevelCatalog.subSeeds(mode: .classic, preset: .easy, through: 5).count, 5)
        XCTAssertEqual(LevelCatalog.subSeeds(mode: .classic, preset: .easy, through: 0), [])
    }

    func testForcedCollisionAdvancesSubSeed() {
        func seedOf(_ level: Int, _ k: Int) -> UInt64 {
            let key = SeedDerivation.levelKey(mode: "classic", difficultyKey: "easy", level: level, sub: k)
            return SeedDerivation.baseSeed(forKey: key)
        }
        let ks = LevelCatalog.resolveSubSeeds(count: 3) { level, k in
            return (level == 2 && k == 0) ? seedOf(1, 0) : seedOf(level, k)
        }
        XCTAssertEqual(ks, [0, 1, 0])
    }

    // MARK: - Fingerprints

    func testSolutionFingerprintIsInvariantUnderDigitPermutation() {
        let solution = SamplePuzzles.grid(SamplePuzzles.wikiSolution)
        let perm: [UInt8] = [0, 3, 7, 1, 9, 2, 8, 5, 4, 6] // index = old digit
        let permuted = solution.map { perm[Int($0)] }
        XCTAssertNotEqual(solution, permuted)
        XCTAssertEqual(Fingerprint.solution(solution), Fingerprint.solution(permuted))

        var transposed = solution
        for r in 0..<9 {
            for c in 0..<9 {
                transposed[c * 9 + r] = solution[r * 9 + c]
            }
        }
        XCTAssertTrue(Puzzle.isValidSolution(transposed))
        XCTAssertNotEqual(Fingerprint.solution(solution), Fingerprint.solution(transposed))
    }

    func testPuzzleFingerprintSeparatesPuzzles() {
        let a = SamplePuzzles.classic(puzzle: SamplePuzzles.g1Puzzle, solution: SamplePuzzles.s1)
        let b = SamplePuzzles.classic(puzzle: SamplePuzzles.g2Puzzle, solution: SamplePuzzles.s1)
        XCTAssertEqual(Fingerprint.puzzle(a), Fingerprint.puzzle(a))
        XCTAssertNotEqual(Fingerprint.puzzle(a), Fingerprint.puzzle(b))
    }
}
