#!/usr/bin/env swift
// Mopsy's translations.
//
//   swift scripts/l10n.swift extract   scan the sources for tr(…) / plural(…) / countNoun(…) and write
//                                       Localization/strings.json (English key → Chinese, English, where)
//   swift scripts/l10n.swift check     every language file: missing and stale keys, placeholders that don't match
//   swift scripts/l10n.swift build     compile Localization/<lang>.json into Sources/MopsyCore/Catalogs/Catalogs.swift
//
// Keys are the English text as the code builds it at runtime: each interpolation becomes %@ and a literal % is %%.
// A plural pair is "plural|one|many", translated with %@ for the number.
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let localization = root.appendingPathComponent("Localization")
let languages = ["zh-Hant", "ja", "ko", "es", "fr", "de", "pt-BR", "ru"]

struct Entry: Codable { var zh: String; var en: String; var at: [String] }

// MARK: Scanning Swift string literals

/// One literal as the program sees it at runtime: the text with %@ for each interpolation.
struct Literal { var key = ""; var text = "" }

final class Scanner {
    let s: [Character]
    var i = 0
    init(_ text: String) { s = Array(text) }

    var atEnd: Bool { i >= s.count }
    func peek(_ k: Int = 0) -> Character? { i + k < s.count ? s[i + k] : nil }
    func starts(_ t: String) -> Bool { Array(t).enumerated().allSatisfy { peek($0.offset) == $0.element } }
    func skipSpace() {
        while let c = peek() {
            if c.isWhitespace { i += 1 }
            else if starts("//") { while let d = peek(), d != "\n" { _ = d; i += 1 } }
            else if starts("/*") { i += 2; while !atEnd && !starts("*/") { i += 1 }; i += 2 }
            else { break }
        }
    }

    /// Parses a string literal at the cursor ("…", """…""" or #"…"#). Nil if there isn't one.
    func literal() -> Literal? {
        var hashes = 0
        let start = i
        while peek(hashes) == "#" { hashes += 1 }
        i += hashes
        guard peek() == "\"" else { i = start; return nil }
        let multi = starts("\"\"\"")
        i += multi ? 3 : 1
        let close = (multi ? "\"\"\"" : "\"") + String(repeating: "#", count: hashes)
        let escape = "\\" + String(repeating: "#", count: hashes)
        var raw: [(isLiteral: Bool, text: String)] = []  // literal pieces and interpolation markers
        var piece = ""
        while !atEnd {
            if starts(close) { i += close.count; break }
            if starts(escape) {
                i += escape.count
                guard let c = peek() else { break }
                i += 1
                switch c {
                case "n": piece += "\n"
                case "t": piece += "\t"
                case "r": piece += "\r"
                case "0": piece += "\0"
                case "\"": piece += "\""
                case "'": piece += "'"
                case "\\": piece += "\\"
                case "u":
                    // \u{XXXX}
                    i += 1
                    var hex = ""
                    while let d = peek(), d != "}" { hex.append(d); i += 1 }
                    i += 1
                    if let v = UInt32(hex, radix: 16), let u = Unicode.Scalar(v) { piece.unicodeScalars.append(u) }
                case "(":
                    raw.append((true, piece)); piece = ""
                    skipExpression(until: ")")
                    i += 1
                    raw.append((false, ""))
                case "\n" where multi:
                    // a line continuation
                    while let d = peek(), d == " " || d == "\t" { _ = d; i += 1 }
                default: piece.append(c)
                }
                continue
            }
            piece.append(s[i]); i += 1
        }
        raw.append((true, piece))
        var lit = Literal()
        var pieces = raw
        if multi { pieces = dedent(pieces) }
        for p in pieces {
            if p.isLiteral { lit.key += p.text.replacingOccurrences(of: "%", with: "%%"); lit.text += p.text }
            else { lit.key += "%@"; lit.text += "%@" }
        }
        return lit
    }

