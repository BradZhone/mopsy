import Foundation
import Testing
@testable import MopsyCore

@Suite(.serialized) struct L10nTests {
    @Test func keysAreTheEnglishTemplate() {
        let name = "vitest", n = 3
        let t: L10nText = "Stopped \(name) and \(n) others, 100% sure"
        #expect(t.key == "Stopped %@ and %@ others, 100%% sure")
        #expect(t.text == "Stopped vitest and 3 others, 100% sure")
        #expect(t.args == ["vitest", "3"])
    }

    @Test func templatesFillInOrderOrByPosition() {
        #expect(L10n.format("Arrêté %@ et %@", ["a", "b"]) == "Arrêté a et b")
        #expect(L10n.format("%2$@ を %1$@ 個", ["3", "vitest"]) == "vitest を 3 個")
        #expect(L10n.format("100%% %@", ["x"]) == "100% x")
        #expect(L10n.format("%@ %@", ["only one"]) == "only one ")
    }

    @Test func systemLanguagesMapToWhatMopsySpeaks() {
        #expect(Language.matching("zh-Hant-TW") == .zhHant && Language.matching("zh_TW.UTF-8") == .zhHant && Language.matching("zh-HK") == .zhHant)
        #expect(Language.matching("zh-Hans-CN") == .zh && Language.matching("zh_CN.UTF-8") == .zh && Language.matching("zh") == .zh)
        #expect(Language.matching("ja-JP") == .ja && Language.matching("pt_PT") == .ptBR && Language.matching("de_AT.UTF-8") == .de)
        #expect(Language.matching("C.UTF-8") == nil && Language.matching("nl-NL") == nil && Language.matching("") == nil)
        #expect(L10n.detect(environment: [:], preferred: ["nl-NL", "fr-FR", "en"]) == .fr)
        #expect(L10n.detect(environment: [:], preferred: ["nl-NL"]) == .en)
        #expect(Language(code: "ja") == .ja && Language(code: "ko-KR") == .ko && Language(code: "system") == .system && Language(code: "xx") == nil)
    }

    #if os(Linux)
    @Test func linuxLocaleVariablesWin() {
        #expect(L10n.detect(environment: ["LANGUAGE": "ko:en", "LANG": "C.UTF-8"], preferred: ["en"]) == .ko)
        #expect(L10n.detect(environment: ["LC_ALL": "es_ES.UTF-8", "LANG": "de_DE.UTF-8"], preferred: ["en"]) == .es)
    }
    #endif

    @Test func otherLanguagesComeFromTheCatalogAndFallBack() {
        let before = L10n.language
        defer { L10n.language = before }
        L10n.language = .en
        #expect(tr("停止", "Stop") == "Stop")
        L10n.language = .zh
        #expect(tr("停止", "Stop") == "停止")
        // A sentence no catalog has: English, or Simplified Chinese for Traditional.
        L10n.language = .ja
        #expect(tr("一句没人翻译的话 \(1)", "A sentence nobody translated \(1)") == "A sentence nobody translated 1")
        L10n.language = .zhHant
        #expect(tr("一句没人翻译的话 \(1)", "A sentence nobody translated \(1)") == "一句没人翻译的话 1")
        L10n.language = .de
        #expect(plural(2, "frobnicator", "frobnicators") == "2 frobnicators")
    }

    /// The compiled catalogs only hold keys the code still uses, with the same placeholders: anything else would
    /// silently show English (or the wrong value in the wrong place).
    @Test func catalogsMatchTheSourceStrings() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Localization")
        let strings = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("strings.json"))) as? [String: Any] ?? [:]
        #expect(strings.count > 500)
        for lang in Language.allCases where ![.system, .en, .zh].contains(lang) {
            guard let json = L10nCatalogs.json(lang) else { continue }
            let cat = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String])
            for (k, v) in cat {
                #expect(strings[k] != nil, "\(lang.rawValue): stale key \(k)")
                let want = k.hasPrefix("plural|") ? 1 : k.components(separatedBy: "%@").count - 1
                let got = v.components(separatedBy: "%@").count - 1 + (v.range(of: #"%\d+\$@"#, options: .regularExpression) != nil ? 0 : 0)
                if !v.contains("$@") { #expect(got == want, "\(lang.rawValue): \(k) → \(v)") }
            }
        }
    }
}
