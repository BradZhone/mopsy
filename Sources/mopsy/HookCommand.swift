import Foundation
import MopsyCore
import MopsyKit
import MopsyMCP

/// `mopsy hook claude|codex`: what Claude Code and Codex run around their tools, once `mopsy mcp install` added it.
///
/// - Before a shell command: a heavy one (a build, a test run, containers, a local model) is checked against memory;
///   with memory nearly gone it is held back with the reason, or Mopsy makes room first, as set in `steward.mode`.
/// - After a command and on each prompt: the steward's messages for this session ("there is room again") reach it.
///
/// Anything unexpected lets the agent carry on: a hook must never break the tool it watches.
/// `mopsy hook remove` takes Mopsy's hooks out of both agents' settings again.
enum HookCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "hook" else { return nil }
        if args.dropFirst().first == "remove" { return remove() }
        // What goes to the agent is English (agents read it best); the coordination log follows the user's language.
        guard let o = (try? JSONSerialization.jsonObject(with: FileHandle.standardInput.readDataToEndOfFile())) as? [String: Any],
              let event = o["hook_event_name"] as? String else { return 0 }
        switch event {
        case "PreToolUse":
            // The quick way out first: most commands are not heavy, and this runs before every one of them.
            guard let command = (o["tool_input"] as? [String: Any])?["command"] as? String, HeavyCommand.match(command) != nil else { return 0 }
            let settings = Settings.load()
            let server = MCPServer(settings: { settings }, client: MCPServer.stewardName)
            let decision = server.gate(command, session: AgentSessionRef.find(), mode: settings.stewardMode,
                                       log: StewardLog(), messages: AgentMessageStore())
            if case .hold(let reason) = decision {
                emit(["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason]])
            }
            return 0
        case "PostToolUse", "UserPromptSubmit", "SessionStart":
            let messages = AgentMessageStore(), log = StewardLog()
            guard !messages.list.all.isEmpty || log.hasUnresolvedHolds, let session = AgentSessionRef.find() else { return 0 }
            MCPServer(client: MCPServer.stewardName).announceRoom(log: log, messages: messages)
            let pending = messages.take(for: session.id)
            guard !pending.isEmpty else { return 0 }
            emit(["hookSpecificOutput": ["hookEventName": event, "additionalContext": pending.map(\.text).joined(separator: "\n")]])
            return 0
        default:
            return 0
        }
    }

    static func emit(_ o: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: o) else { return }
        FileHandle.standardOutput.write(data)
    }

    static func remove() -> Int32 {
        var failed = false
        for agent in ["claude", "codex"] {
            guard let path = MCPInstall.hookFile(agent, home: MCPCommands.agentHome), FileManager.default.fileExists(atPath: path) else { continue }
            let data = FileManager.default.contents(atPath: path)
            do {
                guard let merged = try MCPInstall.mergeHooks(data, exe: MCPCommands.executable, agent: agent, remove: true) else { continue }
                try MCPCommands.write(merged, to: path, backup: data)
                print(tr("已从 \(path) 移除 Mopsy 的 hook", "Removed Mopsy's hooks from \(path)"))
            } catch {
                failed = true
                print("✗ \(path): \(error)")
            }
        }
        return failed ? 1 : 0
    }
}
