import Foundation

/// The game clock as a pure state machine (teach E4b, PLAN-e4 §8.2, KT K4). Time is injected, so every order of
/// events is unit-testable.
///
/// The clock runs only while the scene is active, no lesson sheet is open and the game is not stopped (a frozen
/// fixture, or a completed or closed game). Invariant after every call:
/// `isRunning == sceneActive && !lessonOpen && !isStopped`.
/// A transition to running sets `runningSince = date` only when it was not running (idempotent: never twice); a
/// transition out of running folds `date - runningSince` into the base exactly once.
public struct PlayClock: Hashable, Sendable {
    /// Seconds played before `runningSince`.
    public private(set) var baseSeconds: TimeInterval
    /// Start of the current running stretch; nil while not running.
    public private(set) var runningSince: Date?
    /// The scene is active (false at init).
    public private(set) var sceneActive: Bool
    /// A lesson sheet opened from explain mode is showing (false at init).
    public private(set) var lessonOpen: Bool
    /// Frozen fixture, completed or closed: never runs again.
    public private(set) var isStopped: Bool

    /// `stopped`: a frozen fixture (screenshots stay stable).
    public init(elapsedSeconds: Int, stopped: Bool) {
        self.baseSeconds = TimeInterval(max(0, elapsedSeconds))
        self.runningSince = nil
        self.sceneActive = false
        self.lessonOpen = false
        self.isStopped = stopped
    }

    public var isRunning: Bool {
        return runningSince != nil
    }

    /// Whole seconds played at `date` (a date before the running stretch counts as no extra time).
    public func elapsed(at date: Date) -> Int {
        var total: TimeInterval = baseSeconds
        if let since = runningSince {
            total += max(0, date.timeIntervalSince(since))
        }
        return Int(total)
    }

    /// Scene active / not active (foreground, background, the game screen appearing or disappearing).
    public mutating func setScene(active: Bool, at date: Date) {
        sceneActive = active
        update(at: date)
    }

    /// The lesson sheet opened / closed. Closing resumes only when the scene is active.
    public mutating func setLesson(open: Bool, at date: Date) {
        lessonOpen = open
        update(at: date)
    }

    /// Folds the running part, then never runs again (completion, skip).
    public mutating func stop(at date: Date) {
        isStopped = true
        update(at: date)
    }

    /// Elapsed back to 0; keeps running iff it was running (the gate is unchanged).
    public mutating func restart(at date: Date) {
        baseSeconds = 0
        if runningSince != nil {
            runningSince = date
        }
    }

    private mutating func update(at date: Date) {
        let shouldRun: Bool = sceneActive && !lessonOpen && !isStopped
        if shouldRun {
            if runningSince == nil {
                runningSince = date
            }
        } else if let since = runningSince {
            baseSeconds += max(0, date.timeIntervalSince(since))
            runningSince = nil
        }
    }
}
