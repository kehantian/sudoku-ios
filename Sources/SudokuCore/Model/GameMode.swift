import Foundation

/// Game mode: classic sudoku, killer sudoku or minefield sudoku (「雷区数独」, plan §6.3).
///
/// Adding `minefield` is additive for the encoding: "classic" and "killer" encode exactly as before. An older build
/// that meets "minefield" fails to decode it (plan §6.5), which is why minefield saves live in `mf-` files.
public enum GameMode: String, Codable, Sendable, CaseIterable {
    case classic
    case killer
    case minefield

    /// The two sudoku modes (classic and killer), for code and tests that only make sense on a sudoku grid
    /// (plan §6.4).
    public static let sudokuModes: [GameMode] = [.classic, .killer]

    /// Mode field of the `SeedDerivation` keys: the raw value for classic and killer (unchanged, so their levels stay
    /// the same), `MineTuning.seedNamespace` ("minefield.v1") for minefield (D23).
    public var seedName: String {
        switch self {
        case .classic, .killer:
            return rawValue
        case .minefield:
            return MineTuning.seedNamespace
        }
    }
}

/// Difficulty presets that own a numbered level list.
public enum Preset: String, Codable, Sendable, CaseIterable {
    case easy
    case medium
    case hard
    case expert
}

/// Clamps `value` into `range`.
func clampInt(_ value: Int, _ range: ClosedRange<Int>) -> Int {
    return min(max(value, range.lowerBound), range.upperBound)
}

/// Custom classic difficulty: target clue count and highest allowed technique level.
public struct ClassicCustom: Codable, Hashable, Sendable {
    public static let cluesRange: ClosedRange<Int> = 22...50
    public static let techniqueRange: ClosedRange<Int> = 1...7
    public static let defaultClues: Int = 32
    public static let defaultTechnique: Int = 3

    public var clues: Int
    public var maxTechnique: Int

    public init(clues: Int = ClassicCustom.defaultClues, maxTechnique: Int = ClassicCustom.defaultTechnique) {
        self.clues = clampInt(clues, ClassicCustom.cluesRange)
        self.maxTechnique = clampInt(maxTechnique, ClassicCustom.techniqueRange)
    }

    /// The same values clamped into their ranges (decoded values are not clamped automatically).
    public var clamped: ClassicCustom {
        return ClassicCustom(clues: clues, maxTechnique: maxTechnique)
    }
}

/// Custom killer difficulty: maximum cage size and number of revealed digits.
public struct KillerCustom: Codable, Hashable, Sendable {
    public static let cageRange: ClosedRange<Int> = 2...5
    public static let givensRange: ClosedRange<Int> = 0...20
    public static let defaultMaxCageSize: Int = 4
    public static let defaultGivens: Int = 0

    public var maxCageSize: Int
    public var givens: Int

    public init(maxCageSize: Int = KillerCustom.defaultMaxCageSize, givens: Int = KillerCustom.defaultGivens) {
        self.maxCageSize = clampInt(maxCageSize, KillerCustom.cageRange)
        self.givens = clampInt(givens, KillerCustom.givensRange)
    }

    public var clamped: KillerCustom {
        return KillerCustom(maxCageSize: maxCageSize, givens: givens)
    }
}

/// Difficulty of a game: a preset or a custom parameter set.
public enum Difficulty: Codable, Hashable, Sendable {
    case preset(Preset)
    case customClassic(ClassicCustom)
    case customKiller(KillerCustom)
    /// Custom minefield difficulty (plan §4.3, K-M12). Synthesized coding adds the JSON key "customMinefield"; the
    /// encodings of the other cases are unchanged.
    case customMinefield(MinefieldCustom)

    /// Stable key used in seed strings: "easy" | ... | "custom-c32-t3" | "custom-m4-g0" | "custom-n2-c24-t3".
    public var key: String {
        switch self {
        case .preset(let preset):
            return preset.rawValue
        case .customClassic(let custom):
            let c = custom.clamped
            return "custom-c\(c.clues)-t\(c.maxTechnique)"
        case .customKiller(let custom):
            let c = custom.clamped
            return "custom-m\(c.maxCageSize)-g\(c.givens)"
        case .customMinefield(let custom):
            return custom.key
        }
    }

    /// The preset, or nil for custom difficulties.
    public var preset: Preset? {
        switch self {
        case .preset(let preset):
            return preset
        case .customClassic:
            return nil
        case .customKiller:
            return nil
        case .customMinefield:
            return nil
        }
    }
}

/// Where the seed of a generated game comes from.
/// Encoded by hand so that 64-bit random seeds survive JSON as hex strings.
public enum SeedSource: Codable, Hashable, Sendable {
    case level(Int)
    /// Legacy v0.1 random/custom games; no longer created by the UI but still decodable and playable.
    case random(UInt64)
    /// 1-based index in the infinite stream of (mode, difficulty.key). JSON: {"kind":"infinite","index":12}.
    case infinite(Int)

    private enum CodingKeys: String, CodingKey {
        case kind
        case level
        case seed
        case index
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        if kind == "level" {
            let n = try container.decode(Int.self, forKey: .level)
            self = .level(n)
        } else if kind == "random" {
            let hex = try container.decode(String.self, forKey: .seed)
            guard let value = UInt64(hex, radix: 16) else {
                throw DecodingError.dataCorruptedError(forKey: .seed, in: container, debugDescription: "bad seed")
            }
            self = .random(value)
        } else if kind == "infinite" {
            let n = try container.decode(Int.self, forKey: .index)
            self = .infinite(n)
        } else {
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "bad kind")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .level(let n):
            try container.encode("level", forKey: .kind)
            try container.encode(n, forKey: .level)
        case .random(let seed):
            try container.encode("random", forKey: .kind)
            try container.encode(String(seed, radix: 16), forKey: .seed)
        case .infinite(let n):
            try container.encode("infinite", forKey: .kind)
            try container.encode(n, forKey: .index)
        }
    }
}

/// Everything needed to (re)generate a puzzle deterministically.
public struct GenerationRequest: Codable, Hashable, Sendable {
    public var mode: GameMode
    public var difficulty: Difficulty
    public var source: SeedSource

    public init(mode: GameMode, difficulty: Difficulty, source: SeedSource) {
        self.mode = mode
        self.difficulty = difficulty
        self.source = source
    }
}
