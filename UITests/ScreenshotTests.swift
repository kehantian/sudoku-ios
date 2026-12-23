import XCTest

/// Screenshot flows (PLAN 4.2). Every test runs in light and dark appearance, relaunching the app each time.
final class ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Batch 6: home, level grid, custom sheet

    /// Home without a saved game (the start card), classic and killer. Light also checks where the title and the cards
    /// stand on the screen, in all three modes (`checkHomeBalance`).
    @MainActor
    func test01_Home() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance, extraArguments: UITestSupport.progressArguments)
            waitForHomeTitle(app)
            waitFor(app, "difficulty_easy")
            snap("01-home", appearance: appearance)
            if isPad {
                snapLandscapeHome(app, "01-home-landscape", appearance: appearance)
            }
            tap(app, "mode_killer")
            waitFor(app, "difficulty_expert")
            snap("02-home-killer", appearance: appearance)
            if appearance == "light" {
                checkHomeBalance(app, hero: "home_start")
            }
            app.terminate()
        }
    }

    /// The home's cards in portrait are balanced on the screen (KT: 「现在有点偏下」) and stay put when the mode changes.
    /// Read in each mode from the frames of the hero (`home_start` / `home_resume`), the mode switch and the last tile;
    /// the numbers go to the log (`HOME-BALANCE …`).
    /// - The hero starts below the title bar, and the clear height above it is at most `homeMaxSpaceAbove` of the clear
    ///   height below the tiles.
    /// - iPhone: the middle of the cards is about the middle of the screen, the tab bar is at least as far from the
    ///   tiles as the switch is from the hero, and 「数独」 stands where `checkHomeTitle` wants it.
    @MainActor
    private func checkHomeBalance(_ app: XCUIApplication, hero: String) {
        var before: [CGRect] = []
        for mode in ["mode_classic", "mode_killer", "mode_minefield"] {
            // Every frame is read after the tap, which waits for the app to be idle (iPad: rotated back to portrait).
            tap(app, mode)
            waitForSelected(app, mode, true)
            let titleBar: CGRect = waitForHomeTitle(app).frame
            let card: CGRect = waitFor(app, hero).frame
            let segment: CGRect = waitFor(app, "mode_classic").frame
            let tile: CGRect = waitFor(app, "difficulty_custom").frame
            let pageEnd: CGFloat = isPad ? app.frame.maxY : tabBarTop(app)

            let above: CGFloat = card.minY - titleBar.maxY
            // A segment lies 4 pt inside the switch.
            let gap: CGFloat = segment.minY - 4 - card.maxY
            let below: CGFloat = pageEnd - tile.maxY
            // How far the middle of the cards lies below the middle of the screen.
            let offset: CGFloat = (card.minY + tile.maxY) / 2 - app.frame.midY
            let what: String = UITestSupport.deviceSlug + " " + hero + " " + mode
            var line: String = what
            line += " cards=" + points(card.minY) + "-" + points(tile.maxY) + " above=" + points(above)
            line += " gap=" + points(gap) + " below=" + points(below) + " offset=" + points(offset)
            print("HOME-BALANCE " + line)

            XCTAssertGreaterThanOrEqual(above, 0, "the hero starts under the title bar: " + line)
            XCTAssertLessThanOrEqual(above, UITestSupport.homeMaxSpaceAbove * below, "the cards sit too low: " + line)
            if !isPad {
                XCTAssertLessThanOrEqual(offset, UITestSupport.homeMaxBelowMiddle, "the cards sit too low: " + line)
                XCTAssertGreaterThanOrEqual(offset, -UITestSupport.homeMaxAboveMiddle,
                                            "the cards sit too high: " + line)
                XCTAssertGreaterThanOrEqual(below, gap - 1, "the tab bar crowds the tiles: " + line)
                checkHomeTitle(app, card: card, what)
            }

            let now: [CGRect] = [card, segment, tile]
            for (frame, old) in zip(now, before) {
                XCTAssertEqual(frame.minY, old.minY, accuracy: 0.5, "the mode switch moved a card: " + line)
                XCTAssertEqual(frame.maxY, old.maxY, accuracy: 0.5, "the mode switch resized a card: " + line)
            }
            before = now
        }
    }

    /// One decimal, e.g. `131.4`.
    private func points(_ value: CGFloat) -> String {
        return String(format: "%.1f", Double(value))
    }

    /// iPhone: 「数独」 stands where a root tab's title should (`readRootTitle`), and its glyphs end at least
    /// `homeTitleMinGap` above the hero. The numbers go to the log (`HOME-TITLE …`).
    @MainActor
    private func checkHomeTitle(_ app: XCUIApplication, card: CGRect, _ what: String) {
        guard let title = readRootTitle(app, UITestSupport.homeTitleIdentifier, name: UITestSupport.homeTitle,
                                        above: card.minY, what) else { return }
        let gap: CGFloat = card.minY - title.ink.bottom
        let line: String = title.line + " gap=" + points(gap)
        print("HOME-TITLE " + line)
        XCTAssertGreaterThanOrEqual(gap, UITestSupport.homeTitleMinGap, "the title crowds the hero: " + line)
    }

    /// iPhone: the title of the root tab on the screen (`RootTabTitle` in the app) stands in the bar row, a little
    /// lower than the system would put it (KT: 「"数独"需要在略微往下一点」). Its height is read from the pixels between the
    /// status bar and `content` (the top edge of what stands below the title), so glyphs that are cut off fail too.
    /// - Lowering the title did not make the bar any higher than on the pushed screens.
    /// - VoiceOver finds the title (`identifier`) as `name`, with its frame around the glyphs.
    /// - The glyphs are whole, and their middle is `rootTitleMiddle` below the status bar.
    @MainActor
    private func readRootTitle(_ app: XCUIApplication, _ identifier: String, name: String, above content: CGFloat,
                               _ what: String) -> RootTitle? {
        let bar: CGRect = waitForHomeTitle(app, title: name).frame
        let title: XCUIElement = waitFor(app, identifier)
        let frame: CGRect = title.frame
        let strip: CGRect = CGRect(x: frame.minX, y: bar.minY, width: frame.width, height: content - 1 - bar.minY)
        guard let pixels = ScreenPixels(png: XCUIScreen.main.screenshot().pngRepresentation, screen: app.frame),
              let ink = pixels.inkEdges(in: strip, step: 0.35) else {
            XCTFail("no title in the bar row: " + what)
            return nil
        }

        let middle: CGFloat = (ink.top + ink.bottom) / 2 - bar.minY
        var line: String = what + " ink=" + points(ink.top) + "-" + points(ink.bottom) + " middle=" + points(middle)
        line += " element=" + points(frame.minY) + "-" + points(frame.maxY)
        line += " bar=" + points(bar.minY) + "-" + points(bar.maxY)
        XCTAssertEqual(Double(bar.height), UITestSupport.compactTitleBarAllowance, accuracy: 1,
                       "the bar is not as high as on the pushed screens: " + line)
        XCTAssertEqual(title.label, name, "the title for VoiceOver: " + line)
        XCTAssertGreaterThanOrEqual(ink.bottom - ink.top, UITestSupport.rootTitleMinHeight,
                                    "the title is cut off: " + line)
        XCTAssertTrue(UITestSupport.rootTitleMiddle.contains(middle), "the title stands too high or too low: " + line)
        XCTAssertTrue(frame.minY <= ink.top && ink.bottom <= frame.maxY, "VoiceOver's frame is off the title: " + line)
        return RootTitle(bar: bar, frame: frame, ink: ink, middle: middle, line: line, pixels: pixels)
    }

    /// The title of 记录, 教学 or 更多 with its list at the top (`readRootTitle`), and where the list starts: the top edge
    /// of its first element `first` is `starts` below the bar. The numbers go to the log (`TAB-TITLE …`). iPad: the
    /// title is the system's large one, without an identifier (nil).
    @MainActor
    private func readListTitle(_ app: XCUIApplication, _ identifier: String, name: String, first: String,
                               starts: ClosedRange<CGFloat>, _ appearance: String) -> RootTitle? {
        let top: XCUIElement = waitFor(app, first)
        if isPad {
            XCTAssertFalse(element(app, identifier).exists, identifier + " on iPad")
            return nil
        }
        let bar: CGRect = waitForHomeTitle(app, title: name).frame
        let what: String = UITestSupport.deviceSlug + " " + appearance + " " + identifier
        // Nothing but the title is drawn above the list's top margin (`RootTabTitle.listTopMargin`, 16 pt).
        guard let title = readRootTitle(app, identifier, name: name, above: bar.maxY + 14, what) else { return nil }
        let start: CGFloat = top.frame.minY - bar.maxY
        let line: String = title.line + " " + first + "=" + points(start)
        print("TAB-TITLE " + line)
        XCTAssertTrue(starts.contains(start), "the list starts too close to the title or too far from it: " + line)
        return title
    }

    /// The titles of the root tabs, read in one launch, are level (KT: 「首页位置满意，顺手把记录、教学、更多三个 Tab 的标题高度
    /// 也齐平一下」) and start at the same margin.
    @MainActor
    private func checkRootTitles(_ titles: [RootTitle], levelWith home: RootTitle) {
        for title in titles {
            let line: String = title.line + ", home: " + home.line
            XCTAssertEqual(title.frame.minX, home.frame.minX, accuracy: 0.5, "another margin: " + line)
            XCTAssertEqual(title.frame.minY, home.frame.minY, accuracy: 0.5, "not level: " + line)
            XCTAssertEqual(title.frame.height, home.frame.height, accuracy: 0.5, "another size: " + line)
            XCTAssertEqual(title.middle, home.middle, accuracy: 1, "the glyphs are not level: " + line)
        }
    }

    /// The bar row of a scrolled list looks as it did at rest: the title has not moved, and nothing that scrolled up
    /// shows through behind it (`RootTabTitleCover`).
    @MainActor
    private func checkNothingShowsBehindTheTitle(_ app: XCUIApplication, _ identifier: String, rest: RootTitle) {
        XCTAssertEqual(element(app, identifier).frame.minY, rest.frame.minY, accuracy: 0.5, "it moved: " + rest.line)
        // The scroll indicator is at the trailing edge.
        let row: CGRect = CGRect(x: rest.bar.minX, y: rest.bar.minY, width: rest.bar.width - 16,
                                 height: rest.bar.height)
        guard let pixels = ScreenPixels(png: XCUIScreen.main.screenshot().pngRepresentation, screen: app.frame),
              let change = pixels.change(from: rest.pixels, in: row) else {
            XCTFail("no pixels of the bar row: " + rest.line)
            return
        }
        print("TAB-TITLE " + rest.line + " scrolled-change=" + String(format: "%.3f", change))
        XCTAssertLessThanOrEqual(change, UITestSupport.rootTitleMaxChange, "rows show behind the title: " + rest.line)
    }

    /// The back button of a pushed screen carries the name of the root tab (for VoiceOver; iOS 26 draws only the
    /// chevron).
    @MainActor
    private func checkBackButton(_ app: XCUIApplication, named title: String) {
        let back: XCUIElement = app.navigationBars.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no back button named " + title)
    }

    /// The level list with the next level near the top (8: the list opens at level 1) and far down
    /// (`checkFarLevels`). The back button carries the name of the home (`checkBackButton`).
    @MainActor
    func test02_LevelGrid() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance, extraArguments: UITestSupport.progressArguments)
            tap(app, "difficulty_easy")
            waitFor(app, "levels_next")
            checkBackButton(app, named: UITestSupport.homeTitle)
            XCTAssertTrue(waitUntilHittable(element(app, "level_1"), timeout: UITestSupport.defaultTimeout),
                          "level_1 is not on the first screen (next level 8)")
            snap("03-levels", appearance: appearance)
            if appearance == "dark" {
                // Polish P1 (A2): the main button is the deep blue in dark too, so its white label stays readable.
                checkFillContrast(app, "levels_next", minimum: UITestSupport.prominentFillMinContrast,
                                  "dark levels_next")
            }
            app.terminate()
            checkFarLevels(appearance: appearance)
        }
    }

    /// Polish P4 (A8): with 140 levels done the list opens with level 141 in view, whole and above the docked 下一关
    /// (on an iPad in portrait it is on the first screen anyway). Shot `57-levels-far`; then a tap on the tile, with no
    /// scrolling before it, opens the game.
    @MainActor
    private func checkFarLevels(appearance: String) {
        let app = launchApp(appearance: appearance, extraArguments: UITestSupport.farProgressArguments)
        tap(app, "difficulty_easy")
        waitForLabel(app, "levels_next", containing: String(UITestSupport.farLevel))
        let identifier: String = "level_" + String(UITestSupport.farLevel)
        let level: XCUIElement = element(app, identifier)
        XCTAssertTrue(waitUntilHittable(level, timeout: UITestSupport.defaultTimeout),
                      identifier + " is not in view when the list opens")
        let dock: CGRect = waitFor(app, "levels_next").frame
        XCTAssertLessThanOrEqual(level.frame.maxY, dock.minY, identifier + " lies behind 下一关")
        snap("57-levels-far", appearance: appearance)
        level.tap()
        waitFor(app, "cell_1_1", timeout: 30)
        app.terminate()
    }

    @MainActor
    func test03_CustomSheet() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance)
            tap(app, "difficulty_custom")
            waitFor(app, "custom_start")
            waitFor(app, "custom_clues")
            snap("04-custom-classic", appearance: appearance)
            app.terminate()

            let killerApp = launchApp(appearance: appearance)
            tap(killerApp, "mode_killer")
            tap(killerApp, "difficulty_custom")
            waitFor(killerApp, "custom_start")
            waitFor(killerApp, "custom_cage")
            snap("05-custom-killer", appearance: appearance)
            killerApp.terminate()
        }
    }

    // MARK: - Batch 7: game screen

    @MainActor
    func test04_ClassicBoard() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance,
                                extraArguments: UITestSupport.fixtureArguments("classic-progress"))
            waitFor(app, "cell_5_4")
            waitFor(app, "pad_9")
            snap("06-classic-board", appearance: appearance)
            if isPad {
                snapLandscape(app, "06-classic-board-landscape", appearance: appearance, waitIdentifier: "cell_5_4")
            }
            app.terminate()
        }
    }

    @MainActor
    func test05_Notes() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance,
                                extraArguments: UITestSupport.fixtureArguments("classic-notes"))
            waitFor(app, "action_notes")
            tap(app, "cell_5_5")
            tap(app, "pad_1")
            waitFor(app, "cell_5_5")
            snap("07-classic-notes", appearance: appearance)
            if appearance == "light" {
                checkNoteModeKeys(app)
            }
            app.terminate()
        }
    }

    /// Improvement plan A2-1 (slice I3): while 笔记 is on, the pad digits are drawn in the pencil style and the digits
    /// noted in the selected cell carry the selected tint (and the selected trait). The `classic-notes` fixture
    /// starts with 笔记 on, so `action_notes` is tapped only if it is off. r4c3 holds its candidates 1, 3, 6, 7 as
    /// notes (row 4 has 8, 4, 2; column 3 has 9, 4, 5): its keys are selected, the key of 8 is not. Shot:
    /// `light-43-note-mode`.
    @MainActor
    private func checkNoteModeKeys(_ app: XCUIApplication) {
        let notes: XCUIElement = waitFor(app, "action_notes")
        if !notes.isSelected {
            notes.tap()
        }
        waitForSelected(app, "action_notes", true)
        // A dropped cell tap is repeated once (the rule of `completeFixture`; selecting is idempotent).
        let cell: XCUIElement = waitFor(app, "cell_4_3")
        cell.tap()
        if !waitForSelection(cell, timeout: 3) {
            cell.tap()
            _ = waitForSelection(cell, timeout: 3)
        }
        for digit in [1, 3, 6, 7] {
            waitForSelected(app, "pad_\(digit)", true)
        }
        waitForSelected(app, "pad_8", false)
        snap("43-note-mode", appearance: "light")
    }

    /// Waits until the element's selected trait is `selected`; fails the test otherwise.
    @MainActor
    private func waitForSelected(_ app: XCUIApplication, _ identifier: String, _ selected: Bool) {
        let el: XCUIElement = element(app, identifier)
        let predicate = NSPredicate(format: selected ? "selected == true" : "selected == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: UITestSupport.defaultTimeout)
        if result != XCTWaiter.Result.completed {
            XCTFail(identifier + " selected trait is not " + String(selected))
        }
    }

    @MainActor
    func test06_KillerBoard() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance,
                                extraArguments: UITestSupport.fixtureArguments("killer-progress"))
            waitFor(app, "cell_4_4")
            waitFor(app, "pad_9")
            snap("08-killer-board", appearance: appearance)
            if isPad {
                snapLandscape(app, "08-killer-board-landscape", appearance: appearance, waitIdentifier: "cell_4_4")
            }
            app.terminate()
        }
    }

    /// Level 3 with no seeded progress: its first clear is a time record (APP-8, KT Q3), so the victory screen shows
    /// the trophy and the `completion_time` label says 「新纪录」. Then the share page of that game: `41-share-card`
    /// (iPad, light: also `41-share-card-landscape`).
    @MainActor
    func test07_Completion() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance,
                                extraArguments: UITestSupport.fixtureArguments("classic-almost"))
            // Polish P1 (A1): every digit but 9 is used up; a used-up key is dimmed and disabled.
            XCTAssertTrue(waitFor(app, "pad_9").isEnabled, "pad_9 has one digit left")
            XCTAssertFalse(waitFor(app, "pad_1").isEnabled, "pad_1 is used up")
            checkDimmed(app, "pad_1", against: "pad_9", appearance + " used-up pad_1")
            completeFixture(app, cell: "cell_9_1", digit: "pad_9")
            waitFor(app, "completion_next")
            waitForLabel(app, "completion_time", containing: UITestSupport.recordWord)
            // The fixture really is a two-star finish (one hint): the snap shows ★★☆, earned first (Y3c).
            XCTAssertEqual(waitFor(app, "completion_stars").label, UITestSupport.twoStarsLabel)
            snap("09-completion", appearance: appearance)
            let landscape: String? = isPad && appearance == "light" ? "41-share-card-landscape" : nil
            snapShareCard(app, "41-share-card", appearance: appearance, landscapeName: landscape)
            // Back to the root: home with the tab bar again.
            tap(app, "completion_back")
            waitForHomeTitle(app)
            app.terminate()
        }
    }

    @MainActor
    func test08_GenerateClassic() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance)
            tap(app, "mode_classic")
            tap(app, "difficulty_expert")
            tap(app, "level_1")
            waitFor(app, "cell_1_1", timeout: 30)
            tap(app, "cell_1_1")
            waitFor(app, "pad_1")
            snap("10-generated-classic-expert", appearance: appearance)
            // Polish P1 (A1): nothing to undo on a new board, so 撤销 is dimmed beside 擦除.
            XCTAssertFalse(waitFor(app, "action_undo").isEnabled, "action_undo is enabled on a new board")
            XCTAssertTrue(waitFor(app, "action_erase").isEnabled, "action_erase is disabled")
            checkDimmed(app, "action_undo", against: "action_erase", appearance + " 撤销 on a new board")
            app.terminate()
        }
    }

    @MainActor
    func test09_GenerateKiller() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance)
            tap(app, "mode_killer")
            tap(app, "difficulty_expert")
            tap(app, "level_1")
            waitFor(app, "cell_1_1", timeout: 60)
            waitFor(app, "pad_1")
            snap("11-generated-killer-expert", appearance: appearance)
            app.terminate()
        }
    }

    // MARK: - v0.2 B6: home continue card, settings, infinite picker

    /// Home with a level save, seeded progress and infinite stats: continue card with the mini board, 无限 tile. Light
    /// also checks where the title and the cards stand on the screen, in all three modes (`checkHomeBalance`).
    @MainActor
    func test10_HomeContinue() throws {
        for appearance in UITestSupport.appearances {
            var args: [String] = UITestSupport.progressArguments
            args.append(contentsOf: UITestSupport.saveArguments)
            args.append(contentsOf: UITestSupport.infiniteArguments)
            let app = launchApp(appearance: appearance, extraArguments: args)
            waitFor(app, "home_resume")
            waitFor(app, "home_infinite")
            waitFor(app, "difficulty_custom")
            snap("12-home-continue", appearance: appearance)
            if isPad {
                snapLandscape(app, "12-home-continue-landscape", appearance: appearance, waitIdentifier: "home_resume")
            }
            if appearance == "light" {
                checkHomeBalance(app, hero: "home_resume")
            }
            app.terminate()
        }
    }

    /// The tabs through real tab-bar taps: 「更多」 (settings rows, 自动提示 on by default since APP-18, version), 「记录」 (empty state), 「教学」
    /// (the lesson list since teach E4b: first and last row), back to 「游戏」. iPhone: the titles of the four tabs are
    /// level (`checkRootTitles`), each list starts a little below its title, and the lesson list scrolls under its title
    /// without showing behind it (`24-learn-scrolled`).
    @MainActor
    func test11_Settings() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance)
            var titles: [RootTitle] = []
            tapTab(app, identifier: "tab_more", title: UITestSupport.tabMoreTitle)
            waitFor(app, "settings_errors")
            waitForSwitchOn(app, "settings_idle_hint", timeout: 5)
            waitFor(app, "settings_timer")
            // The row's frame starts at the card's top edge, or at its switch, 12 pt lower.
            if let title = readListTitle(app, "more_title", name: UITestSupport.tabMoreTitle, first: "settings_errors",
                                         starts: 15...30, appearance) {
                titles.append(title)
            }
            revealSettingsLinks(app)
            snap("13-more", appearance: appearance)
            tapTab(app, identifier: "tab_history", title: UITestSupport.tabHistoryTitle)
            waitFor(app, "history_empty")
            if let title = readListTitle(app, "history_title", name: UITestSupport.tabHistoryTitle, first: "stats_strip",
                                         starts: 15...17, appearance) {
                titles.append(title)
            }
            snap("18-history-empty", appearance: appearance)
            tapTab(app, identifier: "tab_learn", title: UITestSupport.tabLearnTitle)
            waitFor(app, "learn_lesson_xwing")
            // The first row stands below its section header (40 pt).
            let learn: RootTitle? = readListTitle(app, "learn_title", name: UITestSupport.tabLearnTitle,
                                                  first: "learn_lesson_rules", starts: 48...64, appearance)
            snap("24-learn", appearance: appearance)
            if let title = learn {
                titles.append(title)
                listDrag(app, from: 0.7, to: 0.4)
                checkNothingShowsBehindTheTitle(app, "learn_title", rest: title)
                snap("24-learn-scrolled", appearance: appearance)
            }
            tapTab(app, identifier: "tab_play", title: UITestSupport.tabPlayTitle)
            waitForHomeTitle(app)
            if !isPad, let home = readRootTitle(app, UITestSupport.homeTitleIdentifier, name: UITestSupport.homeTitle,
                                                above: waitFor(app, "home_start").frame.minY,
                                                UITestSupport.deviceSlug + " " + appearance + " home_title") {
                checkRootTitles(titles, levelWith: home)
            }
            app.terminate()
        }
    }

    /// The infinite picker of classic mode; 简单 starts the stream's next puzzle (classic easy index 13).
    @MainActor
    func test12_InfinitePicker() throws {
        for appearance in UITestSupport.appearances {
            var args: [String] = UITestSupport.progressArguments
            args.append(contentsOf: UITestSupport.infiniteArguments)
            let app = launchApp(appearance: appearance, extraArguments: args)
            tap(app, "home_infinite")
            waitFor(app, "infinite_easy")
            waitFor(app, "infinite_custom")
            snap("14-infinite", appearance: appearance)
            tap(app, "infinite_easy")
            waitFor(app, "cell_1_1", timeout: 30)
            waitFor(app, "pad_1")
            snap("15-infinite-board", appearance: appearance)
            app.terminate()
        }
    }

    // MARK: - v0.2 B4: error-hints off, infinite completion

    /// 错误提示 off: the wrong 5 at r5c2 of the `classic-progress` fixture is not red. Light also checks the restart
    /// confirmation (APP-14) after `16-errors-off`, in the same launch.
    @MainActor
    func test13_ErrorsOff() throws {
        for appearance in UITestSupport.appearances {
            var args: [String] = UITestSupport.fixtureArguments("classic-progress")
            args.append(contentsOf: UITestSupport.errorsOffArguments)
            let app = launchApp(appearance: appearance, extraArguments: args)
            waitFor(app, "cell_5_2")
            waitFor(app, "pad_9")
            snap("16-errors-off", appearance: appearance)
            if appearance == "light" {
                checkRestartConfirmation(app)
            }
            app.terminate()
        }
    }

    /// APP-14 (KT): ⋯ → 「重新开始」 asks first. The open dialog is `light-40-restart-confirm` (iPad: the popover at ⋯).
    /// 「取消」 keeps the game (r5c2 still holds its 5), then the dialog is opened again. iPad: 「取消」 is required (the
    /// app shows it as a plain button in the popover, review fixes). iPhone: done when the dialog shows a 「取消」
    /// button; a popover-style dialog without one skips that step, never fails. Every device: 「重新开始」 in the
    /// dialog clears the board (r5c2 empty). The fixture game never saves, so nothing else changes.
    @MainActor
    private func checkRestartConfirmation(_ app: XCUIApplication) {
        let filled: String = element(app, "cell_5_2").label
        XCTAssertFalse(filled.contains(UITestSupport.cellEmptyWord), "r5c2 should hold the fixture's 5: '" + filled + "'")
        var confirm: XCUIElement = openRestartDialog(app)
        snap("40-restart-confirm", appearance: "light")
        let cancel: XCUIElement?
        if isPad {
            cancel = dialogButton(app, identifier: "game_restart_cancel", label: UITestSupport.cancelTitle)
        } else {
            cancel = optionalDialogButton(app, identifier: "game_restart_cancel", label: UITestSupport.cancelTitle)
        }
        if let cancel = cancel {
            cancel.tap()
            waitUntilGone(dialogText(app, UITestSupport.restartConfirmTitle), "the restart dialog after 取消")
            let kept: String = element(app, "cell_5_2").label
            XCTAssertFalse(kept.contains(UITestSupport.cellEmptyWord), "取消 changed r5c2: '" + kept + "'")
            confirm = openRestartDialog(app)
        }
        confirm.tap()
        waitUntilGone(dialogText(app, UITestSupport.restartConfirmTitle), "the restart dialog after 重新开始")
        waitForLabel(app, "cell_5_2", containing: UITestSupport.cellEmptyWord)
    }

    /// ⋯ → 「重新开始」, then waits (15 s each) for the dialog's title 「重新开始这一局？」 and its message, so the menu
    /// is gone and the dialog is up; returns the dialog's hittable 「重新开始」 (`dialogButton`), not the menu item.
    @MainActor
    private func openRestartDialog(_ app: XCUIApplication) -> XCUIElement {
        openMenuItem(app, identifier: "game_restart", label: UITestSupport.restartTitle)
        let title: XCUIElement = dialogText(app, UITestSupport.restartConfirmTitle)
        XCTAssertTrue(title.waitForExistence(timeout: UITestSupport.defaultTimeout),
                      "The restart dialog's title '" + UITestSupport.restartConfirmTitle + "' did not appear")
        let message: XCUIElement = dialogText(app, UITestSupport.restartConfirmMessage)
        XCTAssertTrue(message.waitForExistence(timeout: UITestSupport.defaultTimeout),
                      "The restart dialog's message did not appear")
        return dialogButton(app, identifier: "game_restart_confirm", label: UITestSupport.restartTitle)
    }

    /// Any element whose label contains `text` (a dialog's title or message; its element type may differ between
    /// an action sheet and a popover).
    @MainActor
    private func dialogText(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// A dialog button that may be absent (the cancel button of a popover-style dialog): by identifier, else by
    /// title, about 2 s each, nil if neither exists. Never fails the test.
    @MainActor
    private func optionalDialogButton(_ app: XCUIApplication, identifier: String, label: String) -> XCUIElement? {
        let byIdentifier: XCUIElement = element(app, identifier)
        if byIdentifier.waitForExistence(timeout: 2) && byIdentifier.isHittable {
            return byIdentifier
        }
        let byLabel: XCUIElement = buttonLabelled(app, label)
        if byLabel.waitForExistence(timeout: 2) && byLabel.isHittable {
            return byLabel
        }
        return nil
    }

    /// A hittable button of the presented confirmation dialog (call once its title is up): by identifier (5 s;
    /// SwiftUI may not hand it to the system sheet), else the button titled `label` inside an action sheet or a
    /// popover (3 s), else any hittable button with that title other than the ⋯ menu items (15 s; the closing menu
    /// lists 「重新开始」 too). Fails the test if none becomes hittable.
    @MainActor
    private func dialogButton(_ app: XCUIApplication, identifier: String, label: String) -> XCUIElement {
        let byIdentifier: XCUIElement = element(app, identifier)
        if waitUntilHittable(byIdentifier, timeout: 5) {
            return byIdentifier
        }
        let containers: NSPredicate = NSPredicate(format: "elementType == %lu OR elementType == %lu",
                                                  XCUIElement.ElementType.sheet.rawValue,
                                                  XCUIElement.ElementType.popover.rawValue)
        let inDialog: XCUIElement = app.descendants(matching: .any).matching(containers)
            .buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        if waitUntilHittable(inDialog, timeout: 3) {
            return inDialog
        }
        let notMenu: NSPredicate = NSPredicate(format: "label == %@ AND identifier != %@ AND identifier != %@",
                                               label, "game_restart", "game_skip")
        let other: XCUIElement = app.buttons.matching(notMenu).firstMatch
        let found: Bool = waitUntilHittable(other, timeout: UITestSupport.defaultTimeout)
        XCTAssertTrue(found, "Dialog button '\(identifier)' / '\(label)' did not become hittable")
        return other
    }

    /// True once `el` exists and is hittable within `timeout` (bounded, event-driven): existence first, so
    /// hittability is only read on an element that exists.
    @MainActor
    private func waitUntilHittable(_ el: XCUIElement, timeout: TimeInterval) -> Bool {
        let start: Date = Date()
        guard el.waitForExistence(timeout: timeout) else { return false }
        if el.isHittable { return true }
        let remaining: TimeInterval = max(0.5, timeout - Date().timeIntervalSince(start))
        let predicate = NSPredicate(format: "hittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        return XCTWaiter().wait(for: [expectation], timeout: remaining) == XCTWaiter.Result.completed
    }

    /// Waits (bounded, event-driven) until `el` no longer exists; fails the test otherwise.
    @MainActor
    private func waitUntilGone(_ el: XCUIElement, _ what: String) {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: UITestSupport.defaultTimeout)
        XCTAssertEqual(result, XCTWaiter.Result.completed, what + " is still shown")
    }

    /// Finishing infinite puzzle 13 shows the streak chip (not a time record); 下一题 replaces the game with a generated puzzle.
    @MainActor
    func test14_InfiniteCompletion() throws {
        for appearance in UITestSupport.appearances {
            var args: [String] = UITestSupport.fixtureArguments("infinite-almost")
            args.append(contentsOf: UITestSupport.infiniteArguments)
            let app = launchApp(appearance: appearance, extraArguments: args)
            completeFixture(app, cell: "cell_9_1", digit: "pad_9")
            waitFor(app, "completion_streak")
            // The seeded classic 简单 bucket has a best of 141 s; 754 s does not beat it: no record (APP-8).
            let time: String = waitFor(app, "completion_time").label
            XCTAssertFalse(time.contains(UITestSupport.recordWord),
                           "infinite 754 s counted as a record: '" + time + "'")
            snap("17-infinite-completion", appearance: appearance)
            tap(app, "completion_next")
            // The fixture board also has cell_1_1: first make sure the sheet (and the finished game) is gone.
            waitForDisappearance(app, "completion_title")
            waitFor(app, "cell_1_1", timeout: 30)
            app.terminate()
        }
    }

    // MARK: - Tab T4: 「记录」

    /// Light: finishing the `classic-almost` fixture with `-uitest-record` writes a real record (754 s = 12:34), which
    /// becomes `history_row_0` above the 8 seeded ones (rows 0...8), under the stats strip; `19-history` is taken
    /// unscrolled (iPad also in landscape), then the list end is checked (`checkHistoryEnd`, iPhone `19-history-end`),
    /// where rows and headers lie under the bar row but do not show behind the title.
    /// Dark: one short launch straight into the seeded list (no completion). One launch per appearance.
    @MainActor
    func test15_History() throws {
        var args: [String] = UITestSupport.fixtureArguments("classic-almost")
        args.append(contentsOf: UITestSupport.recordArguments)
        args.append(contentsOf: UITestSupport.historyArguments)
        args.append(contentsOf: UITestSupport.infiniteArguments)
        let app = launchApp(appearance: "light", extraArguments: args)
        completeFixture(app, cell: "cell_9_1", digit: "pad_9")
        tap(app, "completion_back")
        waitForHomeTitle(app)
        tapTab(app, identifier: "tab_history", title: UITestSupport.tabHistoryTitle)
        waitFor(app, "history_row_0")
        let predicate = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "history_row_0", "12:34")
        let newest: XCUIElement = app.descendants(matching: .any).matching(predicate).firstMatch
        if !newest.waitForExistence(timeout: 5) {
            let shown: String = element(app, "history_row_0").label
            XCTFail("history_row_0 label lacks 12:34: '" + shown + "'")
        }
        let title: RootTitle? = readListTitle(app, "history_title", name: UITestSupport.tabHistoryTitle,
                                              first: "stats_strip", starts: 15...17, "light")
        snap("19-history", appearance: "light")
        if isPad {
            snapLandscape(app, "19-history-landscape", appearance: "light", waitIdentifier: "history_row_0")
        }
        checkHistoryEnd(app)
        if let rest = title {
            checkNothingShowsBehindTheTitle(app, "history_title", rest: rest)
        }
        app.terminate()

        var darkArgs: [String] = UITestSupport.historyArguments
        darkArgs.append(contentsOf: ["-uitest-tab", "history"])
        let dark = launchApp(appearance: "dark", extraArguments: darkArgs)
        waitFor(dark, "history_row_0")
        snap("19-history", appearance: "dark")
        dark.terminate()
    }

    /// The ninth row (8 seeded + 1 written) at the end of the 「记录」 list. The List is lazy, so it may not exist
    /// before scrolling. iPhone: at most 4 swipes until it lies fully above the floating tab bar (the List must keep
    /// the bar's bottom inset at the end of its content), then snap `19-history-end`. iPad (bar at the top): it
    /// must be hittable.
    @MainActor
    private func checkHistoryEnd(_ app: XCUIApplication) {
        let row: XCUIElement = element(app, "history_row_8")
        if isPad {
            for _ in 0..<4 {
                if row.exists && row.isHittable {
                    break
                }
                app.swipeUp()
            }
            XCTAssertTrue(row.waitForExistence(timeout: 5), "history_row_8 does not exist")
            XCTAssertTrue(row.isHittable, "history_row_8 is not hittable")
            return
        }
        for _ in 0..<4 {
            if row.exists && row.frame.maxY <= tabBarTop(app) + 1 {
                break
            }
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "history_row_8 does not exist")
        let barTop: CGFloat = tabBarTop(app)
        let rowFrame: CGRect = row.frame
        XCTAssertTrue(rowFrame.maxY <= barTop + 1,
                      "history_row_8 ends at y \(rowFrame.maxY), under the tab bar (top y \(barTop))")
        XCTAssertTrue(row.isHittable, "history_row_8 is not hittable")
        snap("19-history-end", appearance: "light")
    }

    // MARK: - Teach E3: explain mode

    /// Explain mode (PLAN-teach §6.2; APP-19, PLAN-explain-flow-v2 §5.3), four launches.
    /// Light, `classic-progress`: a real tap on 提示 opens the mistake card (the wrong 5 at r5c2, no counter); ▶ goes to
    /// chapter 1, r2c2 = 7, one card (唯余, no counter); snap `22-explain` (iPad also `22-explain-landscape`); ◀ back to
    /// the mistake card and ▶ again; ✓ fills the digit and opens the next chapter; ✕ brings back the number pad; a
    /// second 提示 starts over on the mistake card.
    /// Dark, `-uitest-explain hiddenSingle`: the fixture's current board has no hidden single, so the app opens the
    /// explanation from the givens on the first card with one (排除); snap only.
    /// `killer-progress`, light and dark, a real tap on 提示: the answer card 「第 4 行第 7 列应填 5，来看为什么」
    /// (title 下一个数, no counter, ◀ off, ✓ on) → snap `36-explain-goal`; ▶ to step 1 of 2, the 24-cage
    /// (「24 − 19 = 5」) → snap `23-explain-killer`; ▶ to step 2 of 2 (唯余). Light only: ⏭ leaves the digit; ✕ and 提示
    /// again open the same answer card (start over); ✓ fills r4c7 with 5.
    @MainActor
    func test16_Explain() throws {
        let app = launchApp(appearance: "light", extraArguments: UITestSupport.fixtureArguments("classic-progress"))
        tap(app, "action_hint")
        waitFor(app, "explain_panel")
        // The sentence appears once the explanation is there (no counter on the mistake card).
        waitFor(app, "explain_text", timeout: 30)
        let mistake: String = element(app, "explain_text").label
        XCTAssertTrue(mistake.contains(UITestSupport.explainMistakeCell),
                      "mistake card does not name r5c2: '" + mistake + "'")
        XCTAssertFalse(element(app, "explain_counter").exists, "the mistake card shows a counter")
        tap(app, "explain_next")
        waitForLabel(app, "explain_text", containing: UITestSupport.explainClassicCell)
        waitForLabel(app, "explain_title", containing: UITestSupport.explainNakedTitle)
        XCTAssertFalse(element(app, "explain_counter").exists, "a one-step digit shows a counter")
        let first: String = element(app, "explain_text").label
        waitFor(app, "explain_board")
        snap("22-explain", appearance: "light")
        if isPad {
            snapLandscape(app, "22-explain-landscape", appearance: "light", waitIdentifier: "explain_panel")
        }
        tap(app, "explain_prev")
        waitForLabel(app, "explain_text", containing: UITestSupport.explainMistakeCell)
        tap(app, "explain_next")
        waitForLabel(app, "explain_text", containing: UITestSupport.explainClassicCell)
        XCTAssertEqual(element(app, "explain_text").label, first, "explain_next did not return to chapter 1")
        tap(app, "explain_apply")
        waitForLabelGone(app, "explain_text", containing: UITestSupport.explainClassicCellLead)
        tap(app, "explain_close")
        waitForDisappearance(app, "explain_panel")
        waitFor(app, "pad_1")
        tap(app, "action_hint")
        waitFor(app, "explain_text", timeout: 30)
        waitForLabel(app, "explain_text", containing: UITestSupport.explainMistakeCell)
        tap(app, "explain_close")
        waitForDisappearance(app, "explain_panel")
        app.terminate()

        var darkArgs: [String] = UITestSupport.fixtureArguments("classic-progress")
        darkArgs.append(contentsOf: UITestSupport.explainArguments("hiddenSingle"))
        let dark = launchApp(appearance: "dark", extraArguments: darkArgs)
        waitFor(dark, "explain_text", timeout: 30)
        waitForLabel(dark, "explain_title", containing: UITestSupport.explainHiddenTitle)
        waitFor(dark, "explain_board")
        snap("22-explain", appearance: "dark")
        dark.terminate()

        for appearance in UITestSupport.appearances {
            let killer = launchApp(appearance: appearance,
                                   extraArguments: UITestSupport.fixtureArguments("killer-progress"))
            tap(killer, "action_hint")
            waitFor(killer, "explain_panel")
            waitFor(killer, "explain_text", timeout: 60)
            waitForLabel(killer, "explain_text", containing: UITestSupport.explainKillerGoal)
            waitForLabel(killer, "explain_title", containing: UITestSupport.explainNextDigitTitle)
            XCTAssertFalse(element(killer, "explain_counter").exists, "the answer card shows a counter")
            XCTAssertFalse(element(killer, "explain_prev").isEnabled, "◀ is enabled on the first card")
            XCTAssertTrue(element(killer, "explain_apply").isEnabled, "✓ is disabled on the answer card")
            waitFor(killer, "explain_board")
            snap("36-explain-goal", appearance: appearance)
            tap(killer, "explain_next")
            waitForLabel(killer, "explain_counter", containing: UITestSupport.explainFirstStep)
            waitForLabel(killer, "explain_counter", containing: UITestSupport.explainKillerTotal)
            waitForLabel(killer, "explain_text", containing: UITestSupport.explainKillerSentence)
            waitFor(killer, "explain_board")
            snap("23-explain-killer", appearance: appearance)
            tap(killer, "explain_next")
            waitForLabel(killer, "explain_counter", containing: UITestSupport.explainSecondStep)
            waitForLabel(killer, "explain_title", containing: UITestSupport.explainNakedTitle)
            if appearance == "light" {
                tap(killer, "explain_next_digit")
                // ⏭ lands on chapter 2's answer card (r8c4 = 8), so a no-op ⏭ fails here (APP-19 re-review R2).
                waitForLabel(killer, "explain_text", containing: UITestSupport.explainKillerSecondGoal)
                waitForLabel(killer, "explain_title", containing: UITestSupport.explainNextDigitTitle)
                XCTAssertFalse(element(killer, "explain_counter").exists, "chapter 2's answer card shows a counter")
                waitForLabelGone(killer, "explain_text", containing: UITestSupport.explainKillerGoal)
                tap(killer, "explain_close")
                waitForDisappearance(killer, "explain_panel")
                tap(killer, "action_hint")
                waitFor(killer, "explain_text", timeout: 60)
                waitForLabel(killer, "explain_text", containing: UITestSupport.explainKillerGoal)
                tap(killer, "explain_apply")
                waitForLabelGone(killer, "explain_text", containing: UITestSupport.explainKillerGoal)
                tap(killer, "explain_close")
                waitForDisappearance(killer, "explain_panel")
                waitForLabel(killer, "cell_4_7", containing: UITestSupport.explainKillerFilledCell)
            }
            killer.terminate()
        }
    }

    // MARK: - Teach E4b: lessons and the lesson sheet

    /// Lessons (PLAN-e4 §13.2, PLAN-e4b-fix §4.2), four launches: `25`, `26`, `27` in light and dark.
    /// 1. Light, `-uitest-tab learn`: every row names its card count; 最后一个数 opens on card 1 with the engine caption
    ///    (snap `25-lesson`, iPad also `25-lesson-landscape`); a tap on the figure changes its stage (frozen path); ▶
    ///    twice to the demo card, whose ‹ › step the trace and come back; ▶ is disabled on the last card; snap
    ///    `26-lesson-demo`.
    /// 2. Dark, `-uitest-tab learn`: the same lesson, snaps only (`25-lesson` on card 1, `26-lesson-demo` on card 3).
    /// 3. Light, `classic-progress` + `-uitest-explain hiddenSingle` (frozen clock): 「教学 ›」 opens 最后一个数 on card 2
    ///    as a sheet (snap `27-lesson-sheet`); ✕ closes it (snap `27-lesson-sheet-closed`: the game screen and its clock).
    /// 4. Dark, the same + `-uitest-clock run`: the clock really runs; 「教学 ›」 opens the sheet on card 2 (snap
    ///    `27-lesson-sheet`). Exact check through the hidden clock probes (PLAN-e4b-fix §2.4): inside the sheet the
    ///    clock is paused with elapsed == base == B, and the sheet probe stays byte-identical over 3 s and over a trip
    ///    to the home screen and back; after ✕ the clock runs again from exactly B (snap `27-lesson-sheet-closed`, about
    ///    1-2 s past B), the explain step is unchanged, and the clock advances. The coarse wall-time check of the
    ///    `game_timer` label stays as a second check.
    @MainActor
    func test17_Learn() throws {
        let app = launchApp(appearance: "light", extraArguments: UITestSupport.learnArguments)
        // Top to bottom (teach E5: the 数学 rows lie below the fold; the List is lazy, so scroll to each).
        XCTAssertEqual(UITestSupport.lessonOrder.count, UITestSupport.lessonCardCounts.count, "lessonOrder")
        for lesson in UITestSupport.lessonOrder {
            guard let count = UITestSupport.lessonCardCounts[lesson] else {
                XCTFail("no card count for " + lesson)
                continue
            }
            revealListRow(app, "learn_lesson_" + lesson)
            waitForLabel(app, "learn_lesson_" + lesson, containing: UITestSupport.cardCountText(count))
        }
        scrollListToTop(app)
        tap(app, "learn_lesson_singles")
        waitFor(app, "lesson_card")
        waitFor(app, "lesson_caption")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        snap("25-lesson", appearance: "light")
        // Polish P1 (A1): on the first card ◀ is disabled and dimmed beside ▶.
        XCTAssertFalse(waitFor(app, "lesson_prev").isEnabled, "lesson_prev is enabled on the first card")
        checkDimmed(app, "lesson_prev", against: "lesson_next", "light lesson ◀ on the first card")
        // Polish P10 (A12): ◀ ▶ stand at one height on every card, short text or long (and after a rotation).
        let forward: CGRect = waitFor(app, "lesson_next").frame
        let back: CGRect = waitFor(app, "lesson_prev").frame
        if isPad {
            snapLandscape(app, "25-lesson-landscape", appearance: "light", waitIdentifier: "lesson_card")
        }
        let figure: XCUIElement = waitFor(app, "lesson_figure")
        let stage: String = (figure.value as? String) ?? ""
        figure.tap()
        waitForValue(app, "lesson_figure", differentFrom: stage)
        tap(app, "lesson_next")
        checkLessonKeys(app, forward: forward, back: back, UITestSupport.lessonSecondCard)
        tap(app, "lesson_next")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonThirdCard)
        checkLessonKeys(app, forward: forward, back: back, UITestSupport.lessonThirdCard)
        let demo: String = waitFor(app, "lesson_demo_counter").label
        tap(app, "lesson_demo_next")
        XCTAssertNotEqual(element(app, "lesson_demo_counter").label, demo, "lesson_demo_next did not step the demo")
        tap(app, "lesson_demo_prev")
        XCTAssertEqual(element(app, "lesson_demo_counter").label, demo, "lesson_demo_prev did not step back")
        snap("26-lesson-demo", appearance: "light")
        // E4c: the demo is no longer the last card; the practice card (4) is.
        tap(app, "lesson_next")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFourthCard)
        checkLessonKeys(app, forward: forward, back: back, UITestSupport.lessonFourthCard)
        XCTAssertFalse(element(app, "lesson_next").isEnabled, "lesson_next is enabled on the last card")
        app.terminate()

        let darkLearn = launchApp(appearance: "dark", extraArguments: UITestSupport.learnArguments)
        tap(darkLearn, "learn_lesson_singles")
        waitFor(darkLearn, "lesson_card")
        waitFor(darkLearn, "lesson_caption")
        waitForLabel(darkLearn, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        snap("25-lesson", appearance: "dark")
        XCTAssertFalse(waitFor(darkLearn, "lesson_prev").isEnabled, "lesson_prev is enabled on the first card")
        checkDimmed(darkLearn, "lesson_prev", against: "lesson_next", "dark lesson ◀ on the first card")
        tap(darkLearn, "lesson_next")
        tap(darkLearn, "lesson_next")
        waitForLabel(darkLearn, "lesson_counter", containing: UITestSupport.lessonThirdCard)
        waitFor(darkLearn, "lesson_demo_counter")
        snap("26-lesson-demo", appearance: "dark")
        darkLearn.terminate()

        var lightArgs: [String] = UITestSupport.fixtureArguments("classic-progress")
        lightArgs.append(contentsOf: UITestSupport.explainArguments("hiddenSingle"))
        let light = launchApp(appearance: "light", extraArguments: lightArgs)
        waitFor(light, "explain_text", timeout: 30)
        waitForLabel(light, "explain_title", containing: UITestSupport.explainHiddenTitle)
        tap(light, "explain_lesson")
        waitFor(light, "lesson_card")
        waitForLabel(light, "lesson_counter", containing: UITestSupport.lessonSecondCard)
        snap("27-lesson-sheet", appearance: "light")
        tap(light, "lesson_close")
        waitForDisappearance(light, "lesson_card")
        waitFor(light, "game_timer")
        snap("27-lesson-sheet-closed", appearance: "light")
        light.terminate()

        var args: [String] = UITestSupport.fixtureArguments("classic-progress")
        args.append(contentsOf: UITestSupport.explainArguments("hiddenSingle"))
        args.append(contentsOf: UITestSupport.clockRunArguments)
        let dark = launchApp(appearance: "dark", extraArguments: args)
        waitFor(dark, "explain_text", timeout: 30)
        waitForLabel(dark, "explain_title", containing: UITestSupport.explainHiddenTitle)
        let step: String = element(dark, "explain_text").label
        let before: Int = timerSeconds(dark)
        pauseFor(2)
        let start: Int = timerSeconds(dark)
        let sheetWall0: Date = Date()
        XCTAssertGreaterThanOrEqual(start - before, 1, "the fixture clock does not run with -uitest-clock run")
        let running0: String = probe(dark, UITestSupport.clockProbeIdentifier, prefix: UITestSupport.probeRunning)
        let elapsed0: Int = probeValue(running0, "elapsed")
        tap(dark, "explain_lesson")
        waitFor(dark, "lesson_card")
        waitForLabel(dark, "lesson_counter", containing: UITestSupport.lessonSecondCard)
        let paused1: String = probe(dark, UITestSupport.clockProbeSheetIdentifier, prefix: UITestSupport.probePaused)
        let pausedBase: Int = probeValue(paused1, "base")
        XCTAssertEqual(probeValue(paused1, "elapsed"), pausedBase,
                       "the paused clock's elapsed differs from its base: '" + paused1 + "'")
        XCTAssertGreaterThanOrEqual(pausedBase, elapsed0,
                                    "the paused base is below the running time read before: '" + paused1
                                        + "' after '" + running0 + "'")
        snap("27-lesson-sheet", appearance: "dark")
        pauseFor(3)
        let paused2: String = probe(dark, UITestSupport.clockProbeSheetIdentifier, prefix: UITestSupport.probePaused)
        XCTAssertEqual(paused2, paused1, "the clock moved while the lesson sheet was open")
        XCUIDevice.shared.press(.home)
        pauseFor(2)
        dark.activate()
        waitFor(dark, "lesson_card")
        let paused3: String = probe(dark, UITestSupport.clockProbeSheetIdentifier, prefix: UITestSupport.probePaused)
        XCTAssertEqual(paused3, paused1, "the clock moved during the home screen trip with the lesson sheet open")
        pauseFor(1)
        tap(dark, "lesson_close")
        waitForDisappearance(dark, "lesson_card")
        let running1: String = probe(dark, UITestSupport.clockProbeIdentifier, prefix: UITestSupport.probeRunning)
        XCTAssertEqual(probeValue(running1, "base"), pausedBase,
                       "the clock did not resume from the paused value: '" + running1 + "' after '" + paused1 + "'")
        snap("27-lesson-sheet-closed", appearance: "dark")
        let resumed: Int = timerSeconds(dark)
        let wallSeconds: Int = Int(Date().timeIntervalSince(sheetWall0))
        XCTAssertLessThanOrEqual(resumed - start, wallSeconds - 4,
                                 "the clock ran while the lesson sheet was open (clock +\(resumed - start) s, wall \(wallSeconds) s)")
        XCTAssertEqual(element(dark, "explain_text").label, step, "the explain card changed")
        pauseFor(3)
        let running2: String = probe(dark, UITestSupport.clockProbeIdentifier, prefix: UITestSupport.probeRunning)
        XCTAssertGreaterThanOrEqual(probeValue(running2, "elapsed"), pausedBase + 2000,
                                    "the clock probe did not advance after the sheet closed: '" + running2 + "'")
        let later: Int = timerSeconds(dark)
        XCTAssertGreaterThanOrEqual(later - resumed, 2, "the clock did not run again after the sheet closed")
        dark.terminate()
    }

    // MARK: - Teach E4c: drawn figures, mini board, practice board

    /// Drawn figures and tappable boards (teach E4c, PLAN-e4 §9, §13.2; KT 2026-12-03 A-D). Two launches.
    /// 1. Light, `-uitest-tab learn -uitest-motion 1` (time path): 数独是什么 card 1 plays to its final key frame
    ///    (value "2/2 #1": the UI-test probe counts finished plays); a tap must start a new play that runs to the end
    ///    ("2/2 #2"). ▶ ×4 → card 5, the mini board: r1c1 = 2 → status 「同一行有两个 2。」, snap
    ///    `29-lesson-exercise`; 1 → no conflict and r1c1 holds 1; 「重来」 → r1c1 empty, start text; ▶ disabled.
    /// 2. Dark, `-uitest-tab learn` (frozen): X翼 card 2, final frame (rectangle, diagonals, strikes), snap
    ///    `30-lesson-figure`; ▶ ×2 → card 4, the practice board: start text; a corner → 「不是这一格。」; each target →
    ///    「对了，还有 …」 then 「找到了。」; 「重来」 → start text; ▶ disabled.
    @MainActor
    func test19_LessonFigures() throws {
        var args: [String] = UITestSupport.learnArguments
        args.append(contentsOf: UITestSupport.motionArguments)
        let app = launchApp(appearance: "light", extraArguments: args)
        tap(app, "learn_lesson_rules")
        waitFor(app, "lesson_card")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        let figure: XCUIElement = waitFor(app, "lesson_figure")
        // The first play reaches the final key frame; the probe counts finished plays ("2/2 #1"). Without
        // -uitest-motion 1 (frozen path) the value has no count and this fails.
        waitForValue(app, "lesson_figure", equalTo: UITestSupport.rulesFigurePlayed(1), timeout: 6)
        figure.tap()
        // A replay must start a NEW play and run it to the final key frame: only a play that ends bumps the count.
        // A tap that does nothing leaves "2/2 #1" and fails here.
        waitForValue(app, "lesson_figure", equalTo: UITestSupport.rulesFigurePlayed(2), timeout: 6)
        for _ in 0..<4 {
            tap(app, "lesson_next")
        }
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFifthCard)
        waitFor(app, "mini_board")
        tap(app, "mini_cell_\(UITestSupport.miniEmptyCell)")
        tap(app, "mini_key_\(UITestSupport.miniConflictDigit)")
        waitForLabel(app, "mini_status", containing: UITestSupport.miniConflictWord)
        // With the motion on the digit lands (polish P11, B12): the shot is of the board at rest.
        pauseFor(0.5)
        snap("29-lesson-exercise", appearance: "light")
        tap(app, "mini_key_\(UITestSupport.miniRightDigit)")
        XCTAssertFalse(element(app, "mini_status").label.contains(UITestSupport.miniConflictWord),
                       "the conflict status stayed after the right digit")
        let miniCell: String = "mini_cell_\(UITestSupport.miniEmptyCell)"
        XCTAssertEqual(element(app, miniCell).label, UITestSupport.miniCellRightLabel,
                       "the right digit is not in the mini cell before 重来")
        tap(app, "mini_reset")
        // The status alone cannot tell (the right digit already shows the start text): the cell must be empty.
        XCTAssertEqual(element(app, miniCell).label, UITestSupport.miniCellEmptyLabel,
                       "mini_reset did not empty the cell")
        XCTAssertEqual(element(app, "mini_status").label, UITestSupport.miniStartText, "mini_reset")
        XCTAssertFalse(element(app, "lesson_next").isEnabled, "lesson_next is enabled on the last card")
        app.terminate()

        let dark = launchApp(appearance: "dark", extraArguments: UITestSupport.learnArguments)
        tap(dark, "learn_lesson_xwing")
        waitFor(dark, "lesson_card")
        tap(dark, "lesson_next")
        waitForLabel(dark, "lesson_counter", containing: UITestSupport.lessonSecondCard)
        waitFor(dark, "lesson_caption")
        snap("30-lesson-figure", appearance: "dark")
        tap(dark, "lesson_next")
        tap(dark, "lesson_next")
        waitForLabel(dark, "lesson_counter", containing: UITestSupport.lessonFourthCard)
        waitFor(dark, "practice_board")
        waitForLabel(dark, "practice_status", containing: UITestSupport.practiceStartText)
        tap(dark, "practice_cell_\(UITestSupport.practiceXWingMiss)")
        waitForLabel(dark, "practice_status", containing: UITestSupport.practiceWrongText)
        let targets: [Int] = UITestSupport.practiceXWingTargets
        for (k, cell) in targets.enumerated() {
            tap(dark, "practice_cell_\(cell)")
            if k < targets.count - 1 {
                waitForLabel(dark, "practice_status",
                             containing: UITestSupport.practicePartialPrefix + String(targets.count - k - 1))
            } else {
                waitForLabel(dark, "practice_status", containing: UITestSupport.practiceDoneText)
            }
        }
        tap(dark, "practice_reset")
        waitForLabel(dark, "practice_status", containing: UITestSupport.practiceStartText)
        XCTAssertEqual(element(dark, "practice_status").label, UITestSupport.practiceStartText, "practice_reset")
        XCTAssertFalse(element(dark, "lesson_next").isEnabled, "lesson_next is enabled on the last card")
        dark.terminate()
    }

    // MARK: - APP-8: victory screen

    /// The victory screen on a beaten best (APP-8, PLAN-app8 §7.2), two launches of `killer-almost` +
    /// `-uitest-progress 1` (killer 简单 level 2, 402 s against a seeded best of 689 s, no hint, no mistake).
    /// 1. Light with `-uitest-motion 1`: the real sequence. The runner reads the `board` frame before the last digit;
    ///    `completion_next` must exist within 6 s (the sequence settles and never traps the player). The UI-test-only
    ///    probe `uitest_victory_probe` (APP-8 review fixes) then must show that intermediate beats were really shown
    ///    before the final frame (no skip; fails if the overlay jumped straight to it), exactly the stages 0…15 with
    ///    skip -1 (a record finish has every beat; review fixes), and that the board under the
    ///    overlay kept its frame (±0.5 pt: the navigation bar stays visible). Then the record and star labels, snap
    ///    `31-completion-killer-record` (the settled final frame: the confetti layer has ended by 3.3 s, the settled
    ///    beat is at 3.3 s), 返回 → home.
    /// 2. Dark, motion off (still final frame at once): the same labels, snap `31-completion-killer-record`.
    /// Both launches then snap the share page of that game: `42-share-card-killer`. The second one opens it once more by a
    /// tap near a corner of 「分享」 (`checkShareCorner`).
    @MainActor
    func test20_VictoryRecordAndMotion() throws {
        var args: [String] = UITestSupport.fixtureArguments("killer-almost")
        args.append(contentsOf: UITestSupport.progressArguments)
        var motionArgs: [String] = args
        motionArgs.append(contentsOf: UITestSupport.motionArguments)
        let app = launchApp(appearance: "light", extraArguments: motionArgs)
        // The board's frame does not depend on the selection: read before the last cell is selected and filled.
        let boardBefore: CGRect = waitFor(app, "board").frame
        completeFixture(app, cell: UITestSupport.killerAlmostCell, digit: UITestSupport.killerAlmostDigit)
        waitFor(app, "completion_next", timeout: 6)
        waitForLabel(app, UITestSupport.victoryProbe, containing: UITestSupport.victoryProbeSettledMarker)
        let probeText: String = element(app, UITestSupport.victoryProbe).label
        let probe: VictoryProbeRecord = try XCTUnwrap(VictoryProbeRecord.parse(probeText),
                                                      "victory probe: '" + probeText + "'")
        XCTAssertNil(probe.motionProblem, "victory motion: '" + probeText + "'")
        // A record finish has every beat: the stages must be exactly 0…15 with no skip (review fixes).
        XCTAssertEqual(probe.stages, Array(0...15), "victory stages: '" + probeText + "'")
        XCTAssertEqual(probe.skippedAtMs, -1, "victory skip: '" + probeText + "'")
        XCTAssertNil(probe.recordPlayProblem, "victory record play: '" + probeText + "'")
        XCTAssertNil(probe.boardProblem(before: boardBefore, slack: UITestSupport.victoryBoardSlack),
                     "victory board: '" + probeText + "'")
        checkVictoryRecord(app)
        snap("31-completion-killer-record", appearance: "light")
        // The share page of a killer record (cages, trophy); taken after the probe checks above.
        snapShareCard(app, "42-share-card-killer", appearance: "light")
        tap(app, "completion_back")
        waitForHomeTitle(app)
        app.terminate()

        let dark = launchApp(appearance: "dark", extraArguments: args)
        completeFixture(dark, cell: UITestSupport.killerAlmostCell, digit: UITestSupport.killerAlmostDigit)
        waitFor(dark, "completion_next")
        checkVictoryRecord(dark)
        snap("31-completion-killer-record", appearance: "dark")
        snapShareCard(dark, "42-share-card-killer", appearance: "dark")
        checkShareCorner(dark)
        dark.terminate()
    }

    /// A record with three stars: 「新纪录」 in the time label, 「3 颗星中的 3 颗」 on the star row.
    @MainActor
    private func checkVictoryRecord(_ app: XCUIApplication) {
        waitForLabel(app, "completion_time", containing: UITestSupport.recordWord)
        let stars: String = waitFor(app, "completion_stars").label
        XCTAssertEqual(stars, UITestSupport.threeStarsLabel, "completion_stars")
    }

    // MARK: - Teach E5: the 数学 group

    /// The 数学 group (teach E5, COPY-E5-E6-FINAL §3.1), one light launch with `-uitest-tab learn -uitest-motion 1`:
    /// scroll the list to 拉丁方与 36 军官 and open it; card 1 is a drawn figure whose time path plays to its final key
    /// frame ("2/2 #1": the UI-test probe counts finished plays); ▶ → card 2, the 4 x 4 board WITHOUT boxes: r1c1 = 2
    /// → 「同一行有两个 2。」; 1 → the conflict is gone and r1c1 holds 1; 「重来」 → r1c1 empty and the start text; snap
    /// `32-lesson-math` (the exercise card, start state: no box lines); ▶ ×3 → card 5 (the officers' clash) draws and
    /// ▶ is disabled. E5c, same launch: Back to the list, scroll to 换个样子 and open it; card 1 is the 4 x 4 board with
    /// keys: start text → 「换行」 → 「变了样，还是一个数独。」 and r1c1 = 3 → 「镜像」 → r1c2 = 1 → 「重来」 → start text and
    /// r1c1 = 1. No new screenshot.
    @MainActor
    func test21_MathLessons() throws {
        var args: [String] = UITestSupport.learnArguments
        args.append(contentsOf: UITestSupport.motionArguments)
        let app = launchApp(appearance: "light", extraArguments: args)
        let row: String = "learn_lesson_" + UITestSupport.mathLesson
        revealListRow(app, row)
        tap(app, row)
        waitFor(app, "lesson_card")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        waitFor(app, "lesson_figure")
        waitForValue(app, "lesson_figure", equalTo: UITestSupport.drawnFigureFinal + " #1", timeout: 6)
        tap(app, "lesson_next")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonSecondCard)
        waitFor(app, "mini_board")
        waitForLabel(app, "mini_status", containing: UITestSupport.miniStartText)
        let cell: String = "mini_cell_\(UITestSupport.latinEmptyCell)"
        tap(app, cell)
        tap(app, "mini_key_\(UITestSupport.latinConflictDigit)")
        waitForLabel(app, "mini_status", containing: UITestSupport.latinConflictText)
        tap(app, "mini_key_\(UITestSupport.latinRightDigit)")
        XCTAssertFalse(element(app, "mini_status").label.contains(UITestSupport.miniConflictWord),
                       "the conflict status stayed after the right digit")
        XCTAssertEqual(element(app, cell).label, UITestSupport.miniCellRightLabel,
                       "the right digit is not in the mini cell before 重来")
        tap(app, "mini_reset")
        XCTAssertEqual(element(app, cell).label, UITestSupport.miniCellEmptyLabel, "mini_reset did not empty the cell")
        XCTAssertEqual(element(app, "mini_status").label, UITestSupport.miniStartText, "mini_reset")
        // As in test19: the digit has left.
        pauseFor(0.5)
        snap("32-lesson-math", appearance: "light")
        for _ in 0..<3 {
            tap(app, "lesson_next")
        }
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFifthCard)
        waitFor(app, "lesson_figure")
        XCTAssertFalse(element(app, "lesson_next").isEnabled, "lesson_next is enabled on the last card")
        // Teach E5c: 换个样子, the board the keys move.
        tapBack(app)
        let symmetryRow: String = "learn_lesson_" + UITestSupport.symmetryLesson
        revealListRow(app, symmetryRow)
        tap(app, symmetryRow)
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        waitFor(app, "sym_board")
        waitForLabel(app, "sym_status", containing: UITestSupport.symmetryStartText)
        waitForLabel(app, "sym_cell_0", containing: UITestSupport.symmetryStartCell0)
        tap(app, "sym_key_swap_rows")
        waitForLabel(app, "sym_status", containing: UITestSupport.symmetryChangedText)
        waitForLabel(app, "sym_cell_0", containing: UITestSupport.symmetrySwappedCell0)
        tap(app, "sym_key_mirror")
        waitForLabel(app, "sym_cell_1", containing: UITestSupport.symmetryMirroredCell1)
        XCTAssertEqual(element(app, "sym_status").label, UITestSupport.symmetryChangedText, "sym_status after 镜像")
        tap(app, "sym_reset")
        waitForLabel(app, "sym_status", containing: UITestSupport.symmetryStartText)
        XCTAssertEqual(element(app, "sym_cell_0").label, UITestSupport.symmetryStartCell0, "sym_reset")
        app.terminate()
    }

    // MARK: - Teach E5b: the 杀手数独 group

    /// The 杀手数独 group (teach E5b, COPY-E5-E6-FINAL §3.2), one dark launch with `-uitest-tab learn` (frozen figures):
    /// scroll the list to 笼子：凑数 and open it; card 1 is the combination explorer preset 2 cells / 3 (chip 「12」):
    /// 格数 + → 「格数，3 格」 and the sum re-clamped to 6 (「123」); 总和 + → 「总和 7」 (「124」); 总和 − → 「123」 again, where
    /// 总和 − is disabled; ▶ ×2 → card 3, the preset 2 cells / 10: the 4 chips 19, 28, 37, 46 and 「4 组」 (FINAL card 3),
    /// snap `33-lesson-cages`. Same launch: Back, open 为什么总是 45, ▶ ×4 → card 5, the practice board on the killer
    /// fixture's first innie (step 31): start text → r2c5 → 「不是这一格。」 → r2c6 → 「找到了。」 → 「重来」 → start text;
    /// ▶ disabled. Teach E6, same launch: Back, open 两格的 45, ▶ ×2 → card 3 (polish P2: the L-shaped cage's true
    /// outline), snap `56-lesson-cage-shape`; ▶ ×2 → card 5, the practice on the first 45 法则（两格）
    /// step of killer 专家 84 (step 32): r2c7 → 「不是这一格。」 → r2c8 → 「对了，还有 1 格。」 → r3c8 → 「找到了。」, snap
    /// `34-lesson-killer`.
    @MainActor
    func test22_KillerLessons() throws {
        let app = launchApp(appearance: "dark", extraArguments: UITestSupport.learnArguments)
        let cagesRow: String = "learn_lesson_" + UITestSupport.cagesLesson
        revealListRow(app, cagesRow)
        tap(app, cagesRow)
        waitFor(app, "lesson_card")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        waitFor(app, "cage_explorer")
        waitFor(app, UITestSupport.cageStartChip)
        XCTAssertFalse(element(app, "cage_count_minus").isEnabled, "cage_count_minus is enabled at 2 cells")
        tap(app, "cage_count_plus")
        waitForLabel(app, "cage_count", containing: UITestSupport.cageThreeCellLabel)
        waitFor(app, UITestSupport.cageThreeCellChip)
        tap(app, "cage_sum_plus")
        waitForLabel(app, "cage_sum", containing: UITestSupport.cageSumSevenLabel)
        waitFor(app, UITestSupport.cageRaisedChip)
        tap(app, "cage_sum_minus")
        waitFor(app, UITestSupport.cageThreeCellChip)
        XCTAssertFalse(element(app, "cage_sum_minus").isEnabled, "cage_sum_minus is enabled at the bottom of the range")
        tap(app, "lesson_next")
        tap(app, "lesson_next")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonThirdCard)
        for chip in UITestSupport.cageTenChips {
            waitFor(app, chip)
        }
        waitForLabel(app, "cage_total", containing: UITestSupport.cageTenTotal)
        snap("33-lesson-cages", appearance: "dark")
        tapBack(app)
        // 为什么总是 45 sits above 笼子：凑数 and `revealListRow` only scrolls down: back to the top first (review fix).
        scrollListToTop(app)
        let sum45Row: String = "learn_lesson_" + UITestSupport.sum45Lesson
        revealListRow(app, sum45Row)
        tap(app, sum45Row)
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        for _ in 0..<4 {
            tap(app, "lesson_next")
        }
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFifthCard)
        waitFor(app, "practice_board")
        waitForLabel(app, "practice_status", containing: UITestSupport.practiceStartText)
        tap(app, "practice_cell_\(UITestSupport.practiceSum45Miss)")
        waitForLabel(app, "practice_status", containing: UITestSupport.practiceWrongText)
        let targets: [Int] = UITestSupport.practiceSum45Targets
        for (k, cell) in targets.enumerated() {
            tap(app, "practice_cell_\(cell)")
            if k < targets.count - 1 {
                waitForLabel(app, "practice_status",
                             containing: UITestSupport.practicePartialPrefix + String(targets.count - k - 1))
            } else {
                waitForLabel(app, "practice_status", containing: UITestSupport.practiceDoneText)
            }
        }
        tap(app, "practice_reset")
        waitForLabel(app, "practice_status", containing: UITestSupport.practiceStartText)
        XCTAssertEqual(element(app, "practice_status").label, UITestSupport.practiceStartText, "practice_reset")
        XCTAssertFalse(element(app, "lesson_next").isEnabled, "lesson_next is enabled on the last card")
        // Teach E6 (same launch): 两格的 45 → card 5, the practice on the first 45 法则（两格） step of killer 专家 84
        // (r2c7 wrong; r2c8, r3c8 → 「找到了。」) → snap `34-lesson-killer`.
        tapBack(app)
        let pair45Row: String = "learn_lesson_" + UITestSupport.pair45Lesson
        revealListRow(app, pair45Row)
        tap(app, pair45Row)
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        // Polish P2 (A3): card 3 (frozen, its final frame) draws the cage r5c6–r5c9 + r6c8 as its true outline, not
        // as the rectangle r5c6–r6c8 → snap `56-lesson-cage-shape`.
        tap(app, "lesson_next")
        tap(app, "lesson_next")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonThirdCard)
        waitFor(app, "lesson_figure")
        snap("56-lesson-cage-shape", appearance: "dark")
        for _ in 0..<2 {
            tap(app, "lesson_next")
        }
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFifthCard)
        waitFor(app, "practice_board")
        waitForLabel(app, "practice_status", containing: UITestSupport.practiceStartText)
        tap(app, "practice_cell_\(UITestSupport.practicePair45Miss)")
        waitForLabel(app, "practice_status", containing: UITestSupport.practiceWrongText)
        let pairTargets: [Int] = UITestSupport.practicePair45Targets
        for (k, cell) in pairTargets.enumerated() {
            tap(app, "practice_cell_\(cell)")
            if k < pairTargets.count - 1 {
                waitForLabel(app, "practice_status",
                             containing: UITestSupport.practicePartialPrefix + String(pairTargets.count - k - 1))
            } else {
                waitForLabel(app, "practice_status", containing: UITestSupport.practiceDoneText)
            }
        }
        snap("34-lesson-killer", appearance: "dark")
        app.terminate()
    }

    // MARK: - APP-18: the idle hint

    /// The idle hint (APP-18, PLAN-idle-hint §9.2 as amended by PLAN-explain-flow-v2 §7.3), three launches with
    /// `-uitest-idle-hint 3` (the hint after 3 s of quiet instead of 120 s; without the argument it is off in UI tests).
    /// 1. Light, `classic-idle`: the capsule 「试试第 2 行第 2 列」 appears; iPhone: in the board → action row gap; iPad:
    ///    inside the board → `light-35-idle-hint`. iPad: landscape, the capsule beside the board and clear of the keys
    ///    → `light-35-idle-hint-landscape`. A cell tap hides it and it comes back; a tap on it opens 讲解 on card 0, the
    ///    one card of r2c2 (no counter); while 讲解 is open it stays away; ✕ and it comes back.
    /// 2. Dark, `classic-idle`: → `dark-35-idle-hint`.
    /// 3. Light, `classic-progress` + 错误提示 off: the capsule says 「还有错误」; its tap opens the mistake card (r5c2).
    @MainActor
    func test23_IdleHint() throws {
        var args: [String] = UITestSupport.fixtureArguments("classic-idle")
        args.append(contentsOf: UITestSupport.idleHintArguments)
        let app = launchApp(appearance: "light", extraArguments: args)
        waitFor(app, "cell_5_4")
        waitFor(app, "pad_9")
        let banner: XCUIElement = waitFor(app, "idle_hint", timeout: UITestSupport.idleHintTimeout)
        XCTAssertEqual(banner.label, UITestSupport.idleHintTryText)
        let firstSerial: String = idleHintSerial(app)
        waitForIdleHintGeometry(app, landscape: false)
        assertActionKeysHittable(app, landscape: false, "with the capsule in portrait")
        snap("35-idle-hint", appearance: "light")
        if isPad {
            // APP-18 review N3: wait for the expected geometry in each orientation; the same capsule (its serial) of
            // the same game model (its instance id: a replaced model would also show serial 1, re-review 2 N3)
            // survives both rotations.
            let instance: String = gameModelInstance(app)
            XCUIDevice.shared.orientation = .landscapeLeft
            waitForIdleHintGeometry(app, landscape: true)
            assertActionKeysHittable(app, landscape: true, "with the capsule in landscape")
            assertSameIdleHint(app, serial: firstSerial, instance: instance, "the rotation to landscape")
            snap("35-idle-hint-landscape", appearance: "light", landscape: .landscapeLeft)
            XCUIDevice.shared.orientation = .portrait
            waitForIdleHintGeometry(app, landscape: false)
            assertActionKeysHittable(app, landscape: false, "after the rotation back to portrait")
            assertSameIdleHint(app, serial: firstSerial, instance: instance, "the rotation back to portrait")
        }
        tap(app, "cell_1_1")
        waitForNewIdleHint(app, replacing: firstSerial)
        tap(app, "idle_hint")
        waitFor(app, "explain_panel")
        waitFor(app, "explain_text", timeout: 30)
        waitForLabel(app, "explain_text", containing: UITestSupport.explainClassicCell)
        XCTAssertFalse(element(app, "explain_counter").exists, "card 0 of r2c2 shows a counter")
        assertStaysAbsent(app, "idle_hint", seconds: 5)
        tap(app, "explain_close")
        waitForDisappearance(app, "explain_panel")
        waitFor(app, "idle_hint", timeout: UITestSupport.idleHintTimeout)
        app.terminate()

        let dark = launchApp(appearance: "dark", extraArguments: args)
        waitFor(dark, "cell_5_4")
        waitFor(dark, "idle_hint", timeout: UITestSupport.idleHintTimeout)
        snap("35-idle-hint", appearance: "dark")
        dark.terminate()

        var paperArgs: [String] = UITestSupport.fixtureArguments("classic-progress")
        paperArgs.append(contentsOf: UITestSupport.errorsOffArguments)
        paperArgs.append(contentsOf: UITestSupport.idleHintArguments)
        let paper = launchApp(appearance: "light", extraArguments: paperArgs)
        let wrong: XCUIElement = waitFor(paper, "idle_hint", timeout: UITestSupport.idleHintTimeout)
        XCTAssertEqual(wrong.label, UITestSupport.idleHintStillWrong)
        tap(paper, "idle_hint")
        waitFor(paper, "explain_text", timeout: 30)
        waitForLabel(paper, "explain_text", containing: UITestSupport.explainMistakeCell)
        paper.terminate()
    }

    /// Layout note 1 (action-row layering, test only): while the capsule shows, the four action keys, the capsule itself
    /// and a bottom-row board cell are hittable. No taps (a tap is input and restarts the idle countdown). The cell is
    /// r9c5 below the capsule's column, except on iPad portrait, where the capsule sits inside the board over the bottom
    /// row's middle by design (`insideBoard`): there r9c1. Re-read every 0.25 s for at most 2 s (the capsule may still be
    /// settling), then fail with the elements that are not hittable.
    @MainActor
    private func assertActionKeysHittable(_ app: XCUIApplication, landscape: Bool, _ moment: String) {
        let cell: String = (isPad && !landscape) ? "cell_9_1" : "cell_9_5"
        let identifiers: [String] = ["action_undo", "action_erase", "action_notes", "action_hint", "idle_hint", cell]
        let deadline: Date = Date().addingTimeInterval(2)
        var failing: [String] = []
        repeat {
            failing = identifiers.filter { (id: String) -> Bool in
                let el: XCUIElement = element(app, id)
                return !(el.exists && el.isHittable)
            }
            if failing.isEmpty {
                return
            }
            pauseFor(0.25)
        } while Date() < deadline
        for id in failing {
            XCTFail(id + " not hittable " + moment)
        }
    }

    /// Portrait: nil when the capsule, the board and 撤销 have frames and, on iPhone, the capsule lies in the board →
    /// action row gap (between the board's bottom and the action keys' top, 1 pt slack), on iPad inside the board;
    /// else a description.
    @MainActor
    private func idleHintPortraitProblem(_ app: XCUIApplication) -> String? {
        var missing: [String] = []
        let hint: CGRect = unionFrame(app, ["idle_hint"], missing: &missing)
        let board: CGRect = unionFrame(app, ["board"], missing: &missing)
        let undo: CGRect = unionFrame(app, ["action_undo"], missing: &missing)
        let shown: String = "portrait idle_hint \(hint) board \(board) action_undo \(undo)"
        if !missing.isEmpty {
            return "no frame for " + missing.joined(separator: ", ") + ": " + shown
        }
        if isPad {
            if !board.insetBy(dx: -1, dy: -1).contains(hint) {
                return "not inside the board: " + shown
            }
        } else {
            if hint.minY < board.maxY - 1 {
                return "over the board: " + shown
            }
            if hint.maxY > undo.minY + 1 {
                return "over the action row: " + shown
            }
        }
        return nil
    }

    /// Waits (bounded, `timeout` seconds, re-read every 0.5 s through `pauseFor`, an XCTWaiter wait) until the capsule
    /// has the expected geometry of the orientation: `idleHintApart` in landscape, `idleHintPortraitProblem` in
    /// portrait; fails with the last description otherwise (APP-18 review N3: a rotation may still be settling).
    @MainActor
    private func waitForIdleHintGeometry(_ app: XCUIApplication, landscape: Bool, timeout: TimeInterval = 10) {
        let deadline: Date = Date().addingTimeInterval(timeout)
        var problem: String? = landscape ? idleHintApart(app) : idleHintPortraitProblem(app)
        while let current = problem {
            if Date() >= deadline {
                XCTFail(current)
                return
            }
            pauseFor(0.5)
            problem = landscape ? idleHintApart(app) : idleHintPortraitProblem(app)
        }
    }

    /// The capsule shown now is the one with `serial`, of the game model `instance` (APP-18 review N3: the same capsule
    /// survives a rotation; re-review 2 N3: and so does the model, which a replacement would not).
    @MainActor
    private func assertSameIdleHint(_ app: XCUIApplication, serial: String, instance: String, _ moment: String) {
        let predicate = NSPredicate(format: "identifier == %@ AND value == %@", "idle_hint", serial)
        let same: XCUIElement = app.descendants(matching: .any).matching(predicate).firstMatch
        XCTAssertTrue(same.waitForExistence(timeout: UITestSupport.defaultTimeout),
                      "idle_hint " + serial + " did not survive " + moment)
        let shown: String = (element(app, "idle_hint").value as? String) ?? ""
        XCTAssertEqual(shown, serial, "idle_hint serial after " + moment)
        let modelNow: String = element(app, "uitest_game_model").label
        XCTAssertEqual(modelNow, instance, "the game model was replaced by " + moment)
    }

    /// The game model's instance id (`uitest_game_model`, UI tests with `-uitest-idle-hint` only; re-review 2 N3).
    @MainActor
    private func gameModelInstance(_ app: XCUIApplication) -> String {
        let probe: XCUIElement = waitFor(app, "uitest_game_model")
        let instance: String = probe.label
        XCTAssertFalse(instance.isEmpty, "uitest_game_model has no instance id")
        return instance
    }

    /// The union of the frames of the elements with `identifiers` that exist and have a frame; the missing ones are
    /// appended to `missing`.
    @MainActor
    private func unionFrame(_ app: XCUIApplication, _ identifiers: [String], missing: inout [String]) -> CGRect {
        var result: CGRect = CGRect.null
        for identifier in identifiers {
            let el: XCUIElement = element(app, identifier)
            if !el.exists {
                missing.append(identifier)
                continue
            }
            let frame: CGRect = el.frame
            if frame.isNull || frame.isEmpty {
                missing.append(identifier)
            } else {
                result = result.union(frame)
            }
        }
        return result
    }

    /// nil when the capsule, the board, every action key and every pad key have frames, the capsule is clear of the
    /// board and the pad, and it lies wholly above the action row (all four keys); else a description. All frames
    /// come from the same query (one coordinate space). "Above" is measured along the controls column, whose pad
    /// lies below its action row, so it holds whether XCTest reports landscape frames rotated or not.
    @MainActor
    private func idleHintApart(_ app: XCUIApplication) -> String? {
        var missing: [String] = []
        let hint: CGRect = unionFrame(app, ["idle_hint"], missing: &missing)
        let board: CGRect = unionFrame(app, ["board"], missing: &missing)
        let row: CGRect = unionFrame(app, ["action_undo", "action_erase", "action_notes", "action_hint"],
                                     missing: &missing)
        // Every pad key must have a frame (APP-18 re-review N3: one remaining key is not enough).
        let padIdentifiers: [String] = (1...9).map { (digit: Int) -> String in "pad_\(digit)" }
        let pad: CGRect = unionFrame(app, padIdentifiers, missing: &missing)
        let shown: String = "landscape idle_hint \(hint) board \(board) action row \(row) pad \(pad)"
        if !missing.isEmpty {
            return "no frame for " + missing.joined(separator: ", ") + ": " + shown
        }
        if hint.intersects(board) || hint.intersects(pad) || hint.intersects(row) {
            return "overlaps: " + shown
        }
        let dx: CGFloat = pad.midX - row.midX
        let dy: CGFloat = pad.midY - row.midY
        let above: Bool
        if abs(dy) >= abs(dx) {
            above = dy > 0 ? hint.maxY <= row.minY + 1 : hint.minY >= row.maxY - 1
        } else {
            above = dx > 0 ? hint.maxX <= row.minX + 1 : hint.minX >= row.maxX - 1
        }
        if !above {
            return "not above the whole action row: " + shown
        }
        return nil
    }

    /// The shown hint's serial: the capsule's accessibility value in UI tests (APP-18 review N2).
    @MainActor
    private func idleHintSerial(_ app: XCUIApplication) -> String {
        let el: XCUIElement = waitFor(app, "idle_hint")
        let serial: String = (el.value as? String) ?? ""
        XCTAssertNotNil(Int(serial), "idle_hint has no integer serial value: '" + serial + "'")
        return serial
    }

    /// After an input: the capsule with serial `old` goes away and one with another serial appears (APP-18 review
    /// N2). Race-free: the old instance is matched by its serial, so a replacement that shows up before XCTest looks
    /// again cannot be mistaken for it.
    @MainActor
    private func waitForNewIdleHint(_ app: XCUIApplication, replacing old: String) {
        let oldPredicate = NSPredicate(format: "identifier == %@ AND value == %@", "idle_hint", old)
        let oldHint: XCUIElement = app.descendants(matching: .any).matching(oldPredicate).firstMatch
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: oldHint)
        let goneResult = XCTWaiter().wait(for: [gone], timeout: UITestSupport.defaultTimeout)
        XCTAssertEqual(goneResult, XCTWaiter.Result.completed, "idle_hint " + old + " still shows after the input")
        let newPredicate = NSPredicate(format: "identifier == %@ AND value != %@", "idle_hint", old)
        let newHint: XCUIElement = app.descendants(matching: .any).matching(newPredicate).firstMatch
        let appeared: Bool = newHint.waitForExistence(timeout: UITestSupport.idleHintTimeout)
        XCTAssertTrue(appeared, "no new idle_hint after serial " + old)
        guard appeared else { return }
        // Both serials must be integers and the replacement's greater (APP-18 re-review N2).
        let newValue: String = (newHint.value as? String) ?? ""
        guard let before = Int(old), let after = Int(newValue) else {
            XCTFail("idle_hint serials are not integers: '" + old + "' then '" + newValue + "'")
            return
        }
        XCTAssertGreaterThan(after, before, "the new idle_hint's serial")
    }

    /// Fails if an element with `identifier` appears within `seconds` (an inverted expectation: waits the whole time).
    @MainActor
    private func assertStaysAbsent(_ app: XCUIApplication, _ identifier: String, seconds: TimeInterval) {
        let el: XCUIElement = element(app, identifier)
        let predicate = NSPredicate(format: "exists == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        expectation.isInverted = true
        let result = XCTWaiter().wait(for: [expectation], timeout: seconds)
        XCTAssertEqual(result, XCTWaiter.Result.completed, identifier + " appeared within \(seconds) s")
    }

    // MARK: - Y3c: home layout probe

    /// The home's measured layout (Y3c plan §1.4 B, updated Y3d), light, no snaps, with the hidden home probe
    /// (`-uitest-home-probe on`).
    /// 1. The title-bar allowance: a launch with the navigation bar and its title (`shown`) and one without the bar
    ///    (`-uitest-home-title hidden`, the pre-F1a chrome). Same width, the hidden one starts higher; compact width
    ///    (iPhone) checks `shown.ta == 54` and `hidden.h − shown.h` against it (± 8 pt): the title stands in the bar
    ///    row, not in a second row below it (106), and lowering it in that row (`RootTabTitle.drop`, 12 pt) did not
    ///    make the row higher (66); regular width (iPad, portrait and landscape) checks
    ///    `shown.ta == 96` (the KT design choice), `hidden.h − shown.h` against the physically
    ///    measured iPad delta (`UITestSupport.measuredRegularTitleBarDelta`, 42 ± 8 pt), and on tall launches that
    ///    `shown.hero` matches `clamp((shown.h + 96) * 0.18, 180, 240)`. iPad: also in landscape (both launches), where
    ///    the home is two panes (`wide=1`).
    /// 2. A pushed launch (`classic-progress`, animations on), Back to home: from the commit the laid-out height never
    ///    grows (B: B5-2, B3-2, B4-3 on a real provisional pop), it ends at step 1's portrait height with the latch on
    ///    the final frame, every frame change came within the cap budget (A2) and no frame had more chrome than the
    ///    final one (A3).
    @MainActor
    func test24_HomeLayoutProbe() throws {
        var shownArgs: [String] = UITestSupport.homeProbeArguments
        shownArgs.append(contentsOf: UITestSupport.progressArguments)
        let shown = measureHome(shownArgs, "shown")
        var hiddenArgs: [String] = shownArgs
        hiddenArgs.append(contentsOf: UITestSupport.homeTitleHiddenArguments)
        let hidden = measureHome(hiddenArgs, "hidden")
        guard let shownPortrait = shown.portrait, let hiddenPortrait = hidden.portrait else { return }
        checkAllowance(shown: shownPortrait, hidden: hiddenPortrait, orientation: "portrait")
        if isPad {
            XCTAssertFalse(shownPortrait.wide, "iPad portrait home is two panes: w=\(shownPortrait.width) "
                           + "h=\(shownPortrait.height) ta=\(shownPortrait.allowance)")
            if let shownLandscape = shown.landscape, let hiddenLandscape = hidden.landscape {
                checkAllowance(shown: shownLandscape, hidden: hiddenLandscape, orientation: "landscape")
                XCTAssertTrue(shownLandscape.wide, "iPad landscape home is not two panes: w=\(shownLandscape.width) "
                              + "h=\(shownLandscape.height) ta=\(shownLandscape.allowance)")
            } else {
                XCTFail("no landscape home probe read on iPad")
            }
        }

        var pushedArgs: [String] = UITestSupport.fixtureArguments("classic-progress")
        pushedArgs.append(contentsOf: UITestSupport.homeProbeArguments)
        pushedArgs.append(contentsOf: UITestSupport.animationsOnArguments)
        let app = launchApp(appearance: "light", extraArguments: pushedArgs)
        waitFor(app, "cell_5_4")
        tapBack(app)
        waitFor(app, "difficulty_easy")
        guard let popped = waitForHomeProbeSettled(app, "test24-pushed-launch-pop") else {
            app.terminate()
            return
        }
        let slack: Double = UITestSupport.homeLayoutSlack
        let delay: String = popped.settleDelay.map { (ms: Int) -> String in String(ms) } ?? "none"
        print("HOME-PROBE " + UITestSupport.deviceSlug + " test24-settle-delay-ms " + delay)
        if let problem = popped.monotoneProblem(slack: slack) {
            XCTFail("B (the page grew back after a pushed-launch pop): " + problem)
        }
        XCTAssertEqual(popped.height, shownPortrait.height, accuracy: slack,
                       "the popped home's height is not the launched home's height")
        XCTAssertEqual(popped.latchedHeight, popped.height, accuracy: slack, "the latch is not the final frame")
        XCTAssertEqual(popped.latchedMinY, popped.minY, accuracy: slack, "the latch is not the final frame")
        if let problem = popped.settleProblem(budgetMs: UITestSupport.homeSettleBudgetMs) {
            XCTFail("A2 (frame change after the cap budget): " + problem)
        }
        if let problem = popped.chromeProblem(restHeight: popped.height, restMinY: popped.minY, slack: slack) {
            XCTFail("A3 (a frame with more chrome than rest after the commit): " + problem)
        }
        app.terminate()
    }

    /// One `test24` launch with `args`: the settled home probe in portrait and, on iPad, in landscape (once the probe
    /// reads a landscape viewport, `w > h`); back to portrait before the app is terminated.
    @MainActor
    private func measureHome(_ args: [String], _ context: String)
        -> (portrait: HomeProbeRecord?, landscape: HomeProbeRecord?) {
        let app = launchApp(appearance: "light", extraArguments: args)
        waitFor(app, "difficulty_easy")
        let portrait: HomeProbeRecord? = waitForHomeProbeSettled(app, "test24-" + context + "-portrait")
        var landscape: HomeProbeRecord? = nil
        if isPad {
            XCUIDevice.shared.orientation = .landscapeLeft
            waitFor(app, "difficulty_easy")
            landscape = waitForHomeProbeSettled(app, "test24-" + context + "-landscape",
                                                accept: { (r: HomeProbeRecord) -> Bool in r.width > r.height })
            XCUIDevice.shared.orientation = .portrait
            waitFor(app, "difficulty_easy")
        }
        app.terminate()
        return (portrait: portrait, landscape: landscape)
    }

    /// Checks the title-bar allowance and measured delta between the bar-shown and bar-hidden launches:
    /// - Compact width (iPhone): `shown.ta` is `UITestSupport.compactTitleBarAllowance` (54, the bar row with the title
    ///   in it) and `hidden.h − shown.h` matches it within `UITestSupport.homeAllowanceTolerance` (8 pt).
    /// - Regular width (iPad, portrait and landscape): `shown.ta` is `UITestSupport.regularTitleBarAllowance` (96, KT
    ///   design choice), `hidden.h − shown.h` matches `UITestSupport.measuredRegularTitleBarDelta` (42 ± 8 pt), and on
    ///   tall launches (`!shown.wide`, no save so `compactHero == true`) `shown.hero` matches the regular tall start
    ///   hero `clamp((shown.h + 96) * 0.18, 180, 240)` within `UITestSupport.homeLayoutSlack`.
    @MainActor
    private func checkAllowance(shown: HomeProbeRecord, hidden: HomeProbeRecord, orientation: String) {
        let measured: Double = hidden.height - shown.height
        let line: String = UITestSupport.deviceSlug + " " + orientation + ": measured allowance \(measured) (hidden "
            + "\(hidden.height)@\(hidden.minY), shown \(shown.height)@\(shown.minY)), constant \(shown.allowance)"
        print("HOME-PROBE " + line)
        XCTAssertEqual(shown.width, hidden.width, accuracy: UITestSupport.homeLayoutSlack, "width differs: " + line)
        XCTAssertLessThan(hidden.minY, shown.minY, "the hidden-title home does not start higher: " + line)
        if isPad {
            XCTAssertEqual(shown.allowance, UITestSupport.regularTitleBarAllowance,
                           "regular title-bar allowance is not 96: " + line)
            XCTAssertLessThanOrEqual(abs(measured - UITestSupport.measuredRegularTitleBarDelta),
                                     UITestSupport.homeAllowanceTolerance,
                                     "measured regular title-bar delta off: " + line)
            if !shown.wide {
                let ref: Double = shown.height + UITestSupport.regularTitleBarAllowance
                let expectedHero: Double = min(max(ref * 0.18, 180), 240)
                XCTAssertEqual(shown.hero, expectedHero, accuracy: UITestSupport.homeLayoutSlack,
                               "regular tall start hero does not match 96 allowance: " + line)
            }
        } else {
            XCTAssertEqual(shown.allowance, UITestSupport.compactTitleBarAllowance,
                           "compact title-bar allowance is not 54: " + line)
            XCTAssertLessThanOrEqual(abs(measured - shown.allowance), UITestSupport.homeAllowanceTolerance,
                                     "title-bar allowance off (is the title in the bar row?): " + line)
        }
    }

    // MARK: - APP-7: other languages

    /// English (APP-7, PLAN-app7 §8.3; iPhone 17e only: runs when `UITEST_LANGS` lists `en`), two light launches.
    /// A (`-AppleLanguages (en)`): `killer-progress`, a real tap on 提示 (APP-19): the answer card "Row 4, column 7
    ///   should be 5. Here's why."; ▶ to step 1 of 2, the 24-cage spelled out in English (KT Q4, "24 − 19 = 5") →
    ///   `en-23-explain-killer`; ✕ → the board `en-08-killer-board`; Back →
    ///   home with English tab titles `en-01-home`; 「教学」 → `en-24-learn` (rows say "4 cards"); 最后一个数 card 1
    ///   ("Card 1 of") → `en-25-lesson`; Back, 「更多」 → `en-13-more`.
    /// B (`-AppleLanguages (nl-NL)`, a language the app does not ship: KT Q5, the app must show English):
    ///   `classic-almost` + `-uitest-history 1` + `-uitest-lang-probe on`; first the hidden probe must report
    ///   "received=nl-NL shown=en" (the Dutch preference reached `L10n`), then finished → victory screen titled
    ///   "Solved" → `en-09-completion`; 返回 →
    ///   「记录」 (tab "History") → `en-19-history`; 「游戏」 → custom sheet → `en-04-custom-classic`.
    @MainActor
    func test30_LanguageEnglish() throws {
        try XCTSkipUnless(UITestSupport.extraLanguages.contains("en"), "English launches run on the iPhone 17e only")
        typealias En = UITestSupport.English
        let app = launchApp(appearance: "light", language: "en",
                            extraArguments: UITestSupport.fixtureArguments("killer-progress"))
        tap(app, "action_hint")
        waitFor(app, "explain_panel")
        waitFor(app, "explain_text", timeout: 60)
        waitForLabel(app, "explain_text", containing: En.explainKillerGoal)
        tap(app, "explain_next")
        waitForLabel(app, "explain_counter", containing: En.explainKillerCounter)
        waitForLabel(app, "explain_text", containing: En.explainKillerSentence)
        waitFor(app, "explain_board")
        snap("en-23-explain-killer", appearance: "light")
        tap(app, "explain_close")
        waitForDisappearance(app, "explain_panel")
        waitFor(app, "cell_4_4")
        waitFor(app, "pad_9")
        snap("en-08-killer-board", appearance: "light")
        tapBack(app)
        waitForHomeTitle(app, title: En.homeTitle)
        waitFor(app, "difficulty_easy")
        checkTabTitle(app, En.tabHistoryTitle)
        snap("en-01-home", appearance: "light")
        tapTab(app, identifier: "tab_learn", title: En.tabLearnTitle)
        waitFor(app, "learn_lesson_rules")
        waitForLabel(app, "learn_lesson_singles", containing: En.cardCountText(4))
        snap("en-24-learn", appearance: "light")
        tap(app, "learn_lesson_singles")
        waitFor(app, "lesson_card")
        waitForLabel(app, "lesson_counter", containing: En.lessonFirstCard)
        snap("en-25-lesson", appearance: "light")
        tapBack(app)
        waitFor(app, "learn_lesson_singles")
        tapTab(app, identifier: "tab_more", title: En.tabMoreTitle)
        waitFor(app, "settings_errors")
        waitFor(app, "settings_timer")
        revealSettingsLinks(app)
        snap("en-13-more", appearance: "light")
        app.terminate()

        var almost: [String] = UITestSupport.fixtureArguments("classic-almost")
        almost.append(contentsOf: UITestSupport.historyArguments)
        almost.append(contentsOf: UITestSupport.languageProbeArguments)
        let other = launchApp(appearance: "light", language: UITestSupport.unsupportedLanguage, extraArguments: almost)
        // KT Q5 only counts if the Dutch preference reached the app: the CI simulator is English already, so English
        // text alone would also appear if `-AppleLanguages (nl-NL)` were ignored (APP-7 review fixes).
        checkLanguageProbe(other, received: UITestSupport.unsupportedLanguage, shown: "en")
        completeFixture(other, cell: "cell_9_1", digit: "pad_9")
        waitFor(other, "completion_next")
        waitForLabel(other, "completion_title", containing: En.completedTitle)
        waitForLabel(other, "completion_stars", containing: En.starsSuffix)
        snap("en-09-completion", appearance: "light")
        snapShareCard(other, "en-41-share-card", appearance: "light")
        tap(other, "completion_back")
        waitForHomeTitle(other, title: En.homeTitle)
        tapTab(other, identifier: "tab_history", title: En.tabHistoryTitle)
        waitFor(other, "history_row_0")
        waitFor(other, "stats_strip")
        checkTabTitle(other, En.tabHistoryTitle)
        snap("en-19-history", appearance: "light")
        tapTab(other, identifier: "tab_play", title: En.tabPlayTitle)
        tap(other, "difficulty_custom")
        waitFor(other, "custom_start")
        waitFor(other, "custom_clues")
        snap("en-04-custom-classic", appearance: "light")
        other.terminate()
    }

    /// Traditional Chinese (APP-7, PLAN-app7 §8.3; iPhone 17 only: runs when `UITEST_LANGS` lists `zh-Hant`), one light
    /// launch with `-AppleLanguages (zh-Hant)`: `classic-progress`, 提示 opens the mistake card, which names r5c2 the
    /// Taiwan way (KT Q3: 「第 5 列第 2 行填錯了」); ▶ to chapter 1, r2c2 (「第 2 列第 2 行」, one card, no counter,
    /// APP-19) → `zh-Hant-22-explain`; ✕, Back → home
    /// `zh-Hant-01-home`; 「教學」 → 最后一个数 card 1 (「第 1 張，」) → `zh-Hant-25-lesson`.
    @MainActor
    func test31_LanguageTraditional() throws {
        try XCTSkipUnless(UITestSupport.extraLanguages.contains("zh-Hant"),
                          "Traditional Chinese launches run on the iPhone 17 only")
        typealias Hant = UITestSupport.Traditional
        let app = launchApp(appearance: "light", language: "zh-Hant",
                            extraArguments: UITestSupport.fixtureArguments("classic-progress"))
        tap(app, "action_hint")
        waitFor(app, "explain_panel")
        waitFor(app, "explain_text", timeout: 30)
        waitForLabel(app, "explain_text", containing: Hant.explainMistakeCell)
        waitForLabel(app, "explain_text", containing: Hant.explainMistakeWord)
        tap(app, "explain_next")
        waitForLabel(app, "explain_text", containing: Hant.explainClassicCell)
        waitFor(app, "explain_board")
        snap("zh-Hant-22-explain", appearance: "light")
        tap(app, "explain_close")
        waitForDisappearance(app, "explain_panel")
        waitFor(app, "pad_1")
        tapBack(app)
        waitForHomeTitle(app, title: Hant.homeTitle)
        waitFor(app, "difficulty_easy")
        snap("zh-Hant-01-home", appearance: "light")
        tapTab(app, identifier: "tab_learn", title: Hant.tabLearnTitle)
        tap(app, "learn_lesson_singles")
        waitFor(app, "lesson_card")
        waitForLabel(app, "lesson_counter", containing: Hant.lessonFirstCard)
        snap("zh-Hant-25-lesson", appearance: "light")
        app.terminate()
    }

    // MARK: - Polish P10: large text

    /// The screens at an accessibility text size (polish P10, A14; iPhone 17e only: runs when `UITEST_LARGE_TEXT` is
    /// on), one light launch with seeded levels, streaks and history. Each screen is snapped as it opens (`ax-…`), then its
    /// main controls are brought into view and must be tappable; most are tapped.
    /// 1. Home → `ax-01-home`: the 「继续」 card stacks its texts, so that time and percentage are whole; 简单 → the levels
    ///    `ax-03-levels`: the header stacks its three figures, 下一关 and ∞ can be tapped, level 1 opens a game with a
    ///    board and a number pad.
    /// 2. 无限 → `ax-14-infinite`: every row down to 自定义.
    /// 3. 「记录」 → `ax-19-history`: the rows are inside the screen and the last one can be reached.
    /// 4. 「教学」 → `ax-24-learn`; 最后一个数 → `ax-25-lesson`: on all four cards ◀ ▶ stand where they stood on the
    ///    first, and the demo's ‹ › and the practice card's 「重来」 can be scrolled above them and tapped.
    @MainActor
    func test32_LargeText() throws {
        try XCTSkipUnless(UITestSupport.largeText, "the large text launch runs on the iPhone 17e only")
        var args: [String] = UITestSupport.largeTextArguments
        args.append(contentsOf: UITestSupport.progressArguments)
        args.append(contentsOf: UITestSupport.infiniteArguments)
        args.append(contentsOf: UITestSupport.historyArguments)
        let app = launchApp(appearance: "light", extraArguments: args)

        waitForHomeTitle(app)
        waitFor(app, "difficulty_easy")
        let card: CGRect = waitFor(app, "home_resume").frame
        XCTAssertGreaterThan(card.height, UITestSupport.stackedHomeCardMinHeight,
                             "the texts of the home card do not stand below its board: \(card)")
        checkInsideScreen(app, "home_resume")
        snap("ax-01-home", appearance: "light")
        tapRevealed(app, "mode_killer", above: tabBarTop(app))
        tapRevealed(app, "mode_classic", above: tabBarTop(app))
        tapRevealed(app, "difficulty_easy", above: tabBarTop(app))

        waitFor(app, "levels_next")
        let header: CGRect = waitFor(app, "levels_header").frame
        XCTAssertGreaterThan(header.height, UITestSupport.stackedHeaderMinHeight,
                             "the level header is not stacked: did the text size reach the app? \(header)")
        checkInsideScreen(app, "levels_header")
        snap("ax-03-levels", appearance: "light")
        XCTAssertTrue(element(app, "levels_next").isHittable, "levels_next is not hittable")
        XCTAssertTrue(element(app, "levels_random").isHittable, "levels_random is not hittable")
        tapRevealed(app, "level_1", above: element(app, "levels_next").frame.minY)
        waitFor(app, "cell_1_1", timeout: 30)
        XCTAssertTrue(waitFor(app, "pad_9").isHittable, "pad_9 is not hittable")
        XCTAssertTrue(waitFor(app, "action_hint").isHittable, "action_hint is not hittable")
        tapBack(app)
        waitFor(app, "levels_next")
        tapBack(app)
        waitForHomeTitle(app)

        tapRevealed(app, "home_infinite", above: tabBarTop(app))
        waitFor(app, "infinite_easy")
        snap("ax-14-infinite", appearance: "light")
        for row in ["infinite_easy", "infinite_medium", "infinite_hard", "infinite_expert", "infinite_custom"] {
            reveal(app, row, above: app.frame.maxY)
            checkInsideScreen(app, row)
        }
        tapBack(app)
        waitForHomeTitle(app)

        tapTab(app, identifier: "tab_history", title: UITestSupport.tabHistoryTitle)
        waitFor(app, "history_row_0")
        snap("ax-19-history", appearance: "light")
        for row in ["history_row_0", "history_row_7"] {
            reveal(app, row, above: tabBarTop(app))
            checkInsideScreen(app, row)
        }

        tapTab(app, identifier: "tab_learn", title: UITestSupport.tabLearnTitle)
        waitFor(app, "learn_lesson_rules")
        snap("ax-24-learn", appearance: "light")
        reveal(app, "learn_lesson_singles", above: tabBarTop(app))
        checkInsideScreen(app, "learn_lesson_singles")
        tap(app, "learn_lesson_singles")
        checkLargeLesson(app)
        app.terminate()
    }

    /// 最后一个数 at a large text size (`test32_LargeText`): ◀ ▶ keep their frames on every card and stay tappable, and
    /// what lies below them can be scrolled into view.
    @MainActor
    private func checkLargeLesson(_ app: XCUIApplication) {
        waitFor(app, "lesson_card")
        waitForLabel(app, "lesson_counter", containing: UITestSupport.lessonFirstCard)
        snap("ax-25-lesson", appearance: "light")
        let forward: CGRect = waitFor(app, "lesson_next").frame
        let back: CGRect = waitFor(app, "lesson_prev").frame
        XCTAssertLessThanOrEqual(forward.maxY, app.frame.maxY, "▶ is below the screen: \(forward)")
        let cards: [String] = [UITestSupport.lessonSecondCard, UITestSupport.lessonThirdCard,
                               UITestSupport.lessonFourthCard]
        for card in cards {
            let next: XCUIElement = element(app, "lesson_next")
            XCTAssertTrue(next.isHittable, "▶ is not hittable before " + card)
            next.tap()
            waitForLabel(app, "lesson_counter", containing: card)
            checkLessonKeys(app, forward: forward, back: back, card)
            if card == UITestSupport.lessonThirdCard {
                let step: String = waitFor(app, "lesson_demo_counter").label
                tapRevealed(app, "lesson_demo_next", above: forward.minY)
                XCTAssertNotEqual(waitFor(app, "lesson_demo_counter").label, step, "lesson_demo_next did not step")
            }
        }
        tapRevealed(app, "practice_reset", above: forward.minY)
        checkLessonKeys(app, forward: forward, back: back, "the scrolled practice card")
        XCTAssertTrue(element(app, "lesson_prev").isHittable, "◀ is not hittable on the last card")
    }

    /// ◀ ▶ of a lesson have the frames `forward` and `back` (polish P10, A12: one height on every card).
    @MainActor
    private func checkLessonKeys(_ app: XCUIApplication, forward: CGRect, back: CGRect, _ card: String) {
        for (identifier, old) in [("lesson_next", forward), ("lesson_prev", back)] {
            let frame: CGRect = waitFor(app, identifier).frame
            XCTAssertEqual(frame.minX, old.minX, accuracy: 0.5, identifier + " moved on card " + card)
            XCTAssertEqual(frame.minY, old.minY, accuracy: 0.5, identifier + " moved on card " + card)
        }
    }

    /// The element lies between the left and the right edge of the screen: nothing pushed it out.
    @MainActor
    private func checkInsideScreen(_ app: XCUIApplication, _ identifier: String) {
        let frame: CGRect = waitFor(app, identifier).frame
        XCTAssertGreaterThanOrEqual(frame.minX, app.frame.minX, identifier + " starts left of the screen: \(frame)")
        XCTAssertLessThanOrEqual(frame.maxX, app.frame.maxX, identifier + " ends right of the screen: \(frame)")
        XCTAssertGreaterThan(frame.width, 0, identifier)
    }

    /// Scrolls the page up in short slow drags (at most 12) until the element is hittable and ends above `edge`, the top
    /// of what covers the end of the page (the tab bar, 下一关, ◀ ▶); a row taller than that space only has to show its
    /// middle.
    @MainActor
    private func reveal(_ app: XCUIApplication, _ identifier: String, above edge: CGFloat) {
        let target: XCUIElement = element(app, identifier)
        for _ in 0..<12 {
            if target.exists && target.isHittable && target.frame.maxY <= edge + 1 {
                return
            }
            let start: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.65))
            let end: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity.slow,
                        thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(target.waitForExistence(timeout: 5), identifier + " does not exist")
        XCTAssertTrue(target.isHittable && target.frame.midY <= edge, identifier + " cannot be scrolled into view: "
                      + "\(target.frame), covered from \(edge)")
    }

    /// `reveal`, then a tap.
    @MainActor
    private func tapRevealed(_ app: XCUIApplication, _ identifier: String, above edge: CGFloat) {
        reveal(app, identifier, above: edge)
        element(app, identifier).tap()
    }

    /// The hidden language probe (`-uitest-lang-probe on`) reports that `L10n` received `received` as its first preferred
    /// language (Dutch: `UITestSupport.isUnsupportedLanguage`) and shows `shown`. A missing or malformed label fails.
    @MainActor
    private func checkLanguageProbe(_ app: XCUIApplication, received: String, shown: String) {
        let label: String = waitFor(app, UITestSupport.languageProbeIdentifier, timeout: 30).label
        guard let fields = UITestSupport.languageProbeFields(label) else {
            XCTFail("uitest_lang_probe label is not 'received=<id> shown=<lang>': '" + label + "'")
            return
        }
        XCTAssertTrue(UITestSupport.isUnsupportedLanguage(fields.received),
                      "the app received '" + fields.received + "', not " + received + " (launch language ignored)")
        XCTAssertEqual(fields.shown, shown, "language shown for " + fields.received)
    }

    /// The tab bar shows a tab titled `title` (a tab-bar button, else any button with that label).
    @MainActor
    private func checkTabTitle(_ app: XCUIApplication, _ title: String) {
        let barButton: XCUIElement = app.tabBars.buttons[title]
        let anyButton: XCUIElement = app.buttons[title]
        let found: Bool = barButton.waitForExistence(timeout: 5) || anyButton.exists
        XCTAssertTrue(found, "no tab titled '" + title + "'")
    }

    // MARK: - APP-11: tab bar on pop

    /// The tab bar on pop (PLAN-app11 §2.6), light, ONE launch with animations on (`-uitest-animations on`) and the
    /// hidden pop probes (`-uitest-nav-probe on`). The timing comes from the app's own timestamps (`NavPopProbe`), not
    /// from an XCUITest wait.
    /// 1. 「游戏」: the root's usable height with the bar is read at launch. 简单 pushes the level list (bar hidden). A
    ///    short slow drag from the left edge is a cancelled swipe-back: the probe must show that the interactive pop
    ///    started (the root appeared, or moved) while no pop was committed; the level list stays, the bar stays hidden.
    ///    第 1 关 pushes the game (bar hidden); Back pops game → level list (bar still hidden); Back pops to home.
    ///    `checkPop`: the path became empty once, the root height settles at the launch value within
    ///    `UITestSupport.popSettleBudgetMilliseconds` (0.4 s) of that, no height above it was recorded after Back was
    ///    tapped (no grow-then-shrink), and the bar is shown. Snap `28-home-after-pop` (test only).
    /// Every probe label is parsed strictly (`NavProbeRecord`, fix-review M1): missing or malformed telemetry fails.
    /// Y3c: the home layout probe (`-uitest-home-probe on`, `HomeProbeRecord`) is read at rest before 简单 and once the
    /// hold ended after the pop (`checkHomeLayoutThroughThePop`): A1 the page was laid out at the rest height from the
    /// push to the end, A2 every frame change after the commit came within the cap budget, A3 no frame with more chrome
    /// than rest was reported after the commit. The probe numbers are logged (`HOME-PROBE …`) in green runs too.
    /// 2. 「教学」: 最后一个数 pushes a lesson (bar hidden); Back pops; the same `checkPop` on the lesson list.
    @MainActor
    func test18_TabBarPop() throws {
        var args: [String] = UITestSupport.animationsOnArguments
        args.append(contentsOf: UITestSupport.navProbeArguments)
        args.append(contentsOf: UITestSupport.homeProbeArguments)
        let app = launchApp(appearance: "light", extraArguments: args)
        waitForHomeTitle(app)
        waitFor(app, "difficulty_easy")
        XCTAssertTrue(tabBarShown(app), "no tab bar on home at launch")
        let playBar: String = navProbeHeight(app, UITestSupport.navProbePlayIdentifier)
        let homeRest: HomeProbeRecord? = waitForHomeProbeSettled(app, "test18-rest")
        let pushAt: Int = UITestSupport.nowMilliseconds()

        tap(app, "difficulty_easy")
        waitFor(app, "level_1")
        XCTAssertFalse(tabBarShown(app), "tab bar shown on the level list")

        let beforeSwipe: NavProbeRecord? = navProbeRecord(app, UITestSupport.navProbePlayIdentifier)
        cancelledEdgeSwipe(app)
        let level: XCUIElement = waitFor(app, "level_1")
        XCTAssertTrue(level.isHittable, "the level list left the screen after a cancelled swipe-back")
        XCTAssertFalse(tabBarShown(app), "tab bar shown after a cancelled swipe-back")
        if let before = beforeSwipe {
            checkCancelledSwipe(app, UITestSupport.navProbePlayIdentifier, before: before)
        }

        tap(app, "level_1")
        waitFor(app, "cell_1_1", timeout: 30)
        XCTAssertFalse(tabBarShown(app), "tab bar shown on the game")
        tapBack(app)
        waitFor(app, "level_1")
        XCTAssertFalse(tabBarShown(app), "tab bar shown after the pop game → level list")

        let playTap: Int = UITestSupport.nowMilliseconds()
        tapBack(app)
        checkPop(app, UITestSupport.navProbePlayIdentifier, barHeight: playBar, tappedAt: playTap)
        waitFor(app, "difficulty_easy")
        if let rest = homeRest {
            checkHomeLayoutThroughThePop(app, rest: rest, pushAt: pushAt)
        }
        snap("28-home-after-pop", appearance: "light")

        tapTab(app, identifier: "tab_learn", title: UITestSupport.tabLearnTitle)
        waitFor(app, "learn_lesson_singles")
        XCTAssertTrue(tabBarShown(app), "no tab bar on the lesson list")
        let learnBar: String = navProbeHeight(app, UITestSupport.navProbeLearnIdentifier)
        tap(app, "learn_lesson_singles")
        waitFor(app, "lesson_card")
        checkBackButton(app, named: UITestSupport.tabLearnTitle)
        XCTAssertFalse(tabBarShown(app), "tab bar shown on a lesson")
        let learnTap: Int = UITestSupport.nowMilliseconds()
        tapBack(app)
        checkPop(app, UITestSupport.navProbeLearnIdentifier, barHeight: learnBar, tappedAt: learnTap,
                 rootDrawsUnderBar: true)
        app.terminate()
    }

    /// The home card's zoom and the home behind it (polish P11, B10; KT's decision D4 = B), light, ONE launch with
    /// animations on and the probes of `test18_TabBarPop`, on a seeded save. No screenshot.
    /// 1. 「继续」 opens the game (it zooms out of the card, the tab bar goes). A swipe from the edge that is let go early
    ///    and a drag down over the board, which would close a zoomed page, both leave the game where it is.
    /// 2. Back zooms into the card: `checkPop` and `checkHomeLayoutThroughThePop` as for a slide, so the zoom changes
    ///    nothing about the tab bar and the home's layout latch.
    /// 3. A whole swipe from the edge goes back too.
    /// Each time the card is on the screen again, to be seen (its small board has its digits) and to be tapped: on iOS
    /// 26 the system can lose the view a zoom came from, which is why it is a stand-in here (`View.zoomSource`).
    @MainActor
    func test33_HomeCardZoom() throws {
        var args: [String] = UITestSupport.animationsOnArguments
        args.append(contentsOf: UITestSupport.navProbeArguments)
        args.append(contentsOf: UITestSupport.homeProbeArguments)
        args.append(contentsOf: UITestSupport.saveArguments)
        let app = launchApp(appearance: "light", extraArguments: args)
        waitForHomeTitle(app)
        waitFor(app, "home_resume")
        let playBar: String = navProbeHeight(app, UITestSupport.navProbePlayIdentifier)
        let homeRest: HomeProbeRecord? = waitForHomeProbeSettled(app, "test33-rest")
        let ink: Double = homeCardInk(app)
        XCTAssertGreaterThan(ink, 0.3, "the card's small board has no digits before the zoom")
        let pushAt: Int = UITestSupport.nowMilliseconds()

        tap(app, "home_resume")
        waitFor(app, "cell_5_5", timeout: 30)
        XCTAssertFalse(tabBarShown(app), "tab bar shown on the game")
        let before: NavProbeRecord? = navProbeRecord(app, UITestSupport.navProbePlayIdentifier)
        cancelledEdgeSwipe(app)
        XCTAssertTrue(waitUntilHittable(element(app, "cell_5_5"), timeout: 5), "a cancelled swipe-back left the game")
        dragDownOverTheBoard(app)
        XCTAssertTrue(waitUntilHittable(element(app, "cell_5_5"), timeout: 5), "a drag down closed the game")
        XCTAssertFalse(tabBarShown(app), "tab bar shown after a cancelled swipe-back")
        if let first = before, let now = navProbeRecord(app, UITestSupport.navProbePlayIdentifier) {
            XCTAssertEqual(now.pops, first.pops, "a cancelled swipe-back or a drag down committed a pop")
        }

        let tapped: Int = UITestSupport.nowMilliseconds()
        tapBack(app)
        checkPop(app, UITestSupport.navProbePlayIdentifier, barHeight: playBar, tappedAt: tapped)
        if let rest = homeRest {
            checkHomeLayoutThroughThePop(app, rest: rest, pushAt: pushAt, "test33")
        }
        checkHomeCardIsBack(app, ink: ink, "after Back")

        tap(app, "home_resume")
        waitFor(app, "cell_5_5", timeout: 30)
        let middle: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        middle.withOffset(CGVector(dx: 2, dy: 0))
            .press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: app.frame.width * 0.85, dy: 0)))
        waitForHomeTitle(app)
        checkHomeCardIsBack(app, ink: ink, "after a swipe from the edge")
        app.terminate()
    }

    /// The card can be tapped, and its small board is drawn: at least half the ink it had at launch (`homeCardInk`).
    @MainActor
    private func checkHomeCardIsBack(_ app: XCUIApplication, ink: Double, _ moment: String) {
        XCTAssertTrue(waitUntilHittable(element(app, "home_resume"), timeout: 5), "no home card " + moment)
        XCTAssertTrue(tabBarShown(app), "no tab bar " + moment)
        // The end of the zoom.
        pauseFor(1)
        let now: Double = homeCardInk(app)
        XCTAssertGreaterThanOrEqual(now, ink / 2, "the home card is not drawn \(moment): ink \(now), before \(ink)")
    }

    /// `ScreenPixels.ink` of the middle of the small board, at the leading edge of the 「继续」 card (portrait).
    @MainActor
    private func homeCardInk(_ app: XCUIApplication) -> Double {
        let card: CGRect = waitFor(app, "home_resume").frame
        let inset: CGFloat = 40
        let side: CGFloat = card.height - 2 * inset
        let area: CGRect = CGRect(x: card.minX + inset, y: card.minY + inset, width: side, height: side)
        let png: Data = XCUIScreen.main.screenshot().pngRepresentation
        guard let ink = ScreenPixels(png: png, screen: app.frame)?.ink(in: area) else {
            XCTFail("the home card \(card) is not in the screenshot")
            return 0
        }
        return ink
    }

    /// A drag of a third of the screen down from the top row of the board, let go in motion.
    @MainActor
    private func dragDownOverTheBoard(_ app: XCUIApplication) {
        let start: XCUICoordinate = waitFor(app, "cell_1_5")
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end: XCUICoordinate = start.withOffset(CGVector(dx: 0, dy: app.frame.height / 3))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    /// Test18 and test33 after the pop to home (Y3c plan §1.4 A): waits until the home probe's hold ended, then checks
    /// A1 (the page laid out at the rest height from the push at `pushAt` to the end; final viewport and latch = the rest
    /// frame), A2 (the last frame change within `UITestSupport.homeSettleBudgetMs` of the commit; the delay is
    /// logged) and A3 (no frame inside the rest frame with less height after the commit).
    @MainActor
    private func checkHomeLayoutThroughThePop(_ app: XCUIApplication, rest: HomeProbeRecord, pushAt: Int,
                                              _ test: String = "test18") {
        guard let after = waitForHomeProbeSettled(app, test + "-after-pop") else { return }
        let slack: Double = UITestSupport.homeLayoutSlack
        let delay: String = after.settleDelay.map { (ms: Int) -> String in String(ms) } ?? "none"
        print("HOME-PROBE " + UITestSupport.deviceSlug + " " + test + "-settle-delay-ms " + delay)
        if let problem = after.layoutProblem(restHeight: rest.height, fromPush: pushAt, slack: slack) {
            XCTFail("A1 (home relaid out through push / pop): " + problem)
        }
        XCTAssertEqual(after.height, rest.height, accuracy: slack, "A1: the home's final viewport height")
        XCTAssertEqual(after.minY, rest.minY, accuracy: slack, "A1: the home's final top edge")
        XCTAssertFalse(after.holding, "the hold did not end")
        XCTAssertEqual(after.latchedHeight, rest.height, accuracy: slack, "A1: the latch is not the rest frame")
        XCTAssertEqual(after.latchedMinY, rest.minY, accuracy: slack, "A1: the latch is not the rest frame")
        if let problem = after.settleProblem(budgetMs: UITestSupport.homeSettleBudgetMs) {
            XCTFail("A2 (frame change after the cap budget): " + problem)
        }
        if let problem = after.chromeProblem(restHeight: rest.height, restMinY: rest.minY, slack: slack) {
            XCTFail("A3 (a frame with more chrome than rest after the commit): " + problem)
        }
    }

    /// Reads the home probe once (`uitest_home_probe`), logs it, and parses it strictly; a missing or malformed label
    /// fails the test (nil).
    @MainActor
    private func homeProbe(_ app: XCUIApplication, _ context: String) -> HomeProbeRecord? {
        let label: String = waitFor(app, UITestSupport.homeProbeIdentifier).label
        logHomeProbe(context, label)
        guard let record = HomeProbeRecord.parse(label) else {
            XCTFail("uitest_home_probe label is not a well-formed home probe label (" + context + "): '" + label + "'")
            return nil
        }
        return record
    }

    /// Re-reads the home probe every 0.3 s for at most 5 s (measured from the first successful probe read) until the
    /// hold has ended (`hold=0`), `accept` holds and two consecutive reads are equal (no new event); fails the test
    /// (nil) otherwise. Every read is logged.
    @MainActor
    private func waitForHomeProbeSettled(_ app: XCUIApplication, _ context: String,
                                         accept: (HomeProbeRecord) -> Bool = { (_: HomeProbeRecord) -> Bool in true })
        -> HomeProbeRecord? {
        var deadline: Date? = nil
        var previous: String? = nil
        var reads: Int = 0
        while true {
            reads += 1
            let label: String = waitFor(app, UITestSupport.homeProbeIdentifier).label
            if deadline == nil {
                deadline = Date().addingTimeInterval(5)
            }
            logHomeProbe(context + "#" + String(reads), label)
            guard let record = HomeProbeRecord.parse(label) else {
                XCTFail("uitest_home_probe label is not a well-formed home probe label (" + context + "): '" + label
                        + "'")
                return nil
            }
            if let before = previous, before == label, !record.holding, accept(record) {
                return record
            }
            if let limit = deadline, Date() >= limit {
                XCTFail("uitest_home_probe did not settle within 5 s (" + context + "): '" + label + "'")
                return nil
            }
            previous = label
            pauseFor(0.3)
        }
    }

    /// One home probe read in the log: `print("HOME-PROBE <device> <context> <label>")` (in `gh run view --log`) and a
    /// kept attachment of the same line in an activity (in the xcresult), green runs included.
    @MainActor
    private func logHomeProbe(_ context: String, _ label: String) {
        let line: String = "HOME-PROBE " + UITestSupport.deviceSlug + " " + context + " " + label
        print(line)
        XCTContext.runActivity(named: "HOME-PROBE " + context) { (activity: XCTActivity) in
            let attachment = XCTAttachment(string: line)
            attachment.name = "HOME-PROBE " + context
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }
    }

    /// True when the tab bar is on screen: the 「记录」 tab button exists and is hittable (by identifier, else by title).
    @MainActor
    private func tabBarShown(_ app: XCUIApplication) -> Bool {
        let byIdentifier: XCUIElement = element(app, "tab_history")
        if byIdentifier.exists && byIdentifier.isHittable {
            return true
        }
        let byTitle: XCUIElement = app.tabBars.buttons[UITestSupport.tabHistoryTitle]
        return byTitle.exists && byTitle.isHittable
    }

    /// The `h=` token of a nav probe (its usable root height now, e.g. "712.0"); fails the test if the label is
    /// malformed (strict `NavProbeRecord` parse, fix-review M1).
    @MainActor
    private func navProbeHeight(_ app: XCUIApplication, _ identifier: String) -> String {
        let label: String = waitFor(app, identifier).label
        guard NavProbeRecord.parse(label) != nil, let height = UITestSupport.probeToken(label, "h") else {
            XCTFail(identifier + " label is not a well-formed nav probe label: '" + label + "'")
            return ""
        }
        return height
    }

    /// The nav probe's record now; fails the test (and returns nil) if the label is missing or malformed.
    @MainActor
    private func navProbeRecord(_ app: XCUIApplication, _ identifier: String) -> NavProbeRecord? {
        let label: String = waitFor(app, identifier).label
        guard let record = NavProbeRecord.parse(label) else {
            XCTFail(identifier + " label is not a well-formed nav probe label: '" + label + "'")
            return nil
        }
        return record
    }

    /// Fix-review M1: the edge drag must really have started an interactive pop, and it must have been cancelled.
    /// Started: the root came back on screen (`ap` grew and `dis` grew as much again: it left once more) or its
    /// position in the window changed (`mv` grew). Cancelled: no pop was committed (`n`, `empty` and `push`
    /// unchanged). The probe is read every 0.2 s for at most 3 s (its numbers settle when the cancel animation ends).
    @MainActor
    private func checkCancelledSwipe(_ app: XCUIApplication, _ identifier: String, before: NavProbeRecord) {
        var last: NavProbeRecord = before
        var started = false
        for _ in 0..<15 {
            guard let now = navProbeRecord(app, identifier) else { return }
            last = now
            let appeared: Int = now.appears - before.appears
            let disappeared: Int = now.disappears - before.disappears
            if (appeared > 0 && disappeared >= appeared) || now.moves > before.moves {
                started = true
                break
            }
            pauseFor(0.2)
        }
        XCTAssertTrue(started, identifier + ": the edge drag did not start an interactive pop (the root neither "
                      + "appeared and left again nor moved): before ap=\(before.appears) dis=\(before.disappears) "
                      + "mv=\(before.moves), after ap=\(last.appears) dis=\(last.disappears) mv=\(last.moves)")
        XCTAssertEqual(last.pops, before.pops, identifier + ": the cancelled swipe-back committed a pop")
        XCTAssertEqual(last.emptyAt, before.emptyAt, identifier + ": the path became empty during the swipe")
        XCTAssertEqual(last.pushAt, before.pushAt, identifier + ": the path changed during the swipe")
    }

    /// A short, slow drag from the left edge, held still before release: the interactive swipe-back starts and is
    /// cancelled, so nothing is popped. The drag starts 2 pt in and ends at 15 % of the width, at most 66 pt from the
    /// edge (15 % of the widest iPhone, 440 pt), at the slow velocity (250 pt/s); then the finger holds 1 s and lifts.
    /// The system decides commit or cancel from the release; a held, short drag is a cancel, but under CI load the
    /// synthesized touches can reach the app late and in a burst (the hold shortened or gone), which reads as a quick
    /// flick and is committed as a pop (home instead of the level list). CI 47538413657 iPad, both attempts: 2 → 155 pt
    /// in 0.61 s, held 0.3 s; the screen recordings show the list at 0 → 139 pt sooner than the drag takes, then
    /// carried off. Seen before on iPad (47116911620, 47172362841) and once on iPhone 17 (47172362841, 2 → 60 pt, both
    /// attempts). So the iPad drag is capped at 66 pt (0.26 s instead of 0.61 s, the iPhone Pro Max drag) and the
    /// hold is 1 s instead of 0.3 s, so a late burst has to swallow far more before the lift looks like a flick. iPhone
    /// start, end and velocity are unchanged (15 % ≤ 66 pt); only the hold is longer.
    @MainActor
    private func cancelledEdgeSwipe(_ app: XCUIApplication) {
        let maxTravel: CGFloat = 66
        let hold: TimeInterval = 1.0
        let middle: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        let start: XCUICoordinate = middle.withOffset(CGVector(dx: 2, dy: 0))
        let end: XCUICoordinate = middle.withOffset(CGVector(dx: min(app.frame.width * 0.15, maxTravel), dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity.slow,
                    thenHoldForDuration: hold)
    }

    /// After a pop to the root: waits (5 s) until the probe `identifier` reports the first empty path (`n=1`) with the
    /// bar-visible height `barHeight` again, then checks the probe's own record (`NavProbeRecord.popProblem`): the pop
    /// happened after `tappedAt`, the bar height is in the record (`h`, and the last point of the `ev` changes plus the
    /// pop sample), it settled within `UITestSupport.popSettleBudgetMilliseconds` of the path becoming empty, and no
    /// height above `barHeight` was recorded at or after `tappedAt` (no grow-then-shrink; for a root that draws under
    /// the bar, `rootDrawsUnderBar`, at or after the path became empty, see `popProblem`). Finally the tab bar is on
    /// screen.
    @MainActor
    private func checkPop(_ app: XCUIApplication, _ identifier: String, barHeight: String, tappedAt: Int,
                          rootDrawsUnderBar: Bool = false) {
        let prefix: String = "n=1 h=" + barHeight + " "
        let predicate = NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", identifier, prefix)
        let match: XCUIElement = app.descendants(matching: .any).matching(predicate).firstMatch
        if !match.waitForExistence(timeout: 5) {
            let probeElement: XCUIElement = element(app, identifier)
            let shown: String = probeElement.exists ? probeElement.label : "(no element)"
            XCTFail(identifier + " did not settle at '" + prefix + "' after the pop: '" + shown + "'")
            return
        }
        let label: String = match.label
        // Fix-review M1: strict parse, then the probe's own record must show the pop and the bar (`popProblem`).
        guard let record = NavProbeRecord.parse(label), let bar = Double(barHeight) else {
            XCTFail(identifier + " label is not a well-formed nav probe label: '" + label + "'")
            return
        }
        if let problem = record.popProblem(barHeight: bar, tappedAt: tappedAt,
                                           budget: UITestSupport.popSettleBudgetMilliseconds,
                                           slack: UITestSupport.probeHeightSlack,
                                           rootDrawsUnderBar: rootDrawsUnderBar) {
            XCTFail(identifier + ": " + problem + ": '" + label + "'")
        }
        XCTAssertTrue(tabBarShown(app), identifier + ": no tab bar after the pop")
    }

    /// Waits (5 s) until the clock probe `identifier` has a label starting with `prefix` (`UITestSupport.probeRunning`
    /// / `probePaused`) and returns that label; fails the test otherwise.
    @MainActor
    private func probe(_ app: XCUIApplication, _ identifier: String, prefix: String) -> String {
        let predicate = NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", identifier, prefix)
        let match: XCUIElement = app.descendants(matching: .any).matching(predicate).firstMatch
        if !match.waitForExistence(timeout: 5) {
            let probeElement: XCUIElement = element(app, identifier)
            let shown: String = probeElement.exists ? probeElement.label : "(no element)"
            XCTFail(identifier + " label does not start with '" + prefix + "': '" + shown + "'")
            return shown
        }
        return match.label
    }

    /// The integer field `key` of a clock probe label; fails the test (and returns -1) if it is missing.
    @MainActor
    private func probeValue(_ label: String, _ key: String) -> Int {
        guard let value = UITestSupport.probeField(label, key) else {
            XCTFail("clock probe label has no " + key + "=<int>: '" + label + "'")
            return -1
        }
        return value
    }

    /// Seconds shown by `game_timer`; fails the test (and returns 0) if the label is not a time.
    @MainActor
    private func timerSeconds(_ app: XCUIApplication) -> Int {
        let text: String = waitFor(app, "game_timer").label
        guard let seconds = UITestSupport.timerSeconds(text) else {
            XCTFail("game_timer label is not mm:ss: '" + text + "'")
            return 0
        }
        return seconds
    }

    /// Lets `seconds` pass (the clock checks of `test17`).
    @MainActor
    private func pauseFor(_ seconds: TimeInterval) {
        let never = XCTestExpectation(description: "pause")
        _ = XCTWaiter().wait(for: [never], timeout: seconds)
    }

    /// Waits for the switch with `identifier` and fails unless it is on (APP-18 review N4): the switch is queried
    /// by identifier as a switch (else a switch inside the element with that identifier, else that element), and its
    /// value may be the string "1" / "true" / "on" or a number. Read once more after 1 s if it was not on yet.
    @MainActor
    private func waitForSwitchOn(_ app: XCUIApplication, _ identifier: String, timeout: TimeInterval) {
        let typed: XCUIElement = app.switches.matching(identifier: identifier).firstMatch
        var toggle: XCUIElement = typed
        if !typed.waitForExistence(timeout: timeout) {
            let wrapper: XCUIElement = waitFor(app, identifier)
            let inner: XCUIElement = wrapper.switches.firstMatch
            toggle = inner.exists ? inner : wrapper
        }
        if ScreenshotTests.isSwitchOn(toggle.value) {
            return
        }
        pauseFor(1)
        let value: Any? = toggle.value
        XCTAssertTrue(ScreenshotTests.isSwitchOn(value), identifier + " is not on: " + String(describing: value))
    }

    /// A switch's accessibility value as on / off: "1", "true", "on" (any case) or a non-zero number is on.
    private static func isSwitchOn(_ value: Any?) -> Bool {
        if let number = value as? NSNumber {
            return number.intValue != 0
        }
        if let text = value as? String {
            let normalized: String = text.trimmingCharacters(in: CharacterSet.whitespaces).lowercased()
            return normalized == "1" || normalized == "true" || normalized == "on"
        }
        return false
    }

    /// Waits until the element's accessibility value differs from `old`; fails the test otherwise.
    @MainActor
    private func waitForValue(_ app: XCUIApplication, _ identifier: String, differentFrom old: String) {
        let el: XCUIElement = element(app, identifier)
        let predicate = NSPredicate(format: "value != %@", old)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: 5)
        if result != XCTWaiter.Result.completed {
            let shown: String = (el.value as? String) ?? ""
            XCTFail(identifier + " value did not change from '" + old + "': '" + shown + "'")
        }
    }

    /// Waits until the element's accessibility value equals `text`; fails the test otherwise.
    @MainActor
    private func waitForValue(_ app: XCUIApplication, _ identifier: String, equalTo text: String,
                              timeout: TimeInterval) {
        let el: XCUIElement = element(app, identifier)
        let predicate = NSPredicate(format: "value == %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        if result != XCTWaiter.Result.completed {
            let shown: String = (el.value as? String) ?? ""
            XCTFail(identifier + " value is not '" + text + "': '" + shown + "'")
        }
    }

    /// Waits until the element's label contains `text`; fails the test otherwise.
    @MainActor
    private func waitForLabel(_ app: XCUIApplication, _ identifier: String, containing text: String) {
        let predicate = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, text)
        let match: XCUIElement = app.descendants(matching: .any).matching(predicate).firstMatch
        if !match.waitForExistence(timeout: UITestSupport.defaultTimeout) {
            let shown: String = element(app, identifier).label
            XCTFail(identifier + " label lacks '" + text + "': '" + shown + "'")
        }
    }

    /// Waits until the element's label no longer contains `text` (APP-19: ⏭ or ✓ moved to the next digit's card);
    /// fails the test otherwise.
    @MainActor
    private func waitForLabelGone(_ app: XCUIApplication, _ identifier: String, containing text: String) {
        let el: XCUIElement = element(app, identifier)
        let predicate = NSPredicate(format: "NOT (label CONTAINS %@)", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: UITestSupport.defaultTimeout)
        if result != XCTWaiter.Result.completed {
            XCTFail(identifier + " label still contains '" + text + "': '" + el.label + "'")
        }
    }

    /// Scrolls the lazy 「教学」 list down (short slow drags, at most 8) until the row exists and is hittable; on an
    /// iPhone also fully above the floating tab bar (teach E5).
    @MainActor
    private func revealListRow(_ app: XCUIApplication, _ identifier: String) {
        let row: XCUIElement = element(app, identifier)
        for _ in 0..<8 {
            if row.exists && row.isHittable && (isPad || row.frame.maxY <= tabBarTop(app) - 2) {
                return
            }
            listDrag(app, from: 0.75, to: 0.4)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), identifier + " does not exist")
        XCTAssertTrue(row.isHittable, identifier + " is not hittable")
    }

    /// 「更多」: the 「隐私政策」 and 「技术支持」 rows (`settings_privacy`, `settings_support`) must exist and be
    /// in view for the `13-more` shots. The form is lazy, so a row below the screen may not exist yet: while
    /// 技术支持 is missing, not hittable or (iPhone) under the floating tab bar, at most 2 slow drags near the left
    /// edge (clear of the segmented 外观 picker) scroll the form up. Nothing is tapped: the rows open the browser.
    @MainActor
    private func revealSettingsLinks(_ app: XCUIApplication) {
        let support: XCUIElement = element(app, "settings_support")
        for _ in 0..<2 {
            if support.waitForExistence(timeout: 3) && support.isHittable
                && (isPad || support.frame.maxY <= tabBarTop(app) + 1) {
                break
            }
            let start: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.7))
            let end: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity.slow,
                        thenHoldForDuration: 0.1)
        }
        waitFor(app, "settings_privacy")
        waitFor(app, "settings_support")
        XCTAssertTrue(support.isHittable, "settings_support is not hittable")
    }

    /// Scrolls the 「教学」 list back to its top (the first row hittable; at most 8 drags).
    @MainActor
    private func scrollListToTop(_ app: XCUIApplication) {
        let first: XCUIElement = element(app, "learn_lesson_rules")
        for _ in 0..<8 {
            if first.exists && first.isHittable {
                return
            }
            listDrag(app, from: 0.3, to: 0.8)
        }
    }

    /// One slow vertical drag on the screen between two normalised heights (no fling).
    @MainActor
    private func listDrag(_ app: XCUIApplication, from: CGFloat, to: CGFloat) {
        let start: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
        let end: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity.slow,
                    thenHoldForDuration: 0.1)
    }

    /// Top edge of the tab bar: the tab bar element, else the 「记录」 tab button (see `tapTab`).
    @MainActor
    private func tabBarTop(_ app: XCUIApplication) -> CGFloat {
        let bar: XCUIElement = app.tabBars.firstMatch
        if bar.exists {
            return bar.frame.minY
        }
        return element(app, "tab_history").frame.minY
    }
}

/// The title of a root tab on iPhone as it was on the screen (`readRootTitle`).
private struct RootTitle {
    /// The navigation bar and VoiceOver's frame of the title.
    let bar: CGRect
    let frame: CGRect
    /// The upper and the lower edge of the glyphs, and how far their middle lies below the status bar.
    let ink: (top: CGFloat, bottom: CGFloat)
    let middle: CGFloat
    /// The numbers, for the log and the failure messages.
    let line: String
    /// The screen they were read from.
    let pixels: ScreenPixels
}
