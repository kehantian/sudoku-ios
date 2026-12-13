import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Minefield M6 (plan §5.1, D30, §7.3): the third mesh palette and the barycentric cross-fade. Each corner of the
/// weight triangle is exactly that mode's static mesh; on the classic ↔ minefield edge the killer mesh has no part;
/// the classic ↔ killer edge is the old two-mode blend. Pure values only; nothing is rendered.
final class MinePaletteTests: XCTestCase {

    private static let styles: [Sudoku.BackgroundStyle] = [.home, .list, .game]

    private func assertRGB(_ got: MeshPalette.RGB, _ want: MeshPalette.RGB, _ what: String,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(got.r, want.r, accuracy: 1e-12, what + " r", file: file, line: line)
        XCTAssertEqual(got.g, want.g, accuracy: 1e-12, what + " g", file: file, line: line)
        XCTAssertEqual(got.b, want.b, accuracy: 1e-12, what + " b", file: file, line: line)
    }

    /// K-M7 provisional anchors (placeholders until KT reviews the screenshots).
    func testMinefieldAnchors() {
        let anchors: MeshPalette.Anchors = MeshPalette.anchors(mode: GameMode.minefield)
        assertRGB(anchors.a, MeshPalette.RGB(0.08, 0.56, 0.58), "A cyan")
        assertRGB(anchors.b, MeshPalette.RGB(0.33, 0.73, 0.55), "B jade")
        assertRGB(anchors.c, MeshPalette.RGB(0.27, 0.36, 0.60), "C ink blue")
        // The confetti follows the mode's mesh (light accent = A, slot 4 = B).
        guard let accent = VictoryPalette.confettiAccent(mode: GameMode.minefield, dark: false) else {
            XCTFail("light accent missing")
            return
        }
        assertRGB(accent, anchors.a, "confetti accent")
        let classic: MeshPalette.Anchors = MeshPalette.anchors(mode: GameMode.classic)
        XCTAssertNotEqual(anchors.b.g, classic.b.g, "minefield has its own centre hue")
    }

    func testWeightsOfEachMode() {
        XCTAssertEqual(MeshWeights(mode: GameMode.classic), MeshWeights(killer: 0, minefield: 0))
        XCTAssertEqual(MeshWeights(mode: GameMode.killer), MeshWeights(killer: 1, minefield: 0))
        XCTAssertEqual(MeshWeights(mode: GameMode.minefield), MeshWeights(killer: 0, minefield: 1))
        XCTAssertEqual(MeshWeights(mode: GameMode.minefield).classic, 0)
        XCTAssertEqual(MeshMotion.blend(mode: GameMode.classic), 0.0)
        XCTAssertEqual(MeshMotion.blend(mode: GameMode.killer), 1.0)
        XCTAssertEqual(MeshMotion.blend(mode: GameMode.minefield), 0.0)
        // A spring overshoot is clamped into the triangle.
        XCTAssertEqual(MeshWeights(killer: -0.1, minefield: 1.2).clamped, MeshWeights(killer: 0, minefield: 1))
        XCTAssertEqual(MeshWeights(killer: 0.8, minefield: 0.8).clamped, MeshWeights(killer: 0.5, minefield: 0.5))
    }

    /// The three corners are exactly the static meshes (settled screens are pixel-identical to `meshRGB(mode:)`).
    func testCornersAreTheStaticMeshes() {
        for style in MinePaletteTests.styles {
            for dark in [false, true] {
                for mode in GameMode.allCases {
                    let want: [MeshPalette.RGB] = MeshPalette.meshRGB(mode: mode, style: style, dark: dark)
                    let got: [MeshPalette.RGB] = MeshPalette.meshRGB(weights: MeshWeights(mode: mode), style: style,
                                                                     dark: dark)
                    XCTAssertEqual(got.count, 9)
                    for i in 0..<9 {
                        XCTAssertEqual(got[i].r, want[i].r, mode.rawValue)
                        XCTAssertEqual(got[i].g, want[i].g, mode.rawValue)
                        XCTAssertEqual(got[i].b, want[i].b, mode.rawValue)
                    }
                }
            }
        }
    }

    /// Classic ↔ minefield: every point of the edge is the classic and minefield meshes mixed, the killer weight 0.
    /// Classic ↔ killer: the old `meshRGB(blend:)`.
    func testEdges() {
        for style in MinePaletteTests.styles {
            for dark in [false, true] {
                let classic: [MeshPalette.RGB] = MeshPalette.meshRGB(mode: GameMode.classic, style: style, dark: dark)
                let mine: [MeshPalette.RGB] = MeshPalette.meshRGB(mode: GameMode.minefield, style: style, dark: dark)
                for step in 1..<10 {
                    let t: Double = Double(step) / 10
                    let w = MeshWeights(killer: 0, minefield: t)
                    XCTAssertEqual(w.killer, 0)
                    let got: [MeshPalette.RGB] = MeshPalette.meshRGB(weights: w, style: style, dark: dark)
                    for i in 0..<9 {
                        let want = MeshPalette.RGB(classic[i].r * (1 - t) + mine[i].r * t,
                                                   classic[i].g * (1 - t) + mine[i].g * t,
                                                   classic[i].b * (1 - t) + mine[i].b * t)
                        assertRGB(got[i], want, "classic-minefield t=\(t) #\(i)")
                    }
                    let onKillerEdge: [MeshPalette.RGB] = MeshPalette.meshRGB(
                        weights: MeshWeights(killer: t, minefield: 0), style: style, dark: dark)
                    let blend: [MeshPalette.RGB] = MeshPalette.meshRGB(blend: t, style: style, dark: dark)
                    for i in 0..<9 {
                        XCTAssertEqual(onKillerEdge[i].r, blend[i].r)
                        XCTAssertEqual(onKillerEdge[i].g, blend[i].g)
                        XCTAssertEqual(onKillerEdge[i].b, blend[i].b)
                    }
                }
            }
        }
    }

    /// The animation interpolates the animatable pair (killer, minefield) linearly, so a classic → minefield
    /// cross-fade keeps the killer weight at exactly 0 on every frame.
    @MainActor
    func testClassicToMinefieldAnimationKeepsKillerAtZero() {
        var layer = MeshLayer(weights: MeshWeights(mode: GameMode.classic), style: Sudoku.BackgroundStyle.home,
                              dark: false)
        let from: AnimatablePair<Double, Double> = layer.animatableData
        layer.weights = MeshWeights(mode: GameMode.minefield)
        let to: AnimatablePair<Double, Double> = layer.animatableData
        for step in 0...10 {
            var delta: AnimatablePair<Double, Double> = to - from
            delta.scale(by: Double(step) / 10)
            let frame: AnimatablePair<Double, Double> = from + delta
            layer.animatableData = frame
            XCTAssertEqual(layer.weights.killer, 0, "frame \(step)")
            XCTAssertEqual(layer.weights.minefield, Double(step) / 10, accuracy: 1e-12, "frame \(step)")
        }
    }
}
