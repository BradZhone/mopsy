import Foundation
import MopsySteward
import MopsyCore

/// `mopsy ask "why is my Mac slow?"`: one question to the built-in assistant, with the user's own model.
/// `mopsy ask --set-key`: store the API key, read from stdin so it never lands in shell history or `ps`.
enum AskCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "ask" else { return nil }
        if args.contains("--set-key") { return setKey() }
        let question = args.dropFirst().filter { !$0.hasPrefix("--") }.joined(separator: " ")
        guard !question.isEmpty else { print(tr("用法：mopsy ask \"问题\"", "Usage: mopsy ask \"question\"")); return 2 }
        #if os(macOS)
        // Reading the Keychain can raise an approval dialog; without a word here the command just seems to hang.
        if isatty(STDERR_FILENO) != 0, ProcessInfo.processInfo.environment["MOPSY_LLM_KEY"] == nil {
            fputs(tr("（如果弹出钥匙串授权，点「始终允许」）\n", "(If a Keychain prompt appears, choose “Always Allow”.)\n"), stderr)
        }
        #endif
        do {
            let answer = try Steward().ask(question)
            if args.contains("--steps") { for s in answer.steps { print("  · " + s) } }
            print(answer.text)
            return 0
        } catch {
            fputs("\(error)\n", stderr)
            return 1
        }
    }

    private static func setKey() -> Int32 {
        let key: String
        if isatty(STDIN_FILENO) != 0 {
            let prompt = tr("粘贴 API Key 后回车（不会显示）：", "Paste the API key and press Return (it isn't shown): ")
            #if os(Windows)
            key = readSecretLine(prompt) ?? ""
            #else
            key = getpass(prompt).map { String(cString: $0) } ?? ""
            #endif
        } else {
            key = readLine(strippingNewline: true) ?? ""
        }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { fputs(tr("没有收到 Key\n", "No key received\n"), stderr); return 2 }
        guard Keychain.setAPIKey(trimmed) else { fputs(tr("保存失败\n", "Couldn’t save the key\n"), stderr); return 1 }
        #if os(macOS)
        print(tr("已保存到钥匙串", "Saved in the Keychain"))
        #elseif os(Windows)
        print(tr("已保存到 \(Keychain.keyFile)", "Saved to \(Keychain.keyFile)"))
        #else
        print(tr("已保存到 ~/.config/mopsy/assistant-key（仅自己可读）", "Saved to ~/.config/mopsy/assistant-key (readable only by you)"))
        #endif
        return 0
    }
}
