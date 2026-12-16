import Foundation
import MopsyCore

/// `mopsy mcp install`: adds Mopsy to the MCP settings of the agents on this machine. Each agent keeps them in its own
/// place; where an agent has a command for it (Claude Code, Codex) that is used, otherwise its JSON or TOML file gets
/// one `mopsy` entry and keeps everything else. Only agents that are installed (their command or settings folder
/// exists) are touched.
public enum MCPInstall {
    public enum Method: Equatable {
        /// Run this command line (the agent's own `mcp add`).
        case command([String])
        /// Set `keyPath` + "mopsy" in a JSON file to `{command, args}` (plus `extra` fields).
        case json(path: String, keyPath: [String], extra: [String: String])
        /// Set a `[mcp_servers.mopsy]` table in Codex's config.toml.
        case codexTOML(path: String)
    }

    public struct Target: Equatable {
        public let id: String, name: String
        public let method: Method
    }

    /// Where each agent keeps MCP servers. `which` finds a command on PATH; `exists` checks a path.
    public static func targets(home: String, exe: String, which: (String) -> String?, exists: (String) -> Bool) -> [Target] {
        var out: [Target] = []
        if let claude = which("claude") {
            out.append(Target(id: "claude", name: "Claude Code", method: .command([claude, "mcp", "add", "--scope", "user", "mopsy", "--", exe, "mcp"])))
        }
        if let codex = which("codex") {
            out.append(Target(id: "codex", name: "Codex", method: .command([codex, "mcp", "add", "mopsy", "--", exe, "mcp"])))
        } else if exists(home + "/.codex") {
            out.append(Target(id: "codex", name: "Codex", method: .codexTOML(path: home + "/.codex/config.toml")))
        }
        let files: [(String, String, String, [String], [String: String])] = [
            ("cursor", "Cursor", "/.cursor/mcp.json", ["mcpServers"], [:]),
            ("windsurf", "Windsurf", "/.codeium/windsurf/mcp_config.json", ["mcpServers"], [:]),
            ("gemini", "Gemini CLI", "/.gemini/settings.json", ["mcpServers"], [:]),
            ("zcode", "ZCode", "/.zcode/cli/config.json", ["mcp", "servers"], ["type": "stdio"]),
        ]
        for (id, name, rel, keyPath, extra) in files where exists(home + ((rel as NSString).deletingLastPathComponent)) {
            out.append(Target(id: id, name: name, method: .json(path: home + rel, keyPath: keyPath, extra: extra)))
        }
        return out
    }

