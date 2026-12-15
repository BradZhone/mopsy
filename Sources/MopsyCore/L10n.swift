import Foundation

/// The interface language. Chinese and English ship side by side in the code (`tr("中文", "English")`); the other
/// languages are catalogs keyed by the English text (Localization/*.json, compiled into `L10nCatalogs`), so adding
/// a language never touches the call sites.
public enum Language: String, Codable, CaseIterable {
    /// Follow the system's preferred languages.
    case system
    case en, zh, zhHant = "zh-Hant", ja, ko, es, fr, de, ptBR = "pt-BR", ru

    /// "en, zh, zh-Hant, ja, …", for help text.
    public static var codes: String { allCases.filter { $0 != .system }.map(\.rawValue).joined(separator: ", ") }

    /// The language's own name, for pickers.
    public var nativeName: String {
        switch self {
        case .system: return tr("跟随系统", "System")
        case .en: return "English"
        case .zh: return "简体中文"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .ptBR: return "Português (Brasil)"
        case .ru: return "Русский"
        }
    }

    /// The English name, for the assistant's prompt ("Reply in Japanese").
    public var englishName: String {
        switch self {
        case .system, .en: return "English"
        case .zh: return "Simplified Chinese"
        case .zhHant: return "Traditional Chinese"
        case .ja: return "Japanese"
        case .ko: return "Korean"
        case .es: return "Spanish"
        case .fr: return "French"
        case .de: return "German"
        case .ptBR: return "Brazilian Portuguese"
        case .ru: return "Russian"
        }
    }

    /// A BCP 47 tag for formatters and `<html lang>`.
    public var tag: String {
        switch self {
        case .system: return L10n.current == .system ? "en" : L10n.current.tag
        case .zh: return "zh-Hans"
        default: return rawValue
        }
    }

    /// The best match for a locale or language code as systems spell it: "zh-Hant-TW", "zh_TW.UTF-8", "ja-JP",
    /// "pt_PT", "en_US.UTF-8". Nil when none of the supported languages fits.
    public static func matching(_ code: String) -> Language? {
        let c = code.split(separator: ".").first.map(String.init)?.replacingOccurrences(of: "_", with: "-").lowercased() ?? ""
        if c.isEmpty || c == "c" || c == "posix" { return nil }
        if c.hasPrefix("zh") {
            let traditional = ["hant", "tw", "hk", "mo"].contains { c.contains("-" + $0) }
            return traditional ? .zhHant : .zh
        }
        if c.hasPrefix("pt") { return .ptBR }
        let base = String(c.prefix { $0 != "-" })
        return Language.allCases.first { $0 != .system && $0 != .zhHant && $0 != .ptBR && $0.rawValue == base }
    }

    /// Accepts what people type for `--lang`, `MOPSY_LANG` and `mopsy config language`: the raw value or a locale.
    public init?(code: String) {
        if let exact = Language(rawValue: code) { self = exact; return }
        if code.lowercased() == "system" { self = .system; return }
        guard let m = Language.matching(code) else { return nil }
        self = m
    }
}

public enum L10n {
    private static let lock = NSLock()
    private static var chosen: Language = .system

    /// Set by the app and the CLI from `Settings.language`. `MOPSY_LANG` in the environment wins over it.
    public static var language: Language {
        get { lock.lock(); defer { lock.unlock() }; return chosen }
        set { lock.lock(); chosen = newValue; lock.unlock() }
    }

    /// The language text is shown in now: the environment, then the setting, then the system. Never `.system`.
    public static var current: Language {
        if let env = envLanguage, env != .system { return env }
        let l = language
        return l == .system ? systemLanguage : l
    }

    public static var isChinese: Bool { current == .zh || current == .zhHant }

    /// Read once: `tr` runs on every scan, and `ProcessInfo.environment` copies the whole environment each call.
    private static let envLanguage: Language? = ProcessInfo.processInfo.environment["MOPSY_LANG"].flatMap(Language.init(code:))

    /// The first of the user's preferred languages that Mopsy speaks, else English. On Linux the locale variables
    /// say it (Foundation's preferred languages are often just "en" there). Test runs are pinned to Simplified
    /// Chinese, the language the tests were written against, unless MOPSY_LANG says otherwise.
    public static let systemLanguage: Language = {
        let name = ProcessInfo.processInfo.processName.lowercased()
        if name.contains("xctest") || name.contains("testing") || name.hasSuffix("packagetests") { return .zh }
        return detect(environment: ProcessInfo.processInfo.environment, preferred: Locale.preferredLanguages)
    }()

    static func detect(environment env: [String: String], preferred: [String]) -> Language {
        #if os(Linux)
        // LANGUAGE is a priority list; LC_ALL and LC_MESSAGES override LANG.
        var candidates = (env["LANGUAGE"] ?? "").split(separator: ":").map(String.init)
        candidates += [env["LC_ALL"], env["LC_MESSAGES"], env["LANG"]].compactMap { $0 }
        for c in candidates where !c.isEmpty { if let l = Language.matching(c) { return l } }
        #endif
        for p in preferred { if let l = Language.matching(p) { return l } }
        return .en
    }

