import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P10 (A12, A14): the sizes of a lesson card (`LessonMetrics`) and where `LessonPage` puts its parts. iPhone
/// keeps its sizes, on iPad figure and texts share a column of at most 720 pt, and ◀ ▶ stand at one height on every
/// card. The page is laid out in a window of its own (a scroll view is not drawn by `ImageRenderer`).
final class LessonMetricsTests: XCTestCase {

    /// The lesson page below an inline navigation bar on the CI devices, in points, and other sizes it can have.
    private static let phone17e = CGSize(width: 390, height: 709)
    private static let phone17 = CGSize(width: 402, height: 724)
    private static let proMax = CGSize(width: 440, height: 806)
    private static let phoneSE = CGSize(width: 375, height: 593)
    private static let slideOver = CGSize(width: 320, height: 558)
    private static let padPortrait = CGSize(width: 1032, height: 1270)
    private static let padLandscape = CGSize(width: 1376, height: 926)
    private static let padSheet = CGSize(width: 580, height: 586)
    private static let pad11Portrait = CGSize(width: 834, height: 1104)
    private static let pad11Landscape = CGSize(width: 1194, height: 728)
    private static let padMiniPortrait = CGSize(width: 744, height: 1027)
    private static let padMiniLandscape = CGSize(width: 1133, height: 638)
    private static let pads: [CGSize] = [padPortrait, padLandscape, padSheet, pad11Portrait, pad11Landscape,
                                         padMiniPortrait, padMiniLandscape]

    // MARK: - iPhone

    /// Figure and column as the formulas before P10 gave them, in Chinese and in the other languages; ◀ ▶ at the
    /// bottom of the page.
    func testPhoneSizesAreAsBefore() {
        let phones: [(size: CGSize, chinese: CGFloat, other: CGFloat, column: CGFloat)] = [
            (size: LessonMetricsTests.phone17e, chinese: 355.5, other: 355.5, column: 358),
            (size: LessonMetricsTests.phone17, chinese: 369, other: 369, column: 370),
            (size: LessonMetricsTests.proMax, chinese: 405, other: 405, column: 408),
            (size: LessonMetricsTests.phoneSE, chinese: 315, other: 297, column: 343),
            (size: LessonMetricsTests.slideOver, chinese: 283.5, other: 261, column: 288),
        ]
        for phone in phones {
            for chinese in [true, false] {
                let what: String = "\(phone.size), Chinese \(chinese)"
                let m = LessonMetrics(size: phone.size, chinese: chinese)
                XCTAssertFalse(m.isRegular, what)
                XCTAssertFalse(m.isWide, what)
                XCTAssertEqual(m.figureSide, chinese ? phone.chinese : phone.other, what)
                XCTAssertEqual(m.columnWidth, phone.column, what)
                XCTAssertEqual(m.margin, 0, what)
                XCTAssertEqual(m.figureTop, 12, what)
                XCTAssertEqual(m.stepperTop, phone.size.height - 12 - 56, what)
            }
        }
    }

    /// Larger text changes no number on iPhone: the card scrolls instead.
    func testTextSizeDoesNotChangeAPhone() {
        for size in [LessonMetricsTests.phone17e, LessonMetricsTests.phoneSE] {
            let normal = LessonMetrics(size: size, chinese: true)
            let large = LessonMetrics(size: size, chinese: true, textRoom: 3 * LessonMetrics.textRoom)
            XCTAssertEqual(large.figureSide, normal.figureSide)
            XCTAssertEqual(large.columnWidth, normal.columnWidth)
            XCTAssertEqual(large.figureTop, normal.figureTop)
            XCTAssertEqual(large.stepperTop, normal.stepperTop)
        }
    }

    // MARK: - iPad

    /// The 13-inch iPad: a 720 pt figure in both orientations (it was 517.5), and in portrait a column as wide.
    func testPadSizes() {
        let portrait = LessonMetrics(size: LessonMetricsTests.padPortrait, chinese: true)
        XCTAssertTrue(portrait.isRegular)
        XCTAssertFalse(portrait.isWide)
        XCTAssertEqual(portrait.figureSide, 720)
        XCTAssertEqual(portrait.columnWidth, 720)
        XCTAssertEqual(portrait.figureTop, 150)
        XCTAssertEqual(portrait.stepperTop, 1064)

        let landscape = LessonMetrics(size: LessonMetricsTests.padLandscape, chinese: true)
        XCTAssertTrue(landscape.isRegular)
        XCTAssertTrue(landscape.isWide)
        XCTAssertEqual(landscape.figureSide, 720)
        XCTAssertEqual(landscape.columnWidth, 440)
        XCTAssertEqual(landscape.figureTop, 103)
        // ◀ ▶ end where the figure ends.
        XCTAssertEqual(landscape.stepperTop, 103 + 720 - 56)
    }

