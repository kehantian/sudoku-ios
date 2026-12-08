import XCTest
import SwiftUI
import SudokuCore
@testable import SudokuVision

private struct InjectedHoldFailure: Error {}

/// A controllable suspension in front of the shared `ExplainModel.load()` (learn-infinite plan v2 §3.3.1): the
/// session's Explain task waits here until the test opens the gate.
@MainActor
final class VisionLoadGate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private(set) var isOpen: Bool = false

    func wait() async {
        if isOpen {
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) -> Void in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let list: [CheckedContinuation<Void, Never>] = waiters
        waiters = []
        for continuation in list {
            continuation.resume()
        }
    }
}

/// Hands out one gate per Explain load, in order.
@MainActor
final class VisionLoadGates {
    let gates: [VisionLoadGate]
    private var next: Int = 0

    init(count: Int) {
        var list: [VisionLoadGate] = []
        for _ in 0..<count {
            list.append(VisionLoadGate())
        }
        gates = list
    }

    func take() -> VisionLoadGate {
        let index: Int = min(next, gates.count - 1)
        next += 1
        return gates[index]
    }

    /// The session loads through these gates.
    func install(on session: VisionGameSession) {
        session.explainLoad = { [self] (model: ExplainModel) async -> Void in
            let gate: VisionLoadGate = self.take()
            await gate.wait()
            await model.load()
        }
    }
}

extension XCTestCase {
    /// Awaits the session's Explain task with the plan's 10 s cap (§7.1).
    @MainActor
    func awaitExplainTask(_ session: VisionGameSession, file: StaticString = #filePath, line: UInt = #line) async {
        guard let task = session.explainTask else {
            XCTFail("no Explain task", file: file, line: line)
            return
        }
        await awaitTask(task)
    }

    /// Awaits `task` with the plan's 10 s cap.
    @MainActor
    func awaitTask(_ task: Task<Void, Never>) async {
        let done: XCTestExpectation = XCTestExpectation(description: "task")
        Task { @MainActor in
            await task.value
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 10)
    }
}

/// Slice S6 (learn-infinite plan v2 §3.3, §5): 「提示」 opens 讲解 on the board, the slab draws the explain scene, the
/// live controls freeze, 「填入」 is the only Explain action that changes cells (through the write guard, the level
/// completion guard and the Infinite hold), the session owns the trace-loading task, and the lesson sheet opened from
/// the panel keeps the owning board's clock paused until its own token-bound dismissal.
final class VisionExplainTests: XCTestCase {
    private let easyName: String = VisionSlotNames.presetFileName(Preset.easy)

    // MARK: - Fixtures

    /// A non-persistent fixture launch with the explain hooks of a UI-test launch.
    @MainActor
    private func fixture(_ name: String, explain: String? = nil, runClock: Bool = false,
                         explainLesson: Bool = false) -> (AppModel, VisionSessionStore) {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.fixture = name
        config.explain = explain
        config.runClock = runClock
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.explainLesson = explainLesson
        return (AppModel(config: config), VisionSessionStore(options: options))
    }

    /// A recording fixture (`-uitest-record 1`) on a hermetic prepared store.
    @MainActor
    private func recordedFixture(_ name: String) -> (VisionLaunch, VisionSessionStore) {
        var config: UITestConfig = UITestConfig()
        config.fixture = name
        config.recordFixtures = true
        let launch: VisionLaunch = VisionTestSupport.hermeticLaunch(config)
        return (launch, VisionSessionStore(storage: launch.storage))
    }

    /// The session of the route on top, created (not started) so that its loader can be replaced before attach.
    @MainActor
    private func pendingSession(_ app: AppModel, _ store: VisionSessionStore) throws -> VisionGameSession {
        let launch: GameLaunch = try XCTUnwrap(VisionNavigation.boardLaunch(app.path))
        return store.session(for: launch, isUITest: app.config.isUITest)
    }

    /// An owned, active board on the route on top.
    @MainActor
    private func ownedBoard(_ app: AppModel, _ store: VisionSessionStore,
                            active: Bool = false) throws -> (UUID, VisionGameSession, GameModel) {
        let owner: UUID = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        if active {
            store.boardPhaseChanged(presentation: owner, phase: VisionBoardPhase.active)
            session.setSceneActive(true)
        }
        let game: GameModel = try XCTUnwrap(session.game)
        return (owner, session, game)
    }

