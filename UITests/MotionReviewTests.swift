import XCTest

/// Scripted taps for the motion review clips of polish P6 to P11 (plan §4.3): one test per clip, each in light and
/// dark. They take no screenshots and check only that the script reached its screens; a person looks at the recordings.
///
/// Skipped unless the runner's environment has `UITEST_MOTION_REVIEW=1`, so no normal run (or CI shard) launches them.
/// xcodebuild strips the `TEST_RUNNER_` prefix on the way to the runner. While `xcrun simctl io <udid> recordVideo
/// shots/motion/<name>.mp4` records in another shell:
///
///     TEST_RUNNER_UITEST_MOTION_REVIEW=1 xcodebuild test-without-building … \
///       -only-testing:SudokuUITests/MotionReviewTests/testClip1_LevelStart
///
/// The launches turn the app's motion on (`-uitest-motion 1`, `-uitest-animations on`). For the Reduce Motion pass turn
/// Reduce Motion on in the simulator first: it wins over those arguments (`BoardMotion.isOn`).
final class MotionReviewTests: XCTestCase {

    /// `UITEST_MOTION_REVIEW`, or the unstripped name should a runner pass it through as it is.
    private static var isRequested: Bool {
        let environment: [String: String] = ProcessInfo.processInfo.environment
        return environment["UITEST_MOTION_REVIEW"] == "1" || environment["TEST_RUNNER_UITEST_MOTION_REVIEW"] == "1"
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(MotionReviewTests.isRequested, "motion review: set TEST_RUNNER_UITEST_MOTION_REVIEW=1")
    }

    // MARK: - Clips

    /// 1. Level start in each mode, on 专家, the slowest to generate: 「生成中」 only if it takes more than 0.3 s.
    @MainActor
    func testClip1_LevelStart() throws {
        for appearance in UITestSupport.appearances {
            let app = launchReview(appearance)
            for mode in ["mode_classic", "mode_killer", "mode_minefield"] {
                waitForHomeTitle(app)
                tap(app, mode)
                linger(0.6)
                tap(app, "difficulty_expert")
                tap(app, "level_1")
                waitFor(app, "cell_1_1", timeout: 60)
                linger(1.2)
                tapBack(app)
                waitFor(app, "level_1")
                tapBack(app)
            }
            waitForHomeTitle(app)
            app.terminate()
        }
    }

    /// 2. 提示 in each mode, then 「从头讲」 and back: no spinner and no 「讲解」 title unless a trace takes more than 0.3 s.
    @MainActor
    func testClip2_Hint() throws {
        for appearance in UITestSupport.appearances {
            for fixture in ["classic-idle", "killer-progress", "mine-progress"] {
                let app = launchReview(appearance, UITestSupport.fixtureArguments(fixture))
                waitFor(app, "action_hint")
                linger(0.8)
                tap(app, "action_hint")
                waitFor(app, "explain_text", timeout: 30)
                linger(1.2)
                for _ in 0..<2 {
                    tap(app, "explain_restart")
                    linger(0.8)
                    waitFor(app, "explain_text", timeout: 30)
                    linger(0.8)
                }
                tap(app, "explain_close")
                waitFor(app, "action_hint")
                linger(0.6)
                app.terminate()
            }
        }
    }

    /// 3. 「还有错误」 with 错误提示 off. In `classic-almost` only r9c1 is empty (its digit is 9): r9c4's 2 becomes the 9
    /// and r9c1 the 2, so the board is full with two errors. The second warning is the 2 erased and entered again.
    @MainActor
    func testClip3_StillWrong() throws {
        for appearance in UITestSupport.appearances {
            var arguments: [String] = UITestSupport.fixtureArguments("classic-almost")
            arguments.append(contentsOf: UITestSupport.errorsOffArguments)
            let app = launchReview(appearance, arguments)
            tap(app, "cell_9_4")
            tap(app, "action_erase")
            tap(app, "pad_9")
            tap(app, "cell_9_1")
            linger(0.8)
            for _ in 0..<2 {
                tap(app, "pad_2")
                waitFor(app, "game_notice", timeout: 5)
                waitForDisappearance(app, "game_notice")
                linger(0.8)
                tap(app, "action_erase")
                linger(0.8)
            }
            app.terminate()
        }
    }

