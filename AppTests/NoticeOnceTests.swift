import XCTest
import SudokuCore
@testable import Sudoku

/// Polish P6 (B2): the 「还有错误」 toast shows once per warning (`NoticeOnce`). The game screen's task calls `present`
/// with `GameModel.noticeToken` for every new warning and again each time the screen comes back.
final class NoticeOnceTests: XCTestCase {

    func testNoWarningNoToast() {
        var notice: NoticeOnce = NoticeOnce()
        XCTAssertFalse(notice.isShown)
        XCTAssertFalse(notice.present(0), "token 0 = no warning yet")
        XCTAssertFalse(notice.isShown)
    }

    func testOneToastPerWarning() {
        var notice: NoticeOnce = NoticeOnce()
        for token in 1...3 {
            XCTAssertTrue(notice.present(token), "warning \(token)")
            XCTAssertTrue(notice.isShown, "warning \(token)")
            notice.hide()
            XCTAssertFalse(notice.isShown, "warning \(token)")
        }
    }

    /// The screen comes back after the toast had its time: the same token shows nothing, a new warning does.
    func testComingBackShowsNothing() {
        var notice: NoticeOnce = NoticeOnce()
        XCTAssertTrue(notice.present(1))
        notice.hide()
        for _ in 0..<3 {
            XCTAssertFalse(notice.present(1))
            XCTAssertFalse(notice.isShown)
        }
        XCTAssertTrue(notice.present(2), "a new warning")
        XCTAssertTrue(notice.isShown)
    }

    /// The screen goes away in the middle of the 2.5 s: the rest is not shown when it comes back, whether or not its
    /// disappearance was reported.
    func testLeavingEndsTheToast() {
        var reported: NoticeOnce = NoticeOnce()
        XCTAssertTrue(reported.present(1))
        reported.hide()
        XCTAssertFalse(reported.present(1))
        XCTAssertFalse(reported.isShown)

        var unreported: NoticeOnce = NoticeOnce()
        XCTAssertTrue(unreported.present(1))
        XCTAssertFalse(unreported.present(1))
        XCTAssertFalse(unreported.isShown)
    }

    /// A second warning while the first toast is up: it simply stays (the caller waits its 2.5 s again).
    func testANewWarningKeepsTheToastUp() {
        var notice: NoticeOnce = NoticeOnce()
        XCTAssertTrue(notice.present(1))
        XCTAssertTrue(notice.present(2))
        XCTAssertTrue(notice.isShown)
        XCTAssertEqual(notice.lastToken, 2)
    }

    /// With the tokens of a real game in paper mode: a board filled with an error warns once, coming back does not, and
    /// filling it again (still wrong) is a new warning.
    @MainActor
    func testWarningsOfAGame() {
        var config = UITestConfig()
        config.isUITest = true
        let app: AppModel = AppModel(config: config)
        app.settings.setHighlightErrors(false)
        // Only r9c1 is empty; its digit is 9.
        let game: GameModel = UITestFixtures.classicAlmost(app: app)
        var notice: NoticeOnce = NoticeOnce()
        XCTAssertFalse(notice.present(game.noticeToken), "a new screen")

        game.select(72)
        game.input(digit: 1)
        XCTAssertTrue(game.state.isFull)
        XCTAssertFalse(game.isCompleted)
        XCTAssertTrue(notice.present(game.noticeToken), "the full board has an error")
        notice.hide()
        XCTAssertFalse(notice.present(game.noticeToken), "the screen came back")

        game.erase()
        XCTAssertFalse(notice.present(game.noticeToken), "erasing is no warning")
        game.input(digit: 2)
        XCTAssertTrue(notice.present(game.noticeToken), "full and wrong again")
        XCTAssertFalse(app.settings.highlightErrors, "keeps the app alive: the game holds it weakly")
    }
}
