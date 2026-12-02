import Foundation

/// Solve-time summary of completed games (PLAN-teach §4.6, lesson 「你的数据」).
public struct TimeSummary: Hashable, Sendable {
    /// Completed games.
    public let count: Int
    /// Fastest time (seconds).
    public let best: Int
    /// `HistoryStats.median` of the times.
    public let median: Int
    /// Mean time, rounded down.
    public let mean: Int
    /// Games with a hint or an explanation (`HistoryRecord.assisted`).
    public let assistedCount: Int
    /// Games with at least one mistake.
    public let withMistakesCount: Int
    /// Games that set a new best time.
    public let newBestCount: Int

    public init(count: Int, best: Int, median: Int, mean: Int, assistedCount: Int, withMistakesCount: Int,
                newBestCount: Int) {
        self.count = count
        self.best = best
        self.median = median
        self.mean = mean
        self.assistedCount = assistedCount
        self.withMistakesCount = withMistakesCount
        self.newBestCount = newBestCount
    }

    /// Share of assisted games, 0...1 (0 when `count` is 0). Added in teach E2 for the three rings of 「你的数据」.
    public var assistedShare: Double {
        return TimeSummary.share(assistedCount, of: count)
    }

    /// Share of games with mistakes, 0...1.
    public var mistakeShare: Double {
        return TimeSummary.share(withMistakesCount, of: count)
    }

    /// Share of games that set a new best, 0...1.
    public var newBestShare: Double {
        return TimeSummary.share(newBestCount, of: count)
    }

    private static func share(_ part: Int, of total: Int) -> Double {
        if total <= 0 { return 0 }
        return Double(part) / Double(total)
    }
}

/// One histogram bar: seconds in `lower ..< upper`.
public struct HistogramBin: Hashable, Sendable {
    public let lower: Int
    public let upper: Int
    public let count: Int

    public init(lower: Int, upper: Int, count: Int) {
        self.lower = lower
        self.upper = upper
        self.count = count
    }
}

/// A statistics bucket: mode plus preset raw value, or `"custom"` for every custom difficulty of the mode (as
/// `InfiniteProgress.bucketKey` groups them).
public struct BucketKey: Hashable, Sendable {
    public static let customKey: String = "custom"

    public let mode: GameMode
    /// `Preset.rawValue` or `customKey`.
    public let difficultyKey: String

    public init(mode: GameMode, difficultyKey: String) {
        self.mode = mode
        self.difficultyKey = difficultyKey
    }

    /// The bucket of a game's request.
    public init(request: GenerationRequest) {
        self.mode = request.mode
        self.difficultyKey = request.difficulty.preset?.rawValue ?? BucketKey.customKey
    }
}

/// Pure statistics over `[HistoryRecord]` (PLAN-teach §4.6). Only `outcome == .completed` counts; nothing is stored.
public enum HistoryStats {

    /// Histogram bar widths tried in order (seconds); beyond them, multiples of the last.
    public static let histogramWidths: [Int] = [30, 60, 120, 300, 600]

    /// Completed records, in their given order; with a bucket, only that bucket's.
    public static func completed(_ records: [HistoryRecord], in bucket: BucketKey?) -> [HistoryRecord] {
        return records.filter { (r: HistoryRecord) -> Bool in
            guard r.outcome == .completed else { return false }
            guard let key = bucket else { return true }
            return BucketKey(request: r.request) == key
        }
    }

    /// Summary of the completed records among `records`; nil if there are none.
    public static func summary(_ records: [HistoryRecord]) -> TimeSummary? {
        let done: [HistoryRecord] = completed(records, in: nil)
        if done.isEmpty { return nil }
        let seconds: [Int] = done.map { (r: HistoryRecord) -> Int in r.seconds }
        var total: Int = 0
        var best: Int = Int.max
        var assisted: Int = 0
        var mistakes: Int = 0
        var newBest: Int = 0
        for r in done {
            total += r.seconds
            best = min(best, r.seconds)
            if r.assisted { assisted += 1 }
            if r.mistakes > 0 { mistakes += 1 }
            if r.newBest { newBest += 1 }
        }
        return TimeSummary(count: done.count, best: best, median: median(seconds) ?? 0, mean: total / done.count,
                           assistedCount: assisted, withMistakesCount: mistakes, newBestCount: newBest)
    }

