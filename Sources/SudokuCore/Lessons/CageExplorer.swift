import Foundation

/// The combination explorer of 笼子：凑数 (teach E5b, COPY-E5-E6-FINAL §3.2, §4.3): a cage of 2–4 cells and a sum; the
/// digit combinations come from `CageCombinations.table`. The sum is always clamped to the sums the cell count can
/// make (2 cells 3–17, 3 cells 6–24, 4 cells 10–30), and changing the cell count re-clamps it, so there is always at
/// least one combination. Pure value; the app keeps one per card while the lesson is open and never saves it.
public struct CageExplorer: Hashable, Sendable {
    public static let minCells: Int = 2
    public static let maxCells: Int = 4
    /// The free explorer (card 2) starts in the middle of the 3-cell range (6–24).
    public static let freeCells: Int = 3
    public static let freeSum: Int = 15

    public private(set) var cells: Int
    public private(set) var sum: Int

    /// `cells` is clamped to 2...4, then `sum` to the range of that cell count.
    public init(cells: Int, sum: Int) {
        let n: Int = min(max(cells, CageExplorer.minCells), CageExplorer.maxCells)
        self.cells = n
        self.sum = CageExplorer.clamp(sum, cells: n)
    }

    /// The explorer of an `exercise` card: "combo" = the free explorer (3 cells, 15), "combo.<cells>.<sum>" = a
    /// preset ("combo.2.3", "combo.2.10"); nil for any other name or a preset outside the ranges.
    public static func named(_ name: String) -> CageExplorer? {
        if name == "combo" {
            return CageExplorer(cells: CageExplorer.freeCells, sum: CageExplorer.freeSum)
        }
        let parts: [String] = name.split(separator: ".").map { (s: Substring) -> String in String(s) }
        guard parts.count == 3, parts[0] == "combo", let n = Int(parts[1]), let s = Int(parts[2]) else {
            return nil
        }
        guard n >= CageExplorer.minCells, n <= CageExplorer.maxCells, CageExplorer.sumRange(cells: n).contains(s) else {
            return nil
        }
        return CageExplorer(cells: n, sum: s)
    }

    /// Smallest ... largest sum of `cells` distinct digits (from `CageCombinations.table`; 2 cells: 3...17).
    public static func sumRange(cells: Int) -> ClosedRange<Int> {
        if let range = LessonMath.sumRange(cells: cells) {
            return range
        }
        return 0...0
    }

    /// `sum` moved into the range of `cells`.
    public static func clamp(_ sum: Int, cells: Int) -> Int {
        let range: ClosedRange<Int> = CageExplorer.sumRange(cells: cells)
        return min(max(sum, range.lowerBound), range.upperBound)
    }

    /// The combinations (9-bit masks), ordered by their digits: 1+9, 2+8, 3+7, 4+6.
    public var combinations: [UInt16] {
        let masks: [UInt16] = CageCombinations.masks(count: cells, sum: sum)
        return masks.sorted { (a: UInt16, b: UInt16) -> Bool in CageExplorer.precedes(a, b) }
    }

    public var canRemoveCell: Bool {
        return cells > CageExplorer.minCells
    }

    public var canAddCell: Bool {
        return cells < CageExplorer.maxCells
    }

    public var canLowerSum: Bool {
        return sum > CageExplorer.sumRange(cells: cells).lowerBound
    }

    public var canRaiseSum: Bool {
        return sum < CageExplorer.sumRange(cells: cells).upperBound
    }

    /// One cell fewer (not below 2); the sum is re-clamped. False when nothing changed.
    @discardableResult
    public mutating func removeCell() -> Bool {
        guard canRemoveCell else { return false }
        cells -= 1
        sum = CageExplorer.clamp(sum, cells: cells)
        return true
    }

    /// One cell more (not above 4); the sum is re-clamped. False when nothing changed.
    @discardableResult
    public mutating func addCell() -> Bool {
        guard canAddCell else { return false }
        cells += 1
        sum = CageExplorer.clamp(sum, cells: cells)
        return true
    }

    /// The sum minus 1 (not below the range). False when nothing changed.
    @discardableResult
    public mutating func lowerSum() -> Bool {
        guard canLowerSum else { return false }
        sum -= 1
        return true
    }

    /// The sum plus 1 (not above the range). False when nothing changed.
    @discardableResult
    public mutating func raiseSum() -> Bool {
        guard canRaiseSum else { return false }
        sum += 1
        return true
    }

    /// The digits of a mask, ascending.
    public static func digits(_ mask: UInt16) -> [Int] {
        var result: [Int] = []
        for d in 1...9 where mask & (UInt16(1) << UInt16(d - 1)) != 0 {
            result.append(d)
        }
        return result
    }

    /// "19", "1239": the digits side by side (the chip text and the `cage_combo_<digits>` identifier).
    public static func key(_ mask: UInt16) -> String {
        return CageExplorer.digits(mask).map { (d: Int) -> String in String(d) }.joined()
    }

    /// Lexicographic order of the digit lists (shorter first on a common prefix).
    static func precedes(_ a: UInt16, _ b: UInt16) -> Bool {
        let x: [Int] = CageExplorer.digits(a)
        let y: [Int] = CageExplorer.digits(b)
        let n: Int = min(x.count, y.count)
        for k in 0..<n where x[k] != y[k] {
            return x[k] < y[k]
        }
        return x.count < y.count
    }
}
