import XCTest
import SudokuCore

final class KillerTests: XCTestCase {

    private func mask(_ digits: [Int]) -> UInt16 {
        var m: UInt16 = 0
        for d in digits { m |= UInt16(1) << UInt16(d - 1) }
        return m
    }

    // MARK: - Combination table

    func testCombinationTableGoldens() {
        let t = CageCombinations.table
        XCTAssertEqual(t.count, 10)
        XCTAssertEqual(t[2][3], [mask([1, 2])])
        XCTAssertEqual(t[2][3], [0b11])
        XCTAssertEqual(t[2][17], [mask([8, 9])])
        XCTAssertEqual(t[3][6], [mask([1, 2, 3])])
        XCTAssertEqual(t[2][10].count, 4)
        XCTAssertEqual(t[9][45], [0x1FF])
        XCTAssertEqual(t[0][0], [0])
        XCTAssertEqual(CageCombinations.masks(count: 2, sum: 99), [])
        XCTAssertEqual(CageCombinations.masks(count: 3, sum: 6), [mask([1, 2, 3])])
    }

    func testCombinationTableIsConsistent() {
        var total = 0
        var largest = 0
        for n in 0...9 {
            XCTAssertEqual(CageCombinations.table[n].count, 46)
            for s in 0...45 {
                let list = CageCombinations.table[n][s]
                total += list.count
                largest = max(largest, list.count)
                for m in list {
                    XCTAssertEqual(m.nonzeroBitCount, n)
                    XCTAssertEqual(CageCombinations.digitSum(m), s)
                }
                XCTAssertEqual(list, list.sorted())
            }
        }
        XCTAssertEqual(total, 512)
        XCTAssertLessThanOrEqual(largest, 12)
    }

    // MARK: - Fixture and solver

