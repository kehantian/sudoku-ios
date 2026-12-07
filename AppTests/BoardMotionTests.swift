import XCTest
import SwiftUI
@testable import Sudoku

/// Improvement slice I1: the one gate of the board micro-motion (`BoardMotion.isOn`). Reduce Motion, or UI tests
/// without `-uitest-motion 1`, show the end state at once, so the UI-test screenshots stay as they were.
final class BoardMotionTests: XCTestCase {

    func testGate() {
        let user = UITestConfig()
        XCTAssertTrue(BoardMotion.isOn(reduceMotion: false, config: user), "a player without Reduce Motion")
        XCTAssertFalse(BoardMotion.isOn(reduceMotion: true, config: user), "Reduce Motion")

        var uiTest = UITestConfig()
        uiTest.isUITest = true
        XCTAssertFalse(BoardMotion.isOn(reduceMotion: false, config: uiTest), "UI tests: still by default")

        var moving = uiTest
        moving.motion = true
        XCTAssertTrue(BoardMotion.isOn(reduceMotion: false, config: moving), "-uitest-motion 1")
        XCTAssertFalse(BoardMotion.isOn(reduceMotion: true, config: moving), "Reduce Motion wins over the flag")
    }

    func testClosedGateHasNoAnimation() {
        XCTAssertNil(BoardMotion.digitAnimation(false))
        XCTAssertNil(BoardMotion.fillAnimation(false))
        XCTAssertNil(BoardMotion.arriveAnimation(false))
        XCTAssertNil(BoardMotion.keyAnimation(false))
        XCTAssertNotNil(BoardMotion.digitAnimation(true))
        XCTAssertNotNil(BoardMotion.fillAnimation(true))
        XCTAssertNotNil(BoardMotion.arriveAnimation(true))
        XCTAssertNotNil(BoardMotion.keyAnimation(true))
    }
}
