import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// APP-18 (PLAN-idle-hint §9.1, amended by PLAN-explain-flow-v2 §7.3): the idle hint. Every input is activity; showing
/// a hint counts as nothing; a tap is 提示 (sticky `assisted`), opening card 0 of the preloaded explanation; only
/// 「填入」 counts a hint; paper mode flashes nothing. Real traces of the UI fixtures (`classic-idle`: r2c2 7;
/// `classic-progress`: the wrong 5 at r5c2) on a hermetic `AppModel`. Placement numbers: orch
/// scratch/app18/placement.py (the `GameMetrics` port).
final class IdleHintTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    @MainActor
    private static func makeApp(idleSeconds: Double? = 3, runClock: Bool = false) -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        config.idleHintSeconds = idleSeconds
        config.runClock = runClock
        return AppModel(config: config)
    }

    /// Makes the countdown run and fires it as if its deadline had passed long ago.
    @MainActor
    private static func show(_ game: GameModel) async {
        game.setIdleEligible(true, at: Date())
        await game.idleFire(now: Date().addingTimeInterval(10_000))
    }

    // MARK: - Countdown wake (APP-18 re-review 3 R4-3)

    func testRemainingWait() {
        let due: Date = Date(timeIntervalSinceReferenceDate: 1_000)
        XCTAssertNil(IdleWake.remainingWait(deadline: nil, now: due), "no deadline: nothing to wait for")
        XCTAssertEqual(IdleWake.remainingWait(deadline: due, now: due), 0)
        XCTAssertEqual(IdleWake.remainingWait(deadline: due, now: due.addingTimeInterval(5)), 0)
        let early: TimeInterval? = IdleWake.remainingWait(deadline: due, now: due.addingTimeInterval(-60))
        XCTAssertEqual(early ?? -1, 60 + IdleWake.margin, accuracy: 0.000_1)
    }

    /// The task's relative sleep ended, but the wall clock was set back meanwhile, so the deadline is still ahead:
    /// `idleFire` shows nothing, the countdown keeps its deadline, and the task sleeps the rest (`remainingWait`)
    /// instead of ending without a wakeup; at the deadline the hint shows.
    @MainActor
    func testEarlyWakeReArmsTheCountdown() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertTrue(game.reportIdleEligibility(true, cancelled: false, at: Date()))
        guard let due = game.idleDeadline else {
            XCTFail("no deadline")
            return
        }
        let early: Date = due.addingTimeInterval(-1)
        await game.idleFire(now: early)
        XCTAssertNil(game.idleHint, "not due yet by the wall clock")
        XCTAssertEqual(game.idleDeadline, due, "the countdown keeps its deadline")
        let again: TimeInterval? = IdleWake.remainingWait(deadline: game.idleDeadline, now: early)
        XCTAssertEqual(again ?? -1, 1 + IdleWake.margin, accuracy: 0.000_1, "the task sleeps again")
        let late: Date = due.addingTimeInterval(IdleWake.margin)
        XCTAssertEqual(IdleWake.remainingWait(deadline: game.idleDeadline, now: late), 0)
        await game.idleFire(now: late)
        XCTAssertNotNil(game.idleHint, "at the deadline the hint shows")
    }

    /// A scripted wall clock for `IdleWake.drive`: hands out `dates` in order (the last one again once they run out)
    /// and records every sample and every sleep.
    private final class WakeScript {
        let dates: [Date]
        var samples: Int = 0
        var sleeps: [TimeInterval] = []

        init(_ dates: [Date]) {
            self.dates = dates
        }

        func now() -> Date {
            let index: Int = min(samples, dates.count - 1)
            samples += 1
            return dates[index]
        }
    }

    /// APP-18 re-review 4 R5-3: the due check and `idleFire` share one sampled date. The clock is due at the first
    /// sample and set back before any second one: `drive` fires with the due sample (the hint shows) and samples once.
    /// Sampling again for `idleFire` would pass the earlier date, `idleFire` would refuse it and the task would end with
    /// no hint.
    @MainActor
    func testDriveFiresWithTheSampledDate() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertTrue(game.reportIdleEligibility(true, cancelled: false, at: Date()))
        guard let due = game.idleDeadline else {
            XCTFail("no deadline")
            return
        }
        let script: WakeScript = WakeScript([due.addingTimeInterval(IdleWake.margin), due.addingTimeInterval(-1)])
        await IdleWake.drive(game, now: { () -> Date in
            return script.now()
        }, sleep: { (wait: TimeInterval) async -> Void in
            script.sleeps.append(wait)
        })
        XCTAssertEqual(script.samples, 1, "one sample for the due check and idleFire")
        XCTAssertEqual(script.sleeps.count, 0)
        XCTAssertNotNil(game.idleHint, "fired with the due sample")
        XCTAssertNil(game.idleDeadline)
    }

    /// APP-18 re-review 3 R4-3 through the loop itself: the sleep ends early by the wall clock (set back meanwhile), so
    /// `drive` measures the rest again and sleeps again; at the deadline it fires. Without the re-arm it would fire at
    /// the early sample, show nothing and end.
    @MainActor
    func testDriveReArmsAfterAnEarlyWake() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertTrue(game.reportIdleEligibility(true, cancelled: false, at: Date()))
        guard let due = game.idleDeadline else {
            XCTFail("no deadline")
            return
        }
        let script: WakeScript = WakeScript([due.addingTimeInterval(-60), due.addingTimeInterval(-1),
                                             due.addingTimeInterval(IdleWake.margin)])
        await IdleWake.drive(game, now: { () -> Date in
            return script.now()
        }, sleep: { (wait: TimeInterval) async -> Void in
            script.sleeps.append(wait)
        })
        XCTAssertEqual(script.samples, 3)
        XCTAssertEqual(script.sleeps.count, 2)
        XCTAssertEqual(script.sleeps.first ?? -1, 60 + IdleWake.margin, accuracy: 0.000_1)
        XCTAssertEqual(script.sleeps.last ?? -1, 1 + IdleWake.margin, accuracy: 0.000_1)
        XCTAssertNotNil(game.idleHint, "at the deadline the hint shows")
    }

    /// No deadline (not eligible): `drive` ends at once without sleeping or firing.
    @MainActor
    func testDriveWithoutDeadlineEnds() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertNil(game.idleDeadline)
        let script: WakeScript = WakeScript([Date().addingTimeInterval(10_000)])
        await IdleWake.drive(game, now: { () -> Date in
            return script.now()
        }, sleep: { (wait: TimeInterval) async -> Void in
            script.sleeps.append(wait)
        })
        XCTAssertEqual(script.samples, 1)
        XCTAssertEqual(script.sleeps.count, 0)
        XCTAssertNil(game.idleHint)
    }

    // MARK: - Content and accounting

    @MainActor
    func testShowingCountsNothing() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertEqual(game.idleTimer.delay, 3)
        await IdleHintTests.show(game)
        guard let shown = game.idleHint else {
            XCTFail("no idle hint")
            return
        }
        XCTAssertEqual(shown.hint, NextHint.placement(step: 0, cell: 10, digit: 7))
        XCTAssertEqual(shown.flash, [10])
        XCTAssertNotNil(shown.preloaded)
        XCTAssertEqual(shown.values, game.state.cells.map { (c: CellState) -> UInt8 in c.value })
        XCTAssertEqual(shown.serial, 1)
        XCTAssertNil(game.idleDeadline, "one hint per quiet stretch")
        XCTAssertFalse(game.assisted)
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertFalse(game.snapshot().isAssisted)
        XCTAssertNil(game.explain)
        XCTAssertEqual(game.state.cells[10].value, 0, "the hint never fills the cell")
        // Firing again while one shows changes nothing.
        await game.idleFire(now: Date().addingTimeInterval(20_000))
        XCTAssertEqual(game.idleHint?.serial, 1)
        // Escape: activity, nothing counted.
        game.dismissIdleHint()
        XCTAssertNil(game.idleHint)
        XCTAssertFalse(game.assisted)
        XCTAssertNotNil(game.idleDeadline)
    }

    @MainActor
    func testTapIsHintAndOpensCardZero() async {
        L10n.use(language: "zh-Hans")
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        await IdleHintTests.show(game)
        XCTAssertNotNil(game.idleHint)
        game.openIdleHint()
        XCTAssertNil(game.idleHint)
        XCTAssertTrue(game.assisted)
        XCTAssertTrue(game.snapshot().isAssisted)
        XCTAssertEqual(game.state.hintsUsed, 0)
        guard let explain = game.explain else {
            XCTFail("explain did not open")
            return
        }
        // Preloaded: no spinner, card 0, the hint's cell.
        XCTAssertFalse(explain.isLoading)
        // APP-18 review N1: the panel mounts already loaded and announces card 0 once.
        XCTAssertTrue(explain.claimAnnouncement())
        XCTAssertFalse(explain.claimAnnouncement())
        XCTAssertEqual(explain.position, 0)
        XCTAssertEqual(explain.currentCard, ExplainCard.step(chapter: 0, step: 0, ordinal: 1, count: 1))
        XCTAssertEqual(explain.chapterTarget, CellDigit(cell: 10, digit: 7))
        XCTAssertNil(explain.counter)
        XCTAssertTrue(explain.sentence.contains("第 2 行第 2 列"))
        // load() has nothing to do.
        await explain.load()
        XCTAssertEqual(explain.position, 0)
        XCTAssertEqual(game.explainApplyCell, 10)
        game.applyExplainedStep()
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertEqual(game.state.cells[10].value, 7)
        // Explain open: not eligible, nothing fires.
        await IdleHintTests.show(game)
        XCTAssertNil(game.idleHint)
    }

    /// What a relaunch reads back from disk for `slot` (a new `AppModel` on the same directory; review fixes).
    @MainActor
    private static func savedSlot(_ slot: String, config: UITestConfig, store: FileStore) -> SaveGame? {
        let reopened: AppModel = AppModel(config: config, files: FileStore(directory: store.directory))
        return reopened.loadSave(slot)
    }

    /// APP-18 review N5: the accounting on the save path. `classic-idle` as a recording fixture (`-uitest-record 1`:
    /// it saves like a real game) in a temporary store; the slot is read back from disk, and the store's write count
    /// of the slot's file shows which action wrote it. Showing and dismissing the capsule write nothing (checked right
    /// after each, before any explicit save) and count nothing; the tap is 提示 (sticky `assisted`, saved at once,
    /// `hintsUsed` unchanged); 「填入」 counts one hint.
    @MainActor
    func testAccountingOnTheSavedSlot() async {
        let store: FileStore = FileStore.temporary()
        var config = UITestConfig()
        config.isUITest = true
        config.idleHintSeconds = 3
        config.recordFixtures = true
        let app: AppModel = AppModel(config: config, files: store)
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertTrue(game.persists)
        let slot: String = SaveSlot.key(for: game.request)
        let file: String = SaveSlot.fileName(slot)
        game.save()
        let baselineWrites: Int = store.writeCounts[file] ?? 0
        XCTAssertGreaterThan(baselineWrites, 0, "the baseline save did not write the slot")
        guard let baseline = IdleHintTests.savedSlot(slot, config: config, store: store) else {
            XCTFail("the recording fixture did not save")
            return
        }
        XCTAssertEqual(baseline.state.hintsUsed, 0)
        XCTAssertFalse(baseline.isAssisted)
        XCTAssertEqual(baseline.state.cells[10].value, 0)

        // Show, then dismiss (VoiceOver escape): neither writes the slot; then an explicit save writes exactly what the
        // player did: nothing counted.
        await IdleHintTests.show(game)
        XCTAssertNotNil(game.idleHint)
        XCTAssertEqual(store.writeCounts[file] ?? 0, baselineWrites, "showing the capsule wrote the slot")
        let afterShow: SaveGame? = IdleHintTests.savedSlot(slot, config: config, store: store)
        XCTAssertEqual(afterShow?.state.hintsUsed, 0)
        XCTAssertEqual(afterShow?.isAssisted, false)
        game.dismissIdleHint()
        XCTAssertNil(game.idleHint)
        XCTAssertEqual(store.writeCounts[file] ?? 0, baselineWrites, "dismissing the capsule wrote the slot")
        game.save()
        let afterDismiss: SaveGame? = IdleHintTests.savedSlot(slot, config: config, store: store)
        XCTAssertEqual(afterDismiss?.state.hintsUsed, 0)
        XCTAssertEqual(afterDismiss?.isAssisted, false)
        XCTAssertEqual(afterDismiss?.state.cells[10].value, 0, "the hint never fills the cell")

        // The tap = 提示: assisted is saved at once (no explicit save here), no hint counted.
        await IdleHintTests.show(game)
        XCTAssertNotNil(game.idleHint)
        let beforeTap: Int = store.writeCounts[file] ?? 0
        game.openIdleHint()
        XCTAssertGreaterThan(store.writeCounts[file] ?? 0, beforeTap, "the tap (提示) must save at once")
        XCTAssertNotNil(game.explain)
        let afterTap: SaveGame? = IdleHintTests.savedSlot(slot, config: config, store: store)
        XCTAssertEqual(afterTap?.isAssisted, true)
        XCTAssertEqual(afterTap?.state.hintsUsed, 0)
        XCTAssertEqual(afterTap?.state.cells[10].value, 0)

        // 「填入」: one hint, saved.
        XCTAssertEqual(game.explainApplyCell, 10)
        game.applyExplainedStep()
        let afterApply: SaveGame? = IdleHintTests.savedSlot(slot, config: config, store: store)
        XCTAssertEqual(afterApply?.state.hintsUsed, 1)
        XCTAssertEqual(afterApply?.state.cells[10].value, 7)
        XCTAssertEqual(afterApply?.isAssisted, true)
    }

    @MainActor
    func testPreloadOnlyForTheSameBoard() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        await IdleHintTests.show(game)
        guard let shown = game.idleHint, let data = shown.preloaded else {
            XCTFail("no preloaded idle hint")
            return
        }
        var other: [UInt8] = shown.values
        other[10] = 7
        game.openExplain(focus: nil, preloaded: (data: data, values: other))
        guard let explain = game.explain else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertTrue(explain.isLoading, "stale preloaded data must not be used")
        await explain.load()
        XCTAssertEqual(explain.chapterTarget, CellDigit(cell: 10, digit: 7))
    }

    @MainActor
    func testMistakesFlashOnlyWithErrorHighlight() async {
        L10n.use(language: "zh-Hans")
        let app: AppModel = IdleHintTests.makeApp()
        app.settings.setHighlightErrors(true)
        let game: GameModel = UITestFixtures.classicProgress(app: app)
        await IdleHintTests.show(game)
        XCTAssertEqual(game.idleHint?.hint, NextHint.mistakes([37]))
        XCTAssertEqual(game.idleHint?.flash, [37])
        XCTAssertNil(game.idleHint?.preloaded)

        let paperApp: AppModel = IdleHintTests.makeApp()
        paperApp.settings.setHighlightErrors(false)
        let paper: GameModel = UITestFixtures.classicProgress(app: paperApp)
        await IdleHintTests.show(paper)
        guard let shown = paper.idleHint else {
            XCTFail("no idle hint in paper mode")
            return
        }
        XCTAssertEqual(shown.hint, NextHint.mistakes([37]))
        XCTAssertEqual(shown.flash, [], "paper mode never shows where the mistake is")
        XCTAssertEqual(IdleHintCopy.text(shown.hint, voice: S.ExplainVoice.visible), "还有错误")
        paper.openIdleHint()
        XCTAssertTrue(paper.assisted)
        guard let explain = paper.explain else {
            XCTFail("explain did not open")
            return
        }
        await explain.load()
        XCTAssertTrue(explain.isMistakeCard)
        XCTAssertEqual(explain.position, 0)
    }

    func testFlashCells() {
        XCTAssertEqual(IdleHintState.flashCells(NextHint.placement(step: 3, cell: 33, digit: 5), highlightErrors: false),
                       [33])
        XCTAssertEqual(IdleHintState.flashCells(NextHint.mistakes([4, 37]), highlightErrors: true), [4, 37])
        XCTAssertEqual(IdleHintState.flashCells(NextHint.mistakes([4, 37]), highlightErrors: false), [])
        XCTAssertEqual(IdleHintState.flashCells(NextHint.none, highlightErrors: true), [])
    }

    // MARK: - Activity and eligibility

    @MainActor
    func testEveryInputIsActivity() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        // The fixture's selection is r5c4 (index 39): retapping it is the no-op input (APP-18 review R2).
        XCTAssertEqual(game.selected, 39)
        let inputs: [(String, @MainActor (GameModel) -> Void)] = [
            ("select same cell", { (g: GameModel) -> Void in g.select(39) }),
            ("select", { (g: GameModel) -> Void in g.select(10) }),
            ("note mode", { (g: GameModel) -> Void in g.toggleNotes() }),
            ("note", { (g: GameModel) -> Void in g.input(digit: 3) }),
            ("note mode off", { (g: GameModel) -> Void in g.toggleNotes() }),
            ("digit", { (g: GameModel) -> Void in g.input(digit: 7) }),
            ("erase", { (g: GameModel) -> Void in g.erase() }),
            ("undo", { (g: GameModel) -> Void in g.undo() }),
            ("auto notes", { (g: GameModel) -> Void in g.autoNotes() }),
            ("restart", { (g: GameModel) -> Void in g.restart() }),
        ]
        for (name, action) in inputs {
            await IdleHintTests.show(game)
            XCTAssertNotNil(game.idleHint, name + ": no hint before the input")
            let before: Int = game.idleSerial
            action(game)
            XCTAssertGreaterThan(game.idleSerial, before, name)
            XCTAssertNil(game.idleHint, name + " did not hide the hint")
            XCTAssertNotNil(game.idleDeadline, name + " did not start a new quiet stretch")
            XCTAssertFalse(game.assisted, name)
        }
        // An input that its guard rejects is activity too (a digit with nothing selected after restart).
        let before: Int = game.idleSerial
        game.input(digit: 5)
        XCTAssertGreaterThan(game.idleSerial, before)
    }

    /// APP-18 D1, re-review R3: every explain key is activity, before its guard: ◀ ▶ ⏭ (through `GameModel`), ✓ (also
    /// when rejected on the mistake card), 「教学 ›」, 「从头讲」 and ✕.
    @MainActor
    func testExplainKeysAreActivity() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicProgress(app: app)
        game.openExplain()
        guard let explain = game.explain else {
            XCTFail("explain did not open")
            return
        }
        await explain.load()
        XCTAssertTrue(explain.isMistakeCard)
        XCTAssertNil(game.explainApplyCell)
        let wrongDigit: UInt8 = game.state.cells[37].value

        var before: Int = game.idleSerial
        game.applyExplainedStep()
        XCTAssertGreaterThan(game.idleSerial, before, "a rejected ✓")
        XCTAssertEqual(game.state.hintsUsed, 0)
        XCTAssertEqual(game.state.cells[37].value, wrongDigit)
        XCTAssertEqual(explain.position, 0)

        before = game.idleSerial
        game.explainGoForward()
        XCTAssertGreaterThan(game.idleSerial, before, "▶")
        XCTAssertEqual(explain.position, 1)

        before = game.idleSerial
        game.explainGoBack()
        XCTAssertGreaterThan(game.idleSerial, before, "◀")
        XCTAssertEqual(explain.position, 0)

        before = game.idleSerial
        game.explainNextDigit()
        XCTAssertGreaterThan(game.idleSerial, before, "⏭")
        XCTAssertEqual(explain.chapterIndex, 0)

        before = game.idleSerial
        game.applyExplainedStep()
        XCTAssertGreaterThan(game.idleSerial, before, "✓")
        XCTAssertEqual(game.state.hintsUsed, 1)

        before = game.idleSerial
        game.openExplainLesson()
        XCTAssertGreaterThan(game.idleSerial, before, "教学")

        before = game.idleSerial
        game.toggleExplainSource()
        XCTAssertGreaterThan(game.idleSerial, before, "从头讲")

        before = game.idleSerial
        game.closeExplain()
        XCTAssertGreaterThan(game.idleSerial, before, "✕")
        XCTAssertNil(game.explain)
        XCTAssertNil(game.explainLesson)
    }

    @MainActor
    func testLosingEligibilityHidesAndRegainingRestarts() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        await IdleHintTests.show(game)
        XCTAssertNotNil(game.idleHint)
        game.setIdleEligible(false, at: Date())
        XCTAssertNil(game.idleHint)
        XCTAssertNil(game.idleDeadline)
        await game.idleFire(now: Date().addingTimeInterval(10_000))
        XCTAssertNil(game.idleHint, "nothing fires while not eligible")
        let back: Date = Date()
        game.setIdleEligible(true, at: back)
        XCTAssertEqual(game.idleDeadline, back.addingTimeInterval(3))
        await game.idleFire(now: back.addingTimeInterval(1))
        XCTAssertNil(game.idleHint, "not due yet")
        await game.idleFire(now: back.addingTimeInterval(3))
        XCTAssertEqual(game.idleHint?.serial, 2)
    }

    /// APP-18 review B1 through the entry points `IdleHintHost` calls: leaving the game screen
    /// (`idleScreenDisappeared`, from `onDisappear`) hides a shown capsule and drops the running countdown at once, so
    /// an overdue deadline cannot fire on return; coming back starts a fresh one. A cancelled task
    /// (`reportIdleEligibility(_:cancelled:at:)`, from `run`) reports nothing in either direction, so a late one can
    /// neither clear nor restart the newer countdown (re-review B1).
    @MainActor
    func testLeavingDuringCountdownDropsTheDeadline() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        XCTAssertFalse(game.idleScreenVisible)
        game.idleScreenAppeared()
        XCTAssertTrue(game.idleScreenVisible)
        let start: Date = Date()
        XCTAssertTrue(game.reportIdleEligibility(true, cancelled: false, at: start))
        XCTAssertEqual(game.idleDeadline, start.addingTimeInterval(3))
        game.idleScreenDisappeared(at: start.addingTimeInterval(1))
        XCTAssertFalse(game.idleScreenVisible)
        XCTAssertNil(game.idleDeadline)
        XCTAssertNil(game.idleHint)
        await game.idleFire(now: start.addingTimeInterval(10_000))
        XCTAssertNil(game.idleHint, "an overdue countdown of a left screen must not fire")

        game.idleScreenAppeared()
        let back: Date = start.addingTimeInterval(500)
        XCTAssertTrue(game.reportIdleEligibility(true, cancelled: false, at: back))
        XCTAssertEqual(game.idleDeadline, back.addingTimeInterval(3), "a fresh countdown, not the old deadline")
        XCTAssertFalse(game.idleTimer.isDue(at: back.addingTimeInterval(1)))
        // A cancelled task of an older key that starts late reports nothing.
        XCTAssertFalse(game.reportIdleEligibility(false, cancelled: true, at: back.addingTimeInterval(1)))
        XCTAssertEqual(game.idleDeadline, back.addingTimeInterval(3), "a cancelled loss cleared the newer countdown")
        XCTAssertFalse(game.reportIdleEligibility(true, cancelled: true, at: back.addingTimeInterval(2)))
        XCTAssertEqual(game.idleDeadline, back.addingTimeInterval(3), "a cancelled gain restarted the countdown")
        // An uncancelled loss still stops it.
        XCTAssertFalse(game.reportIdleEligibility(false, cancelled: false, at: back.addingTimeInterval(2)))
        XCTAssertNil(game.idleDeadline)

        // A shown capsule goes with the screen.
        game.idleScreenAppeared()
        await IdleHintTests.show(game)
        XCTAssertNotNil(game.idleHint)
        game.idleScreenDisappeared(at: Date())
        XCTAssertNil(game.idleHint)
        XCTAssertNil(game.idleDeadline)
    }

    /// APP-18 re-review B1: presenting the lesson sheet may make the game screen disappear without a matching
    /// appearance on dismissal. The dismissal (`lessonSheetDismissed`, from the sheet's `onDismiss`) marks the screen
    /// visible again only while this game is still the active destination; explain mode is still open then, so the
    /// gate stays closed (no capsule) until ✕.
    @MainActor
    func testLessonDismissalRestoresVisibility() async {
        let app: AppModel = IdleHintTests.makeApp()
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        game.idleScreenAppeared()
        game.openExplain()
        guard let explain = game.explain else {
            XCTFail("explain did not open")
            return
        }
        await explain.load()
        game.openExplainLesson()
        game.idleScreenDisappeared(at: Date())
        XCTAssertFalse(game.idleScreenVisible)

        game.lessonSheetDismissed(isActiveDestination: false, sceneActive: true)
        XCTAssertNil(game.explainLesson)
        XCTAssertFalse(game.idleScreenVisible, "left for another screen: stays invisible")
        game.lessonSheetDismissed(isActiveDestination: true, sceneActive: true)
        XCTAssertTrue(game.idleScreenVisible, "back on this game: visible again")

        let whileExplaining: Bool = IdleHintGate.isEligible(
            setting: true, isUITest: true, uiTestSeconds: 3, sceneActive: true, visible: game.idleScreenVisible,
            explainOpen: game.explain != nil, lessonOpen: game.explainLesson != nil, dialogOpen: false,
            completed: game.isCompleted)
        XCTAssertFalse(whileExplaining, "explain is still open: no capsule")
        XCTAssertNotNil(game.explain)
        game.closeExplain()
        let afterClose: Bool = IdleHintGate.isEligible(
            setting: true, isUITest: true, uiTestSeconds: 3, sceneActive: true, visible: game.idleScreenVisible,
            explainOpen: game.explain != nil, lessonOpen: game.explainLesson != nil, dialogOpen: false,
            completed: game.isCompleted)
        XCTAssertTrue(afterClose, "✕ after the lesson: the countdown may run again")

        let launch: GameLaunch = GameLaunch.fixture("classic-idle")
        let game1: Route = Route.game(launch)
        XCTAssertTrue(GameModel.isActiveDestination(tab: AppTab.play, path: [game1], launch: launch))
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.learn, path: [game1], launch: launch))
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.play, path: [], launch: launch))
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.play,
                                                     path: [Route.infinite(GameMode.classic)], launch: launch))
    }

    /// APP-18 re-review 2 B1: the dismissal belongs to the game screen that presented the sheet. Only that game's own
    /// route on top (`isActiveDestination(tab:path:launch:)`) counts; any other game there does not.
    @MainActor
    func testActiveDestinationIsThisGame() {
        let mine: GameLaunch = GameLaunch.resume("main")
        let other: GameLaunch = GameLaunch.resume("inf-killer-easy")
        let fixture: GameLaunch = GameLaunch.fixture("classic-idle")
        let levels: Route = Route.levels(GameMode.classic, Preset.easy)
        XCTAssertTrue(GameModel.isActiveDestination(tab: AppTab.play, path: [Route.game(mine)], launch: mine))
        XCTAssertTrue(GameModel.isActiveDestination(tab: AppTab.play, path: [levels, Route.game(mine)], launch: mine))
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.play, path: [Route.game(other)], launch: mine),
                       "another game replaced this one")
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.play, path: [Route.game(fixture)], launch: mine))
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.play, path: [Route.game(mine), Route.game(other)],
                                                     launch: mine), "another game on top of this one")
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.play, path: [levels], launch: mine))
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.more, path: [Route.game(mine)], launch: mine))
        XCTAssertFalse(GameModel.isActiveDestination(tab: AppTab.play, path: [], launch: mine))
    }

    /// Opens explain mode and its lesson sheet on a game whose clock runs (`runClock`), as `GameView` would.
    @MainActor
    private static func gameWithLessonOpen() async -> GameModel? {
        let app: AppModel = IdleHintTests.makeApp(runClock: true)
        let game: GameModel = UITestFixtures.classicIdle(app: app)
        game.idleScreenAppeared()
        game.resume()
        game.openExplain()
        guard let explain = game.explain else { return nil }
        await explain.load()
        game.openExplainLesson()
        return game
    }

    /// APP-18 re-review 2 B1: game A's lesson sheet is dismissing while a mode quick action replaced A's route with
    /// game B. A's screen disappeared (`GameView.onDisappear` pauses, `IdleHintHost.onDisappear` hides); A's late
    /// `onDismiss` must neither mark A visible nor run A's clock, though the scene is active.
    @MainActor
    func testLessonDismissalWithAnotherGameOnTopKeepsThisGamePaused() async {
        guard let game = await IdleHintTests.gameWithLessonOpen() else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertNotNil(game.explainLesson)
        XCTAssertFalse(game.clock.isRunning, "the lesson sheet pauses the clock")
        let launchA: GameLaunch = GameLaunch.fixture("classic-idle")
        let launchB: GameLaunch = GameLaunch.resume("main")
        // The route is replaced; A's screen goes away.
        game.pause()
        game.idleScreenDisappeared(at: Date())
        let path: [Route] = [Route.game(launchB)]
        let destination: Bool = GameModel.isActiveDestination(tab: AppTab.play, path: path, launch: launchA)
        XCTAssertFalse(destination)
        game.lessonSheetDismissed(isActiveDestination: destination, sceneActive: true)
        XCTAssertNil(game.explainLesson)
        XCTAssertFalse(game.idleScreenVisible, "another game is on top: A stays invisible")
        XCTAssertFalse(game.clock.isRunning, "another game is on top: A's clock stays paused")
    }

    /// The sheet's own binding closes the lesson first, after another game replaced A's route but before A's screen
    /// went away, then `onDismiss`, then A's `onDisappear`: A's clock stays paused throughout, also for the moment
    /// between the binding and the later callbacks (APP-18 re-review 3 R4-1), and A ends up invisible.
    @MainActor
    func testLessonDismissalOffScreenPausesWhateverTheOrder() async {
        guard let game = await IdleHintTests.gameWithLessonOpen() else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertFalse(game.clock.isRunning, "the lesson sheet pauses the clock")
        let launchA: GameLaunch = GameLaunch.fixture("classic-idle")
        let other: [Route] = [Route.game(GameLaunch.resume("main"))]
        let destination: Bool = GameModel.isActiveDestination(tab: AppTab.play, path: other, launch: launchA)
        XCTAssertFalse(destination)
        // The binding (or the sheet's ✕, or a quick action) closes the lesson: the scene is active, A is off screen.
        game.closeLessonSheet(isActiveDestination: destination, sceneActive: true)
        XCTAssertNil(game.explainLesson)
        XCTAssertFalse(game.clock.isRunning, "binding first, another game on top: A's clock stays paused")
        XCTAssertTrue(game.idleScreenVisible, "A's screen has not reported its disappearance yet")
        game.lessonSheetDismissed(isActiveDestination: destination, sceneActive: true)
        XCTAssertFalse(game.clock.isRunning, "another game is on top: A's clock is paused")
        XCTAssertFalse(game.idleScreenVisible, "another game is on top: A is not visible")
        game.pause()
        game.idleScreenDisappeared(at: Date())
        XCTAssertFalse(game.clock.isRunning, "after A's disappearance: still paused")
        XCTAssertFalse(game.idleScreenVisible)
    }

    /// The binding closes the lesson on A's own route: the clock runs again only while the scene is active.
    @MainActor
    func testLessonBindingCloseOnThisGameResumesOnlyWhenActive() async {
        let launchA: GameLaunch = GameLaunch.fixture("classic-idle")
        let path: [Route] = [Route.game(launchA)]
        let destination: Bool = GameModel.isActiveDestination(tab: AppTab.play, path: path, launch: launchA)
        XCTAssertTrue(destination)
        guard let inactive = await IdleHintTests.gameWithLessonOpen() else {
            XCTFail("explain did not open")
            return
        }
        inactive.closeLessonSheet(isActiveDestination: destination, sceneActive: false)
        XCTAssertNil(inactive.explainLesson)
        XCTAssertFalse(inactive.clock.isRunning, "the scene is not active: the clock waits")
        guard let active = await IdleHintTests.gameWithLessonOpen() else {
            XCTFail("explain did not open")
            return
        }
        active.closeLessonSheet(isActiveDestination: destination, sceneActive: true)
        XCTAssertNil(active.explainLesson)
        XCTAssertTrue(active.clock.isRunning, "this game is on top and the scene is active: the clock runs again")
    }

    /// The normal case: A's own route is still on top, so the dismissal marks A visible and runs its clock again (only
    /// while the scene is active).
    @MainActor
    func testLessonDismissalWithThisGameOnTopResumes() async {
        guard let game = await IdleHintTests.gameWithLessonOpen() else {
            XCTFail("explain did not open")
            return
        }
        let launchA: GameLaunch = GameLaunch.fixture("classic-idle")
        // Presenting the sheet made A's screen disappear without a matching appearance (PLAN-e4 R9).
        game.pause()
        game.idleScreenDisappeared(at: Date())
        let path: [Route] = [Route.game(launchA)]
        let destination: Bool = GameModel.isActiveDestination(tab: AppTab.play, path: path, launch: launchA)
        XCTAssertTrue(destination)
        game.lessonSheetDismissed(isActiveDestination: destination, sceneActive: false)
        XCTAssertNil(game.explainLesson)
        XCTAssertTrue(game.idleScreenVisible, "this game is on top: visible again")
        XCTAssertFalse(game.clock.isRunning, "the scene is not active: the clock waits")
        game.lessonSheetDismissed(isActiveDestination: destination, sceneActive: true)
        XCTAssertTrue(game.idleScreenVisible)
        XCTAssertTrue(game.clock.isRunning, "this game is on top and the scene is active: the clock runs again")
    }

    /// APP-18 re-review 4 R5-2: the sheet's `onDismiss` on this game's own route, after the scene went inactive but
    /// before its `pause()` arrived (the clock's scene flag is still set): the clock must not run, not even until
    /// `pause()`; back to active it runs again.
    @MainActor
    func testLessonDismissalOnThisGameWithSceneInactiveBeforePause() async {
        let launchA: GameLaunch = GameLaunch.fixture("classic-idle")
        let path: [Route] = [Route.game(launchA)]
        let destination: Bool = GameModel.isActiveDestination(tab: AppTab.play, path: path, launch: launchA)
        XCTAssertTrue(destination)
        guard let game = await IdleHintTests.gameWithLessonOpen() else {
            XCTFail("explain did not open")
            return
        }
        XCTAssertFalse(game.clock.isRunning, "the lesson sheet pauses the clock")
        // No pause() yet: the scene phase is already inactive, the model has not heard of it.
        game.lessonSheetDismissed(isActiveDestination: destination, sceneActive: false)
        XCTAssertNil(game.explainLesson)
        XCTAssertTrue(game.idleScreenVisible, "this game is on top: visible again")
        XCTAssertFalse(game.clock.isRunning, "the scene is inactive: the clock stays paused before pause() arrives")
        game.pause()
        XCTAssertFalse(game.clock.isRunning)
        game.resume()
        XCTAssertTrue(game.clock.isRunning, "the scene is active again: the clock runs")
    }

    @MainActor
    func testDefaultDelayAndLaunchArgument() {
        XCTAssertEqual(UITestConfig(arguments: ["-uitest-idle-hint", "3"]).idleHintSeconds, 3)
        XCTAssertNil(UITestConfig(arguments: ["-uitest", "1"]).idleHintSeconds)
        XCTAssertNil(UITestConfig(arguments: ["-uitest-idle-hint", "soon"]).idleHintSeconds)
        XCTAssertNil(UITestConfig(arguments: ["-uitest-idle-hint", "-1"]).idleHintSeconds)
        // APP-18 re-review 2 F2: only finite delays within 0...3600 s reach the countdown's sleep.
        XCTAssertNil(UITestConfig(arguments: ["-uitest-idle-hint", "inf"]).idleHintSeconds)
        XCTAssertNil(UITestConfig(arguments: ["-uitest-idle-hint", "nan"]).idleHintSeconds)
        XCTAssertNil(UITestConfig(arguments: ["-uitest-idle-hint", "1e300"]).idleHintSeconds)
        XCTAssertNil(UITestConfig(arguments: ["-uitest-idle-hint", "3600.5"]).idleHintSeconds)
        XCTAssertEqual(UITestConfig(arguments: ["-uitest-idle-hint", "3600"]).idleHintSeconds, 3600)
        XCTAssertEqual(UITestConfig(arguments: ["-uitest-idle-hint", "0"]).idleHintSeconds, 0)
        XCTAssertEqual(UITestConfig(arguments: ["-uitest-idle-hint", "3"]).idleHintSeconds, 3)
        XCTAssertFalse(UITestConfig.isValidIdleHintSeconds(Double.infinity))
        XCTAssertFalse(UITestConfig.isValidIdleHintSeconds(Double.nan))
        XCTAssertFalse(UITestConfig.isValidIdleHintSeconds(-0.5))
        XCTAssertTrue(UITestConfig.isValidIdleHintSeconds(3))
        let app: AppModel = IdleHintTests.makeApp(idleSeconds: nil)
        XCTAssertEqual(UITestFixtures.classicIdle(app: app).idleTimer.delay, IdleHintTimer.defaultDelay)
        XCTAssertTrue(app.settings.idleHint, "自动提示 is on by default")
    }

    /// APP-18 re-review 2 F1: three pulses once per shown capsule, then the static 22 % fill. The sequence lives above
    /// the layout branches (`GameContent`), so rebuilding the board (a rotation, mid-pulse or after the pulses) reads
    /// the same level and a second start for the same serial never replays the pulses; a new serial does.
    func testFlashPulsesOncePerCapsule() {
        let rest: Double = HintFlashSequence.restLevel
        let low: Double = HintFlashSequence.lowLevel
        let high: Double = HintFlashSequence.highLevel
        XCTAssertEqual(rest, 0.22)
        var sequence: HintFlashSequence = HintFlashSequence()
        XCTAssertEqual(sequence.level(serial: 1, still: false), low, "before its sequence begins: the low frame")
        XCTAssertTrue(sequence.begin(serial: 1, still: false))
        XCTAssertEqual(sequence.level(serial: 1, still: false), low)
        var levels: [Double] = []
        var halves: Int = 0
        while sequence.advance(serial: 1) {
            halves += 1
            levels.append(sequence.level(serial: 1, still: false))
            XCTAssertLessThan(halves, 100, "the pulses never end")
            if halves >= 100 { break }
        }
        XCTAssertEqual(halves, 2 * HintFlashSequence.pulses)
        XCTAssertEqual(levels, [high, low, high, low, high, low])
        XCTAssertEqual(sequence.level(serial: 1, still: false), rest, "then the static fill")
        XCTAssertFalse(sequence.advance(serial: 1), "nothing repeats")

        // Rotation after the pulses: the rebuilt board reads the rest fill; a restarted task does not replay them.
        let finished: HintFlashSequence = sequence
        XCTAssertFalse(sequence.begin(serial: 1, still: false))
        XCTAssertEqual(sequence, finished)
        XCTAssertEqual(sequence.level(serial: 1, still: false), rest)

        // A new capsule pulses again.
        XCTAssertTrue(sequence.begin(serial: 2, still: false))
        XCTAssertEqual(sequence.level(serial: 2, still: false), low)
        XCTAssertTrue(sequence.advance(serial: 2))
        XCTAssertEqual(sequence.level(serial: 2, still: false), high)
        // Rotation mid-pulse: reading the level again changes nothing; a second start of the same serial goes to the
        // rest fill instead of starting over.
        XCTAssertEqual(sequence.level(serial: 2, still: false), high)
        XCTAssertFalse(sequence.begin(serial: 2, still: false))
        XCTAssertEqual(sequence.level(serial: 2, still: false), rest)
        XCTAssertFalse(sequence.advance(serial: 2))
        // A stale task of an older serial changes nothing.
        XCTAssertFalse(sequence.advance(serial: 1))
        XCTAssertEqual(sequence.level(serial: 2, still: false), rest)

        // Hidden (serial 0) then shown again (a new serial): pulses again.
        XCTAssertFalse(sequence.begin(serial: 0, still: false))
        XCTAssertTrue(sequence.begin(serial: 3, still: false))
        XCTAssertTrue(sequence.advance(serial: 3))
        XCTAssertEqual(sequence.level(serial: 3, still: false), high)

        // Still (Reduce Motion, UI tests): the static fill from the start, no pulses.
        var still: HintFlashSequence = HintFlashSequence()
        XCTAssertEqual(still.level(serial: 1, still: true), rest)
        XCTAssertFalse(still.begin(serial: 1, still: true))
        XCTAssertFalse(still.advance(serial: 1))
        XCTAssertEqual(still.level(serial: 1, still: true), rest)
        XCTAssertEqual(still.level(serial: 1, still: false), rest)
    }

    func testGate() {
        func gate(setting: Bool = true, isUITest: Bool = false, seconds: Double? = nil, active: Bool = true,
                  visible: Bool = true, explain: Bool = false, lesson: Bool = false, dialog: Bool = false,
                  completed: Bool = false) -> Bool {
            return IdleHintGate.isEligible(setting: setting, isUITest: isUITest, uiTestSeconds: seconds,
                                           sceneActive: active, visible: visible, explainOpen: explain,
                                           lessonOpen: lesson, dialogOpen: dialog, completed: completed)
        }
        XCTAssertTrue(gate())
        XCTAssertTrue(gate(isUITest: true, seconds: 3))
        XCTAssertFalse(gate(setting: false))
        XCTAssertFalse(gate(isUITest: true))
        XCTAssertFalse(gate(active: false))
        XCTAssertFalse(gate(visible: false))
        XCTAssertFalse(gate(explain: true))
        XCTAssertFalse(gate(lesson: true))
        XCTAssertFalse(gate(dialog: true))
        XCTAssertFalse(gate(completed: true))
    }

    // MARK: - Placement and copy

    func testPlacementBySize() {
        let flashed: [Int] = [10]
        func place(_ width: CGFloat, _ height: CGFloat) -> IdleHintPlacement {
            return IdleHintPlacement.choose(metrics: GameMetrics(size: CGSize(width: width, height: height)),
                                            height: 32, flashed: flashed)
        }
        XCTAssertEqual(place(402, 724), IdleHintPlacement.gap)
        XCTAssertEqual(place(390, 709), IdleHintPlacement.gap)
        XCTAssertEqual(place(440, 805), IdleHintPlacement.gap)
        XCTAssertEqual(place(1032, 1282), IdleHintPlacement.insideBoard(top: false))
        XCTAssertEqual(place(1376, 938), IdleHintPlacement.aboveControls)
        XCTAssertEqual(place(320, 558), IdleHintPlacement.insideBoard(top: false))
        // iPad portrait: a flashed cell under the bottom spot moves the capsule to the top edge; both edges: bottom.
        let pad: GameMetrics = GameMetrics(size: CGSize(width: 1032, height: 1282))
        XCTAssertEqual(IdleHintPlacement.choose(metrics: pad, height: 32, flashed: [80]),
                       IdleHintPlacement.insideBoard(top: true))
        XCTAssertEqual(IdleHintPlacement.choose(metrics: pad, height: 32, flashed: [63]),
                       IdleHintPlacement.insideBoard(top: false))
        XCTAssertEqual(IdleHintPlacement.choose(metrics: pad, height: 32, flashed: [0, 80]),
                       IdleHintPlacement.insideBoard(top: false))
    }

    /// Layout note 2 (compact wide windows): the wide controls host is board-high, or as high as the controls when
    /// they are taller (500 × 320: 284 > 270), so the host's bounds contain every key. Wherever the capsule goes above
    /// the controls (it needs clearance there), the host is exactly board-high, as before.
    func testControlsHostHeight() {
        let compact: GameMetrics = GameMetrics(size: CGSize(width: 500, height: 320))
        XCTAssertTrue(compact.isWide)
        XCTAssertEqual(compact.boardSide, 270, accuracy: 0.001)
        XCTAssertEqual(compact.controlsHeight, 284, accuracy: 0.001)
        XCTAssertEqual(compact.controlsHostHeight, 284, accuracy: 0.001)
        XCTAssertEqual(compact.placeholderControls.height, 284, accuracy: 0.001)
        let pad: GameMetrics = GameMetrics(size: CGSize(width: 1376, height: 938))
        XCTAssertEqual(pad.boardSide, 877.5, accuracy: 0.001)
        XCTAssertEqual(pad.controlsHostHeight, pad.boardSide, accuracy: 0.001)
        var checked: Int = 0
        for w in stride(from: 600, through: 1400, by: 50) {
            for h in stride(from: 300, through: 1000, by: 50) {
                let m: GameMetrics = GameMetrics(size: CGSize(width: CGFloat(w), height: CGFloat(h)))
                guard m.isWide else { continue }
                checked += 1
                let size: String = String(w) + " x " + String(h)
                XCTAssertGreaterThanOrEqual(m.controlsHostHeight, m.controlsHeight, size)
                XCTAssertGreaterThanOrEqual(m.controlsHostHeight, m.boardSide, size)
                if IdleHintPlacement.choose(metrics: m, height: 32, flashed: [10]) == IdleHintPlacement.aboveControls {
                    XCTAssertEqual(m.controlsHostHeight, m.boardSide, accuracy: 0.001, size)
                }
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }

    /// APP-18 CI 47523297225, re-review 4 R5-1: the iPhone capsule must lie in the board → action row gap, inside its
    /// host. The view puts the slot (`IdleHintPlacement.slot`) in a top-aligned overlay of the action row whose top
    /// padding is the gap, with `.padding(slot.paddedEdge, slot.inset)` and no offset, so these are the numbers on
    /// screen. Device numbers are the XCUI frames of that run (content size = screen − safe area − navigation bar):
    /// board top / board bottom / 撤销 top and bottom. The host (the padded action row) starts at the board's bottom
    /// edge (the stack has no spacing) and ends at the action keys' bottom edge.
    func testPhoneSlotLiesInTheGap() {
        struct Device {
            let name: String
            let width: CGFloat
            let height: CGFloat
            let boardTop: CGFloat
            let boardBottom: CGFloat
            let undoTop: CGFloat
            let undoBottom: CGFloat
        }
        let devices: [Device] = [
            Device(name: "iPhone 17e", width: 390, height: 709, boardTop: 109, boardBottom: 473.67, undoTop: 515.67,
                   undoBottom: 568.67),
            Device(name: "iPhone 17", width: 402, height: 724, boardTop: 124, boardBottom: 502, undoTop: 540.33,
                   undoBottom: 595),
            Device(name: "iPhone 17 Pro Max", width: 440, height: 806, boardTop: 124, boardBottom: 538, undoTop: 588,
                   undoBottom: 648),
        ]
        for device in devices {
            let name: String = device.name
            let metrics: GameMetrics = GameMetrics(size: CGSize(width: device.width, height: device.height))
            let height: CGFloat = IdleHintPlacement.bannerHeight(metrics: metrics, base: 32)
            let gap: CGFloat = metrics.boardToActions
            let side: CGFloat = metrics.boardSide
            XCTAssertEqual(height, 32, name)
            XCTAssertEqual(IdleHintPlacement.choose(metrics: metrics, height: height, flashed: [10]),
                           IdleHintPlacement.gap, name)
            // The metrics are the device's: board side, the board → 撤销 gap, the action keys' height.
            XCTAssertEqual(device.boardTop + side, device.boardBottom, accuracy: 0.34, name)
            XCTAssertEqual(device.boardBottom + gap, device.undoTop, accuracy: 0.5, name)
            XCTAssertEqual(device.undoTop + metrics.actionHeight, device.undoBottom, accuracy: 0.5, name)
            let slot: IdleHintSlot = IdleHintPlacement.gap.slot(metrics: metrics, height: height)
            XCTAssertEqual(slot, IdleHintSlot(fromTop: true, inset: 0, height: gap), name)
            XCTAssertEqual(slot.paddedEdge, Edge.Set.top, name)
            // Inside the host: the padded action row, `gap + actionHeight` high, from the board's bottom edge.
            let hostHeight: CGFloat = gap + metrics.actionHeight
            let inHost: CGFloat = slot.top(hostHeight: hostHeight)
            XCTAssertEqual(inHost, 0, name)
            XCTAssertLessThanOrEqual(inHost + slot.height, gap + 0.001, name)
            XCTAssertLessThanOrEqual(inHost + slot.height, hostHeight, name)
            // On screen: the slot is the gap, test23's portrait check (1 pt slack each way).
            let top: CGFloat = device.boardBottom + inHost
            XCTAssertGreaterThanOrEqual(top, device.boardBottom - 1, name)
            XCTAssertLessThanOrEqual(top + slot.height, device.undoTop + 1, name)
            // The capsule is centred in the slot, clear of both.
            let capsuleTop: CGFloat = top + (slot.height - height) / 2
            XCTAssertGreaterThan(capsuleTop, device.boardBottom, name)
            XCTAssertLessThan(capsuleTop + height, device.undoTop, name)
        }
    }

    /// iPad rules (PLAN-idle-hint §4.3) through the same slot as the view: portrait inside the board, 16 pt edge
    /// padding from its bottom edge (top edge for the flip); landscape in the board-high container of the controls
    /// column, 10 pt above the action keys. Every slot lies inside its host.
    func testPadSlots() {
        let portrait: GameMetrics = GameMetrics(size: CGSize(width: 1032, height: 1282))
        let side: CGFloat = portrait.boardSide
        let height: CGFloat = IdleHintPlacement.bannerHeight(metrics: portrait, base: 32)
        XCTAssertEqual(height, 32)
        XCTAssertEqual(side, 981)
        let bottom: IdleHintSlot = IdleHintPlacement.insideBoard(top: false).slot(metrics: portrait, height: height)
        XCTAssertEqual(bottom, IdleHintSlot(fromTop: false, inset: 16, height: 32))
        XCTAssertEqual(bottom.paddedEdge, Edge.Set.bottom)
        XCTAssertEqual(bottom.top(hostHeight: side), 933)
        let top: IdleHintSlot = IdleHintPlacement.insideBoard(top: true).slot(metrics: portrait, height: height)
        XCTAssertEqual(top, IdleHintSlot(fromTop: true, inset: 16, height: 32))
        XCTAssertEqual(top.paddedEdge, Edge.Set.top)
        XCTAssertEqual(top.top(hostHeight: side), 16)

        let landscape: GameMetrics = GameMetrics(size: CGSize(width: 1376, height: 938))
        let wideHeight: CGFloat = IdleHintPlacement.bannerHeight(metrics: landscape, base: 32)
        XCTAssertEqual(IdleHintPlacement.choose(metrics: landscape, height: wideHeight, flashed: [10]),
                       IdleHintPlacement.aboveControls)
        let slot: IdleHintSlot = IdleHintPlacement.aboveControls.slot(metrics: landscape, height: wideHeight)
        XCTAssertTrue(slot.fromTop)
        XCTAssertEqual(slot.height, 32)
        // The container is board-high with the column centred: the clearance above the column (the action keys)
        // holds the slot and its 10 pt; the slot starts inside the container.
        let clearance: CGFloat = (landscape.boardSide - landscape.controlsHeight) / 2
        XCTAssertEqual(clearance, 141.95, accuracy: 0.01)
        let inHost: CGFloat = slot.top(hostHeight: landscape.boardSide)
        XCTAssertEqual(inHost, clearance - 10 - 32, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(inHost, 0)
        XCTAssertEqual(inHost + slot.height, clearance - 10, accuracy: 0.001)
    }

    func testCopy() {
        let hint: NextHint = NextHint.placement(step: 0, cell: 10, digit: 7)
        L10n.use(language: "zh-Hans")
        XCTAssertEqual(IdleHintCopy.text(hint, voice: S.ExplainVoice.visible), "试试第 2 行第 2 列")
        XCTAssertEqual(S.idleHintTry(10), "试试第 2 行第 2 列")
        XCTAssertEqual(S.idleHintSetting, "自动提示")
        L10n.use(language: "zh-Hant")
        XCTAssertEqual(IdleHintCopy.text(hint, voice: S.ExplainVoice.visible), "試試第 2 列第 2 行")
        L10n.use(language: "en")
        XCTAssertEqual(IdleHintCopy.text(hint, voice: S.ExplainVoice.spoken), "Try row 2, column 2")
        L10n.use(language: "de")
        XCTAssertEqual(IdleHintCopy.text(hint, voice: S.ExplainVoice.spoken), "Versuch mal Zeile 2, Spalte 2")
        L10n.use(language: "fr")
        XCTAssertEqual(IdleHintCopy.text(hint, voice: S.ExplainVoice.spoken), "Regardez en ligne 2, colonne 2")
        XCTAssertEqual(IdleHintCopy.text(NextHint.mistakes([37]), voice: S.ExplainVoice.visible), S.stillWrong)
        XCTAssertEqual(IdleHintCopy.text(NextHint.none, voice: S.ExplainVoice.visible), "")
    }
}
