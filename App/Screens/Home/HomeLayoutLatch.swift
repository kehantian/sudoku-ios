import CoreGraphics

/// The home's frame in window (global) coordinates: size plus the top edge. Only these two matter for the latch.
struct HomeFrame: Equatable {
    let width: CGFloat
    let height: CGFloat
    let minY: CGFloat

    init(width: CGFloat, height: CGFloat, minY: CGFloat) {
        self.width = width
        self.height = height
        self.minY = minY
    }

    init(size: CGSize, minY: CGFloat) {
        self.init(width: size.width, height: size.height, minY: minY)
    }

    var size: CGSize {
        return CGSize(width: width, height: height)
    }
}

/// What `HomeView` lays its page out in: the size `HomeMetrics` is computed from, and the clear space above and
/// below the page inside the live frame.
struct HomeViewport: Equatable {
    let size: CGSize
    let top: CGFloat
    let bottom: CGFloat
}

/// Latches the home's tab-bar-visible frame while a screen is pushed on top of it (APP-21 F2a).
///
/// The tab bar is hidden exactly while `app.path` is non-empty, and the path only empties when an interactive
/// swipe-back **commits**. While the finger is held the home revealed under the sliding screen therefore has the
/// bar-less frame, which is taller (iPhone: the bottom bar is missing) and, on iPad, starts higher (the top bar is
/// missing). Computing `HomeMetrics` from that frame moves the hero, the mode switch and the tiles, and the commit
/// snaps them back. Instead, `HomeView` keeps the bar-visible frame (`HomeLatchState.latched`) and, while a screen is
/// pushed, lays the page out in that frame:
/// - the metrics come from the latched size, so hero, switch and tiles keep their sizes;
/// - `top` = latched.minY − live.minY pushes the content down to where it was at rest (iPad's top bar);
/// - `bottom` = the rest of the live height (iPhone's bottom bar), clear space.
///
/// The live frame is always one coherent sample (size and top edge of the same `GeometryReader` pass, never a size
/// from this pass with a top edge from a previous callback). The latch is dropped (the live frame is used, one
/// relayout) when it cannot describe the live frame: the width differs (rotation, Stage Manager), the latched frame
/// starts below the live one, does not fit into the live height, or the difference is larger than any tab bar
/// (`maxBarSlack`).
enum HomeLayoutLatch {
    /// Width equality / sub-point noise tolerance (points).
    static let widthTolerance: CGFloat = 0.5
    /// The most clear space (top + bottom) the latch fills: larger than any tab bar (iPhone bottom bar about 83 pt
    /// with its inset, iPad top bar about 60 pt), so a Stage Manager height change falls back to the live frame.
    static let maxBarSlack: CGFloat = 150
    /// The quiet period (seconds) after the last frame report or navigation change before the last reported frame
    /// replaces the latch (debounce, restarted by every report). A provisional value: the interactive-pop commit and
    /// the tab bar's reappearance are assumed to take about a third of a second; not measured.
    static let settleSeconds: Double = 0.6
    /// The longest the old latch is kept after the path emptied, however many frames keep coming in (seconds, B3-1).
    /// Without it a continuous same-width resize (reports that never stay quiet for `settleSeconds`) would keep the
    /// page at the old height with a growing clear strip for as long as the reports last. A provisional value (2.5 ×
    /// the quiet period), not measured.
    static let maxHoldSeconds: Double = 1.5

    /// The viewport of the page that keeps `latched` inside `live`, or nil when the latch cannot describe `live`.
    static func latchedViewport(latched: HomeFrame, live: HomeFrame) -> HomeViewport? {
        if abs(latched.width - live.width) > widthTolerance {
            return nil
        }
        let rawTop: CGFloat = latched.minY - live.minY
        let rawBottom: CGFloat = live.height - rawTop - latched.height
        // Sub-point noise in either direction is rounded away; anything beyond it is a different frame.
        if rawTop < -widthTolerance || rawBottom < -widthTolerance || rawTop + rawBottom > maxBarSlack {
            return nil
        }
        return HomeViewport(size: latched.size, top: max(0, rawTop), bottom: max(0, rawBottom))
    }
}

