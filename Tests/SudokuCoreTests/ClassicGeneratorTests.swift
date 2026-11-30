import XCTest
import SudokuCore

final class ClassicGeneratorTests: XCTestCase {

    private func timedGenerate(_ request: GenerationRequest, label: String) -> (GeneratedPuzzle?, TimeInterval) {
        let start = Date()
        let result = PuzzleGenerator.generate(request)
        let elapsed = Date().timeIntervalSince(start)
        if let gp = result {
            let ms = Int(elapsed * 1000)
            print("[perf] classic \(label): \(ms) ms, nodes \(gp.workNodes), attempts \(gp.attempts), grade \(gp.grade.level), clues \(gp.puzzle.clueCount), inBand \(gp.inBand)")
        }
        return (result, elapsed)
    }

    /// Checks shared by every classic generation.
    private func checkPuzzle(_ gp: GeneratedPuzzle, band: ClassicBand, file: StaticString = #filePath, line: UInt = #line) {
        let p = gp.puzzle
        XCTAssertEqual(p.mode, .classic, file: file, line: line)
        XCTAssertEqual(p.givens.count, 81, file: file, line: line)
        XCTAssertEqual(p.solution.count, 81, file: file, line: line)
        XCTAssertTrue(p.cages.isEmpty, file: file, line: line)
        XCTAssertTrue(p.validate(), "givens must be a subset of a valid solution", file: file, line: line)
        let r = ClassicSolver.solve(p.givens, limit: 2)
        XCTAssertFalse(r.capped, file: file, line: line)
        XCTAssertEqual(r.count, 1, "puzzle must be unique", file: file, line: line)
        XCTAssertEqual(r.firstSolution ?? [], p.solution, file: file, line: line)
        var symmetric = true
        for i in 0..<81 where (p.givens[i] == 0) != (p.givens[80 - i] == 0) {
            symmetric = false
        }
        XCTAssertTrue(symmetric, "givens must be 180-degree symmetric", file: file, line: line)
        XCTAssertEqual(gp.grade, ClassicGrader.grade(p.givens), file: file, line: line)
        XCTAssertGreaterThanOrEqual(p.clueCount, band.minClues, file: file, line: line)
        if gp.inBand {
            XCTAssertTrue(band.accepts(level: gp.grade.level, clues: p.clueCount), file: file, line: line)
        }
        XCTAssertGreaterThan(gp.workNodes, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(gp.attempts, 1, file: file, line: line)
    }

    private func runPreset(_ preset: Preset) {
        let band = Tuning.classicBand(preset)
        var inBand = 0
        for level in 1...6 {
            let request = GenerationRequest(mode: .classic, difficulty: .preset(preset), source: .level(level))
            let (result, elapsed) = timedGenerate(request, label: "\(preset.rawValue) level \(level)")
            guard let gp = result else {
                XCTFail("generation returned nil for \(preset.rawValue) level \(level)")
                continue
            }
            checkPuzzle(gp, band: band)
            XCTAssertEqual(gp.request, request)
            XCTAssertLessThan(elapsed, 5.0, "generation too slow")
            if gp.inBand { inBand += 1 }
        }
        XCTAssertGreaterThanOrEqual(inBand, 5, "\(preset.rawValue): at least 5 of 6 levels must be in band")
    }

    func testEasyLevels() {
        runPreset(.easy)
    }

    func testMediumLevels() {
        runPreset(.medium)
    }

    func testHardLevels() {
        runPreset(.hard)
    }

    func testExpertLevels() {
        runPreset(.expert)
    }

    private func runCustom(clues: Int, technique: Int, seed: UInt64) {
        let custom = ClassicCustom(clues: clues, maxTechnique: technique)
        let request = GenerationRequest(mode: .classic, difficulty: .customClassic(custom), source: .random(seed))
        let (result, elapsed) = timedGenerate(request, label: "custom c\(clues) t\(technique) seed \(seed)")
        guard let gp = result else {
            XCTFail("generation returned nil")
            return
        }
        let band = Tuning.classicBand(custom: custom)
        checkPuzzle(gp, band: band)
        XCTAssertEqual(gp.subSeed, 0)
        XCTAssertGreaterThanOrEqual(gp.puzzle.clueCount, clues)
        if gp.inBand {
            XCTAssertLessThanOrEqual(gp.grade.level, technique)
        }
        XCTAssertLessThan(elapsed, 5.0, "generation too slow")
    }

    func testCustomNakedSinglesOnly() {
        runCustom(clues: 45, technique: 1, seed: 1)
    }

    func testCustomLockedCandidates() {
        runCustom(clues: 32, technique: 3, seed: 2)
    }

    func testCustomUnrestricted() {
        runCustom(clues: 26, technique: 7, seed: 3)
    }

    func testCustomBandShape() {
        let band = Tuning.classicBand(custom: ClassicCustom(clues: 30, maxTechnique: 4))
        XCTAssertEqual(band.minClues, 30)
        XCTAssertEqual(band.maxClues, 32)
        XCTAssertEqual(band.digMaxLevel, 4)
        XCTAssertEqual(band.maxLevel, 4)
        XCTAssertTrue(band.accepts(level: 1, clues: 32))
        XCTAssertFalse(band.accepts(level: 5, clues: 30))
        XCTAssertFalse(band.accepts(level: 2, clues: 33))
        XCTAssertEqual(band.score(level: 6, clues: 34), 22)
    }

    func testCancellationReturnsNil() {
        let request = GenerationRequest(mode: .classic, difficulty: .preset(.hard), source: .level(1))
        XCTAssertNil(PuzzleGenerator.generate(request, isCancelled: { true }))
    }

    func testRandomGamesAreDeterministicPerSeed() {
        let request = GenerationRequest(mode: .classic, difficulty: .preset(.medium), source: .random(987_654_321))
        let a = PuzzleGenerator.generate(request)
        let b = PuzzleGenerator.generate(request)
        XCTAssertNotNil(a)
        XCTAssertEqual(a, b)
        let other = GenerationRequest(mode: .classic, difficulty: .preset(.medium), source: .random(987_654_322))
        XCTAssertNotEqual(a?.puzzle, PuzzleGenerator.generate(other)?.puzzle)
    }
}
