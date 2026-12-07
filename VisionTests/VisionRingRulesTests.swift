import XCTest
import SudokuCore
@testable import SudokuVision

/// Ring state (PLAN-visionos §5.1, §5.3, §5.4): the pure rules, then the same rules driven through a session
/// against the shared `GameModel` on a fixture.
final class VisionRingRulesTests: XCTestCase {
    private let given: VisionCellFacts = VisionCellFacts(isEditable: false, value: 6)
    private let empty: VisionCellFacts = VisionCellFacts(isEditable: true, value: 0)
    private let filled: VisionCellFacts = VisionCellFacts(isEditable: true, value: 4)

    // MARK: - Pure rules

    /// §5.1: an empty editable cell opens the ring at once; a given or hinted cell never does.
    func testTapEmptyAndGivenCells() {
        var result: VisionCellTapResult = VisionRingRules.tapCell(10, facts: empty, selected: nil, ringCell: nil,
                                                                  noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: 10, ringCell: 10))
        // Already selected and empty, ring closed: it opens, and the selection is not set again.
        result = VisionRingRules.tapCell(10, facts: empty, selected: 10, ringCell: nil, noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: nil, ringCell: 10))
        // The same in note mode (an empty cell with or without notes).
        result = VisionRingRules.tapCell(10, facts: empty, selected: 3, ringCell: nil, noteMode: true)
        XCTAssertEqual(result, VisionCellTapResult(select: 10, ringCell: 10))
        // Given: selection only; an open ring closes.
        result = VisionRingRules.tapCell(39, facts: given, selected: 10, ringCell: 10, noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: 39, ringCell: nil))
        result = VisionRingRules.tapCell(39, facts: given, selected: 39, ringCell: nil, noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: nil, ringCell: nil))
    }

    /// §5.3: the ring glides to another empty cell without closing; a pinch on its own cell closes it and the
    /// selection stays.
    func testGlideAndCloseOnOwnCell() {
        var result: VisionCellTapResult = VisionRingRules.tapCell(11, facts: empty, selected: 10, ringCell: 10,
                                                                  noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: 11, ringCell: 11))
        result = VisionRingRules.tapCell(10, facts: empty, selected: 10, ringCell: 10, noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: nil, ringCell: nil))
        result = VisionRingRules.tapCell(10, facts: empty, selected: 10, ringCell: 10, noteMode: true)
        XCTAssertEqual(result, VisionCellTapResult(select: nil, ringCell: nil))
    }

    /// KT decision D6: a cell the player filled takes two steps; in note mode it never gets a ring (§5.4).
    func testFilledCellTakesTwoSteps() {
        var result: VisionCellTapResult = VisionRingRules.tapCell(20, facts: filled, selected: 10, ringCell: nil,
                                                                  noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: 20, ringCell: nil), "first pinch: select, no ring")
        result = VisionRingRules.tapCell(20, facts: filled, selected: 20, ringCell: nil, noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: nil, ringCell: 20), "second pinch: the ring opens")
        result = VisionRingRules.tapCell(20, facts: filled, selected: 20, ringCell: 20, noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: nil, ringCell: nil), "third pinch: it closes")
        // An open ring elsewhere closes when a filled cell is pinched.
        result = VisionRingRules.tapCell(20, facts: filled, selected: 10, ringCell: 10, noteMode: false)
        XCTAssertEqual(result, VisionCellTapResult(select: 20, ringCell: nil))
        // Note mode: no ring on a filled cell, however often it is pinched.
        result = VisionRingRules.tapCell(20, facts: filled, selected: 20, ringCell: nil, noteMode: true)
        XCTAssertEqual(result, VisionCellTapResult(select: nil, ringCell: nil))
    }

    /// §5.3, §5.7: exhausted digits are disabled for entries and enabled for notes (the iOS pad's rule).
    func testBeadEnabledAndRim() {
        XCTAssertTrue(VisionRingRules.beadEnabled(remaining: 3, noteMode: false))
        XCTAssertFalse(VisionRingRules.beadEnabled(remaining: 0, noteMode: false))
        XCTAssertTrue(VisionRingRules.beadEnabled(remaining: 0, noteMode: true))
        XCTAssertTrue(VisionRingRules.beadEnabled(remaining: 9, noteMode: true))
        XCTAssertEqual(VisionRingRules.rimSegments(remaining: 0), 0)
        XCTAssertEqual(VisionRingRules.rimSegments(remaining: 4), 4)
        XCTAssertEqual(VisionRingRules.rimSegments(remaining: 9), 9)
        XCTAssertEqual(VisionRingRules.rimSegments(remaining: 12), 9)
        XCTAssertEqual(VisionRingRules.rimSegments(remaining: -1), 0)
    }

    func testBeadOn() {
        let notes: UInt16 = (1 << 2) | (1 << 6)  // 3 and 7
        XCTAssertTrue(VisionRingRules.beadOn(digit: 3, value: 0, notes: notes, noteMode: true))
        XCTAssertTrue(VisionRingRules.beadOn(digit: 7, value: 0, notes: notes, noteMode: true))
        XCTAssertFalse(VisionRingRules.beadOn(digit: 4, value: 0, notes: notes, noteMode: true))
        XCTAssertFalse(VisionRingRules.beadOn(digit: 3, value: 0, notes: notes, noteMode: false))
        XCTAssertTrue(VisionRingRules.beadOn(digit: 4, value: 4, notes: 0, noteMode: false))
        XCTAssertFalse(VisionRingRules.beadOn(digit: 5, value: 4, notes: 0, noteMode: false))
        XCTAssertFalse(VisionRingRules.beadOn(digit: 0, value: 0, notes: 0x1FF, noteMode: true))
    }

    /// §5.3, §5.4: a placed digit closes the ring; the same digit toggled off leaves it open; notes keep it open.
    func testRingAfterBeadAndModeChange() {
        XCTAssertNil(VisionRingRules.ringAfterBead(ringCell: 10, facts: filled, noteMode: false))
        XCTAssertEqual(VisionRingRules.ringAfterBead(ringCell: 10, facts: empty, noteMode: false), 10)
        XCTAssertEqual(VisionRingRules.ringAfterBead(ringCell: 10, facts: empty, noteMode: true), 10)
        XCTAssertNil(VisionRingRules.ringAfterBead(ringCell: nil, facts: empty, noteMode: true))
        // The clasp or the ornament toggle while the ring is open.
        XCTAssertEqual(VisionRingRules.ringAfterModeChange(ringCell: 10, facts: empty, noteMode: true), 10)
        XCTAssertEqual(VisionRingRules.ringAfterModeChange(ringCell: 10, facts: empty, noteMode: false), 10)
        XCTAssertNil(VisionRingRules.ringAfterModeChange(ringCell: 10, facts: filled, noteMode: true))
        XCTAssertEqual(VisionRingRules.ringAfterModeChange(ringCell: 10, facts: filled, noteMode: false), 10)
        XCTAssertNil(VisionRingRules.ringAfterModeChange(ringCell: nil, facts: nil, noteMode: true))
        XCTAssertNil(VisionRingRules.ringAfterAction())
    }

    func testLaunchOptions() {
        XCTAssertNil(VisionLaunchOptions(arguments: ["app"]).ring)
        XCTAssertFalse(VisionLaunchOptions(arguments: ["app"]).opensBoardWithOpenWindow)
        XCTAssertEqual(VisionLaunchOptions(arguments: ["app", "-vision-ring", "auto"]).ring,
                       VisionRingRequest.selected)
        XCTAssertEqual(VisionLaunchOptions(arguments: ["app", "-vision-ring", "corner"]).ring,
                       VisionRingRequest.corner)
        XCTAssertEqual(VisionLaunchOptions(arguments: ["app", "-vision-ring", "44"]).ring,
                       VisionRingRequest.cell(44))
        XCTAssertEqual(VisionLaunchOptions(arguments: ["app", "-vision-ring", "99"]).ring,
                       VisionRingRequest.selected)
        XCTAssertTrue(VisionLaunchOptions(arguments: ["app", "-vision-window", "open"]).opensBoardWithOpenWindow)
        XCTAssertFalse(VisionLaunchOptions(arguments: ["app", "-vision-window", "push"]).opensBoardWithOpenWindow)
        XCTAssertFalse(VisionLaunchOptions(arguments: ["app"]).completesAtLoad)
        XCTAssertTrue(VisionLaunchOptions(arguments: ["app", "-vision-complete", "1"]).completesAtLoad)
        XCTAssertFalse(VisionLaunchOptions(arguments: ["app", "-vision-complete", "0"]).completesAtLoad)
        XCTAssertFalse(VisionLaunchOptions(arguments: ["app", "-vision-complete"]).completesAtLoad)
        // The arguments are independent of each other.
        let both: VisionLaunchOptions = VisionLaunchOptions(arguments: ["app", "-vision-ring", "76",
                                                                        "-vision-complete", "1"])
        XCTAssertEqual(both.ring, VisionRingRequest.cell(76))
        XCTAssertTrue(both.completesAtLoad)
        XCTAssertFalse(both.opensBoardWithOpenWindow)
    }

    /// The CI ring screenshots `-vision-ring 40` (centre) and `-vision-ring 76` (bottom edge, middle column) on
    /// `classic-progress`: both cells are empty and editable there, so the ring opens on the cell the shot names and
    /// not on a fallback.
    @MainActor
    func testScreenshotRingCellsAreEmptyOnClassicProgress() throws {
        for cell in [40, 76] {
            let (app, store) = VisionTestSupport.fixtureApp("classic-progress", ring: VisionRingRequest.cell(cell))
            let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
            let loaded: GameModel = try XCTUnwrap(session.game)
            XCTAssertEqual(session.ringCell, cell)
            XCTAssertEqual(loaded.selected, cell)
        }
    }

    /// `-vision-complete 1` (the CI victory screenshot) on `classic-almost`: the one empty cell r9c1 (index 72) is
    /// filled through the shared model and the game completes the normal way, with no bead and no ring.
    @MainActor
    func testCompleteRequestFinishesClassicAlmost() throws {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.fixture = "classic-almost"
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.completesAtLoad = true
        options.ring = VisionRingRequest.selected
        let app: AppModel = AppModel(config: config)
        let store: VisionSessionStore = VisionSessionStore(options: options)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertTrue(game.isCompleted)
        XCTAssertTrue(game.showsCompletion)
        XCTAssertFalse(session.completedByBead)
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(game.state.cells[72].value, 9)
        XCTAssertEqual(VisionGameSession.unsolvedCells(of: game.state), [])
        XCTAssertEqual(game.state.hintsUsed, 1)
        XCTAssertEqual(game.state.mistakes, 0)

        // Without the argument the same fixture loads unfinished, with r9c1 its one unsolved cell.
        let (plainApp, plainStore) = VisionTestSupport.fixtureApp("classic-almost")
        let plain: VisionGameSession = try XCTUnwrap(plainStore.attach(app: plainApp))
        let unfinished: GameModel = try XCTUnwrap(plain.game)
        XCTAssertFalse(unfinished.isCompleted)
        XCTAssertFalse(unfinished.showsCompletion)
        XCTAssertEqual(VisionGameSession.unsolvedCells(of: unfinished.state), [72])

        // The argument counts only in a `-uitest*` launch: a session made for a launch that is not one ignores it.
        let (gateApp, _) = VisionTestSupport.fixtureApp("classic-almost")
        let launch: GameLaunch = try XCTUnwrap(VisionNavigation.boardLaunch(gateApp.path))
        let gateStore: VisionSessionStore = VisionSessionStore(options: options)
        let gated: VisionGameSession = gateStore.session(for: launch, isUITest: false)
        gated.start(app: gateApp)
        let gatedGame: GameModel = try XCTUnwrap(gated.game)
        XCTAssertFalse(gatedGame.isCompleted)
    }

    // MARK: - Through a session, against the shared model

    /// The whole §5.3 table on the `classic-progress` fixture (r2c2, index 10, is the one empty cell of rows 1-4;
    /// its solution digit is 7; r5c4, index 39, is a given and selected).
    @MainActor
    func testSessionDrivesTheSharedModel() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        XCTAssertEqual(game.selected, 39)
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(game.state.cells[10].value, 0)

        // Empty cell: the ring opens at once.
        session.tapCell(10)
        XCTAssertEqual(game.selected, 10)
        XCTAssertEqual(session.ringCell, 10)

        // Entry: the digit is placed and the ring closes.
        session.tapBead(7)
        XCTAssertEqual(game.state.cells[10].value, 7)
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(session.lastCommit, VisionCommit(serial: 1, digit: 7, cell: 10))

        // A bead pinch with no ring changes nothing.
        session.tapBead(3)
        XCTAssertEqual(game.state.cells[10].value, 7)

        // The filled cell is the selection: a pinch opens the ring; the same digit clears it and the ring stays.
        session.tapCell(10)
        XCTAssertEqual(session.ringCell, 10)
        session.tapBead(7)
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(session.ringCell, 10)
        XCTAssertEqual(session.lastCommit?.serial, 1, "a cleared cell is not a commit")

        // A given cell: the ring closes and the selection moves.
        session.tapCell(39)
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(game.selected, 39)

        // Note mode from the clasp or the ornament: the ring stays open on an empty cell and toggles marks.
        session.tapCell(10)
        session.toggleNotes()
        XCTAssertTrue(game.noteMode)
        XCTAssertEqual(session.ringCell, 10)
        session.tapBead(3)
        session.tapBead(8)
        XCTAssertEqual(game.state.cells[10].value, 0)
        XCTAssertEqual(game.state.cells[10].notes, (UInt16(1) << 2) | (UInt16(1) << 7))
        XCTAssertEqual(session.ringCell, 10, "the ring stays open for several marks")
        session.tapBead(3)
        XCTAssertEqual(game.state.cells[10].notes, UInt16(1) << 7)
        XCTAssertEqual(session.lastCommit?.serial, 1, "a note is not a commit")

        // Pinching the cell closes the ring; the selection stays.
        session.tapCell(10)
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(game.selected, 10)

        // Undo closes the ring.
        session.tapCell(10)
        XCTAssertEqual(session.ringCell, 10)
        session.undo()
        XCTAssertNil(session.ringCell)

        // Empty space closes it too.
        session.toggleNotes()
        XCTAssertFalse(game.noteMode)
        session.tapCell(10)
        session.closeRing()
        XCTAssertNil(session.ringCell)
        XCTAssertEqual(game.selected, 10)

        // An inactive window closes it.
        session.tapCell(10)
        session.setSceneActive(false)
        XCTAssertNil(session.ringCell)
    }

    /// D6 through the model: a filled cell that is not the selection needs two pinches; in note mode it gets none.
    @MainActor
    func testSessionFilledCellTwoSteps() throws {
        let (app, store) = VisionTestSupport.fixtureApp("classic-progress")
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: app))
        let game: GameModel = try XCTUnwrap(session.game)
        // r5c2 (index 37) holds the fixture's wrong 5, a digit the player placed.
        XCTAssertEqual(game.state.cells[37].value, 5)
        XCTAssertTrue(game.state.isEditable(37))
        session.tapCell(37)
        XCTAssertEqual(game.selected, 37)
        XCTAssertNil(session.ringCell)
        session.tapCell(37)
        XCTAssertEqual(session.ringCell, 37)
        // Note mode comes on while the ring is open on a filled cell: it closes.
        session.toggleNotes()
        XCTAssertNil(session.ringCell)
        session.tapCell(37)
        XCTAssertNil(session.ringCell, "no ring on a filled cell in note mode")
        // The bead of another digit replaces the entry (entry mode).
        session.toggleNotes()
        session.tapCell(37)
        XCTAssertEqual(session.ringCell, 37)
        session.tapBead(9)
        XCTAssertEqual(game.state.cells[37].value, 9)
        XCTAssertNil(session.ringCell)
    }

    /// The `-vision-ring` debug argument picks an empty editable cell from the loaded state.
    @MainActor
    func testDebugRingCell() throws {
        let app: AppModel = VisionTestSupport.hermeticApp()
        let game: GameModel = UITestFixtures.classicProgress(app: app)
        let facts: [VisionCellFacts] = VisionGameSession.facts(of: game.state)
        XCTAssertEqual(facts.count, 81)
        func qualifies(_ i: Int) -> Bool {
            return facts[i].isEditable && facts[i].isEmpty
        }
        XCTAssertEqual(VisionRingRules.debugRingCell(VisionRingRequest.cell(10), selected: 39, facts: facts), 10)
        XCTAssertEqual(VisionRingRules.debugRingCell(VisionRingRequest.selected, selected: 10, facts: facts), 10)
        let auto: Int = try XCTUnwrap(VisionRingRules.debugRingCell(VisionRingRequest.selected, selected: 39,
                                                                    facts: facts))
        XCTAssertTrue(qualifies(auto), "cell \(auto)")
        let corner: Int = try XCTUnwrap(VisionRingRules.debugRingCell(VisionRingRequest.corner, selected: 39,
                                                                      facts: facts))
        XCTAssertTrue(qualifies(corner), "cell \(corner)")
        // A given cell asked for by index falls back to an empty one.
        let fallback: Int = try XCTUnwrap(VisionRingRules.debugRingCell(VisionRingRequest.cell(39), selected: nil,
                                                                        facts: facts))
        XCTAssertTrue(qualifies(fallback))
        // A full board has none.
        let full: [VisionCellFacts] = [VisionCellFacts](repeating: VisionCellFacts(isEditable: false, value: 1),
                                                        count: 81)
        XCTAssertNil(VisionRingRules.debugRingCell(VisionRingRequest.corner, selected: nil, facts: full))

        // And a session of a `-uitest` launch with the argument opens the ring on such a cell.
        let (fixtureApp, store) = VisionTestSupport.fixtureApp("classic-notes", ring: VisionRingRequest.corner)
        let session: VisionGameSession = try XCTUnwrap(store.attach(app: fixtureApp))
        let loaded: GameModel = try XCTUnwrap(session.game)
        let cell: Int = try XCTUnwrap(session.ringCell)
        XCTAssertEqual(loaded.selected, cell)
        XCTAssertEqual(loaded.state.cells[cell].value, 0)
        XCTAssertTrue(loaded.state.isEditable(cell))
        // The board window may report a non-active phase before it is active: the ring is open again afterwards.
        session.setSceneActive(false)
        XCTAssertNil(session.ringCell)
        session.setSceneActive(true)
        let reopened: Int = try XCTUnwrap(session.ringCell)
        XCTAssertEqual(loaded.selected, reopened)
        XCTAssertEqual(loaded.state.cells[reopened].value, 0)
        XCTAssertTrue(loaded.state.isEditable(reopened))
        // Without the argument nothing reopens it.
        let (plainApp, plainStore) = VisionTestSupport.fixtureApp("classic-notes")
        let plain: VisionGameSession = try XCTUnwrap(plainStore.attach(app: plainApp))
        XCTAssertNil(plain.ringCell)
        plain.setSceneActive(true)
        XCTAssertNil(plain.ringCell)
    }
}

/// Hermetic models for the Vision tests (a fresh temporary `FileStore` each).
@MainActor
enum VisionTestSupport {
    static func hermeticApp() -> AppModel {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    /// An app launched with `-uitest-fixture <name>` (its path holds the fixture's game route) and a session store.
    static func fixtureApp(_ name: String, ring: VisionRingRequest? = nil) -> (AppModel, VisionSessionStore) {
        var config: UITestConfig = UITestConfig()
        config.isUITest = true
        config.fixture = name
        var options: VisionLaunchOptions = VisionLaunchOptions()
        options.ring = ring
        return (AppModel(config: config), VisionSessionStore(options: options))
    }

    /// A fresh directory for a store that is reopened within a test.
    nonisolated static func temporaryDirectory() -> URL {
        let url: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("vision-tests-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func plainConfig() -> UITestConfig {
        return UITestConfig()
    }
}
