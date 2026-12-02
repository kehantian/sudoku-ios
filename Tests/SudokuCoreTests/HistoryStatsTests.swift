import Foundation
import XCTest
import SudokuCore

/// `HistoryStats` (teach E2, PLAN-teach §4.6). `testRates` covers the share properties of `TimeSummary`, which the
/// plan's API sketch did not name (added for the three rings of 「你的数据」).
final class HistoryStatsTests: XCTestCase {

    // MARK: - Builders

    private func request(_ mode: GameMode, _ difficulty: Difficulty) -> GenerationRequest {
        return GenerationRequest(mode: mode, difficulty: difficulty, source: .level(1))
    }

    private func record(_ outcome: HistoryOutcome = .completed, mode: GameMode = .classic,
                        difficulty: Difficulty = .preset(.easy), seconds: Int, mistakes: Int = 0,
                        assisted: Bool = false, newBest: Bool = false) -> HistoryRecord {
        return HistoryRecord(outcome: outcome, request: request(mode, difficulty), baseSeedHex: SaveGame.hex(0xABCD),
                             startedAt: nil, endedAt: 1_795_881_570, seconds: seconds, mistakes: mistakes,
                             hints: assisted ? 1 : 0, assisted: assisted, errorHints: true, newBest: newBest,
                             streak: nil)
    }

    // MARK: - Tests

    func testMedianOddEvenEmpty() {
        XCTAssertNil(HistoryStats.median([]))
        XCTAssertEqual(HistoryStats.median([7]), 7)
        XCTAssertEqual(HistoryStats.median([300, 100, 200]), 200)
        XCTAssertEqual(HistoryStats.median([400, 100, 300, 200]), 250)
        XCTAssertEqual(HistoryStats.median([1, 2]), 1)
        XCTAssertEqual(HistoryStats.median([5, 5, 5, 6]), 5)
        XCTAssertEqual(HistoryStats.median([10, 11]), 10)
    }

    func testSummaryCountsCompletedOnly() {
        XCTAssertNil(HistoryStats.summary([]))
        XCTAssertNil(HistoryStats.summary([record(.skipped, seconds: 50), record(.abandoned, seconds: 70)]))
        let records: [HistoryRecord] = [
            record(seconds: 400, mistakes: 2),
            record(.abandoned, seconds: 10),
            record(seconds: 100, assisted: true),
            record(.skipped, seconds: 20, newBest: true),
            record(mode: .killer, seconds: 301, newBest: true),
            record(difficulty: .customClassic(ClassicCustom()), seconds: 200),
        ]
        guard let s = HistoryStats.summary(records) else {
            XCTFail("summary is nil")
            return
        }
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(s.best, 100)
        XCTAssertEqual(s.median, 250)
        XCTAssertEqual(s.mean, 250)
        XCTAssertEqual(s.assistedCount, 1)
        XCTAssertEqual(s.withMistakesCount, 1)
        XCTAssertEqual(s.newBestCount, 1)
        // Per bucket.
        let easy = BucketKey(mode: .classic, difficultyKey: "easy")
        XCTAssertEqual(HistoryStats.completed(records, in: easy).map { (r: HistoryRecord) -> Int in r.seconds },
                       [400, 100])
        let custom = BucketKey(mode: .classic, difficultyKey: BucketKey.customKey)
        XCTAssertEqual(HistoryStats.completed(records, in: custom).count, 1)
        XCTAssertEqual(HistoryStats.completed(records, in: nil).count, 4)
        XCTAssertEqual(HistoryStats.summary(HistoryStats.completed(records, in: easy))?.mean, 250)
        XCTAssertEqual(HistoryStats.summary(HistoryStats.completed(records, in: easy))?.median, 250)
        XCTAssertEqual(BucketKey(request: request(.killer, .customKiller(KillerCustom()))),
                       BucketKey(mode: .killer, difficultyKey: "custom"))
        XCTAssertEqual(BucketKey(request: request(.killer, .preset(.expert))),
                       BucketKey(mode: .killer, difficultyKey: "expert"))
    }

