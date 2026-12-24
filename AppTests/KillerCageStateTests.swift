import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P9: Killer cages react (B9) and their sums stay small on iPad (A13). When a cage counts as finished is plain
/// arithmetic on the board, so it is checked without a view. What fades and where the outline runs is rendered.
final class KillerCageStateTests: XCTestCase {

    // MARK: - Fixtures

    /// Three cells of row 1 with the sum 13 (2, 7, 4 in the solution): cage 3 of `SamplePuzzles.killerFixture`.
    private static let cage: Cage = Cage(cells: [3, 4, 5], sum: 13)
    private static let cageIndex: Int = 3

    /// A board that shows `digits` in the first cells of `cage` and nothing else.
    private static func cells(_ digits: [UInt8]) -> [CellState] {
        var result: [CellState] = [CellState](repeating: CellState(), count: 81)
        for (k, digit) in digits.enumerated() {
            result[cage.cells[k]].value = digit
        }
        return result
    }

    private static func isFinished(_ digits: [UInt8]) -> Bool {
        return GameModel.isFinished(cage, cells: cells(digits))
    }

    @MainActor
    private static func makeApp(errorHints: Bool) -> AppModel {
        var config = UITestConfig()
        config.isUITest = true
        let app = AppModel(config: config)
        app.settings.setHighlightErrors(errorHints)
        return app
    }

    /// `puzzle` with an empty board, nothing selected.
    @MainActor
    private static func makeGame(_ puzzle: Puzzle = SamplePuzzles.killerFixture, app: AppModel) -> GameModel {
        let request: GenerationRequest = AppModel.levelRequest(mode: GameMode.killer, preset: Preset.easy, level: 2)
        return GameModel(state: GameState(puzzle: puzzle), request: request, baseSeed: 0, startedAt: nil,
                         elapsedSeconds: 0, noteMode: false, selected: nil, frozenClock: true, persists: false,
                         assisted: false, app: app)
    }

    @MainActor
    private static func enter(_ digit: Int, at cell: Int, in game: GameModel) {
        game.select(cell)
        game.input(digit: digit)
    }

    /// The indices of the finished cages.
    @MainActor
    private static func finished(_ game: GameModel) -> [Int] {
        let flags: [Bool] = game.finishedCages
        return flags.indices.filter { (k: Int) -> Bool in flags[k] }
    }

    // MARK: - When a cage is finished

    func testFullAndCorrect() {
        XCTAssertTrue(KillerCageStateTests.isFinished([2, 7, 4]))
        XCTAssertTrue(GameModel.isFinished(Cage(cells: [3], sum: 2), cells: KillerCageStateTests.cells([2])),
                      "a cage of one cell")
    }

    func testFullWithARepeat() {
        XCTAssertFalse(KillerCageStateTests.isFinished([5, 5, 3]), "5 + 5 + 3 = 13, but 5 is there twice")
        XCTAssertFalse(KillerCageStateTests.isFinished([5, 3, 5]))
    }

    func testFullWithAWrongTotal() {
        XCTAssertFalse(KillerCageStateTests.isFinished([2, 7, 5]))
        XCTAssertFalse(KillerCageStateTests.isFinished([2, 7, 3]))
    }

    func testPartlyFilled() {
        XCTAssertFalse(KillerCageStateTests.isFinished([]))
        XCTAssertFalse(KillerCageStateTests.isFinished([2, 7]))
        XCTAssertFalse(KillerCageStateTests.isFinished([4, 9]), "4 + 9 = 13, but a cell is still empty")
        var noted: [CellState] = KillerCageStateTests.cells([4, 9])
        noted[5].notes = 0b111
        XCTAssertFalse(GameModel.isFinished(KillerCageStateTests.cage, cells: noted), "notes are no digit")
    }

