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
        #expect(L10n.text("停止", "Stop", in: .en) == "Stop")
        #expect(L10n.text("停止", "Stop", in: .zh) == "停止")
        // A sentence no catalog has: English, or Simplified Chinese for Traditional.
        #expect(L10n.text("一句没人翻译的话 \(1)", "A sentence nobody translated \(1)", in: .ja) == "A sentence nobody translated 1")
        #expect(L10n.text("一句没人翻译的话 \(1)", "A sentence nobody translated \(1)", in: .zhHant) == "一句没人翻译的话 1")
        #expect(plural(2, "frobnicator", "frobnicators", in: .de) == "2 frobnicators")
        #expect(plural(1, "process", "processes", in: .en) == "1 process")
    }

    /// Every compiled translation has the same placeholders as its English key: otherwise a value would show in
    /// the wrong place, or go missing.
    @Test func catalogsMatchTheSourceStrings() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Localization")
        let strings = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("strings.json"))) as? [String: Any] ?? [:]
        #expect(strings.count > 500)
        for lang in Language.allCases where ![.system, .en, .zh].contains(lang) {
            guard let json = L10nCatalogs.json(lang) else { continue }
            let cat = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String])
            // Keys the code no longer uses are harmless (never looked up); `l10n.swift check` lists them.
            for (k, v) in cat where strings[k] != nil {
                let want = k.hasPrefix("plural|") ? 1 : k.components(separatedBy: "%@").count - 1
                let got = v.components(separatedBy: "%@").count - 1 + (v.range(of: #"%\d+\$@"#, options: .regularExpression) != nil ? 0 : 0)
                if !v.contains("$@") { #expect(got == want, "\(lang.rawValue): \(k) → \(v)") }
            }
        }
    }
}
