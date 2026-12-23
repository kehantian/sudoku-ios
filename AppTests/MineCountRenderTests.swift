import XCTest
import SwiftUI
import UIKit
@testable import Sudoku

/// Polish P8 (B6): the bead rails and the box dial, rendered off screen. At rest they are, to the pixel, what they were
/// before their beads could move (`OldMineCounts`, a copy of that drawing). On the way from one count to the next only
/// the bead that changes is different.
final class MineCountRenderTests: XCTestCase {

    // MARK: - Rendering

    private static let scale: CGFloat = 3

    /// RGBA pixels of a rendered canvas.
    private struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        /// Every pixel, in points, that differs from `other` in any channel.
        func changes(from other: Pixels) -> [CGPoint] {
            guard width == other.width, height == other.height else { return [CGPoint(x: -1, y: -1)] }
            if bytes == other.bytes { return [] }
            var result: [CGPoint] = []
            for offset in stride(from: 0, to: bytes.count, by: 4) {
                if bytes[offset..<(offset + 4)] != other.bytes[offset..<(offset + 4)] {
                    let pixel: Int = offset / 4
                    result.append(CGPoint(x: (CGFloat(pixel % width) + 0.5) / MineCountRenderTests.scale,
                                          y: (CGFloat(pixel / width) + 0.5) / MineCountRenderTests.scale))
                }
            }
            return result
        }

