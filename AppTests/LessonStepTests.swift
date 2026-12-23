import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P11 (B12): the cross-fade between two cards of a lesson (`LessonFigureStage`), and a playing figure that
/// stops when Reduce Motion is turned on (`FigurePlay`). The layers are pure values; the stage at rest is rendered.
/// What a fade looks like half way is checked in `ExplainStageTests`, for the same `stageFade`.
final class LessonStepTests: XCTestCase {

    private typealias Stage = FadeStage<LessonFigureItem>

    // MARK: - Items

    /// A full board of digits with the spotlight on one cell.
    private static func scene(spotlight: Int) -> ExplainScene {
        let values: [UInt8] = (0..<81).map { (i: Int) -> UInt8 in UInt8((i + i / 9) % 9 + 1) }
        var scene: ExplainScene = ExplainScene.plain(values: values, givens: [Bool](repeating: true, count: 81),
                                                     wrong: [], wrongValues: values)
        scene.cells[spotlight].fill = ExplainFill.target
        return scene
    }

    private static func item(_ index: Int, step: Int? = nil, spotlight: Int = 40, loaded: Bool = true,
                             look: LessonFigureItem.Look = LessonFigureItem.Look.board) -> LessonFigureItem {
        let card = DeckCard(index: index, card: LessonCard(kind: LessonCardKind.board("rules.grid")), text: "")
        let figure = LessonFigure(stages: loaded ? [scene(spotlight: spotlight)] : [], marks: FigureMarks.none,
                                  caption: nil, spokenCaption: nil, demoStep: step, demoCount: step == nil ? nil : 51)
        return LessonFigureItem(card: card, figure: figure, look: look)
    }

    /// A step fades when the card, the demo step or the arrival of its trace changes the picture, and only then.
    func testWhatStartsAFade() {
        let first: LessonFigureItem = LessonStepTests.item(0)
        XCTAssertEqual(first, LessonStepTests.item(0, spotlight: 41), "redrawn")
        XCTAssertNotEqual(first, LessonStepTests.item(1), "▶")
        XCTAssertNotEqual(LessonStepTests.item(2, step: 4), LessonStepTests.item(2, step: 5), "›")
        XCTAssertNotEqual(LessonStepTests.item(0, loaded: false), first, "the trace is there")
    }

    /// Which figures cover what is below them.
    func testLooks() {
        var tagged: FigureMarks = FigureMarks.none
        tagged.stageTags = [1, 2]
        let board: LessonCardKind = LessonCardKind.board("rules.grid")
        XCTAssertEqual(LessonFigureItem.look(board, marks: FigureMarks.none), LessonFigureItem.Look.board)
        XCTAssertEqual(LessonFigureItem.look(board, marks: tagged), LessonFigureItem.Look.taggedBoard)
        XCTAssertEqual(LessonFigureItem.look(LessonCardKind.figure("gauss.bars"), marks: FigureMarks.none),
                       LessonFigureItem.Look.board)
        XCTAssertEqual(LessonFigureItem.look(LessonCardKind.exercise("rules4"), marks: FigureMarks.none),
                       LessonFigureItem.Look.exercise)
    }

    // MARK: - Fade

    /// `old` with `new` faded in over it to `progress`.
    private static func fading(_ old: LessonFigureItem, _ new: LessonFigureItem, _ progress: Double) throws -> Stage {
        var stage: Stage = Stage(old)
        let id: Int = try XCTUnwrap(stage.show(new, motion: true))
        stage.advance(id, to: progress)
        return stage
    }

    private static func figures(_ stage: Stage) -> [Double] {
        return stage.layers.map { (layer: Stage.Layer) -> Double in stage.figureOpacity(layer) }
    }

    private static func shadows(_ stage: Stage) -> [Double] {
        return stage.layers.map { (layer: Stage.Layer) -> Double in stage.shadowOpacity(layer) }
    }

