import SwiftUI

/// UI-test-only home layout probe (Y3c plan §1.4). Built only with `-uitest-home-probe on` (`UITestConfig.homeProbe`),
/// never in normal use: `HomeView` appends to its trace and shows the label only under that flag.
///
/// Label shape, e.g.
/// `"w=402.0 h=675.0 y=116.0 ta=54.0 wide=0 hero=171.3 tile=104.0 mini=139.3 hold=0 lat=675.0@116.0 ev=N1:1765000000000:0.0@0.0>0.0,F1:1765000000012:675.0@116.0>675.0"`
/// (every field always present, in this order; `HomeProbeRecord` in the UI tests rejects any other shape):
/// - `w`, `h`: the viewport size `HomeMetrics` is computed from (the latched size while a hold lays the page out in
///   the latch); `y`: the live frame's top edge in the window;
/// - `ta`: the title-bar allowance in use (`HomeMetrics.titleBarAllowance(regularWidth:accessibilitySize:)`);
/// - `wide`: 1 for the two-pane variant; `hero`, `tile`, `mini`: hero height, tile height, mini board side;
/// - `hold`: 1 while the latch holds; `lat`: the latched frame `<height>@<minY>` (`0.0@0.0` without one);
/// - `ev`: the newest `HomeProbeTrace.capacity` latch events, oldest first, `<kind><empty>:<ms>:<h>@<y>><vh>`: kind `F`
///   (frame report), `N` (navigation: the path became empty or not), `S` (the quiet wait ended the hold), `X` (the cap
///   ended the hold); empty `1` / `0` (the path); `ms` wall time since 1970 (the runner shares the host clock); the
///   frame (the reported one for `F`, the last one otherwise; `0.0@0.0` before any) and the viewport height laid out
///   for it (`vh`, 0.0 without a frame).
/// Numbers use one decimal (`%.1f`).
struct HomeProbeTrace: Equatable {
    /// How many events the label keeps (the newest).
    static let capacity: Int = 48

    private(set) var entries: [String] = []

    init() {
    }

    mutating func append(kind: Character, empty: Bool, frame: HomeFrame?, viewportHeight: CGFloat) {
        let height: CGFloat = frame?.height ?? 0
        let minY: CGFloat = frame?.minY ?? 0
        var entry: String = String(kind)
        entry += empty ? "1" : "0"
        entry += ":" + String(HomeProbe.nowMilliseconds())
        entry += ":" + HomeProbe.points(height) + "@" + HomeProbe.points(minY)
        entry += ">" + HomeProbe.points(viewportHeight)
        entries.append(entry)
        if entries.count > HomeProbeTrace.capacity {
            entries.removeFirst(entries.count - HomeProbeTrace.capacity)
        }
    }
}

/// Builds the probe label (see `HomeProbeTrace` for the fields).
enum HomeProbe {
    static func label(viewport: HomeViewport, live: HomeFrame, metrics: HomeMetrics, allowance: CGFloat,
                      latch: HomeLatchState, trace: HomeProbeTrace) -> String {
        var parts: [String] = []
        parts.append("w=" + points(viewport.size.width))
        parts.append("h=" + points(viewport.size.height))
        parts.append("y=" + points(live.minY))
        parts.append("ta=" + points(allowance))
        parts.append("wide=" + (metrics.wide ? "1" : "0"))
        parts.append("hero=" + points(metrics.heroHeight))
        parts.append("tile=" + points(metrics.tileHeight))
        parts.append("mini=" + points(metrics.miniBoardSide))
        parts.append("hold=" + (latch.holding ? "1" : "0"))
        let latched: String
        if let frame = latch.latched {
            latched = points(frame.height) + "@" + points(frame.minY)
        } else {
            latched = "0.0@0.0"
        }
        parts.append("lat=" + latched)
        parts.append("ev=" + trace.entries.joined(separator: ","))
        return parts.joined(separator: " ")
    }

    static func nowMilliseconds() -> Int {
        return Int((Date().timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// One decimal, e.g. `609.0`.
    static func points(_ value: CGFloat) -> String {
        return String(format: "%.1f", Double(value))
    }
}

/// The probe's element: an invisible 1-pt text whose accessibility label is the probe label verbatim, identifier
/// `uitest_home_probe` (like `NavProbeLabel`). It sits in a `.background` of the home's scroll view, so it is only in
/// the accessibility tree while the home is on screen.
struct HomeProbeLabel: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 1))
            .foregroundStyle(Color.clear)
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityIdentifier("uitest_home_probe")
    }
}

extension View {
    /// UI tests only (`-uitest-home-title hidden`): hides the home's navigation bar, the pre-F1a chrome, so the
    /// viewport without the large-title bar can be measured. Unchanged otherwise.
    @ViewBuilder
    func homeTitleProbe(hidden: Bool) -> some View {
        if hidden {
            self.toolbar(.hidden, for: .navigationBar)
        } else {
            self
        }
    }
}
