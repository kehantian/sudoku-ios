import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P3 (A6 with D1 = C, A9): the surfaces of the rows and level tiles, one colour per meaning, and the contrast
/// of the icons that sit on those surfaces, in light and in dark.
///
/// Liquid Glass cannot be drawn off screen, so its colour is modelled: on the CI screenshots the stats strip of 记录
/// (the same `Glass.regular` over the same page) is the page under at least 55 % white in every channel. The tests take
/// that 55 % over every colour of the three modes' list pages, which is darker than the glass that was measured.
final class RowSurfaceTests: XCTestCase {

    private typealias RGB = MeshPalette.RGB

    private static let white: RGB = RGB(1, 1, 1)
    private static let glassFrost: Double = 0.55
    /// WCAG 1.4.11: icons against what they sit on.
    private static let iconContrast: Double = 3.0

    // MARK: - Colour helpers

    /// A colour in one appearance: sRGB channels and opacity.
    private struct Paint {
        let rgb: RGB
        let alpha: Double
    }

    @MainActor
    private static func paint(_ color: UIColor, dark: Bool) throws -> Paint {
        let traits: UITraitCollection = UITraitCollection(
            userInterfaceStyle: dark ? UIUserInterfaceStyle.dark : UIUserInterfaceStyle.light)
        let space: CGColorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let converted: CGColor = try XCTUnwrap(color.resolvedColor(with: traits).cgColor.converted(
            to: space, intent: CGColorRenderingIntent.defaultIntent, options: nil))
        let parts: [CGFloat] = try XCTUnwrap(converted.components)
        XCTAssertEqual(parts.count, 4)
        return Paint(rgb: RGB(Double(parts[0]), Double(parts[1]), Double(parts[2])), alpha: Double(parts[3]))
    }

    @MainActor
    private static func paint(_ color: Color, dark: Bool) throws -> Paint {
        return try paint(UIColor(color), dark: dark)
    }

    /// The app's accent from its asset (what `Color.accentColor` draws).
    @MainActor
    private static func accent(dark: Bool) throws -> RGB {
        let asset: UIColor = try XCTUnwrap(UIColor(named: "AccentColor", in: Bundle.main, compatibleWith: nil))
        return try paint(asset, dark: dark).rgb
    }

