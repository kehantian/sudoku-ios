import XCTest
import SwiftUI
import SudokuCore
@testable import Sudoku

/// Improvement plan slice I5: the victory backdrop values per appearance (A3-2) and the gate, timing and colour
/// mixing of the mode cross-fade of the mesh (A3-1). Pure values only; nothing is rendered.
final class VictoryBackdropTests: XCTestCase {

    private func assertRGB(_ got: MeshPalette.RGB, _ want: MeshPalette.RGB, _ what: String,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(got.r, want.r, accuracy: 1e-12, what + " r", file: file, line: line)
        XCTAssertEqual(got.g, want.g, accuracy: 1e-12, what + " g", file: file, line: line)
        XCTAssertEqual(got.b, want.b, accuracy: 1e-12, what + " b", file: file, line: line)
    }

    // MARK: - A3-2 victory palette

    /// Dark is what it was before the slice: black 50 %, glow peak 45 %, radius 0.8 and outset 0.3 card widths.
    func testDarkBackdropIsUnchanged() {
        XCTAssertEqual(VictoryPalette.scrim(dark: true), VictoryPalette.Scrim(white: false, opacity: 0.5))
        XCTAssertEqual(VictoryPalette.glowPeak(dark: true), 0.45, accuracy: 1e-12)
        XCTAssertEqual(VictoryPalette.glowRadius(dark: true), 0.8, accuracy: 1e-12)
        XCTAssertEqual(VictoryPalette.glowOutset(dark: true), 0.3, accuracy: 1e-12)
    }

    /// Light: a white wash instead of black, and a wider glow whose frame grows with its radius.
    func testLightBackdropIsWhiteWithWiderGlow() {
        let scrim: VictoryPalette.Scrim = VictoryPalette.scrim(dark: false)
        XCTAssertTrue(scrim.white)
        XCTAssertEqual(scrim.opacity, 0.45, accuracy: 1e-12)
        XCTAssertEqual(VictoryPalette.glowPeak(dark: false), 0.35, accuracy: 1e-12)
        XCTAssertEqual(VictoryPalette.glowRadius(dark: false), 1.3, accuracy: 1e-12)
        XCTAssertGreaterThan(VictoryPalette.glowRadius(dark: false), VictoryPalette.glowRadius(dark: true))
        for dark in [false, true] {
            XCTAssertEqual(VictoryPalette.glowOutset(dark: dark), VictoryPalette.glowRadius(dark: dark) - 0.5,
                           accuracy: 1e-12)
        }
    }

    /// Slot 3 stays white in dark; in light it is the mode's first mesh hue (not the centre hue of slot 4).
    func testConfettiAccent() {
        for mode in GameMode.allCases {
            XCTAssertNil(VictoryPalette.confettiAccent(mode: mode, dark: true))
            let anchors: MeshPalette.Anchors = MeshPalette.anchors(mode: mode)
            guard let accent = VictoryPalette.confettiAccent(mode: mode, dark: false) else {
                XCTFail("light accent missing")
                continue
            }
            assertRGB(accent, anchors.a, "accent " + mode.rawValue)
            let sameAsSlot4: Bool = accent.r == anchors.b.r && accent.g == anchors.b.g && accent.b == anchors.b.b
            XCTAssertFalse(sameAsSlot4)
            XCTAssertEqual(VictoryPalette.confetti(mode: mode, dark: false).count, 5)
            XCTAssertEqual(VictoryPalette.confetti(mode: mode, dark: true).count, 5)
        }
    }

    // MARK: - A3-1 mesh cross-fade

    func testCrossFadeGate() {
        XCTAssertTrue(MeshMotion.isOn(reduceMotion: false, config: UITestConfig()))
        XCTAssertFalse(MeshMotion.isOn(reduceMotion: true, config: UITestConfig()))
        var uiTest = UITestConfig()
        uiTest.isUITest = true
        XCTAssertFalse(MeshMotion.isOn(reduceMotion: false, config: uiTest))
        uiTest.motion = true
        XCTAssertTrue(MeshMotion.isOn(reduceMotion: false, config: uiTest))
        XCTAssertFalse(MeshMotion.isOn(reduceMotion: true, config: uiTest))
        XCTAssertNil(MeshMotion.animation(false))
        XCTAssertNotNil(MeshMotion.animation(true))
        XCTAssertEqual(MeshMotion.duration, 0.35, accuracy: 1e-12)
        XCTAssertEqual(MeshMotion.blend(mode: GameMode.classic), 0.0)
        XCTAssertEqual(MeshMotion.blend(mode: GameMode.killer), 1.0)
    }

    /// The ends of the blend are exactly the static meshes (so settled screens are pixel-identical to before); the
    /// middle is the per-colour midpoint.
    func testBlendedMesh() {
        let styles: [BackgroundStyle] = [BackgroundStyle.home, BackgroundStyle.list, BackgroundStyle.game]
        for style in styles {
            for dark in [false, true] {
                let classic: [MeshPalette.RGB] = MeshPalette.meshRGB(mode: GameMode.classic, style: style, dark: dark)
                let killer: [MeshPalette.RGB] = MeshPalette.meshRGB(mode: GameMode.killer, style: style, dark: dark)
                let atZero: [MeshPalette.RGB] = MeshPalette.meshRGB(blend: 0.0, style: style, dark: dark)
                let atOne: [MeshPalette.RGB] = MeshPalette.meshRGB(blend: 1.0, style: style, dark: dark)
                let mid: [MeshPalette.RGB] = MeshPalette.meshRGB(blend: 0.5, style: style, dark: dark)
                XCTAssertEqual(atZero.count, 9)
                XCTAssertEqual(atOne.count, 9)
                XCTAssertEqual(mid.count, 9)
                for i in 0..<9 {
                    XCTAssertEqual(atZero[i].r, classic[i].r)
                    XCTAssertEqual(atZero[i].g, classic[i].g)
                    XCTAssertEqual(atZero[i].b, classic[i].b)
                    XCTAssertEqual(atOne[i].r, killer[i].r)
                    XCTAssertEqual(atOne[i].g, killer[i].g)
                    XCTAssertEqual(atOne[i].b, killer[i].b)
                    let want = MeshPalette.RGB((classic[i].r + killer[i].r) / 2, (classic[i].g + killer[i].g) / 2,
                                               (classic[i].b + killer[i].b) / 2)
                    assertRGB(mid[i], want, "mid " + String(i))
                }
                // Out-of-range values (a spring overshoot) clamp to the ends.
                XCTAssertEqual(MeshPalette.meshRGB(blend: -0.2, style: style, dark: dark)[0].r, classic[0].r)
                XCTAssertEqual(MeshPalette.meshRGB(blend: 1.2, style: style, dark: dark)[0].r, killer[0].r)
            }
        }
    }
}
