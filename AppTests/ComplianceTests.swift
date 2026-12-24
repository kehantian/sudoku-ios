import XCTest
@testable import Sudoku

/// TestFlight compliance: the website addresses of 「隐私政策」 / 「技术支持」 per app language (`SupportLinks`), the
/// generated Info.plist key `ITSAppUsesNonExemptEncryption = NO` (project.yml) and the privacy manifest
/// `PrivacyInfo.xcprivacy` at the root of the built app, the add-only Photos usage key of the share page, and the 120 Hz key
/// `CADisableMinimumFrameDurationOnPhone` of `Config/Sudoku-Info.plist`. Hosted in Sudoku.app, so `Bundle.main` is the app.
final class ComplianceTests: XCTestCase {

    func testLinkAddressesPerLanguage() {
        let cases: [(String, String, String)] = [
            ("zh-Hant", "https://sudoku.shricl.com/privacy/zh-hant/", "https://sudoku.shricl.com/support/zh-hant/"),
            ("en", "https://sudoku.shricl.com/privacy/en/", "https://sudoku.shricl.com/support/en/"),
            ("zh-Hans", "https://sudoku.shricl.com/privacy/", "https://sudoku.shricl.com/support/"),
            // Languages without pages of their own open the English ones (S3), never the zh-Hans root.
            ("ja", "https://sudoku.shricl.com/privacy/en/", "https://sudoku.shricl.com/support/en/"),
            ("ko", "https://sudoku.shricl.com/privacy/en/", "https://sudoku.shricl.com/support/en/"),
            ("es", "https://sudoku.shricl.com/privacy/en/", "https://sudoku.shricl.com/support/en/"),
            ("fr", "https://sudoku.shricl.com/privacy/en/", "https://sudoku.shricl.com/support/en/"),
            ("de", "https://sudoku.shricl.com/privacy/en/", "https://sudoku.shricl.com/support/en/"),
            ("", "https://sudoku.shricl.com/privacy/en/", "https://sudoku.shricl.com/support/en/"),
        ]
        for (language, privacy, support) in cases {
            XCTAssertEqual(SupportLinks.privacyURL(language: language).absoluteString, privacy, language)
            XCTAssertEqual(SupportLinks.supportURL(language: language).absoluteString, support, language)
        }
    }

    func testNoNonExemptEncryptionKey() {
        let value: Any? = Bundle.main.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption")
        XCTAssertNotNil(value, "ITSAppUsesNonExemptEncryption is missing from the app's Info.plist")
        XCTAssertEqual(value as? Bool, false, "ITSAppUsesNonExemptEncryption must be NO")
    }

    /// Share page 「存储图像」 (improvement plan C, K8): the add-only Photos usage text is in the Info.plist (without it
    /// the first save, or the share sheet's own "Save Image", ends the app), and the read / full-access key is not:
    /// the app never reads the photo library.
    func testPhotoLibraryIsAddOnly() {
        let add: String? = Bundle.main.infoDictionary?["NSPhotoLibraryAddUsageDescription"] as? String
        XCTAssertNotNil(add, "NSPhotoLibraryAddUsageDescription is missing from the app's Info.plist")
        XCTAssertFalse((add ?? "").isEmpty, "NSPhotoLibraryAddUsageDescription is empty")
        XCTAssertNil(Bundle.main.infoDictionary?["NSPhotoLibraryUsageDescription"],
                     "NSPhotoLibraryUsageDescription must stay absent: the app only adds an image")
    }

    /// Polish P5 (C2): `Config/Sudoku-Info.plist` is merged into the generated Info.plist, so ProMotion iPhones may
    /// draw the sweep and the confetti above 60 Hz. The generated keys above must survive the merge (their own tests).
    func testHighFrameRateKeyIsInTheBundle() {
        let value: Any? = Bundle.main.infoDictionary?["CADisableMinimumFrameDurationOnPhone"]
        XCTAssertNotNil(value, "CADisableMinimumFrameDurationOnPhone is missing from the app's Info.plist")
        XCTAssertEqual(value as? Bool, true, "CADisableMinimumFrameDurationOnPhone must be YES")
    }

    func testPrivacyManifestIsBundled() throws {
        let url: URL? = Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy")
        let found: URL = try XCTUnwrap(url, "PrivacyInfo.xcprivacy is not in Sudoku.app")
        let data: Data = try Data(contentsOf: found)
        let plist: Any = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let root: [String: Any] = try XCTUnwrap(plist as? [String: Any])
        XCTAssertEqual(root["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((root["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((root["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
        let apis: [[String: Any]] = try XCTUnwrap(root["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        XCTAssertEqual(apis.count, 1)
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPIType"] as? String, "NSPrivacyAccessedAPICategoryFileTimestamp")
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String], ["C617.1"])
    }
}