    /// 4. The idle hint comes, goes with a tap on a cell, comes again, and a tap on it opens 讲解.
    @MainActor
    func testClip4_IdleHint() throws {
        for appearance in UITestSupport.appearances {
            var arguments: [String] = UITestSupport.fixtureArguments("classic-idle")
            arguments.append(contentsOf: UITestSupport.idleHintArguments)
            let app = launchReview(appearance, arguments)
            waitFor(app, "idle_hint", timeout: UITestSupport.idleHintTimeout)
            // The board's flash takes 2.7 s.
            linger(3.2)
            tap(app, "cell_1_1")
            linger(1.5)
            waitFor(app, "idle_hint", timeout: UITestSupport.idleHintTimeout)
            linger(1)
            tap(app, "idle_hint")
            waitFor(app, "explain_panel")
            linger(1)
            tap(app, "explain_close")
            linger(1)
            app.terminate()
        }
    }

    /// 5. Every switch between two modes, both ways, on the start card with some progress, so the thumb, the mesh, the
    /// counts and the card's small board all change.
    @MainActor
    func testClip5_ModeSwitches() throws {
        for appearance in UITestSupport.appearances {
            let app = launchReview(appearance, UITestSupport.progressArguments)
            waitForHomeTitle(app)
            waitFor(app, "home_start")
            tap(app, "mode_classic")
            linger(0.8)
            for mode in ["mode_killer", "mode_minefield", "mode_classic", "mode_minefield", "mode_killer",
                         "mode_classic"] {
                tap(app, mode)
                linger(1)
            }
            app.terminate()
        }
    }

    /// 6. A slow swipe back from a game with a new digit (r2c2 = 7), once cancelled and once completed: the 「继续」 card
    /// under the finger already has the digit, and does not change when the game has gone.
    @MainActor
    func testClip6_SwipeBack() throws {
        for appearance in UITestSupport.appearances {
            let app = launchReview(appearance, UITestSupport.saveArguments)
            tap(app, "home_resume")
            tap(app, "cell_2_2")
            tap(app, "pad_7")
            linger(1)
            edgeSwipe(app, to: 0.35, hold: 1.5)
            linger(1)
            XCTAssertTrue(waitFor(app, "cell_2_2").isHittable, "the short swipe left the game")
            edgeSwipe(app, to: 0.85, hold: 0.8)
            waitForHomeTitle(app)
            waitFor(app, "home_resume")
            linger(2)
            app.terminate()
        }
    }

    /// 7. 讲解 in each mode (polish P7, B5), on iPad in landscape: open, ▶ ▶ ◀, ⏭ (not in Minefield), ✓, 「从头讲」 and
    /// back, ✕. With the motion on, a board on its way out must be gone for accessibility at once.
    @MainActor
    func testClip7_Explain() throws {
        if isPad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        for appearance in UITestSupport.appearances {
            for fixture in ["classic-progress", "killer-progress", "mine-progress"] {
                let app = launchReview(appearance, UITestSupport.fixtureArguments(fixture))
                waitFor(app, "board")
                linger(0.8)
                tap(app, "action_hint")
                waitFor(app, "explain_board")
                XCTAssertFalse(element(app, "board").exists, fixture + ": the game board is still there in 讲解")
                waitFor(app, "explain_text", timeout: 30)
                linger(1.2)
                for key in ["explain_next", "explain_next", "explain_prev", "explain_next_digit", "explain_apply"] {
                    let el: XCUIElement = element(app, key)
                    if el.exists && el.isEnabled {
                        el.tap()
                        linger(0.8)
                    }
                }
                for _ in 0..<2 {
                    tap(app, "explain_restart")
                    waitFor(app, "explain_text", timeout: 30)
                    linger(0.8)
                }
                tap(app, "explain_close")
                waitFor(app, "board")
                XCTAssertFalse(element(app, "explain_board").exists, fixture + ": the explain board is still there")
                XCTAssertFalse(element(app, "explain_panel").exists, fixture + ": the panel is still there")
                linger(0.8)
                app.terminate()
            }
        }
        if isPad {
            XCUIDevice.shared.orientation = .portrait
        }
    }