    /// Broken data never counts as finished.
    func testUnusableCages() {
        let cells: [CellState] = KillerCageStateTests.cells([2, 7, 4])
        XCTAssertFalse(GameModel.isFinished(Cage(cells: [], sum: 0), cells: cells))
        XCTAssertFalse(GameModel.isFinished(Cage(cells: [3, 81], sum: 2), cells: cells))
        XCTAssertFalse(GameModel.isFinished(KillerCageStateTests.cage, cells: []))
    }

    // MARK: - In a game

    /// The state follows every kind of move, in both directions.
    @MainActor
    func testTheStateFollowsTheBoard() {
        let app: AppModel = KillerCageStateTests.makeApp(errorHints: true)
        let game: GameModel = KillerCageStateTests.makeGame(app: app)
        XCTAssertEqual(game.finishedCages, [Bool](repeating: false, count: 30))

        // Cage 0 is r1c1 and r2c1, 9 + 2 = 11.
        KillerCageStateTests.enter(9, at: 0, in: game)
        XCTAssertEqual(KillerCageStateTests.finished(game), [])
        KillerCageStateTests.enter(2, at: 9, in: game)
        XCTAssertEqual(KillerCageStateTests.finished(game), [0])
        game.erase()
        XCTAssertEqual(KillerCageStateTests.finished(game), [], "a digit was erased")
        game.undo()
        XCTAssertEqual(KillerCageStateTests.finished(game), [0], "and came back")
        KillerCageStateTests.enter(4, at: 9, in: game)
        XCTAssertEqual(KillerCageStateTests.finished(game), [], "another digit, another total")
        game.undo()
        XCTAssertEqual(KillerCageStateTests.finished(game), [0])

        // Cage 9 is r3c1 alone; a hint fills it.
        game.select(18)
        game.hint()
        XCTAssertEqual(KillerCageStateTests.finished(game), [0, 9])
        game.restart()
        XCTAssertEqual(KillerCageStateTests.finished(game), [])
    }

    /// The same moves, right and wrong ones, with 错误提示 on, with it off, and against another answer: the same cages are
    /// finished after every move. So a faded sum says nothing about the answer.
    @MainActor
    func testErrorHintsAndTheAnswerMakeNoDifference() {
        let on: AppModel = KillerCageStateTests.makeApp(errorHints: true)
        let off: AppModel = KillerCageStateTests.makeApp(errorHints: false)
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        let otherAnswer: Puzzle = Puzzle(mode: GameMode.killer, givens: puzzle.givens,
                                         solution: puzzle.solution.map { (d: UInt8) -> UInt8 in 10 - d },
                                         cages: puzzle.cages)
        let games: [GameModel] = [KillerCageStateTests.makeGame(app: on), KillerCageStateTests.makeGame(app: off),
                                  KillerCageStateTests.makeGame(otherAnswer, app: off)]
        let moves: [(digit: Int, cell: Int, finished: [Int])] = [
            // Cage 0 with its two digits swapped: both are wrong, and they add up.
            (2, 0, []), (9, 9, [0]),
            // Cage 3: a repeat, then a wrong total, then 1 + 9 + 3, which is not the answer either.
            (5, 3, [0]), (5, 4, [0]), (3, 5, [0]), (9, 4, [0]), (1, 3, [0, 3]),
            // Cage 9 as in the answer.
            (3, 18, [0, 3, 9])
        ]
        for move in moves {
            for game in games {
                KillerCageStateTests.enter(move.digit, at: move.cell, in: game)
                XCTAssertEqual(KillerCageStateTests.finished(game), move.finished, "\(move)")
            }
        }
        // The setting is not idle: only the first game shows the swapped digits in red.
        XCTAssertTrue(games[0].displays(highlightErrors: on.settings.highlightErrors)[0].isError)
        XCTAssertFalse(games[1].displays(highlightErrors: off.settings.highlightErrors)[0].isError)
    }