    /// Multi-line literals drop the first newline, the last line's indentation from every line, and the final newline.
    func dedent(_ pieces: [(isLiteral: Bool, text: String)]) -> [(isLiteral: Bool, text: String)] {
        let joined = pieces.map { $0.isLiteral ? $0.text : "\u{1}" }.joined()
        var lines = joined.components(separatedBy: "\n")
        guard lines.count >= 2 else { return pieces }
        lines.removeFirst()
        let indent = lines.last!.prefix { $0 == " " || $0 == "\t" }.count
        lines.removeLast()
        let body = lines.map { String($0.dropFirst(min(indent, $0.prefix { $0 == " " || $0 == "\t" }.count))) }.joined(separator: "\n")
        return body.components(separatedBy: "\u{1}").enumerated().flatMap { n, t in n == 0 ? [(true, t)] : [(false, ""), (true, t)] }
    }

    /// Skips an expression up to an unnested `until` (not consumed), stepping over nested brackets and literals.
    func skipExpression(until: Character, alsoStopAt stop: Character? = nil) {
        var depth = 0
        while let c = peek() {
            if depth == 0 && (c == until || c == stop) { return }
            if c == "\"" || (c == "#" && (peek(1) == "\"" || peek(1) == "#")) { _ = literal(); continue }
            if c == "(" || c == "[" || c == "{" { depth += 1 }
            if c == ")" || c == "]" || c == "}" { depth -= 1; if depth < 0 { return } }
            i += 1
        }
    }
}

func isIdentifierChar(_ c: Character?) -> Bool { guard let c else { return false }; return c.isLetter || c.isNumber || c == "_" || c == "." }

func extract() throws {
    var entries: [String: Entry] = [:]
    var dynamic: [String] = []
    let dirs = ["Sources", "desktop/Sources"].map { root.appendingPathComponent($0) }
    for dir in dirs {
        guard let walker = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { continue }
        for case let url as URL in walker where url.pathExtension == "swift" && !url.path.contains("/Catalogs/") {
            let text = try String(contentsOf: url, encoding: .utf8)
            let rel = url.path.replacingOccurrences(of: root.path + "/", with: "")
            let sc = Scanner(text)
            func line() -> Int { sc.s[0..<min(sc.i, sc.s.count)].filter { $0 == "\n" }.count + 1 }
            func add(_ key: String, zh: String, en: String, _ where_: String) {
                if var e = entries[key] { if !e.at.contains(where_) { e.at.append(where_) }; entries[key] = e }
                else { entries[key] = Entry(zh: zh, en: en, at: [where_]) }
            }
            // Every call site, including those inside other strings' interpolations ("\\(plural(n, …))").
            while !sc.atEnd {
                let before = sc.i > 0 ? sc.s[sc.i - 1] : nil
                for fn in ["tr(", "plural(", "countNoun("] where sc.starts(fn) && !isIdentifierChar(before) {
                    let at = "\(rel):\(line())"
                    let resume = sc.i + fn.count - 1
                    sc.i += fn.count
                    if fn == "tr(" {
                        sc.skipSpace()
                        let zh = sc.literal()
                        sc.skipSpace()
                        guard zh != nil, sc.peek() == "," else { dynamic.append(at); sc.i = resume; break }
                        sc.i += 1; sc.skipSpace()
                        let en = sc.literal()
                        sc.skipSpace()
                        guard let zh, let en, sc.peek() == ")" else { dynamic.append(at); sc.i = resume; break }
                        add(en.key, zh: zh.text, en: en.text, at)
                    } else {
                        sc.skipExpression(until: ",")
                        sc.i += 1; sc.skipSpace()
                        guard let one = sc.literal() else { dynamic.append(at); sc.i = resume; break }
                        sc.skipSpace()
                        var many = Literal(key: one.key + "s", text: one.text + "s")
                        if sc.peek() == "," { sc.i += 1; sc.skipSpace(); if let m = sc.literal() { many = m } }
                        add("plural|\(one.text)|\(many.text)", zh: "", en: "%@ \(one.text) / %@ \(many.text)", at)
                    }
                    sc.i = resume
                    break
                }
                sc.i += 1
            }
        }
    }
    try FileManager.default.createDirectory(at: localization, withIntermediateDirectories: true)
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try enc.encode(entries).write(to: localization.appendingPathComponent("strings.json"))
    print("\(entries.count) strings → Localization/strings.json")
    if !dynamic.isEmpty {
        print("\(dynamic.count) calls aren't two plain literals (not translatable by key):")
        for d in dynamic { print("  " + d) }
    }
}