        /// The sum of the alpha channel: how much is drawn.
        var ink: Int {
            var total: Int = 0
            for offset in stride(from: 3, to: bytes.count, by: 4) {
                total += Int(bytes[offset])
            }
            return total
        }
    }

    @MainActor
    private static func render(_ size: CGSize, _ draw: @escaping (inout GraphicsContext) -> Void) throws -> Pixels {
        let view = Canvas { (context: inout GraphicsContext, _: CGSize) in
            draw(&context)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, ColorScheme.light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = false
        let image: CGImage = try XCTUnwrap(renderer.uiImage?.cgImage)
        let space: CGColorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes: [UInt8] = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        XCTAssertTrue(drawn)
        return Pixels(width: image.width, height: image.height, bytes: bytes)
    }

    private static let ink: Color = MineGlyph.ink(dark: false)

    private static func counts(_ marked: [Int], n: Int = 2) -> [MineUnitCount] {
        return marked.map { (m: Int) -> MineUnitCount in MineUnitCount(marked: m, n: n) }
    }

    /// `levels` part of the way from one state to another, as SwiftUI computes it.
    private static func between(_ from: LevelVector, _ to: LevelVector, _ progress: Double) -> LevelVector {
        var step: LevelVector = to - from
        step.scale(by: progress)
        return from + step
    }

    /// Cell side and rail thickness of an iPhone 17e and of an iPad.
    private static let railSizes: [(cell: CGFloat, thickness: CGFloat)] = [(39, 14), (92.5, 20)]

    @MainActor
    private static func rail(_ counts: [MineUnitCount], cell: CGFloat, thickness: CGFloat, vertical: Bool,
                             errors: Bool = false, levels: LevelVector? = nil) throws -> Pixels {
        let size: CGSize = vertical ? CGSize(width: thickness, height: cell * 9)
            : CGSize(width: cell * 9, height: thickness)
        return try render(size) { (context: inout GraphicsContext) in
            MineRail.drawAll(counts, in: &context, cell: cell, thickness: thickness, vertical: vertical,
                             errors: errors, ink: ink, levels: levels)
        }
    }

    @MainActor
    private static func dial(_ counts: [MineUnitCount], box: CGFloat, errors: Bool = false,
                             levels: LevelVector? = nil) throws -> Pixels {
        return try render(CGSize(width: box * 3, height: box * 3)) { (context: inout GraphicsContext) in
            MineBoxCounter.drawAll(counts, in: &context, box: box, errors: errors, ink: ink,
                                   lines: Color.gray, frame: Color.black, levels: levels)
        }
    }

    // MARK: - At rest

    /// Empty, partly filled, full and over, in both error modes and with the emphasis of 讲解, at both sizes.
    @MainActor
    func testRestingRailsAreTheOldDrawing() throws {
        let flags: [Bool] = [true, false, true, false, false, true, true, false, false]
        for n in [1, 2, 3] {
            let counts: [MineUnitCount] = MineCountRenderTests.counts([0, 1, 2, 3, 4, 5, 0, n + 1, n], n: n)
            for size in MineCountRenderTests.railSizes {
                for vertical in [true, false] {
                    for errors in [true, false] {
                        for emphasized in [nil, flags] as [[Bool]?] {
                            let area: CGSize = vertical ? CGSize(width: size.thickness, height: size.cell * 9)
                                : CGSize(width: size.cell * 9, height: size.thickness)
                            let old: Pixels = try MineCountRenderTests.render(area) {
                                (context: inout GraphicsContext) in
                                OldMineCounts.drawRail(counts, in: &context, cell: size.cell,
                                                       thickness: size.thickness, vertical: vertical, errors: errors,
                                                       ink: MineCountRenderTests.ink, emphasized: emphasized)
                            }
                            let new: Pixels = try MineCountRenderTests.rail(
                                counts, cell: size.cell, thickness: size.thickness, vertical: vertical,
                                errors: errors, levels: MineUnitLevels.resting(counts, emphasized: emphasized))
                            XCTAssertGreaterThan(new.ink, 0)
                            XCTAssertEqual(new.changes(from: old).count, 0,
                                           "n \(n), \(size), vertical \(vertical), errors \(errors), 讲解 \(emphasized != nil)")
                        }
                    }
                }
            }
        }
    }

    /// Boxes narrower than 32 pt put the 「+k」 below the beads.
    @MainActor
    func testRestingDialIsTheOldDrawing() throws {
        for n in [1, 2, 3] {
            let counts: [MineUnitCount] = MineCountRenderTests.counts([0, 1, 2, 3, 4, 5, 0, n + 1, n], n: n)
            for box in [26, 41.5, 60] as [CGFloat] {
                for errors in [true, false] {
                    let old: Pixels = try MineCountRenderTests.render(CGSize(width: box * 3, height: box * 3)) {
                        (context: inout GraphicsContext) in
                        OldMineCounts.drawDial(counts, in: &context, box: box, errors: errors,
                                               ink: MineCountRenderTests.ink, lines: Color.gray, frame: Color.black)
                    }
                    let new: Pixels = try MineCountRenderTests.dial(counts, box: box, errors: errors)
                    XCTAssertGreaterThan(new.ink, 0)
                    XCTAssertEqual(new.changes(from: old).count, 0, "n \(n), box \(box), errors \(errors)")
                }
            }
        }
    }

    // MARK: - On the way

    /// The fourth row gets its second mine: half way there, everything outside that one bead is as it was, to the pixel.
    @MainActor
    func testOnlyTheChangedBeadOfARailMoves() throws {
        let before: [MineUnitCount] = MineCountRenderTests.counts([2, 0, 1, 1, 2, 0, 1, 2, 0])
        let after: [MineUnitCount] = MineCountRenderTests.counts([2, 0, 1, 2, 2, 0, 1, 2, 0])
        for size in MineCountRenderTests.railSizes {
            let old: Pixels = try MineCountRenderTests.rail(before, cell: size.cell, thickness: size.thickness,
                                                            vertical: true)
            let new: Pixels = try MineCountRenderTests.rail(after, cell: size.cell, thickness: size.thickness,
                                                            vertical: true)
            let bead: CGFloat = MineRailMetrics.beadDiameter(thickness: size.thickness, length: size.cell, n: 2)
            // Two beads and the gap of a third of a bead, centred in the segment: the second one is the lower one.
            let centre: CGFloat = 3 * size.cell + size.cell / 2 + bead * 2 / 3
            var last: Int = 0
            for progress in [0.25, 0.5, 0.75] as [Double] {
                let levels: LevelVector = MineCountRenderTests.between(MineUnitLevels.resting(before),
                                                                       MineUnitLevels.resting(after), progress)
                let mid: Pixels = try MineCountRenderTests.rail(after, cell: size.cell, thickness: size.thickness,
                                                                vertical: true, levels: levels)
                let moved: [CGPoint] = mid.changes(from: old)
                XCTAssertFalse(moved.isEmpty, "nothing has begun to fill at \(progress)")
                for point in moved {
                    XCTAssertLessThanOrEqual(abs(point.y - centre), bead / 2 + 0.5, "\(point) at \(progress)")
                }
                XCTAssertFalse(mid.changes(from: new).isEmpty, "it is full already at \(progress)")
                XCTAssertGreaterThan(moved.count, last, "the bead does not grow")
                last = moved.count
            }
        }
    }

    /// The dial fills the same way: only the third box changes.
    @MainActor
    func testOnlyTheChangedBeadOfTheDialMoves() throws {
        let before: [MineUnitCount] = MineCountRenderTests.counts([2, 0, 1, 1, 2, 0, 1, 2, 0])
        let after: [MineUnitCount] = MineCountRenderTests.counts([2, 0, 2, 1, 2, 0, 1, 2, 0])
        let box: CGFloat = 41.5
        let levels: LevelVector = MineCountRenderTests.between(MineUnitLevels.resting(before),
                                                               MineUnitLevels.resting(after), 0.5)
        let old: Pixels = try MineCountRenderTests.dial(before, box: box)
        let mid: Pixels = try MineCountRenderTests.dial(after, box: box, levels: levels)
        let moved: [CGPoint] = mid.changes(from: old)
        XCTAssertFalse(moved.isEmpty)
        for point in moved {
            XCTAssertTrue(point.x > box * 2.5 && point.x < box * 3 && point.y < box, "\(point)")
        }
    }

    /// One mark too many: the label comes in and the beads of that row make room, no other row changes. Going back, the
    /// label is still there half way.
    @MainActor
    func testOnlyTheRowThatIsOverMakesRoom() throws {
        let full: [MineUnitCount] = MineCountRenderTests.counts([2, 0, 1, 2, 2, 0, 1, 2, 0])
        let over: [MineUnitCount] = MineCountRenderTests.counts([2, 0, 1, 3, 2, 0, 1, 2, 0])
        let size = MineCountRenderTests.railSizes[0]
        let half: LevelVector = MineCountRenderTests.between(MineUnitLevels.resting(full),
                                                             MineUnitLevels.resting(over), 0.5)
        for errors in [true, false] {
            let old: Pixels = try MineCountRenderTests.rail(full, cell: size.cell, thickness: size.thickness,
                                                            vertical: true, errors: errors)
            let coming: Pixels = try MineCountRenderTests.rail(over, cell: size.cell, thickness: size.thickness,
                                                               vertical: true, errors: errors, levels: half)
            let leaving: Pixels = try MineCountRenderTests.rail(full, cell: size.cell, thickness: size.thickness,
                                                                vertical: true, errors: errors, levels: half)
            XCTAssertEqual(leaving.changes(from: coming).count, 0, "the same picture in both directions")
            let moved: [CGPoint] = coming.changes(from: old)
            XCTAssertFalse(moved.isEmpty)
            for point in moved {
                XCTAssertTrue(point.y > size.cell * 3 && point.y < size.cell * 4, "\(point)")
            }
        }
    }

    /// 讲解: a row that is no premise of the next card fades in place, and the others stay.
    @MainActor
    func testEmphasisFadesInPlace() throws {
        let counts: [MineUnitCount] = MineCountRenderTests.counts([1, 1, 1, 1, 1, 1, 1, 1, 1])
        var flags: [Bool] = [Bool](repeating: true, count: 9)
        flags[4] = false
        let size = MineCountRenderTests.railSizes[0]
        let all: LevelVector = MineUnitLevels.resting(counts)
        let dimmed: LevelVector = MineUnitLevels.resting(counts, emphasized: flags)
        func drawn(_ progress: Double) throws -> Pixels {
            return try MineCountRenderTests.rail(counts, cell: size.cell, thickness: size.thickness, vertical: true,
                                                 levels: MineCountRenderTests.between(all, dimmed, progress))
        }
        let start: Pixels = try drawn(0)
        let mid: Pixels = try drawn(0.5)
        let end: Pixels = try drawn(1)
        XCTAssertGreaterThan(start.ink, mid.ink)
        XCTAssertGreaterThan(mid.ink, end.ink)
        for point in mid.changes(from: start) + end.changes(from: start) {
            XCTAssertTrue(point.y > size.cell * 4 && point.y < size.cell * 5, "\(point)")
        }
    }
}

