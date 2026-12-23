import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P7: the transitions of 讲解 (B5) and the look of its panel (A11). `ExplainStage` is a pure value, so the old
/// scene, the new scene, the fade between them, quick repeated steps and Reduce Motion are checked without a clock;
/// what the layers look like half way is rendered with `ImageRenderer`.
final class ExplainStageTests: XCTestCase {

    // MARK: - Fixtures

    @MainActor
    private static func makeApp() -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        return AppModel(config: config)
    }

    /// A full board of digits, nothing highlighted.
    private static func plainScene() -> ExplainScene {
        let values: [UInt8] = (0..<81).map { (i: Int) -> UInt8 in UInt8((i + i / 9) % 9 + 1) }
        return ExplainScene.plain(values: values, givens: [Bool](repeating: true, count: 81), wrong: [],
                                  wrongValues: values)
    }

    /// `plainScene` with the spotlight on one cell. Every other cell is the same.
    private static func spotlight(on cell: Int) -> ExplainScene {
        var scene: ExplainScene = plainScene()
        scene.cells[cell].fill = ExplainFill.target
        return scene
    }

    private static let plain: ExplainStageBoard = ExplainStageBoard.explain(plainScene())
    private static let first: ExplainStageBoard = ExplainStageBoard.explain(spotlight(on: 40))
    private static let second: ExplainStageBoard = ExplainStageBoard.explain(spotlight(on: 41))

    // MARK: - Old scene, new scene, progress

    func testAtRestThereIsOneOpaqueLayer() {
        let stage: ExplainStage = ExplainStage(ExplainStageBoard.game)
        XCTAssertEqual(stage.layers.count, 1)
        XCTAssertEqual(stage.current.board, ExplainStageBoard.game)
        XCTAssertEqual(stage.current.opacity, 1)
        XCTAssertTrue(stage.current.isCurrent)
    }

    /// The new board starts unseen on top of the old one, which stays opaque and is no longer the current one: that is
    /// what takes it out of the accessibility tree and out of reach (`ExplainStageLayers`).
    func testNewSceneStartsUnseenOverTheOpaqueOldOne() throws {
        var stage: ExplainStage = ExplainStage(ExplainStageBoard.game)
        let id: Int = try XCTUnwrap(stage.show(ExplainStageTests.first, motion: true))
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> ExplainStageBoard in layer.board },
                       [ExplainStageBoard.game, ExplainStageTests.first])
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> Double in layer.opacity }, [1, 0])
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> Bool in layer.isCurrent }, [false, true])
        XCTAssertEqual(stage.current.id, id)
        XCTAssertNotEqual(stage.layers[0].id, id)
    }

    func testProgressRunsFromTheOldSceneToTheNewOne() throws {
        var stage: ExplainStage = ExplainStage(ExplainStageBoard.game)
        let id: Int = try XCTUnwrap(stage.show(ExplainStageTests.first, motion: true))
        for progress in [0.25, 0.5, 1] as [Double] {
            stage.advance(id, to: progress)
            XCTAssertEqual(stage.layers.count, 2, "the old scene stays until the fade has ended")
            XCTAssertEqual(stage.layers[0].opacity, 1, "the old scene never fades")
            XCTAssertEqual(stage.current.opacity, progress, accuracy: 1e-12)
        }
        stage.advance(id, to: 1.5)
        XCTAssertEqual(stage.current.opacity, 1)
        stage.advance(id, to: -1)
        XCTAssertEqual(stage.current.opacity, 0)

        stage.settle(id)
        XCTAssertEqual(stage.layers.count, 1, "the old scene is gone after the fade")
        XCTAssertEqual(stage.current.id, id)
        XCTAssertEqual(stage.current.board, ExplainStageTests.first)
        XCTAssertEqual(stage.current.opacity, 1)
        XCTAssertTrue(stage.current.isCurrent)
    }

    /// The board that is shown already starts no fade: the game's own moves, a redraw, a rotation.
    func testTheSameBoardStartsNoFade() {
        var stage: ExplainStage = ExplainStage(ExplainStageTests.first)
        let before: ExplainStage = stage
        XCTAssertNil(stage.show(ExplainStageTests.first, motion: true))
        XCTAssertEqual(stage, before)
        XCTAssertNil(stage.show(ExplainStageTests.first, motion: false))
        XCTAssertEqual(stage, before)
    }

    /// The first frame of a new board is drawn before the stage hears of it (`ExplainStageView.body`), with the very
    /// layers the stage then has.
    func testFirstFrameIsTheStageBeforeTheFade() {
        for motion in [true, false] {
            var stage: ExplainStage = ExplainStage(ExplainStageTests.first)
            let drawn: ExplainStage = stage.showing(ExplainStageTests.second, motion: motion)
            XCTAssertEqual(stage.current.board, ExplainStageTests.first, "showing changes nothing")
            stage.show(ExplainStageTests.second, motion: motion)
            XCTAssertEqual(drawn, stage, "motion \(motion)")
            XCTAssertEqual(stage.showing(ExplainStageTests.second, motion: motion), stage, "motion \(motion)")
        }
    }

    // MARK: - Quick repeated steps

    /// ▶ ▶ within one fade: the first fade runs on under the second, and each end removes only what it covers.
    func testQuickStepsStackAndUnwindInOrder() throws {
        var stage: ExplainStage = ExplainStage(ExplainStageTests.plain)
        let one: Int = try XCTUnwrap(stage.show(ExplainStageTests.first, motion: true))
        stage.advance(one, to: 0.4)
        let two: Int = try XCTUnwrap(stage.show(ExplainStageTests.second, motion: true))
        XCTAssertNotEqual(one, two)
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> Double in layer.opacity }, [1, 0.4, 0],
                       "a step during a fade changes nothing that is on the screen")
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> Bool in layer.isCurrent },
                       [false, false, true], "only the newest card can be found and touched")

        stage.settle(one)
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> Int in layer.id }, [one, two])
        XCTAssertEqual(stage.layers[0].opacity, 1)
        stage.settle(two)
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> Int in layer.id }, [two])
        XCTAssertEqual(stage.current.board, ExplainStageTests.second)
    }

    /// The end of the newest fade clears everything below it; the end of an older one then finds nothing to do.
    func testALateEndOfAnOlderFadeChangesNothing() throws {
        var stage: ExplainStage = ExplainStage(ExplainStageTests.plain)
        let one: Int = try XCTUnwrap(stage.show(ExplainStageTests.first, motion: true))
        let two: Int = try XCTUnwrap(stage.show(ExplainStageTests.second, motion: true))
        stage.settle(two)
        let settled: ExplainStage = stage
        XCTAssertEqual(settled.layers.count, 1)
        stage.advance(one, to: 1)
        stage.settle(one)
        XCTAssertEqual(stage, settled)
    }

    /// ▶ ◀ within one fade: the first card comes back as a layer of its own, never as the one that is fading out.
    func testStepForthAndBackIsTwoFades() throws {
        var stage: ExplainStage = ExplainStage(ExplainStageTests.first)
        let start: Int = stage.current.id
        let forth: Int = try XCTUnwrap(stage.show(ExplainStageTests.second, motion: true))
        let back: Int = try XCTUnwrap(stage.show(ExplainStageTests.first, motion: true))
        XCTAssertEqual(Set([start, forth, back]).count, 3)
        stage.settle(forth)
        stage.settle(back)
        XCTAssertEqual(stage.layers.map { (layer: ExplainStage.Layer) -> Int in layer.id }, [back])
        XCTAssertEqual(stage.current.board, ExplainStageTests.first)
    }

    // MARK: - Reduce Motion

    func testMotionOffShowsTheEndStateAtOnce() {
        var stage: ExplainStage = ExplainStage(ExplainStageBoard.game)
        let id: Int = stage.current.id
        XCTAssertNil(stage.show(ExplainStageTests.first, motion: false), "nothing to fade in")
        XCTAssertEqual(stage.layers.count, 1, "no outgoing scene")
        XCTAssertEqual(stage.current.board, ExplainStageTests.first)
        XCTAssertEqual(stage.current.opacity, 1)
        XCTAssertTrue(stage.current.isCurrent)
        XCTAssertEqual(stage.current.id, id, "the view stays and is updated in place, as before P7")
    }

    /// Reduce Motion turned on during a fade: the new scene is there at once and the old one gone.
    func testMotionTurnedOffDuringAFade() throws {
        var stage: ExplainStage = ExplainStage(ExplainStageBoard.game)
        let id: Int = try XCTUnwrap(stage.show(ExplainStageTests.first, motion: true))
        stage.advance(id, to: 0.3)
        let still: ExplainStage = stage.showing(ExplainStageTests.first, motion: false)
        XCTAssertEqual(still.layers.count, 1)
        XCTAssertEqual(still.current.board, ExplainStageTests.first)
        XCTAssertEqual(still.current.opacity, 1)
    }

    func testClosedGateHasNoAnimation() {
        XCTAssertEqual(ExplainMotion.duration, 0.22, accuracy: 1e-12)
        XCTAssertNotNil(ExplainMotion.animation(BoardMotion.isOn(reduceMotion: false, config: UITestConfig())))
        XCTAssertNil(ExplainMotion.animation(BoardMotion.isOn(reduceMotion: true, config: UITestConfig())))
        var uiTest = UITestConfig()
        uiTest.isUITest = true
        XCTAssertNil(ExplainMotion.animation(BoardMotion.isOn(reduceMotion: false, config: uiTest)),
                     "the screenshots show the end state")
    }

    // MARK: - A real game

    /// Killer, from 提示 to ✕: one fade per change of the card, none for a redraw, and one announcement per card although
    /// a panel on its way out and a new one may both ask for it.
    @MainActor
    func testOneFadeAndOneAnnouncementPerCard() async {
        let game: GameModel = UITestFixtures.killerProgress(app: ExplainStageTests.makeApp())
        var stage: ExplainStage = ExplainStage(ExplainStageBoard.shown(by: game))
        XCTAssertEqual(stage.current.board, ExplainStageBoard.game)
        game.erase()
        XCTAssertNil(stage.show(ExplainStageBoard.shown(by: game), motion: true), "a move in the game is no fade")

        game.openExplain()
        XCTAssertNotNil(stage.show(ExplainStageBoard.shown(by: game), motion: true), "opening")
        XCTAssertNotEqual(stage.current.board, ExplainStageBoard.game)
        await game.explain?.load()
        guard let explain = game.explain, explain.cards.count > 2 else {
            XCTFail("no cards")
            return
        }
        XCTAssertNotNil(stage.show(ExplainStageBoard.shown(by: game), motion: true), "the first card")
        XCTAssertTrue(explain.claimAnnouncement())

        let moves: [(name: String, run: () -> Void)] = [
            (name: "▶", run: { game.explainGoForward() }), (name: "▶", run: { game.explainGoForward() }),
            (name: "◀", run: { game.explainGoBack() }),
        ]
        for move in moves {
            move.run()
            XCTAssertNotNil(stage.show(ExplainStageBoard.shown(by: game), motion: true), move.name)
            XCTAssertNil(stage.show(ExplainStageBoard.shown(by: game), motion: true), move.name + ": redrawn")
            let claims: [Bool] = [explain.claimAnnouncement(), explain.claimAnnouncement()]
            XCTAssertEqual(claims, [true, false], move.name)
        }

        game.closeExplain()
        XCTAssertNotNil(stage.show(ExplainStageBoard.shown(by: game), motion: true), "closing")
        XCTAssertEqual(stage.current.board, ExplainStageBoard.game)
        stage.settle(stage.current.id)
        XCTAssertEqual(stage.layers.count, 1)
    }

    /// Minefield: ✓ writes the marks and moves to the next card, one fade for both. The layer on its way out keeps the
    /// marks as they were.
    @MainActor
    func testMinefieldApplyIsOneFade() async {
        let game: GameModel = UITestFixtures.mineProgress(app: ExplainStageTests.makeApp())
        game.openExplain()
        await game.mineExplain?.load()
        var stage: ExplainStage = ExplainStage(ExplainStageBoard.shown(by: game))
        guard case .mineExplain(let before, let marks) = stage.current.board else {
            XCTFail("not the minefield explanation")
            return
        }
        XCTAssertFalse(game.mineExplainApplyCells.isEmpty)
        game.applyMineExplainedStep()
        XCTAssertNotNil(stage.show(ExplainStageBoard.shown(by: game), motion: true))
        XCTAssertNil(stage.show(ExplainStageBoard.shown(by: game), motion: true))
        XCTAssertEqual(stage.layers.count, 2)
        XCTAssertEqual(stage.layers[0].board, ExplainStageBoard.mineExplain(before, hinted: marks))
        guard case .mineExplain(_, let after) = stage.current.board else {
            XCTFail("not the minefield explanation")
            return
        }
        XCTAssertFalse(marks.contains(true))
        XCTAssertTrue(after.contains(true), "the marks ✓ wrote are hinted")
    }

    // MARK: - What it looks like

    /// Points of one cell of the rendered boards, and pixels per point.
    private static let cell: CGFloat = 20
    private static let scale: CGFloat = 2
    private static let rails: CGFloat = 14

    /// RGBA pixels of a rendered view.
    private struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        /// The largest difference of one channel inside `area` (points).
        func step(to other: Pixels, in area: CGRect) -> Int {
            guard width == other.width, height == other.height else { return 255 }
            var most: Int = 0
            each(in: area) { (offset: Int) in
                for channel in 0..<4 {
                    most = max(most, abs(Int(bytes[offset + channel]) - Int(other.bytes[offset + channel])))
                }
            }
            return most
        }

        /// Mean red inside `area` (points).
        func red(in area: CGRect) -> Double {
            var total: Double = 0
            var count: Double = 0
            each(in: area) { (offset: Int) in
                total += Double(bytes[offset])
                count += 1
            }
            return count > 0 ? total / count : 0
        }

        private func each(in area: CGRect, _ body: (Int) -> Void) {
            let x0: Int = max(0, Int((area.minX * ExplainStageTests.scale).rounded()))
            let x1: Int = min(width, Int((area.maxX * ExplainStageTests.scale).rounded()))
            let y0: Int = max(0, Int((area.minY * ExplainStageTests.scale).rounded()))
            let y1: Int = min(height, Int((area.maxY * ExplainStageTests.scale).rounded()))
            guard x0 < x1, y0 < y1 else { return }
            for y in y0..<y1 {
                for x in x0..<x1 {
                    body((y * width + x) * 4)
                }
            }
        }
    }

    /// One layer, drawn and faded (`stageFade`) as `GameContent.stageLayer` does it.
    @MainActor
    @ViewBuilder
    private static func drawn(_ layer: ExplainStage.Layer) -> some View {
        switch layer.board {
        case .game:
            Color.clear
        case .explain(let scene):
            ExplainBoardView(scene: scene, cages: [], cageOf: [], isKiller: false, boardSide: cell * 9)
                .stageFade(layer)
        case .mineExplain(let scene, let hinted):
            MineExplainBoardView(scene: scene, hinted: hinted, boardSide: cell * 9)
                .stageFade(layer)
                .padding(BoardSurface.railInsets(rails))
        }
    }

    /// Why there is nothing to measure. Every stage drawn here has an opaque board at the bottom, so an empty bitmap is
    /// never what a stage looks like.
    private enum RenderFailure: Error {
        case noBitmap
        case nothingDrawn
    }

    @MainActor
    private static func render(_ stage: ExplainStage) throws -> Pixels {
        return try render(stage) { (layer: ExplainStage.Layer) in
            ExplainStageTests.drawn(layer)
        }
    }

    /// Draws `stage` straight into a bitmap of this test, at `scale` pixels per point. Not `ImageRenderer.uiImage`: on
    /// the iOS 27.2 simulator that can return an image nothing was drawn into. The first half-faded stage of a run came
    /// out without its board, and the next ones were right.
    @MainActor
    private static func render<Content: View>(
        _ stage: ExplainStage, @ViewBuilder layer: @escaping (ExplainStage.Layer) -> Content
    ) throws -> Pixels {
        let view = ExplainStageLayers(stage: stage, content: layer)
            .environment(\.colorScheme, ColorScheme.light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        var pixels: Pixels?
        renderer.render(rasterizationScale: scale) { (size: CGSize, draw: (CGContext) -> Void) in
            let width: Int = Int((size.width * scale).rounded())
            let height: Int = Int((size.height * scale).rounded())
            guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
            var bytes: [UInt8] = [UInt8](repeating: 0, count: width * height * 4)
            let hasContext: Bool = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                    return false
                }
                // Font smoothing is not meant for bitmaps, and could treat a digit inside a group differently.
                context.setShouldSmoothFonts(false)
                // `draw` has its origin at the bottom left, as the context has: row 0 of `bytes` is the top.
                context.scaleBy(x: scale, y: scale)
                draw(context)
                return true
            }
            if hasContext {
                pixels = Pixels(width: width, height: height, bytes: bytes)
            }
        }
        guard let result = pixels else { throw RenderFailure.noBitmap }
        guard result.bytes.contains(where: { (byte: UInt8) -> Bool in byte != 0 }) else {
            throw RenderFailure.nothingDrawn
        }
        return result
    }

    /// `old` with `new` faded in over it to `progress`.
    private static func fading(from old: ExplainStageBoard, to new: ExplainStageBoard,
                               progress: Double) throws -> ExplainStage {
        var stage: ExplainStage = ExplainStage(old)
        let id: Int = try XCTUnwrap(stage.show(new, motion: true))
        stage.advance(id, to: progress)
        return stage
    }

    /// Cell `i` of a rendered board without rails.
    private static func area(_ i: Int) -> CGRect {
        return CGRect(x: CGFloat(i % 9) * cell, y: CGFloat(i / 9) * cell, width: cell, height: cell)
    }

    /// The cells `plain` and `first` share, without the four corners: those are rounded and half transparent, so two
    /// boards cover more of the page there than one.
    private static let sharedCells: [Int] = (0..<81).filter { (i: Int) -> Bool in ![0, 8, 40, 72, 80].contains(i) }

    /// Half way through a step everything the two cards share is as it was, to the pixel; only the spotlight has moved
    /// part of the way. (A bare `opacity` instead of `stageFade` lets the page shine through every digit: black ink on
    /// white is then off by 255 × p × (1 − p), which is 48 at a quarter and 64 half way.)
    @MainActor
    func testSharedDigitsDoNotFlickerDuringAStep() throws {
        let old: Pixels = try ExplainStageTests.render(ExplainStage(ExplainStageTests.plain))
        let new: Pixels = try ExplainStageTests.render(ExplainStage(ExplainStageTests.first))
        XCTAssertEqual(old.width, Int(ExplainStageTests.cell * 9 * ExplainStageTests.scale))
        let spot: CGRect = ExplainStageTests.area(40)
        for progress in [0.25, 0.5, 0.75] as [Double] {
            let stage: ExplainStage = try ExplainStageTests.fading(from: ExplainStageTests.plain,
                                                                   to: ExplainStageTests.first, progress: progress)
            let mid: Pixels = try ExplainStageTests.render(stage)
            XCTAssertEqual(mid.bytes.count, old.bytes.count, "another size at \(progress)")
            for i in ExplainStageTests.sharedCells {
                XCTAssertLessThanOrEqual(mid.step(to: old, in: ExplainStageTests.area(i)), 3,
                                         "cell \(i) at \(progress)")
            }
            XCTAssertLessThan(mid.red(in: spot), old.red(in: spot) - 2, "the spotlight has not begun to come")
            XCTAssertGreaterThan(mid.red(in: spot), new.red(in: spot) + 2, "the spotlight is there already")
        }
    }

    /// The check above can see the flicker: the same step with a bare `opacity`, as before `stageFade`, is far outside
    /// its tolerance.
    @MainActor
    func testABareOpacityWouldFlicker() throws {
        let old: Pixels = try ExplainStageTests.render(ExplainStage(ExplainStageTests.plain))
        let stage: ExplainStage = try ExplainStageTests.fading(from: ExplainStageTests.plain,
                                                               to: ExplainStageTests.first, progress: 0.5)
        let mid: Pixels = try ExplainStageTests.render(stage) { (layer: ExplainStage.Layer) in
            if case .explain(let scene) = layer.board {
                ExplainBoardView(scene: scene, cages: [], cageOf: [], isKiller: false,
                                 boardSide: ExplainStageTests.cell * 9)
                    .opacity(layer.opacity)
            }
        }
        XCTAssertEqual(mid.bytes.count, old.bytes.count, "another size")
        for i in ExplainStageTests.sharedCells {
            XCTAssertGreaterThan(mid.step(to: old, in: ExplainStageTests.area(i)), 20, "cell \(i)")
        }
    }

    /// Minefield: the rails lie on the page, not on the opaque board, so two pairs would show through each other. The
    /// stage keeps their place free on every layer, at the size of the board slot; `MineRails` stands there once, and
    /// how it moves is checked in `MineCountRenderTests`. The board itself fades.
    @MainActor
    func testTheStageLeavesThePlaceOfTheRailsFree() throws {
        let unknown: [MineMark] = [MineMark](repeating: MineMark.unknown, count: 81)
        let before: MineExplainScene = MineExplainScene.plain(marks: unknown, shown: unknown,
                                                              board: MineSamplePuzzles.fixture, wrong: [],
                                                              wrongValues: [])
        var after: MineExplainScene = before
        after.cells[40].fill = ExplainFill.target
        after.unitEmphasis = (0..<27).map { (u: Int) -> Bool in u == 4 || u == 13 }
        let none: [Bool] = [Bool](repeating: false, count: 81)
        let from: ExplainStageBoard = ExplainStageBoard.mineExplain(before, hinted: none)
        let to: ExplainStageBoard = ExplainStageBoard.mineExplain(after, hinted: none)
        XCTAssertEqual(to.mineScene, after)
        XCTAssertNil(ExplainStageBoard.game.mineScene)
        XCTAssertNil(ExplainStageTests.plain.mineScene)
        let old: Pixels = try ExplainStageTests.render(ExplainStage(from))
        let new: Pixels = try ExplainStageTests.render(ExplainStage(to))

        let side: CGFloat = ExplainStageTests.cell * 9
        let rail: CGFloat = ExplainStageTests.rails
        XCTAssertEqual(old.width, Int((side + rail) * ExplainStageTests.scale))
        XCTAssertEqual(old.height, Int((side + rail) * ExplainStageTests.scale))
        let rows: CGRect = CGRect(x: 0, y: rail, width: rail, height: side)
        let columns: CGRect = CGRect(x: rail, y: 0, width: side, height: rail)
        let spot: CGRect = CGRect(x: rail + 4 * ExplainStageTests.cell, y: rail + 4 * ExplainStageTests.cell,
                                  width: ExplainStageTests.cell, height: ExplainStageTests.cell)
        XCTAssertGreaterThan(new.step(to: old, in: spot), 20, "the two cards have the same board")
        let empty = Pixels(width: old.width, height: old.height,
                           bytes: [UInt8](repeating: 0, count: old.bytes.count))
        for progress in [0, 0.5, 1] as [Double] {
            let stage: ExplainStage = try ExplainStageTests.fading(from: from, to: to, progress: progress)
            let mid: Pixels = try ExplainStageTests.render(stage)
            XCTAssertEqual(mid.step(to: empty, in: rows), 0, "row rail at \(progress)")
            XCTAssertEqual(mid.step(to: empty, in: columns), 0, "column rail at \(progress)")
            if progress == 0 {
                XCTAssertLessThanOrEqual(mid.step(to: old, in: spot), 3, "the board has not begun to fade")
            } else if progress == 1 {
                XCTAssertLessThanOrEqual(mid.step(to: new, in: spot), 3, "the board has not come")
            } else {
                XCTAssertGreaterThan(mid.step(to: old, in: spot), 5)
                XCTAssertGreaterThan(mid.step(to: new, in: spot), 5)
            }
        }
    }

    // MARK: - The panel (A11)

    /// ✓ stands out only while it can fill something in; no other key is ever filled.
    func testOnlyAnEnabledCheckIsFilled() {
        let check: ExplainKeyLook = ExplainKeyLook.make(primary: true, enabled: true)
        XCTAssertTrue(check.isFilled)
        XCTAssertEqual(check.fill(dark: false), Theme.prominentTint)
        XCTAssertEqual(check.fill(dark: true), Theme.prominentTint, "white on it is 4.5:1 (`ControlStyleTests`)")
        XCTAssertEqual(check.ink, Color.white)
        XCTAssertEqual(check.inkOpacity, 1)

        let off: ExplainKeyLook = ExplainKeyLook.make(primary: true, enabled: false)
        XCTAssertFalse(off.isFilled)
        XCTAssertEqual(off, ExplainKeyLook.make(primary: false, enabled: false), "a disabled ✓ is a disabled key")
        XCTAssertEqual(off.inkOpacity, Theme.disabledKeyContentOpacity)

        let step: ExplainKeyLook = ExplainKeyLook.make(primary: false, enabled: true)
        XCTAssertFalse(step.isFilled)
        XCTAssertEqual(step.ink, Color.primary)
        XCTAssertEqual(step.inkOpacity, 1)
        XCTAssertGreaterThan(Theme.flatKeyFillOpacity(dark: true), Theme.flatKeyFillOpacity(dark: false),
                             "the keys nearly vanished on the dark card")
    }

    /// iPad type is larger, but may shrink to the size the iPhone type shrinks to: every title and sentence that fitted
    /// the panel's slots before (none is narrower) still fits.
    @MainActor
    func testPadTypeShrinksAsFarAsThePhoneType() {
        XCTAssertEqual(ExplainPanelType.phone.title, Font.headline)
        XCTAssertEqual(ExplainPanelType.phone.titleScale, 0.8)
        XCTAssertEqual(ExplainPanelType.phone.sentence, Font.body)
        XCTAssertEqual(ExplainPanelType.phone.sentenceScale, 0.85)
        XCTAssertEqual(ExplainPanelType.pad.sentence, Font.title3)

        let large: UITraitCollection = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory.large)
        func size(_ style: UIFont.TextStyle) -> CGFloat {
            return UIFont.preferredFont(forTextStyle: style, compatibleWith: large).pointSize
        }
        XCTAssertGreaterThan(size(UIFont.TextStyle.title3), size(UIFont.TextStyle.body))
        XCTAssertLessThanOrEqual(size(UIFont.TextStyle.title3) * ExplainPanelType.pad.titleScale,
                                 size(UIFont.TextStyle.headline) * ExplainPanelType.phone.titleScale + 0.05)
        XCTAssertLessThanOrEqual(size(UIFont.TextStyle.title3) * ExplainPanelType.pad.sentenceScale,
                                 size(UIFont.TextStyle.body) * ExplainPanelType.phone.sentenceScale + 0.05)
    }
}
