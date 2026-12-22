import Foundation

/// Web pages behind the 「隐私政策」 and 「技术支持」 rows of 「更多」 (TestFlight compliance). They open in the
/// system browser through SwiftUI `Link`; the app itself makes no network connection. The page language follows
/// the language the app shows (`L10n.language`): zh-Hans is the root page, zh-Hant has its own folder, and en and every
/// other language (ja, ko, es, fr, de until the website has their pages) open the English one. Addresses keep their
/// trailing slash.
enum SupportLinks {
    static let site: String = "https://sudoku.shricl.com"

    /// Folder of the website for an app language: "" (zh-Hans), "zh-hant/", or "en/" (English and any other language).
    static func folder(language: String) -> String {
        switch language {
        case "zh-Hans":
            return ""
        case "zh-Hant":
            return "zh-hant/"
        default:
            return "en/"
        }
    }

    /// e.g. "https://sudoku.shricl.com/privacy/en/".
    static func privacyAddress(language: String) -> String {
        return site + "/privacy/" + folder(language: language)
    }

    /// e.g. "https://sudoku.shricl.com/support/zh-hant/".
    static func supportAddress(language: String) -> String {
        return site + "/support/" + folder(language: language)
    }

    static func privacyURL(language: String) -> URL {
        return url(privacyAddress(language: language))
    }

    static func supportURL(language: String) -> URL {
        return url(supportAddress(language: language))
    }

    /// The addresses above are fixed ASCII literals, so `URL(string:)` cannot fail; the site root is a fallback only.
    private static func url(_ address: String) -> URL {
        if let value = URL(string: address) {
            return value
        }
        return URL(string: site + "/")!
    }
}