    /// The lesson sheet of 讲解 follows the same rules: its height decides, so the figure keeps its size, and the text
    /// gets the iPad's fonts.
    func testLessonSheetOnPad() {
        let sheet = LessonMetrics(size: LessonMetricsTests.padSheet, chinese: true)
        XCTAssertTrue(sheet.isRegular)
        XCTAssertFalse(sheet.isWide)
        XCTAssertEqual(sheet.figureSide, 310.5)
        XCTAssertEqual(sheet.columnWidth, 548)
        XCTAssertEqual(sheet.stepperTop, 586 - 12 - 56, accuracy: 1)
    }

    /// On every iPad the figure is at most 720 pt and not smaller than before, the block is centred, and the texts have
    /// their room between the figure and ◀ ▶.
    func testPadBlockIsCentredAndLeavesRoomForTheTexts() {
        for size in LessonMetricsTests.pads {
            for chinese in [true, false] {
                let what: String = "\(size), Chinese \(chinese)"
                let m = LessonMetrics(size: size, chinese: chinese)
                XCTAssertTrue(m.isRegular, what)
                XCTAssertLessThanOrEqual(m.figureSide, 720, what)
                XCTAssertLessThanOrEqual(m.columnWidth, 720, what)
                let before: CGFloat = size == LessonMetricsTests.padSheet ? (chinese ? 310.5 : 288) : 517.5
                XCTAssertGreaterThanOrEqual(m.figureSide, before, what)

                let above: CGFloat = m.figureTop
                let below: CGFloat = size.height - m.stepperTop - LessonMetrics.stepperHeight
                XCTAssertEqual(above, below, accuracy: 1, "not centred: " + what)
                XCTAssertGreaterThanOrEqual(above, 12, what)
                if m.isWide {
                    let width: CGFloat = m.figureSide + LessonMetrics.columnGap + m.columnWidth
                    XCTAssertLessThanOrEqual(width, size.width - 48 + 0.001, what)
                } else {
                    XCTAssertLessThanOrEqual(m.figureSide, m.columnWidth, what)
                    XCTAssertLessThanOrEqual(m.columnWidth, size.width - 32, what)
                    let room: CGFloat = m.stepperTop - m.figureTop - m.figureSide - 2 * LessonMetrics.rowSpacing
                    XCTAssertGreaterThanOrEqual(room, LessonMetrics.textRoom + (chinese ? 0 : 22) - 0.5, what)
                }
            }
        }
        XCTAssertEqual(LessonMetrics.textRoom, 170)
    }

    /// Larger text needs more room below the figure: the block grows until it fills the page; the figure stays.
    func testLargerTextTakesTheMarginsOfAPad() {
        let size: CGSize = LessonMetricsTests.padPortrait
        var last = LessonMetrics(size: size, chinese: true)
        for factor in [1.5, 2, 2.5, 3] {
            let m = LessonMetrics(size: size, chinese: true, textRoom: CGFloat(factor) * LessonMetrics.textRoom)
            XCTAssertEqual(m.figureSide, 720)
            XCTAssertLessThan(m.figureTop, last.figureTop)
            XCTAssertGreaterThan(m.stepperTop, last.stepperTop)
            last = m
        }
        let full = LessonMetrics(size: size, chinese: true, textRoom: 10 * LessonMetrics.textRoom)
        XCTAssertEqual(full.figureTop, 12)
        XCTAssertEqual(full.stepperTop, size.height - 12 - 56)
    }

    // MARK: - Combination chips

    /// Four per row at the default text size, as before; fewer when larger digits need the width, never none.
    func testChipsPerRow() {
        let pairs: [UInt16] = [0b1_0000_0001, 0b0_1000_0010]
        let fives: [UInt16] = [0b0_0001_1111]
        for width in [CGFloat(288), 358, 440, 548, 720] {
            XCTAssertEqual(LessonMetrics.chipsPerRow(pairs, width: width, digit: LessonMetrics.chipDigit), 4)
        }
        XCTAssertEqual(LessonMetrics.chipsPerRow(fives, width: 358, digit: LessonMetrics.chipDigit), 4)
        XCTAssertEqual(LessonMetrics.chipsPerRow(fives, width: 358, digit: 22), 2)
        XCTAssertEqual(LessonMetrics.chipsPerRow(fives, width: 120, digit: 30), 1)
        XCTAssertEqual(LessonMetrics.chipsPerRow([], width: 358, digit: 9), 4)
    }

