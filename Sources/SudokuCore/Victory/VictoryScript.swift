import Foundation

// The victory screen's choreography and confetti (APP-8, PLAN-app8 §2, §5, §6), as pure values: the App only maps
// stages to views and haptics to `SensoryFeedback`, and draws `Confetti.state` in a Canvas. Deterministic (no clock,
// no system randomness: `SplitMix64` only), so the rules are unit-tested here (`VictoryScriptTests`).

/// The facts of one completion that the victory screen shows (the App's `CompletionSummary`).
public struct VictoryFacts: Hashable, Sendable {
    public var seconds: Int
    public var hints: Int
    public var mistakes: Int
    /// The progress write reported a new best time: the first completion of a level (or of an infinite bucket), or a
    /// time faster than the stored best. Always false for legacy random games and stale infinite completions.
    public var isNewBestTime: Bool
    /// A stored best time existed before this run (read BEFORE the progress write). Tells a first clear from a
    /// beaten best (`record`).
    public var hadBestTime: Bool
    /// Streak after this puzzle (infinite games only).
    public var streak: Int?
    public var isNewBestStreak: Bool

    public init(seconds: Int, hints: Int, mistakes: Int, isNewBestTime: Bool, hadBestTime: Bool, streak: Int?,
                isNewBestStreak: Bool) {
        self.seconds = seconds
        self.hints = hints
        self.mistakes = mistakes
        self.isNewBestTime = isNewBestTime
        self.hadBestTime = hadBestTime
        self.streak = streak
        self.isNewBestStreak = isNewBestStreak
    }

    /// Per criterion (PLAN-app8 D3): ① completed (always) · ② no hint · ③ no mistake. For anything that needs to know
    /// WHICH criterion was met (the drawn stars do not say it any more).
    public var starCriteria: [Bool] {
        return [true, hints == 0, mistakes == 0]
    }

    /// How many criteria were met (1...3).
    public var earnedStars: Int {
        var n: Int = 0
        for met in starCriteria where met {
            n += 1
        }
        return n
    }

    /// The three stars as drawn, earned first (KT Dec 9): two earned = [true, true, false] (★★☆), never ★☆★. The
    /// staggered reveal (`VictoryScript.make`) therefore pops the earned stars first.
    public var stars: [Bool] {
        let earned: Int = earnedStars
        return (0..<3).map { (k: Int) -> Bool in k < earned }
    }

    /// Which "new record" this completion is (KT Q3, 2026-12-03): the first clear of a level (or the first completion
    /// in an infinite bucket), or a later run that beat the earlier best. Legacy random games never set
    /// `isNewBestTime`, so they are never a record.
    public var record: VictoryRecord {
        if !isNewBestTime {
            return VictoryRecord.noRecord
        }
        return hadBestTime ? VictoryRecord.beatBest : VictoryRecord.firstClear
    }

    /// The extra record fanfare (trophy, gold time, second confetti shower, 「新纪录」 in the time label).
    public var celebratesRecord: Bool {
        return record != VictoryRecord.noRecord
    }

    /// The new-best-streak fanfare (PLAN-app8 D5): a new best streak of at least 2 (a real earlier best was beaten).
    public var celebratesStreak: Bool {
        guard let current = streak else { return false }
        return isNewBestStreak && current >= 2
    }
}

/// Kind of time record of a completion (`VictoryFacts.record`).
public enum VictoryRecord: Hashable, Sendable {
    case noRecord
    case firstClear
    case beatBest
}

/// One haptic of the sequence (the App maps it to `SensoryFeedback`).
public enum VictoryHaptic: Hashable, Sendable {
    /// `.impact(weight: .heavy, intensity:)`.
    case heavy(Double)
    /// `.impact(flexibility: .rigid, intensity:)`.
    case rigid(Double)
    case success
}