    @MainActor
    func testSelectedCage() {
        let app: AppModel = KillerCageStateTests.makeApp(errorHints: true)
        let game: GameModel = KillerCageStateTests.makeGame(app: app)
        XCTAssertNil(game.selectedCage, "nothing is selected")
        for (k, cage) in game.state.puzzle.cages.enumerated() {
            for cell in cage.cells {
                game.select(cell)
                XCTAssertEqual(game.selectedCage, k, "cell \(cell)")
            }
        }

        for other in [UITestFixtures.classicProgress(app: app), UITestFixtures.mineProgress(app: app)] {
            XCTAssertNotNil(other.selected)
            XCTAssertNil(other.selectedCage, "no cages in this mode")
            XCTAssertEqual(other.finishedCages, [])
        }
    }

    func testOnlyTheSelectedCageIsOutlined() {
        XCTAssertEqual(CageFocusLayer.levels(focus: 1, count: 3).values, [0, 1, 0])
        XCTAssertEqual(CageFocusLayer.levels(focus: nil, count: 3).values, [0, 0, 0])
        XCTAssertEqual(CageFocusLayer.levels(focus: 7, count: 3).values, [0, 0, 0])
    }

    // MARK: - Sizes

    /// Side of one cell on a game screen of this size, as `BoardView` computes it.
    private static func cellSide(_ width: CGFloat, _ height: CGFloat) -> CGFloat {
        return floor(GameMetrics(size: CGSize(width: width, height: height)).boardSide / 9 * 2) / 2
    }

    /// The game screens of iPhone 17e, 17 and 17 Pro Max.
    private static let phoneSides: [CGFloat] = [cellSide(390, 709), cellSide(402, 724), cellSide(440, 805)]
    /// iPad Pro 13-inch, portrait and landscape.
    private static let padSides: [CGFloat] = [cellSide(1032, 1282), cellSide(1376, 938)]

    /// A13: iPhone and the share card keep 27 % of the cell; the iPad stops at 21 pt.
    func testSumSizes() {
        XCTAssertEqual(KillerCageStateTests.phoneSides, [40.5, 42, 46])
        for (side, size) in zip(KillerCageStateTests.phoneSides, [10.935, 11.34, 12.42] as [CGFloat]) {
            XCTAssertEqual(CageLabelMetrics.fontSize(side), size, accuracy: 0.0001)
            XCTAssertEqual(CageLabelMetrics.fontSize(side), side * 0.27)
        }
        XCTAssertEqual(CageLabelMetrics.fontSize(ShareCardMetrics.cell), ShareCardMetrics.cell * 0.27)

        XCTAssertEqual(KillerCageStateTests.padSides, [109, 97.5])
        for side in KillerCageStateTests.padSides {
            XCTAssertGreaterThan(side * 0.27, 26, "what it was before")
            XCTAssertEqual(CageLabelMetrics.fontSize(side), 21)
        }
        XCTAssertEqual(CageLabelMetrics.fontSize(60), 16.2, accuracy: 0.0001, "a small iPad window")
        XCTAssertEqual(CageLabelMetrics.fontSize(10), 7, "never smaller")
    }

    /// The notes of a cell with a sum stay between the sum and the lower dash. A note reaches 0.39 of its font size
    /// above the middle of its row and 0.35 below (`NotesLayout`).
    func testNotesStayClearOfTheSum() {
        for side in KillerCageStateTests.phoneSides + KillerCageStateTests.padSides {
            let notes: NotesLayout = NotesLayout.make(side: side, isKiller: true, hasCageSum: true)
            XCTAssertGreaterThan(notes.centerY - notes.pitchY - 0.39 * notes.fontSize, CageLabelMetrics.bottom(side),
                                 "cell \(side)")
            XCTAssertLessThan(notes.centerY + notes.pitchY + 0.35 * notes.fontSize,
                              side - CageLabelMetrics.dashInset(side), "cell \(side)")
        }
    }

    // MARK: - The outline