    /// WCAG 2.x relative luminance.
    private static func luminance(_ c: RGB) -> Double {
        func linear(_ v: Double) -> Double {
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    /// WCAG 2.x contrast ratio (1...21).
    private static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let la: Double = luminance(a)
        let lb: Double = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Hue in degrees.
    private static func hue(_ c: RGB) -> Double {
        var h: CGFloat = 0
        UIColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: 1)
            .getHue(&h, saturation: nil, brightness: nil, alpha: nil)
        return Double(h) * 360
    }

    // MARK: - Surfaces

    /// Every colour of the list pages (the mesh of each mode).
    private static func pages(dark: Bool) -> [RGB] {
        return GameMode.allCases.flatMap { (mode: GameMode) -> [RGB] in
            return MeshPalette.meshRGB(mode: mode, style: BackgroundStyle.list, dark: dark)
        }
    }

    /// The colour of a section surface over a page colour (glass: the model above).
    private static func draw(_ surface: Theme.SectionSurface, over page: RGB) -> RGB {
        switch surface {
        case .glass:
            return MeshPalette.mix(page, white, glassFrost)
        case .frost(let opacity):
            return MeshPalette.mix(page, white, opacity)
        case .clear:
            return page
        }
    }

    /// The colour of a level tile on its tray over a page colour.
    @MainActor
    private static func tile(completed: Bool, dark: Bool, over page: RGB) throws -> RGB {
        let tray: RGB = draw(Theme.levelTraySurface(dark: dark), over: page)
        let fill: Paint = try paint(Theme.levelTileFill(completed: completed, dark: dark), dark: dark)
        let color: RGB = try completed ? accent(dark: dark) : fill.rgb
        return MeshPalette.mix(tray, color, fill.alpha)
    }

    /// D1 = C: real glass behind the light sections and the light level tray; the dark rows keep their 8 % white and
    /// the dark tiles their page.
    func testSectionsAreGlassInLightAndPlainInDark() {
        XCTAssertEqual(Theme.sectionSurface(dark: false), Theme.SectionSurface.glass)
        XCTAssertEqual(Theme.levelTraySurface(dark: false), Theme.SectionSurface.glass)
        XCTAssertEqual(Theme.sectionSurface(dark: true), Theme.SectionSurface.frost(0.08))
        XCTAssertEqual(Theme.levelTraySurface(dark: true), Theme.SectionSurface.clear)
    }

    /// Light rows are lighter than the page (they were 6 % black: darker).
    func testLightRowsAreLighterThanThePage() {
        for page in RowSurfaceTests.pages(dark: false) {
            let row: RGB = RowSurfaceTests.draw(Theme.sectionSurface(dark: false), over: page)
            XCTAssertGreaterThan(RowSurfaceTests.luminance(row), RowSurfaceTests.luminance(page))
        }
    }

    @MainActor
    func testLevelTileFills() throws {
        for dark in [false, true] {
            let open: Paint = try RowSurfaceTests.paint(Theme.levelTileFill(completed: false, dark: dark), dark: dark)
            XCTAssertEqual(open.rgb.r, 1, accuracy: 0.001)
            XCTAssertEqual(open.rgb.g, 1, accuracy: 0.001)
            XCTAssertEqual(open.rgb.b, 1, accuracy: 0.001)
            XCTAssertEqual(open.alpha, dark ? 0.08 : 0.55, accuracy: 0.001)
            let done: Paint = try RowSurfaceTests.paint(Theme.levelTileFill(completed: true, dark: dark), dark: dark)
            XCTAssertEqual(done.alpha, 0.14, accuracy: 0.001)

            // The hairline: only on untouched light tiles.
            let openRim: Paint = try RowSurfaceTests.paint(Theme.levelTileRim(completed: false, dark: dark), dark: dark)
            let doneRim: Paint = try RowSurfaceTests.paint(Theme.levelTileRim(completed: true, dark: dark), dark: dark)
            XCTAssertEqual(openRim.alpha, dark ? 0 : 0.08, accuracy: 0.001)
            XCTAssertEqual(doneRim.alpha, 0, accuracy: 0.001)
        }
    }

    /// A completed tile keeps a visible accent tint beside an untouched one: clearly less red, still blue.
    @MainActor
    func testCompletedTilesStandOutInLight() throws {
        for page in RowSurfaceTests.pages(dark: false) {
            let done: RGB = try RowSurfaceTests.tile(completed: true, dark: false, over: page)
            let open: RGB = try RowSurfaceTests.tile(completed: false, dark: false, over: page)
            XCTAssertGreaterThan(open.r - done.r, 0.1)
            XCTAssertGreaterThan(done.b - done.r, open.b - open.r)
        }
    }

    // MARK: - One colour per meaning

    @MainActor
    func testStreakIsOrangeAndAwardIsGold() throws {
        for dark in [false, true] {
            let name: String = dark ? "dark" : "light"
            let streak: Paint = try RowSurfaceTests.paint(Theme.streakColor(dark: dark), dark: dark)
            let award: Paint = try RowSurfaceTests.paint(Theme.awardColor(dark: dark), dark: dark)
            XCTAssertEqual(streak.alpha, 1, accuracy: 0.001)
            XCTAssertEqual(award.alpha, 1, accuracy: 0.001)
            let orange: Double = RowSurfaceTests.hue(streak.rgb)
            let gold: Double = RowSurfaceTests.hue(award.rgb)
            XCTAssertTrue((20...37).contains(orange), "\(name) streak has hue \(orange)")
            XCTAssertTrue((38...50).contains(gold), "\(name) award has hue \(gold)")
        }
        // In dark the award is the gold of the victory card.
        XCTAssertEqual(Theme.awardColor(dark: true), VictoryPalette.gold(dark: true))
    }

    func testZeroIsGrey() {
        XCTAssertEqual(Theme.zeroColor, Color.secondary)
        XCTAssertEqual(Theme.solvedTint(0), Theme.zeroColor)
        XCTAssertEqual(Theme.solvedTint(1), Color.accentColor)
        for dark in [false, true] {
            XCTAssertEqual(Theme.streakTint(0, dark: dark), Theme.zeroColor)
            XCTAssertEqual(Theme.awardTint(0, dark: dark), Theme.zeroColor)
            XCTAssertEqual(Theme.streakTint(1, dark: dark), Theme.streakColor(dark: dark))
            XCTAssertEqual(Theme.awardTint(1, dark: dark), Theme.awardColor(dark: dark))
        }
    }

    // MARK: - Contrast

    /// Accent, streak and award icons on the rows of 记录, 教学 and 更多.
    @MainActor
    func testIconsReadOnRows() throws {
        for dark in [false, true] {
            let icons: [(name: String, color: RGB)] = [
                (name: "accent", color: try RowSurfaceTests.accent(dark: dark)),
                (name: "streak", color: try RowSurfaceTests.paint(Theme.streakColor(dark: dark), dark: dark).rgb),
                (name: "award", color: try RowSurfaceTests.paint(Theme.awardColor(dark: dark), dark: dark).rgb),
            ]
            for page in RowSurfaceTests.pages(dark: dark) {
                let row: RGB = RowSurfaceTests.draw(Theme.sectionSurface(dark: dark), over: page)
                for icon in icons {
                    let ratio: Double = RowSurfaceTests.contrast(icon.color, row)
                    XCTAssertGreaterThanOrEqual(ratio, RowSurfaceTests.iconContrast,
                                                "\(dark ? "dark" : "light") \(icon.name) on \(row) is \(ratio):1")
                }
            }
        }
    }

    /// The checkmark of a completed level, the dot of a played one and the ring of the current one.
    @MainActor
    func testAccentReadsOnLevelTiles() throws {
        for dark in [false, true] {
            let accent: RGB = try RowSurfaceTests.accent(dark: dark)
            for page in RowSurfaceTests.pages(dark: dark) {
                for completed in [false, true] {
                    let tile: RGB = try RowSurfaceTests.tile(completed: completed, dark: dark, over: page)
                    let ratio: Double = RowSurfaceTests.contrast(accent, tile)
                    XCTAssertGreaterThanOrEqual(ratio, RowSurfaceTests.iconContrast,
                                                "\(dark ? "dark" : "light") completed \(completed): \(ratio):1")
                }
            }
        }
    }

    // MARK: - Row sizes

    /// Height of a row in the 17e list (326 pt between the insets) at the default text size.
    @MainActor
    private static func height<Row: View>(_ row: Row) -> CGFloat {
        let host = UIHostingController(rootView: row.environment(\.dynamicTypeSize, DynamicTypeSize.large))
        return host.sizeThatFits(in: CGSize(width: 326, height: 1000)).height
    }

    /// The rows keep the heights they had as separate list rows (CI screenshots: 记录 52 pt, 教学 74 pt).
    @MainActor
    func testRowHeightsHold() throws {
        let request: GenerationRequest = GenerationRequest(mode: GameMode.classic,
                                                           difficulty: Difficulty.preset(Preset.easy),
                                                           source: SeedSource.level(3))
        for outcome in [HistoryOutcome.completed, HistoryOutcome.skipped, HistoryOutcome.abandoned] {
            let record: HistoryRecord = HistoryRecord(outcome: outcome, request: request,
                                                      baseSeedHex: "0000000000000001", startedAt: nil, endedAt: 100,
                                                      seconds: 754, mistakes: 3, hints: 2, assisted: true,
                                                      errorHints: true, newBest: true, streak: nil)
            XCTAssertEqual(RowSurfaceTests.height(HistoryRow(record: record, index: 0)), 52.3, accuracy: 1,
                           outcome.rawValue)
        }
        let lesson: LearnListRow = try XCTUnwrap(LearnListView.sections().first?.rows.first)
        XCTAssertEqual(RowSurfaceTests.height(LearnLessonRow(row: lesson, action: {})), 74, accuracy: 0.5)
    }

    /// Size of a view that is offered `width` points, at a text size.
    @MainActor
    private static func size<Content: View>(_ view: Content, text: DynamicTypeSize, width: CGFloat) -> CGSize {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, text))
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    /// Polish P10 (A14): at every accessibility text size the rows of 记录, 教学 and 无限 and the level header stack:
    /// they are at least two lines of body text high and no wider than the 17e gives them. One size below they keep
    /// their one-line height.
    @MainActor
    func testRowsStackAtAccessibilitySizes() throws {
        let request: GenerationRequest = GenerationRequest(mode: GameMode.minefield,
                                                           difficulty: Difficulty.preset(Preset.medium),
                                                           source: SeedSource.level(288))
        let record: HistoryRecord = HistoryRecord(outcome: HistoryOutcome.completed, request: request,
                                                  baseSeedHex: "0000000000000001", startedAt: nil, endedAt: 100,
                                                  seconds: 3_754, mistakes: 12, hints: 10, assisted: true,
                                                  errorHints: true, newBest: true, streak: nil)
        let history = HistoryRow(record: record, index: 0)
        let lesson: LearnListRow = try XCTUnwrap(LearnListView.sections().first?.rows.first)
        let learn = LearnLessonRow(row: lesson, action: {})
        let stats: InfiniteStats = InfiniteStats(completed: 888, currentStreak: 88, bestStreak: 88)
        let infinite = InfiniteRowContent(name: S.presetName(Preset.expert), stats: stats, widest: stats,
                                          trailing: InfiniteRowContent.Trailing.play, height: 78, large: false)
        let header = LevelsHeader(done: 288, total: 300, fastest: 3_605, sum: 36_754)
        XCTAssertEqual(RowSurfaceTests.size(infinite, text: DynamicTypeSize.xxxLarge, width: 350).height, 78,
                       accuracy: 0.5)
        XCTAssertEqual(RowSurfaceTests.size(header, text: DynamicTypeSize.xxxLarge, width: 358).height, 72,
                       accuracy: 0.5)
        XCTAssertLessThan(RowSurfaceTests.size(history, text: DynamicTypeSize.xxxLarge, width: 326).height, 64)

        let sizes: [DynamicTypeSize] = DynamicTypeSize.allCases.filter { (size: DynamicTypeSize) -> Bool in
            size.isAccessibilitySize
        }
        XCTAssertEqual(sizes.count, 5)
        for text in sizes {
            let line: CGFloat = RowSurfaceTests.size(Text(verbatim: "8").font(Font.body), text: text, width: 326).height
            XCTAssertGreaterThan(line, 30)
            let rows: [(name: String, size: CGSize, width: CGFloat)] = [
                (name: "history", size: RowSurfaceTests.size(history, text: text, width: 326), width: 326),
                (name: "learn", size: RowSurfaceTests.size(learn, text: text, width: 326), width: 326),
                (name: "infinite", size: RowSurfaceTests.size(infinite, text: text, width: 350), width: 350),
                (name: "levels header", size: RowSurfaceTests.size(header, text: text, width: 358), width: 358),
            ]
            for row in rows {
                let what: String = row.name + " at \(text): \(row.size)"
                XCTAssertGreaterThan(row.size.height, 2 * line * 0.95, "not stacked: " + what)
                XCTAssertLessThanOrEqual(row.size.width, row.width + 0.5, "wider than the row: " + what)
            }
        }
    }

    /// Side insets as the system's: 16 pt on the 17e and the 17, 20 pt on the Pro Max and the iPad.
    func testRowSideInsets() {
        XCTAssertEqual(SectionRowMetrics.sideInset(width: 390), 16)
        XCTAssertEqual(SectionRowMetrics.sideInset(width: 402), 16)
        XCTAssertEqual(SectionRowMetrics.sideInset(width: 440), 20)
        XCTAssertEqual(SectionRowMetrics.sideInset(width: 1032), 20)
    }
}
