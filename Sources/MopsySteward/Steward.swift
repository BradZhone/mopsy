import Foundation
import MopsyKit
import MopsyMCP
import MopsyPlugins
#if canImport(Security)
import Security
#endif
import MopsyCore

/// The built-in assistant: the user's own model, given Mopsy's MCP tools plus a small memory. It acts as an agent
/// (`ActionOrigin.agent("Mopsy assistant")`), so it can only do what `agentAutonomy` allows; anything more becomes a
/// request the user approves in the menu bar, exactly like an external agent's.
public final class Steward {
    public static let agentName = "Mopsy assistant"
    public let mcp: MCPServer
    public let memory: SharedList<Memory>
    let usage: SharedList<Usage>
    let settings: () -> Settings
    let client: (Settings) -> LLMClient?
    public static let maxRounds = 10

    /// One thing the assistant learned and keeps across conversations. The user can read and delete every entry.
    public struct Memory: Codable, Identifiable, Equatable {
        public let id: String
        public let text: String
        public let at: Date
        public init(text: String, at: Date = Date()) { id = "mem-" + UUID().uuidString.prefix(8).lowercased(); self.text = text; self.at = at }
    }

    struct Usage: Codable { let day: String; var tokens: Int }

    public struct Answer: Equatable {
        public let text: String
        /// Tool calls made along the way, for the transcript ("list_resources", "request_action …").
        public var steps: [String] { trail.map { $0.tool + ($0.detail.isEmpty ? "" : " " + $0.detail) } }
        public let trail: [Step]
        /// What it recommends the user do, as buttons.
        public let suggestions: [SuggestedAction]
        public let tokens: Int
        public init(text: String, trail: [Step] = [], suggestions: [SuggestedAction] = [], tokens: Int) {
            self.text = text; self.trail = trail; self.suggestions = suggestions; self.tokens = tokens
        }
    }

    public init(mcp: MCPServer = MCPServer(client: Steward.agentName), settings: @escaping () -> Settings = { Settings.load() },
                memoryURL: URL? = Paths.supportDir.appendingPathComponent("assistant-memory.json"),
                usageURL: URL? = Paths.supportDir.appendingPathComponent("assistant-usage.json"),
                client: ((Settings) -> LLMClient?)? = nil) {
        self.mcp = mcp
        self.settings = settings
        memory = SharedList(url: memoryURL)
        usage = SharedList(url: usageURL)
        self.client = client ?? { s in
            guard let f = LLMFormat(rawValue: s.assistantFormat), !s.assistantModel.isEmpty else { return nil }
            return LLMClient.live(format: f, baseURL: s.assistantBaseURL, model: s.assistantModel, apiKey: Keychain.apiKey ?? "")
        }
    }

    // MARK: Conversation

    static let ownTools: [[String: Any]] = [
        MCPServer.tool("suggest_action", "Recommend an action to the user without doing it: it shows as a button they can press (with the usual confirmation). Use this for anything you think they should do; call it once per action, then mention it briefly in your answer.",
                       ["id": ["type": "string", "description": "Resource id from the briefing or list_resources"],
                        "action": ["type": "string", "description": "One of that resource's action ids"],
                        "reason": ["type": "string", "description": "Why, in a short sentence the user will see"]], required: ["id", "action"]),

        MCPServer.tool("remember", "Save a short fact about this user's machine or preferences for future conversations (e.g. \"cg-index runs every night and matters\"). Keep it under 200 characters.",
                       ["text": ["type": "string"]], required: ["text"]),
        MCPServer.tool("forget", "Delete a saved memory by id.", ["id": ["type": "string"]], required: ["id"]),
        MCPServer.tool("message_agent", "Send a message to one running AI agent session (an ai-agents resource from the briefing), e.g. to ask it to hold off heavy work or to tell it there is room again. It reaches the agent with its next Mopsy hook or tool reply. Use it when the user asks you to talk to an agent, or to coordinate agents competing for memory.",
                       ["session": ["type": "string", "description": "The ai-agents resource id"], "text": ["type": "string", "description": "What to tell it, in one or two sentences"]],
                       required: ["session", "text"]),
    ]

    #if os(macOS)
    static let machine = "Mac", approvals = "the Mopsy menu bar"
    #elseif os(Windows)
    static let machine = "Windows PC", approvals = "Mopsy's tray icon (mopsy tray)"
    #else
    static let machine = "Linux machine", approvals = "Mopsy's tray icon (mopsy tray), or the panel (mopsy panel) on a server"
    #endif

