import Foundation

/// One argument of a catalog format string (APP-7, PLAN-app7 §2.2): `.int` fills a `%lld`, `.str` fills a `%@`.
/// `scripts/l10n.py check` matches these kinds against every language's placeholders.
enum L10nArg {
    case int(Int)
    case str(String)
}

/// List styles (PLAN-app7 §4.1 rule 4). Each style reads its own `list.<style>.two | sep | last` keys, so the
/// zh-Hans joins stay exactly as before and every language picks its own separators and conjunction.
enum L10nListStyle {
    /// 「1、3、5」 (digits, numbers).
    case plain
    /// 「5+6+8、4+6+9」: alternatives (English "or").
    case alt
    /// 「2 和 9」 for two, 「1、4、8」 otherwise.
    case and
    /// 「1 和 3」 for two, 「1、4、8」 otherwise, in a negative or alternative sense (English "or").
    case or
    /// 「第 1 宫和第 9 列」, 「第 1 宫、第 2 宫和第 9 列」.
    case houses
    /// Clauses of one explain sentence: 「同一行有 2，同一列还有 1」.
    case clauses
    /// Parts of an accessibility label: 「第3行第5列，7，错误」.
    case label
}

/// The language actually shown and its lookups (APP-7, PLAN-app7 D3, D8; KT Q5: unsupported languages → English).
///
/// Resolution: the user's preferred languages in order (iOS's per-app language included, and `-AppleLanguages`
/// in UI tests); the first that maps to a shipped language wins (zh-Hant / zh-TW / zh-HK / zh-MO → zh-Hant,
/// other zh → zh-Hans, en-* → en). If none maps, English when the app has an English table, else the zh-Hans
/// source. A key missing in the chosen language falls back to the zh-Hans source literal, never to the key.
enum L10n {
    /// Languages the app can show, the catalog's source language and the fallback for every other language.
    static let supported: [String] = ["zh-Hans", "zh-Hant", "en"]
    static let sourceLanguage: String = "zh-Hans"
    static let fallbackLanguage: String = "en"

    /// Language shown ("zh-Hans", "zh-Hant", "en").
    static var language: String {
        return state.resolved().language
    }

    /// Locale of that language (no region), for dates and formats.
    static var locale: Locale {
        return state.resolved().locale
    }

    /// True for languages written in CJK characters (the layout keeps its Chinese measures).
    static var isCJK: Bool {
        return language.hasPrefix("zh")
    }

    /// Forces a language (tests); nil restores the system choice.
    static func use(language: String?) {
        state.setOverride(language)
    }

    /// The catalog value of `key` in the shown language, formatted with `args`; `source` is the zh-Hans text
    /// (also the value whenever the key is missing at runtime).
    static func string(_ key: String, _ source: String, _ args: L10nArg...) -> String {
        let current: L10nResolved = state.resolved()
        let format: String = current.bundle.localizedString(forKey: key, value: source, table: nil)
        if args.isEmpty {
            return format
        }
        let values: [CVarArg] = args.map { (arg: L10nArg) -> CVarArg in
            switch arg {
            case .int(let n):
                return n
            case .str(let s):
                return NSString(string: s)
            }
        }
        return String(format: format, locale: current.locale, arguments: values)
    }

    /// Items joined the way `style` joins them in the shown language ("" for none, the item for one).
    static func list(_ items: [String], _ style: L10nListStyle) -> String {
        guard let last = items.last else { return "" }
        if items.count == 1 {
            return last
        }
        if items.count == 2 {
            return listTwo(items[0], last, style)
        }
        var text: String = listLast(items[items.count - 2], last, style)
        var k: Int = items.count - 3
        while k >= 0 {
            text = listSep(items[k], text, style)
            k -= 1
        }
        return text
    }

    // MARK: Resolution

    /// Language for the preferred list (BCP 47 identifiers, first is most preferred) among `available`.
    static func resolve(preferred: [String], available: [String]) -> String {
        for identifier in preferred {
            if let match = supportedLanguage(for: identifier), available.contains(match) {
                return match
            }
        }
        if available.contains(fallbackLanguage) {
            return fallbackLanguage
        }
        return sourceLanguage
    }

    /// Shipped language an identifier maps to: "zh-Hant-TW", "zh-HK", "zh_TW" → zh-Hant; "zh-Hans-CN", "zh",
    /// "zh-SG" → zh-Hans; "en-GB" → en; anything else → nil.
    static func supportedLanguage(for identifier: String) -> String? {
        let normalized: String = identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        let parts: [String] = normalized.split(separator: "-").map { (part: Substring) -> String in String(part) }
        guard let first = parts.first else { return nil }
        switch first {
        case "en":
            return "en"
        case "zh":
            if parts.contains("hant") {
                return "zh-Hant"
            }
            if parts.contains("hans") {
                return "zh-Hans"
            }
            if parts.contains("tw") || parts.contains("hk") || parts.contains("mo") {
                return "zh-Hant"
            }
            return "zh-Hans"
        default:
            return nil
        }
    }