    /// 8. Minefield marks (polish P8, B6 to B8) and 「自动笔记」, on iPad in portrait and then in landscape:
    /// - r5c3: 「雷」, changed to 「安全」, cleared, and undone back to the start;
    /// - 连点 with 「雷」 on five mines, then five undos: one bead of each rail and of the dial at a time, and 「剩 n」;
    /// - 「自动标安全」 (a wave, then one sweep) and one undo;
    /// - r3c2 wrongly marked as a mine (slash, row 3 over), then 错误提示 off and on again;
    /// - 「自动笔记」 and one undo in Classic and Killer.
    @MainActor
    func testClip8_MinefieldMotion() throws {
        for landscape in isPad ? [false, true] : [false] {
            if isPad {
                XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
            }
            for appearance in UITestSupport.appearances {
                let app = launchReview(appearance, UITestSupport.fixtureArguments("mine-progress"))
                tap(app, "cell_5_3")
                linger(0.8)
                for key in ["tool_mine", "tool_safe", "tool_safe", "action_undo", "action_undo", "action_undo"] {
                    tap(app, key)
                    linger(0.8)
                }

                tap(app, "action_latch")
                tap(app, "tool_mine")
                for cell in ["cell_4_2", "cell_4_8", "cell_5_3", "cell_5_5", "cell_6_6"] {
                    tap(app, cell)
                    linger(0.5)
                }
                tap(app, "action_latch")
                for _ in 0..<5 {
                    tap(app, "action_undo")
                    linger(0.5)
                }

                openMenuItem(app, identifier: "game_auto_safe", label: "自动标安全")
                linger(1.5)
                tap(app, "action_undo")
                linger(1)

                tap(app, "cell_3_2")
                tap(app, "tool_mine")
                linger(1)
                for _ in 0..<2 {
                    tapErrorHighlight(app)
                    linger(1)
                }
                app.terminate()

                for fixture in ["classic-idle", "killer-progress"] {
                    let notes = launchReview(appearance, UITestSupport.fixtureArguments(fixture))
                    waitFor(notes, "board")
                    linger(0.8)
                    openMenuItem(notes, identifier: "game_auto_notes", label: "自动笔记")
                    linger(1.2)
                    tap(notes, "action_undo")
                    linger(1)
                    notes.terminate()
                }
            }
        }
        if isPad {
            XCUIDevice.shared.orientation = .portrait
        }
    }

    /// 9. Killer cages (polish P9, B9), from the fixture's r4c4: the outline moves through cages of every shape, among them
    /// two in corners of the board (r1c1, r9c9), and within one cage (r4c5) it stays. Then the cage of r4c7 (sum 24, its
    /// other three cells are filled): a 5 finishes it and the sum fades, 擦除 brings the sum back, 撤销 finishes it again,
    /// and a 6 in place of the 5 (25) does not.
    @MainActor
    func testClip9_KillerCages() throws {
        for appearance in UITestSupport.appearances {
            let app = launchReview(appearance, UITestSupport.fixtureArguments("killer-progress"))
            waitFor(app, "board")
            linger(1)
            for cell in ["cell_4_5", "cell_5_7", "cell_4_1", "cell_1_1", "cell_9_9", "cell_8_5", "cell_4_7"] {
                tap(app, cell)
                linger(0.8)
            }
            for key in ["pad_5", "action_erase", "action_undo", "pad_6"] {
                tap(app, key)
                linger(1.2)
            }
            app.terminate()
        }
    }

