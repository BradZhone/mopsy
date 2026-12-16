import Foundation
import MopsyCore

// MARK: - Which agent session is talking

/// One agent session Mopsy can address: the agent's own process (Claude Code, Codex, ZCode…), found by walking up
/// from the process asking (its `mopsy mcp` server or a hook). Messages and coordination are kept per session.
public struct AgentSessionRef: Codable, Equatable, Hashable {
    /// The session process's identity (pid@start-time): unique, and never confused with a recycled pid.
    public let id: String
    public let agent: String
    public let pid: Int32
    /// The folder it was started in, to tell sessions of the same agent apart.
    public let folder: String

    public init(id: String, agent: String, pid: Int32, folder: String) {
        self.id = id; self.agent = agent; self.pid = pid; self.folder = folder
    }

    /// "Claude Code · storefront"
    public var name: String {
        let f = (folder as NSString).lastPathComponent
        return f.isEmpty || f == "/" ? agent : "\(agent) · \(f)"
    }

    /// The agent session above `pid` (an MCP server's or a hook's parents), nil when there is none. The outermost
    /// agent process counts, as in `agentSessions`: ZCode and others run agents inside agents, and messages are
    /// addressed to the session the user sees.
    public static func find(from pid: pid_t = getppid(), table: ProcTable = ProcTable.snapshot(.full)) -> AgentSessionRef? {
        var current = pid, hops = 0
        var found: AgentSessionRef?
        while current > 1, hops < 64, let p = table.procs[current] {
            if let profile = agentProfile(running: p) {
                found = AgentSessionRef(id: p.identity.key, agent: profile.name, pid: p.pid, folder: p.cwd)
            }
            current = p.ppid
            hops += 1
        }
        return found
    }
}

// MARK: - Messages for agents

/// Something Mopsy has to tell one agent session (or every one: `session` "*"). It reaches the agent with its next
/// Mopsy tool reply, its next hook, or right away over a Claude Code channel.
public struct AgentMessage: Codable, Identifiable, Equatable {
    public let id: String
    public let session: String
    public let text: String
    public let at: Date
    /// Sessions it has reached (a "*" message reaches each once).
    public var deliveredTo: [String]

    public init(session: String, text: String, at: Date = Date()) {
        id = "msg-" + UUID().uuidString.prefix(8).lowercased()
        self.session = session; self.text = text; self.at = at; deliveredTo = []
    }
}

public final class AgentMessageStore {
    /// Undelivered messages go stale: the situation they describe has changed by then.
    public static let keepFor: TimeInterval = 2 * 3600
    public let list: SharedList<AgentMessage>
    public init(url: URL? = Paths.supportDir.appendingPathComponent("agent-messages.json")) { list = SharedList(url: url) }

    public func post(_ text: String, to session: String, now: Date = Date()) {
        list.update { items in
            items.removeAll { now.timeIntervalSince($0.at) > Self.keepFor }
            // The same news twice in a row helps nobody.
            if let last = items.last(where: { $0.session == session }), last.text == text, !last.deliveredTo.contains(session) { return }
            items.append(AgentMessage(session: session, text: text, at: now))
        }
    }

    /// The messages `session` hasn't seen yet, now marked as seen.
    public func take(for session: String, now: Date = Date()) -> [AgentMessage] {
        list.update { items in
            items.removeAll { now.timeIntervalSince($0.at) > Self.keepFor }
            var out: [AgentMessage] = []
            for i in items.indices where (items[i].session == session || items[i].session == "*") && !items[i].deliveredTo.contains(session) {
                items[i].deliveredTo.append(session)
                out.append(items[i])
            }
            return out
        }
    }
}

// MARK: - What the steward did

/// One line of the coordination log the user can read: an agent held back, told, or given room.
public struct StewardEvent: Codable, Identifiable, Equatable {
    public enum Kind: String, Codable { case held, reminded, freed, resumed, message }
    public let id: String
    public let at: Date
    public let kind: Kind
    public let session: AgentSessionRef?
    /// The command it was about, for held and reminded.
    public let command: String?
    public let summary: String
    /// A held command whose session has since been told there is room again.
    public var resolved: Bool

    public init(kind: Kind, session: AgentSessionRef?, command: String? = nil, summary: String, at: Date = Date()) {
        id = "evt-" + UUID().uuidString.prefix(8).lowercased()
        self.kind = kind; self.session = session; self.command = command; self.summary = summary; self.at = at; resolved = false
    }
}

public final class StewardLog {
    public static let keep = 300
    public let list: SharedList<StewardEvent>
    public init(url: URL? = Paths.supportDir.appendingPathComponent("steward-log.json")) { list = SharedList(url: url) }

    public func add(_ e: StewardEvent) {
        list.update { items in
            items.append(e)
            if items.count > Self.keep { items.removeFirst(items.count - Self.keep) }
        }
    }

    /// Newest first.
    public func recent(_ limit: Int = 100) -> [StewardEvent] { Array(list.all.suffix(limit).reversed()) }

    /// Held commands not yet followed by "there is room again", marked resolved as they are returned.
    public func resolveHeld(now: Date = Date(), within: TimeInterval = 3600) -> [StewardEvent] {
        list.update { items in
            var out: [StewardEvent] = []
            for i in items.indices where items[i].kind == .held && !items[i].resolved && now.timeIntervalSince(items[i].at) < within {
                items[i].resolved = true
                out.append(items[i])
            }
            return out
        }
    }

    public var hasUnresolvedHolds: Bool { list.all.contains { $0.kind == .held && !$0.resolved && Date().timeIntervalSince($0.at) < 3600 } }
}
