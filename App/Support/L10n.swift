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
/// in UI tests); the first that maps to a language with a compiled table in the app wins (zh-Hant / zh-TW /
/// zh-HK / zh-MO → zh-Hant, other zh → zh-Hans, any other identifier by its longest matching prefix: en-GB → en,
/// ja-JP → ja once a ja table ships). The languages are discovered from the built bundle (APP-7 review fixes), so a
/// language added to the catalog (`scripts/l10n.py add-language`) is used without a code change. If none maps,
/// English when the app has an English table, else the zh-Hans source. A key missing in the chosen language falls
/// back to the zh-Hans source literal, never to the key.
enum L10n {
    /// Languages with a compiled table in the app (source language first, then the others sorted).
    static var supported: [String] {
        return availableLanguages(in: Bundle.main)
    }
    /// The catalog's source language and the fallback for every language without a table.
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

    /// The first preferred-language identifier the resolution received (e.g. "nl-NL" under `-AppleLanguages
    /// (nl-NL)`; the forced code under `use(language:)`; "" for an empty list). Read by the UI-test language probe
    /// (`UITestLanguageProbe`), so a UI test can prove the launch language reached the app.
    static var receivedLanguage: String {
        return state.resolved().received
    }

    /// True for zh-Hans and zh-Hant, whose short texts keep the tighter Chinese measures. Every other language,
    /// Japanese and Korean included, gets the taller text reserves.
    static var isChinese: Bool {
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
        // zh-Hans formats without a locale, so numbers stay exactly what `String(Int)` printed before the catalog
        // (no grouping such as 「已完成 1,000」, D5); zh-Hans has no plural variants that would need the locale.
        let formatLocale: Locale? = current.language == sourceLanguage ? nil : current.locale
        return String(format: format, locale: formatLocale, arguments: values)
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
            if let match = matchLanguage(for: identifier, available: available) {
                return match
            }
        }
        if available.contains(fallbackLanguage) {
            return fallbackLanguage
        }
        return sourceLanguage
    }

    /// The language of `available` an identifier maps to, or nil. Chinese goes by script: "zh-Hant-TW", "zh-HK",
    /// "zh-MO", "zh_TW" → zh-Hant; "zh-Hans-CN", "zh", "zh-SG" → zh-Hans (an exact match such as a future "zh-HK"
    /// table wins first). Every other identifier takes its longest prefix that is an available language:
    /// "en-GB" → en, "pt-BR" → pt-BR (else pt), "ja-JP" → ja when a ja table exists, else nil.
    static func matchLanguage(for identifier: String, available: [String]) -> String? {
        let normalized: String = identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        let parts: [String] = normalized.split(separator: "-").map { (part: Substring) -> String in String(part) }
        guard let first = parts.first else { return nil }
        if first == "zh" {
            if let exact = availableMatch(normalized, in: available) {
                return exact
            }
            var script: String = "zh-Hans"
            if parts.contains("hant") {
                script = "zh-Hant"
            } else if !parts.contains("hans") {
                if parts.contains("tw") || parts.contains("hk") || parts.contains("mo") {
                    script = "zh-Hant"
                }
            }
            return available.contains(script) ? script : nil
        }
        var count: Int = parts.count
        while count >= 1 {
            let prefix: String = parts[0..<count].joined(separator: "-")
            if let match = availableMatch(prefix, in: available) {
                return match
            }
            count -= 1
        }
        return nil
    }

    /// Language of the built app an identifier maps to (`matchLanguage(for:available:)` over the compiled tables).
    static func supportedLanguage(for identifier: String) -> String? {
        return matchLanguage(for: identifier, available: availableLanguages(in: Bundle.main))
    }

    /// Languages that have a compiled `Localizable` table in `bundle` (its `.lproj` folders, `Base` excluded), the
    /// source language always first (its text is the Swift source literal), the others sorted.
    static func availableLanguages(in bundle: Bundle) -> [String] {
        var found: [String] = []
        for code in bundle.localizations {
            if code == sourceLanguage || code == "Base" || found.contains(code) {
                continue
            }
            let strings: String? = bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil,
                                               forLocalization: code)
            let plurals: String? = bundle.path(forResource: "Localizable", ofType: "stringsdict", inDirectory: nil,
                                               forLocalization: code)
            if strings != nil || plurals != nil {
                found.append(code)
            }
        }
        return [sourceLanguage] + found.sorted()
    }

    /// The entry of `available` equal to `code` ignoring case, or nil.
    private static func availableMatch(_ code: String, in available: [String]) -> String? {
        return available.first(where: { (candidate: String) -> Bool in candidate.lowercased() == code })
    }

    fileprivate static func resolve(forced: String?) -> L10nResolved {
        let preferred: [String] = forced.map { (code: String) -> [String] in [code] } ?? Locale.preferredLanguages
        let language: String = resolve(preferred: preferred, available: availableLanguages(in: Bundle.main))
        var bundle: Bundle = Bundle.main
        if let path = Bundle.main.path(forResource: language, ofType: "lproj"), let sub = Bundle(path: path) {
            bundle = sub
        }
        return L10nResolved(language: language, bundle: bundle, locale: Locale(identifier: language),
                            received: preferred.first ?? "")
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

/// Resolved language, its table bundle and locale, and the first preferred identifier the resolution received.
struct L10nResolved {
    let language: String
    let bundle: Bundle
    let locale: Locale
    let received: String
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