    /// The outline of every cage reaches exactly as far as its dashes. At the four corners of the board it is rounded
    /// off, before it would run under the board's border.
    func testOutlineFollowsTheDashes() {
        for side in KillerCageStateTests.phoneSides + KillerCageStateTests.padSides {
            let inset: CGFloat = CageLabelMetrics.dashInset(side)
            for cage in SamplePuzzles.killerFixture.cages {
                let area: CGRect = cage.cells.reduce(CGRect.null) { (sum: CGRect, i: Int) -> CGRect in
                    sum.union(CGRect(x: CGFloat(i % 9) * side, y: CGFloat(i / 9) * side, width: side, height: side))
                }.insetBy(dx: inset, dy: inset)
                let bounds: CGRect = CageFocusLayer.outline(cells: cage.cells, side: side).boundingRect
                XCTAssertEqual(bounds.minX, area.minX, accuracy: 0.01, "cage \(cage.cells), cell \(side)")
                XCTAssertEqual(bounds.minY, area.minY, accuracy: 0.01, "cage \(cage.cells), cell \(side)")
                XCTAssertEqual(bounds.maxX, area.maxX, accuracy: 0.01, "cage \(cage.cells), cell \(side)")
                XCTAssertEqual(bounds.maxY, area.maxY, accuracy: 0.01, "cage \(cage.cells), cell \(side)")
            }
            XCTAssertGreaterThan(CageFocusLayer.lineWidth(side), CageLabelMetrics.dashWidth(side))
            XCTAssertLessThanOrEqual(CageFocusLayer.lineWidth(side), 2, "a thin line")
        }

        let side: CGFloat = 40.5
        let near: CGFloat = CageLabelMetrics.dashInset(side)
        let far: CGFloat = side * 9 - near
        let turns: [(cell: Int, at: CGPoint)] = [(0, CGPoint(x: near, y: near)), (8, CGPoint(x: far, y: near)),
                                                 (72, CGPoint(x: near, y: far)), (80, CGPoint(x: far, y: far))]
        for turn in turns {
            XCTAssertFalse(KillerCageStateTests.outline([turn.cell], side: side, covers: turn.at), "cell \(turn.cell)")
        }
        // Any other corner keeps its shape: r2c2, top left.
        XCTAssertTrue(KillerCageStateTests.outline([10], side: side, covers: CGPoint(x: side + near, y: side + near)))
    }

    private static func outline(_ cells: [Int], side: CGFloat, covers point: CGPoint) -> Bool {
        let style = StrokeStyle(lineWidth: CageFocusLayer.lineWidth(side), lineCap: .round)
        return CageFocusLayer.outline(cells: cells, side: side).strokedPath(style).contains(point)
    }

    /// The room for a sum starts at least a point before the lines it cuts (the outline's; the dashes lie inside them).
    /// Any closer, line and room could both end in one row of pixels, and a trace of the line would cross the sum. After
    /// and below the sum the gap is that of `bottom` and the patch, on the iPad 1 pt more below.
    func testTheRoomForTheSumKeepsClearOfTheLines() {
        for side in KillerCageStateTests.phoneSides + [60, 75, 80, 90] + KillerCageStateTests.padSides {
            let near: CGFloat = CageLabelMetrics.dashInset(side) - CageFocusLayer.lineWidth(side) / 2
            let far: CGFloat = near + CageFocusLayer.lineWidth(side)
            let isPhone: Bool = KillerCageStateTests.phoneSides.contains(side)
            let textWidth: CGFloat = 1.3 * CageLabelMetrics.fontSize(side)
            for cell in [0, 10] {
                let tag: String = "cell \(cell), side \(side)"
                let text: CGPoint = CageLabelMetrics.origin(side, cell: cell)
                let room: CGRect = CageLabelMetrics.room(side, cell: cell, textWidth: textWidth)
                XCTAssertLessThanOrEqual(room.minY, near - 1, tag + ": the top line")
                if cell == 0 && isPhone {
                    XCTAssertLessThanOrEqual(far, room.minX - 1, tag + ": the left line beside the sum")
                } else {
                    XCTAssertTrue(room.minX <= near - 1 || far <= room.minX, tag + ": the left line")
                }
                XCTAssertLessThanOrEqual(room.minX, text.x - 1, tag)
                XCTAssertEqual(room.maxX, text.x + textWidth + 1.5, accuracy: 0.001, tag)
                XCTAssertEqual(room.maxY - CageLabelMetrics.bottom(side), isPhone ? 0 : 2 * (min(1.5, side / 60) - 1),
                               accuracy: 0.001, tag)
            }
        }
    }

