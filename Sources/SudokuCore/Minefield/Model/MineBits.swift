import Foundation

/// 81-bit cell set for the minefield mode: `lo` holds cells 0...63, `hi` holds cells 64...80 (bits 0...16).
/// Two words instead of `UInt128`, which the package's macOS 13 deployment target does not guarantee.
/// Cell index `i = row * 9 + col`, as in `Board`.
///
/// Invariant (M-25 / CORE-12): `hi & ~hiMask == 0`, so the set never holds a cell outside 0...80. The words are
/// publicly read-only; every mutation goes through `init(lo:hi:)` (which masks `hi`) or the range-checked
/// `insert` / `remove`, and every set operation below rebuilds through `init(lo:hi:)`.
public struct MineBits: Hashable, Sendable {
    public private(set) var lo: UInt64
    public private(set) var hi: UInt64

    /// Valid bits of `hi` (cells 64...80).
    public static let hiMask: UInt64 = (UInt64(1) << 17) - 1

    public static let empty = MineBits(lo: 0, hi: 0)
    /// All 81 cells.
    public static let all = MineBits(lo: UInt64.max, hi: hiMask)

    /// Bits outside the 81 cells are cleared.
    public init(lo: UInt64, hi: UInt64) {
        self.lo = lo
        self.hi = hi & MineBits.hiMask
    }

    public init() {
        self.lo = 0
        self.hi = 0
    }

    /// Every element must be in 0...80.
    public init<S: Sequence>(cells: S) where S.Element == Int {
        self.lo = 0
        self.hi = 0
        for i in cells { insert(i) }
    }

    public var isEmpty: Bool { lo == 0 && hi == 0 }

    public var count: Int { lo.nonzeroBitCount + hi.nonzeroBitCount }

    public func contains(_ i: Int) -> Bool {
        precondition(i >= 0 && i < 81, "MineBits cell out of range")
        if i < 64 { return (lo >> UInt64(i)) & 1 == 1 }
        return (hi >> UInt64(i - 64)) & 1 == 1
    }

    public mutating func insert(_ i: Int) {
        precondition(i >= 0 && i < 81, "MineBits cell out of range")
        if i < 64 {
            lo |= UInt64(1) << UInt64(i)
        } else {
            hi |= UInt64(1) << UInt64(i - 64)
        }
    }

    public mutating func remove(_ i: Int) {
        precondition(i >= 0 && i < 81, "MineBits cell out of range")
        if i < 64 {
            lo &= ~(UInt64(1) << UInt64(i))
        } else {
            hi &= ~(UInt64(1) << UInt64(i - 64))
        }
    }

    public func inserting(_ i: Int) -> MineBits {
        var copy = self
        copy.insert(i)
        return copy
    }

    public func removing(_ i: Int) -> MineBits {
        var copy = self
        copy.remove(i)
        return copy
    }

    public func union(_ other: MineBits) -> MineBits {
        return MineBits(lo: lo | other.lo, hi: hi | other.hi)
    }

    public func intersection(_ other: MineBits) -> MineBits {
        return MineBits(lo: lo & other.lo, hi: hi & other.hi)
    }

    public func subtracting(_ other: MineBits) -> MineBits {
        return MineBits(lo: lo & ~other.lo, hi: hi & ~other.hi)
    }

    public func symmetricDifference(_ other: MineBits) -> MineBits {
        return MineBits(lo: lo ^ other.lo, hi: hi ^ other.hi)
    }

    /// The 81-cell complement.
    public var complement: MineBits {
        return MineBits(lo: ~lo, hi: ~hi)
    }

    public func isSubset(of other: MineBits) -> Bool {
        return lo & ~other.lo == 0 && hi & ~other.hi == 0
    }

    public func isDisjoint(with other: MineBits) -> Bool {
        return lo & other.lo == 0 && hi & other.hi == 0
    }

    /// Number of cells in `self ∩ other`.
    public func intersectionCount(_ other: MineBits) -> Int {
        return (lo & other.lo).nonzeroBitCount + (hi & other.hi).nonzeroBitCount
    }

    /// Lowest cell, or nil when empty.
    public var first: Int? {
        if lo != 0 { return lo.trailingZeroBitCount }
        if hi != 0 { return 64 + hi.trailingZeroBitCount }
        return nil
    }

    /// Cells in ascending order.
    public var cells: [Int] {
        var result: [Int] = []
        result.reserveCapacity(count)
        var w = lo
        while w != 0 {
            result.append(w.trailingZeroBitCount)
            w &= w &- 1
        }
        w = hi
        while w != 0 {
            result.append(64 + w.trailingZeroBitCount)
            w &= w &- 1
        }
        return result
    }
}
