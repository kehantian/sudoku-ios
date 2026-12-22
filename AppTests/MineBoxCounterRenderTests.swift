import XCTest
import SwiftUI
import UIKit
import SudokuCore
@testable import Sudoku

/// Polish P2 (A4): the outer line of the minefield box dial (`MineBoxCounter.drawAll`) is whole on all four sides.
/// It was stroked on the canvas edge, so half of it was clipped and, where the grid is not a whole number of pixels
/// wide (iPad landscape), the right and bottom sides were missing. The dial's grid canvas is rendered with
/// `ImageRenderer` at the dial sizes of the iPhone 17e and of the iPad in landscape (the glass around it cannot be
/// rendered off screen and is not part of the check), with an opaque frame colour and no grid lines or beads, and
/// the line's coverage is measured through the middle of each side.
final class MineBoxCounterRenderTests: XCTestCase {

    /// Game-screen sizes as in `MineLayoutMetricsTests.ciSizes`, with the display scale.
    private static let phone17e: (size: CGSize, scale: CGFloat) = (CGSize(width: 390, height: 709), 3)
    private static let padLandscape: (size: CGSize, scale: CGFloat) = (CGSize(width: 1376, height: 938), 2)

    /// Side of the dial in the minefield layout of `size`, and its arrangement.
    private static func dial(_ size: CGSize) -> (side: CGFloat, arrangement: MineToolArrangement) {
        let m: GameMetrics = GameMetrics(size: size, rails: MineRailMetrics.thickness(for: size))
        let arrangement: MineToolArrangement = MineToolArrangement.make(m)
        let side: CGFloat = MineToolArrangement.dialSide(arrangement, width: m.controlsWidth,
                                                         height: MineToolArrangement.height(m),
                                                         keyHeight: m.padButtonHeight, spacing: m.padSpacing)
        return (side, arrangement)
    }

    private struct Alpha {
        let width: Int
        let height: Int
        let values: [UInt8]

        func at(_ x: Int, _ y: Int) -> Double {
            guard x >= 0, y >= 0, x < width, y < height else { return 0 }
            return Double(values[y * width + x]) / 255
        }
    }

    /// The alpha channel of the dial's grid canvas (frame line only) for a dial `side` wide, at `scale`.
    @MainActor
    private static func render(side: CGFloat, scale: CGFloat) -> Alpha? {
        let inner: CGFloat = MineBoxCounter.gridSide(side)
        let box: CGFloat = inner / 3
        let view = Canvas { (context: inout GraphicsContext, _: CGSize) in
            MineBoxCounter.drawAll([], in: &context, box: box, errors: false, ink: Color.black, lines: Color.clear,
                                   frame: Color.black)
        }
        .frame(width: inner, height: inner)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = false
        guard let image = renderer.uiImage?.cgImage else { return nil }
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
        guard drawn else { return nil }
        var values: [UInt8] = [UInt8](repeating: 0, count: width * height)
        for k in 0..<(width * height) {
            values[k] = bytes[k * 4 + 3]
        }
        return Alpha(width: width, height: height, values: values)
    }

    /// Line coverage in pixels through the middle of each side, over the outermost `band` pixels: top, bottom, left,
    /// right. A whole 1-pt line is `scale` pixels.
    private static func coverage(_ alpha: Alpha, band: Int) -> [Double] {
        let midX: Int = alpha.width / 2
        let midY: Int = alpha.height / 2
        var top: Double = 0
        var bottom: Double = 0
        var left: Double = 0
        var right: Double = 0
        for k in 0..<band {
            top += alpha.at(midX, k)
            bottom += alpha.at(midX, alpha.height - 1 - k)
            left += alpha.at(k, midY)
            right += alpha.at(alpha.width - 1 - k, midY)
        }
        return [top, bottom, left, right]
    }

    @MainActor
    private func checkEdges(side: CGFloat, scale: CGFloat, _ tag: String) {
        XCTAssertGreaterThanOrEqual(side, 44, tag)
        guard let alpha = MineBoxCounterRenderTests.render(side: side, scale: scale) else {
            XCTFail(tag + ": no image")
            return
        }
        let inner: CGFloat = MineBoxCounter.gridSide(side)
        // The image is the canvas, to the pixel (the renderer may round a fractional size either way).
        XCTAssertEqual(CGFloat(alpha.width), inner * scale, accuracy: 1.01, tag)
        XCTAssertEqual(CGFloat(alpha.height), inner * scale, accuracy: 1.01, tag)
        // 2 pt and a pixel: the line and the rounding of the image size, far from the inner grid lines.
        let band: Int = Int((2 * scale).rounded(.up)) + 1
        let sides: [Double] = MineBoxCounterRenderTests.coverage(alpha, band: band)
        let names: [String] = ["top", "bottom", "left", "right"]
        let whole: Double = Double(MineBoxCounter.frameLineWidth * scale)
        for (k, value) in sides.enumerated() {
            // The whole line, less at most the pixel the image size may be rounded by. The old stroke on the canvas
            // edge reached half of it (`whole / 2`) at best.
            XCTAssertGreaterThanOrEqual(value, whole - 0.75, "\(tag): \(names[k]) edge \(value) of \(whole) px")
            XCTAssertLessThanOrEqual(value, whole + 0.25, "\(tag): \(names[k]) edge \(value) of \(whole) px")
        }
        let most: Double = sides.max() ?? 0
        let least: Double = sides.min() ?? 0
        XCTAssertLessThanOrEqual(most - least, 0.75, "\(tag): the four edges differ: \(sides)")
        // Nothing but the line: the centre of the canvas is empty.
        XCTAssertEqual(alpha.at(alpha.width / 2, alpha.height / 2), 0, accuracy: 0.01, tag)
    }

    @MainActor
    func testAllFourEdgesOnIPhone17e() {
        let device = MineBoxCounterRenderTests.phone17e
        let dial = MineBoxCounterRenderTests.dial(device.size)
        XCTAssertEqual(dial.arrangement, MineToolArrangement.grid)
        checkEdges(side: dial.side, scale: device.scale, "iPhone 17e")
    }

    @MainActor
    func testAllFourEdgesOnIPadLandscape() {
        let device = MineBoxCounterRenderTests.padLandscape
        let dial = MineBoxCounterRenderTests.dial(device.size)
        XCTAssertEqual(dial.arrangement, MineToolArrangement.column)
        checkEdges(side: dial.side, scale: device.scale, "iPad landscape")
    }

    /// Grids that are not a whole number of pixels wide (the case that lost the right and bottom sides).
    @MainActor
    func testAllFourEdgesAtFractionalSizes() {
        for side in [88.3, 121.7, 164.25] as [CGFloat] {
            for scale in [2, 3] as [CGFloat] {
                checkEdges(side: side, scale: scale, "side \(side) @\(scale)x")
            }
        }
    }

    /// The outer line lies half its width inside the grid on every side, at any size.
    func testGridGeometry() {
        for side in [44, 88.3, 180, 240] as [CGFloat] {
            let inset: CGFloat = MineBoxCounter.gridInset(side)
            XCTAssertEqual(inset, max(6, side * 0.07), accuracy: 0.0001)
            XCTAssertEqual(MineBoxCounter.gridSide(side) + 2 * inset, side, accuracy: 0.0001)
        }
        XCTAssertEqual(MineBoxCounter.frameLineWidth, 1)
    }
}
