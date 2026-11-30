import Foundation

/// Portable hashes for seed derivation and fingerprints (never `Hasher`).
public enum Hashing {
    public static let fnvOffsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    public static let fnvPrime: UInt64 = 0x0000_0100_0000_01B3

    /// FNV-1a, 64 bit: `h ^= b; h = h &* prime` for every byte.
    public static func fnv1a64(_ bytes: [UInt8]) -> UInt64 {
        var h = fnvOffsetBasis
        for b in bytes {
            h ^= UInt64(b)
            h = h &* fnvPrime
        }
        return h
    }

    /// FNV-1a over the UTF-8 bytes of `s`.
    public static func fnv1a64(_ s: String) -> UInt64 {
        return fnv1a64(Array(s.utf8))
    }

    /// Finaliser: equals `SplitMix64(seed: x).next()`.
    public static func mix64(_ x: UInt64) -> UInt64 {
        var rng = SplitMix64(seed: x)
        return rng.next()
    }
}