    /// 简单 #5 live on the `classic-almost` state (r9c1 empty, solution 9), cursor 5, a stats bucket; resumed in a
    /// real session on an owned board.
    @MainActor
    private func infiniteBoard(_ directory: URL) throws -> (VisionLaunch, VisionSessionStore, VisionGameSession,
                                                            Data) {
        let stats: InfiniteStats = InfiniteStats(completed: 4, currentStreak: 2, bestStreak: 3, bestSeconds: 200,
                                                 totalSeconds: 1000)
        try VisionSlotFixtures.write(VisionSlotFixtures.infiniteData(
            [Preset.easy: 5], stats: [VisionSlotNames.bucketKey(Preset.easy): stats]),
                                     VisionSlotNames.infiniteFile, in: directory)
        let seeded: Data = try SaveCodec.encode(VisionSlotFixtures.streamSave(Preset.easy, 5))
        try VisionSlotFixtures.write(seeded, easyName, in: directory)
        let launch: VisionLaunch = VisionSlotFixtures.launch(directory)
        let store: VisionSessionStore = VisionSessionStore(storage: launch.storage)
        launch.app.path = [Route.game(GameLaunch.resume(VisionPlayPolicy.visionInfiniteSlot(Preset.easy)))]
        _ = store.claimBoard()
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: launch.app))
        XCTAssertNotNil(session.game)
        return (launch, store, session, seeded)
    }

    @MainActor
    private func liveSave(_ name: String, in directory: URL) -> SaveGame? {
        guard let data = VisionSlotFixtures.read(name, in: directory) else { return nil }
        return SaveCodec.decode(data)
    }

    /// Elapsed seconds between two controlled future dates (0 while the clock is paused).
    @MainActor
    private func runs(_ game: GameModel) -> Int {
        let now: Date = Date()
        return game.elapsed(at: now.addingTimeInterval(200)) - game.elapsed(at: now.addingTimeInterval(100))
    }

    // MARK: - Slab roles (§3.3.0)

    /// Fill, ring, dimming, digits and the kept / struck / plain candidate treatments, cell by cell.
    @MainActor
    func testCellLooksMapFillDimmingAndCandidates() {
        let fills: [(ExplainFill, VisionExplainCellLook.Wash)] = [
            (ExplainFill.none, VisionExplainCellLook.Wash.none), (ExplainFill.wrong, VisionExplainCellLook.Wash.wrong),
            (ExplainFill.target, VisionExplainCellLook.Wash.target),
            (ExplainFill.pattern, VisionExplainCellLook.Wash.pattern),
            (ExplainFill.house, VisionExplainCellLook.Wash.house),
        ]
        for (fill, wash) in fills {
            var cell: ExplainCell = ExplainCell()
            cell.fill = fill
            let look: VisionExplainCellLook = VisionExplainCells.look(cell)
            XCTAssertEqual(look.wash, wash)
            XCTAssertEqual(look.ringed, fill == ExplainFill.target, "only a target cell has the ring")
            XCTAssertFalse(look.dimmed)
        }
        var candidates: ExplainCell = ExplainCell()
        candidates.candidates = Board.bit(1) | Board.bit(4) | Board.bit(7)
        candidates.kept = Board.bit(4)
        candidates.struck = Board.bit(7) | Board.bit(9)
        candidates.dimmed = true
        let marked: VisionExplainCellLook = VisionExplainCells.look(candidates)
        XCTAssertTrue(marked.dimmed)
        XCTAssertEqual(marked.marks[0], VisionExplainCellLook.Mark.plain)
        XCTAssertEqual(marked.marks[3], VisionExplainCellLook.Mark.kept)
        XCTAssertEqual(marked.marks[6], VisionExplainCellLook.Mark.struck)
        XCTAssertEqual(marked.marks[8], VisionExplainCellLook.Mark.struck, "a struck digit shows even if not listed")
        XCTAssertNil(marked.marks[1])
        XCTAssertTrue(marked.hasMarks)

        // A wrong digit is drawn with the error treatment and suppresses the cell's candidates.
        var wrong: ExplainCell = candidates
        wrong.wrongDigit = 5
        wrong.fill = ExplainFill.wrong
        let red: VisionExplainCellLook = VisionExplainCells.look(wrong)
        XCTAssertEqual(red.errorDigit, 5)
        XCTAssertFalse(red.hasMarks)
        // A placing digit and a board digit replace the marks too.
        var placing: ExplainCell = candidates
        placing.placing = 3
        placing.fill = ExplainFill.target
        XCTAssertEqual(VisionExplainCells.look(placing).placing, 3)
        XCTAssertFalse(VisionExplainCells.look(placing).hasMarks)
        var given: ExplainCell = ExplainCell()
        given.value = 8
        given.isGiven = true
        let printed: VisionExplainCellLook = VisionExplainCells.look(given)
        XCTAssertEqual(printed.digit, 8)
        XCTAssertTrue(printed.isGiven)
        XCTAssertFalse(printed.hasMarks)
        XCTAssertEqual(VisionExplainCells.looks(ExplainScene(cells: [], outlined: [], spoken: [])).count, 81)
    }

    /// The mistake card on the slab: every wrong cell shows its wrong digit with the error treatment, no candidates and
    /// no ring; no cell is ringed. What the slab passes to each cell is that look.
    @MainActor
    func testMistakeCardRolesReachTheSlab() async throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        defer { withExtendedLifetime(store) {} }
        let (_, session, game) = try ownedBoard(app, store)
        XCTAssertNil(VisionExplainCells.looks(for: game), "nothing while 讲解 is closed")
        session.hint()
        await awaitExplainTask(session)
        let explain: ExplainModel = try XCTUnwrap(game.explain)
        XCTAssertTrue(explain.isMistakeCard)
        XCTAssertTrue(explain.wrongCells.contains(37), "the fixture's wrong 5 at r5c2")
        let looks: [VisionExplainCellLook] = try XCTUnwrap(VisionExplainCells.looks(for: game))
        for cell in explain.wrongCells {
            let look: VisionExplainCellLook = try XCTUnwrap(SpatialBoardView.look(looks, at: cell))
            XCTAssertEqual(look.errorDigit, game.state.cells[cell].value)
            XCTAssertEqual(look.wash, VisionExplainCellLook.Wash.wrong)
            XCTAssertFalse(look.hasMarks)
            XCTAssertEqual(look.digit, 0, "the shared scene moves the wrong digit out of the value")
        }
        XCTAssertEqual(looks[37].errorDigit, 5)
        XCTAssertFalse(looks.contains { (look: VisionExplainCellLook) -> Bool in look.ringed })
        XCTAssertNil(SpatialBoardView.look(nil, at: 37))
        XCTAssertNil(SpatialBoardView.look(looks, at: 81))
    }

    /// The focused hidden-single card (`-uitest-explain hiddenSingle`): the target cell has the ring and the placing
    /// digit, ordinary cells have no ring, and uninvolved cells are dimmed.
    @MainActor
    func testFocusedHiddenSingleRolesReachTheSlab() async throws {
        let (app, store) = fixture("classic-progress", explain: "hiddenSingle")
        defer { withExtendedLifetime(store) {} }
        let (_, session, game) = try ownedBoard(app, store)
        let explain: ExplainModel = try XCTUnwrap(game.explain, "the launch fixture opened 讲解")
        await awaitExplainTask(session)
        let step: SolveStep = try XCTUnwrap(explain.currentStep)
        XCTAssertEqual(step.technique, Technique.hiddenSingle)
        let scene: ExplainScene = explain.scene(cages: [])
        let looks: [VisionExplainCellLook] = try XCTUnwrap(VisionExplainCells.looks(for: game))
        let placement: CellDigit = try XCTUnwrap(step.placements.first)
        XCTAssertTrue(looks[placement.cell].ringed)
        XCTAssertEqual(looks[placement.cell].placing, placement.digit)
        XCTAssertEqual(looks[placement.cell].wash, VisionExplainCellLook.Wash.target)
        for i in 0..<81 where scene.cells[i].fill == ExplainFill.none {
            XCTAssertFalse(looks[i].ringed, "no ring on an ordinary cell")
        }
        XCTAssertTrue(looks.contains { (look: VisionExplainCellLook) -> Bool in look.dimmed })
        XCTAssertNil(session.ringCell)
    }

    // MARK: - Opening and 「填入」 (§3.3.2)

    /// `classic-progress -uitest-record 1`, no focus: opening keeps every value and note, persists `assisted` and
    /// leaves the hint count; the mistake card has no Apply target, one step forward gives cell 10, and 「填入」 fills
    /// it with its solution digit, counts the hint and saves through the guard.
    @MainActor
    func testOpeningPersistsAssistedAndApplyFillsCellTen() async throws {
        let (launch, store) = recordedFixture("classic-progress")
        defer { withExtendedLifetime(store) {} }
        let directory: URL = launch.storage.directory
        let (_, session, game) = try ownedBoard(launch.app, store)
        XCTAssertNotNil(session.lease)
        let before: GameState = game.state
        let hints: Int = game.state.hintsUsed
        XCTAssertFalse(game.assisted)
        session.hint()
        XCTAssertNotNil(game.explain)
        XCTAssertEqual(game.state, before, "values and notes are unchanged")
        XCTAssertEqual(game.state.hintsUsed, hints)
        XCTAssertTrue(game.assisted)
        let opened: SaveGame = try XCTUnwrap(liveSave(SaveSlot.mainFileName, in: directory))
        XCTAssertTrue(opened.isAssisted, "assisted is saved at once")
        XCTAssertEqual(opened.state, before)
        XCTAssertEqual(session.lease?.isWritable, true)
        await awaitExplainTask(session)
        XCTAssertEqual(game.explain?.isMistakeCard, true)
        XCTAssertNil(game.explainApplyCell)
        session.explainGoForward()
        XCTAssertEqual(game.explainApplyCell, 10)
        session.explainApply()
        XCTAssertEqual(game.state.cells[10].value, game.state.puzzle.solution[10])
        XCTAssertTrue(game.state.cells[10].isHinted)
        XCTAssertEqual(game.state.hintsUsed, hints + 1)
        let applied: SaveGame = try XCTUnwrap(liveSave(SaveSlot.mainFileName, in: directory))
        XCTAssertEqual(applied.state.cells[10].value, game.state.puzzle.solution[10])
        XCTAssertEqual(applied.state.hintsUsed, hints + 1)
        XCTAssertEqual(session.lease?.isWritable, true)
    }

    /// While 讲解 is open every live control is a no-op: cell and bead taps, Undo, 「擦除」, 「笔记」, 「重新开始」, 「跳过」 and
    /// a second 「提示」. The board, the save and the Explain state stay as they were; the ring stays closed, also for
    /// a `-vision-ring` request when the scene becomes active.
    @MainActor
    func testLiveControlsAreFrozenWhileExplaining() async throws {
        let (launch, store) = recordedFixture("classic-progress")
        defer { withExtendedLifetime(store) {} }
        let directory: URL = launch.storage.directory
        let (owner, session, game) = try ownedBoard(launch.app, store)
        session.tapCell(40)
        XCTAssertEqual(session.ringCell, 40)
        session.hint()
        XCTAssertNil(session.ringCell)
        await awaitExplainTask(session)
        let explain: ExplainModel = try XCTUnwrap(game.explain)
        let state: GameState = game.state
        let noteMode: Bool = game.noteMode
        let selected: Int? = game.selected
        let position: Int = explain.position
        let bytes: Data? = VisionSlotFixtures.read(SaveSlot.mainFileName, in: directory)
        let writes: Int = launch.storage.store.writeCounts[SaveSlot.mainFileName] ?? 0

        session.tapCell(40)
        session.tapBead(1)
        session.undo()
        session.erase()
        session.toggleNotes()
        session.restart()
        XCTAssertFalse(store.skip(app: launch.app, session: session, owner: owner))
        session.hint()

        XCTAssertEqual(game.state, state)
        XCTAssertEqual(game.noteMode, noteMode)
        XCTAssertEqual(game.selected, selected)
        XCTAssertNil(session.ringCell)
        XCTAssertTrue(game.explain === explain, "a second 「提示」 opens nothing new")
        XCTAssertEqual(explain.position, position)
        XCTAssertEqual(VisionSlotFixtures.read(SaveSlot.mainFileName, in: directory), bytes)
        XCTAssertEqual(launch.storage.store.writeCounts[SaveSlot.mainFileName] ?? 0, writes)
        XCTAssertTrue(session.isExplaining)

        // The test ring request does not reopen the ring while explaining.
        let (ringApp, ringStore) = VisionTestSupport.fixtureApp("classic-progress", ring: VisionRingRequest.selected)
        defer { withExtendedLifetime(ringStore) {} }
        let (_, ringSession, ringGame) = try ownedBoard(ringApp, ringStore)
        XCTAssertNotNil(ringSession.ringCell)
        ringSession.hint()
        XCTAssertNil(ringSession.ringCell)
        ringSession.setSceneActive(false)
        ringSession.setSceneActive(true)
        XCTAssertNil(ringSession.ringCell)
        XCTAssertNotNil(ringGame.explain)
        // Closing 讲解 gives the controls back.
        ringSession.closeExplain()
        XCTAssertNil(ringGame.explain)
        XCTAssertNil(ringSession.explainTask)
        ringSession.tapCell(40)
        XCTAssertEqual(ringSession.ringCell, 40)
    }

    /// 「填入」's predicted post-action state for the hold's `.tx`: the chapter's cell filled, `assisted` true and one
    /// more hint; nothing to predict on the mistake card.
    @MainActor
    func testExplainApplyPredictionForTheHold() async throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        defer { withExtendedLifetime(store) {} }
        let (_, session, game) = try ownedBoard(app, store)
        session.hint()
        await awaitExplainTask(session)
        XCTAssertNil(VisionSlotGuard.predict(VisionCompletingAction.explainApply, game: game), "the mistake card")
        session.explainGoForward()
        let predicted = try XCTUnwrap(VisionSlotGuard.predict(VisionCompletingAction.explainApply, game: game))
        XCTAssertTrue(predicted.assisted)
        XCTAssertEqual(predicted.state.hintsUsed, game.state.hintsUsed + 1)
        XCTAssertEqual(predicted.state.cells[10].value, game.state.puzzle.solution[10])
        XCTAssertEqual(game.state.cells[10].value, 0, "the prediction works on a copy")
    }

    // MARK: - Finishing 「填入」 on an Infinite board (§3.1.4)

    /// A recovered Infinite board: the admitted archive of the original bytes exists before the first assisted save,
    /// which 「提示」 writes through the guard. The finishing 「填入」 goes through the hold, records an assisted
    /// completion with one more hint, and retires the hold.
    @MainActor
    func testFinishingApplyOnAnInfiniteBoardRetiresThroughTheHold() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let (launch, store, session, seeded) = try infiniteBoard(directory)
        defer { withExtendedLifetime(store) {} }
        XCTAssertTrue(store.current === session, "the store stays alive: sessions hold it weakly")
        let game: GameModel = try XCTUnwrap(session.game)
        let archives: [(String, Data)] = VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.originalPrefix,
                                                                   in: directory)
        XCTAssertTrue(archives.contains { $0.1 == seeded }, "the admitted archive precedes any write")
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), seeded)
        let preHints: Int = game.state.hintsUsed
        session.hint()
        let opened: SaveGame = try XCTUnwrap(liveSave(easyName, in: directory))
        XCTAssertTrue(opened.isAssisted, "the first assisted save")
        XCTAssertTrue(VisionSlotFixtures.copies(of: easyName, prefix: VisionSlotNames.originalPrefix,
                                                in: directory).contains { $0.1 == seeded })
        await awaitExplainTask(session)
        XCTAssertEqual(game.explainApplyCell, 72)
        session.explainApply()
        XCTAssertTrue(game.isCompleted)
        XCTAssertNil(game.explain, "completion closes 讲解")
        XCTAssertNil(session.explainTask)
        XCTAssertEqual(session.outcome, VisionOutcomeResult.retired)
        XCTAssertTrue(session.canPlayNext)
        XCTAssertNil(VisionSlotFixtures.read(easyName, in: directory))
        let hold: String = try XCTUnwrap(VisionSlotFixtures.holds(of: easyName, in: directory).first)
        let tx: VisionHoldTx = try JSONDecoder().decode(VisionHoldTx.self, from: XCTUnwrap(
            VisionSlotFixtures.read(hold + VisionSlotNames.txSuffix, in: directory)))
        XCTAssertTrue(tx.assisted)
        XCTAssertEqual(tx.hints, preHints + 1)
        XCTAssertEqual(tx.outcome, HistoryOutcome.completed)
        let record: HistoryRecord = try XCTUnwrap(launch.app.history.log.records.last)
        XCTAssertEqual(record.outcome, HistoryOutcome.completed)
        XCTAssertTrue(record.assisted)
        XCTAssertEqual(record.hints, preHints + 1)
    }

    /// One outcome write fails during the finishing 「填入」: the predecessor stays held with a `.tx` that predicts the
    /// post-action state (`assisted`, hints + 1), and a healthy relaunch reconciles the missing side from it.
    @MainActor
    func testFinishingApplyWithAFailedOutcomeReconcilesOnRelaunch() async throws {
        for failing in [VisionSlotNames.historyFile, VisionSlotNames.infiniteFile] {
            let directory: URL = VisionTestSupport.temporaryDirectory()
            let (launch, store, session, _) = try infiniteBoard(directory)
            defer { withExtendedLifetime(store) {} }
            XCTAssertTrue(store.current === session)
            let game: GameModel = try XCTUnwrap(session.game)
            let preHints: Int = game.state.hintsUsed
            session.hint()
            await awaitExplainTask(session)
            XCTAssertEqual(game.explainApplyCell, 72)
            launch.storage.store.protectedNames.insert(failing)
            session.explainApply()
            XCTAssertEqual(session.outcome, VisionOutcomeResult.unverified, failing)
            XCTAssertFalse(session.canPlayNext)
            XCTAssertFalse(launch.storage.isOutcomeGateOpen)
            let hold: String = try XCTUnwrap(VisionSlotFixtures.holds(of: easyName, in: directory).first)
            let tx: VisionHoldTx = try JSONDecoder().decode(VisionHoldTx.self, from: XCTUnwrap(
                VisionSlotFixtures.read(hold + VisionSlotNames.txSuffix, in: directory)))
            XCTAssertTrue(tx.assisted)
            XCTAssertEqual(tx.hints, preHints + 1)
            XCTAssertNil(VisionSlotFixtures.read(hold + VisionSlotNames.resolvedSuffix, in: directory))

            let relaunched: VisionLaunch = VisionSlotFixtures.launch(directory)
            XCTAssertEqual(relaunched.storage.prepared.reconciliation.resolved, [hold])
            XCTAssertEqual(relaunched.storage.prepared.reconciliation.retried, [failing])
            XCTAssertTrue(relaunched.storage.isOutcomeGateOpen)
            let log: HistoryLog = try XCTUnwrap(HistoryLog.decode(
                XCTUnwrap(VisionSlotFixtures.read(VisionSlotNames.historyFile, in: directory))))
            let record: HistoryRecord = try XCTUnwrap(log.records.last(where: { (r: HistoryRecord) -> Bool in
                r.request == VisionSlotNames.presetRequest(Preset.easy, index: 5)
            }))
            XCTAssertTrue(record.assisted)
            XCTAssertEqual(record.hints, preHints + 1)
            XCTAssertEqual(relaunched.storage.admitInfinite(Preset.easy, app: relaunched.app),
                           VisionAdmission.generate(VisionSlotNames.presetRequest(Preset.easy, index: 6)))
        }
    }

    /// The predecessor cannot be held (the exclusive rename fails): the finishing 「填入」 changes nothing, the game
    /// stays open in 讲解, and the live save keeps its bytes.
    @MainActor
    func testFinishingApplyIsRefusedWhenThePredecessorCannotBeHeld() async throws {
        let directory: URL = VisionTestSupport.temporaryDirectory()
        let (launch, store, session, _) = try infiniteBoard(directory)
        defer { withExtendedLifetime(store) {} }
        XCTAssertTrue(store.current === session)
        let game: GameModel = try XCTUnwrap(session.game)
        session.hint()
        await awaitExplainTask(session)
        let live: Data? = VisionSlotFixtures.read(easyName, in: directory)
        let state: GameState = game.state
        var ops: VisionFileOps = VisionFileOps.standard
        ops.renameExclusive = { (source: URL, target: URL) throws -> Void in
            if target.lastPathComponent.hasPrefix(VisionSlotNames.heldPrefix) {
                throw InjectedHoldFailure()
            }
            try VisionFileOps.renameExclusiveItem(source, target)
        }
        launch.storage.ops = ops
        session.explainApply()
        XCTAssertFalse(game.isCompleted)
        XCTAssertFalse(game.isClosed)
        XCTAssertEqual(game.state, state)
        XCTAssertNotNil(game.explain)
        XCTAssertNil(session.outcome)
        XCTAssertTrue(VisionSlotFixtures.holds(of: easyName, in: directory).isEmpty)
        XCTAssertEqual(VisionSlotFixtures.read(easyName, in: directory), live)
        XCTAssertTrue(launch.app.history.log.records.isEmpty)
    }

    // MARK: - The session-owned Explain task (§3.3.1)

    /// ✕ cancels the task; its late completion changes nothing.
    @MainActor
    func testClosingExplainCancelsItsTask() async throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        defer { withExtendedLifetime(store) {} }
        let gates: VisionLoadGates = VisionLoadGates(count: 1)
        let (_, session, game) = try ownedBoard(app, store)
        gates.install(on: session)
        session.hint()
        let explain: ExplainModel = try XCTUnwrap(game.explain)
        let task: Task<Void, Never> = try XCTUnwrap(session.explainTask)
        session.syncExplain()
        XCTAssertNotNil(session.explainTask, "an equal key keeps the task")
        session.closeExplain()
        XCTAssertNil(game.explain)
        XCTAssertNil(session.explainTask)
        XCTAssertTrue(task.isCancelled)
        gates.gates[0].open()
        await awaitTask(task)
        XCTAssertTrue(explain.isLoading, "a cancelled load publishes nothing")
        XCTAssertNil(session.lessonPresentation)
    }

    /// The board closing ends the session and cancels its task.
    @MainActor
    func testEndingTheSessionCancelsTheExplainTask() async throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        defer { withExtendedLifetime(store) {} }
        let gates: VisionLoadGates = VisionLoadGates(count: 1)
        let (owner, session, _) = try ownedBoard(app, store)
        gates.install(on: session)
        session.hint()
        let task: Task<Void, Never> = try XCTUnwrap(session.explainTask)
        XCTAssertTrue(store.boardClosed(app: app, owner: owner))
        XCTAssertTrue(session.isEnded)
        XCTAssertNil(session.explainTask)
        XCTAssertTrue(task.isCancelled)
        gates.gates[0].open()
        await awaitTask(task)
        XCTAssertNil(session.lessonPresentation)
    }

    /// The owner changes while the launch fixture's focused trace loads (`-vision-explain-lesson 1`): the old task is
    /// cancelled, and its release can neither present the lesson nor consume the option meant for the still-current
    /// launch model. The new owner's task then opens the lesson, once.
    @MainActor
    func testStaleLoadAfterOwnerLossCannotConsumeTheLaunchOption() async throws {
        let (app, store) = fixture("classic-progress", explain: "hiddenSingle", explainLesson: true)
        defer { withExtendedLifetime(store) {} }
        let gates: VisionLoadGates = VisionLoadGates(count: 2)
        let pending: VisionGameSession = try pendingSession(app, store)
        gates.install(on: pending)
        let (_, session, game) = try ownedBoard(app, store)
        let explain: ExplainModel = try XCTUnwrap(game.explain)
        let first: Task<Void, Never> = try XCTUnwrap(session.explainTask)

        let fresh: UUID = store.claimBoard()
        XCTAssertTrue(first.isCancelled)
        XCTAssertNil(session.explainTask)
        session.syncExplain()
        let second: Task<Void, Never> = try XCTUnwrap(session.explainTask)

        gates.gates[0].open()
        await awaitTask(first)
        XCTAssertNil(session.lessonPresentation)
        XCTAssertFalse(store.didTakeLaunchExplainLesson)

        gates.gates[1].open()
        await awaitTask(second)
        XCTAssertTrue(game.explain === explain)
        let shown: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        XCTAssertEqual(shown.owner, fresh)
        XCTAssertTrue(store.didTakeLaunchExplainLesson)
    }

    /// Stale completions after the Explain model is replaced and after the session ended: neither presents a lesson
    /// nor consumes the option; a replacement model that is not the launch model never consumes it either.
    @MainActor
    func testStaleLoadsAfterReplacementOrEndPresentNothing() async throws {
        // Replacement: ✕ then 「提示」 again.
        let (app, store) = fixture("classic-progress", explain: "hiddenSingle", explainLesson: true)
        defer { withExtendedLifetime(store) {} }
        let gates: VisionLoadGates = VisionLoadGates(count: 2)
        let pending: VisionGameSession = try pendingSession(app, store)
        gates.install(on: pending)
        let (_, session, game) = try ownedBoard(app, store)
        let first: Task<Void, Never> = try XCTUnwrap(session.explainTask)
        session.closeExplain()
        session.hint()
        let replacement: ExplainModel = try XCTUnwrap(game.explain)
        let second: Task<Void, Never> = try XCTUnwrap(session.explainTask)
        gates.gates[0].open()
        await awaitTask(first)
        XCTAssertNil(session.lessonPresentation)
        XCTAssertFalse(store.didTakeLaunchExplainLesson)
        gates.gates[1].open()
        await awaitTask(second)
        XCTAssertFalse(replacement.isLoading)
        XCTAssertNil(session.lessonPresentation)
        XCTAssertFalse(store.didTakeLaunchExplainLesson, "only the launch model's load consumes the option")

        // End: the board closes while the launch trace loads.
        let (endApp, endStore) = fixture("classic-progress", explain: "hiddenSingle", explainLesson: true)
        defer { withExtendedLifetime(endStore) {} }
        let endGates: VisionLoadGates = VisionLoadGates(count: 1)
        let endPending: VisionGameSession = try pendingSession(endApp, endStore)
        endGates.install(on: endPending)
        let (owner, ended, _) = try ownedBoard(endApp, endStore)
        let task: Task<Void, Never> = try XCTUnwrap(ended.explainTask)
        XCTAssertTrue(endStore.boardClosed(app: endApp, owner: owner))
        endGates.gates[0].open()
        await awaitTask(task)
        XCTAssertNil(ended.lessonPresentation)
        XCTAssertFalse(endStore.didTakeLaunchExplainLesson)
    }

    // MARK: - The launch lesson option (§3.3.3)

    /// `-uitest-explain hiddenSingle -vision-explain-lesson 1`: the first valid load opens 最后一个数 card 1 (2 / 4), once.
    @MainActor
    func testLaunchOptionOpensTheFocusedLessonOnce() async throws {
        let (app, store) = fixture("classic-progress", explain: "hiddenSingle", explainLesson: true)
        defer { withExtendedLifetime(store) {} }
        let (owner, session, game) = try ownedBoard(app, store)
        await awaitExplainTask(session)
        let entry: LessonEntry = try XCTUnwrap(LessonCatalog.entry(for: Technique.hiddenSingle))
        XCTAssertEqual(entry.lesson, LessonID.singles)
        XCTAssertEqual(entry.card, 1)
        let shown: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        XCTAssertEqual(shown.link, LessonLink(lesson: entry.lesson, card: entry.card))
        XCTAssertEqual(shown.owner, owner)
        XCTAssertEqual(game.explainLesson, shown.link)
        XCTAssertTrue(store.didTakeLaunchExplainLesson)
        XCTAssertEqual(VisionLessonSheet.binding(session: session, presentation: shown).wrappedValue, shown.link)

        // Dismissed; a later valid load of the same model does not open it again.
        XCTAssertTrue(VisionLessonSheet.close(session: session, presentation: shown))
        session.explainToggleSource()
        await awaitExplainTask(session)
        XCTAssertNil(session.lessonPresentation)
        XCTAssertNil(game.explainLesson)
    }

    /// `-uitest-explain open -vision-explain-lesson 1`: the unfocused mistake card has no lesson; its load consumes the
    /// option without opening anything, and nothing opens later.
    @MainActor
    func testUnfocusedLaunchConsumesTheOptionWithoutALesson() async throws {
        let (app, store) = fixture("classic-progress", explain: "open", explainLesson: true)
        defer { withExtendedLifetime(store) {} }
        let (_, session, game) = try ownedBoard(app, store)
        await awaitExplainTask(session)
        XCTAssertEqual(game.explain?.isMistakeCard, true)
        XCTAssertNil(session.lessonPresentation)
        XCTAssertTrue(store.didTakeLaunchExplainLesson)
        session.explainGoForward()
        session.syncExplain()
        await awaitExplainTask(session)
        XCTAssertNil(session.lessonPresentation)
        XCTAssertNil(game.explainLesson)
        // The launch options parse the flag only in a UI-test launch.
        XCTAssertTrue(VisionLaunchOptions.launch(arguments: ["app", "-uitest", "1", "-vision-explain-lesson", "1"])
            .explainLesson)
        XCTAssertFalse(VisionLaunchOptions.launch(arguments: ["app", "-vision-explain-lesson", "1"]).explainLesson)
        XCTAssertFalse(VisionLaunchOptions(arguments: ["app"]).explainLesson)
    }

    // MARK: - The lesson sheet and the clock (§3.3.3)

    /// A running clock: it runs before the lesson, stays constant while it is open (a board activation included),
    /// and runs again after the real ✕ on an active board, also when the scene flag was cleared meanwhile. The
    /// presented item becomes nil.
    @MainActor
    func testLessonPausesTheClockUntilAnActiveDismissal() async throws {
        let (app, store) = fixture("classic-almost", runClock: true)
        defer { withExtendedLifetime(store) {} }
        let (owner, session, game) = try ownedBoard(app, store, active: true)
        XCTAssertEqual(runs(game), 100, accuracy: 1, "the clock runs before the lesson")
        session.hint()
        await awaitExplainTask(session)
        XCTAssertNotNil(game.explain?.lessonEntry)
        XCTAssertTrue(session.openExplainLesson(owner: owner))
        let shown: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        XCTAssertEqual(runs(game), 0, "paused while the lesson is open")
        store.boardPhaseChanged(presentation: owner, phase: VisionBoardPhase.active)
        session.setSceneActive(true)
        XCTAssertEqual(runs(game), 0, "a board activation does not run it")
        // The scene flag is cleared, then the board reports active without a session activation.
        session.setSceneActive(false)
        store.boardPhaseChanged(presentation: owner, phase: VisionBoardPhase.active)
        XCTAssertEqual(runs(game), 0)
        XCTAssertFalse(session.openExplainLesson(owner: owner), "one sheet at a time")

        let binding: Binding<LessonLink?> = VisionLessonSheet.binding(session: session, presentation: shown)
        XCTAssertEqual(binding.wrappedValue, shown.link)
        XCTAssertTrue(VisionLessonSheet.close(session: session, presentation: shown), "the real ✕ action")
        XCTAssertNil(session.lessonPresentation)
        XCTAssertNil(binding.wrappedValue, "the presented item is nil")
        XCTAssertNil(game.explainLesson)
        XCTAssertEqual(runs(game), 100, accuracy: 1, "running again after an active dismissal")
        XCTAssertNotNil(game.explain, "讲解 stays open under the sheet")
    }

    /// An inactive board at dismissal (the nil setter, then `onDismiss`): the clock stays paused until the owning
    /// board reports an active phase.
    @MainActor
    func testInactiveDismissalWaitsForTheOwningBoard() async throws {
        let (app, store) = fixture("classic-almost", runClock: true)
        defer { withExtendedLifetime(store) {} }
        let (owner, session, game) = try ownedBoard(app, store, active: true)
        session.hint()
        await awaitExplainTask(session)
        XCTAssertTrue(session.openExplainLesson(owner: owner))
        let shown: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        store.boardPhaseChanged(presentation: owner, phase: VisionBoardPhase.inactive)
        let binding: Binding<LessonLink?> = VisionLessonSheet.binding(session: session, presentation: shown)
        binding.wrappedValue = nil
        XCTAssertNil(session.lessonPresentation)
        XCTAssertNil(game.explainLesson)
        XCTAssertFalse(VisionLessonSheet.close(session: session, presentation: shown), "onDismiss after the setter")
        XCTAssertEqual(runs(game), 0, "paused until the board is active")
        store.boardPhaseChanged(presentation: owner, phase: VisionBoardPhase.active)
        session.setSceneActive(true)
        XCTAssertEqual(runs(game), 100, accuracy: 1)
    }

    /// Duplicate and stale callbacks: an old presentation's setter, `onDismiss` and ✕ after a new presentation opened
    /// leave the new one, its lesson and the clock pause alone; a wrong owner cannot dismiss.
    @MainActor
    func testDuplicateStaleAndWrongOwnerCallbacksDoNothing() async throws {
        let (app, store) = fixture("classic-almost", runClock: true)
        defer { withExtendedLifetime(store) {} }
        let (owner, session, game) = try ownedBoard(app, store, active: true)
        session.hint()
        await awaitExplainTask(session)
        XCTAssertTrue(session.openExplainLesson(owner: owner))
        let old: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        XCTAssertTrue(VisionLessonSheet.close(session: session, presentation: old))
        XCTAssertFalse(VisionLessonSheet.close(session: session, presentation: old), "duplicate")
        XCTAssertFalse(session.openExplainLesson(owner: UUID()), "not the board owner")
        XCTAssertTrue(session.openExplainLesson(owner: owner))
        let current: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        XCTAssertNotEqual(current.id, old.id)

        let oldBinding: Binding<LessonLink?> = VisionLessonSheet.binding(session: session, presentation: old)
        oldBinding.wrappedValue = nil
        XCTAssertFalse(VisionLessonSheet.close(session: session, presentation: old))
        XCTAssertNil(VisionLessonSheet.binding(session: session, presentation: old).wrappedValue)
        XCTAssertFalse(session.dismissLesson(current.id, owner: UUID()), "a wrong owner")
        XCTAssertFalse(session.dismissLesson(current.id, owner: nil))
        XCTAssertEqual(session.lessonPresentation, current)
        XCTAssertEqual(game.explainLesson, current.link)
        XCTAssertEqual(runs(game), 0)
    }

    /// While the sheet is visible, 讲解's ✕ and a finishing 「填入」 do nothing: the lesson and the clock pause persist.
    @MainActor
    func testExplainActionsWaitWhileTheLessonIsShown() async throws {
        let (app, store) = fixture("classic-almost", runClock: true)
        defer { withExtendedLifetime(store) {} }
        let (owner, session, game) = try ownedBoard(app, store, active: true)
        session.hint()
        await awaitExplainTask(session)
        let explain: ExplainModel = try XCTUnwrap(game.explain)
        XCTAssertEqual(game.explainApplyCell, 72, "「填入」 would finish the game")
        XCTAssertTrue(session.openExplainLesson(owner: owner))
        let shown: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        let position: Int = explain.position
        let fromGivens: Bool = explain.fromGivens

        session.closeExplain()
        session.explainApply()
        session.explainGoForward()
        session.explainGoBack()
        session.explainNextDigit()
        session.explainToggleSource()

        XCTAssertFalse(game.isCompleted)
        XCTAssertTrue(game.explain === explain)
        XCTAssertEqual(explain.position, position)
        XCTAssertEqual(explain.fromGivens, fromGivens)
        XCTAssertEqual(session.lessonPresentation, shown)
        XCTAssertEqual(game.explainLesson, shown.link)
        XCTAssertEqual(runs(game), 0)
    }

    /// Teardown: the owner changing (another board window takes the board) and the board closing both invalidate
    /// the presentation and close the lesson with the clock paused; the old owner's callbacks then do nothing.
    @MainActor
    func testOwnerLossAndBoardTeardownCloseTheLessonPaused() async throws {
        // Owner loss.
        let (app, store) = fixture("classic-almost", runClock: true)
        defer { withExtendedLifetime(store) {} }
        let (owner, session, game) = try ownedBoard(app, store, active: true)
        session.hint()
        await awaitExplainTask(session)
        XCTAssertTrue(session.openExplainLesson(owner: owner))
        let shown: VisionLessonPresentation = try XCTUnwrap(session.lessonPresentation)
        let fresh: UUID = store.claimBoard()
        XCTAssertNotEqual(fresh, owner)
        XCTAssertNil(session.lessonPresentation)
        XCTAssertNil(game.explainLesson)
        XCTAssertNil(VisionLessonSheet.binding(session: session, presentation: shown).wrappedValue)
        XCTAssertFalse(VisionLessonSheet.close(session: session, presentation: shown))
        XCTAssertEqual(runs(game), 0, "the clock stays paused")
        XCTAssertNotNil(game.explain)

        // Board teardown.
        let (closingApp, closingStore) = fixture("classic-almost", runClock: true)
        defer { withExtendedLifetime(closingStore) {} }
        let (closingOwner, closing, closingGame) = try ownedBoard(closingApp, closingStore, active: true)
        closing.hint()
        await awaitExplainTask(closing)
        XCTAssertTrue(closing.openExplainLesson(owner: closingOwner))
        let closingShown: VisionLessonPresentation = try XCTUnwrap(closing.lessonPresentation)
        XCTAssertTrue(closingStore.boardClosed(app: closingApp, owner: closingOwner))
        XCTAssertTrue(closing.isEnded)
        XCTAssertNil(closing.lessonPresentation)
        XCTAssertNil(closingGame.explainLesson)
        XCTAssertFalse(VisionLessonSheet.close(session: closing, presentation: closingShown))
        XCTAssertEqual(runs(closingGame), 0)
    }
}
