import Foundation

/// The idle-hint countdown as a pure state machine (APP-18, PLAN-idle-hint §2), in the `PlayClock` style: time is
/// injected, so every order of events is unit-testable.
///
/// The countdown runs only while the game screen is eligible (setting on, scene active, screen visible, no explain,
/// no lesson sheet, no dialog, game not finished; `IdleHintGate` in the app). It measures wall-clock time, not the
/// play clock. Rules:
/// - Gaining eligibility starts a fresh countdown at that moment (it is reset, never frozen).
/// - Losing eligibility stops it (no deadline).
/// - Activity while eligible restarts it from the activity's date and ends a hold and a suppression.
/// - `markShown()` (a hint is showing) holds it: no deadline until the next activity or the next gain of
///   eligibility (losing eligibility hides the hint), so there is at most one hint per quiet stretch.
/// - `suppress()` (the engine had nothing to show) stops it until the next activity only: regaining eligibility
///   (back from the background, another tab) does not end it, so the same board is never traced again without
///   input (APP-18 review B3).
public struct IdleHintTimer: Hashable, Sendable {
    /// Two minutes of continuous quiet time (KT Q1 default).
    public static let defaultDelay: TimeInterval = 120

    /// Seconds of quiet time before a hint is due.
    public let delay: TimeInterval
    /// Eligible right now.
    public private(set) var isEligible: Bool
    /// Start of the current quiet stretch (the gain of eligibility or the last activity); nil while not eligible.
    public private(set) var quietSince: Date?
    /// A hint is showing: no deadline until the next activity or the next gain of eligibility.
    public private(set) var isHeld: Bool
    /// There was nothing to show: no deadline until the next activity (eligibility changes keep it).
    public private(set) var isSuppressed: Bool

    /// `delay` below 0 counts as 0.
    public init(delay: TimeInterval = IdleHintTimer.defaultDelay) {
        self.delay = max(0, delay)
        self.isEligible = false
        self.quietSince = nil
        self.isHeld = false
        self.isSuppressed = false
    }

    /// Idempotent while the value does not change: a repeated `true` keeps the running countdown. A change ends a
    /// shown hint's hold but never a suppression.
    public mutating func setEligible(_ eligible: Bool, at date: Date) {
        if eligible == isEligible { return }
        isEligible = eligible
        isHeld = false
        quietSince = eligible ? date : nil
    }

    /// Any input on the game screen: a new quiet stretch starts at `date` (only while eligible); a hold and a
    /// suppression end. The only way out of a suppression.
    public mutating func activity(at date: Date) {
        isHeld = false
        isSuppressed = false
        if isEligible {
            quietSince = date
        }
    }

    /// A hint is now showing (one per quiet stretch).
    public mutating func markShown() {
        isHeld = true
    }

    /// The engine had nothing to show: wait for the next activity instead of retrying (also across a loss and a
    /// gain of eligibility).
    public mutating func suppress() {
        isSuppressed = true
    }

    /// When a hint is due; nil while not eligible, held or suppressed.
    public var deadline: Date? {
        guard isEligible, !isHeld, !isSuppressed, let since = quietSince else { return nil }
        return since.addingTimeInterval(delay)
    }

    /// True at or after the deadline.
    public func isDue(at date: Date) -> Bool {
        guard let due = deadline else { return false }
        return date >= due
    }
}
