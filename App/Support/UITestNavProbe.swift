import SwiftUI

/// UI-test-only pop probe (APP-11, PLAN-app11 §2.6), on the root of a tab's NavigationStack (`RootView`). Built only
/// with `-uitest-nav-probe on` (`UITestConfig.navProbe`), never in normal use; same technique as `ClockProbe`: an
/// invisible 1-pt text whose accessibility label carries the numbers, e.g.
/// `"n=1 h=712.0 empty=1764761234567 push=1764761230001 ph=763.0 ap=3 dis=2 mv=0 ev=1764761234560:763.0,1764761234571:712.0"`
/// (every field always present, in this order; `test18_TabBarPop` rejects any other shape, fix-review M1):
/// - `n`: how many times the stack path has become empty since launch (one per committed pop to the root);
/// - `h`: the root's usable height now: frame height minus its bottom safe-area inset. `HomeView` stays inside the
///   safe area, so its frame shrinks when the bar shows (bottom bar on iPhone, top bar on iPad). The lesson list draws
///   under the bars, so the bottom inset carries the iPhone bar; the top inset is left out on purpose, because the
///   large-title navigation bar changes it during a pop (on iPad the learn check is therefore weaker);
/// - `empty`: wall time (ms since 1970) of the last time the path became empty (0 before the first pop);
/// - `push`: wall time of the last time the path became non-empty (0 before the first push);
/// - `ph`: `h` at the moment the path last became empty (the pop sample; 0.0 before the first pop);
/// - `ap` / `dis`: how many times the root appeared / disappeared (`onAppear` / `onDisappear`). An interactive
///   swipe-back that starts brings the root back on screen (appear) and a cancelled one removes it again;
/// - `mv`: how many times the root's horizontal position in the window changed (it slides during an interactive pop);
/// - `ev`: every change of `h` since the path last became non-empty (the last push), as `<ms>:<h>`, the newest 16.
/// Times are `Date()` in ms: the simulator app and the UI-test runner share the host clock, so `test18_TabBarPop`
/// can compare `ev` with the moment it tapped Back.
struct NavPopProbe: ViewModifier {
    let isEmpty: Bool
    let identifier: String
    @State private var height: CGFloat = 0
    @State private var pops: Int = 0
    @State private var emptyAt: Int = 0
    @State private var pushAt: Int = 0
    @State private var popHeight: CGFloat = 0
    @State private var appears: Int = 0
    @State private var disappears: Int = 0
    @State private var minX: CGFloat? = nil
    @State private var moves: Int = 0
    @State private var events: [String] = []

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
                return proxy.size.height - proxy.safeAreaInsets.bottom
            }, action: { (newValue: CGFloat) in
                record(newValue)
            })
            .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
                return proxy.frame(in: .global).minX
            }, action: { (newValue: CGFloat) in
                if let old = minX, old != newValue {
                    moves += 1
                }
                minX = newValue
            })
            .onAppear {
                appears += 1
            }
            .onDisappear {
                disappears += 1
            }
            .onChange(of: isEmpty) { (_: Bool, nowEmpty: Bool) in
                if nowEmpty {
                    pops += 1
                    emptyAt = NavPopProbe.nowMilliseconds()
                    popHeight = height
                } else {
                    pushAt = NavPopProbe.nowMilliseconds()
                    events = []
                }
            }
            .background(alignment: Alignment.topLeading) {
                NavProbeLabel(text: probeLabel, identifier: identifier)
            }
    }

    /// The label text (see the type comment for the fields and their order).
    private var probeLabel: String {
        var parts: [String] = []
        parts.append("n=" + String(pops))
        parts.append("h=" + NavPopProbe.points(height))
        parts.append("empty=" + String(emptyAt))
        parts.append("push=" + String(pushAt))
        parts.append("ph=" + NavPopProbe.points(popHeight))
        parts.append("ap=" + String(appears))
        parts.append("dis=" + String(disappears))
        parts.append("mv=" + String(moves))
        parts.append("ev=" + events.joined(separator: ","))
        return parts.joined(separator: " ")
    }

    private func record(_ newValue: CGFloat) {
        height = newValue
        events.append(String(NavPopProbe.nowMilliseconds()) + ":" + NavPopProbe.points(newValue))
        if events.count > 16 {
            events.removeFirst(events.count - 16)
        }
    }

    private static func nowMilliseconds() -> Int {
        return Int((Date().timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// One decimal, e.g. `712.0`.
    private static func points(_ value: CGFloat) -> String {
        return String(format: "%.1f", Double(value))
    }
}

/// The nav probe's visible-to-XCUITest element, placed like `ClockProbe`: a standalone view in a `.background` of
/// the stack root (not an `.overlay`, which `test18_TabBarPop` never found in CI run 47102533481), an invisible
/// 1-pt text whose accessibility label is `text` verbatim.
struct NavProbeLabel: View {
    let text: String
    let identifier: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 1))
            .foregroundStyle(Color.clear)
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityIdentifier(identifier)
    }
}

extension View {
    /// Adds the `NavPopProbe` only when `enabled` (`-uitest-nav-probe on`); otherwise the view is unchanged.
    @ViewBuilder
    func navPopProbe(enabled: Bool, isEmpty: Bool, identifier: String) -> some View {
        if enabled {
            self.modifier(NavPopProbe(isEmpty: isEmpty, identifier: identifier))
        } else {
            self
        }
    }
}
