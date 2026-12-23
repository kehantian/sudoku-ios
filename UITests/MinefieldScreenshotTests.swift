import XCTest

/// Minefield screenshots and checks (plan §7.4, slices M6, M7d, M8a, M8b and M8e). test25 is in shard 1's list of
/// `run-ui-tests.sh` (M8e, to balance the shards); shard 2 runs the others. Fixtures use the fixed board
/// `MineSamplePuzzles.fixture` (N = 2), so their shots never depend on the generator; only test28 generates its board.
final class MinefieldScreenshotTests: XCTestCase {

    /// zh-Hans words of the minefield cell labels (`S.mineCellLabel`).
    private static let mineWord: String = "雷"
    private static let safeWord: String = "安全"
    private static let unknownWord: String = "未定"
    private static let errorWord: String = "错误"
    /// `mine.a11y.over`: a rail over its count while 错误提示 is on.
    private static let overWord: String = "超出"
    /// `mine.a11y.hinted`: a mark written by 「填入」.
    private static let hintedWord: String = "提示"
    /// test27, `mine-progress` (hand-derived in M7c, to confirm on the first macOS run): the title of the first card,
    /// the cell it concludes (r4c2, a mine), the start of the second card's sentence, and the cell the first card
    /// concludes when told from the open cells (r1c2).
    private static let explainTitle: String = "饱和"
    private static let explainFirstCell: String = "第 4 行第 2 列"
    private static let explainSecondLead: String = "第 1 列还差"
    private static let explainFromStartCell: String = "第 1 行第 2 列"
    /// The idle hint's capsule on `mine-progress` (`S.idleHintTry(28)`): the first card's lowest conclusion cell.
    private static let idleHintText: String = "试试第 4 行第 2 列"
    /// ⋯ → 「自动标安全」 (`S.mineAutoSafe`).
    private static let autoSafeTitle: String = "自动标安全"
    /// The hero line of the `mine-*` fixtures' save (`S.heroLine`: mode · difficulty · level).
    private static let resumeLine: String = "雷区数独 · 中等 · 1"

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
    /// the box dial have frames inside the window and do not overlap. A selected clue cell dims 「雷」 and 「安全」 (shot
    /// 55, light and dark; polish P1). Light only: ⋯ → 「自动标安全」 and its single undo
    /// (M8b); marking input (mine, safe, undo, 连点) through the cell labels; then `mine-errors` with 错误提示 on (the
    /// default): the wrong mark's label says 错误 and row 3's rail is over (shot 47, light).
    /// The light `mine-progress` launch saves its game (`-uitest-record 1`), so its last step goes back to the home,
    /// where the resume card shows that game (`checkHomeContinue`, shot 54, M8e).
    @MainActor
    func test26_MinefieldBoard() throws {
        for appearance in UITestSupport.appearances {
            var arguments: [String] = UITestSupport.fixtureArguments("mine-progress")
            if appearance == "light" {
                arguments.append(contentsOf: UITestSupport.recordArguments)
            }
            let app = launchApp(appearance: appearance, extraArguments: arguments)
            waitFor(app, "cell_5_2")
            waitFor(app, "tool_mine")
            waitFor(app, "tool_safe")
            waitFor(app, "mine_box_counter")
            waitFor(app, "action_latch")
            XCTAssertTrue(waitFor(app, "action_hint").isEnabled, "the minefield 提示 key is enabled (M7d)")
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
            checkClueSelected(app, appearance: appearance)
            if appearance == "light" {
                checkAutoSafe(app)
                checkInput(app)
                checkHomeContinue(app, appearance: appearance)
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

    /// Polish P1 (A1): with r5c2 (closed, undecided) selected 「雷」 and 「安全」 are enabled; selecting the clue cell
    /// r5c6 disables both and dims their content (against the same key's ink a moment before). Shot
    /// 55-mine-clue-selected. Then r5c2 is selected again and the keys are back.
    @MainActor
    private func checkClueSelected(_ app: XCUIApplication, appearance: String) {
        XCTAssertTrue(waitFor(app, "tool_mine").isEnabled, "tool_mine is disabled on an undecided cell")
        XCTAssertTrue(waitFor(app, "tool_safe").isEnabled, "tool_safe is disabled on an undecided cell")
        let mineInk: Double = keyInk(app, "tool_mine")
        let safeInk: Double = keyInk(app, "tool_safe")
        tap(app, "cell_5_6")
        waitForEnabled(app, "tool_mine", false)
        waitForEnabled(app, "tool_safe", false)
        snap("55-mine-clue-selected", appearance: appearance)
        checkDimmed(app, "tool_mine", enabledInk: mineInk, appearance + " 「雷」 on a clue cell")
        checkDimmed(app, "tool_safe", enabledInk: safeInk, appearance + " 「安全」 on a clue cell")
        tap(app, "cell_5_2")
        waitForEnabled(app, "tool_mine", true)
        waitForEnabled(app, "tool_safe", true)
    }

    /// Waits until the element is enabled (or disabled); fails otherwise.
    @MainActor
    private func waitForEnabled(_ app: XCUIApplication, _ identifier: String, _ enabled: Bool) {
        let el: XCUIElement = element(app, identifier)
        let predicate = NSPredicate(format: enabled ? "enabled == true" : "enabled == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: UITestSupport.defaultTimeout)
        if result != XCTWaiter.Result.completed {
            XCTFail(identifier + (enabled ? " is not enabled" : " is not disabled"))
        }
    }

    /// ⋯ → 「自动标安全」 (M8b): row 3 holds its two mine marks, so r3c2 is marked safe; one undo takes the batch back.
    @MainActor
    private func checkAutoSafe(_ app: XCUIApplication) {
        let target: XCUIElement = waitFor(app, "cell_3_2")
        waitForLabel(target, contains: MinefieldScreenshotTests.unknownWord, "cell_3_2 at start")
        openMenuItem(app, identifier: "game_auto_safe", label: MinefieldScreenshotTests.autoSafeTitle)
        waitForLabel(target, contains: MinefieldScreenshotTests.safeWord, "cell_3_2 after 自动标安全")
        tap(app, "action_undo")
        waitForLabel(target, contains: MinefieldScreenshotTests.unknownWord, "cell_3_2 after one undo")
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

    /// Leaves the saved game for the home and selects minefield: the resume card names the game. Shot
    /// 54-home-continue-mine.
    @MainActor
    private func checkHomeContinue(_ app: XCUIApplication, appearance: String) {
        tapBack(app)
        waitForHomeTitle(app)
        tap(app, "mode_minefield")
        waitForSelected(app, "mode_minefield")
        waitFor(app, "difficulty_expert")
        waitForLabel(waitFor(app, "home_resume"), contains: MinefieldScreenshotTests.resumeLine, "home_resume")
        snap("54-home-continue-mine", appearance: appearance)
    }

    // MARK: - test27: hint, explanation, victory

    /// `mine-progress`, light and dark: 提示 opens the minefield explain mode on the first hint step (a saturation
    /// card that concludes r4c2). The panel is clean: the technique name, the 「从头讲」 toggle (`explain_restart`, KT
    /// decision 2), one sentence and ✕ ◀ ▶ ✓; no ⏭, counter, lesson chip or chips. Layout probe (also in iPad
    /// landscape, shot 48-mine-explain-landscape, light only): the explain board, both rails and the panel are inside
    /// the window and apart. Shot 48-mine-explain.
    /// Light only: 「从头讲」 hides ✓ and explains from the open cells, 「从当前讲」 brings both back; ✓ moves to the next
    /// card; after ✕ r4c2 is a hinted mine; 提示 opens again. Then `mine-progress` with
    /// `-uitest-idle-hint 3` (light): the capsule 「试试第 4 行第 2 列」 appears and a tap on it opens the same first
    /// card. Then `mine-almost` (light and dark): marking r9c7 completes the game, shot 49-mine-completion (light
    /// only), then the share page of that game, shot 53-share-card-mine (M8a).
    @MainActor
    func test27_MinefieldHintVictory() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance, extraArguments: UITestSupport.fixtureArguments("mine-progress"))
            waitFor(app, "cell_5_2")
            let hint: XCUIElement = waitFor(app, "action_hint")
            XCTAssertTrue(hint.isEnabled, "action_hint is disabled")
            hint.tap()
            waitFor(app, "explain_panel")
            waitFor(app, "explain_text", timeout: 30)
            waitFor(app, "explain_board")
            waitForLabel(app, "explain_title", containing: MinefieldScreenshotTests.explainTitle)
            waitForLabel(app, "explain_text", containing: MinefieldScreenshotTests.explainFirstCell)
            for absent in ["explain_next_digit", "explain_counter", "explain_lesson", "explain_chips"] {
                XCTAssertFalse(element(app, absent).exists, absent + " must not exist in the minefield panel")
            }
            for present in ["explain_restart", "explain_close", "explain_prev", "explain_next"] {
                waitFor(app, present)
            }
            XCTAssertTrue(waitFor(app, "explain_apply").isEnabled, "✓ is disabled on the first hint step")
            XCTAssertFalse(element(app, "board").exists, "the game board must be replaced by explain_board in explain mode")
            checkExplainLayout(app, moment: "portrait")
            if isPad {
                XCUIDevice.shared.orientation = .landscapeLeft
                let board: XCUIElement = waitFor(app, "explain_board")
                XCTAssertFalse(board.frame.isEmpty, "explain_board has no frame after rotation")
                checkExplainLayout(app, moment: "landscape")
                if appearance == "light" {
                    snap("48-mine-explain-landscape", appearance: appearance, landscape: .landscapeLeft)
                }
                XCUIDevice.shared.orientation = .portrait
                _ = waitFor(app, "explain_board").frame
            }
            snap("48-mine-explain", appearance: appearance)
            if appearance == "light" {
                // Decision 2: told from the open cells there is no ✓; back to the current board it returns.
                tap(app, "explain_restart")
                waitForLabel(app, "explain_text", containing: MinefieldScreenshotTests.explainFromStartCell,
                             timeout: 30)
                waitForDisappearance(app, "explain_apply")
                tap(app, "explain_restart")
                waitForLabel(app, "explain_text", containing: MinefieldScreenshotTests.explainFirstCell, timeout: 30)
                waitFor(app, "explain_apply")

                tap(app, "explain_apply")
                waitForLabel(app, "explain_text", containing: MinefieldScreenshotTests.explainSecondLead)
                tap(app, "explain_close")
                waitForDisappearance(app, "explain_panel")
                let filled: XCUIElement = waitFor(app, "cell_4_2")
                waitForLabel(filled, contains: MinefieldScreenshotTests.mineWord, "cell_4_2 after 填入")
                waitForLabel(filled, contains: MinefieldScreenshotTests.hintedWord, "cell_4_2 after 填入")
                tap(app, "action_hint")
                waitFor(app, "explain_panel")
                waitFor(app, "explain_text", timeout: 30)
            }
            app.terminate()

            if appearance == "light" {
                var idleArguments: [String] = UITestSupport.fixtureArguments("mine-progress")
                idleArguments.append(contentsOf: UITestSupport.idleHintArguments)
                let idle = launchApp(appearance: appearance, extraArguments: idleArguments)
                waitFor(idle, "cell_5_2")
                let banner: XCUIElement = waitFor(idle, "idle_hint", timeout: UITestSupport.idleHintTimeout)
                XCTAssertEqual(banner.label, MinefieldScreenshotTests.idleHintText)
                banner.tap()
                waitFor(idle, "explain_panel")
                waitFor(idle, "explain_text", timeout: 30)
                waitForLabel(idle, "explain_title", containing: MinefieldScreenshotTests.explainTitle)
                waitForLabel(idle, "explain_text", containing: MinefieldScreenshotTests.explainFirstCell)
                waitForDisappearance(idle, "idle_hint")
                idle.terminate()
            }

            let almost = launchApp(appearance: appearance,
                                   extraArguments: UITestSupport.fixtureArguments("mine-almost"))
            completeFixture(almost, cell: "cell_9_7", digit: "tool_mine")
            waitFor(almost, "completion_next")
            if appearance == "light" {
                snap("49-mine-completion", appearance: appearance)
            }
            snapShareCard(almost, "53-share-card-mine", appearance: appearance)
            almost.terminate()
        }
    }

    // MARK: - test28: generated board

    /// 专家 level 1 from the level list, as test08 and test09 do for the sudoku modes: the generated board appears
    /// within 60 s with its rails and tools laid out. Shot 50-generated-mine-expert (light only).
    @MainActor
    func test28_MinefieldGeneratedExpert() throws {
        let app = launchApp(appearance: "light")
        tap(app, "mode_minefield")
        waitForSelected(app, "mode_minefield")
        tap(app, "difficulty_expert")
        tap(app, "level_1")
        waitFor(app, "cell_1_1", timeout: 60)
        checkLayout(app, moment: "portrait")
        snap("50-generated-mine-expert", appearance: "light")
        app.terminate()
    }

    // MARK: - Helpers

    /// Explain mode: the explain board, both rails and the panel have frames inside the window (1 pt slack) and are
    /// pairwise apart (overlap of at most 1 pt; the rails touch the board's edges).
    @MainActor
    private func checkExplainLayout(_ app: XCUIApplication, moment: String) {
        let ids: [String] = ["explain_board", "mine_row_rail", "mine_col_rail", "explain_panel"]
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
        for i in 0..<ids.count {
            for j in (i + 1)..<ids.count {
                guard let a = frames[ids[i]], let b = frames[ids[j]] else { continue }
                let overlap: CGRect = a.intersection(b)
                let apart: Bool = overlap.isNull || overlap.width <= 1 || overlap.height <= 1
                XCTAssertTrue(apart, ids[i] + " \(a) overlaps " + ids[j] + " \(b) " + moment)
            }
        }
    }

    /// Waits until an element with the identifier exists whose label contains `text` (safe while the element is
    /// replaced, e.g. by the loading spinner); fails with the last label otherwise.
    @MainActor
    private func waitForLabel(_ app: XCUIApplication, _ identifier: String, containing text: String,
                              timeout: TimeInterval = UITestSupport.defaultTimeout) {
        let predicate = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, text)
        let match: XCUIElement = app.descendants(matching: .any).matching(predicate).firstMatch
        if !match.waitForExistence(timeout: timeout) {
            let el: XCUIElement = element(app, identifier)
            let shown: String = el.exists ? el.label : "(missing)"
            XCTFail(identifier + " label lacks '" + text + "': '" + shown + "'")
        }
    }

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
