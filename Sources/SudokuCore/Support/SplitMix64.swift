import Foundation

/// Portable, deterministic 64-bit PRNG (SplitMix64). Used on every seeded path.
/// Never replace with `SystemRandomNumberGenerator` or anything based on `Hasher`.
public struct SplitMix64: Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Integer in `0..<n` (n >= 1): high word of the 128-bit product `next() * n`.
    /// No rejection step: when `n` does not divide 2^64, each result has either floor(2^64 / n) or ceil(2^64 / n)
    /// preimages, a relative bias below n / 2^64 (negligible for every `n` used here, but not exactly uniform).
    /// Changing the mapping could break compatibility with existing seeds and golden vectors.
    public mutating func below(_ n: Int) -> Int {
        precondition(n >= 1, "below(n) requires n >= 1")
        let product = next().multipliedFullWidth(by: UInt64(n))
        return Int(product.high)
    }

    /// Fisher-Yates, descending: for i in (1..<count).reversed() { swapAt(i, below(i + 1)) }.
    /// Makes no RNG call for arrays with fewer than two elements.
    public mutating func shuffle<T>(_ a: inout [T]) {
        guard a.count > 1 else { return }
        var i = a.count - 1
        while i >= 1 {
            let j = below(i + 1)
            if i != j { a.swapAt(i, j) }
            i -= 1
        }
    }
}
