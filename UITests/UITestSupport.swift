import XCTest
import UIKit

/// Shared helpers for the screenshot UI tests.
enum UITestSupport {
    static let appearances: [String] = ["light", "dark"]
    static let defaultTimeout: TimeInterval = 15
    /// Pre-seeded progress (classic/easy 1-7 completed, killer/easy 1-2).
    static let progressArguments: [String] = ["-uitest-progress", "1"]

    /// Seeded infinite stats/cursors plus an in-progress classic 中等 slot (PLAN-v2 §9.2).
    static let infiniteArguments: [String] = ["-uitest-infinite", "1"]
    /// A main-slot level save (classic 简单 12).
    static let saveArguments: [String] = ["-uitest-save", "1"]
    /// 错误提示 off.
    static let errorsOffArguments: [String] = ["-uitest-errors", "off"]
    /// 8 seeded history records, all before today (PLAN-tabbar §6.1).
    static let historyArguments: [String] = ["-uitest-history", "1"]
    /// Fixture games are persisted, so finishing one writes a real history record.
    static let recordArguments: [String] = ["-uitest-record", "1"]

    /// Tab titles, equal to `S.tabPlay`, `S.tabHistory`, `S.more` in the app (UI tests cannot import `S`).
    static let tabPlayTitle: String = "游戏"
    static let tabHistoryTitle: String = "记录"
    static let tabMoreTitle: String = "更多"
    /// `S.tabLearn` (teach E4a).
    static let tabLearnTitle: String = "教学"

    static func fixtureArguments(_ name: String) -> [String] {
        return ["-uitest-fixture", name]
    }

    /// `-uitest-explain open|<Technique raw value>` (teach E3): open explain mode after the fixture loads.
    static func explainArguments(_ value: String) -> [String] {
        return ["-uitest-explain", value]
    }

    /// Explain-mode texts the UI test asserts (equal to `S.explainCellName` / `S.explainCounterSpoken` in the app).
    /// The `classic-progress` fixture has one wrong digit, at r5c2; the mistake card names it.
    static let explainMistakeCell: String = "第 5 行第 2 列"
    /// Spoken counter of the first step ("第 1 步，共 n 步").
    static let explainFirstStep: String = "第 1 步，"
    static let explainSecondStep: String = "第 2 步，"
    /// Part of the killer sentence on step 2 of `killer-progress` (teach E4a, KT's example: 「这个笼子 4 格总和 26，已填
    /// 7，剩下 3 格要凑 19。…」), from `S.explainSentence`.
    static let explainKillerSentence: String = "剩下 3 格要凑 19"

    /// 「教学」 (teach E4b): launch on the lesson list.
    static let learnArguments: [String] = ["-uitest-tab", "learn"]
    /// Fixture clocks run (`-uitest-clock run`, teach E4b), for the lesson-sheet pause check.
    static let clockRunArguments: [String] = ["-uitest-clock", "run"]
    /// Cards per lesson as the list rows say them (「区块，3 张卡片」); E4c makes rules 5.
    static let lessonCardCounts: [String: Int] = ["rules": 4, "singles": 3, "locked": 3, "pairs": 4, "xwing": 3]
    /// Spoken card counters (`S.lessonCounterSpoken`: 「第 2 张，共 4 张」).
    static let lessonFirstCard: String = "第 1 张，"
    static let lessonSecondCard: String = "第 2 张，"
    static let lessonThirdCard: String = "第 3 张，"

    /// Hidden clock probes, built only with `-uitest-clock run` (teach E4b-fix, PLAN-e4b-fix §2.3): on the game screen
    /// and inside the lesson sheet. Label: 「<running|paused> base=<ms> elapsed=<ms>」.
    static let clockProbeIdentifier: String = "uitest_clock_probe"
    static let clockProbeSheetIdentifier: String = "uitest_clock_probe_sheet"
    /// Label prefixes of the probe's two states.
    static let probeRunning: String = "running "
    static let probePaused: String = "paused "

