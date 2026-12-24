import SwiftUI

/// Board micro-motion (improvement plan A1-1, A1-3, A1-4, A1-5): the placed digit, the highlight fills, the
/// placeholder → board swap and the number-pad count. One gate for all of them, the rule of `LessonView.frozen` and
/// `GameContent.flashStill`: Reduce Motion, or UI tests without `-uitest-motion 1`, show the end state at once.
/// When the gate is closed every animation is nil and every transition is the identity, so an animated transaction
/// from elsewhere (a rotation, the idle hint's flash) cannot run them either.
enum BoardMotion {
    /// A placed digit grows in (A1-1).
    static let digitDuration: Double = 0.18
    /// Scale a placed digit starts from.
    static let digitStartScale: CGFloat = 0.7
    /// Selection / peer / same-digit fills cross-fade (A1-3).
    static let fillDuration: Double = 0.12
    /// Generating placeholder → board cross-fade (A1-4).
    static let arriveDuration: Double = 0.25
    /// Remaining count roll and the dimming of an exhausted key (A1-5); the beads of the minefield rails and dial.
    static let keyDuration: Double = 0.2
    /// The error slash of a wrong mark, and the change to and from its red (polish P8, B8).
    static let errorDuration: Double = 0.15

    /// True when the board may animate.
    static func isOn(reduceMotion: Bool, config: UITestConfig) -> Bool {
        if reduceMotion {
            return false
        }
        if config.isUITest && !config.motion {
            return false
        }
        return true
    }

    /// `delay`: the cell's place in a wave (`BoardCascade`); 0 = at once.
    static func digitAnimation(_ on: Bool, delay: Double = 0) -> Animation? {
        return on ? Animation.easeOut(duration: digitDuration).delay(delay) : nil
    }

    /// `delay` as in `digitAnimation`, so the slash of a wrong mark comes with its mark.
    static func errorAnimation(_ on: Bool, delay: Double = 0) -> Animation? {
        return on ? Animation.easeOut(duration: errorDuration).delay(delay) : nil
    }

    /// Pencil marks that come back where a digit leaves (erase, undo) wait for the digit's fade, then fade in
    /// (follow-up F1), so the two never show together.
    static let notesDuration: Double = 0.12

    static func notesAnimation(_ on: Bool) -> Animation? {
        return on ? Animation.easeOut(duration: notesDuration).delay(digitDuration) : nil
    }

    /// Notes that 「自动笔记」 changes (polish P8, B7). `delay` nil: the cell is not in a wave, and its notes change at
    /// once, as they do for a manual note and an undo.
    static func waveNotesAnimation(_ on: Bool, delay: Double?) -> Animation? {
        guard on, let wait = delay else { return nil }
        return Animation.easeOut(duration: notesDuration).delay(wait)
    }

    static func fillAnimation(_ on: Bool) -> Animation? {
        return on ? Animation.easeOut(duration: fillDuration) : nil
    }

    static func arriveAnimation(_ on: Bool) -> Animation? {
        return on ? Animation.easeInOut(duration: arriveDuration) : nil
    }

    static func keyAnimation(_ on: Bool) -> Animation? {
        return on ? Animation.easeOut(duration: keyDuration) : nil
    }

    /// A digit scales 0.7 → 1 with opacity as it lands and fades as it leaves (erase, undo, restart).
    @MainActor
    static func digitTransition(_ on: Bool) -> AnyTransition {
        if !on {
            return AnyTransition.identity
        }
        let landing: AnyTransition = AnyTransition.scale(scale: digitStartScale).combined(with: AnyTransition.opacity)
        return AnyTransition.asymmetric(insertion: landing, removal: AnyTransition.opacity)
    }

    /// Pencil marks fade in (only under `notesAnimation`, i.e. when the cell's digit changed; a note toggle carries no
    /// animation and shows at once) and leave at once.
    @MainActor
    static func notesTransition(_ on: Bool) -> AnyTransition {
        if !on {
            return AnyTransition.identity
        }
        return AnyTransition.asymmetric(insertion: AnyTransition.opacity, removal: AnyTransition.identity)
    }

    /// Placeholder and board cross-fade.
    @MainActor
    static func arriveTransition(_ on: Bool) -> AnyTransition {
        return on ? AnyTransition.opacity : AnyTransition.identity
    }

    /// The remaining count rolls down as digits are placed and up on erase / undo.
    @MainActor
    static func countTransition(_ on: Bool, remaining: Int) -> ContentTransition {
        return on ? ContentTransition.numericText(value: Double(remaining)) : ContentTransition.identity
    }
}