    // MARK: - The page

    /// The page's own coordinates: they do not depend on the size and place the window really gets.
    private static let pageSpace: String = "page"

    /// The frames the parts of a page got, in `pageSpace`.
    @MainActor
    private final class Frames {
        var figure: CGRect = CGRect.null
        var stepper: CGRect = CGRect.null

        func record(figure frame: CGRect) {
            figure = frame
        }

        func record(stepper frame: CGRect) {
            stepper = frame
        }
    }

    private enum LayoutFailure: Error {
        case noWindowScene
    }

    /// Lays out a page with `lines` lines of text and stand-ins for the figure and ◀ ▶.
    @MainActor
    private static func layOut(_ size: CGSize, lines: Int, scrolls: Bool) throws -> Frames {
        let metrics = LessonMetrics(size: size, chinese: true)
        let frames = Frames()
        let page = LessonPage(metrics: metrics, card: 0, scrolls: scrolls) {
            Color.clear
                .frame(width: metrics.figureSide, height: metrics.figureSide)
                .background {
                    GeometryReader { (geo: GeometryProxy) in
                        let _ = frames.record(figure: geo.frame(in: .named(pageSpace)))
                        Color.clear
                    }
                }
        } texts: {
            ForEach(0..<lines, id: \.self) { (line: Int) in
                Text(verbatim: "Line " + String(line))
            }
        } stepper: {
            Color.clear
                .frame(height: LessonMetrics.stepperHeight)
                .background {
                    GeometryReader { (geo: GeometryProxy) in
                        let _ = frames.record(stepper: geo.frame(in: .named(pageSpace)))
                        Color.clear
                    }
                }
        }
        let host = UIHostingController(rootView: page
            .frame(width: size.width, height: size.height, alignment: Alignment.top)
            .coordinateSpace(.named(pageSpace))
            .environment(\.dynamicTypeSize, DynamicTypeSize.large))
        // The page fills the window: no status bar, no home indicator.
        host.safeAreaRegions = []
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw LayoutFailure.noWindowScene
        }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: CGPoint.zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        window.isHidden = true
        window.rootViewController = nil
        return frames
    }

    /// Short and long texts: ◀ ▶ do not move, and stand where the metrics say. On iPhone the long text is as long as
    /// the card has room for; the scrolling pages get far more than fits.
    @MainActor
    func testTheStepperStaysPutForShortAndLongText() throws {
        let pages: [(size: CGSize, scrolls: Bool, long: Int)] = [
            (size: LessonMetricsTests.phone17e, scrolls: false, long: 5),
            (size: LessonMetricsTests.phone17e, scrolls: true, long: 60),
            (size: LessonMetricsTests.padPortrait, scrolls: true, long: 60),
            (size: LessonMetricsTests.padLandscape, scrolls: true, long: 60),
            (size: LessonMetricsTests.padSheet, scrolls: true, long: 60),
        ]
        for page in pages {
            let metrics = LessonMetrics(size: page.size, chinese: true)
            for lines in [1, page.long] {
                let what: String = "\(page.size), scrolls \(page.scrolls), \(lines) lines"
                let frames: Frames = try LessonMetricsTests.layOut(page.size, lines: lines, scrolls: page.scrolls)
                XCTAssertEqual(frames.stepper.minY, metrics.stepperTop, accuracy: 0.5, "◀ ▶ moved: " + what)
                XCTAssertEqual(frames.stepper.height, LessonMetrics.stepperHeight, accuracy: 0.5, what)
                XCTAssertEqual(frames.stepper.width, metrics.columnWidth, accuracy: 0.5, what)
                XCTAssertEqual(frames.figure.minY, metrics.figureTop, accuracy: 0.5, "the figure moved: " + what)
                XCTAssertEqual(frames.figure.width, metrics.figureSide, accuracy: 0.5, what)
                if !metrics.isWide {
                    XCTAssertEqual(frames.figure.midX, page.size.width / 2, accuracy: 0.5, what)
                    XCTAssertEqual(frames.stepper.midX, page.size.width / 2, accuracy: 0.5, what)
                }
            }
        }
    }
}
