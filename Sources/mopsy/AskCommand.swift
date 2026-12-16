import Foundation
import MopsySteward
import MopsyCore

/// `mopsy ask "why is it slow?"`: a question to the built-in assistant, with the user's own model. It is saved with
/// the app's conversations; `--continue` (`-c`) asks in the latest one, with its context.
/// `mopsy ask` alone, in a terminal: a conversation, one question after another (`/new`, `/do N`, `/quit`).
/// `mopsy ask --set-key`: store the API key, read from stdin so it never lands in shell history or `ps`.
enum AskCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "ask" else { return nil }
        if args.contains("--set-key") { return setKey() }
        let question = args.dropFirst().filter { !$0.hasPrefix("-") }.joined(separator: " ")
        let interactive = question.isEmpty && isatty(STDIN_FILENO) != 0 && isatty(STDOUT_FILENO) != 0
        guard !question.isEmpty || interactive else { print(tr("用法：mopsy ask \"问题\"", "Usage: mopsy ask \"question\"")); return 2 }
        #if os(macOS)
        // Reading the Keychain can raise an approval dialog; without a word here the command just seems to hang.
        if isatty(STDERR_FILENO) != 0, ProcessInfo.processInfo.environment["MOPSY_LLM_KEY"] == nil {
            fputs(tr("（如果弹出钥匙串授权，点「始终允许」）\n", "(If a Keychain prompt appears, choose “Always Allow”.)\n"), stderr)
        }
        #endif
        let session = Session(steward: Steward(), store: ConversationStore(), showSteps: args.contains("--steps"))
        if args.contains("--continue") || args.contains("-c") { session.conversation = session.store.all.first }
        if !interactive { return session.ask(question) ? 0 : 1 }
        print(tr("和 Mopsy 助手对话。/new 新对话，/do 编号 执行建议，/quit 退出。", "Talking to the Mopsy assistant. /new starts over, /do N runs a suggestion, /quit leaves."))
        while true {
            print("\n> ", terminator: "")
            guard let line = readLine()?.trimmingCharacters(in: .whitespaces) else { print(); return 0 }
            switch line {
            case "": continue
            case "/quit", "/exit", "/q": return 0
            case "/new": session.conversation = nil; print(tr("（新对话）", "(new chat)")); continue
            default:
                if line.hasPrefix("/do ") { session.run(Int(line.dropFirst(4).trimmingCharacters(in: .whitespaces)) ?? 0); continue }
                _ = session.ask(line)
            }
        }
    }

    final class Session {
        let steward: Steward, store: ConversationStore, showSteps: Bool
        var conversation: Conversation?
        var suggestions: [SuggestedAction] = []
        let live = isatty(STDERR_FILENO) != 0

        init(steward: Steward, store: ConversationStore, showSteps: Bool) {
            self.steward = steward; self.store = store; self.showSteps = showSteps
        }

        func ask(_ q: String) -> Bool {
            let c = conversation ?? store.start(q)
            let history = c.history
            store.append(Turn(role: .user, text: q), to: c.id)
            // The answer streams to the terminal as it comes; piped, it is printed once at the end.
            var printed = 0
            let streaming = isatty(STDOUT_FILENO) != 0
            do {
                let a = try steward.ask(q, history: history, onStep: { [live, showSteps] step in
                    if printed > 0 { print(); printed = 0 }
                    if live || showSteps { fputs("  · " + step.label + (showSteps && !step.detail.isEmpty ? " (\(step.detail))" : "") + "\n", stderr) }
                }, onText: streaming ? { text in
                    if text.count < printed { printed = 0 }
                    print(String(text.dropFirst(printed)), terminator: "")
                    fflush(stdout)
                    printed = text.count
                } : nil)
                store.append(Turn(role: .assistant, text: a.text, steps: a.trail, suggestions: a.suggestions, tokens: a.tokens), to: c.id)
                conversation = store.get(c.id)
                if streaming && printed > 0 { print() } else { print(a.text) }
                suggestions = a.suggestions
                if !a.suggestions.isEmpty {
                    print(tr("\n建议（/do 编号 执行，或运行后面的命令）：", "\nSuggestions (/do N runs one, or use the command after it):"))
                    for (i, s) in a.suggestions.enumerated() {
                        let size = s.memory > 0 ? " · \(formatBytes(s.memory))" : ""
                        print("  \(i + 1). \(s.actionTitle) \(s.title)\(size)" + (s.reason.isEmpty ? "" : " — \(s.reason)"))
                        print("     mopsy act \(s.resourceID) \(s.action)" + (s.risk >= 2 ? " --yes" : ""))
                    }
                }
                return true
            } catch {
                store.append(Turn(role: .assistant, text: "", error: "\(error)"), to: c.id)
                conversation = store.get(c.id)
                fputs("\(error)\n", stderr)
                return false
            }
        }

        /// Runs suggestion `n` through `mopsy act`, which applies the same checks as the panel; anything above
        /// undoable is confirmed here first.
        func run(_ n: Int) {
            guard n >= 1, n <= suggestions.count else { print(tr("没有第 \(n) 条建议", "There is no suggestion \(n)")); return }
            let s = suggestions[n - 1]
            if s.risk >= 2 {
                print(tr("\(s.actionTitle)「\(s.title)」？[y/N] ", "\(s.actionTitle) “\(s.title)”? [y/N] "), terminator: "")
                guard (readLine() ?? "").trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("y") else { return }
            }
            let p = Process()
            p.executableURL = Bundle.main.executableURL
            p.arguments = ["act", s.resourceID, s.action, "--yes"]
            do { try p.run(); p.waitUntilExit() } catch { print(error) }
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