// MARK: Checking and building

func placeholders(_ s: String) -> [String] {
    // %@ in order, %N$@ by position, normalised to positions; {N} (the web panel's) as is.
    var out: [String] = [], next = 1
    let chars = Array(s)
    var i = 0
    while i < chars.count {
        if chars[i] == "%", i + 1 < chars.count {
            if chars[i + 1] == "%" { i += 2; continue }
            if chars[i + 1] == "@" { out.append("\(next)"); next += 1; i += 2; continue }
            var j = i + 1, digits = ""
            while j < chars.count, chars[j].isNumber { digits.append(chars[j]); j += 1 }
            if !digits.isEmpty, j + 1 < chars.count, chars[j] == "$", chars[j + 1] == "@" { out.append(digits); i = j + 2; continue }
        }
        if chars[i] == "{", i + 2 < chars.count, chars[i + 1].isNumber, chars[i + 2] == "}" { out.append("{\(chars[i + 1])}") }
        i += 1
    }
    return out.sorted()
}

func loadStrings() throws -> [String: Entry] {
    try JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: localization.appendingPathComponent("strings.json")))
}

func loadCatalog(_ lang: String) -> [String: String] {
    (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: localization.appendingPathComponent("\(lang).json")))) ?? [:]
}

func check() throws -> Int32 {
    let strings = try loadStrings()
    var bad = 0
    for lang in languages {
        let cat = loadCatalog(lang)
        let missing = strings.keys.filter { cat[$0] == nil }
        let stale = cat.keys.filter { strings[$0] == nil }
        var mismatched: [String] = []
        for (k, v) in cat where strings[k] != nil {
            let want = k.hasPrefix("plural|") ? ["1"] : placeholders(k)
            if placeholders(v) != want { mismatched.append(k) }
        }
        bad += mismatched.count
        print("\(lang): \(cat.count - stale.count)/\(strings.count) translated, \(missing.count) missing, \(stale.count) stale, \(mismatched.count) with wrong placeholders")
        for k in mismatched.prefix(10) { print("  ✗ \(k.prefix(80)) → \(cat[k]!.prefix(80))") }
    }
    return bad == 0 ? 0 : 1
}

func build() throws {
    let strings = try loadStrings()
    var cases = ""
    for lang in languages {
        // Only current keys with matching placeholders: a stale or broken entry falls back to English.
        let cat = loadCatalog(lang).filter { k, v in strings[k] != nil && placeholders(v) == (k.hasPrefix("plural|") ? ["1"] : placeholders(k)) }
        guard !cat.isEmpty else { continue }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = String(decoding: try enc.encode(cat), as: UTF8.self)
        precondition(!json.contains("\"####"), "delimiter clash")
        cases += "        case .\(caseName(lang)): return ####\"\(json)\"####\n"
    }
    let out = """
    // Generated by scripts/l10n.swift from Localization/*.json. Edit the JSON files, then run `swift scripts/l10n.swift build`.

    /// Translations of the English text, one JSON object per language, compiled in so the CLI stays a single file.
    public enum L10nCatalogs {
        public static func json(_ lang: Language) -> String? {
            switch lang {
    \(cases)        default: return nil
            }
        }
    }

    """
    try out.write(to: root.appendingPathComponent("Sources/MopsyCore/Catalogs/Catalogs.swift"), atomically: true, encoding: .utf8)
    print("built Sources/MopsyCore/Catalogs/Catalogs.swift")
}

func caseName(_ lang: String) -> String { ["zh-Hant": "zhHant", "pt-BR": "ptBR"][lang] ?? lang }

switch CommandLine.arguments.dropFirst().first {
case "extract": try extract()
case "check": exit(try check())
case "build": try build()
default: print("usage: swift scripts/l10n.swift extract|check|build"); exit(2)
}
