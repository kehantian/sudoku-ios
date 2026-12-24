import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P4 (A7, KT's decision D2 = A): the small board of the home card shows killer cages, in a save and in the
/// preview of a new game.
final class HomePreviewTests: XCTestCase {

    /// The summary of an untouched save of `puzzle`.
    private static func summary(_ puzzle: Puzzle) -> SaveSummary {
        let request = GenerationRequest(mode: puzzle.mode, difficulty: Difficulty.preset(Preset.hard),
                                        source: SeedSource.level(1))
        let save = SaveGame(request: request, baseSeed: 0, state: GameState(puzzle: puzzle), elapsedSeconds: 0,
                            noteMode: false, selectedCell: nil, assisted: false)
        return SaveSummary(slot: SaveSlot.main, save: save)
    }

    func testOnlyKillerSavesHaveCages() {
        let killer: SaveSummary = HomePreviewTests.summary(SamplePuzzles.killerFixture)
        XCTAssertEqual(killer.filled, 0, "the fixture has no givens: without cages its board would be an empty grid")
        XCTAssertEqual(killer.cages, SamplePuzzles.killerFixture.cages.map { (cage: Cage) -> [Int] in cage.cells })
        XCTAssertEqual(HomePreviewTests.summary(SamplePuzzles.classicFixture).cages, [])
        XCTAssertEqual(HomePreviewTests.summary(MineSamplePuzzles.fixturePuzzle).cages, [])
    }

    // MARK: - Large text

    /// The 「继续」 card of a game that has run for more than ten hours, on an iPhone 17e (page margins 20 pt).
    private static let cardWidth: CGFloat = 390 - 2 * 20
    private static let cardHeight: CGFloat = 170

    @MainActor
    private static func resumeCard() -> HomeHero {
        let request = GenerationRequest(mode: GameMode.classic, difficulty: Difficulty.preset(Preset.medium),
                                        source: SeedSource.level(1))
        let save = SaveGame(request: request, baseSeed: 0, state: GameState(puzzle: SamplePuzzles.classicFixture),
                            elapsedSeconds: 12 * 3600 + 34 * 60 + 56, noteMode: false, selectedCell: nil,
                            assisted: false)
        return HomeHero(summary: SaveSummary(slot: SaveSlot.main, save: save), line: S.heroLine(request),
                        height: cardHeight, boardSide: cardHeight - 32, vertical: false, large: false,
                        mode: GameMode.classic, motion: false, action: {})
    }

    @MainActor
    private static func size<Content: View>(_ view: Content, width: CGFloat, text: DynamicTypeSize) -> CGSize {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, text))
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    /// The card keeps the height the page gives it up to the largest ordinary text size. At the accessibility sizes it
    /// grows with its texts, and time and percentage each fit one line of it whole: "…" stood there before.
    @MainActor
    func testTheResumeCardGrowsWithLargeText() {
        let card: HomeHero = HomePreviewTests.resumeCard()
        for text in DynamicTypeSize.allCases {
            let size: CGSize = HomePreviewTests.size(card, width: HomePreviewTests.cardWidth, text: text)
            XCTAssertEqual(size.width, HomePreviewTests.cardWidth, accuracy: 0.5, "\(text)")
            guard text.isAccessibilitySize else {
                XCTAssertEqual(size.height, HomePreviewTests.cardHeight, accuracy: 0.5, "\(text)")
                continue
            }
            // The game line and one line of figures, at least.
            XCTAssertGreaterThan(size.height, HomePreviewTests.cardHeight + 60, "\(text)")
            let room: CGFloat = HomePreviewTests.cardWidth - 2 * 16
            let clock: CGSize = HomePreviewTests.size(card.clock.fixedSize(), width: 10_000, text: text)
            XCTAssertGreaterThan(clock.width, 0)
            XCTAssertLessThanOrEqual(clock.width, room, "the time, \(text)")
            let fill: CGSize = HomePreviewTests.size(card.fillFigure(ring: 50, lineWidth: 7).fixedSize(), width: 10_000,
                                                     text: text)
            XCTAssertGreaterThan(fill.width, 50)
            XCTAssertLessThanOrEqual(fill.width, room, "the percentage, \(text)")
        }
    }

    // MARK: - Killer preview

    /// The preview's cages cover the board once, and its digits break no cage.
    @MainActor
    func testKillerPreviewIsAValidKillerBoard() {
        let cages: [[Int]] = HomeHero.decorativeKillerCages
        let values: [UInt8] = HomeHero.decorativeKillerValues
        XCTAssertEqual(cages.flatMap { (cells: [Int]) -> [Int] in cells }.sorted(), Array(0..<81))
        XCTAssertEqual(values.count, 81)
        XCTAssertTrue(values.contains { (value: UInt8) -> Bool in value != 0 })
        for cells in cages {
            let digits: [UInt8] = cells.map { (cell: Int) -> UInt8 in values[cell] }
                .filter { (value: UInt8) -> Bool in value != 0 }
            XCTAssertEqual(Set(digits).count, digits.count, "a digit twice in cage \(cells)")
        }
    }

    /// Mean brightness (0 black ... 1 white) of a mini board without digits, 136 pt wide (the 17e's 「继续」 card).
    @MainActor
    private static func brightness(cages: [[Int]], dark: Bool) throws -> Double {
        let view = MiniBoardView(values: [], givens: [], side: 136, cages: cages)
            .environment(\.colorScheme, dark ? ColorScheme.dark : ColorScheme.light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let image: CGImage = try XCTUnwrap(renderer.uiImage?.cgImage)
        let side: Int = 136
        let space: CGColorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes: [UInt8] = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        XCTAssertTrue(drawn)
        var sum: Int = 0
        for k in 0..<(side * side) {
            sum += Int(bytes[k * 4])
        }
        return Double(sum) / Double(side * side * 255)
    }

    /// The cages of an empty killer board are drawn, in light (darker than the bare grid) and in dark (brighter), and
    /// stay faint: they move the board's mean by less than a tenth.
    @MainActor
    func testCagesAreDrawnFaintly() throws {
        let cages: [[Int]] = HomeHero.decorativeKillerCages
        let light: Double = try HomePreviewTests.brightness(cages: [], dark: false)
            - HomePreviewTests.brightness(cages: cages, dark: false)
        XCTAssertGreaterThan(light, 0.005)
        XCTAssertLessThan(light, 0.1)
        let dark: Double = try HomePreviewTests.brightness(cages: cages, dark: true)
            - HomePreviewTests.brightness(cages: [], dark: true)
        XCTAssertGreaterThan(dark, 0.005)
        XCTAssertLessThan(dark, 0.1)
    }
}