    /// 10. What grows out of what (polish P11, B10), each opened and closed again:
    /// - 自定义 from the home and from 无限, dragged down;
    /// - the home card into its game: a slow swipe back let go early, Back, and a whole swipe back; the card must be
    ///   there again each time;
    /// - level tile 3 into its game, a drag down over the board (the game must stay), Back into the tile;
    /// - 「教学 ›」 in 讲解, closed with ✕ and dragged down.
    @MainActor
    func testClip10_Zooms() throws {
        for appearance in UITestSupport.appearances {
            let app = launchReview(appearance, UITestSupport.saveArguments)
            waitForHomeTitle(app)
            linger(0.8)
            tap(app, "difficulty_custom")
            dragSheetDown(app, above: "custom_clues", by: 60)
            tap(app, "home_infinite")
            tap(app, "infinite_custom")
            dragSheetDown(app, above: "custom_clues", by: 60)
            tapBack(app)

            tap(app, "home_resume")
            waitFor(app, "cell_5_5")
            linger(1)
            edgeSwipe(app, to: 0.35, hold: 1)
            linger(1)
            XCTAssertTrue(waitFor(app, "cell_5_5").isHittable, "the short swipe left the game")
            tapBack(app)
            waitForHomeTitle(app)
            linger(1.5)
            XCTAssertTrue(waitFor(app, "home_resume").isHittable, "no home card after Back")
            tap(app, "home_resume")
            waitFor(app, "cell_5_5")
            linger(1)
            edgeSwipe(app, to: 0.85, hold: 0.5)
            waitForHomeTitle(app)
            linger(1.5)
            XCTAssertTrue(waitFor(app, "home_resume").isHittable, "no home card after the swipe back")

            tap(app, "difficulty_easy")
            tap(app, "level_3")
            waitFor(app, "cell_5_5", timeout: 60)
            linger(1)
            let top: XCUICoordinate = waitFor(app, "cell_1_5")
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: app.frame.height / 3)))
            linger(1)
            XCTAssertTrue(waitFor(app, "cell_5_5").isHittable, "a drag down closed the game")
            tapBack(app)
            waitFor(app, "level_3")
            linger(1)
            app.terminate()

            var arguments: [String] = UITestSupport.fixtureArguments("classic-progress")
            arguments.append(contentsOf: UITestSupport.explainArguments("hiddenSingle"))
            let explain = launchReview(appearance, arguments)
            waitFor(explain, "explain_text", timeout: 30)
            linger(0.8)
            tap(explain, "explain_lesson")
            waitFor(explain, "lesson_card")
            linger(1)
            tap(explain, "lesson_close")
            waitForDisappearance(explain, "lesson_card")
            linger(0.8)
            tap(explain, "explain_lesson")
            dragSheetDown(explain, above: "lesson_card", by: 30)
            waitForDisappearance(explain, "lesson_card")
            linger(0.8)
            explain.terminate()
        }
    }

    /// 11. Victory (polish P11, B10, B11), in each mode's `*-almost` game after the celebration: 「分享」 grows into the
    /// share page, whose own background must be whole (`checkShareSeam`), and shrinks back; then 返回, which must lead
    /// home. Last 下一题 and 下一关: the victory screen fades while the next board comes in.
    @MainActor
    func testClip11_LeavingVictory() throws {
        let games: [(fixture: String, cell: String, key: String)] = [
            (fixture: "classic-almost", cell: "cell_9_1", key: "pad_9"),
            (fixture: "killer-almost", cell: UITestSupport.killerAlmostCell, key: UITestSupport.killerAlmostDigit),
            (fixture: "mine-almost", cell: "cell_9_7", key: "tool_mine"),
        ]
        for appearance in UITestSupport.appearances {
            for game in games {
                let app = launchReview(appearance, UITestSupport.fixtureArguments(game.fixture))
                completeFixture(app, cell: game.cell, digit: game.key)
                waitFor(app, "completion_next", timeout: 8)
                linger(1)
                tap(app, "completion_share")
                waitFor(app, "share_card")
                linger(1)
                checkShareSeam(app, appearance + " " + game.fixture + " zoomed share page")
                tap(app, "share_close")
                waitForDisappearance(app, "share_card")
                linger(0.8)
                tap(app, "completion_back")
                waitForHomeTitle(app)
                linger(1)
                app.terminate()
            }
            for fixture in ["infinite-almost", "classic-almost"] {
                let app = launchReview(appearance, UITestSupport.fixtureArguments(fixture))
                completeFixture(app, cell: "cell_9_1", digit: "pad_9")
                waitFor(app, "completion_next", timeout: 8)
                linger(0.8)
                tap(app, "completion_next")
                waitForDisappearance(app, "completion_title")
                waitFor(app, "cell_5_5", timeout: 60)
                linger(1.2)
                app.terminate()
            }
        }
    }

    /// 12. Lessons (polish P11, B12), on iPad in portrait and then in landscape: 最后一个数 card by card, its demo forward
    /// and back, a wrong and a right tap on its practice board; 数独是什么 to its small board: a digit that clashes, the
    /// right one, 重来; 换个样子: a swap, the mirror, 重来.
    @MainActor
    func testClip12_LessonSteps() throws {
        for landscape in isPad ? [false, true] : [false] {
            for appearance in UITestSupport.appearances {
                let app = launchReview(appearance, UITestSupport.learnArguments)
                if landscape {
                    XCUIDevice.shared.orientation = .landscapeLeft
                }
                tap(app, "learn_lesson_singles")
                waitFor(app, "lesson_card")
                linger(3)
                for key in ["lesson_next", "lesson_next", "lesson_demo_next", "lesson_demo_next", "lesson_demo_prev",
                            "lesson_prev", "lesson_next", "lesson_next"] {
                    tap(app, key)
                    linger(0.8)
                }
                for cell in ["practice_cell_0", "practice_cell_40"] {
                    tap(app, cell)
                    linger(0.6)
                }
                tapBack(app)

                tap(app, "learn_lesson_rules")
                for _ in 0..<4 {
                    tap(app, "lesson_next")
                    linger(0.4)
                }
                for key in ["mini_cell_\(UITestSupport.miniEmptyCell)", "mini_key_\(UITestSupport.miniConflictDigit)",
                            "mini_key_\(UITestSupport.miniRightDigit)", "mini_reset"] {
                    tap(app, key)
                    linger(0.6)
                }
                tapBack(app)

                let row: XCUIElement = element(app, "learn_lesson_" + UITestSupport.symmetryLesson)
                for _ in 0..<6 where !(row.exists && row.isHittable) {
                    app.swipeUp()
                }
                row.tap()
                for key in ["sym_key_swap_rows", "sym_key_mirror", "sym_reset"] {
                    tap(app, key)
                    linger(0.8)
                }
                app.terminate()
            }
        }
        if isPad {
            XCUIDevice.shared.orientation = .portrait
        }
    }

    // MARK: - Helpers

    /// Waits for `identifier` in the open sheet, then drags the sheet down by its header, `distance` above that
    /// element.
    @MainActor
    private func dragSheetDown(_ app: XCUIApplication, above identifier: String, by distance: CGFloat) {
        let inside: CGRect = waitFor(app, identifier).frame
        linger(1)
        let corner: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let start: XCUICoordinate = corner.withOffset(CGVector(dx: inside.midX, dy: inside.minY - distance))
        let end: XCUICoordinate = corner.withOffset(CGVector(dx: inside.midX, dy: app.frame.maxY - 20))
        start.press(forDuration: 0.05, thenDragTo: end)
        linger(1)
    }

    /// ⋯ → 错误提示, a toggle without an identifier.
    @MainActor
    private func tapErrorHighlight(_ app: XCUIApplication) {
        tap(app, "game_menu")
        let title = NSPredicate(format: "label == %@", "错误提示")
        let toggle: XCUIElement = app.descendants(matching: .any).matching(title).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: UITestSupport.defaultTimeout), "错误提示 is not in the menu")
        toggle.tap()
    }

    @MainActor
    private func launchReview(_ appearance: String, _ extra: [String] = []) -> XCUIApplication {
        var arguments: [String] = UITestSupport.motionArguments
        arguments.append(contentsOf: UITestSupport.animationsOnArguments)
        arguments.append(contentsOf: extra)
        return launchApp(appearance: appearance, extraArguments: arguments)
    }

    /// Leaves the screen as it is for `seconds`, for the recording.
    @MainActor
    private func linger(_ seconds: TimeInterval) {
        let never = XCTestExpectation(description: "linger")
        _ = XCTWaiter().wait(for: [never], timeout: seconds)
    }

    /// A slow drag from the left edge to `fraction` of the width that rests there for `hold` seconds before the finger
    /// lifts. The system decides from the resting place: well before the middle it cancels, well past it it pops.
    @MainActor
    private func edgeSwipe(_ app: XCUIApplication, to fraction: CGFloat, hold: TimeInterval) {
        let edge: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        let start: XCUICoordinate = edge.withOffset(CGVector(dx: 2, dy: 0))
        let end: XCUICoordinate = edge.withOffset(CGVector(dx: app.frame.width * fraction, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 150),
                    thenHoldForDuration: hold)
    }
}