    func testHistogramCoversAllValues() {
        XCTAssertEqual(HistoryStats.histogram([], maxBins: 8), [])
        let cases: [([Int], Int)] = [
            ([90], 8),
            ([0, 29, 30, 59, 60], 8),
            ([125, 180, 185, 240, 400, 410, 600], 8),
            ([60, 3600], 8),
            ([5, 100_000], 4),
            ([300, 301, 302], 1),
            ([-5, 10, 45], 0),
            ([45, 45, 45, 45], 3),
        ]
        for (values, maxBins) in cases {
            let bins: [HistogramBin] = HistoryStats.histogram(values, maxBins: maxBins)
            let label: String = "\(values) maxBins \(maxBins)"
            XCTAssertFalse(bins.isEmpty, label)
            XCTAssertLessThanOrEqual(bins.count, max(1, maxBins), label)
            XCTAssertEqual(bins.reduce(0) { (n: Int, b: HistogramBin) -> Int in n + b.count }, values.count, label)
            guard let first = bins.first, let last = bins.last else { continue }
            let width: Int = first.upper - first.lower
            XCTAssertGreaterThan(width, 0, label)
            XCTAssertEqual(first.lower % width, 0, label)
            for (k, b) in bins.enumerated() {
                XCTAssertEqual(b.upper - b.lower, width, label)
                if k > 0 { XCTAssertEqual(b.lower, bins[k - 1].upper, label) }
            }
            for v in values {
                let x: Int = max(0, v)
                let inBins: Int = bins.filter { (b: HistogramBin) -> Bool in b.lower <= x && x < b.upper }.count
                XCTAssertEqual(inBins, 1, "\(label): value \(v)")
                let bin: HistogramBin? = bins.first { (b: HistogramBin) -> Bool in b.lower <= x && x < b.upper }
                XCTAssertGreaterThan(bin?.count ?? 0, 0, label)
            }
            XCTAssertLessThanOrEqual(first.lower, max(0, values.min() ?? 0), label)
            XCTAssertGreaterThan(last.upper, values.max() ?? 0, label)
        }
        // Width choice: the first of 30/60/120/300/600 s that fits, else a multiple of 600 s.
        XCTAssertEqual(HistoryStats.histogram([0, 29, 30, 59, 60], maxBins: 8),
                       [HistogramBin(lower: 0, upper: 30, count: 2), HistogramBin(lower: 30, upper: 60, count: 2),
                        HistogramBin(lower: 60, upper: 90, count: 1)])
        XCTAssertEqual(HistoryStats.histogram([125, 180, 185, 240, 400, 410, 600], maxBins: 8).first,
                       HistogramBin(lower: 120, upper: 240, count: 3))
        XCTAssertEqual(HistoryStats.histogram([60, 3600], maxBins: 8).map { (b: HistogramBin) -> Int in b.upper - b.lower },
                       [600, 600, 600, 600, 600, 600, 600])
        XCTAssertEqual(HistoryStats.histogram([5, 100_000], maxBins: 4).first?.lower, 0)
        XCTAssertEqual(HistoryStats.histogram([300, 301, 302], maxBins: 1),
                       [HistogramBin(lower: 300, upper: 330, count: 3)])
    }

