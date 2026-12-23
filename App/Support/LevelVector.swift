import SwiftUI

/// A list of levels that SwiftUI can animate as one value (polish P8, B6): the `animatableData` of a `Canvas` that draws
/// many small things, each at its own level. Only the entries that change move, so the rest of the drawing stays still.
///
/// Lists of different lengths can be mixed: a missing entry counts as 0, also for `==` (`[] == [0, 0]`), so `zero` is a
/// zero for every length. The arithmetic does not clamp, because SwiftUI adds up differences that may be negative;
/// what is drawn is read through `level`, which does.
struct LevelVector: VectorArithmetic, Sendable {
    private(set) var values: [Double]

    init(_ values: [Double] = []) {
        self.values = values
    }

    /// Entry `k` as it is; 0 outside the list.
    func raw(_ k: Int) -> Double {
        return k >= 0 && k < values.count ? values[k] : 0
    }

    /// Entry `k` as a level, 0...1.
    func level(_ k: Int) -> Double {
        return min(1, max(0, raw(k)))
    }

    // MARK: - VectorArithmetic

    static var zero: LevelVector {
        return LevelVector()
    }

    static func == (a: LevelVector, b: LevelVector) -> Bool {
        for k in 0..<max(a.values.count, b.values.count) where a.raw(k) != b.raw(k) {
            return false
        }
        return true
    }

    static func + (a: LevelVector, b: LevelVector) -> LevelVector {
        return combined(a, b) { (x: Double, y: Double) -> Double in x + y }
    }

    static func - (a: LevelVector, b: LevelVector) -> LevelVector {
        return combined(a, b) { (x: Double, y: Double) -> Double in x - y }
    }

    mutating func scale(by factor: Double) {
        for k in values.indices {
            values[k] *= factor
        }
    }

    var magnitudeSquared: Double {
        return values.reduce(0) { (sum: Double, value: Double) -> Double in sum + value * value }
    }

    private static func combined(_ a: LevelVector, _ b: LevelVector,
                                 _ operation: (Double, Double) -> Double) -> LevelVector {
        var result: [Double] = []
        let count: Int = max(a.values.count, b.values.count)
        result.reserveCapacity(count)
        for k in 0..<count {
            result.append(operation(a.raw(k), b.raw(k)))
        }
        return LevelVector(result)
    }
}