/// Reveal stages, in order. A view element is visible from its stage on (`stage >= .x`).
public enum VictoryStage: Int, CaseIterable, Comparable, Hashable, Sendable {
    case backdrop = 0
    case cannons = 1
    case card = 2
    case seal = 3
    case title = 4
    case star1 = 5
    case star2 = 6
    case star3 = 7
    /// The time starts counting up.
    case timeCount = 8
    /// The time lands (the one success haptic).
    case timeLands = 9
    /// Trophy + second shower (records only).
    case record = 10
    case chip1 = 11
    case chip2 = 12
    case chip3 = 13
    /// 下一关 / 返回 and the glints.
    case buttons = 14
    /// Everything still. The confetti layer ends on its own at its last piece's expiry (`Confetti.boundMs`), not at
    /// this beat.
    case settled = 15

    public static func < (lhs: VictoryStage, rhs: VictoryStage) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }

    /// Whom a tap on the victory screen belongs to: until the buttons are there it skips the celebration, from then on
    /// it is theirs alone. Nothing is lost by that: at the `.buttons` beat every confetti piece is in the air and every
    /// haptic has played, so there is nothing left to skip, and the settled beat follows by itself
    /// (`VictoryScript.settleAfterButtonsMs`).
    public var tapSkips: Bool {
        return self < VictoryStage.buttons
    }
}

/// One step of the sequence: at `ms` after completion, reveal `stage` and play `haptic` (if any).
public struct VictoryBeat: Hashable, Sendable {
    public let ms: Int
    public let stage: VictoryStage
    public let haptic: VictoryHaptic?

    public init(ms: Int, stage: VictoryStage, haptic: VictoryHaptic?) {
        self.ms = ms
        self.stage = stage
        self.haptic = haptic
    }
}

/// The whole sequence of one completion (PLAN-app8 §2.1-§2.3).
public struct VictoryScript: Hashable, Sendable {
    public let beats: [VictoryBeat]
    /// Time of the `.settled` beat (the last one).
    public let settleMs: Int
    public let motion: Bool

    /// Extra delay of the chips and buttons when the record fanfare plays (§2.2).
    public static let recordShiftMs: Int = 300
    /// Extra delay of the chips after the first one when the new-best-streak fanfare plays (§2.3).
    public static let streakShiftMs: Int = 150
    /// Time of the first chip without shifts.
    public static let chip1Ms: Int = 2000
    /// `.buttons` → `.settled` at least this long (the last confetti falls meanwhile).
    public static let settleAfterButtonsMs: Int = 600

    public init(beats: [VictoryBeat], settleMs: Int, motion: Bool) {
        self.beats = beats
        self.settleMs = settleMs
        self.motion = motion
    }

    /// The first chip's time (also when the streak embers fire).
    public static func chip1Ms(_ facts: VictoryFacts) -> Int {
        return chip1Ms + (facts.celebratesRecord ? recordShiftMs : 0)
    }

    /// The sequence for `facts`. `motion == false` (Reduce Motion, VoiceOver, UI tests): one beat at 0 ms that shows
    /// the final frame, with the one `.success`.
    public static func make(_ facts: VictoryFacts, motion: Bool) -> VictoryScript {
        if !motion {
            let still = VictoryBeat(ms: 0, stage: VictoryStage.settled, haptic: VictoryHaptic.success)
            return VictoryScript(beats: [still], settleMs: 0, motion: false)
        }
        let stars: [Bool] = facts.stars
        let record: Bool = facts.celebratesRecord
        let streak: Bool = facts.celebratesStreak
        let r: Int = record ? recordShiftMs : 0
        let s: Int = streak ? streakShiftMs : 0
        var list: [VictoryBeat] = []
        list.append(VictoryBeat(ms: 0, stage: VictoryStage.backdrop, haptic: nil))
        list.append(VictoryBeat(ms: 100, stage: VictoryStage.cannons, haptic: VictoryHaptic.heavy(0.9)))
        list.append(VictoryBeat(ms: 250, stage: VictoryStage.card, haptic: nil))
        list.append(VictoryBeat(ms: 400, stage: VictoryStage.seal, haptic: nil))
        list.append(VictoryBeat(ms: 550, stage: VictoryStage.title, haptic: nil))
        let starStages: [VictoryStage] = [VictoryStage.star1, VictoryStage.star2, VictoryStage.star3]
        let starIntensity: [Double] = [0.55, 0.75, 0.95]
        for k in 0..<3 {
            let haptic: VictoryHaptic? = stars[k] ? VictoryHaptic.rigid(starIntensity[k]) : nil
            list.append(VictoryBeat(ms: 800 + 150 * k, stage: starStages[k], haptic: haptic))
        }
        list.append(VictoryBeat(ms: 1250, stage: VictoryStage.timeCount, haptic: nil))
        list.append(VictoryBeat(ms: 1850, stage: VictoryStage.timeLands, haptic: VictoryHaptic.success))
        if record {
            list.append(VictoryBeat(ms: 2050, stage: VictoryStage.record, haptic: VictoryHaptic.heavy(1.0)))
        }
        let chip1Haptic: VictoryHaptic? = streak ? VictoryHaptic.heavy(0.8) : nil
        list.append(VictoryBeat(ms: chip1Ms + r, stage: VictoryStage.chip1, haptic: chip1Haptic))
        list.append(VictoryBeat(ms: 2120 + r + s, stage: VictoryStage.chip2, haptic: nil))
        list.append(VictoryBeat(ms: 2240 + r + s, stage: VictoryStage.chip3, haptic: nil))
        let buttonsMs: Int = 2400 + r + s
        list.append(VictoryBeat(ms: buttonsMs, stage: VictoryStage.buttons, haptic: nil))
        let pieces: [ConfettiPiece] = Confetti.plan(facts, seed: Confetti.seed(facts))
        let confettiEnd: Int = Confetti.endMs(pieces)
        let settle: Int = max(buttonsMs + settleAfterButtonsMs, confettiEnd)
        list.append(VictoryBeat(ms: settle, stage: VictoryStage.settled, haptic: nil))
        return VictoryScript(beats: list, settleMs: settle, motion: true)
    }