    /// Supported languages that have a compiled table in `bundle`; the source language always counts (its text is
    /// the Swift source literal).
    static func availableLanguages(in bundle: Bundle) -> [String] {
        return supported.filter { (code: String) -> Bool in
            if code == sourceLanguage {
                return true
            }
            let strings: String? = bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil,
                                               forLocalization: code)
            let plurals: String? = bundle.path(forResource: "Localizable", ofType: "stringsdict", inDirectory: nil,
                                               forLocalization: code)
            return strings != nil || plurals != nil
        }
    }

    fileprivate static func resolve(forced: String?) -> L10nResolved {
        let preferred: [String] = forced.map { (code: String) -> [String] in [code] } ?? Locale.preferredLanguages
        let language: String = resolve(preferred: preferred, available: availableLanguages(in: Bundle.main))
        var bundle: Bundle = Bundle.main
        if let path = Bundle.main.path(forResource: language, ofType: "lproj"), let sub = Bundle(path: path) {
            bundle = sub
        }
        return L10nResolved(language: language, bundle: bundle, locale: Locale(identifier: language))
    }

    private static let state: L10nState = L10nState()

    // MARK: List patterns (one literal key per style and part, so the gate sees every key)

    private static func listTwo(_ a: String, _ b: String, _ style: L10nListStyle) -> String {
        switch style {
        case .plain:
            return L10n.string("list.plain.two", "%1$@、%2$@", .str(a), .str(b))
        case .alt:
            return L10n.string("list.alt.two", "%1$@、%2$@", .str(a), .str(b))
        case .and:
            return L10n.string("list.and.two", "%1$@ 和 %2$@", .str(a), .str(b))
        case .or:
            return L10n.string("list.or.two", "%1$@ 和 %2$@", .str(a), .str(b))
        case .houses:
            return L10n.string("list.houses.two", "%1$@和%2$@", .str(a), .str(b))
        case .clauses:
            return L10n.string("list.clauses.two", "%1$@，%2$@", .str(a), .str(b))
        case .label:
            return L10n.string("list.label.two", "%1$@，%2$@", .str(a), .str(b))
        }
    }

    /// `a` followed by the already joined rest (lists of three or more, all but the last join).
    private static func listSep(_ a: String, _ rest: String, _ style: L10nListStyle) -> String {
        switch style {
        case .plain:
            return L10n.string("list.plain.sep", "%1$@、%2$@", .str(a), .str(rest))
        case .alt:
            return L10n.string("list.alt.sep", "%1$@、%2$@", .str(a), .str(rest))
        case .and:
            return L10n.string("list.and.sep", "%1$@、%2$@", .str(a), .str(rest))
        case .or:
            return L10n.string("list.or.sep", "%1$@、%2$@", .str(a), .str(rest))
        case .houses:
            return L10n.string("list.houses.sep", "%1$@、%2$@", .str(a), .str(rest))
        case .clauses:
            return L10n.string("list.clauses.sep", "%1$@，%2$@", .str(a), .str(rest))
        case .label:
            return L10n.string("list.label.sep", "%1$@，%2$@", .str(a), .str(rest))
        }
    }

    /// The last join of a list of three or more.
    private static func listLast(_ a: String, _ b: String, _ style: L10nListStyle) -> String {
        switch style {
        case .plain:
            return L10n.string("list.plain.last", "%1$@、%2$@", .str(a), .str(b))
        case .alt:
            return L10n.string("list.alt.last", "%1$@、%2$@", .str(a), .str(b))
        case .and:
            return L10n.string("list.and.last", "%1$@、%2$@", .str(a), .str(b))
        case .or:
            return L10n.string("list.or.last", "%1$@、%2$@", .str(a), .str(b))
        case .houses:
            return L10n.string("list.houses.last", "%1$@和%2$@", .str(a), .str(b))
        case .clauses:
            return L10n.string("list.clauses.last", "%1$@，%2$@", .str(a), .str(b))
        case .label:
            return L10n.string("list.label.last", "%1$@，%2$@", .str(a), .str(b))
        }
    }
}

/// Resolved language, its table bundle and locale.
struct L10nResolved {
    let language: String
    let bundle: Bundle
    let locale: Locale
}

/// Cached resolution and the test override, behind a lock (S is read from the main actor; tests may switch).
private final class L10nState: @unchecked Sendable {
    private let lock: NSLock = NSLock()
    private var forced: String?
    private var cached: L10nResolved?

    func resolved() -> L10nResolved {
        lock.lock()
        defer { lock.unlock() }
        if let value = cached {
            return value
        }
        let value: L10nResolved = L10n.resolve(forced: forced)
        cached = value
        return value
    }

    func setOverride(_ language: String?) {
        lock.lock()
        forced = language
        cached = nil
        lock.unlock()
    }
}