    /// `-uitest-animations on` (APP-11, PLAN-app11 §2.6): UIView animations stay on in UI-test mode, so the push and
    /// pop transitions really run. Only `test18_TabBarPop` uses it; every other test keeps animations off.
    static let animationsOnArguments: [String] = ["-uitest-animations", "on"]
    /// `-uitest-nav-probe on` (APP-11): hidden pop probes on the 「游戏」 and 「教学」 stack roots (`NavPopProbe` in the
    /// app). Label: 「n=<pops> h=<usable root height> empty=<ms> ev=<ms>:<h>,…」, times in ms since 1970.
    static let navProbeArguments: [String] = ["-uitest-nav-probe", "on"]
    static let navProbePlayIdentifier: String = "uitest_nav_probe_play"
    static let navProbeLearnIdentifier: String = "uitest_nav_probe_learn"
    /// Budget from "the stack path became empty" to "the root's usable height has settled at its bar-visible value",
    /// both measured in the app (PLAN-app11 §2.6, R4). Starting budget 0.4 s; raise it only on measured CI lag, never
    /// to anything near `defaultTimeout`. The reported bug was a 1-2 s late tab bar.
    static let popSettleBudgetMilliseconds: Int = 400
    /// Slack (points) when comparing probe heights (they are printed with one decimal).
    static let probeHeightSlack: Double = 0.5

    /// The text after `key=` in a probe label (`probeToken("n=1 h=712.0", "h")` = "712.0"); nil if missing.
    static func probeToken(_ label: String, _ key: String) -> String? {
        let prefix: String = key + "="
        for part in label.split(separator: " ") {
            let word: String = String(part)
            if word.hasPrefix(prefix) {
                return String(word.dropFirst(prefix.count))
            }
        }
        return nil
    }

    /// The `ev=` list of a nav probe label as (time in ms, height) pairs, oldest first; entries that do not parse are
    /// skipped.
    static func navProbeEvents(_ label: String) -> [(time: Int, height: Double)] {
        guard let list = probeToken(label, "ev"), !list.isEmpty else { return [] }
        var result: [(time: Int, height: Double)] = []
        for entry in list.split(separator: ",") {
            let pair: [Substring] = entry.split(separator: ":")
            guard pair.count == 2, let time = Int(String(pair[0])), let height = Double(String(pair[1])) else {
                continue
            }
            result.append((time: time, height: height))
        }
        return result
    }