    // MARK: - Rendering

    /// Cell sizes of the rendered boards (iPhone 17e, iPad portrait, iPad landscape) and pixels per point.
    private static let boards: [(side: CGFloat, scale: CGFloat)] = [(40.5, 2), (109, 1), (97.5, 2)]

    /// A 9 × 9 board drawn over white; row 0 is the top.
    private struct Pixels {
        let width: Int
        let scale: CGFloat
        let bytes: [UInt8]

        /// The pixels (as indices) that differ from `other` in any channel. Another size counts as a change.
        func changes(from other: Pixels) -> [Int] {
            guard bytes.count == other.bytes.count else { return [0] }
            var result: [Int] = []
            for pixel in 0..<(bytes.count / 4) {
                let o: Int = pixel * 4
                if bytes[o] != other.bytes[o] || bytes[o + 1] != other.bytes[o + 1]
                    || bytes[o + 2] != other.bytes[o + 2] {
                    result.append(pixel)
                }
            }
            return result
        }

        /// The middle of a pixel, in points.
        func point(_ pixel: Int) -> CGPoint {
            return CGPoint(x: (CGFloat(pixel % width) + 0.5) / scale, y: (CGFloat(pixel / width) + 0.5) / scale)
        }

        /// How far the red channel of these pixels is from white, summed up.
        func ink(_ pixels: [Int]) -> Int {
            return pixels.reduce(0) { (sum: Int, pixel: Int) -> Int in sum + 255 - Int(bytes[pixel * 4]) }
        }
    }

    private enum RenderFailure: Error {
        case noBitmap
        case nothingDrawn
    }

