import Foundation

/// Numbered levels per (mode, preset) with deterministic sub-seed dedupe (PLAN 2.9).
public enum LevelCatalog {
    public static let levelCount: Int = 300

    private static let cache = SubSeedCache()

    /// Base seed of (mode, preset, level, sub-seed k).
    public static func levelSeed(mode: GameMode, preset: Preset, level: Int, sub: Int) -> UInt64 {
        let key = SeedDerivation.levelKey(mode: mode.rawValue, difficultyKey: preset.rawValue, level: level, sub: sub)
        return SeedDerivation.baseSeed(forKey: key)
    }

    /// Sub-seeds k for levels 1...n (memoised per mode and preset).
    public static func subSeeds(mode: GameMode, preset: Preset, through n: Int) -> [Int] {
        if n <= 0 { return [] }
        let key = mode.rawValue + "/" + preset.rawValue
        return cache.subSeeds(key: key, through: n) { (level: Int, k: Int) -> UInt64 in
            return LevelCatalog.levelSeed(mode: mode, preset: preset, level: level, sub: k)
        }
    }

    /// Base seed and sub-seed of a level (levels below 1 are treated as level 1).
    public static func baseSeed(mode: GameMode, preset: Preset, level: Int) -> (seed: UInt64, subSeed: Int) {
        let n = max(1, level)
        let ks = subSeeds(mode: mode, preset: preset, through: n)
        let k = ks[n - 1]
        return (levelSeed(mode: mode, preset: preset, level: n, sub: k), k)
    }

    /// Generic dedupe: for each level the smallest k whose solution fingerprint
    /// differs from all earlier levels.
    public static func resolveSubSeeds(count: Int, seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int] {
        var state = SubSeedState()
        state.extend(to: count, seedFor: seedFor)
        return state.subSeeds
    }
}

struct SubSeedState {
    var subSeeds: [Int] = []
    var seen: Set<UInt64> = []

    mutating func extend(to count: Int, seedFor: (_ level: Int, _ k: Int) -> UInt64) {
        while subSeeds.count < count {
            let level = subSeeds.count + 1
            var k = 0
            var found = false
            while !found {
                let grid = GridFiller.fill(SplitMix64(seed: seedFor(level, k)))
                let fp = Fingerprint.solution(grid)
                if seen.contains(fp) {
                    k += 1
                } else {
                    seen.insert(fp)
                    subSeeds.append(k)
                    found = true
                }
            }
        }
    }
}

/// Thread-safe memo of resolved sub-seed prefixes. The lock is held only here and the
/// seed closure never re-enters the cache.
final class SubSeedCache: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [String: SubSeedState] = [:]

    func subSeeds(key: String, through n: Int, seedFor: (_ level: Int, _ k: Int) -> UInt64) -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        var state = states[key] ?? SubSeedState()
        if state.subSeeds.count < n {
            state.extend(to: n, seedFor: seedFor)
            states[key] = state
        }
        return Array(state.subSeeds.prefix(n))
    }
}
