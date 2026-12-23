import XCTest
import SwiftUI
import UIKit
@testable import Sudoku

/// The circular glass icon buttons (「分享」 on the victory screen, ✕ on the share page) take a touch anywhere in their
/// square, not only in the circle. `test20` taps a corner of the real 「分享」 (`checkShareCorner`).
final class GlassCircleButtonTests: XCTestCase {

    func testSides() {
        XCTAssertEqual(GlassCircleSize.large.side(textSize: GlassCircleSize.baseTextSize), 49)
        XCTAssertEqual(GlassCircleSize.small.side(textSize: GlassCircleSize.baseTextSize), 31)
        // The smallest text size (body 14 pt) leaves 「分享」 a full touch target.
        XCTAssertGreaterThanOrEqual(GlassCircleSize.large.side(textSize: 14), 44)
        for size in GlassCircleSize.allCases {
            XCTAssertGreaterThan(size.side(textSize: 53), size.side(textSize: 17), "\(size) does not grow with the text")
        }
    }

    /// Hit tests a button that lies on a control, as 「分享」 lies on the scroll view of the victory card: a touch that
    /// the button does not want goes to the control. Middle and corners (a tenth of the side in) belong to the button,
    /// the space beside it does not.
    @MainActor
    func testTheWholeSquareTakesTheTouch() async throws {
        for size in GlassCircleSize.allCases {
            let side: CGFloat = size.side(textSize: GlassCircleSize.baseTextSize)
            let missed: [String] = try await missedPoints(side: side) {
                Button {
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .glassCircleButton(size)
            }
            XCTAssertEqual(missed, ["beside"], "\(size)")
        }
    }

    /// The same hit test does see dead corners: a button that listens in its circle only has four.
    @MainActor
    func testACircleHasDeadCorners() async throws {
        let side: CGFloat = 49
        let missed: [String] = try await missedPoints(side: side) {
            Button {
            } label: {
                Color.black
                    .frame(width: side, height: side)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        XCTAssertEqual(missed, ["top left", "top right", "bottom left", "bottom right", "beside"])
    }

    /// The names of the points at which a touch goes past `button`, which is `side` points wide and in the middle of the
    /// window.
    @MainActor
    private func missedPoints<Content: View>(side: CGFloat,
                                             @ViewBuilder button: () -> Content) async throws -> [String] {
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap {
            (scene: UIScene) -> UIWindowScene? in
            return scene as? UIWindowScene
        }
        let window: UIWindow = UIWindow(windowScene: try XCTUnwrap(scenes.first))
        window.rootViewController = UIHostingController(rootView: ButtonOnControl(button: button()))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
        }
        try await Task.sleep(for: .milliseconds(500))
        let near: CGFloat = side * 0.4
        let points: [(name: String, x: CGFloat, y: CGFloat)] = [
            (name: "middle", x: 0, y: 0),
            (name: "top left", x: -near, y: -near),
            (name: "top right", x: near, y: -near),
            (name: "bottom left", x: -near, y: near),
            (name: "bottom right", x: near, y: near),
            (name: "beside", x: side / 2 + 12, y: 0),
        ]
        return points.filter { (point: (name: String, x: CGFloat, y: CGFloat)) -> Bool in
            let place: CGPoint = CGPoint(x: window.bounds.midX + point.x, y: window.bounds.midY + point.y)
            return window.hitTest(place, with: nil) is VictoryTapControl
        }.map { (point: (name: String, x: CGFloat, y: CGFloat)) -> String in
            return point.name
        }
    }
}

/// A button at the default text size in the middle of the window, on a control that fills it.
private struct ButtonOnControl<Content: View>: View {
    let button: Content

    var body: some View {
        Color.white
            .overlay {
                VictoryTapCatcher {
                }
            }
            .overlay {
                button
            }
            .ignoresSafeArea()
            .dynamicTypeSize(.large)
    }
}
