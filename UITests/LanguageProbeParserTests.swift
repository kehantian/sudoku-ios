import XCTest

/// Pure checks of the language probe parser (`UITestSupport.languageProbeFields` / `isUnsupportedLanguage`, APP-7
/// review fixes). No app launch: they run in the UI-test runner in well under a second.
final class LanguageProbeParserTests: XCTestCase {

    func testDutchLaunchParses() throws {
        let fields = try XCTUnwrap(UITestSupport.languageProbeFields("received=nl-NL shown=en"))
        XCTAssertEqual(fields.received, "nl-NL")
        XCTAssertEqual(fields.shown, "en")
        XCTAssertTrue(UITestSupport.isUnsupportedLanguage(fields.received))
        XCTAssertTrue(UITestSupport.isUnsupportedLanguage("nl_NL"))
        XCTAssertTrue(UITestSupport.isUnsupportedLanguage("nl"))
    }

    /// An English simulator that ignored `-AppleLanguages (nl-NL)` reports English: the check must fail on it.
    func testIgnoredLaunchLanguageFails() throws {
        let fields = try XCTUnwrap(UITestSupport.languageProbeFields("received=en-US shown=en"))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage(fields.received))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage("en"))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage(""))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage("fy-NL"))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage("fr-FR"))
    }

    func testMalformedLabelsAreRejected() {
        for label in ["", "received=nl-NL", "shown=en received=nl-NL", "received=nl-NL shown=en extra=1"] {
            XCTAssertNil(UITestSupport.languageProbeFields(label), label)
        }
    }
}