/// The drawing of the rails and the dial before polish P8, copied from `cfa8efd` (`MineRail.drawAll`,
/// `MineBoxCounter.drawAll`, `MineCountDrawing.draw`): what a count looks like at rest.
private enum OldMineCounts {
    static func drawRail(_ list: [MineUnitCount], in context: inout GraphicsContext, cell: CGFloat,
                         thickness: CGFloat, vertical: Bool, errors: Bool, ink: Color, emphasized: [Bool]?) {
        for u in 0..<min(9, list.count) {
            let count: MineUnitCount = list[u]
            let preferred = MineRailMetrics.beadDiameter(thickness: thickness, length: cell, n: count.n)
            let label = MineCountDrawing.overLabel(count, in: context, bead: preferred, errors: errors)
            let size = label?.measure(in: CGSize(width: cell, height: cell)) ?? CGSize.zero
            let (bead, used) = MineRailMetrics.segment(length: cell, n: count.n, preferred: preferred,
                                                       labelLength: vertical ? size.height : size.width)
            let start: CGFloat = CGFloat(u) * cell + (cell - used) / 2 + bead / 2
            let first: CGPoint = vertical ? CGPoint(x: thickness / 2, y: start) : CGPoint(x: start, y: thickness / 2)
            var dimmed: Bool = false
            if let flags = emphasized {
                dimmed = !(u < flags.count && flags[u])
            }
            if dimmed {
                var faded: GraphicsContext = context
                faded.opacity = Theme.explainDimOpacity
                draw(count, in: &faded, first: first, vertical: vertical, bead: bead, ink: ink,
                     ring: MineGlyph.ringColor, label: label)
            } else {
                draw(count, in: &context, first: first, vertical: vertical, bead: bead, ink: ink,
                     ring: MineGlyph.ringColor, label: label)
            }
        }
    }

