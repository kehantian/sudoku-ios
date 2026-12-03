import SwiftUI

/// UI-test-only pop probe (APP-11, PLAN-app11 §2.6), on the root of a tab's NavigationStack (`RootView`). Built only
/// with `-uitest-nav-probe on` (`UITestConfig.navProbe`), never in normal use; same technique as `ClockProbe`: an
/// invisible 1-pt text whose accessibility label carries the numbers, e.g.
/// `"n=1 h=712.0 empty=1764761234567 ev=1764761234560:763.0,1764761234571:712.0"`:
/// - `n`: how many times the stack path has become empty since launch (one per committed pop to the root);
/// - `h`: the root's usable height now: frame height minus its bottom safe-area inset. `HomeView` stays inside the
///   safe area, so its frame shrinks when the bar shows (bottom bar on iPhone, top bar on iPad). The lesson list draws
///   under the bars, so the bottom inset carries the iPhone bar; the top inset is left out on purpose, because the
///   large-title navigation bar changes it during a pop (on iPad the learn check is therefore weaker);
/// - `empty`: wall time (ms since 1970) of the last time the path became empty (0 before the first pop);
/// - `ev`: every change of `h` since the path last became non-empty (the last push), as `<ms>:<h>`, the newest 16.
/// Times are `Date()` in ms: the simulator app and the UI-test runner share the host clock, so `test18_TabBarPop`
/// can compare `ev` with the moment it tapped Back.
struct NavPopProbe: ViewModifier {
    let isEmpty: Bool
    let identifier: String
    @State private var height: CGFloat = 0
    @State private var pops: Int = 0
    @State private var emptyAt: Int = 0
    @State private var events: [String] = []

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { (proxy: GeometryProxy) -> CGFloat in
                return proxy.size.height - proxy.safeAreaInsets.bottom
            }, action: { (newValue: CGFloat) in
                record(newValue)
            })
            .onChange(of: isEmpty) { (_: Bool, nowEmpty: Bool) in
                if nowEmpty {
                    pops += 1
                    emptyAt = NavPopProbe.nowMilliseconds()
                } else {
                    events = []
                }
            }
            .overlay(alignment: Alignment.topLeading) {
                probeText
            }
    }

    private var probeText: some View {
        let text: String = "n=" + String(pops) + " h=" + NavPopProbe.points(height) + " empty=" + String(emptyAt)
            + " ev=" + events.joined(separator: ",")
        return Text(verbatim: text)
            .font(.system(size: 1))
            .foregroundStyle(Color.clear)
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityIdentifier(identifier)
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