    /// The haptic of the beat that reveals `stage`, nil if none.
    public func haptic(at stage: VictoryStage) -> VictoryHaptic? {
        for beat in beats where beat.stage == stage {
            return beat.haptic
        }
        return nil
    }

    /// A skip (tap before settle, Reduce Motion turned on) after the beats up to `firedUpTo` ms have played (-1: none):
    /// `.success` when the success beat has not played yet, else nil (exactly one success per completion).
    public func skipHaptic(firedUpTo: Int) -> VictoryHaptic? {
        for beat in beats where beat.haptic == VictoryHaptic.success && beat.ms <= firedUpTo {
            return nil
        }
        return VictoryHaptic.success
    }
}

// MARK: - Confetti

/// Shape of a confetti piece.
public enum ConfettiShape: Int, Hashable, Sendable {
    /// Thin strip that flips as it falls.
    case strip = 0
    case disc = 1
    /// Four-point star (the record shower).
    case star = 2
    /// Small bright spark (white sparks, streak embers).
    case spark = 3
}

/// The burst a piece belongs to.
public enum ConfettiBurst: Int, Hashable, Sendable, CaseIterable {
    /// Two cannons, bottom corners, up and inward (2 × 36).
    case cannons = 0
    /// White sparks mixed into the cannons (12).
    case sparks = 1
    /// Record: gold stars falling from the top edge (36).
    case recordShower = 2
    /// New best streak: embers rising from the card's lower part (12).
    case embers = 3
}

/// One piece, in unit space (x: 0 = left edge, 1 = right edge; y: 0 = top, 1 = bottom), times in seconds after
/// completion. Motion with linear drag towards a terminal velocity:
/// x(τ) = x0 + vx (1 − e^(−kτ)) / k + sway · sin(swayRate τ + phase),
/// y(τ) = y0 + vt τ + (vy − vt)(1 − e^(−kτ)) / k, with τ = t − delay.
public struct ConfettiPiece: Hashable, Sendable {
    public let burst: ConfettiBurst
    public let shape: ConfettiShape
    /// 0, 1, 2: golds; 3: white; 4: the mode hue (App palette).
    public let colorSlot: Int
    public let x0: Double
    public let y0: Double
    public let vx: Double
    public let vy: Double
    /// Drag rate (1/s).
    public let drag: Double
    /// Terminal vertical velocity (unit/s, positive = down; negative for rising embers).
    public let terminal: Double
    public let sway: Double
    public let swayRate: Double
    public let phase: Double
    /// Rotation at τ = 0 (radians) and spin (radians/s).
    public let angle0: Double
    public let spin: Double
    /// Flips per second (strips only).
    public let flipRate: Double
    /// Size in points (the App scales it on iPad).
    public let size: Double
    public let delay: Double
    public let lifetime: Double