    static func drawDial(_ list: [MineUnitCount], in context: inout GraphicsContext, box: CGFloat, errors: Bool,
                         ink: Color, lines: Color, frame: Color) {
        var grid = Path()
        for k in 1..<3 {
            let p: CGFloat = CGFloat(k) * box
            grid.move(to: CGPoint(x: p, y: 0))
            grid.addLine(to: CGPoint(x: p, y: box * 3))
            grid.move(to: CGPoint(x: 0, y: p))
            grid.addLine(to: CGPoint(x: box * 3, y: p))
        }
        context.stroke(grid, with: GraphicsContext.Shading.color(lines), lineWidth: 1)
        let frameRect: CGRect = CGRect(x: 0, y: 0, width: box * 3, height: box * 3).insetBy(dx: 0.5, dy: 0.5)
        context.stroke(Path(roundedRect: frameRect, cornerRadius: 4), with: GraphicsContext.Shading.color(frame),
                       lineWidth: 1)
        for b in 0..<min(9, list.count) {
            let count: MineUnitCount = list[b]
            let bead: CGFloat = max(3, min(box * 0.2, box * 0.8 / (CGFloat(max(1, count.n)) * 4 / 3 + 1.6)))
            let step: CGFloat = bead * 4 / 3
            let below = count.over > 0 && !errors && box < 32
            let extra: CGFloat = count.over > 0 && !below ? bead * 1.6 : 0
            let used: CGFloat = CGFloat(max(1, count.n) - 1) * step + bead + extra
            let x0: CGFloat = CGFloat(b % 3) * box + (box - used) / 2 + bead / 2
            let y0: CGFloat = CGFloat(b / 3) * box + box / 2 - (below ? 5 : 0)
            let label = MineCountDrawing.overLabel(count, in: context, bead: bead, errors: errors)
            draw(count, in: &context, first: CGPoint(x: x0, y: y0), vertical: false, bead: bead, ink: ink,
                 ring: MineGlyph.ringColor, label: label, labelBelow: below)
        }
    }

    private static func draw(_ count: MineUnitCount, in context: inout GraphicsContext, first: CGPoint,
                             vertical: Bool, bead: CGFloat, ink: Color, ring: Color,
                             label: GraphicsContext.ResolvedText?, labelBelow: Bool = false) {
        let step: CGFloat = bead * 4 / 3
        let line: CGFloat = max(0.75, bead * 0.14)
        for k in 0..<max(0, count.n) {
            let offset: CGFloat = CGFloat(k) * step
            let center: CGPoint = vertical ? CGPoint(x: first.x, y: first.y + offset)
                : CGPoint(x: first.x + offset, y: first.y)
            if k < count.marked {
                MineGlyph.drawBead(in: &context, center: center, diameter: bead, color: ink, highlight: nil)
            } else {
                MineGlyph.drawRing(in: &context, center: center, diameter: bead, lineWidth: line, color: ring)
            }
        }
        if let resolved = label {
            let offset: CGFloat = CGFloat(max(1, count.n) - 1) * step + bead / 2 + bead * 0.15
            let at: CGPoint = vertical ? CGPoint(x: first.x, y: first.y + offset)
                : CGPoint(x: first.x + offset, y: first.y)
            if labelBelow {
                let midX = first.x + CGFloat(count.n - 1) * step / 2
                context.draw(resolved, at: CGPoint(x: midX, y: first.y + bead * 0.65), anchor: UnitPoint.top)
            } else {
                context.draw(resolved, at: at, anchor: vertical ? UnitPoint.top : UnitPoint.leading)
            }
        }
    }
}