    func systemPrompt(_ s: Settings, briefing: String? = nil) -> String {
        let mems = memory.all.map { "- [\($0.id)] \($0.text)" }.joined(separator: "\n")
        let lang = "Reply in \(L10n.current.englishName)."
        let autonomy = ["only look; every action needs the user's approval",
                        "pause tasks and unload local models on your own; anything else needs approval",
                        "also end leftovers and stop services on your own; destructive actions always need approval"][min(max(s.agentAutonomy, 0), 2)]
        return """
        You are Mopsy's assistant, running on the user's \(Self.machine). Mopsy shows why the computer is slow (memory, swap, paging) \
        and safely cleans up leftover processes. You are a calm, concrete resource steward: say what is going on, what matters, \
        and what to do about it.
        - The briefing below is the machine right now. Answer from it when it is enough; call tools only for more detail \
        (explain, list_resources with a plugin) or after something changed. Never guess numbers.
        - Recommend actions with suggest_action (they become buttons for the user) instead of only describing them. \
        Use request_action only when the user asked you to do something, or for steps you may take on your own: you may \(autonomy). \
        When request_action returns "pending", say it is waiting for their approval in \(Self.approvals). Never claim \
        something was done unless the tool said so.
        - Prefer reversible steps (pause, unload) over ending things. Running tasks the user started are not leftovers; \
        apps they have open are theirs to quit.
        - Lead with the answer in a sentence or two, then a short Markdown list if it helps. Use the names the user sees \
        (the resource titles), not ids. \(lang)
        \(s.assistantNotes.isEmpty ? "" : "The user's standing instructions:\n" + s.assistantNotes + "\n")\
        \(mems.isEmpty ? "" : "What you remember about this user:\n" + mems + "\n")\
        \(briefing.map { "Briefing (collected just now):\n" + $0 } ?? "")
        """
    }