    public init(burst: ConfettiBurst, shape: ConfettiShape, colorSlot: Int, x0: Double, y0: Double, vx: Double,
                vy: Double, drag: Double, terminal: Double, sway: Double, swayRate: Double, phase: Double,
                angle0: Double, spin: Double, flipRate: Double, size: Double, delay: Double, lifetime: Double) {
        self.burst = burst
        self.shape = shape
        self.colorSlot = colorSlot
        self.x0 = x0
        self.y0 = y0
        self.vx = vx
        self.vy = vy
        self.drag = drag
        self.terminal = terminal
        self.sway = sway
        self.swayRate = swayRate
        self.phase = phase
        self.angle0 = angle0
        self.spin = spin
        self.flipRate = flipRate
        self.size = size
        self.delay = delay
        self.lifetime = lifetime
    }
}

/// Where and how one piece is drawn at a time.
public struct ConfettiState: Hashable, Sendable {
    public let x: Double
    public let y: Double
    public let angle: Double
    /// Horizontal scale (−1...1: the flip of a strip; 1 for other shapes).
    public let scaleX: Double
    /// 0 = not drawn.
    public let alpha: Double

    public init(x: Double, y: Double, angle: Double, scaleX: Double, alpha: Double) {
        self.x = x
        self.y = y
        self.angle = angle
        self.scaleX = scaleX
        self.alpha = alpha
    }
}

/// Confetti bursts and their closed-form motion (PLAN-app8 §6).
public enum Confetti {
    /// Hard cap of pieces per completion.
    public static let maxPieces: Int = 120
    /// Fade-in and fade-out lengths (s); alpha is exactly 0 at τ = lifetime.
    public static let fadeIn: Double = 0.08
    public static let fadeOut: Double = 0.35

    /// Deterministic seed of a completion (same facts → same confetti).
    public static func seed(_ facts: VictoryFacts) -> UInt64 {
        let a: UInt64 = UInt64(truncatingIfNeeded: facts.seconds) &* 0x9E37_79B9_7F4A_7C15
        let b: UInt64 = UInt64(truncatingIfNeeded: facts.hints &* 31 &+ facts.mistakes) &* 0xBF58_476D_1CE4_E5B9
        return a ^ b ^ 0xA8_0008
    }

    /// Every piece of a completion: cannons + sparks, the record shower, the streak embers, clamped to `maxPieces`
    /// (sparks are dropped first, then the tail of the list).
    public static func plan(_ facts: VictoryFacts, seed: UInt64) -> [ConfettiPiece] {
        var list: [ConfettiPiece] = burst(ConfettiBurst.cannons, seed: seed, start: 0.10)
        var sparks: [ConfettiPiece] = burst(ConfettiBurst.sparks, seed: seed &+ 1, start: 0.10)
        var extra: [ConfettiPiece] = []
        if facts.celebratesRecord {
            extra.append(contentsOf: burst(ConfettiBurst.recordShower, seed: seed &+ 2, start: 2.05))
        }
        if facts.celebratesStreak {
            let at: Double = Double(VictoryScript.chip1Ms(facts)) / 1000.0
            extra.append(contentsOf: burst(ConfettiBurst.embers, seed: seed &+ 3, start: at))
        }
        let room: Int = max(0, maxPieces - list.count - extra.count)
        if sparks.count > room {
            sparks = Array(sparks.prefix(room))
        }
        list.append(contentsOf: sparks)
        list.append(contentsOf: extra)
        if list.count > maxPieces {
            list = Array(list.prefix(maxPieces))
        }
        return list
    }

    /// Latest end (delay + lifetime) of the pieces in ms, rounded up; 0 for none.
    public static func endMs(_ pieces: [ConfettiPiece]) -> Int {
        var end: Double = 0
        for p in pieces {
            end = max(end, p.delay + p.lifetime)
        }
        return Int((end * 1000.0).rounded(.up))
    }