    /// `json` with `{command: exe, args: ["mcp"]}` at keyPath + "mopsy"; nil when it is already exactly that.
    /// Throws if the file isn't a JSON object, so a file we can't read is never replaced.
    public static func mergeJSON(_ data: Data?, keyPath: [String], extra: [String: String], exe: String) throws -> Data? {
        var root: [String: Any] = [:]
        if let data, !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw InstallError("not a JSON object") }
            root = o
        }
        var entry: [String: Any] = ["command": exe, "args": ["mcp"]]
        for (k, v) in extra { entry[k] = v }
        func set(_ dict: [String: Any], _ path: ArraySlice<String>) throws -> [String: Any]? {
            var d = dict
            guard let key = path.first else {
                if let old = d["mopsy"] as? [String: Any], NSDictionary(dictionary: old).isEqual(to: entry) { return nil }
                d["mopsy"] = entry
                return d
            }
            let inner = d[key] ?? [String: Any]()
            guard let innerDict = inner as? [String: Any] else { throw InstallError("\(key) is not an object") }
            guard let changed = try set(innerDict, path.dropFirst()) else { return nil }
            d[key] = changed
            return d
        }
        guard let changed = try set(root, keyPath[...]) else { return nil }
        return try JSONSerialization.data(withJSONObject: changed, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// config.toml with a `[mcp_servers.mopsy]` table for `exe` (replacing an older one); nil when it is already there.
    public static func mergeCodexTOML(_ text: String, exe: String) -> String? {
        let escaped = exe.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let table = "[mcp_servers.mopsy]\ncommand = \"\(escaped)\"\nargs = [\"mcp\"]\n"
        var lines = text.components(separatedBy: "\n")
        if let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[mcp_servers.mopsy]" }) {
            var end = start + 1
            while end < lines.count, !lines[end].trimmingCharacters(in: .whitespaces).hasPrefix("[") { end += 1 }
            let old = lines[start..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if old == table.trimmingCharacters(in: .whitespacesAndNewlines) { return nil }
            lines.replaceSubrange(start..<end, with: table.components(separatedBy: "\n"))
            return lines.joined(separator: "\n")
        }
        let base = text.isEmpty || text.hasSuffix("\n\n") ? text : text.hasSuffix("\n") ? text + "\n" : text + "\n\n"
        return base + table
    }

    // MARK: Hooks

    /// Where Claude Code and Codex keep hooks: `{"hooks": {"PreToolUse": [{"matcher": …, "hooks": [{"type": "command", …}]}]}}`.
    public static func hookFile(_ agent: String, home: String) -> String? {
        switch agent {
        case "claude": return home + "/.claude/settings.json"
        case "codex": return home + "/.codex/hooks.json"
        default: return nil
        }
    }

    /// The command line the agent runs, quoted for its shell.
    public static func hookCommand(exe: String, agent: String) -> String {
        (exe.contains(" ") ? "\"\(exe)\"" : exe) + " hook " + agent
    }

    /// Before shell commands (heavy ones may be held back), after them and on each prompt (Mopsy's messages reach
    /// the agent). Our entries are recognised by " hook <agent>" in the command and replaced, never duplicated.
    public static func mergeHooks(_ data: Data?, exe: String, agent: String, remove: Bool = false) throws -> Data? {
        var root: [String: Any] = [:]
        if let data, !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw InstallError("not a JSON object") }
            root = o
        }
        guard var hooks = (root["hooks"] ?? [String: Any]()) as? [String: Any] else { throw InstallError("hooks is not an object") }
        let command = hookCommand(exe: exe, agent: agent)
        let shell = agent == "codex" ? "^Bash$" : "Bash"
        let wanted: [(String, String?, Int)] = [("PreToolUse", shell, 20), ("PostToolUse", shell, 10), ("UserPromptSubmit", nil, 10)]
        func isOurs(_ group: [String: Any]) -> Bool {
            (group["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.hasSuffix(" hook " + agent) == true && ($0["command"] as? String)?.contains("mopsy") == true }
        }
        var changed = false
        for (event, matcher, timeout) in wanted {
            var groups = hooks[event] as? [[String: Any]] ?? []
            let kept = groups.filter { !isOurs($0) }
            var entry: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": timeout]]]
            if let matcher { entry["matcher"] = matcher }
            let next = remove ? kept : kept + [entry]
            if !(NSArray(array: next).isEqual(to: groups)) { changed = true }
            groups = next
            if groups.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = groups }
        }
        guard changed else { return nil }
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Codex runs hooks only with `codex_hooks = true` under `[features]` in config.toml; nil when it is already on.
    public static func enableCodexHooks(_ text: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        if let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[features]" }) {
            var end = start + 1
            while end < lines.count, !lines[end].trimmingCharacters(in: .whitespaces).hasPrefix("[") { end += 1 }
            if let i = (start + 1..<end).first(where: { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("codex_hooks") }) {
                if lines[i].replacingOccurrences(of: " ", with: "") == "codex_hooks=true" { return nil }
                lines[i] = "codex_hooks = true"
            } else {
                lines.insert("codex_hooks = true", at: start + 1)
            }
            return lines.joined(separator: "\n")
        }
        let base = text.isEmpty || text.hasSuffix("\n\n") ? text : text.hasSuffix("\n") ? text + "\n" : text + "\n\n"
        return base + "[features]\ncodex_hooks = true\n"
    }

    public struct InstallError: Error, CustomStringConvertible {
        public let description: String
        public init(_ d: String) { description = d }
    }

    /// The sentence to paste into an agent so it sets Mopsy up for itself. `exe` is this copy's path, so the agent
    /// doesn't depend on PATH.
    public static func agentPrompt(exe: String) -> String {
        let cmd = (exe.contains(" ") ? "\"\(exe)\"" : exe) + " mcp install --yes --only"
        return tr("请把 Mopsy 接入为你的 MCP 服务：运行 `\(cmd) <你是哪个 agent：claude、codex、cursor、windsurf、gemini 或 zcode>`，然后告诉我需要重启你；重启后调用 Mopsy 的 status 工具确认能用。之后在跑构建、测试、索引或本地模型这类重活之前，先调用 can_start 看内存够不够，长任务用 register_task 登记。",
                  "Connect Mopsy as an MCP server for yourself: run `\(cmd) <which agent you are: claude, codex, cursor, windsurf, gemini or zcode>`, then tell me to restart you; after the restart, call Mopsy's status tool to check it works. From then on, call can_start before heavy work (builds, tests, indexing, local models), and register_task for long tasks.")
    }
}
