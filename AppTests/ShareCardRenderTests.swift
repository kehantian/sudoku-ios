import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// The share card's image and its spoken sentence (improvement plan C, slice S1). The image checks are what CI can
/// say about `ImageRenderer` without a screenshot: a PNG of 1080 × 1350 px, not blank, light and dark different and
/// the right way round, the mode's mesh colours in the corners (so a `MeshGradient` that failed to draw, or drew a
/// placeholder, is caught), the opaque panel, the player's accent digits on the board, and the minefield's beads,
/// clues and blank safe cells (M8a). The sentences are the catalog values of the existing `S` keys in every
/// language (read from `Localizable.xcstrings`).
final class ShareCardRenderTests: XCTestCase {

    override func tearDown() {
        L10n.use(language: nil)
        super.tearDown()
    }

    // MARK: - Fixtures

    private static func victory(hints: Int = 0, mistakes: Int = 0, newBest: Bool = false, streak: Int? = nil,
                                newBestStreak: Bool = false) -> VictoryFacts {
        return VictoryFacts(seconds: 754, hints: hints, mistakes: mistakes, isNewBestTime: newBest,
                            hadBestTime: false, streak: streak, isNewBestStreak: newBestStreak)
    }

    private static func solved(_ puzzle: Puzzle) -> GameState {
        var state: GameState = GameState(puzzle: puzzle)
        state.fillCorrect(Array(0..<81))
        return state
    }

    /// 经典 · 简单 · 3, 12:34, one hint, no mistake.
    private static func classicFacts() -> ShareCardFacts {
        let puzzle: Puzzle = SamplePuzzles.classic(puzzle: SamplePuzzles.wikiPuzzle,
                                                   solution: SamplePuzzles.wikiSolution)
        let request: GenerationRequest = GenerationRequest(mode: .classic, difficulty: Difficulty.preset(.easy),
                                                           source: SeedSource.level(3))
        return ShareCardFacts(state: solved(puzzle), request: request, facts: victory(hints: 1))
    }

    /// 杀手数独 · 专家 · ∞, 12:34, a record, streak 4 (a new best), three stars.
    private static func killerFacts() -> ShareCardFacts {
        let request: GenerationRequest = GenerationRequest(mode: .killer, difficulty: Difficulty.preset(.expert),
                                                           source: SeedSource.infinite(12))
        return ShareCardFacts(state: solved(SamplePuzzles.killerFixture), request: request,
                              facts: victory(newBest: true, streak: 4, newBestStreak: true))
    }

    /// 雷区数独 · 中等 · 1 (`MineSamplePuzzles.fixture`, as the UI-test fixtures label it), 12:34, three stars.
    private static func mineFacts() -> ShareCardFacts {
        return mineFacts(MineSamplePuzzles.fixturePuzzle)
    }

    private static func mineFacts(_ puzzle: Puzzle) -> ShareCardFacts {
        let request: GenerationRequest = GenerationRequest(mode: .minefield, difficulty: Difficulty.preset(.medium),
                                                           source: SeedSource.level(1))
        return ShareCardFacts(state: solved(puzzle), request: request, facts: victory())
    }

    // MARK: - Pixels

    /// The decoded image redrawn into an sRGB RGBA8 buffer (row 0 = top), so the byte layout is known.
    private struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        func rgb(_ x: Int, _ y: Int) -> (r: Double, g: Double, b: Double) {
            let o: Int = (y * width + x) * 4
            return (Double(bytes[o]) / 255.0, Double(bytes[o + 1]) / 255.0, Double(bytes[o + 2]) / 255.0)
        }

        func luminance(_ x: Int, _ y: Int) -> Double {
            let p = rgb(x, y)
            return 0.2126 * p.r + 0.7152 * p.g + 0.0722 * p.b
        }