    /// Middle value; for an even count the mean of the two middle values, rounded down; nil when empty.
    public static func median(_ values: [Int]) -> Int? {
        if values.isEmpty { return nil }
        let sorted: [Int] = values.sorted()
        let mid: Int = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        let sum: Int = sorted[mid - 1] + sorted[mid]
        return Int((Double(sum) / 2).rounded(.down))
    }

    /// Equal-width bars covering every value: the first width of `histogramWidths` that needs at most `maxBins` bars
    /// (bars start at a multiple of the width), else the smallest multiple of 600 s that does. Negative values count as
    /// 0; `maxBins` below 1 counts as 1. [] for no values. Empty bars inside the range are kept.
    public static func histogram(_ seconds: [Int], maxBins: Int) -> [HistogramBin] {
        if seconds.isEmpty { return [] }
        let values: [Int] = seconds.map { (s: Int) -> Int in max(0, s) }
        let limit: Int = max(1, maxBins)
        let low: Int = values.min() ?? 0
        let high: Int = values.max() ?? 0
        var width: Int = 0
        for w in histogramWidths where binCount(low: low, high: high, width: w) <= limit {
            width = w
            break
        }
        if width == 0 {
            let last: Int = histogramWidths[histogramWidths.count - 1]
            var factor: Int = 2
            while binCount(low: low, high: high, width: last * factor) > limit {
                factor += 1
            }
            width = last * factor
        }
        let start: Int = (low / width) * width
        let n: Int = binCount(low: low, high: high, width: width)
        var counts = [Int](repeating: 0, count: n)
        for v in values {
            counts[(v - start) / width] += 1
        }
        var bins: [HistogramBin] = []
        for b in 0..<n {
            let lower: Int = start + b * width
            bins.append(HistogramBin(lower: lower, upper: lower + width, count: counts[b]))
        }
        return bins
    }

    private static func binCount(low: Int, high: Int, width: Int) -> Int {
        return high / width - low / width + 1
    }

    /// Buckets with completed games: most games first, then mode order (classic, killer), then easy, medium, hard,
    /// expert, custom.
    public static func buckets(_ records: [HistoryRecord]) -> [(key: BucketKey, count: Int)] {
        var counts: [BucketKey: Int] = [:]
        for r in records where r.outcome == .completed {
            counts[BucketKey(request: r.request), default: 0] += 1
        }
        var result: [(key: BucketKey, count: Int)] = []
        for (key, count) in counts {
            result.append((key: key, count: count))
        }
        result.sort { (a: (key: BucketKey, count: Int), b: (key: BucketKey, count: Int)) -> Bool in
            if a.count != b.count { return a.count > b.count }
            let ra: (Int, Int) = rank(a.key)
            let rb: (Int, Int) = rank(b.key)
            if ra.0 != rb.0 { return ra.0 < rb.0 }
            if ra.1 != rb.1 { return ra.1 < rb.1 }
            return a.key.difficultyKey < b.key.difficultyKey
        }
        return result
    }

    /// (mode index, difficulty index); unknown difficulty keys sort after custom.
    private static func rank(_ key: BucketKey) -> (Int, Int) {
        let modeIndex: Int = GameMode.allCases.firstIndex(of: key.mode) ?? GameMode.allCases.count
        let presets: [String] = Preset.allCases.map { (p: Preset) -> String in p.rawValue }
        var difficultyIndex: Int = presets.count + 1
        if let i = presets.firstIndex(of: key.difficultyKey) {
            difficultyIndex = i
        } else if key.difficultyKey == BucketKey.customKey {
            difficultyIndex = presets.count
        }
        return (modeIndex, difficultyIndex)
    }
}
