import XCTest

final class ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Smoke test: the app launches, the title is visible, a screenshot is attached (light + dark).
    @MainActor
    func test00_Launch() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance)
            waitFor(app, "home_title")
            waitFor(app, "smoke_glass")
            snap("00-launch", appearance: appearance)
            app.terminate()
        }
    }
}
