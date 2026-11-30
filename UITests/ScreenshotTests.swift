import XCTest

/// Screenshot flows (PLAN 4.2). Every test runs in light and dark appearance, relaunching the app each time.
final class ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Batch 6: home, level grid, custom sheet

    @MainActor
    func test01_Home() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance, extraArguments: UITestSupport.progressArguments)
            waitFor(app, "home_title")
            waitFor(app, "difficulty_easy")
            snap("01-home", appearance: appearance)
            tap(app, "mode_killer")
            waitFor(app, "difficulty_expert")
            snap("02-home-killer", appearance: appearance)
            app.terminate()
        }
    }

    @MainActor
    func test02_LevelGrid() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance, extraArguments: UITestSupport.progressArguments)
            tap(app, "difficulty_easy")
            waitFor(app, "level_1")
            waitFor(app, "levels_next")
            snap("03-levels", appearance: appearance)
            app.terminate()
        }
    }

    @MainActor
    func test03_CustomSheet() throws {
        for appearance in UITestSupport.appearances {
            let app = launchApp(appearance: appearance)
            tap(app, "difficulty_custom")
            waitFor(app, "custom_start")
            waitFor(app, "custom_clues")
            snap("04-custom-classic", appearance: appearance)
            app.terminate()

            let killerApp = launchApp(appearance: appearance)
            tap(killerApp, "mode_killer")
            tap(killerApp, "difficulty_custom")
            waitFor(killerApp, "custom_start")
            waitFor(killerApp, "custom_cage")
            snap("05-custom-killer", appearance: appearance)
            killerApp.terminate()
        }
    }
}
