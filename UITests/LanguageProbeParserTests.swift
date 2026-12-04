import XCTest

/// Pure checks of the language probe parser (`UITestSupport.languageProbeFields` / `isUnsupportedLanguage`, APP-7
/// review fixes). No app launch: they run in the UI-test runner in well under a second.
final class LanguageProbeParserTests: XCTestCase {

    func testFrenchLaunchParses() throws {
        let fields = try XCTUnwrap(UITestSupport.languageProbeFields("received=fr-FR shown=en"))
        XCTAssertEqual(fields.received, "fr-FR")
        XCTAssertEqual(fields.shown, "en")
        XCTAssertTrue(UITestSupport.isUnsupportedLanguage(fields.received))
        XCTAssertTrue(UITestSupport.isUnsupportedLanguage("fr_FR"))
        XCTAssertTrue(UITestSupport.isUnsupportedLanguage("fr"))
    }

    /// An English simulator that ignored `-AppleLanguages (fr-FR)` reports English: the check must fail on it.
    func testIgnoredLaunchLanguageFails() throws {
        let fields = try XCTUnwrap(UITestSupport.languageProbeFields("received=en-US shown=en"))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage(fields.received))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage("en"))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage(""))
        XCTAssertFalse(UITestSupport.isUnsupportedLanguage("fy-NL"))
    }

    func testMalformedLabelsAreRejected() {
        for label in ["", "received=fr-FR", "shown=en received=fr-FR", "received=fr-FR shown=en extra=1"] {
            XCTAssertNil(UITestSupport.languageProbeFields(label), label)
        }
    }
}