    // MARK: Catalogs

    private static var decoded: [Language: [String: String]] = [:]

    /// The translation of an English template ("Stopped %@") into `lang`, if the catalog has it.
    public static func translation(_ key: String, _ lang: Language) -> String? {
        lock.lock(); defer { lock.unlock() }
        if decoded[lang] == nil {
            let json = L10nCatalogs.json(lang) ?? "{}"
            decoded[lang] = (try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))) ?? [:]
        }
        return decoded[lang]?[key]
    }

    /// Fills `%@` (in order) and `%1$@` (by position) in a translated template; `%%` is a percent sign.
    public static func format(_ template: String, _ args: [String]) -> String {
        var out = "", next = 0
        var i = template.startIndex
        while i < template.endIndex {
            let ch = template[i]
            guard ch == "%" else { out.append(ch); i = template.index(after: i); continue }
            let rest = template[template.index(after: i)...]
            if rest.hasPrefix("%") { out.append("%"); i = template.index(i, offsetBy: 2); continue }
            if rest.hasPrefix("@") {
                out += next < args.count ? args[next] : ""
                next += 1
                i = template.index(i, offsetBy: 2)
                continue
            }
            let digits = rest.prefix { $0.isNumber }
            if let n = Int(digits), n >= 1, rest.dropFirst(digits.count).hasPrefix("$@") {
                out += n - 1 < args.count ? args[n - 1] : ""
                i = template.index(i, offsetBy: 1 + digits.count + 2)
                continue
            }
            out.append(ch)
            i = template.index(after: i)
        }
        return out
    }
}

/// Text written with string interpolation that remembers its shape: `"Stopped \(name)"` is the key "Stopped %@"
/// with the argument `name`, so a catalog can translate the sentence around the values.
public struct L10nText: ExpressibleByStringInterpolation {
    public var key = ""
    public var text = ""
    public var args: [String] = []

    public init(stringLiteral value: String) {
        key = value.replacingOccurrences(of: "%", with: "%%")
        text = value
    }

    public init(stringInterpolation: StringInterpolation) {
        key = stringInterpolation.key; text = stringInterpolation.text; args = stringInterpolation.args
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = "", text = "", args: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) {
            key.reserveCapacity(literalCapacity + interpolationCount * 2)
            text.reserveCapacity(literalCapacity + interpolationCount * 8)
        }
        public mutating func appendLiteral(_ literal: String) {
            key += literal.replacingOccurrences(of: "%", with: "%%")
            text += literal
        }
        public mutating func appendInterpolation<T>(_ value: T) {
            let s = String(describing: value)
            key += "%@"
            text += s
            args.append(s)
        }
    }
}

/// The text in the current language. Chinese and English are written at the call site; other languages are
/// looked up by the English template and fall back to English (Traditional Chinese falls back to Simplified).
/// Interpolations work in every language: `tr("运行 \(t)", "running \(t)")`.
@inline(__always)
public func tr(_ zh: @autoclosure () -> L10nText, _ en: @autoclosure () -> L10nText) -> String {
    L10n.text(zh(), en(), in: L10n.current)
}

extension L10n {
    /// `tr` for a given language, without touching the global one (tests run in parallel).
    public static func text(_ zh: @autoclosure () -> L10nText, _ en: @autoclosure () -> L10nText, in lang: Language) -> String {
        resolve(zh, en, lang)
    }
}

@inline(__always)
private func resolve(_ zh: () -> L10nText, _ en: () -> L10nText, _ lang: Language) -> String {
    switch lang {
    case .zh: return zh().text
    case .en, .system: return en().text
    default:
        let e = en()
        if let t = L10n.translation(e.key, lang) { return L10n.format(t, e.args) }
        return lang == .zhHant ? zh().text : e.text
    }
}

/// A value built from `tr(...)` text, built once per language: for tables (the rule catalog) that would otherwise
/// be rebuilt on every lookup, yet must follow a language change at runtime.
public final class Localized<Value> {
    private let make: () -> Value
    private let lock = NSLock()
    private var built: [Language: Value] = [:]
    public init(_ make: @escaping () -> Value) { self.make = make }

    public var value: Value {
        let lang = L10n.current
        lock.lock(); defer { lock.unlock() }
        if let v = built[lang] { return v }
        let v = make()
        built[lang] = v
        return v
    }
}

/// A count with the right noun form, in the current language: `plural(1, "process", "processes")` is "1 process".
/// Other languages translate the pair under the key "plural|process|processes", with %@ for the number.
public func plural(_ n: Int, _ one: String, _ many: String, in lang: Language = L10n.current) -> String {
    if lang != .en && lang != .zh, let t = L10n.translation("plural|\(one)|\(many)", lang) {
        return L10n.format(t, [String(n)])
    }
    return "\(n) " + (n == 1 ? one : many)
}
