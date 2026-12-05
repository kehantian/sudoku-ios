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
/// snaps them back. Instead, `HomeView` records its frame while the path is empty (`latched`, the bar-visible
/// frame) and, while it is not, lays the page out in that frame:
/// - the metrics come from the latched size, so hero, switch and tiles keep their sizes;
/// - `top` = latched.minY − live.minY pushes the content down to where it was at rest (iPad's top bar);
/// - `bottom` = the rest of the live height (iPhone's bottom bar), clear space.
/// After the commit the live frame equals the latched one, so nothing relayouts.
///
/// The latch is dropped (the live frame is used, one relayout at commit) when it cannot describe the live frame: the
/// width differs (rotation, Stage Manager), the latched frame starts below the live one by a negative amount, does not
/// fit into the live height, or the difference is larger than any tab bar (`maxBarSlack`).
enum HomeLayoutLatch {
    /// Width equality tolerance (points).
    static let widthTolerance: CGFloat = 0.5
    /// The most clear space (top + bottom) the latch fills: larger than any tab bar (iPhone bottom bar about 83 pt
    /// with its inset, iPad top bar about 60 pt), so a Stage Manager height change falls back to the live frame.
    static let maxBarSlack: CGFloat = 150

    /// Whether `HomeView` takes `frame` as the bar-visible frame: only while the path is empty.
    static func shouldLatch(pathIsEmpty: Bool) -> Bool {
        return pathIsEmpty
    }

    /// The viewport of the page for the `live` frame. `latched` is nil before the first bar-visible frame was seen
    /// (and after a fixture launch that starts pushed).
    static func viewport(latched: HomeFrame?, live: HomeFrame, pathIsEmpty: Bool) -> HomeViewport {
        let liveViewport = HomeViewport(size: live.size, top: 0, bottom: 0)
        if pathIsEmpty {
            return liveViewport
        }
        guard let frame = latched else {
            return liveViewport
        }
        if abs(frame.width - live.width) > widthTolerance {
            return liveViewport
        }
        let rawTop: CGFloat = frame.minY - live.minY
        let rawBottom: CGFloat = live.height - rawTop - frame.height
        // Sub-point noise in either direction is rounded away; anything beyond it is a different frame.
        if rawTop < -widthTolerance || rawBottom < -widthTolerance || rawTop + rawBottom > maxBarSlack {
            return liveViewport
        }
        return HomeViewport(size: frame.size, top: max(0, rawTop), bottom: max(0, rawBottom))
    }
}