        /// Mean and standard deviation of the luminance over a grid of samples.
        func luminanceStats(step: Int) -> (mean: Double, deviation: Double) {
            var sum: Double = 0
            var squares: Double = 0
            var n: Double = 0
            var y: Int = 0
            while y < height {
                var x: Int = 0
                while x < width {
                    let l: Double = luminance(x, y)
                    sum += l
                    squares += l * l
                    n += 1
                    x += step
                }
                y += step
            }
            if n == 0 { return (0, 0) }
            let mean: Double = sum / n
            let variance: Double = max(0, squares / n - mean * mean)
            return (mean, variance.squareRoot())
        }
    }

    private static func pixels(_ data: Data) -> Pixels? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let width: Int = image.width
        let height: Int = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes: [UInt8] = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? Pixels(width: width, height: height, bytes: bytes) : nil
    }

    @MainActor
    private static func render(_ facts: ShareCardFacts, dark: Bool,
                               backdrop: ShareCardBackdrop = ShareCardBackdrop.mesh) -> Data {
        return ShareCardRenderer.png(facts: facts, dark: dark, backdrop: backdrop) ?? Data()
    }

    private func assertClose(_ got: (r: Double, g: Double, b: Double), _ want: MeshPalette.RGB, _ what: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let tolerance: Double = 0.1
        XCTAssertEqual(got.r, want.r, accuracy: tolerance, what + " red", file: file, line: line)
        XCTAssertEqual(got.g, want.g, accuracy: tolerance, what + " green", file: file, line: line)
        XCTAssertEqual(got.b, want.b, accuracy: tolerance, what + " blue", file: file, line: line)
    }

    // MARK: - Image

    /// PNG signature, an IHDR of 1080 × 1350, and the same size once decoded: for light / dark × classic / killer /
    /// minefield.
    @MainActor
    func testPNGSignatureAndSize() {
        L10n.use(language: "zh-Hans")
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        for facts in [ShareCardRenderTests.classicFacts(), ShareCardRenderTests.killerFacts(),
                      ShareCardRenderTests.mineFacts()] {
            for dark in [false, true] {
                let what: String = "\(facts.mode.rawValue) dark=\(dark)"
                let data: Data = ShareCardRenderTests.render(facts, dark: dark)
                let head: [UInt8] = [UInt8](data.prefix(24))
                XCTAssertEqual(head.count, 24, what)
                if head.count < 24 { continue }
                XCTAssertEqual(Array(head[0..<8]), signature, what)
                XCTAssertEqual(Array(head[12..<16]), [0x49, 0x48, 0x44, 0x52], what + " IHDR")
                let width: Int = Int(head[16]) << 24 | Int(head[17]) << 16 | Int(head[18]) << 8 | Int(head[19])
                let height: Int = Int(head[20]) << 24 | Int(head[21]) << 16 | Int(head[22]) << 8 | Int(head[23])
                XCTAssertEqual(width, ShareCardRenderer.pixelWidth, what)
                XCTAssertEqual(height, ShareCardRenderer.pixelHeight, what)
                XCTAssertEqual(width, 1080)
                XCTAssertEqual(height, 1350)
                let decoded: Pixels? = ShareCardRenderTests.pixels(data)
                XCTAssertEqual(decoded?.width, 1080, what)
                XCTAssertEqual(decoded?.height, 1350, what)
            }
        }
    }

    /// Not blank, and the appearance reaches the image: dark is darker than light, and the two differ.
    @MainActor
    func testNotBlankAndAppearance() {
        L10n.use(language: "zh-Hans")
        for facts in [ShareCardRenderTests.classicFacts(), ShareCardRenderTests.killerFacts(),
                      ShareCardRenderTests.mineFacts()] {
            let what: String = facts.mode.rawValue
            let lightData: Data = ShareCardRenderTests.render(facts, dark: false)
            let darkData: Data = ShareCardRenderTests.render(facts, dark: true)
            XCTAssertNotEqual(lightData, darkData, what)
            guard let light = ShareCardRenderTests.pixels(lightData),
                  let dark = ShareCardRenderTests.pixels(darkData) else {
                XCTFail("no pixels: " + what)
                continue
            }
            let lightStats = light.luminanceStats(step: 9)
            let darkStats = dark.luminanceStats(step: 9)
            XCTAssertGreaterThan(lightStats.deviation, 0.03, what + " light is blank")
            XCTAssertGreaterThan(darkStats.deviation, 0.03, what + " dark is blank")
            XCTAssertGreaterThan(lightStats.mean, 0.6, what)
            XCTAssertLessThan(darkStats.mean, 0.4, what)
            // The opaque panel, in its top margin above the title (180 pt, 15 pt).
            XCTAssertGreaterThan(light.luminance(540, 45), 0.9, what + " light panel")
            XCTAssertLessThan(dark.luminance(540, 45), 0.25, what + " dark panel")
        }
    }

    /// The second way to the picture (`ShareCardRenderer.drawnImage`), for a system that hands out no image: as large,
    /// upright, on the panel of its appearance, and not blank.
    @MainActor
    func testDrawnImageIsAFullCard() throws {
        L10n.use(language: "zh-Hans")
        for facts in [ShareCardRenderTests.classicFacts(), ShareCardRenderTests.killerFacts(),
                      ShareCardRenderTests.mineFacts()] {
            for dark in [false, true] {
                let what: String = "\(facts.mode.rawValue) dark=\(dark)"
                let drawn: UIImage = try XCTUnwrap(ShareCardRenderer.drawnImage(facts: facts, dark: dark), what)
                XCTAssertEqual(drawn.scale, ShareCardRenderer.scale, what)
                let data: Data = try XCTUnwrap(drawn.pngData(), what)
                let image: Pixels = try XCTUnwrap(ShareCardRenderTests.pixels(data), what)
                XCTAssertEqual(image.width, 1080, what)
                XCTAssertEqual(image.height, 1350, what)
                XCTAssertGreaterThan(image.luminanceStats(step: 9).deviation, 0.03, what + " is blank")
                let top: Double = image.luminance(540, 45)
                XCTAssertTrue(dark ? top < 0.25 : top > 0.9, what + " panel: \(top)")
                // Upright: here runs the top outline of the board (pixel rows 152 to 155). As far from the bottom edge
                // is a bare part of the row with hints and mistakes.
                let edge: Double = image.luminance(540, 153)
                XCTAssertTrue(dark ? edge > 0.4 : edge < 0.6, what + " board outline: \(edge)")
            }
        }
    }

    /// The corners carry the mode's mesh colours (style `.home`): top-left = colour 0, bottom-right = colour 8,
    /// bottom-left = colour 6 (the base). Same corners for the linear fallback (bottom-left is a mix there).
    @MainActor
    func testBackgroundCorners() {
        L10n.use(language: "zh-Hans")
        for facts in [ShareCardRenderTests.classicFacts(), ShareCardRenderTests.killerFacts(),
                      ShareCardRenderTests.mineFacts()] {
            for dark in [false, true] {
                let want: [MeshPalette.RGB] = MeshPalette.meshRGB(mode: facts.mode, style: BackgroundStyle.home,
                                                                  dark: dark)
                XCTAssertEqual(want.count, 9)
                if want.count != 9 { continue }
                for backdrop in [ShareCardBackdrop.mesh, ShareCardBackdrop.linear] {
                    let what: String = "\(facts.mode.rawValue) dark=\(dark) \(backdrop)"
                    guard let image = ShareCardRenderTests.pixels(
                        ShareCardRenderTests.render(facts, dark: dark, backdrop: backdrop)) else {
                        XCTFail("no pixels: " + what)
                        continue
                    }
                    assertClose(image.rgb(2, 2), want[0], what + " top-left")
                    assertClose(image.rgb(image.width - 3, image.height - 3), want[8], what + " bottom-right")
                    if backdrop == ShareCardBackdrop.mesh {
                        assertClose(image.rgb(2, image.height - 3), want[6], what + " bottom-left")
                    }
                }
            }
        }
    }

    /// Classic and killer give different pictures, and the linear fallback is a full picture too.
    @MainActor
    func testModesDifferAndFallbackRenders() {
        L10n.use(language: "zh-Hans")
        let classic: Data = ShareCardRenderTests.render(ShareCardRenderTests.classicFacts(), dark: false)
        let killer: Data = ShareCardRenderTests.render(ShareCardRenderTests.killerFacts(), dark: false)
        XCTAssertFalse(classic.isEmpty)
        XCTAssertNotEqual(classic, killer)
        let linear: Data = ShareCardRenderTests.render(ShareCardRenderTests.classicFacts(), dark: false,
                                                       backdrop: ShareCardBackdrop.linear)
        let image: Pixels? = ShareCardRenderTests.pixels(linear)
        XCTAssertEqual(image?.width, 1080)
        XCTAssertEqual(image?.height, 1350)
        XCTAssertGreaterThan(image?.luminanceStats(step: 9).deviation ?? 0, 0.03)
    }

    /// Cage ink on the light card: neutral grey (the dashes are black at 0.55, the sums black at 0.72, on the white
    /// board) and darker than the thin grid lines (about 0.83). The killer fixture has no givens, so all its digits
    /// are the blue accent, which is not neutral; a classic given is near-black and neutral, but lies outside the
    /// windows below.
    private static func isCageInk(_ p: (r: Double, g: Double, b: Double)) -> Bool {
        let neutral: Bool = abs(p.r - p.g) < 0.08 && abs(p.g - p.b) < 0.08 && abs(p.r - p.b) < 0.08
        let luminance: Double = 0.2126 * p.r + 0.7152 * p.g + 0.0722 * p.b
        return neutral && luminance < 0.65
    }

    /// The most cage-ink pixels in one column of the window (a vertical dashed line fills about 60 % of its column).
    private static func bestColumnInk(_ image: Pixels, x: ClosedRange<Int>, y: ClosedRange<Int>) -> Int {
        var best: Int = 0
        for px in x {
            var count: Int = 0
            for py in y where isCageInk(image.rgb(px, py)) {
                count += 1
            }
            best = max(best, count)
        }
        return best
    }

    /// All cage-ink pixels of the window.
    private static func windowInk(_ image: Pixels, x: ClosedRange<Int>, y: ClosedRange<Int>) -> Int {
        var count: Int = 0
        for py in y {
            for px in x where isCageInk(image.rgb(px, py)) {
                count += 1
            }
        }
        return count
    }

    /// Follow-up F1: the killer card really carries its cages. Board origin in pixels (121.5, 151.5), cell 93 px,
    /// dash inset 0.07 × 31 pt = 6.5 px, dash 3 px wide in a 9 on / 6 off pattern.
    /// - A cage edge: r2c2 (cell 10, cage of r1c2 + r2c2, sum 12) and r2c3 (cell 11) are in different cages, so a
    ///   dashed line runs down the right side of r2c2, 6.5 px left of the cell line: x ≈ 121.5 + 186 − 6.5 = 301.
    ///   The window (x 296...305, y 262...321: four dash periods, clear of the thin cell line at 307.5, of the next
    ///   cage's dash at 314 and of the digits) holds about 36 ink pixels in its best column.
    /// - A cage sum: 「12」 at the top-left of r1c2 (cell 1), 8.4 pt semibold, ink from 2.8 pt to 8.7 pt below the
    ///   board's top. The window (x 224...252, y 161...175) lies inside the sum's patch, where no dash is drawn, and
    ///   above the cell's digit.
    /// The classic card has nothing in either window (its digit in r1c2 starts about 4 px below the second one).
    @MainActor
    func testKillerCardShowsCageEdgeAndSum() {
        L10n.use(language: "zh-Hans")
        let killerFacts: ShareCardFacts = ShareCardRenderTests.killerFacts()
        // The geometry above, from the fixture itself.
        XCTAssertTrue(killerFacts.hasCages)
        XCTAssertEqual(killerFacts.cageOf.count, 81)
        if killerFacts.cageOf.count != 81 { return }
        XCTAssertEqual(killerFacts.cageOf[1], killerFacts.cageOf[10], "r1c2 and r2c2 share a cage")
        XCTAssertNotEqual(killerFacts.cageOf[10], killerFacts.cageOf[11], "a cage edge between r2c2 and r2c3")
        XCTAssertNotEqual(killerFacts.cageOf[0], killerFacts.cageOf[1])
        let cage: Cage? = killerFacts.cages.first { (c: Cage) -> Bool in c.cells.contains(1) }
        XCTAssertEqual(cage?.cells.min(), 1, "r1c2 carries the sum")
        XCTAssertEqual(cage?.sum, 12)

        guard let killer = ShareCardRenderTests.pixels(ShareCardRenderTests.render(killerFacts, dark: false)),
              let classic = ShareCardRenderTests.pixels(
                ShareCardRenderTests.render(ShareCardRenderTests.classicFacts(), dark: false)) else {
            XCTFail("no pixels")
            return
        }
        for image in [killer, classic] {
            XCTAssertEqual(image.width, 1080)
            XCTAssertEqual(image.height, 1350)
            if image.width != 1080 || image.height != 1350 { return }
        }
        let edgeX: ClosedRange<Int> = 296...305
        let edgeY: ClosedRange<Int> = 262...321
        let killerEdge: Int = ShareCardRenderTests.bestColumnInk(killer, x: edgeX, y: edgeY)
        let classicEdge: Int = ShareCardRenderTests.bestColumnInk(classic, x: edgeX, y: edgeY)
        XCTAssertGreaterThanOrEqual(killerEdge, 15, "the dashed cage edge right of r2c2 (about 36 expected)")
        XCTAssertLessThanOrEqual(classicEdge, 2, "classic has no cage edge there")

        let sumX: ClosedRange<Int> = 224...252
        let sumY: ClosedRange<Int> = 161...175
        let killerSum: Int = ShareCardRenderTests.windowInk(killer, x: sumX, y: sumY)
        let classicSum: Int = ShareCardRenderTests.windowInk(classic, x: sumX, y: sumY)
        XCTAssertGreaterThanOrEqual(killerSum, 20, "the cage sum 12 in r1c2")
        XCTAssertLessThanOrEqual(classicSum, 4, "classic has no cage sum there")
    }

    /// The board holds digits in both colours: the player's accent (#2F6FED on the light card) and the givens'
    /// near-black. Board rectangle in pixels: x 121.5...958.5, y 151.5...988.5 (cell 93 px).
    @MainActor
    func testBoardShowsGivensAndPlayerDigits() {
        L10n.use(language: "zh-Hans")
        guard let image = ShareCardRenderTests.pixels(
            ShareCardRenderTests.render(ShareCardRenderTests.classicFacts(), dark: false)) else {
            XCTFail("no pixels")
            return
        }
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1350)
        if image.width != 1080 || image.height != 1350 { return }
        var accent: Int = 0
        var ink: Int = 0
        var y: Int = 157
        while y < 983 {
            var x: Int = 127
            while x < 953 {
                let p = image.rgb(x, y)
                if p.b - p.r > 0.5 {
                    accent += 1
                } else if p.r < 0.2 && p.g < 0.2 && p.b < 0.2 {
                    ink += 1
                }
                x += 2
            }
            y += 2
        }
        XCTAssertGreaterThan(accent, 500, "the player's digits")
        XCTAssertGreaterThan(ink, 500, "the givens and the box lines")
    }

    // MARK: - Minefield board (M8a)

    /// Centre of board cell `i` in image pixels, from the card's own measures: the rows are centred in the card, the
    /// board starts at (40.5, 50.5) pt = (121.5, 151.5) px, a cell is 93 px, so r1c1 is centred at (168, 198).
    private static func cellCenter(_ i: Int) -> (x: Int, y: Int) {
        typealias M = ShareCardMetrics
        let rows: CGFloat = M.titleHeight + M.titleGap + M.board + M.boardGap + M.timeHeight + M.timeGap
            + M.statsHeight + M.footerGap + M.footerHeight
        let left: CGFloat = (M.size.width - M.board) / 2
        let top: CGFloat = (M.size.height - rows) / 2 + M.titleHeight + M.titleGap
        let x: CGFloat = (left + (CGFloat(i % 9) + 0.5) * M.cell) * ShareCardRenderer.scale
        let y: CGFloat = (top + (CGFloat(i / 9) + 0.5) * M.cell) * ShareCardRenderer.scale
        return (Int(x.rounded()), Int(y.rounded()))
    }

    /// The window of a cell that holds everything the card may draw in it: 28 px to each side of the centre. A bead
    /// reaches 24 px and a ring would reach 14 px; the grid lines and the board's rounded corners stay outside.
    private static let cellReach: Int = 28

    /// Pixels of that window that are not the light board's white.
    private static func markedPixels(_ image: Pixels, cell: Int) -> Int {
        let c = cellCenter(cell)
        var count: Int = 0
        for y in (c.y - cellReach)...(c.y + cellReach) {
            for x in (c.x - cellReach)...(c.x + cellReach) {
                let p = image.rgb(x, y)
                if min(p.r, min(p.g, p.b)) < 0.97 {
                    count += 1
                }
            }
        }
        return count
    }

    /// Luminance of the darkest pixel of that window (the solid core of a digit's strokes).
    private static func darkestLuminance(_ image: Pixels, cell: Int) -> Double {
        let c = cellCenter(cell)
        var darkest: Double = 1
        for y in (c.y - cellReach)...(c.y + cellReach) {
            for x in (c.x - cellReach)...(c.x + cellReach) {
                darkest = min(darkest, image.luminance(x, y))
            }
        }
        return darkest
    }

    /// The light minefield card (row 1 of the fixture: `1 * . . . 1 1 . *`):
    /// - every mine is a bead in ink #1F2430, not in the text colour. Sampled 10 px right of and below the cell's
    ///   centre (r1c2: (271, 208)), inside the bead (radius 0.26 × 93 = 24 px) and clear of the highlight dot (radius
    ///   7 px, centred 7 px left of and above the centre: (254, 191)), which is lighter;
    /// - every closed safe cell is white all over (r1c3 is centred at (354, 198)): no ring, no answer code;
    /// - open cells carry their clue: near-black, 0 in the secondary grey (r6c1);
    /// - no accent blue anywhere on the board.
    @MainActor
    func testMinefieldCardShowsBeadsCluesAndBlankSafeCells() {
        L10n.use(language: "zh-Hans")
        let facts: ShareCardFacts = ShareCardRenderTests.mineFacts()
        // The cells above, from the fixture itself.
        XCTAssertEqual(facts.mineLayout.count, 81)
        XCTAssertEqual(facts.clueNumbers.count, 81)
        if facts.mineLayout.count != 81 || facts.clueNumbers.count != 81 { return }
        XCTAssertTrue(facts.mineLayout[1], "r1c2 is a mine")
        XCTAssertFalse(facts.mineLayout[2], "r1c3 is safe")
        XCTAssertEqual(facts.clueNumbers[2], -1, "r1c3 is closed")
        XCTAssertEqual(facts.clueNumbers[45], 0, "r6c1 is an open 0")
        // The pixels above, from the card's measures.
        let mine = ShareCardRenderTests.cellCenter(1)
        XCTAssertEqual(mine.x, 261)
        XCTAssertEqual(mine.y, 198)
        let safe = ShareCardRenderTests.cellCenter(2)
        XCTAssertEqual(safe.x, 354)
        XCTAssertEqual(safe.y, 198)

        guard let image = ShareCardRenderTests.pixels(ShareCardRenderTests.render(facts, dark: false)) else {
            XCTFail("no pixels")
            return
        }
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1350)
        if image.width != 1080 || image.height != 1350 { return }

        for i in 0..<81 {
            let what: String = "r\(i / 9 + 1)c\(i % 9 + 1)"
            let c = ShareCardRenderTests.cellCenter(i)
            if facts.mineLayout[i] {
                let ink = image.rgb(c.x + 10, c.y + 10)
                XCTAssertEqual(ink.r, 0x1F / 255.0, accuracy: 0.03, what + " bead red")
                XCTAssertEqual(ink.g, 0x24 / 255.0, accuracy: 0.03, what + " bead green")
                XCTAssertEqual(ink.b, 0x30 / 255.0, accuracy: 0.03, what + " bead blue")
                XCTAssertGreaterThan(image.luminance(c.x - 7, c.y - 7), 0.5, what + " bead highlight")
            } else if facts.clueNumbers[i] < 0 {
                XCTAssertEqual(ShareCardRenderTests.markedPixels(image, cell: i), 0, what + " must be blank")
            } else if facts.clueNumbers[i] == 0 {
                XCTAssertEqual(ShareCardRenderTests.darkestLuminance(image, cell: i), 0.49, accuracy: 0.07,
                               what + " is a secondary 0")
            } else {
                XCTAssertLessThan(ShareCardRenderTests.darkestLuminance(image, cell: i), 0.15, what + " shows its clue")
            }
        }

        var accent: Int = 0
        for y in stride(from: 157, to: 983, by: 2) {
            for x in stride(from: 127, to: 953, by: 2) {
                let p = image.rgb(x, y)
                if p.b - p.r > 0.2 {
                    accent += 1
                }
            }
        }
        XCTAssertEqual(accent, 0, "no accent blue on the minefield board")
    }

    /// Malformed minefield data (the fixture with one mine missing): the card draws the grid only, never the answer
    /// codes 1 and 2 as digits.
    @MainActor
    func testMalformedMinefieldCardShowsTheGridOnly() {
        L10n.use(language: "zh-Hans")
        let good: Puzzle = MineSamplePuzzles.fixturePuzzle
        var solution: [UInt8] = good.solution
        solution[1] = MineRules.safeValue
        let facts: ShareCardFacts = ShareCardRenderTests.mineFacts(
            Puzzle(mode: .minefield, givens: good.givens, solution: solution))
        XCTAssertEqual(facts.mineLayout, [])
        XCTAssertEqual(facts.clueNumbers, [])
        XCTAssertEqual(facts.digits.count, 81, "there are codes that could be drawn by mistake")

        guard let image = ShareCardRenderTests.pixels(ShareCardRenderTests.render(facts, dark: false)) else {
            XCTFail("no pixels")
            return
        }
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1350)
        if image.width != 1080 || image.height != 1350 { return }
        for i in 0..<81 {
            XCTAssertEqual(ShareCardRenderTests.markedPixels(image, cell: i), 0,
                           "r\(i / 9 + 1)c\(i % 9 + 1) must be blank")
        }
        // The box line right of column 3: 4.5 px wide, centred at x = 121.5 + 279 = 400.5.
        XCTAssertLessThan(image.luminance(400, 198), 0.35, "the grid is still drawn")
    }

    // MARK: - Spoken sentence

    private func sentences() -> (classic: String, killer: String, mine: String) {
        return (ShareCardRenderer.spokenSummary(ShareCardRenderTests.classicFacts()),
                ShareCardRenderer.spokenSummary(ShareCardRenderTests.killerFacts()),
                ShareCardRenderer.spokenSummary(ShareCardRenderTests.mineFacts()))
    }

    func testSpokenSummaryZhHans() {
        L10n.use(language: "zh-Hans")
        let got = sentences()
        XCTAssertEqual(got.classic, "经典 · 简单 · 3，用时 12:34，3 颗星中的 2 颗，提示 1，错误 0")
        XCTAssertEqual(got.killer, "杀手数独 · 专家 · ∞，用时 12:34，新纪录，3 颗星中的 3 颗，提示 0，错误 0，连胜 4，最佳连胜")
        XCTAssertEqual(got.mine, "雷区数独 · 中等 · 1，用时 12:34，3 颗星中的 3 颗，提示 0，错误 0")
    }

    func testSpokenSummaryZhHant() {
        L10n.use(language: "zh-Hant")
        let got = sentences()
        XCTAssertEqual(got.classic, "經典 · 簡單 · 3，用時 12:34，3 顆星中的 2 顆，提示 1，錯誤 0")
        XCTAssertEqual(got.killer, "殺手數獨 · 專家 · ∞，用時 12:34，新紀錄，3 顆星中的 3 顆，提示 0，錯誤 0，連勝 4，最佳連勝")
        XCTAssertEqual(got.mine, "雷區數獨 · 中等 · 1，用時 12:34，3 顆星中的 3 顆，提示 0，錯誤 0")
    }

    func testSpokenSummaryEnglish() {
        L10n.use(language: "en")
        let got = sentences()
        XCTAssertEqual(got.classic, "Classic · Easy · 3, Time 12:34, 2 of 3 stars, Hints 1, Mistakes 0")
        XCTAssertEqual(got.killer,
                       "Killer · Expert · ∞, Time 12:34, New Record, 3 of 3 stars, Hints 0, Mistakes 0, Streak 4, Best Streak")
        XCTAssertEqual(got.mine, "Minefield · Medium · 1, Time 12:34, 3 of 3 stars, Hints 0, Mistakes 0")
    }

    func testSpokenSummaryGerman() {
        L10n.use(language: "de")
        let got = sentences()
        XCTAssertEqual(got.classic, "Klassisch · Einfach · 3, Zeit: 12:34, 2 von 3 Sternen, Tipps: 1, Fehler: 0")
        XCTAssertEqual(got.killer, "Killer · Experte · ∞, Zeit: 12:34, Neuer Rekord, 3 von 3 Sternen, Tipps: 0, "
                       + "Fehler: 0, Serie: 4, Beste Serie")
        XCTAssertEqual(got.mine, "Minen · Mittel · 1, Zeit: 12:34, 3 von 3 Sternen, Tipps: 0, Fehler: 0")
    }

    /// The colons have a no-break space before them (`L10nFrenchTests.typeset`).
    func testSpokenSummaryFrench() {
        L10n.use(language: "fr")
        let got = sentences()
        XCTAssertEqual(got.classic, L10nFrenchTests.typeset(
            "Classique · Facile · 3, Temps : 12:34, 2 étoiles sur 3, Indices : 1, Erreurs : 0"))
        XCTAssertEqual(got.killer, L10nFrenchTests.typeset(
            "Killer · Expert · ∞, Temps : 12:34, Nouveau record, 3 étoiles sur 3, Indices : 0, Erreurs : 0, "
            + "Série : 4, Meilleure série"))
        XCTAssertEqual(got.mine, L10nFrenchTests.typeset(
            "Mines · Moyen · 1, Temps : 12:34, 3 étoiles sur 3, Indices : 0, Erreurs : 0"))
    }

    /// A streak that is not a new best has no 「最佳连胜」; a level game has no streak part at all.
    func testSpokenSummaryStreakParts() {
        L10n.use(language: "zh-Hans")
        let request: GenerationRequest = GenerationRequest(mode: .killer, difficulty: Difficulty.preset(.expert),
                                                           source: SeedSource.infinite(12))
        let plain: ShareCardFacts = ShareCardFacts(state: ShareCardRenderTests.solved(SamplePuzzles.killerFixture),
                                                   request: request,
                                                   facts: ShareCardRenderTests.victory(mistakes: 2, streak: 4))
        XCTAssertEqual(ShareCardRenderer.spokenSummary(plain),
                       "杀手数独 · 专家 · ∞，用时 12:34，3 颗星中的 2 颗，提示 0，错误 2，连胜 4")
        XCTAssertFalse(ShareCardRenderer.spokenSummary(ShareCardRenderTests.classicFacts()).contains("连胜"))
    }
}