    /// Draws `layer` over white straight into a bitmap of this test. Not `ImageRenderer.uiImage`, which can come back empty
    /// on the iOS 27.2 simulator (see `ExplainStageTests`); the white page tells an empty bitmap from an empty layer.
    @MainActor
    private static func render<Layer: View>(_ side: CGFloat, scale: CGFloat,
                                            @ViewBuilder _ layer: () -> Layer) throws -> Pixels {
        let view = ZStack {
            Color.white
            layer()
        }
        .frame(width: side * 9, height: side * 9)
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
                context.setShouldSmoothFonts(false)
                // `draw` has its origin at the bottom left, as the context has: row 0 of `bytes` is the top.
                context.scaleBy(x: scale, y: scale)
                draw(context)
                return true
            }
            if hasContext {
                pixels = Pixels(width: width, scale: scale, bytes: bytes)
            }
        }
        guard let result = pixels else { throw RenderFailure.noBitmap }
        guard result.bytes.contains(where: { (byte: UInt8) -> Bool in byte != 0 }) else {
            throw RenderFailure.nothingDrawn
        }
        return result
    }

    @MainActor
    private static func overlay(_ board: (side: CGFloat, scale: CGFloat), finished: [Bool]) throws -> Pixels {
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        return try render(board.side, scale: board.scale) {
            BoardOverlay(cages: puzzle.cages, cageOf: puzzle.cageIndexByCell(), side: board.side, finished: finished)
        }
    }

    /// Finishing one cage changes its sum and not one pixel besides, and the sum keeps 35 % of its strength.
    @MainActor
    func testOnlyTheFinishedSumFades() throws {
        for board in KillerCageStateTests.boards {
            let tag: String = "cell \(board.side)"
            var flags: [Bool] = [Bool](repeating: false, count: 30)
            let before: Pixels = try KillerCageStateTests.overlay(board, finished: [])
            let open: Pixels = try KillerCageStateTests.overlay(board, finished: flags)
            XCTAssertTrue(open.changes(from: before).isEmpty, tag + ": an open cage looks as it always did")

            flags[KillerCageStateTests.cageIndex] = true
            let after: Pixels = try KillerCageStateTests.overlay(board, finished: flags)
            let changed: [Int] = after.changes(from: before)
            XCTAssertFalse(changed.isEmpty, tag)
            let bottom: CGFloat = CageLabelMetrics.bottom(board.side)
            let stray: Int = changed.filter { (pixel: Int) -> Bool in
                let p: CGPoint = after.point(pixel)
                return p.y > bottom || Int(p.x / board.side) != KillerCageStateTests.cage.cells[0]
            }.count
            XCTAssertEqual(stray, 0, tag + ": something besides the sum has changed")
            XCTAssertEqual(Double(after.ink(changed)) / Double(before.ink(changed)), 0.35, accuracy: 0.03, tag)
        }
    }

    /// Every outline at once: each keeps clear of the lines around its cage and of the sum. Without a selected cage
    /// nothing is drawn.
    @MainActor
    func testTheOutlineKeepsClearOfTheGridAndTheSum() throws {
        let puzzle: Puzzle = SamplePuzzles.killerFixture
        let owners: [Int] = puzzle.cageIndexByCell()
        let all: LevelVector = LevelVector([Double](repeating: 1, count: puzzle.cages.count))
        for board in KillerCageStateTests.boards {
            let tag: String = "cell \(board.side)"
            let side: CGFloat = board.side
            let page: Pixels = try KillerCageStateTests.render(side, scale: board.scale) { Color.white }
            let none: Pixels = try KillerCageStateTests.render(side, scale: board.scale) {
                CageFocusLayer(cages: puzzle.cages, focus: nil, side: side, motion: false)
            }
            XCTAssertTrue(none.changes(from: page).isEmpty, tag)

            let outlines: Pixels = try KillerCageStateTests.render(side, scale: board.scale) {
                CageFocusCanvas(levels: all, cages: puzzle.cages, side: side)
            }
            let drawn: [Int] = outlines.changes(from: page)
            var outlined: Set<Int> = []
            var tooClose: Int = 0
            for pixel in drawn {
                let p: CGPoint = outlines.point(pixel)
                let c: Int = min(8, Int(p.x / side))
                let r: Int = min(8, Int(p.y / side))
                let i: Int = r * 9 + c
                outlined.insert(owners[i])
                let x: CGFloat = p.x - CGFloat(c) * side
                let y: CGFloat = p.y - CGFloat(r) * side
                let isMate: (Bool, Int) -> Bool = { (exists: Bool, j: Int) -> Bool in
                    exists && owners[j] == owners[i]
                }
                // 1.5 pt: half a box line, and as much again.
                if (x < 1.5 && !isMate(c > 0, i - 1)) || (side - x < 1.5 && !isMate(c < 8, i + 1))
                    || (y < 1.5 && !isMate(r > 0, i - 9)) || (side - y < 1.5 && !isMate(r < 8, i + 9)) {
                    tooClose += 1
                }
            }
            XCTAssertEqual(outlined.count, puzzle.cages.count, tag + ": a cage has no outline")
            XCTAssertEqual(tooClose, 0, tag + ": an outline touches a grid line")

            let sums: [Int] = try KillerCageStateTests.overlay(board, finished: [Bool](repeating: true, count: 30))
                .changes(from: KillerCageStateTests.overlay(board, finished: []))
            XCTAssertFalse(sums.isEmpty, tag)
            XCTAssertTrue(Set(drawn).isDisjoint(with: sums), tag + ": an outline runs through a sum")
        }
    }
}
