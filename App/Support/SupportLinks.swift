import Foundation

/// Web pages behind the 「隐私政策」 and 「技术支持」 rows of 「更多」 (TestFlight compliance). They open in the
/// system browser through SwiftUI `Link`; the app itself makes no network connection. The page language follows
/// the language the app shows (`L10n.language`): zh-Hant and en have their own folder, zh-Hans and every other
/// language use the root page. Addresses keep their trailing slash.
enum SupportLinks {
    static let site: String = "https://sudoku.shricl.com"

    /// Folder of the website for an app language: "zh-hant/", "en/", or "" (zh-Hans and any other language).
    static func folder(language: String) -> String {
        switch language {
        case "zh-Hant":
            return "zh-hant/"
        case "en":
            return "en/"
        default:
            return ""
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