    func testKillerFixtureIsValidAndUnique() {
        let p = SamplePuzzles.killerFixture
        XCTAssertEqual(p.mode, .killer)
        XCTAssertTrue(p.validate())
        XCTAssertEqual(p.cages.count, 30)
        XCTAssertEqual(p.cages.map { $0.sum }, SamplePuzzles.killerSums)
        XCTAssertEqual(p.cages.filter { $0.cells.count == 1 }.count, 2)
        XCTAssertEqual(p.clueCount, 0)
        let owners = p.cageIndexByCell()
        XCTAssertEqual(owners.count, 81)
        XCTAssertFalse(owners.contains(-1))
        let r = KillerSolver.solve(cages: p.cages, givens: p.givens, limit: 2, nodeCap: 5_000_000)
        print("[perf] killer fixture solver nodes: \(r.nodes)")
        XCTAssertFalse(r.capped)
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r.solutions.first ?? [], p.solution)
    }

    func testNonUniqueLayoutHasTwoSolutions() {
        let p = SamplePuzzles.killer(map: SamplePuzzles.killerNonUniqueMap, solution: SamplePuzzles.killerSolution)
        XCTAssertTrue(p.validate())
        let r = KillerSolver.solve(cages: p.cages, givens: p.givens, limit: 2, nodeCap: 5_000_000)
        XCTAssertFalse(r.capped)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r.solutions.count, 2)
        XCTAssertTrue(r.solutions.contains(p.solution))
        for s in r.solutions {
            XCTAssertTrue(Puzzle.isValidSolution(s))
        }
    }

    func testNodeCapReportsCapped() {
        let p = SamplePuzzles.killerFixture
        let r = KillerSolver.solve(cages: p.cages, givens: p.givens, limit: 2, nodeCap: 5)
        XCTAssertTrue(r.capped)
    }

    func testMalformedCagesAndConflictingGivens() {
        let p = SamplePuzzles.killerFixture
        let partial = Array(p.cages.dropLast())
        XCTAssertEqual(KillerSolver.solve(cages: partial, givens: p.givens, nodeCap: 100_000).count, 0)
        XCTAssertFalse(Puzzle(mode: .killer, givens: p.givens, solution: p.solution, cages: partial).validate())

        var wrongSum = p.cages
        let first = wrongSum[0]
        wrongSum[0] = Cage(cells: first.cells, sum: first.sum + 1)
        XCTAssertFalse(Puzzle(mode: .killer, givens: p.givens, solution: p.solution, cages: wrongSum).validate())

        var givens = p.givens
        givens[0] = p.solution[0]
        givens[1] = p.solution[0] // same digit twice in row 1
        XCTAssertEqual(KillerSolver.solve(cages: p.cages, givens: givens, nodeCap: 100_000).count, 0)

        var correct = p.givens
        correct[40] = p.solution[40]
        let r = KillerSolver.solve(cages: p.cages, givens: correct, nodeCap: 5_000_000)
        XCTAssertEqual(r.count, 1)
    }

    /// F1: cages filled entirely by givens must match their sum, otherwise there is no solution.
    func testInconsistentFullCageGivensHaveNoSolution() {
        let p = SamplePuzzles.killerFixture

        // Control: the full solution as givens with the real cages is one solution.
        let full = KillerSolver.solve(cages: p.cages, givens: p.solution, nodeCap: 100_000)
        XCTAssertEqual(full.count, 1)
        XCTAssertFalse(full.capped)

        // Same givens, one cage sum off by one: every cage is full, so only `load` can reject it.
        var wrongSum = p.cages
        let first = wrongSum[0]
        wrongSum[0] = Cage(cells: first.cells, sum: first.sum + 1)
        let r = KillerSolver.solve(cages: wrongSum, givens: p.solution, nodeCap: 100_000)
        XCTAssertEqual(r.count, 0)
        XCTAssertEqual(r.nodes, 0)
        XCTAssertFalse(r.capped)
        XCTAssertTrue(r.solutions.isEmpty)

        // A single-cell cage given a digit other than its sum.
        var singleCell = -1
        for cage in p.cages where cage.cells.count == 1 {
            singleCell = cage.cells[0]
            break
        }
        XCTAssertGreaterThanOrEqual(singleCell, 0)
        if singleCell >= 0 {
            var givens = [UInt8](repeating: 0, count: 81)
            let right = p.solution[singleCell]
            givens[singleCell] = right == 9 ? 1 : right + 1
            let s = KillerSolver.solve(cages: p.cages, givens: givens, nodeCap: 100_000)
            XCTAssertEqual(s.count, 0)
            XCTAssertEqual(s.nodes, 0)
            XCTAssertFalse(s.capped)
        }
    }

    // MARK: - Partition

    private func assertValidPartition(_ cages: [Cage], solution: [UInt8], maxCage: Int,
                                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(Puzzle.cagesAreValid(cages, solution: solution), "partition/connectivity/repeat/sum", file: file, line: line)
        for cage in cages {
            XCTAssertLessThanOrEqual(cage.cells.count, maxCage, file: file, line: line)
            XCTAssertEqual(cage.cells, cage.cells.sorted(), file: file, line: line)
        }
        for k in 1..<max(1, cages.count) {
            XCTAssertLessThan(cages[k - 1].cells[0], cages[k].cells[0], file: file, line: line)
        }
    }

    func testPartitionValidity() {
        for maxCage in 2...5 {
            let weights = Tuning.killerWeights(maxCage: maxCage)
            XCTAssertEqual(weights.count, maxCage + 1)
            var singles = 0
            for seed in 0..<20 {
                let solution = GridFiller.fill(SplitMix64(seed: UInt64(1000 + seed)))
                var rng = SplitMix64(seed: UInt64(5000 + seed * 7 + maxCage))
                let cages = CagePartitioner.partition(solution: solution, rng: &rng, weights: weights)
                assertValidPartition(cages, solution: solution, maxCage: maxCage)
                singles += cages.filter { $0.cells.count == 1 }.count
            }
            print("[stats] partition maxCage \(maxCage): one-cell cages per grid \(Double(singles) / 20.0)")
        }
    }

    func testPartitionIsDeterministic() {
        let solution = GridFiller.fill(SplitMix64(seed: 77))
        var a = SplitMix64(seed: 99)
        var b = SplitMix64(seed: 99)
        let weights = Tuning.killerWeights(maxCage: 4)
        let first = CagePartitioner.partition(solution: solution, rng: &a, weights: weights)
        let second = CagePartitioner.partition(solution: solution, rng: &b, weights: weights)
        XCTAssertEqual(first, second)
        XCTAssertEqual(a.state, b.state)
    }

    // MARK: - Grader

    func testGraderOnFixture() {
        let p = SamplePuzzles.killerFixture
        let g = KillerGrader.grade(cages: p.cages, givens: p.givens)
        XCTAssertTrue(g.solved)
        XCTAssertGreaterThanOrEqual(g.level, 2)
        XCTAssertLessThanOrEqual(g.level, 4)
        XCTAssertEqual(g.techniqueCounts.count, 7)
        let restricted = KillerGrader.grade(cages: p.cages, givens: p.givens, maxLevel: 1)
        XCTAssertFalse(restricted.solved)
        XCTAssertEqual(restricted.level, 6)
    }

    func testGraderOnFullyGivenGrid() {
        let p = SamplePuzzles.killerFixture
        let g = KillerGrader.grade(cages: p.cages, givens: p.solution)
        XCTAssertTrue(g.solved)
        XCTAssertEqual(g.level, 0)
    }

    func testGraderRejectsMalformedCages() {
        let p = SamplePuzzles.killerFixture
        let g = KillerGrader.grade(cages: Array(p.cages.dropFirst()), givens: p.givens)
        XCTAssertFalse(g.solved)
        XCTAssertEqual(g.level, 6)
    }

    // MARK: - Generator

    private func checkGenerated(_ gp: GeneratedPuzzle, config: KillerConfig, elapsed: TimeInterval, label: String) {
        let p = gp.puzzle
        let ms = Int(elapsed * 1000)
        print("[perf] killer \(label): \(ms) ms, nodes \(gp.workNodes), attempts \(gp.attempts), grade \(gp.grade.level), cages \(p.cages.count), givens \(p.clueCount), inBand \(gp.inBand)")
        XCTAssertEqual(p.mode, .killer, label)
        XCTAssertTrue(p.validate(), "\(label): invalid puzzle")
        for cage in p.cages {
            XCTAssertLessThanOrEqual(cage.cells.count, config.maxCage, label)
        }
        let r = KillerSolver.solve(cages: p.cages, givens: p.givens, limit: 2, nodeCap: 5_000_000)
        XCTAssertFalse(r.capped, label)
        XCTAssertEqual(r.count, 1, "\(label): not unique")
        XCTAssertEqual(r.solutions.first ?? [], p.solution, label)
        XCTAssertEqual(gp.grade, KillerGrader.grade(cages: p.cages, givens: p.givens), label)
        if gp.inBand {
            XCTAssertTrue(config.accepts(level: gp.grade.level), label)
            XCTAssertEqual(p.clueCount, config.givens, label)
        }
        XCTAssertLessThan(elapsed, 10.0, "\(label): generation too slow")
    }

    private func runPreset(_ preset: Preset) {
        let config = Tuning.killerConfig(preset)
        for level in 1...4 {
            let request = GenerationRequest(mode: .killer, difficulty: .preset(preset), source: .level(level))
            let start = Date()
            let result = PuzzleGenerator.generate(request)
            let elapsed = Date().timeIntervalSince(start)
            guard let gp = result else {
                XCTFail("nil for killer \(preset.rawValue) level \(level)")
                continue
            }
            XCTAssertEqual(gp.request, request)
            checkGenerated(gp, config: config, elapsed: elapsed, label: "\(preset.rawValue) level \(level)")
        }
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

    private func runCustom(maxCage: Int, givens: Int, seed: UInt64) {
        let custom = KillerCustom(maxCageSize: maxCage, givens: givens)
        let config = Tuning.killerConfig(custom: custom)
        XCTAssertEqual(config.maxCage, maxCage)
        let request = GenerationRequest(mode: .killer, difficulty: .customKiller(custom), source: .random(seed))
        let start = Date()
        let result = PuzzleGenerator.generate(request)
        let elapsed = Date().timeIntervalSince(start)
        guard let gp = result else {
            XCTFail("nil for killer custom m\(maxCage) g\(givens)")
            return
        }
        XCTAssertEqual(gp.subSeed, 0)
        checkGenerated(gp, config: config, elapsed: elapsed, label: "custom m\(maxCage) g\(givens) seed \(seed)")
        if gp.inBand {
            XCTAssertEqual(gp.puzzle.clueCount, givens)
        }
    }

    func testCustomMaxCage3() {
        runCustom(maxCage: 3, givens: 0, seed: 1)
    }

    func testCustomMaxCage5WithGivens() {
        runCustom(maxCage: 5, givens: 6, seed: 2)
    }

    func testCustomMaxCage2() {
        runCustom(maxCage: 2, givens: 0, seed: 3)
    }

    func testCancellationReturnsNil() {
        let request = GenerationRequest(mode: .killer, difficulty: .preset(.expert), source: .level(1))
        XCTAssertNil(PuzzleGenerator.generate(request, isCancelled: { true }))
    }
}