    /// The briefing as compact JSON, redacted like every tool result.
    func briefingText() -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: mcp.briefing(), options: [.sortedKeys]) else { return "" }
        return Redactor.redact(String(decoding: data, as: UTF8.self))
    }

    /// Runs one request (a question from the user, or an automatic trigger) to completion. `history` is the
    /// conversation so far; `onStep` hears each tool call as it starts; `isCancelled` is checked between rounds.
    /// `onText` hears the current round's text as it streams in ("" when a new round starts).
    public func ask(_ question: String, history: [ChatMessage] = [], onStep: ((Step) -> Void)? = nil,
                    onText: ((String) -> Void)? = nil, isCancelled: () -> Bool = { false }) throws -> Answer {
        let s = settings()
        #if os(macOS)
        guard s.assistantEnabled else { throw LLMError(tr("助手没有开启。在设置 → AI 里接入你自己的模型。", "The assistant is off. Connect your own model in Settings → AI.")) }
        #else
        guard s.assistantEnabled else { throw LLMError(tr("助手没有开启。用 mopsy config 接入你自己的模型：assistant.base-url、assistant.model、assistant.enabled on，Key 用 mopsy ask --set-key 保存。", "The assistant is off. Connect your own model with mopsy config: assistant.base-url, assistant.model, then assistant.enabled on; store the key with mopsy ask --set-key.")) }
        #endif
        guard let llm = client(s) else { throw LLMError(tr("还没有配置模型。", "No model is configured yet.")) }
        guard tokensLeft(s) > 0 else {
            return Answer(text: tr("今天的 token 预算已经用完，明天再继续，或在设置里调高（命令行：mopsy config assistant.daily-tokens 1m）。", "Today’s token budget is spent. Try again tomorrow, or raise it in Settings (or: mopsy config assistant.daily-tokens 1m)."), tokens: 0)
        }
        onStep?(Step(tool: "briefing", detail: ""))
        let system = systemPrompt(s, briefing: briefingText())
        let tools = MCPServer.tools + Self.ownTools
        var messages = history + [ChatMessage(role: .user, text: question)]
        var trail: [Step] = [], suggestions: [SuggestedAction] = [], spent = 0
        for _ in 0..<Self.maxRounds {
            if isCancelled() { return Answer(text: tr("已停止。", "Stopped."), trail: trail, suggestions: suggestions, tokens: spent) }
            guard tokensLeft(s) > 0 else {
                return Answer(text: tr("今天的 token 预算已经用完，明天再继续，或在设置里调高（命令行：mopsy config assistant.daily-tokens 1m）。", "Today’s token budget is spent. Try again tomorrow, or raise it in Settings (or: mopsy config assistant.daily-tokens 1m)."), trail: trail, suggestions: suggestions, tokens: spent)
            }
            onText?("")
            let reply = try llm.send(system: system, messages: messages, tools: tools, onText: onText)
            spent += reply.tokens
            record(tokens: reply.tokens)
            messages.append(ChatMessage(role: .assistant, text: reply.text, toolCalls: reply.toolCalls))
            if reply.toolCalls.isEmpty { return Answer(text: reply.text, trail: trail, suggestions: suggestions, tokens: spent) }
            for call in reply.toolCalls {
                let step = Step(tool: call.name, detail: Self.shortArguments(call.arguments))
                trail.append(step)
                onStep?(step)
                if call.name == "suggest_action" {
                    let (result, suggestion) = suggest(call)
                    if let suggestion, !suggestions.contains(where: { $0.id == suggestion.id }) { suggestions.append(suggestion) }
                    messages.append(ChatMessage(role: .tool, text: result, toolCallID: call.id))
                } else {
                    messages.append(ChatMessage(role: .tool, text: Redactor.redact(run(call)), toolCallID: call.id))
                }
            }
        }
        return Answer(text: tr("我查了很多步还没得出结论，先停在这里。", "I took many steps without reaching an answer, so I stopped here."), trail: trail, suggestions: suggestions, tokens: spent)
    }

    /// `{"plugin":"leftovers"}` → `plugin: leftovers`, cut to fit one line.
    static func shortArguments(_ json: String) -> String {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any], !o.isEmpty else { return "" }
        let text = o.keys.sorted().map { "\($0): \(o[$0]!)" }.joined(separator: ", ")
        return text.count > 120 ? String(text.prefix(119)) + "…" : text
    }

    /// Turns a suggest_action call into a button, if the resource still offers that action.
    func suggest(_ call: ToolCall) -> (String, SuggestedAction?) {
        let args = (try? JSONSerialization.jsonObject(with: Data(call.arguments.utf8)) as? [String: Any]) ?? [:]
        guard let id = args["id"] as? String, let action = args["action"] as? String else { return (#"{"error":"id and action are required"}"#, nil) }
        guard let (r, a) = mcp.offered(id, action) else {
            return (#"{"error":"That resource or action isn't available; check the briefing or list_resources."}"#, nil)
        }
        let s = SuggestedAction(resourceID: r.id, action: a.id, title: r.title, actionTitle: a.title,
                                reason: (args["reason"] as? String) ?? "", risk: a.risk.rawValue, memory: r.cost.memory)
        return (#"{"shown":true}"#, s)
    }

    /// Runs one tool and returns its JSON (or an error message) for the model.
    func run(_ call: ToolCall) -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(call.arguments.utf8)) as? [String: Any]) ?? [:]
        switch call.name {
        case "remember":
            guard let text = (args["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return #"{"error":"text is required"}"# }
            let m = Memory(text: String(text.prefix(200)))
            memory.update { $0.append(m); if $0.count > 50 { $0.removeFirst($0.count - 50) } }
            return #"{"saved":true,"id":"\#(m.id)"}"#
        case "message_agent":
            guard var session = args["session"] as? String, let text = (args["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return #"{"error":"session and text are required"}"#
            }
            if session.hasPrefix(AgentsPlugin.id + ":") { session = String(session.dropFirst(AgentsPlugin.id.count + 1)) }
            let r = mcp.offered(AgentsPlugin.id + ":" + session, "end")?.resource
            guard r != nil else { return #"{"error":"No such agent session; check the briefing."}"# }
            Self.tell(session: session, name: r?.title ?? session, text: text, from: Self.agentName)
            return #"{"sent":true,"delivery":"with the agent's next Mopsy hook or tool reply"}"#
        case "forget":
            let id = args["id"] as? String ?? ""
            let removed = memory.update { items -> Bool in let n = items.count; items.removeAll { $0.id == id }; return items.count != n }
            return #"{"deleted":\#(removed)}"#
        default:
            do {
                let result = try mcp.call(call.name, args)
                let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
                return String(decoding: data, as: UTF8.self)
            } catch let e as MCPServer.ToolError {
                return #"{"error":"\#(e.message.replacingOccurrences(of: "\"", with: "'"))"}"#
            } catch {
                return #"{"error":"tool failed"}"#
            }
        }
    }

    /// Leaves `text` for agent session `session` and notes it in the coordination log.
    public static func tell(session: String, name: String, text: String, from: String,
                            messages: AgentMessageStore = AgentMessageStore(), log: StewardLog = StewardLog()) {
        messages.post((from == agentName ? "Mopsy: " : "From \(from), via Mopsy: ") + text, to: session)
        let ref = AgentSessionRef(id: session, agent: name, pid: pid_t(session.split(separator: "@").first ?? "") ?? 0, folder: "")
        log.add(StewardEvent(kind: .message, session: ref, summary: tr("给 \(name)：\(text)", "To \(name): \(text)")))
    }

    // MARK: Budget

    static func today(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }

    public func tokensUsedToday() -> Int { usage.all.first { $0.day == Self.today() }?.tokens ?? 0 }
    func tokensLeft(_ s: Settings) -> Int { s.assistantDailyTokens <= 0 ? .max : s.assistantDailyTokens - tokensUsedToday() }

    /// "500k", "1.5M", or "不限制" for 0.
    public static func tokenLabel(_ n: Int) -> String {
        if n <= 0 { return tr("不限制", "no limit") }
        if n >= 1_000_000 {
            let m = Double(n) / 1_000_000
            return (m == m.rounded() ? String(Int(m)) : String(format: "%.1f", m)) + "M"
        }
        return n >= 1000 ? "\(n / 1000)k" : String(n)
    }

    /// Parses what a person types for a budget: 500000, 500k, 1.5m, 2M, or 0 / unlimited / 不限 for no limit.
    public static func parseTokens(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "_", with: "")
        if ["0", "unlimited", "none", "off", "no-limit", "不限", "不限制"].contains(t) { return 0 }
        var scale = 1.0, digits = Substring(t)
        if t.hasSuffix("k") { scale = 1_000; digits = t.dropLast() } else if t.hasSuffix("m") { scale = 1_000_000; digits = t.dropLast() }
        guard let v = Double(digits), v > 0, v * scale <= 1e12 else { return nil }
        return Int((v * scale).rounded())
    }
    func record(tokens: Int) {
        let day = Self.today()
        usage.update { items in
            items.removeAll { $0.day != day }
            if items.isEmpty { items.append(Usage(day: day, tokens: 0)) }
            items[0].tokens += tokens
        }
    }

    /// A one-line request that checks the endpoint, model and key without using tools.
    public func testConnection() throws -> String {
        let s = settings()
        guard let llm = client(s) else { throw LLMError(tr("请先填写模型名。", "Enter a model name first.")) }
        let reply = try llm.send(system: "Reply with the single word OK.", messages: [ChatMessage(role: .user, text: "ping")], tools: [])
        record(tokens: reply.tokens)
        return reply.text.isEmpty ? "OK" : reply.text
    }
}

/// Keeps machine details that don't help the model, and might be private, out of what is sent:
/// the home folder, user names in paths, tokens, keys and e-mail addresses.
public enum Redactor {
    static let patterns: [(NSRegularExpression, String)] = [
        (#"(sk|pk|rk|ghp|gho|ghu|ghs|github_pat|xox[abprs]|glpat|AKIA)[-_A-Za-z0-9]{12,}"#, "<secret>"),
        (#"(?i)(bearer|token|api[_-]?key|secret|password|passwd)(["'=: ]+)[^\s"',]{6,}"#, "$1$2<secret>"),
        (#"\b[A-Fa-f0-9]{40,}\b"#, "<hex>"),
        (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "<email>"),
        (#"/Users/[^/\s"]+"#, "~"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    public static func redact(_ s: String) -> String {
        var out = s.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        for (re, template) in patterns {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: template)
        }
        return out
    }
}

/// The assistant's API key: the login Keychain on macOS, an owner-only file under ~/.config/mopsy on Linux and
/// %APPDATA%\\Mopsy on Windows.
public enum Keychain {
    static let service = "io.github.bradzhone.mopsy.assistant"

    /// `MOPSY_LLM_KEY` in the environment wins, so the CLI can run without a Keychain prompt.
    public static var apiKey: String? {
        if let env = ProcessInfo.processInfo.environment["MOPSY_LLM_KEY"], !env.isEmpty { return env }
        #if canImport(Security)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
        #else
        return (try? String(contentsOfFile: keyFile, encoding: .utf8)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        #endif
    }

    #if !canImport(Security)
    public static var keyFile: String {
        #if os(Windows)
        return Paths.supportDir.appendingPathComponent("assistant-key").path
        #else
        return (ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? NSHomeDirectory() + "/.config") + "/mopsy/assistant-key"
        #endif
    }
    #endif

    /// Saves (or with an empty key, deletes) the key.
    @discardableResult
    public static func setAPIKey(_ key: String) -> Bool {
        #if canImport(Security)
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(base as CFDictionary)
        guard !key.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(key.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        #else
        guard !key.isEmpty else { try? FileManager.default.removeItem(atPath: keyFile); return true }
        let dir = (keyFile as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard FileManager.default.createFile(atPath: keyFile, contents: Data(key.utf8), attributes: [.posixPermissions: 0o600]) else { return false }
        return true
        #endif
    }

    /// Whether a key is saved. On macOS this asks for the item's attributes only: reading the secret itself can raise
    /// a Keychain prompt (after every update of an ad-hoc signed app), which settings pages shouldn't trigger.
    public static var hasKey: Bool {
        if let env = ProcessInfo.processInfo.environment["MOPSY_LLM_KEY"], !env.isEmpty { return true }
        #if canImport(Security)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
        #else
        return apiKey != nil
        #endif
    }
}