    /// The confetti layer is gone by this time (PLAN-app8 D7, §5): 3.0 s, 3.3 s with the record shower. Holds for
    /// every case, also when a new best streak delays the chips and the settled beat (embers end ≤ chip1 + 0.95 s).
    public static func boundMs(_ facts: VictoryFacts) -> Int {
        return 3000 + (facts.celebratesRecord ? VictoryScript.recordShiftMs : 0)
    }

    /// The pieces still to draw after a tap-to-skip at `ms` (APP-8 review fixes): only those already in flight
    /// (started, not yet ended); nothing that has not started yet (no later shower or embers after a skip).
    public static func inFlight(_ pieces: [ConfettiPiece], atMs ms: Int) -> [ConfettiPiece] {
        let t: Double = Double(ms) / 1000.0
        return pieces.filter { (p: ConfettiPiece) -> Bool in
            return p.delay <= t && p.delay + p.lifetime > t
        }
    }

    /// The pieces the layer draws: the whole plan, or after a skip at `skippedAtMs` only those in flight then.
    public static func pieces(_ facts: VictoryFacts, skippedAtMs: Int?) -> [ConfettiPiece] {
        let all: [ConfettiPiece] = Confetti.plan(facts, seed: Confetti.seed(facts))
        guard let skip = skippedAtMs else { return all }
        return Confetti.inFlight(all, atMs: skip)
    }

    /// Uniform double in 0..<1 from the generator.
    static func unit(_ rng: inout SplitMix64) -> Double {
        return Double(rng.next() >> 11) / 9_007_199_254_740_992.0
    }

    /// Uniform double in lo..<hi.
    static func range(_ rng: inout SplitMix64, _ lo: Double, _ hi: Double) -> Double {
        return lo + (hi - lo) * unit(&rng)
    }

    /// The pieces of one burst starting at `start` seconds.
    public static func burst(_ kind: ConfettiBurst, seed: UInt64, start: Double) -> [ConfettiPiece] {
        var rng = SplitMix64(seed: seed ^ (UInt64(kind.rawValue + 1) &* 0x94D0_49BB_1331_11EB))
        var out: [ConfettiPiece] = []
        switch kind {
        case .cannons:
            for i in 0..<72 {
                out.append(cannonPiece(&rng, left: i % 2 == 0, start: start))
            }
        case .sparks:
            for i in 0..<12 {
                out.append(sparkPiece(&rng, left: i % 2 == 0, start: start))
            }
        case .recordShower:
            for _ in 0..<36 {
                out.append(showerPiece(&rng, start: start))
            }
        case .embers:
            for _ in 0..<12 {
                out.append(emberPiece(&rng, start: start))
            }
        }
        return out
    }

    private static func cannonPiece(_ rng: inout SplitMix64, left: Bool, start: Double) -> ConfettiPiece {
        let side: Double = left ? 1.0 : -1.0
        let roll: Double = unit(&rng)
        let slot: Int
        if roll < 0.20 {
            slot = 4
        } else if roll < 0.28 {
            slot = 3
        } else {
            slot = rng.below(3)
        }
        let shape: ConfettiShape = unit(&rng) < 0.7 ? ConfettiShape.strip : ConfettiShape.disc
        let x0: Double = left ? range(&rng, -0.02, 0.04) : range(&rng, 0.96, 1.02)
        return ConfettiPiece(burst: ConfettiBurst.cannons, shape: shape, colorSlot: slot,
                             x0: x0, y0: range(&rng, 1.00, 1.04),
                             vx: side * range(&rng, 0.35, 0.85), vy: -range(&rng, 2.3, 3.1),
                             drag: range(&rng, 2.6, 3.4), terminal: range(&rng, 0.28, 0.42),
                             sway: range(&rng, 0.006, 0.02), swayRate: range(&rng, 5.0, 9.0),
                             phase: range(&rng, 0, 6.283), angle0: range(&rng, 0, 6.283),
                             spin: range(&rng, -7.0, 7.0), flipRate: range(&rng, 1.2, 2.6),
                             size: range(&rng, 7.0, 11.0), delay: start + range(&rng, 0, 0.12),
                             lifetime: range(&rng, 2.2, 2.6))
    }