    /// Board over board: the old one stays, as in 讲解, and the two shadows add up to one.
    func testABoardStaysUnderANewBoard() throws {
        for progress in [0, 0.25, 0.5, 1] as [Double] {
            let stage: Stage = try LessonStepTests.fading(LessonStepTests.item(0), LessonStepTests.item(1), progress)
            XCTAssertEqual(LessonStepTests.figures(stage), [1, progress])
            XCTAssertEqual(LessonStepTests.shadows(stage), [1 - progress, progress])
        }
    }

    /// An exercise does not fill the square, so it and what was there change places.
    func testAnExerciseAndABoardChangePlaces() throws {
        let board: LessonFigureItem = LessonStepTests.item(0)
        let exercise: LessonFigureItem = LessonStepTests.item(1, look: LessonFigureItem.Look.exercise)
        let tagged: LessonFigureItem = LessonStepTests.item(2, look: LessonFigureItem.Look.taggedBoard)
        for pair in [(board, exercise), (exercise, board), (board, tagged), (tagged, board), (tagged, exercise)] {
            let stage: Stage = try LessonStepTests.fading(pair.0, pair.1, 0.25)
            XCTAssertEqual(LessonStepTests.figures(stage), [0.75, 0.25], "\(pair.0.look) → \(pair.1.look)")
        }
    }

    /// ▶ ▶ within one fade: nothing that is on the screen jumps, and at the end only the newest card is left.
    func testQuickSteps() throws {
        var stage: Stage = try LessonStepTests.fading(LessonStepTests.item(0), LessonStepTests.item(1), 0.5)
        let before: [Double] = LessonStepTests.figures(stage)
        let last: Int = try XCTUnwrap(stage.show(LessonStepTests.item(2), motion: true))
        XCTAssertEqual(LessonStepTests.figures(stage), before + [0])
        stage.advance(last, to: 1)
        stage.settle(last)
        XCTAssertEqual(stage.layers.map { (layer: Stage.Layer) -> Int in layer.board.card.index }, [2])
        XCTAssertEqual(LessonStepTests.figures(stage), [1])
        XCTAssertEqual(LessonStepTests.shadows(stage), [1])
    }

    /// Reduce Motion: the new card is there at once, alone.
    func testWithoutMotionACardIsThereAtOnce() {
        var stage: Stage = Stage(LessonStepTests.item(0))
        XCTAssertNil(stage.show(LessonStepTests.item(1), motion: false))
        XCTAssertEqual(stage.layers.count, 1)
        XCTAssertEqual(stage.current.board, LessonStepTests.item(1))
        XCTAssertEqual(LessonStepTests.figures(stage), [1])
    }

    // MARK: - A playing figure

    func testAPlayRunsToItsEnd() {
        var play: FigurePlay = FigurePlay(key: 0)
        play.begin()
        XCTAssertTrue(play.isRunning)
        play.reach(1)
        XCTAssertEqual(play.key, 1)
        play.reach(2)
        play.end()
        XCTAssertFalse(play.isRunning)
        XCTAssertEqual(play.key, 2)
        XCTAssertEqual(play.finished, 1)
        play.begin()
        XCTAssertEqual(play.key, 0, "a replay starts over")
        XCTAssertEqual(play.finished, 1)
    }

    /// Reduce Motion turned on in the middle of a play: the end state at once. What is left of the play changes nothing
    /// any more, and it does not count.
    func testReduceMotionStopsAPlay() {
        var play: FigurePlay = FigurePlay(key: 0)
        play.begin()
        play.reach(1)
        play.stop(at: 2)
        XCTAssertFalse(play.isRunning)
        XCTAssertEqual(play.key, 2)
        play.reach(1)
        play.end()
        XCTAssertEqual(play.key, 2)
        XCTAssertEqual(play.finished, 0)
    }

    /// The frozen path: a tap shows the next key frame, after the last the first.
    func testStepsThroughTheKeyFrames() {
        var play: FigurePlay = FigurePlay(key: 2)
        var seen: [Int] = []
        for _ in 0..<4 {
            play.step(of: 3)
            seen.append(play.key)
        }
        XCTAssertEqual(seen, [0, 1, 2, 0])
        var single: FigurePlay = FigurePlay(key: 0)
        single.step(of: 1)
        XCTAssertEqual(single.key, 0)
    }

