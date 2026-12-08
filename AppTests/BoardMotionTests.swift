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
        // Follow-up F1: notes restored where a digit leaves wait for its fade; closed gate = at once.
        XCTAssertNil(BoardMotion.notesAnimation(false))
        XCTAssertNotNil(BoardMotion.notesAnimation(true))
    }

    /// Follow-up F1: the generating placeholder reserves the controls' space, so its board stands where the game
    /// board will. Wide (iPad landscape): a board-high column beside the board. Tall iPad: the action row + pad block
    /// below it. Either way board + gap + reserved space fit the viewport, as the loaded layout does.
    func testPlaceholderReservesTheControls() {
        let landscape: GameMetrics = GameMetrics(size: CGSize(width: 1376, height: 938))
        XCTAssertTrue(landscape.isWide)
        XCTAssertEqual(landscape.placeholderControls.width, landscape.controlsWidth)
        XCTAssertEqual(landscape.placeholderControls.height, landscape.boardSide)
        XCTAssertLessThanOrEqual(landscape.boardSide + landscape.columnGap + landscape.placeholderControls.width,
                                 1376)

        let portrait: GameMetrics = GameMetrics(size: CGSize(width: 1032, height: 1282))
        XCTAssertFalse(portrait.isWide)
        XCTAssertFalse(portrait.topAligned)
        XCTAssertEqual(portrait.placeholderControls.width, portrait.controlsWidth)
        XCTAssertEqual(portrait.placeholderControls.height, portrait.controlsHeight)
        XCTAssertEqual(portrait.controlsHeight,
                       portrait.actionHeight + portrait.stackSpacing + portrait.padButtonHeight, accuracy: 0.001,
                       "one action row, the stack spacing, one pad row")
        XCTAssertLessThanOrEqual(portrait.boardSide + portrait.stackSpacing + portrait.placeholderControls.height,
                                 1282)
    }
}