    private static func sparkPiece(_ rng: inout SplitMix64, left: Bool, start: Double) -> ConfettiPiece {
        let side: Double = left ? 1.0 : -1.0
        let x0: Double = left ? range(&rng, 0.0, 0.03) : range(&rng, 0.97, 1.0)
        return ConfettiPiece(burst: ConfettiBurst.sparks, shape: ConfettiShape.spark, colorSlot: 3,
                             x0: x0, y0: range(&rng, 0.99, 1.02),
                             vx: side * range(&rng, 0.4, 0.9), vy: -range(&rng, 2.4, 3.2),
                             drag: range(&rng, 3.0, 3.8), terminal: range(&rng, 0.10, 0.18),
                             sway: 0, swayRate: 0, phase: 0, angle0: range(&rng, 0, 6.283),
                             spin: range(&rng, -3.0, 3.0), flipRate: 0, size: range(&rng, 5.0, 8.0),
                             delay: start + range(&rng, 0, 0.08), lifetime: range(&rng, 1.2, 1.6))
    }

    private static func showerPiece(_ rng: inout SplitMix64, start: Double) -> ConfettiPiece {
        return ConfettiPiece(burst: ConfettiBurst.recordShower, shape: ConfettiShape.star, colorSlot: rng.below(3),
                             x0: range(&rng, 0.03, 0.97), y0: range(&rng, -0.06, -0.01),
                             vx: range(&rng, -0.05, 0.05), vy: range(&rng, 0.2, 0.5),
                             drag: range(&rng, 1.5, 2.5), terminal: range(&rng, 0.9, 1.2),
                             sway: range(&rng, 0.008, 0.02), swayRate: range(&rng, 3.0, 6.0),
                             phase: range(&rng, 0, 6.283), angle0: range(&rng, 0, 6.283),
                             spin: range(&rng, -4.0, 4.0), flipRate: 0, size: range(&rng, 9.0, 13.0),
                             delay: start + range(&rng, 0, 0.15), lifetime: range(&rng, 0.9, 1.05))
    }

    private static func emberPiece(_ rng: inout SplitMix64, start: Double) -> ConfettiPiece {
        return ConfettiPiece(burst: ConfettiBurst.embers, shape: ConfettiShape.spark, colorSlot: rng.below(2),
                             x0: range(&rng, 0.30, 0.42), y0: range(&rng, 0.60, 0.64),
                             vx: range(&rng, -0.08, 0.08), vy: -range(&rng, 0.25, 0.45),
                             drag: range(&rng, 2.0, 3.0), terminal: -range(&rng, 0.03, 0.06),
                             sway: range(&rng, 0.004, 0.01), swayRate: range(&rng, 6.0, 10.0),
                             phase: range(&rng, 0, 6.283), angle0: 0, spin: range(&rng, -2.0, 2.0), flipRate: 0,
                             size: range(&rng, 4.0, 6.5), delay: start + range(&rng, 0, 0.1),
                             lifetime: range(&rng, 0.65, 0.85))
    }

    /// The piece at `t` seconds after completion (closed form; no state, no drift).
    public static func state(_ p: ConfettiPiece, at t: Double) -> ConfettiState {
        let tau: Double = t - p.delay
        if tau < 0 || tau >= p.lifetime - 1e-9 {
            return ConfettiState(x: p.x0, y: p.y0, angle: p.angle0, scaleX: 1, alpha: 0)
        }
        let k: Double = max(p.drag, 0.001)
        let e: Double = 1.0 - exp(-k * tau)
        let x: Double = p.x0 + p.vx * e / k + p.sway * sin(p.swayRate * tau + p.phase)
        let y: Double = p.y0 + p.terminal * tau + (p.vy - p.terminal) * e / k
        let angle: Double = p.angle0 + p.spin * tau
        let scaleX: Double = p.flipRate > 0 ? cos(2.0 * Double.pi * p.flipRate * tau + p.phase) : 1.0
        let fadeInPart: Double = min(1.0, tau / fadeIn)
        let fadeOutPart: Double = min(1.0, max(0.0, (p.lifetime - tau) / fadeOut))
        return ConfettiState(x: x, y: y, angle: angle, scaleX: scaleX, alpha: min(fadeInPart, fadeOutPart))
    }
}
