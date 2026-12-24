import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P11 (B10, KT's decision D4 = B): which game screen grows out of what, when the app zooms at all, and which of
/// the system's zoom gestures a game keeps. The zoom itself is for `test18_TabBarPop`, `test33_HomeCardZoom` and the
/// recordings of `MotionReviewTests`.
final class ZoomTransitionTests: XCTestCase {

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    @MainActor
    private static func level(_ n: Int) -> GenerationRequest {
        return AppModel.levelRequest(mode: GameMode.classic, preset: Preset.easy, level: n)
    }

    /// A save of level 12 with some digits.
    @MainActor
    private static func save() -> SaveGame {
        let app: AppModel = makeApp()
        let game: GameModel = UITestFixtures.classicProgress(app: app)
        return SaveGame(request: level(12), baseSeed: 1, state: game.state, elapsedSeconds: 312, noteMode: false,
                        selectedCell: nil, assisted: false, startedAt: nil)
    }

    /// What the game on top of `app` grows out of when its screen is made now.
    @MainActor
    private static func source(_ app: AppModel) throws -> ZoomSource? {
        guard case .game(let launch) = try XCTUnwrap(app.path.last) else {
            XCTFail("no game on top: \(app.path)")
            return nil
        }
        return ZoomSource.game(launch, openedFrom: app.gameOpener)
    }

    // MARK: - Opened from the home card

    /// 「开始」 and 「继续」 open the same games as before, and remember the card.
    @MainActor
    func testTheHomeCardOpensItsGame() throws {
        let app: AppModel = ZoomTransitionTests.makeApp()
        XCTAssertNil(app.gameOpener)
        app.startHero()
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(ZoomTransitionTests.level(1)))])
        XCTAssertEqual(try ZoomTransitionTests.source(app), ZoomSource.homeCard)

        app.leaveGame()
        app.storeSave(ZoomTransitionTests.save(), refreshRecent: true)
        app.startHero()
        XCTAssertEqual(app.path, [Route.game(GameLaunch.resume(SaveSlot.main))])
        XCTAssertEqual(try ZoomTransitionTests.source(app), ZoomSource.homeCard)
    }

    /// 下一关 after a game from the card: the next game goes back into the card, which then shows it.
    @MainActor
    func testTheNextGameGoesBackToTheCard() throws {
        let app: AppModel = ZoomTransitionTests.makeApp()
        app.startHero()
        app.playNext(after: ZoomTransitionTests.level(1))
        XCTAssertEqual(app.path, [Route.game(GameLaunch.generate(ZoomTransitionTests.level(2)))])
        XCTAssertEqual(try ZoomTransitionTests.source(app), ZoomSource.homeCard)
    }

    // MARK: - Opened from a level tile

    @MainActor
    func testALevelTileOpensItsGame() throws {
        let app: AppModel = ZoomTransitionTests.makeApp()
        app.openLevels(Preset.easy)
        app.openLevelTile(mode: GameMode.classic, preset: Preset.easy, level: 7)
        let list: Route = Route.levels(GameMode.classic, Preset.easy)
        XCTAssertEqual(app.path, [list, Route.game(GameLaunch.generate(ZoomTransitionTests.level(7)))])
        XCTAssertEqual(try ZoomTransitionTests.source(app), ZoomSource.level(7))

        // 下一关 on the victory screen: the tile of the new level.
        app.playNext(after: ZoomTransitionTests.level(7))
        XCTAssertEqual(app.path, [list, Route.game(GameLaunch.generate(ZoomTransitionTests.level(8)))])
        XCTAssertEqual(try ZoomTransitionTests.source(app), ZoomSource.level(8))
    }

    // MARK: - Everything else slides

    /// The docked 下一关, 无限, 自定义, a resumed slot and the quick actions slide in, also right after a game that zoomed.
    @MainActor
    func testOtherGamesSlide() throws {
        let easy: Difficulty = Difficulty.preset(Preset.easy)
        let openings: [(name: String, open: @MainActor (AppModel) -> Void)] = [
            (name: "docked 下一关", open: { (app: AppModel) in
                app.openLevels(Preset.easy)
                app.startLevel(mode: GameMode.classic, preset: Preset.easy, level: 3)
            }),
            (name: "无限", open: { (app: AppModel) in
                app.openInfinite()
                app.startInfinite(mode: GameMode.classic, difficulty: easy)
            }),
            (name: "自定义", open: { (app: AppModel) in
                app.startCustomInfinite(mode: GameMode.classic, classic: ClassicCustom(clues: 30, maxTechnique: 3),
                                        killer: app.settings.killerCustom)
            }),
            (name: "继续游戏 quick action", open: { (app: AppModel) in
                app.storeSave(ZoomTransitionTests.save(), refreshRecent: true)
                app.perform(QuickAction.resume)
            }),
            (name: "经典数独 quick action", open: { (app: AppModel) in
                app.storeSave(ZoomTransitionTests.save(), refreshRecent: true)
                app.perform(QuickAction.classic)
            }),
            (name: "杀手数独 quick action", open: { (app: AppModel) in app.perform(QuickAction.killer) }),
        ]
        for opening in openings {
            let app: AppModel = ZoomTransitionTests.makeApp()
            app.startHero()
            XCTAssertEqual(app.gameOpener, GameOpener.homeCard, opening.name)
            app.leaveGame()
            opening.open(app)
            XCTAssertNil(app.gameOpener, opening.name)
            XCTAssertNil(try ZoomTransitionTests.source(app), opening.name)
        }
        XCTAssertNil(ZoomSource.game(GameLaunch.fixture("classic-progress"), openedFrom: nil))
    }

    /// A game that replaces one that slid in slides out again.
    @MainActor
    func testReplacingKeepsTheSlide() throws {
        let app: AppModel = ZoomTransitionTests.makeApp()
        app.openLevels(Preset.easy)
        app.startLevel(mode: GameMode.classic, preset: Preset.easy, level: 3)
        app.playNext(after: ZoomTransitionTests.level(3))
        XCTAssertNil(try ZoomTransitionTests.source(app))
    }

    /// Only a level has a tile.
    func testOnlyALevelHasATile() {
        let infinite = GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.easy),
                                         source: SeedSource.infinite(4))
        XCTAssertNil(ZoomSource.game(GameLaunch.generate(infinite), openedFrom: GameOpener.levelTile))
        XCTAssertNil(ZoomSource.game(GameLaunch.resume(SaveSlot.main), openedFrom: GameOpener.levelTile))
        XCTAssertNotEqual(ZoomSource.level(1), ZoomSource.level(2))
        XCTAssertNotEqual(ZoomSource.homeCustom, ZoomSource.infiniteCustom)
    }

    // MARK: - When the app zooms

    /// Always for players; in UI tests only with `-uitest-animations on`, so the screenshots see no transition.
    func testZoomsOnlyWhereTransitionsRun() {
        XCTAssertTrue(ZoomMotion.isOn(UITestConfig()))
        XCTAssertFalse(ZoomMotion.isOn(UITestConfig(arguments: ["-uitest", "1"])))
        XCTAssertFalse(ZoomMotion.isOn(UITestConfig(arguments: ["-uitest", "1", "-uitest-motion", "1"])))
        XCTAssertTrue(ZoomMotion.isOn(UITestConfig(arguments: ["-uitest", "1", "-uitest-animations", "on"])))
    }

    // MARK: - Gestures

    func testTheEdgeSwipeStays() {
        XCTAssertFalse(ZoomGestures.isSwitchedOff(ZoomGestures.edgeSwipe))
        XCTAssertTrue(ZoomGestures.isSwitchedOff("com.apple.UIKit.ZoomInteractiveDismissSwipeDown"))
        XCTAssertTrue(ZoomGestures.isSwitchedOff("com.apple.UIKit.ZoomInteractiveDismissPinch"))
        XCTAssertFalse(ZoomGestures.isSwitchedOff(nil))
        XCTAssertFalse(ZoomGestures.isSwitchedOff("com.apple.UIKit.ContextMenuDismissalTap"))
    }

    /// On a really zoomed screen the swipe down is off and the edge swipe is on, also on the second push, which is a
    /// new screen with gestures of its own. This is the test that fails when an iOS renames them (`ZoomGestures`).
    @MainActor
    func testAZoomedScreenKeepsOnlyTheEdgeSwipe() async throws {
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap {
            (scene: UIScene) -> UIWindowScene? in
            return scene as? UIWindowScene
        }
        let scene: UIWindowScene = try XCTUnwrap(scenes.first)
        let pages: ZoomedPages = ZoomedPages()
        let window: UIWindow = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: TileAndPage(pages: pages))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
        }
        try await Task.sleep(for: .milliseconds(500))
        for push in 1...2 {
            pages.path = [push]
            try await Task.sleep(for: .seconds(1.2))
            let found: [String: Bool] = ZoomTransitionTests.zoomGestures(in: window)
            XCTAssertEqual(found[ZoomGestures.edgeSwipe], true, "push \(push): the swipe back: \(found)")
            for name in ZoomGestures.switchedOff.sorted() {
                XCTAssertEqual(found[name], false, "push \(push): \(name) is on, or UIKit renamed it: \(found)")
            }
            pages.path = []
            try await Task.sleep(for: .seconds(1.2))
        }
    }

    /// The zoom's gestures below `view` by name, each with whether it is on.
    @MainActor
    private static func zoomGestures(in view: UIView) -> [String: Bool] {
        var found: [String: Bool] = [:]
        for gesture in view.gestureRecognizers ?? [] {
            if let name = gesture.name, name.hasPrefix(ZoomGestures.prefix) {
                found[name] = gesture.isEnabled
            }
        }
        for child in view.subviews {
            for (name, isOn) in zoomGestures(in: child) {
                found[name] = isOn
            }
        }
        return found
    }
}

/// The path of `TileAndPage`.
@MainActor
@Observable
private final class ZoomedPages {
    var path: [Int] = []
}

/// A tile and the page that zooms out of it, marked as the home card and the game screen are.
private struct TileAndPage: View {
    @Bindable var pages: ZoomedPages
    @Namespace private var space

    var body: some View {
        NavigationStack(path: $pages.path) {
            Text(verbatim: "Tile")
                .padding(40)
                .zoomSource(ZoomSource.homeCard, cornerRadius: 28)
                .navigationDestination(for: Int.self) { (page: Int) in
                    Text(verbatim: "Page \(page)")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            ZoomGestureGuard()
                        }
                        .zoomDestination(ZoomSource.homeCard)
                }
        }
        .environment(\.zoomNamespace, space)
    }
}