    /// Wall time in ms since 1970 (the probe's clock: the simulator app and the runner share the host clock).
    static func nowMilliseconds() -> Int {
        return Int((Date().timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// The integer after `key=` in a clock probe label (`probeField("paused base=12 elapsed=12", "base")` = 12);
    /// nil if the field is missing or not an integer.
    static func probeField(_ label: String, _ key: String) -> Int? {
        let prefix: String = key + "="
        for part in label.split(separator: " ") {
            let word: String = String(part)
            if word.hasPrefix(prefix) {
                return Int(String(word.dropFirst(prefix.count)))
            }
        }
        return nil
    }

    /// Seconds of a 「mm:ss」 or 「h:mm:ss」 timer label; nil if it is not one.
    static func timerSeconds(_ text: String) -> Int? {
        let parts: [Substring] = text.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var total: Int = 0
        for part in parts {
            guard let value = Int(part.trimmingCharacters(in: CharacterSet.whitespaces)) else { return nil }
            total = total * 60 + value
        }
        return total
    }

    /// Returns the PNG rotated to upright landscape when the device is in landscape but the pixels are
    /// still portrait (taller than wide); nil when no rotation is needed or anything fails.
    /// Observed with `.landscapeLeft`: the top of the UI sits on the right edge of the portrait PNG,
    /// so the image is turned 90 degrees counter-clockwise (right edge -> top); `.landscapeRight` the other way.
    @MainActor
    static func uprightPNG(_ data: Data, orientation: UIDeviceOrientation) -> Data? {
        let clockwise: Bool
        switch orientation {
        case .landscapeLeft:
            clockwise = false
        case .landscapeRight:
            clockwise = true
        default:
            return nil
        }
        guard let image = UIImage(data: data), let cg = image.cgImage else { return nil }
        let pixelWidth = CGFloat(cg.width)
        let pixelHeight = CGFloat(cg.height)
        guard pixelHeight > pixelWidth else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let target = CGSize(width: pixelHeight, height: pixelWidth)
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let rotated: UIImage = renderer.image { rendererContext in
            let context: CGContext = rendererContext.cgContext
            context.translateBy(x: target.width / 2, y: target.height / 2)
            // UIKit coordinates (y down): a negative angle turns the drawing counter-clockwise on screen.
            context.rotate(by: clockwise ? CGFloat.pi / 2 : -CGFloat.pi / 2)
            let source = UIImage(cgImage: cg, scale: 1, orientation: .up)
            source.draw(in: CGRect(x: -pixelWidth / 2, y: -pixelHeight / 2, width: pixelWidth, height: pixelHeight))
        }
        return rotated.pngData()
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

    /// Waits until no element with the identifier exists any more; fails the test otherwise.
    @MainActor
    func waitForDisappearance(_ app: XCUIApplication, _ identifier: String,
                              timeout: TimeInterval = UITestSupport.defaultTimeout) {
        let el = element(app, identifier)
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: el)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, XCTWaiter.Result.completed,
                       "Element '\(identifier)' still exists after \(timeout) s")
    }

    /// Waits for an element, then taps it.
    @MainActor
    func tap(_ app: XCUIApplication, _ identifier: String,
             timeout: TimeInterval = UITestSupport.defaultTimeout) {
        let el = waitFor(app, identifier, timeout: timeout)
        el.tap()
    }

    /// Taps a root tab (PLAN-tabbar §6.1): the tab's identifier first (3 s), then the tab bar button with the
    /// title, then any button with the title. Only for root screens (the in-game ⋯ menu is also labelled 「更多」).
    @MainActor
    func tapTab(_ app: XCUIApplication, identifier: String, title: String) {
        let byIdentifier: XCUIElement = element(app, identifier)
        if byIdentifier.waitForExistence(timeout: 3) && byIdentifier.isHittable {
            byIdentifier.tap()
            return
        }
        let barButton: XCUIElement = app.tabBars.buttons[title]
        if barButton.waitForExistence(timeout: 3) && barButton.isHittable {
            barButton.tap()
            return
        }
        let anyButton: XCUIElement = app.buttons[title]
        let found: Bool = anyButton.waitForExistence(timeout: UITestSupport.defaultTimeout)
        XCTAssertTrue(found, "Tab '\(identifier)' / '\(title)' did not appear within \(UITestSupport.defaultTimeout) s")
        anyButton.tap()
    }

    /// Attaches a full-screen screenshot named "<appearance>-<name>" (kept always) and,
    /// when SCREENSHOT_DIR is set in the runner environment, also writes it as a PNG there.
    /// `landscape`: the orientation the device was put in; the simulator still returns the portrait
    /// framebuffer then, so the PNG is rotated upright first.
    @MainActor
    func snap(_ name: String, appearance: String, landscape: UIDeviceOrientation? = nil) {
        let fullName = "\(appearance)-\(name)"
        let screenshot = XCUIScreen.main.screenshot()
        let original: Data = screenshot.pngRepresentation
        var rotated: Data? = nil
        if let orientation = landscape {
            rotated = UITestSupport.uprightPNG(original, orientation: orientation)
        }
        let attachment: XCTAttachment
        if let upright = rotated {
            attachment = XCTAttachment(data: upright, uniformTypeIdentifier: "public.png")
        } else {
            attachment = XCTAttachment(screenshot: screenshot)
        }
        attachment.name = fullName
        attachment.lifetime = .keepAlways
        add(attachment)
        let png: Data = rotated ?? original

        let env = ProcessInfo.processInfo.environment
        if let dir = env["SCREENSHOT_DIR"], !dir.isEmpty {
            let dirURL = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let fileURL = dirURL.appendingPathComponent("\(fullName).png")
            try? png.write(to: fileURL, options: .atomic)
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
        snap(name, appearance: appearance, landscape: .landscapeLeft)
        XCUIDevice.shared.orientation = .portrait
        _ = waitFor(app, waitIdentifier).frame
    }
}
