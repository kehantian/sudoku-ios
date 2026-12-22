import Foundation

/// Seed formula for levels, random games and infinite streams. Callers pass `mode.seedName` and `difficulty.key`.
///
///     levelKey    = "sudoku-v1|<mode>|<difficultyKey>|<level>|<sub>"
///     randomKey   = "sudoku-v1|<mode>|<difficultyKey>|r<randomSeed>|0"
///     infiniteKey = "sudoku-v1|inf|<mode>|<difficultyKey>|<index>|<sub>"
///     baseSeed    = mix64(fnv1a64(key))
///     attempt a   = mix64(baseSeed &+ UInt64(a + 1) &* 0xD1B54A32D192ED03)
///
/// Level and random keys have five fields with a mode name in field 2; infinite keys have six
/// fields with the literal `inf` in field 2, so the key domains never overlap.
///
/// Changes to generated classic or killer content must bump `version`. Minefield has its own `MineTuning.seedNamespace`.
public enum SeedDerivation {
    public static let version: String = "sudoku-v1"
    public static let attemptMultiplier: UInt64 = 0xD1B5_4A32_D192_ED03

    public static func levelKey(mode: String, difficultyKey: String, level: Int, sub: Int) -> String {
        return "\(version)|\(mode)|\(difficultyKey)|\(level)|\(sub)"
    }

    public static func randomKey(mode: String, difficultyKey: String, randomSeed: UInt64) -> String {
        return "\(version)|\(mode)|\(difficultyKey)|r\(randomSeed)|0"
    }

    public static func infiniteKey(mode: String, difficultyKey: String, index: Int, sub: Int) -> String {
        return "\(version)|inf|\(mode)|\(difficultyKey)|\(index)|\(sub)"
    }

    public static func baseSeed(forKey key: String) -> UInt64 {
        return Hashing.mix64(Hashing.fnv1a64(key))
    }

    public static func attemptSeed(base: UInt64, attempt: Int) -> UInt64 {
        let step = UInt64(attempt + 1) &* attemptMultiplier
        return Hashing.mix64(base &+ step)
    }
}