    func testBucketsOrder() {
        XCTAssertTrue(HistoryStats.buckets([]).isEmpty)
        let records: [HistoryRecord] = [
            record(mode: .killer, difficulty: .preset(.hard), seconds: 10),
            record(mode: .classic, difficulty: .preset(.expert), seconds: 10),
            record(mode: .classic, difficulty: .customClassic(ClassicCustom(clues: 30, maxTechnique: 2)), seconds: 10),
            record(mode: .classic, difficulty: .customClassic(ClassicCustom(clues: 40, maxTechnique: 5)), seconds: 10),
            record(mode: .killer, difficulty: .preset(.easy), seconds: 10),
            record(mode: .classic, difficulty: .preset(.easy), seconds: 10),
            record(.skipped, mode: .classic, difficulty: .preset(.medium), seconds: 10),
            record(.abandoned, mode: .classic, difficulty: .preset(.medium), seconds: 10),
            record(.abandoned, mode: .classic, difficulty: .preset(.medium), seconds: 10),
        ]
        let b: [(key: BucketKey, count: Int)] = HistoryStats.buckets(records)
        let keys: [String] = b.map { (x: (key: BucketKey, count: Int)) -> String in
            "\(x.key.mode.rawValue)/\(x.key.difficultyKey)"
        }
        let counts: [Int] = b.map { (x: (key: BucketKey, count: Int)) -> Int in x.count }
        // Custom parameter sets share one bucket (2 games); then ties in mode and preset order; medium has no
        // completed game.
        XCTAssertEqual(keys, ["classic/custom", "classic/easy", "classic/expert", "killer/easy", "killer/hard"])
        XCTAssertEqual(counts, [2, 1, 1, 1, 1])
    }

    func testRates() {
        let records: [HistoryRecord] = [
            record(seconds: 100, mistakes: 1, assisted: true, newBest: true),
            record(seconds: 200, mistakes: 3),
            record(seconds: 300, assisted: true),
            record(seconds: 400),
            record(.skipped, seconds: 50, mistakes: 9, assisted: true, newBest: true),
        ]
        guard let s = HistoryStats.summary(records) else {
            XCTFail("summary is nil")
            return
        }
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(s.assistedShare, 0.5, accuracy: 1e-9)
        XCTAssertEqual(s.mistakeShare, 0.5, accuracy: 1e-9)
        XCTAssertEqual(s.newBestShare, 0.25, accuracy: 1e-9)
        let none = TimeSummary(count: 0, best: 0, median: 0, mean: 0, assistedCount: 0, withMistakesCount: 0,
                               newBestCount: 0)
        XCTAssertEqual(none.assistedShare, 0)
        XCTAssertEqual(none.mistakeShare, 0)
        XCTAssertEqual(none.newBestShare, 0)
        let all = TimeSummary(count: 3, best: 1, median: 2, mean: 2, assistedCount: 3, withMistakesCount: 3,
                              newBestCount: 3)
        XCTAssertEqual(all.assistedShare, 1)
        XCTAssertEqual(all.mistakeShare, 1)
        XCTAssertEqual(all.newBestShare, 1)
    }

    func testPerfThousandRecords() {
        var records: [HistoryRecord] = []
        let modes: [GameMode] = [.classic, .killer]
        for i in 0..<HistoryLog.maxRecords {
            let outcome: HistoryOutcome = i % 7 == 0 ? .skipped : (i % 11 == 0 ? .abandoned : .completed)
            let preset: Preset = Preset.allCases[i % Preset.allCases.count]
            let difficulty: Difficulty = i % 13 == 0 ? .customClassic(ClassicCustom()) : .preset(preset)
            records.append(record(outcome, mode: modes[i % 2], difficulty: difficulty, seconds: 60 + (i * 37) % 3000,
                                  mistakes: i % 3, assisted: i % 5 == 0, newBest: i % 17 == 0))
        }
        let t0: Date = Date()
        let summary: TimeSummary? = HistoryStats.summary(records)
        let buckets: [(key: BucketKey, count: Int)] = HistoryStats.buckets(records)
        var bins: Int = 0
        for b in buckets {
            let done: [HistoryRecord] = HistoryStats.completed(records, in: b.key)
            bins += HistoryStats.histogram(done.map { (r: HistoryRecord) -> Int in r.seconds }, maxBins: 12).count
            XCTAssertEqual(done.count, b.count)
        }
        let ms: Double = Date().timeIntervalSince(t0) * 1000
        print("[perf] history stats 1000 records: summary + \(buckets.count) buckets + \(bins) bins in \(String(format: "%.2f", ms)) ms")
        XCTAssertNotNil(summary)
        let total: Int = buckets.reduce(0) { (n: Int, b: (key: BucketKey, count: Int)) -> Int in n + b.count }
        XCTAssertEqual(total, summary?.count)
        XCTAssertLessThan(ms, 500)
    }
}
