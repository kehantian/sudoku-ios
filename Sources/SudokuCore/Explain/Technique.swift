import Foundation

/// One shared technique vocabulary for grader levels, explain steps and lessons (PLAN-teach D4, §3.2).
///
/// Classic levels 1...6 and killer levels 1...5 are the numbers of `ClassicTechnique` / `KillerTechnique`.
/// `trial` and `reveal` are explain-only (tiers 2 and 3) and never enter a grade.
/// Teach E1 produces classic tier-1 steps only; the killer and explain-only cases are defined now so that later
/// batches add behaviour without renaming anything.
public enum Technique: String, Codable, Hashable, Sendable, CaseIterable {
    // Classic levels 1...6 (also used by killer, except xWing).
    case nakedSingle
    case hiddenSingle
    case lockedCandidates
    case pair
    case triple
    case xWing
    // Killer only.
    case cageCombination
    case ruleOf45
    case cageEnumeration
    case ruleOf45Multi
    // Explain-only tiers.
    case trial
    case reveal

    /// Classic grader level 1...6; nil for killer-only and explain-only techniques.
    public var classicLevel: Int? {
        switch self {
        case .nakedSingle: return ClassicTechnique.nakedSingle
        case .hiddenSingle: return ClassicTechnique.hiddenSingle
        case .lockedCandidates: return ClassicTechnique.lockedCandidates
        case .pair: return ClassicTechnique.pairs
        case .triple: return ClassicTechnique.triples
        case .xWing: return ClassicTechnique.xWing
        case .cageCombination: return nil
        case .ruleOf45: return nil
        case .cageEnumeration: return nil
        case .ruleOf45Multi: return nil
        case .trial: return nil
        case .reveal: return nil
        }
    }

    /// Killer grader level 1...5 as in `KillerTechnique`; nil for xWing and explain-only techniques.
    public var killerLevel: Int? {
        switch self {
        case .nakedSingle: return KillerTechnique.nakedSingle
        case .hiddenSingle: return KillerTechnique.hiddenSingle
        case .lockedCandidates: return KillerTechnique.lockedCandidates
        case .pair: return KillerTechnique.pairs
        case .triple: return KillerTechnique.triples
        case .xWing: return nil
        case .cageCombination: return KillerTechnique.cageCombination
        case .ruleOf45: return KillerTechnique.ruleOf45
        case .cageEnumeration: return KillerTechnique.cageEnumeration
        case .ruleOf45Multi: return KillerTechnique.ruleOf45Multi
        case .trial: return nil
        case .reveal: return nil
        }
    }

    /// True for the three sum techniques that exist only in killer.
    public var isKillerOnly: Bool {
        switch self {
        case .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing:
            return false
        case .cageCombination, .ruleOf45, .cageEnumeration, .ruleOf45Multi:
            return true
        case .trial, .reveal:
            return false
        }
    }

    /// False for the explain-only tiers `trial` and `reveal`.
    public var isGraded: Bool {
        switch self {
        case .nakedSingle, .hiddenSingle, .lockedCandidates, .pair, .triple, .xWing:
            return true
        case .cageCombination, .ruleOf45, .cageEnumeration, .ruleOf45Multi:
            return true
        case .trial, .reveal:
            return false
        }
    }
}