    // MARK: - What it looks like

    private static let cell: CGFloat = 20
    private static let side: CGFloat = 180
    private static let margin: CGFloat = 40
    private static let scale: CGFloat = 2

    private struct Pixels {
        let width: Int
        let bytes: [UInt8]

        /// The largest difference of one channel inside `area` (points; nil = everywhere).
        func step(to other: Pixels, in area: CGRect? = nil) -> Int {
            guard width == other.width, bytes.count == other.bytes.count, width > 0 else { return 255 }
            let height: Int = bytes.count / 4 / width
            let rect: CGRect = area ?? CGRect(x: 0, y: 0, width: CGFloat(width) / LessonStepTests.scale,
                                              height: CGFloat(height) / LessonStepTests.scale)
            var most: Int = 0
            for y in Int(rect.minY * LessonStepTests.scale)..<min(height, Int(rect.maxY * LessonStepTests.scale)) {
                for x in Int(rect.minX * LessonStepTests.scale)..<min(width, Int(rect.maxX * LessonStepTests.scale)) {
                    for channel in 0..<4 {
                        let k: Int = (y * width + x) * 4 + channel
                        most = max(most, abs(Int(bytes[k]) - Int(other.bytes[k])))
                    }
                }
            }
            return most
        }
    }

    private enum RenderFailure: Error {
        case noBitmap
        case nothingDrawn
    }

    /// `view` on a white page with room for its shadow, drawn into a bitmap of this test (never
    /// `ImageRenderer.uiImage`, see `ExplainStageTests`).
    @MainActor
    private static func render<Content: View>(_ view: Content) throws -> Pixels {
        let page = view
            .padding(margin)
            .background(Color.white)
            .environment(\.colorScheme, ColorScheme.light)
        let renderer = ImageRenderer(content: page)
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
                context.setShouldSmoothFonts(false)
                context.scaleBy(x: scale, y: scale)
                draw(context)
                return true
            }
            if hasContext {
                pixels = Pixels(width: width, bytes: bytes)
            }
        }
        guard let result = pixels else { throw RenderFailure.noBitmap }
        guard result.bytes.contains(where: { (byte: UInt8) -> Bool in byte != 0 && byte != 255 }) else {
            throw RenderFailure.nothingDrawn
        }
        return result
    }

    @MainActor
    private static func board(_ item: LessonFigureItem) -> some View {
        return BoardAnimationView(stages: item.figure.stages, marks: item.figure.marks, progress: 1, side: side)
    }

    /// At rest the stage draws what the lesson drew before P11: the figure with the board shadow behind it.
    @MainActor
    func testAtRestTheFigureLooksAsBefore() throws {
        let item: LessonFigureItem = LessonStepTests.item(0)
        let before: Pixels = try LessonStepTests.render(LessonStepTests.board(item).boardShadow())
        for motion in [true, false] {
            let stage = LessonFigureStage(item: item, side: LessonStepTests.side, motion: motion) {
                (shown: LessonFigureItem) in
                LessonStepTests.board(shown)
            }
            let now: Pixels = try LessonStepTests.render(stage)
            XCTAssertLessThanOrEqual(now.step(to: before), 1, "motion \(motion)")
        }
    }

    /// The shadow of each look sits where the board sits.
    @MainActor
    func testShadowPlaces() throws {
        typealias Look = LessonFigureItem.Look
        let side: CGFloat = 369
        XCTAssertEqual(LessonFigureStage<EmptyView>.shadowInsets(Look.board, side: side), EdgeInsets())
        XCTAssertEqual(LessonFigureStage<EmptyView>.shadowInsets(Look.taggedBoard, side: side),
                       LessonView.figureBoardInsets(tagged: true, side: side))
        XCTAssertNil(LessonFigureStage<EmptyView>.shadowInsets(Look.exercise, side: side))
    }
}
