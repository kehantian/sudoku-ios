import Foundation

/// Result of a logic grader run.
public struct Grade: Codable, Hashable, Sendable {
    /// Classic 1...7, killer 1...6; the top value means "beyond the implemented techniques".
    public let level: Int
    /// False iff the implemented techniques got stuck (level is the "beyond" value).
    public let solved: Bool
    /// Index = technique level; value = number of passes that used it.
    public let techniqueCounts: [Int]

    public init(level: Int, solved: Bool, techniqueCounts: [Int]) {
        self.level = level
        self.solved = solved
        self.techniqueCounts = techniqueCounts
    }
}

/// Classic technique levels (PLAN 2.6).
public enum ClassicTechnique {
    public static let nakedSingle: Int = 1
    public static let hiddenSingle: Int = 2
    public static let lockedCandidates: Int = 3
    public static let pairs: Int = 4
    public static let triples: Int = 5
    public static let xWing: Int = 6
    public static let beyond: Int = 7
}

/// Killer technique levels (PLAN 2.8.6).
public enum KillerTechnique {
    public static let cageCombination: Int = 1
    public static let nakedSingle: Int = 1
    public static let hiddenSingle: Int = 2
    public static let ruleOf45: Int = 3
    public static let cageEnumeration: Int = 3
    public static let lockedCandidates: Int = 4
    public static let pairs: Int = 4
    public static let ruleOf45Multi: Int = 4
    public static let triples: Int = 5
    public static let beyond: Int = 6
}
