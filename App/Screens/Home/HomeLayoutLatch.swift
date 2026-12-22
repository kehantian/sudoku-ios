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
    /// The quiet period (seconds) after the last frame report or navigation change before `settle` may end the hold
    /// (debounce, restarted by every report). Settle only confirms (R2): it ends the hold on the latch itself or on a
    /// frame the latch cannot describe, never on a "latch + clear strip" frame. CI measured a bar frame 410 ms after the
    /// commit on a loaded iPhone 17e (Y3c plan §1.0).
    static let settleSeconds: Double = 0.6
    /// The cap wait in seconds. A commit starts one wait and re-observing its latch can restart it once (B5-1).
    /// Two waits bound the hold even during a continuous same-width resize. The cap adopts the last frame. CI checks
    /// that every frame change after a commit lands inside this budget (`test18_TabBarPop` A2, `test24` B).
    static let maxHoldSeconds: Double = 1.5

    /// Two frames are the same frame: equal size and top edge within the sub-point tolerance.
    static func isSame(_ a: HomeFrame, _ b: HomeFrame) -> Bool {
        return abs(a.width - b.width) <= widthTolerance && abs(a.height - b.height) <= widthTolerance
            && abs(a.minY - b.minY) <= widthTolerance
    }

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

/// The latch's memory (APP-21 F2a, review blockers 1 and 2, hold/settle blockers N1-N3, Y3c rules R1-R3): value type,
/// so the rules are unit-tested without a view.
///
/// - `latched`: the bar-visible frame, kept through the whole push → pop-commit transition.
/// - `latchedIsRest`: `latched` was taken from an at-rest report (empty path, no hold) or by the end of a hold
///   (`settle` / `expire`). A rest latch is never replaced while holding.
/// - **Max-chrome principle (R1, B5-2, B3-2, B4-3).** On an empty path, Home at rest has the MOST chrome (large title
///   expanded, tab bar shown); every transitional frame has less chrome and is taller: bar-less, bar sliding in, inline
///   title, mid-animation. A latch that is not rest (a pushed launch had no rest frame) therefore follows an empty-path
///   frame only when it cannot fit inside it (`HomeLayoutLatch.latchedViewport` is nil): the bar-less 763 is replaced by
///   the bar-visible 712, and nothing the latch fits (a taller transient 732, an inline-title 764 @ 108, a returning
///   first frame 1050 @ 150 after 1010 @ 190) ever grows it back. There is no recovery to an earlier frame. A sub-rest
///   transient (1010 @ 190 in 1050 → 1010 → 1050) is held until the cap, which then adopts the last frame: at most one
///   relayout, and only if such a frame exists (CI checks that none does, `test24_HomeLayoutProbe`, invariant A3).
///   On iPhone the title stands in the bar row (`HomeMetrics.titleInBarRow`), as high as the bar of a pushed screen, so
///   there only the tab bar changes the frame.
/// - `holding`: armed **by navigation** (`navigate(pathIsEmpty: false)`, N1), not only by a geometry callback: a push
///   with no changed frame while pushed, or a first bar-less frame after the path emptied, no longer skips the hold.
///   The path empties first and the bar (and so the frame) follows; until the hold ends the home is either still
///   bar-less or animating to its bar-visible frame. Frames seen in that window neither replace a rest `latched` nor are
///   laid out unlatched: while holding, an empty path still lays the page out in the latch whenever it fits.
/// - `last`: the last frame reported, whatever the path; the end of a hold adopts it.
/// - `revision`: bumped by every report and every navigation change. `HomeView` starts the quiet wait for the current
///   revision (`.task(id: revision)`) and `settle(revision:)` ignores any other.
/// - **Settle confirms, the cap adopts (R2, N2).** `settle` (after `HomeLayoutLatch.settleSeconds` of quiet) ends the
///   hold only when that changes nothing visible or the layout is already live: `last` is the latch, or the latch cannot
///   describe `last`. A quiet "latch plus clear strip" frame (the bar is not back yet, or still sliding: CI measured a
///   bar frame 410 ms after the commit on a loaded iPhone 17e) is not settled; the cap decides. So a late bar frame
///   causes no relayout at all, and a bar that never returns is adopted at the cap instead of the quiet wait.
/// - `commitGeneration`: bumped when a hold's path empties (the commit), **not** by frame reports.
/// - `capToken`: keys the cap wait (`HomeLayoutLatch.maxHoldSeconds`). The commit bumps it, and the first report
///   matching the latch AFTER the commit may bump it once more to give a brief transition time to finish (B4-1); a
///   frame-first commit that already matches the latch does not spend that extension (R3). Subsequent matches keep the
///   same token (B5-1). `expire(capToken:pathIsEmpty:)` ends the hold with the last reported frame even during a
///   continuous resize. A re-push, a newer token or an ended hold makes an older wait a no-op. The end of a hold resets
///   the extension (`didExtendCap`), so states compare equal after a hold.
/// - `settle` and `expire` both take the **live** `app.path.isEmpty` read at wake-up and do nothing unless it and the
///   stored path are empty: the model can re-push before any observer delivered the change (B4-2).
///
/// What CI verifies on iPhone 17e, 17, 17 Pro Max and iPad Pro 13 (`uitest_home_probe`, `test18_TabBarPop` and
/// `test24_HomeLayoutProbe`): the page never relays out through a push, a cancelled swipe and a pop (A1); every frame
/// change after the commit lands inside the cap budget (A2); no frame with less chrome than rest is reported after the
/// commit (A3); a pushed-launch pop never grows the page back (B).
///
/// Still open (N3, bounded): a re-push before SwiftUI delivered a frame it already laid out (only after a pushed launch
/// and a programmatic re-push; a user tap cannot land between a layout pass and its callback). There is no
/// deterministic signal for it; the worst case is one relayout on the next pop.
struct HomeLatchState: Equatable {
    private(set) var latched: HomeFrame? = nil
    private(set) var latchedIsRest: Bool = false
    private(set) var holding: Bool = false
    private(set) var last: HomeFrame? = nil
    private(set) var pathIsEmpty: Bool = true
    private(set) var revision: Int = 0
    private(set) var commitGeneration: Int = 0
    private(set) var capToken: Int = 0
    /// The one cap extension of this hold was spent (B4-1, B5-1); reset by the commit and by the end of the hold.
    private(set) var didExtendCap: Bool = false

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
    /// `commitGeneration` (whichever of the navigation callback and the frame report sees it first). Returns true on
    /// that commit edge.
    @discardableResult
    private mutating func setPath(empty: Bool) -> Bool {
        var committed: Bool = false
        if empty && !pathIsEmpty && holding {
            commitGeneration += 1
            capToken += 1
            didExtendCap = false
            committed = true
        }
        pathIsEmpty = empty
        return committed
    }

