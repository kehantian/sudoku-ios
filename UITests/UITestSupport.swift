import XCTest
import UIKit

/// Shared helpers for the screenshot UI tests.
enum UITestSupport {
    static let appearances: [String] = ["light", "dark"]
    static let defaultTimeout: TimeInterval = 15
    /// Pre-seeded progress (classic/easy 1-7 completed, killer/easy 1-2).
    static let progressArguments: [String] = ["-uitest-progress", "1"]

    static func fixtureArguments(_ name: String) -> [String] {
        return ["-uitest-fixture", name]
    }
}

extension XCTestCase {
    /// Launches a fresh app instance in hermetic UI-test mode with the given appearance.
    @MainActor
    func launchApp(appearance: String, extraArguments: [String] = []) -> XCUIApplication {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .portrait
        }
        let app = XCUIApplication()
        var args: [String] = ["-uitest", "1", "-uitest-appearance", appearance]
        args.append(contentsOf: extraArguments)
        app.launchArguments = args
        app.launch()
        return app
    }

    /// Any element with the given accessibility identifier.
    @MainActor
    func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Waits for an element and fails the test if it does not appear.
    @MainActor
    @discardableResult
    func waitFor(_ app: XCUIApplication, _ identifier: String,
                 timeout: TimeInterval = UITestSupport.defaultTimeout) -> XCUIElement {
        let el = element(app, identifier)
        let found = el.waitForExistence(timeout: timeout)
        XCTAssertTrue(found, "Element '\(identifier)' did not appear within \(timeout) s")
        return el
    }

    /// Waits for an element, then taps it.
    @MainActor
    func tap(_ app: XCUIApplication, _ identifier: String,
             timeout: TimeInterval = UITestSupport.defaultTimeout) {
        let el = waitFor(app, identifier, timeout: timeout)
        el.tap()
    }

    /// Attaches a full-screen screenshot named "<appearance>-<name>" (kept always) and,
    /// when SCREENSHOT_DIR is set in the runner environment, also writes it as a PNG there.
    @MainActor
    func snap(_ name: String, appearance: String) {
        let fullName = "\(appearance)-\(name)"
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = fullName
        attachment.lifetime = .keepAlways
        add(attachment)

        let env = ProcessInfo.processInfo.environment
        if let dir = env["SCREENSHOT_DIR"], !dir.isEmpty {
            let dirURL = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let fileURL = dirURL.appendingPathComponent("\(fullName).png")
            try? screenshot.pngRepresentation.write(to: fileURL, options: .atomic)
        }
    }

    /// True when the tests run on an iPad simulator.
    @MainActor
    var isPad: Bool {
        return UIDevice.current.userInterfaceIdiom == .pad
    }

    /// iPad only: rotates to landscape, waits until the element resolves again (the query waits for
    /// the app to idle after the rotation), snaps, and rotates back to portrait.
    @MainActor
    func snapLandscape(_ app: XCUIApplication, _ name: String, appearance: String, waitIdentifier: String) {
        XCUIDevice.shared.orientation = .landscapeLeft
        let el = waitFor(app, waitIdentifier)
        XCTAssertFalse(el.frame.isEmpty, "\(waitIdentifier) has no frame after rotation")
        snap(name, appearance: appearance)
        XCUIDevice.shared.orientation = .portrait
        _ = waitFor(app, waitIdentifier).frame
    }
}
