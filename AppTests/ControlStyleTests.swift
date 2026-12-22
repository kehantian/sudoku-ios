import XCTest
import SwiftUI
import UIKit
@testable import Sudoku

/// Polish P1 (A1, A2): the values behind "controls that tell the truth". White text on `Theme.prominentTint` (the
/// fill of the main buttons, selected keys, the home mode thumb and the 教学 number badges) reaches WCAG AA (4.5:1)
/// in light and in dark; the dark accent it replaces does not; a disabled key's content is clearly dimmed but still
/// visible. Pure values: colours are resolved against a trait collection, nothing is rendered.
final class ControlStyleTests: XCTestCase {

    private static let appearances: [(name: String, style: UIUserInterfaceStyle)] = [
        (name: "light", style: UIUserInterfaceStyle.light),
        (name: "dark", style: UIUserInterfaceStyle.dark),
    ]

    /// sRGB channels (0...1) of a colour in one appearance.
    private static func channels(_ color: Color, style: UIUserInterfaceStyle) -> (r: Double, g: Double, b: Double)? {
        let traits: UITraitCollection = UITraitCollection(userInterfaceStyle: style)
        let resolved: UIColor = UIColor(color).resolvedColor(with: traits)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = resolved.cgColor.converted(to: space, intent: CGColorRenderingIntent.defaultIntent,
                                                         options: nil),
              let parts = converted.components, parts.count >= 3 else { return nil }
        return (r: Double(parts[0]), g: Double(parts[1]), b: Double(parts[2]))
    }

    /// WCAG 2.x linear value of one sRGB channel.
    private static func linear(_ channel: Double) -> Double {
        return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    /// WCAG 2.x relative luminance.
    private static func luminance(_ c: (r: Double, g: Double, b: Double)) -> Double {
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    /// WCAG 2.x contrast ratio of two colours (1...21).
    private static func contrast(_ a: (r: Double, g: Double, b: Double),
                                 _ b: (r: Double, g: Double, b: Double)) -> Double {
        let la: Double = luminance(a)
        let lb: Double = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static let white: (r: Double, g: Double, b: Double) = (r: 1, g: 1, b: 1)

    func testContrastFormula() {
        let black: (r: Double, g: Double, b: Double) = (r: 0, g: 0, b: 0)
        XCTAssertEqual(ControlStyleTests.contrast(ControlStyleTests.white, black), 21, accuracy: 1e-9)
        XCTAssertEqual(ControlStyleTests.contrast(ControlStyleTests.white, ControlStyleTests.white), 1, accuracy: 1e-9)
        // #6EA0FF, the dark-appearance accent the main buttons used before: too light for white text.
        let paleBlue: (r: Double, g: Double, b: Double) = (r: 0x6E / 255.0, g: 0xA0 / 255.0, b: 0xFF / 255.0)
        XCTAssertEqual(ControlStyleTests.contrast(ControlStyleTests.white, paleBlue), 2.58, accuracy: 0.02)
    }

    func testWhiteOnProminentTintIsReadableInLightAndDark() {
        for appearance in ControlStyleTests.appearances {
            guard let tint = ControlStyleTests.channels(Theme.prominentTint, style: appearance.style) else {
                XCTFail(appearance.name + ": prominentTint has no sRGB channels")
                continue
            }
            let ratio: Double = ControlStyleTests.contrast(ControlStyleTests.white, tint)
            XCTAssertGreaterThanOrEqual(ratio, 4.5, appearance.name + ": white on prominentTint \(tint) is \(ratio):1")
        }
    }

    /// The same colour in both appearances (#2F6FED), so light mode looks as it did with the light accent.
    func testProminentTintIsTheSameInLightAndDark() {
        guard let light = ControlStyleTests.channels(Theme.prominentTint, style: UIUserInterfaceStyle.light),
              let dark = ControlStyleTests.channels(Theme.prominentTint, style: UIUserInterfaceStyle.dark) else {
            XCTFail("prominentTint has no sRGB channels")
            return
        }
        XCTAssertEqual(light.r, 0x2F / 255.0, accuracy: 0.002)
        XCTAssertEqual(light.g, 0x6F / 255.0, accuracy: 0.002)
        XCTAssertEqual(light.b, 0xED / 255.0, accuracy: 0.002)
        XCTAssertEqual(dark.r, light.r, accuracy: 1e-6)
        XCTAssertEqual(dark.g, light.g, accuracy: 1e-6)
        XCTAssertEqual(dark.b, light.b, accuracy: 1e-6)
    }

    func testDisabledKeyContentOpacity() {
        XCTAssertEqual(Theme.disabledKeyContentOpacity, 0.35, accuracy: 1e-12)
        XCTAssertEqual(Theme.keyContentOpacity(dimmed: false), 1, accuracy: 1e-12)
        XCTAssertEqual(Theme.keyContentOpacity(dimmed: true), Theme.disabledKeyContentOpacity, accuracy: 1e-12)
    }
}