    /// A frame reported by `onGeometryChange`.
    mutating func record(_ frame: HomeFrame, pathIsEmpty empty: Bool) {
        last = frame
        let committed: Bool = setPath(empty: empty)
        revision += 1
        if !empty {
            // Pushed: a rest latch is never touched (this frame is the bar-less one). A first frame while pushed
            // (fixture launch into a screen) leaves `latched` nil until the pop.
            holding = true
            return
        }
        if holding, let current = latched {
            if HomeLayoutLatch.isSame(current, frame) {
                // Allow a brief transition after the first latch sighting that follows the commit. A frame-first
                // commit (this very report emptied the path) does not spend it at t = 0 (R3). Finite on busy streams.
                if !didExtendCap && !committed {
                    capToken += 1
                    didExtendCap = true
                }
                return
            }
            if latchedIsRest {
                // Path emptied, the bar-visible frame is not confirmed yet: keep the latch until the hold ends.
                return
            }
            if HomeLayoutLatch.latchedViewport(latched: current, live: frame) != nil {
                // A frame the provisional latch fits has less chrome than it: transitional, never adopted (R1).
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
    /// came in since and the path is empty, the hold ends if that moves nothing (the last frame is the latch) or the
    /// latch cannot describe the last frame (the layout is already live). A quiet "latch plus clear strip" frame does
    /// not end it (R2, N2): the bar is not back, or still sliding; the cap decides. Any other revision, or a non-empty
    /// path, changes nothing.
    mutating func settle(revision expected: Int, pathIsEmpty live: Bool) {
        guard expected == revision, live, pathIsEmpty, holding else {
            return
        }
        if let frame = last, let current = latched, !HomeLayoutLatch.isSame(current, frame),
           HomeLayoutLatch.latchedViewport(latched: current, live: frame) != nil {
            // The latch plus clear space: quiet is not settled; the cap adopts the last frame if nothing changes.
            return
        }
        endHold()
    }

    /// `HomeLayoutLatch.maxHoldSeconds` passed since the commit or the one allowed restart for this `capToken`:
    /// the hold ends with the last reported frame whether or not reports are still coming in (B3-1). `live` is the
    /// path read at wake-up (B4-2). A newer token, a re-push (live or stored path non-empty) or an already ended hold
    /// changes nothing.
    mutating func expire(capToken expected: Int, pathIsEmpty live: Bool) {
        guard expected == capToken, live, pathIsEmpty, holding else {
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
        didExtendCap = false
    }
}
