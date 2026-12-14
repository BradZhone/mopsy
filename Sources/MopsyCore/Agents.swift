#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation

/// An AI coding agent Mopsy can recognize, and how.
///
/// Markers checked 2026-12-14 against each tool's docs (Claude Code env-vars page, Codex sandbox docs, the agenthint
/// spec for the others). Agents set them in the environment of every command they run, so anything started by an
/// agent can be traced to it even after the agent itself has exited.
public struct AgentProfile {
    public let id: String
    public let name: String
    /// Executable names (argv[0] or the script name after `node`) of the agent's own long-lived process.
    public let executables: Set<String>
    /// argv[0] prefixes, for agents whose process renames itself (ZCode's host is `zcode-host-<label>`).
    public let argvPrefixes: [String]
    /// Environment variables an agent sets for the commands it starts.
    public let envMarkers: [String]
    /// The marker whose value names one session, when the agent provides one.
    public let sessionEnv: String?
}

public let agentProfiles: [AgentProfile] = [
    AgentProfile(id: "zcode", name: "ZCode", executables: ["zcode-cli"], argvPrefixes: ["zcode-host-"],
                 envMarkers: ["ZCODE_PROCESS_LABEL"], sessionEnv: "ZCODE_PROCESS_LABEL"),
    AgentProfile(id: "claude-code", name: "Claude Code", executables: ["claude"], argvPrefixes: [],
                 envMarkers: ["CLAUDECODE", "CLAUDE_CODE_CHILD_SESSION"], sessionEnv: nil),
    AgentProfile(id: "codex", name: "Codex", executables: ["codex"], argvPrefixes: [],
                 envMarkers: ["CODEX_THREAD_ID", "CODEX_SANDBOX"], sessionEnv: "CODEX_THREAD_ID"),
    AgentProfile(id: "gemini-cli", name: "Gemini CLI", executables: ["gemini"], argvPrefixes: [],
                 envMarkers: ["GEMINI_CLI"], sessionEnv: nil),
    AgentProfile(id: "cursor", name: "Cursor Agent", executables: ["cursor-agent"], argvPrefixes: [],
                 envMarkers: ["CURSOR_AGENT"], sessionEnv: nil),
    AgentProfile(id: "copilot", name: "Copilot CLI", executables: ["copilot"], argvPrefixes: [],
                 envMarkers: ["COPILOT_CLI", "COPILOT_AGENT"], sessionEnv: nil),
    AgentProfile(id: "opencode", name: "opencode", executables: ["opencode"], argvPrefixes: [],
                 envMarkers: ["OPENCODE", "OPENCODE_PID"], sessionEnv: "OPENCODE_PID"),
    AgentProfile(id: "amp", name: "Amp", executables: ["amp"], argvPrefixes: [],
                 envMarkers: ["AMP_CURRENT_THREAD_ID"], sessionEnv: "AMP_CURRENT_THREAD_ID"),
    AgentProfile(id: "windsurf", name: "Windsurf", executables: [], argvPrefixes: [],
                 envMarkers: ["WINDSURF_CASCADE_TERMINAL"], sessionEnv: nil),
    AgentProfile(id: "cline", name: "Cline", executables: [], argvPrefixes: [],
                 envMarkers: ["CLINE_ACTIVE"], sessionEnv: nil),
    AgentProfile(id: "roo", name: "Roo Code", executables: [], argvPrefixes: [],
                 envMarkers: ["ROO_ACTIVE"], sessionEnv: nil),
    AgentProfile(id: "aider", name: "Aider", executables: ["aider"], argvPrefixes: [],
                 envMarkers: [], sessionEnv: nil),
]

/// Which agent started this process, from the markers in its environment.
public struct AgentMark: Equatable {
    public let agent: String
    public let name: String
    /// The session it belongs to, when the agent names sessions (a label, a thread id, the agent's pid).
    public let session: String?
}

public func agentMark(_ p: Proc) -> AgentMark? {
    for a in agentProfiles where a.envMarkers.contains(where: { p.env[$0] != nil }) {
        return AgentMark(agent: a.id, name: a.name, session: a.sessionEnv.flatMap { p.env[$0] })
    }
    return nil
}

/// The agent whose own process this is (not a command it started), if any.
public func agentProfile(running p: Proc) -> AgentProfile? {
    let a0 = p.argv.first.map { ($0 as NSString).lastPathComponent } ?? p.name
    // `node /…/bin/claude` and friends: the script name says which agent it is.
    let script = isInterpreter(p.path) ? p.argv.dropFirst().first { !$0.hasPrefix("-") }.map { ($0 as NSString).lastPathComponent } : nil
    return agentProfiles.first { a in
        a.argvPrefixes.contains { p.argv.first?.hasPrefix($0) == true }
            || a.executables.contains(a0) || script.map(a.executables.contains) == true
    }
}

/// A running agent session: the agent's process and everything below it.
public struct AgentSession: Identifiable {
    public var id: String { root.identity.key }
    public let profile: AgentProfile
    public let root: Proc
    public let members: [Proc]
    /// What the session calls itself (ZCode's host label), when known.
    public let label: String?
    public var bytes: UInt64 { members.reduce(0) { $0 + $1.footprint } }
    /// One server is often two processes (`npm exec x-mcp` and the node it runs): only the outermost counts.
    public var mcpServers: Int {
        let matching = Set(members.filter { mcpRx.matches($0.commandLine) }.map(\.pid))
        return members.filter { matching.contains($0.pid) && !matching.contains($0.ppid) }.count
    }
}

/// Live agent sessions of `uid`, outermost process only (an agent that runs inside another agent's
/// terminal is counted once, under the outer one). `table` must be a `.full` snapshot.
public func agentSessions(_ table: ProcTable, uid: uid_t = getuid()) -> [AgentSession] {
    let mine = table.procs.values.filter { $0.uid == uid && !$0.isZombie }
    let roots = mine.compactMap { p in agentProfile(running: p).map { (p, $0) } }
    let rootPids = Set(roots.map(\.0.pid))
    var out: [AgentSession] = []
    for (p, profile) in roots {
        // Skip agent processes nested under another agent root (ZCode's zcode-cli children, a claude inside a claude).
        var parent = p.ppid, nested = false
        while parent > 1, let pp = table.procs[parent] {
            if rootPids.contains(pp.pid) { nested = true; break }
            parent = pp.ppid
        }
        if nested { continue }
        let members = table.tree(p.pid).compactMap { table.procs[$0] }
        let label = profile.argvPrefixes.lazy.compactMap { prefix -> String? in
            guard let a0 = p.argv.first?.trimmingCharacters(in: .whitespaces), a0.hasPrefix(prefix) else { return nil }
            return String(a0.dropFirst(prefix.count))
        }.first
        out.append(AgentSession(profile: profile, root: p, members: members, label: label))
    }
    return out.sorted { $0.bytes > $1.bytes }
}

/// Whether the session named by `mark` is still running, or nil when the agent gives no way to tell.
func sessionIsLive(_ mark: AgentMark, sessions: [AgentSession], isAlive: (pid_t) -> Bool) -> Bool? {
    guard let s = mark.session else { return nil }
    switch mark.agent {
    case "zcode": return sessions.contains { $0.profile.id == "zcode" && $0.label == s }
    case "opencode": return pid_t(s).map(isAlive)
    default: return nil
    }
}
