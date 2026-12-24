import XCTest
import SwiftUI
import UIKit
@testable import Sudoku

/// Who gets a tap on the victory screen: the skip layer in front of it while there is something to skip, then the buttons
/// alone (`VictorySkipLayer`; the beat of the change is tested in `VictoryScriptTests`). And the UI-test touch record.
final class VictoryTapTests: XCTestCase {

    /// A completed touch skips once. The control has no gesture recognizer that could outlive it.
    @MainActor
    func testTheCatcherIsAPlainControl() {
        var taps: Int = 0
        let control: VictoryTapControl = VictoryTapControl(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        control.action = { taps += 1 }
        XCTAssertTrue((control.gestureRecognizers ?? []).isEmpty)
        control.sendActions(for: UIControl.Event.touchDown)
        control.sendActions(for: UIControl.Event.touchUpOutside)
        XCTAssertEqual(taps, 0)
        control.sendActions(for: UIControl.Event.touchUpInside)
        XCTAssertEqual(taps, 1)
    }

    /// While the layer is on, a touch anywhere on it is its own. The beat that ends it is animated; the layer must be out
    /// of the way at once all the same, not when the animation (here far too long) is over.
    @MainActor
    func testTheSkipLayerLeavesAtOnce() async throws {
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap {
            (scene: UIScene) -> UIWindowScene? in
            return scene as? UIWindowScene
        }
        let scene: UIWindowScene = try XCTUnwrap(scenes.first)
        let celebration: Celebration = Celebration()
        let window: UIWindow = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: SkipLayerScreen(celebration: celebration))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
        }
        try await Task.sleep(for: .milliseconds(500))
        let middle: CGPoint = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        let control: VictoryTapControl = try XCTUnwrap(window.hitTest(middle, with: nil) as? VictoryTapControl,
                                                       "the skip layer is not in front")
        control.sendActions(for: UIControl.Event.touchUpInside)
        XCTAssertEqual(celebration.skips, 1)

        withAnimation(Animation.linear(duration: 30)) {
            celebration.runs = false
        }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(window.hitTest(middle, with: nil) is VictoryTapControl, "the skip layer still takes the taps")
        XCTAssertNil(control.window, "the skip layer is still there")
    }

    // MARK: - UI-test touch record

    func testTouchRecordText() {
        var record: TouchRecord = TouchRecord()
        record.screenMade()
        XCTAssertEqual(record.text, "screens=1 touches=0 last=none")
        record.began(at: CGPoint(x: 361.5, y: 150.3), on: "HostingView", time: 10)
        XCTAssertEqual(record.touches, 1)
        XCTAssertTrue(record.text.hasSuffix("last=began at 361.5,150.3 on HostingView"), record.text)
        record.finished("ended", time: 10.0624)
        XCTAssertTrue(record.text.hasPrefix("screens=1 touches=1 last=ended after 62ms at 361.5,"), record.text)
        record.screenMade()
        XCTAssertTrue(record.text.hasPrefix("screens=2 touches=1 "), record.text)
    }

    func testTouchRecordNamesAreShort() {
        XCTAssertEqual(TouchRecord.name(of: nil), "no view")
        XCTAssertEqual(TouchRecord.name(of: [1, 2]), "Array")
    }
}

/// The state of `SkipLayerScreen`.
@MainActor
@Observable
private final class Celebration {
    var runs: Bool = true
    var skips: Int = 0
}

/// The skip layer over a screen, as in `VictoryOverlay`.
private struct SkipLayerScreen: View {
    let celebration: Celebration

    var body: some View {
        Color.white
            .overlay {
                VictorySkipLayer(isOn: celebration.runs) {
                    celebration.skips += 1
                }
            }
    }
}
