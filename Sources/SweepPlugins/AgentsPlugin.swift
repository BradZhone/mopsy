import Foundation
import MopsyKit
import SweepCore

/// Live AI coding agent sessions (Claude Code, Codex, ZCode…): what each costs, including the MCP servers and
/// commands it started. Leftovers of sessions that ended are reported by the leftovers plugin.
public final class AgentsPlugin: ResourcePlugin {
    public static let id = "ai-agents"
    public var manifest: PluginManifest { PluginManifest(
        id: Self.id, name: tr("AI 工具", "AI tools"),
        summary: tr("正在运行的 AI agent 会话：占多少内存、开了几个 MCP 服务", "Running AI agent sessions: how much memory they use and how many MCP servers they started"),
        kinds: [.agentSession], audience: .ai, capabilities: [.readProcesses, .signalProcesses]) }

    /// Ends the whole session, agent included: only a person decides that.
    public static var end: ActionDescriptor { ActionDescriptor(id: "end", title: tr("结束会话", "End session"), risk: .restartable, automatable: false) }

    private let lock = NSLock()
    private var sessions: [String: AgentSession] = [:]

    public init() {}

    public func capability(for action: String) -> Capability? { action == Self.end.id ? .signalProcesses : nil }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        // Apps own their agents (ZCode's host runs inside ZCode.app): those are listed, not offered for ending.
        let found = agentSessions(ctx.table)
        lock.lock(); sessions = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); lock.unlock()
        return found.map { s in
            var parts = [tr("\(s.members.count) 个进程", "\(plural(s.members.count, "process", "processes"))")]
            if s.mcpServers > 0 { parts.append(tr("\(s.mcpServers) 个 MCP 服务", "\(plural(s.mcpServers, "MCP server", "MCP servers"))")) }
            if let p = projectLabel(s.root.cwd) { parts.insert(p, at: 0) }
            parts.append(tr("运行 \(formatAge(ctx.now.timeIntervalSince(s.root.startTime)))", "running \(formatAge(ctx.now.timeIntervalSince(s.root.startTime)))"))
            let insideApp = isAppBundle(s.root.path)
            return Resource(plugin: Self.id, localID: s.id, kind: .agentSession,
                            title: s.profile.name + (s.label.map { " · \($0)" } ?? ""),
                            subtitle: parts.joined(separator: " · "), cost: Cost(memory: s.bytes),
                            actions: insideApp ? [] : [Self.end],
                            details: ["agent": s.profile.id, "cwd": s.root.cwd, "processes": String(s.members.count),
                                      "mcpServers": String(s.mcpServers)])
        }
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        lock.lock(); let s = sessions[r.localID]; lock.unlock()
        guard action == Self.end.id, let s else { return ActionOutcome(.refused, tr("找不到这个会话，请重新扫描", "Can't find this session; scan again")) }
        let report = reap(s.root.identity)
        if report.alreadyGone { return ActionOutcome(.gone, tr("\(r.title) 已经结束了", "\(r.title) has already ended")) }
        if let why = report.refused { return ActionOutcome(.refused, why) }
        if !report.survivors.isEmpty { return ActionOutcome(.failed, tr("还有 \(report.survivors.count) 个进程没结束", "\(plural(report.survivors.count, "process", "processes")) still running")) }
        return ActionOutcome(.done, tr("已结束 \(r.title)", "Ended \(r.title)"), freedBytes: s.bytes)
    }

    private func isAppBundle(_ path: String) -> Bool { path.contains(".app/Contents/") }
}
