import XCTest
import UIKit

/// Home-screen check for the layered app icon (PLAN-icon §6.7): after launching the app once, press Home, find
/// the app's icon on SpringBoard by its display name and save a full screenshot plus a crop around the icon.
/// Light appearance only: `-uitest-appearance` styles the app, not SpringBoard, and the home-screen icon style
/// (dark, clear, tinted) cannot be switched from XCUITest. Those looks are judged from the ictool renders.
final class HomeScreenIconTests: XCTestCase {

    /// CFBundleDisplayName of the app per language (App/Localization/InfoPlist.xcstrings, KT Q1). SpringBoard shows
    /// the one of the simulator's language (English on CI: "Sudoku"), not the app's pinned launch language.
    private let displayNames: [String] = ["数独", "數獨", "Sudoku"]
    /// For messages.
    private var displayName: String {
        return displayNames.joined(separator: " / ")
    }
    /// How many home-screen pages to swipe through at most before giving up.
    private let maxPageSwipes = 3

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test20_HomeScreenIcon() throws {
        let appearance = "light"
        // Launch once so the app is installed and registered with SpringBoard, then go to the home screen.
        let app = launchApp(appearance: appearance)
        _ = app.wait(for: .runningForeground, timeout: UITestSupport.defaultTimeout)
        XCUIDevice.shared.press(.home)

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        _ = springboard.wait(for: .runningForeground, timeout: UITestSupport.defaultTimeout)
        _ = springboard.icons.firstMatch.waitForExistence(timeout: UITestSupport.defaultTimeout)

        let found: XCUIElement? = findVisibleIcon(in: springboard)
        XCTAssertNotNil(found, "App icon '\(self.displayName)' not found on the home screen after \(self.maxPageSwipes) page swipes")
        guard let icon = found else {
            app.terminate()
            return
        }
        let iconFrame: CGRect = icon.frame
        XCTAssertFalse(iconFrame.isEmpty, "App icon '\(self.displayName)' has an empty frame")

        snap("20-home-screen", appearance: appearance)
        attachIconCrop(springboard: springboard, icon: icon, iconFrame: iconFrame,
                       name: "\(appearance)-21-home-icon")
        app.terminate()
    }

    // MARK: - Helpers

    /// Returns the app's icon on the current home-screen page, swiping to the next page (at most
    /// `maxPageSwipes` times) while it is not on screen. Icons on other pages exist but are not hittable.
    /// An icon in the dock (the iPad dock lists recent apps) is used only if no page shows it in the grid.
    @MainActor
    private func findVisibleIcon(in springboard: XCUIApplication) -> XCUIElement? {
        for attempt in 0...maxPageSwipes {
            if attempt > 0 {
                springboard.swipeLeft()
            }
            // Let the page settle after Home or a swipe (bounded: at most maxPageSwipes + 1 short pauses).
            Thread.sleep(forTimeInterval: 1.0)
            if let icon = visibleIcon(in: springboard, allowDock: false) {
                return icon
            }
        }
        return visibleIcon(in: springboard, allowDock: true)
    }

    /// The hittable, on-screen icon whose label is one of the app's display names; the highest one on screen if several.
    /// With `allowDock == false`, icons in the bottom band of the screen (the dock) are skipped.
    @MainActor
    private func visibleIcon(in springboard: XCUIApplication, allowDock: Bool) -> XCUIElement? {
        let alternatives: [NSPredicate] = displayNames.map { (name: String) -> NSPredicate in
            return NSPredicate(format: "label == %@ OR identifier == %@ OR label CONTAINS %@", name, name, name)
        }
        let predicate: NSPredicate = NSCompoundPredicate(orPredicateWithSubpredicates: alternatives)
        var candidates: [XCUIElement] = springboard.icons.matching(predicate).allElementsBoundByIndex
        if candidates.isEmpty {
            candidates = springboard.descendants(matching: .any).matching(predicate).allElementsBoundByIndex
        }
        let screen: CGRect = springboard.frame
        let dockTop: CGFloat = screen.minY + screen.height * 0.85
        var best: XCUIElement? = nil
        var bestY: CGFloat = CGFloat.greatestFiniteMagnitude
        for candidate in candidates {
            guard candidate.exists, candidate.isHittable else { continue }
            let frame: CGRect = candidate.frame
            if frame.isEmpty { continue }
            if !screen.isEmpty && !screen.intersects(frame) { continue }
            if !allowDock && !screen.isEmpty && frame.minY >= dockTop { continue }
            if frame.minY < bestY {
                bestY = frame.minY
                best = candidate
            }
        }
        return best
    }

    /// Attaches a PNG crop of the screen around the icon (icon frame plus half its width on every side), named
    /// like `snap` does so scripts/export-screenshots.sh files it per device; also writes it to SCREENSHOT_DIR.
    /// Falls back to the element screenshot of the icon. Never fails the test.
    @MainActor
    private func attachIconCrop(springboard: XCUIApplication, icon: XCUIElement, iconFrame: CGRect, name: String) {
        var png: Data? = nil
        let screenshot = XCUIScreen.main.screenshot()
        let image: UIImage = screenshot.image
        if let cg = image.cgImage {
            let pixelWidth = CGFloat(cg.width)
            let pixelHeight = CGFloat(cg.height)
            let screen: CGRect = springboard.frame
            var scale: CGFloat = image.scale
            if screen.width > 0 {
                scale = pixelWidth / screen.width
            }
            if scale > 0 {
                let pad: CGFloat = iconFrame.width * 0.5
                let around = iconFrame.insetBy(dx: -pad, dy: -pad)
                let pixels = CGRect(x: (around.minX - screen.minX) * scale,
                                    y: (around.minY - screen.minY) * scale,
                                    width: around.width * scale,
                                    height: around.height * scale).integral
                let bounds = CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight)
                let clamped = pixels.intersection(bounds)
                if !clamped.isNull && !clamped.isEmpty, let cropped = cg.cropping(to: clamped) {
                    png = UIImage(cgImage: cropped, scale: 1, orientation: .up).pngData()
                }
            }
        }
        if png == nil {
            png = icon.screenshot().pngRepresentation
        }
        guard let data = png else { return }

        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let env = ProcessInfo.processInfo.environment
        if let dir = env["SCREENSHOT_DIR"], !dir.isEmpty {
            let dirURL = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let fileURL = dirURL.appendingPathComponent("\(name).png")
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
