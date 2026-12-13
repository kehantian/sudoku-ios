import XCTest

/// Minefield screenshots and checks (plan §7.4, slice M6). Not in shard 1's list of `run-ui-tests.sh`, so shard 2 runs
/// them. Fixtures use the fixed board `MineSamplePuzzles.fixture` (N = 2), so the shots never depend on the generator.
final class MinefieldScreenshotTests: XCTestCase {

    /// zh-Hans words of the minefield cell labels (`S.mineCellLabel`).
    private static let mineWord: String = "雷"
    private static let safeWord: String = "安全"
    private static let unknownWord: String = "未定"
    private static let errorWord: String = "错误"
    /// `mine.a11y.over`: a rail over its count while 错误提示 is on.
    private static let overWord: String = "超出"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - test25: home, level list, custom sheet

    /// The third segment of the home mode switch (K-M18) selects minefield: the home shows its tiles (and the
    /// minefield mesh); 简单 opens the minefield level list; 自定义 opens the minefield custom sheet (mines, clues,
    /// technique). Shots: 44-home-minefield (light, dark), 45-levels-minefield and 52-custom-minefield (light).
    @MainActor
    func test25_MinefieldHome() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance, extraArguments: UITestSupport.progressArguments)
            waitForHomeTitle(app)
            waitFor(app, "mode_classic")
            waitFor(app, "mode_killer")
            tap(app, "mode_minefield")
            waitForSelected(app, "mode_minefield")
            waitFor(app, "difficulty_expert")
            waitForLabel(waitFor(app, "home_start"), contains: "雷区数独", "home_start")
            snap("44-home-minefield", appearance: appearance)
            if appearance == "light" {
                tap(app, "difficulty_easy")
                waitFor(app, "level_1")
                waitForHomeTitle(app, title: "雷区数独 · 简单")
                snap("45-levels-minefield", appearance: appearance)
            }
            app.terminate()

            if appearance == "light" {
                let customApp = launchApp(appearance: appearance)
                waitForHomeTitle(customApp)
                tap(customApp, "mode_minefield")
                waitForSelected(customApp, "mode_minefield")
                tap(customApp, "difficulty_custom")
                waitFor(customApp, "custom_start")
                waitFor(customApp, "custom_mines")
                waitFor(customApp, "custom_mine_clues")
                waitFor(customApp, "custom_mine_technique")
                snap("52-custom-minefield", appearance: appearance)
                customApp.terminate()
            }
        }
    }

    // MARK: - test26: board, rails, tools, input, errors

    /// `mine-progress`: the board with its rails, the action row and the tool pad (shot 46, light and dark; iPad also
    /// in landscape). Layout probe on every device (and in iPad landscape): the board, both rails, both tool keys and
    /// the box dial have frames inside the window and do not overlap. Light only: marking input (mine, safe, undo,
    /// 连点) through the cell labels; then `mine-errors` with 错误提示 on (the default): the wrong mark's label says
    /// 错误 and row 3's rail is over (shot 47, light).
    @MainActor
    func test26_MinefieldBoard() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance, extraArguments: UITestSupport.fixtureArguments("mine-progress"))
            waitFor(app, "cell_5_2")
            waitFor(app, "tool_mine")
            waitFor(app, "tool_safe")
            waitFor(app, "mine_box_counter")
            waitFor(app, "action_latch")
            XCTAssertFalse(waitFor(app, "action_hint").isEnabled, "minefield hints stay disabled until M7")
            snap("46-mine-board", appearance: appearance)
            checkLayout(app, moment: "portrait")
            if isPad {
                XCUIDevice.shared.orientation = .landscapeLeft
                let cell: XCUIElement = waitFor(app, "cell_5_2")
                XCTAssertFalse(cell.frame.isEmpty, "cell_5_2 has no frame after rotation")
                checkLayout(app, moment: "landscape")
                snap("46-mine-board-landscape", appearance: appearance, landscape: .landscapeLeft)
                XCUIDevice.shared.orientation = .portrait
                _ = waitFor(app, "cell_5_2").frame
            }
            if appearance == "light" {
                checkInput(app)
            }
            app.terminate()

            if appearance == "light" {
                let errors = launchApp(appearance: appearance, extraArguments: UITestSupport.fixtureArguments("mine-errors"))
                let wrong: XCUIElement = waitFor(errors, "cell_3_2")
                waitForLabel(wrong, contains: MinefieldScreenshotTests.mineWord, "cell_3_2")
                waitForLabel(wrong, contains: MinefieldScreenshotTests.errorWord, "cell_3_2")
                let right: XCUIElement = waitFor(errors, "cell_3_5")
                XCTAssertFalse(right.label.contains(MinefieldScreenshotTests.errorWord), "cell_3_5: " + right.label)
                let rail: XCUIElement = waitFor(errors, "mine_row_3")
                waitForLabel(rail, contains: MinefieldScreenshotTests.overWord, "mine_row_3")
                snap("47-mine-errors", appearance: appearance)
                errors.terminate()
            }
        }
    }

    /// Mine, safe, undo (twice, back to undecided) on r5c3, then 连点 with the safe tool on r6c2.
    @MainActor
    private func checkInput(_ app: XCUIApplication) {
        let target: XCUIElement = waitFor(app, "cell_5_3")
        waitForLabel(target, contains: MinefieldScreenshotTests.unknownWord, "cell_5_3 at start")
        target.tap()
        if !waitForSelection(target, timeout: 3) {
            target.tap()
            _ = waitForSelection(target, timeout: 3)
        }
        tap(app, "tool_mine")
        waitForLabel(target, contains: MinefieldScreenshotTests.mineWord, "cell_5_3 after 雷")
        tap(app, "tool_safe")
        waitForLabel(target, contains: MinefieldScreenshotTests.safeWord, "cell_5_3 after 安全")
        tap(app, "action_undo")
        waitForLabel(target, contains: MinefieldScreenshotTests.mineWord, "cell_5_3 after one undo")
        tap(app, "action_undo")
        waitForLabel(target, contains: MinefieldScreenshotTests.unknownWord, "cell_5_3 after two undos")

        // 连点 (off by default): the safe key only chooses the tool; a tap on an unknown cell marks it.
        let latch: XCUIElement = waitFor(app, "action_latch")
        XCTAssertFalse(latch.isSelected, "连点 should start off")
        latch.tap()
        waitForSelected(app, "action_latch")
        // The last tool before undo was safe. Require an actual tool change in each direction.
        tap(app, "tool_mine")
        waitForSelected(app, "tool_mine")
        tap(app, "tool_safe")
        waitForSelected(app, "tool_safe")
        waitForLabel(target, contains: MinefieldScreenshotTests.unknownWord, "changing tools with the latch on")
        let next: XCUIElement = waitFor(app, "cell_6_2")
        waitForLabel(next, contains: MinefieldScreenshotTests.unknownWord, "cell_6_2 before the latched tap")
        next.tap()
        waitForLabel(next, contains: MinefieldScreenshotTests.safeWord, "cell_6_2 after the latched tap")
        tap(app, "action_latch")
    }

    // MARK: - Helpers

    /// Frames of the board, both rails, both tool keys and the box dial: present, inside the window (1 pt slack) and
    /// pairwise apart (overlap of at most 1 pt; the rails touch the board's edges). All frames come from one query
    /// space, so the check holds whether XCTest reports landscape frames rotated or not.
    @MainActor
    private func checkLayout(_ app: XCUIApplication, moment: String) {
        let ids: [String] = ["board", "mine_row_rail", "mine_col_rail", "tool_mine", "tool_safe", "mine_box_counter"]
        let window: CGRect = app.windows.firstMatch.frame
        XCTAssertFalse(window.isEmpty, "no window frame " + moment)
        var frames: [String: CGRect] = [:]
        for id in ids {
            let el: XCUIElement = waitFor(app, id)
            let frame: CGRect = el.frame
            XCTAssertFalse(frame.isNull || frame.isEmpty, id + " has no frame " + moment)
            frames[id] = frame
            XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(frame),
                          id + " \(frame) outside the window \(window) " + moment)
        }
        // An unrotated portrait layout also passes containment and non-overlap. Use the column rail's
        // long axis as the board's horizontal direction even when XCTest rotates the coordinate space.
        if let board = frames["board"], let columns = frames["mine_col_rail"], let tool = frames["tool_mine"] {
            let beside = columns.width > columns.height
                ? abs(tool.midX - board.midX) > board.width / 2
                : abs(tool.midY - board.midY) > board.height / 2
            XCTAssertEqual(beside, moment == "landscape", "unexpected tool arrangement " + moment)
        }
        for i in 0..<ids.count {
            for j in (i + 1)..<ids.count {
                guard let a = frames[ids[i]], let b = frames[ids[j]] else { continue }
                let overlap: CGRect = a.intersection(b)
                let apart: Bool = overlap.isNull || overlap.width <= 1 || overlap.height <= 1
                XCTAssertTrue(apart, ids[i] + " \(a) overlaps " + ids[j] + " \(b) " + moment)
            }
        }
    }

    /// Waits until the element's label contains `text`; fails with the last label otherwise.
    @MainActor
    private func waitForLabel(_ el: XCUIElement, contains text: String, _ what: String) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: UITestSupport.defaultTimeout)
        if result != XCTWaiter.Result.completed {
            XCTFail(what + ": label '" + el.label + "' does not contain '" + text + "'")
        }
    }

    /// Waits until the element carries the selected trait; fails otherwise.
    @MainActor
    private func waitForSelected(_ app: XCUIApplication, _ identifier: String) {
        let el: XCUIElement = element(app, identifier)
        let predicate = NSPredicate(format: "selected == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: UITestSupport.defaultTimeout)
        if result != XCTWaiter.Result.completed {
            XCTFail(identifier + " is not selected")
        }
    }
}