/// The latch's memory (APP-21 F2a, review blockers 1 and 2, then hold/settle blockers N1-N3): value type, so the rules
/// are unit-tested without a view.
///
/// - `latched`: the bar-visible frame, kept through the whole push → pop-commit transition.
/// - `latchedIsRest`: `latched` was taken from an at-rest report (empty path, no hold) or confirmed by `settle`. A
///   latch that is not rest (a pushed launch had no rest frame: the first frame after the pop may still be the bar-less
///   one) follows every frame reported with an empty path until `settle`, so it is never older than what the home
///   displays (N3).
/// - `holding`: armed **by navigation** (`navigate(pathIsEmpty: false)`, N1), not only by a geometry callback: a push
///   with no changed frame while pushed, or a first bar-less frame after the path emptied, no longer skips the hold.
///   The path empties first and the bar (and so the frame) follows; until `settle` the home therefore is either still
///   bar-less or animating to its bar-visible frame. Frames seen in that window neither replace a rest `latched` (they
///   may be transitional) nor are laid out unlatched: while holding, an empty path still lays the page out in the latch
///   whenever it fits.
/// - `last`: the last frame reported, whatever the path; `settle` takes it.
/// - `revision`: bumped by every report and every navigation change. `HomeView` starts the settle wait for the current
///   revision (`.task(id: revision)`) and `settle(revision:)` ignores any other: promotion happens only after
///   `HomeLayoutLatch.settleSeconds` without a new frame or navigation change (N2), also when a cancelled wait still
///   gets to run (a stale task can never adopt a frame, with or without cancellation).
/// - `commitGeneration`: bumped when a hold's path empties (the commit), **not** by frame reports. `HomeView` starts a
///   second wait of `HomeLayoutLatch.maxHoldSeconds` for it and `expire(generation:)` ends the hold with the last
///   reported frame even though reports kept restarting the debounce (B3-1: a continuous resize releases the old
///   viewport). A re-push or a newer commit makes an older generation a no-op.
/// - A latch that is not rest (pushed launch) follows an empty-path frame only when it no longer fits inside that frame
///   (`HomeLayoutLatch.latchedViewport`): the bar-less 763 is replaced by the bar-visible 712, but a taller transient
///   (732) after 712 does not displace it, so 712 → 732 → 712 is not produced (B3-2).
///
/// What is **not** known: whether UIKit reports the path change and the bar-visible frame in one update or in two, in
/// which order on iPhone and iPad, and whether the frame animates while the bar slides in (no device or simulator
/// trace was available). The rules hold for each: one update (the frame is already the latched one, nothing moves),
/// two updates or an animated frame (the latch fits every intermediate frame within `maxBarSlack`, so the page does
/// not move; the settled frame is adopted after a quiet period), a bar that never returns (the last frame is adopted
/// after the quiet period). A mid-transition frame that stays unchanged for the whole quiet period cannot be told from
/// a settled one; that bound (0.6 s) is an assumption, not a measurement.
struct HomeLatchState: Equatable {
    private(set) var latched: HomeFrame? = nil
    private(set) var latchedIsRest: Bool = false
    private(set) var holding: Bool = false
    private(set) var last: HomeFrame? = nil
    private(set) var pathIsEmpty: Bool = true
    private(set) var revision: Int = 0
    private(set) var commitGeneration: Int = 0

    init() {
    }

    /// The path became empty or non-empty (`HomeView`: `onChange(of: app.path.isEmpty, initial: true)`). A non-empty
    /// path arms the hold at once, whether or not a frame is ever reported while pushed (N1); an empty path only
    /// restarts the settle wait.
    mutating func navigate(pathIsEmpty empty: Bool) {
        setPath(empty: empty)
        revision += 1
        if !empty {
            holding = true
        }
    }

    /// Records the path state; the edge "was pushed, now empty" while holding is the commit and starts a new
    /// `commitGeneration` (whichever of the navigation callback and the frame report sees it first).
    private mutating func setPath(empty: Bool) {
        if empty && !pathIsEmpty && holding {
            commitGeneration += 1
        }
        pathIsEmpty = empty
    }

    /// A frame reported by `onGeometryChange`.
    mutating func record(_ frame: HomeFrame, pathIsEmpty empty: Bool) {
        last = frame
        setPath(empty: empty)
        revision += 1
        if !empty {
            // Pushed: a rest latch is never touched (this frame is the bar-less one). A first frame while pushed
            // (fixture launch into a screen) leaves `latched` nil until the pop.
            holding = true
            return
        }
        if holding, let current = latched {
            if latchedIsRest {
                // Path emptied, the bar-visible frame is not confirmed yet: keep the latch until `settle`.
                return
            }
            if HomeLayoutLatch.latchedViewport(latched: current, live: frame) != nil {
                // A provisional latch (pushed launch) that still fits this frame is the smaller, bar-visible one and
                // this frame is a taller transient: keep it (B3-2). A frame it cannot fit (712 after a bar-less 763
                // latch: the latch is taller) replaces it below.
                return
            }
        }
        // At rest, or a provisional latch that cannot fit the frame: the latch follows what is displayed.
        latched = frame
        latchedIsRest = !holding
    }

    /// The viewport for `live` (the same `GeometryReader` pass as the frame it is computed from).
    func viewport(live: HomeFrame, pathIsEmpty empty: Bool) -> HomeViewport {
        let liveViewport = HomeViewport(size: live.size, top: 0, bottom: 0)
        guard let frame = latched else {
            return liveViewport
        }
        if empty && !holding {
            return liveViewport
        }
        return HomeLayoutLatch.latchedViewport(latched: frame, live: live) ?? liveViewport
    }

    /// `HomeLayoutLatch.settleSeconds` passed since the report / navigation change that was `revision`: when nothing
    /// came in since and the path is empty, the last reported frame is the settled bar-visible one (or, when the bar
    /// never returned, the frame the home really has). Any other revision, or a non-empty path, changes nothing.
    mutating func settle(revision expected: Int) {
        guard expected == revision, pathIsEmpty, holding else {
            return
        }
        endHold()
    }

    /// `HomeLayoutLatch.maxHoldSeconds` passed since the commit that was `commitGeneration`: the hold ends with the
    /// last reported frame whether or not reports are still coming in (B3-1). A newer commit, a re-push (non-empty
    /// path) or an already ended hold changes nothing.
    mutating func expire(generation expected: Int) {
        guard expected == commitGeneration, pathIsEmpty, holding else {
            return
        }
        endHold()
    }

    private mutating func endHold() {
        if let frame = last {
            latched = frame
            latchedIsRest = true
        }
        holding = false
    }
}
