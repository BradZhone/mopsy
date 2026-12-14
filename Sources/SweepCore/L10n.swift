import Foundation

/// The interface language. Chinese and English ship side by side in the code (`tr("中文", "English")`) rather than
/// in string catalogs, which need Xcode to compile.
public enum Language: String, Codable, CaseIterable {
    /// Follow macOS: Chinese when the first preferred language is Chinese, English otherwise.
    case system, zh, en
}

public enum L10n {
    private static let lock = NSLock()
    private static var chosen: Language = .system

    /// Set by the app and the CLI from `Settings.language`. `MOPSY_LANG=zh|en` in the environment wins over it.
    public static var language: Language {
        get { lock.lock(); defer { lock.unlock() }; return chosen }
        set { lock.lock(); chosen = newValue; lock.unlock() }
    }

    public static var isChinese: Bool {
        if let env = envLanguage, env != .system {
            return env == .zh
        }
        switch language {
        case .zh: return true
        case .en: return false
        case .system: return systemIsChinese
        }
    }

    /// Read once: `tr` runs on every scan, and `ProcessInfo.environment` copies the whole environment each call.
    private static let envLanguage: Language? = ProcessInfo.processInfo.environment["MOPSY_LANG"].flatMap(Language.init(rawValue:))

    /// Test runs are pinned to Chinese (the language the tests were written against) unless MOPSY_LANG says otherwise.
    private static let systemIsChinese: Bool = {
        let name = ProcessInfo.processInfo.processName.lowercased()
        if name.contains("xctest") || name.contains("testing") || name.hasSuffix("packagetests") { return true }
        return Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
    }()
}

/// The Chinese or English text, by the current language. Interpolations work in both: `tr("运行 \(t)", "running \(t)")`.
@inline(__always)
public func tr(_ zh: @autoclosure () -> String, _ en: @autoclosure () -> String) -> String {
    L10n.isChinese ? zh() : en()
}

/// A value built from `tr(...)` text, built once per language: for tables (the rule catalog) that would otherwise
/// be rebuilt on every lookup, yet must follow a language change at runtime.
public final class Localized<Value> {
    private let make: () -> Value
    private let lock = NSLock()
    private var zh: Value?, en: Value?
    public init(_ make: @escaping () -> Value) { self.make = make }

    public var value: Value {
        let chinese = L10n.isChinese
        lock.lock(); defer { lock.unlock() }
        if let v = chinese ? zh : en { return v }
        let v = make()
        if chinese { zh = v } else { en = v }
        return v
    }
}

/// English count with the right noun form: `plural(1, "process", "processes")` is "1 process". Chinese needs none.
public func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) " + (n == 1 ? one : many) }
