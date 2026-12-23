import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// What the UI-test touch probe has seen: whether a touch reached the app's window at all, where, on which view, and how
/// it ended. `test20` reports it when a tap on 「分享」 does nothing (`waitForSharePage`). Counted over the whole process,
/// so a victory screen that was made anew shows as `screens=2` and does not lose the touches before it.
struct TouchRecord: Equatable {
    @MainActor static var shared: TouchRecord = TouchRecord()

    /// How many victory screens were made.
    private(set) var screens: Int = 0
    /// How many touches began while one of them was there.
    private(set) var touches: Int = 0
    /// The newest touch.
    private(set) var last: String = ""
    private var beganAt: TimeInterval = 0
    private var place: String = ""

    mutating func screenMade() {
        screens += 1
    }

    mutating func began(at point: CGPoint, on view: String, time: TimeInterval) {
        touches += 1
        beganAt = time
        place = String(format: "%.1f,%.1f", Double(point.x), Double(point.y)) + " on " + view
        last = "began at " + place
    }

    mutating func finished(_ end: String, time: TimeInterval) {
        last = end + " after " + String(Int(((time - beganAt) * 1000).rounded())) + "ms at " + place
    }

    /// E.g. `"screens=1 touches=1 last=ended after 62ms at 361.5,150.3 on _UIHostingView"`; `last=none` before the first.
    var text: String {
        return "screens=" + String(screens) + " touches=" + String(touches) + " last=" + (last.isEmpty ? "none" : last)
    }

    /// The name of a view's class without its generic arguments, which can fill a page.
    static func name(of view: Any?) -> String {
        guard let view = view else { return "no view" }
        return String(String(describing: type(of: view)).prefix { (c: Character) -> Bool in c != "<" })
    }
}

/// UI-test-only: an invisible 1-pt element with `TouchRecord.shared` as its accessibility label. Built only with
/// `-uitest-motion 1` in UI tests, next to the other victory probes (`VictoryHost.probe`). It must not have a part in
/// what it watches: its gesture recognizer never recognizes, delays or prevents anything, and a touch changes no SwiftUI
/// state, so the victory screen is not drawn again under a finger.
struct TouchProbe: UIViewRepresentable {
    static let identifier: String = "uitest_touch_probe"

    func makeUIView(context: Context) -> TouchProbeView {
        TouchRecord.shared.screenMade()
        return TouchProbeView(frame: CGRect.zero)
    }

    func updateUIView(_ view: TouchProbeView, context: Context) {
    }
}

final class TouchProbeView: UIView {
    private let watcher: TouchWatcher = TouchWatcher(target: nil, action: nil)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = TouchProbe.identifier
        accessibilityLabel = TouchRecord.shared.text
        watcher.changed = { [weak self] in
            self?.accessibilityLabel = TouchRecord.shared.text
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("made in code only")
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        window?.removeGestureRecognizer(watcher)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        window?.addGestureRecognizer(watcher)
    }
}

/// Sees every touch of its window and fails when the touch is over.
final class TouchWatcher: UIGestureRecognizer {
    var changed: (() -> Void)? = nil

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        TouchRecord.shared.began(at: touch.location(in: view), on: TouchRecord.name(of: touch.view),
                                 time: touch.timestamp)
        changed?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finish("ended", touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finish("cancelled", touches)
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        return false
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        return false
    }

    private func finish(_ end: String, _ touches: Set<UITouch>) {
        if let touch = touches.first {
            TouchRecord.shared.finished(end, time: touch.timestamp)
            changed?()
        }
        state = UIGestureRecognizer.State.failed
    }
}
