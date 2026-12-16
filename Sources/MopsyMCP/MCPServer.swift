import Foundation
import MopsyKit
import MopsyCore
import MopsyPlugins

/// `mopsy mcp`: a Model Context Protocol server over stdio (newline-delimited JSON-RPC 2.0), so AI agents can ask why
/// the Mac is slow, check memory headroom before heavy work, register what they run, and request actions.
///
/// Agents act with `ActionOrigin.agent`: the broker lets them do only what `Settings.agentAutonomy` allows, and
/// anything more becomes a request the user approves or denies in the menu bar. An agent can never confirm for the user.
public final class MCPServer {
    public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    /// Machine reads, injectable for tests.
    public struct Machine {
        public var stats: () -> SystemStats
        /// Bytes per second moved between RAM and swap, measured over a short interval.
        public var paging: () -> Double
        public var uptime: () -> TimeInterval
        public var collect: (PluginRegistry, Set<String>?) -> [Resource]
        public static let live = Machine(
            stats: SystemStats.read,
            paging: {
                let sampler = PagingSampler()
                _ = sampler.sample(SystemStats.read())
                Thread.sleep(forTimeInterval: 1)
                return sampler.sample(SystemStats.read())
            },
            uptime: { systemUptime() },
            collect: { registry, only in registry.collect(CollectContext(settings: Settings.load()), only: only).resources })
    }

    let registry: PluginRegistry
    let broker: ActionBroker
    let tasks: AgentTaskStore
    let pending: PendingActionStore
    let machine: Machine
    let version: String
    /// Who is calling, from `initialize`: used as the agent name in requests and registrations.
    public private(set) var client: String
    /// The agent session this server runs for, found from its parent processes (stdio servers only).
    public var session: AgentSessionRef?
    /// Messages from the steward reach the session through these; nil in tests and inside the app.
    public var messages: AgentMessageStore?
    public var stewardLog: StewardLog?
    private let writeLock = NSLock()

    public init(registry: PluginRegistry = PluginRegistry(Builtins.plugins()), settings: @escaping () -> Settings = { Settings.load() },
                journal: Journal? = Journal(), tasks: AgentTaskStore = AgentTaskStore(), pending: PendingActionStore = PendingActionStore(),
                machine: Machine = .live, version: String = "dev", client: String = "mcp-client") {
        self.client = client
        self.registry = registry
        self.broker = ActionBroker(registry: registry, settings: settings, journal: journal)
        self.tasks = tasks
        self.pending = pending
        self.machine = machine
        self.version = version
    }

    /// Reads requests from stdin until it closes; writes one response line per request. Logs go to stderr.
    /// It runs for one agent session: messages the steward has for it ride along with tool replies, and on a
    /// Claude Code channel they are pushed as they arrive.
    public func runStdio() {
        if session == nil { session = AgentSessionRef.find() }
        if messages == nil { messages = AgentMessageStore() }
        if stewardLog == nil { stewardLog = StewardLog() }
        startChannelWatch()
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if let reply = handle(line) { write(reply) }
        }
    }

    private func write(_ line: String) {
        writeLock.lock(); defer { writeLock.unlock() }
        FileHandle.standardOutput.write((line + "\n").data(using: .utf8)!)
    }

    /// Set when the session is Claude Code started with channels on (`--channels` or
    /// `--dangerously-load-development-channels`). A session that doesn't listen drops channel events, so then the
    /// messages wait for the next tool reply instead.
    private var channelOpen = false

    /// Every few seconds: tell held-back sessions when there is room, and push this session's messages over the
    /// channel. Without a channel they wait for the next tool reply.
    private func startChannelWatch() {
        guard let messages, let session else { return }
        Thread.detachNewThread { [weak self] in
            while let self {
                Thread.sleep(forTimeInterval: 5)
                if let log = self.stewardLog { self.announceRoom(log: log, messages: messages) }
                guard self.channelOpen else { continue }
                for m in messages.take(for: session.id) {
                    let note: [String: Any] = ["jsonrpc": "2.0", "method": "notifications/claude/channel",
                                               "params": ["content": m.text, "meta": ["from": "mopsy", "kind": "steward"]]]
                    if let line = self.encode(note) { self.write(line) }
                }
            }
        }
    }

    /// One JSON-RPC message in, at most one out (notifications get no reply).
    public func handle(_ line: String) -> String? {
        guard let data = line.data(using: .utf8), let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        let id = msg["id"]
        guard let method = msg["method"] as? String else {
            return id == nil ? nil : encode(["jsonrpc": "2.0", "id": id!, "error": ["code": -32600, "message": "Invalid request"]])
        }
        let params = msg["params"] as? [String: Any] ?? [:]
        guard let id else { return nil }  // notifications (notifications/initialized, cancelled…) need no answer
        do {
            let result = try dispatch(method, params)
            return encode(["jsonrpc": "2.0", "id": id, "result": result])
        } catch let e as RPCError {
            return encode(["jsonrpc": "2.0", "id": id, "error": ["code": e.code, "message": e.message]])
        } catch {
            return encode(["jsonrpc": "2.0", "id": id, "error": ["code": -32603, "message": String(describing: error)]])
        }
    }

    struct RPCError: Error { let code: Int; let message: String }

    private func dispatch(_ method: String, _ params: [String: Any]) throws -> Any {
        switch method {
        case "initialize":
            if let info = params["clientInfo"] as? [String: Any], let name = info["name"] as? String, !name.isEmpty { client = name }
            let asked = params["protocolVersion"] as? String ?? ""
            if let session, client.lowercased().contains("claude") {
                let argv = ProcTable.snapshot(.full).procs[session.pid]?.argv ?? []
                channelOpen = argv.contains { $0.hasPrefix("--channels") || $0.hasPrefix("--dangerously-load-development-channels") }
            }
            return [
                "protocolVersion": Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[1],
                // claude/channel: a Claude Code session started with Mopsy as a channel hears the steward right away.
                "capabilities": ["tools": ["listChanged": false], "experimental": ["claude/channel": [String: Any]()]],
                "serverInfo": ["name": "mopsy", "title": "Mopsy", "version": version],
                "instructions": """
                    Mopsy watches this Mac's memory, swap and paging, and finds leftover processes (orphaned dev servers, \
                    MCP servers, test runners, agent background jobs). Before starting heavy work (builds, indexing, \
                    benchmarks, local models), call can_start with the expected memory and register_task so the user can \
                    see what you are running. Actions that need the user come back as "pending": tell the user, then poll \
                    get_request. Never claim the user approved something. Replies may carry messages_from_mopsy: the \
                    machine's steward talking to you (memory is short, room again, it paused something). Follow them, and \
                    tell the user when they change your plan. Channel events from Mopsy are the same messages.
                    """,
            ]
        case "ping":
            return [String: Any]()
        case "tools/list":
            return ["tools": Self.tools]
        case "tools/call":
            guard let name = params["name"] as? String else { throw RPCError(code: -32602, message: "Missing tool name") }
            let args = params["arguments"] as? [String: Any] ?? [:]
            do {
                var structured = try call(name, args)
                // What the steward has to say to this session rides along with whatever it asked.
                if let messages, let session {
                    if let log = stewardLog { announceRoom(log: log, messages: messages) }
                    let pending = messages.take(for: session.id)
                    if !pending.isEmpty { structured["messages_from_mopsy"] = pending.map(\.text) }
                }
                return ["content": [["type": "text", "text": encode(structured) ?? "{}"]], "structuredContent": structured, "isError": false]
            } catch let e as ToolError {
                return ["content": [["type": "text", "text": e.message]], "isError": true]
            }
        default:
            throw RPCError(code: -32601, message: "Method not found: \(method)")
        }
    }

    public struct ToolError: Error { public let message: String }

    // MARK: Tools

    public static let tools: [[String: Any]] = [
        tool("status", "Memory, swap, paging and the biggest users right now, with a plain-language risk summary.", [:], readOnly: true),
        tool("list_resources", "Everything Mopsy's plugins report: leftover processes, running tasks, apps, AI agent sessions, loaded local models, containers. Each has an id, cost, suggestion and the actions it supports with their risk tier.",
             ["plugin": ["type": "string", "description": "Only this plugin: leftovers, jobs, apps, ai-agents, local-models, containers"]], readOnly: true),
        tool("explain", "Details, evidence and possible actions for one resource id from list_resources.",
             ["id": ["type": "string"]], required: ["id"], readOnly: true),
        tool("can_start", "Ask before heavy work: is there memory headroom for a task that needs about expected_memory_mb? Returns ok, caution or wait, with suggestions.",
             ["expected_memory_mb": ["type": "number"], "name": ["type": "string"]], required: ["expected_memory_mb"], readOnly: true),
        tool("register_task", "Tell Mopsy about work you are starting, so the user sees it by name and low-priority work is paused first when memory runs out. Returns a task id; call heartbeat every few minutes and release_task when done.",
             ["name": ["type": "string"], "pid": ["type": "integer", "description": "The task's root process, if known"],
              "expected_memory_mb": ["type": "number"], "priority": ["type": "string", "enum": ["low", "normal", "high"]],
              "note": ["type": "string"]], required: ["name"]),
        tool("heartbeat", "Keep a registered task alive, optionally adding its pid.",
             ["task_id": ["type": "string"], "pid": ["type": "integer"]], required: ["task_id"]),
        tool("release_task", "Remove a registered task when it is finished.", ["task_id": ["type": "string"]], required: ["task_id"]),
        tool("list_tasks", "Tasks agents have registered and that are still running.", [:], readOnly: true),
        tool("request_action", "Ask Mopsy to act on a resource (for example end a leftover, pause a task, unload a model). Runs at once if the user allowed agents to; otherwise returns status pending and the user decides in Mopsy's panel (the menu bar on a Mac, the tray icon on Linux and Windows).",
             ["id": ["type": "string"], "action": ["type": "string"], "reason": ["type": "string", "description": "Why, in one sentence the user will see"]],
             required: ["id", "action"], destructive: true),
        tool("get_request", "Status of a pending request from request_action: pending, approved, denied, done, failed or expired.",
             ["request_id": ["type": "string"]], required: ["request_id"], readOnly: true),
    ]

    public static func tool(_ name: String, _ description: String, _ properties: [String: Any], required: [String] = [],
                     readOnly: Bool = false, destructive: Bool = false) -> [String: Any] {
        var schema: [String: Any] = ["type": "object", "properties": properties]
        if !required.isEmpty { schema["required"] = required }
        return ["name": name, "description": description, "inputSchema": schema,
                "annotations": ["readOnlyHint": readOnly, "destructiveHint": destructive, "openWorldHint": false]]
    }

    public func call(_ name: String, _ a: [String: Any]) throws -> [String: Any] {
        switch name {
        case "status": return status()
        case "list_resources":
            let only = (a["plugin"] as? String).map { Set([$0]) }
            return ["resources": machine.collect(registry, only).map(Self.summary)]
        case "explain":
            guard let id = a["id"] as? String else { throw ToolError(message: "id is required") }
            guard let r = find(id) else { throw ToolError(message: "No resource \(id). Call list_resources again; ids change when processes restart.") }
            return Self.detail(r)
        case "can_start": return canStart(mb: number(a["expected_memory_mb"]) ?? 0, name: a["name"] as? String)
        case "register_task":
            guard let n = a["name"] as? String, !n.isEmpty else { throw ToolError(message: "name is required") }
            let process = (number(a["pid"])).flatMap { identity(pid_t($0)) }
            let t = tasks.register(AgentTask(name: n, agent: client, process: process,
                                             expectedBytes: number(a["expected_memory_mb"]).map { UInt64(max(0, $0) * 1_048_576) },
                                             priority: (a["priority"] as? String).flatMap(AgentTask.Priority.init(rawValue:)) ?? .normal,
                                             note: a["note"] as? String))
            return ["task_id": t.id, "registered": true, "process_found": t.process != nil]
        case "heartbeat":
            guard let id = a["task_id"] as? String else { throw ToolError(message: "task_id is required") }
            let process = number(a["pid"]).flatMap { identity(pid_t($0)) }
            guard let t = tasks.heartbeat(id, process: process) else { throw ToolError(message: "No task \(id); register it again.") }
            return ["task_id": t.id, "ok": true]
        case "release_task":
            guard let id = a["task_id"] as? String else { throw ToolError(message: "task_id is required") }
            return ["released": tasks.release(id)]
        case "list_tasks":
            return ["tasks": tasks.live().map(Self.task)]
        case "request_action":
            guard let id = a["id"] as? String, let action = a["action"] as? String else { throw ToolError(message: "id and action are required") }
            return request(id, action, reason: a["reason"] as? String)
        case "get_request":
            guard let id = a["request_id"] as? String, let p = pending.get(id) else { throw ToolError(message: "No such request") }
            return Self.request(p)
        default:
            throw ToolError(message: "Unknown tool \(name)")
        }
    }

    private func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) }

    private func identity(_ pid: pid_t) -> ProcIdentity? { startTime(of: pid).map { ProcIdentity(pid: pid, startTime: $0) } }

    /// The resource, collecting its plugin again if this session has not seen it yet.
    private func find(_ id: String) -> Resource? {
        if let r = registry.resource(id) { return r }
        guard let plugin = id.split(separator: ":").first.map(String.init) else { return nil }
        _ = machine.collect(registry, [plugin])
        return registry.resource(id)
    }

    /// `collected`: resources already gathered (the briefing's), so they aren't collected twice.
    func status(collected: [Resource]? = nil) -> [String: Any] {
        let s = machine.stats(), paging = machine.paging()
        let risk = MemoryRisk.assess(s, uptime: machine.uptime(), paging: paging)
        let topPlugins: Set<String> = [JobsPlugin.id, AppsPlugin.id, AgentsPlugin.id, LocalModelsPlugin.id]
        let top = collected?.filter { topPlugins.contains($0.plugin) } ?? machine.collect(registry, topPlugins)
        var out: [String: Any] = [
            "memory_used_bytes": s.memoryUsed, "memory_total_bytes": s.totalMemory,
            "compressed_bytes": s.compressed, "swap_used_bytes": s.swapUsed, "swap_total_bytes": s.swapTotal,
            "paging_bytes_per_second": Int(paging), "pressure": ["normal", "warning", "critical"][[PressureLevel.normal, .warning, .critical].firstIndex(of: s.pressure) ?? 0],
            "risk": ["none", "high", "critical"][risk.level.rawValue],
            "top": top.sorted { $0.cost.memory > $1.cost.memory }.prefix(8).map(Self.summary),
            "registered_tasks": tasks.live().map(Self.task),
        ]
        if risk.level != .none { out["summary"] = risk.headline; out["detail"] = risk.detail }
        if let hint = risk.restartHint { out["restart_hint"] = hint }
        return out
    }

    /// ok: room to spare. caution: it fits, but only by pushing other things to swap. wait: the Mac is already paging
    /// hard or the task does not fit; suggestions say what would free memory.
    func canStart(mb: Double, name: String?) -> [String: Any] {
        let s = machine.stats(), paging = machine.paging()
        let risk = MemoryRisk.assess(s, uptime: machine.uptime(), paging: paging)
        let expected = UInt64(max(0, mb) * 1_048_576)
        // Room before macOS has to compress or swap hard: total minus what is in use, keeping 10% for the system.
        let reserve = UInt64(Double(s.totalMemory) * 0.10)
        let free = s.totalMemory > s.memoryUsed + reserve ? s.totalMemory - s.memoryUsed - reserve : 0
        let swapRoom = s.swapTotal == 0 ? UInt64(0) : s.swapTotal - min(s.swapUsed, s.swapTotal)
        let verdict: String
        if risk.level == .critical || paging >= 15 * 1_048_576 { verdict = "wait" }
        else if expected <= free { verdict = "ok" }
        else if expected <= free + swapRoom / 2 { verdict = "caution" }
        else { verdict = "wait" }

        var suggestions: [String] = []
        if verdict != "ok" {
            let found = machine.collect(registry, [LeftoversPlugin.id, LocalModelsPlugin.id, JobsPlugin.id])
            let leftovers = found.filter { $0.plugin == LeftoversPlugin.id && $0.suggestion?.strength != .info }
            if !leftovers.isEmpty {
                suggestions.append("Clean \(leftovers.count) leftover process(es) holding \(formatBytes(leftovers.reduce(0) { $0 + $1.cost.memory })) (request_action with action end, or ask the user to run mopsy sweep).")
            }
            for m in found where m.plugin == LocalModelsPlugin.id && m.action(LocalModelsPlugin.unload.id) != nil {
                suggestions.append("Unload the local model \(m.title) (\(formatBytes(m.cost.memory))): request_action id \(m.id) action unload.")
            }
            let low = tasks.live().filter { $0.priority == .low }
            for t in low { suggestions.append("Pause the low-priority task \(t.name) registered by \(t.agent).") }
            if suggestions.isEmpty { suggestions.append("Wait for running tasks to finish, or start this one with less parallelism.") }
        }
        return ["verdict": verdict, "expected_bytes": expected, "free_bytes": free, "swap_free_bytes": swapRoom,
                "paging_bytes_per_second": Int(paging), "risk": ["none", "high", "critical"][risk.level.rawValue],
                "suggestions": suggestions] as [String: Any]
    }

    /// The resource and the action it offers, for the assistant's suggestion buttons; nil if either is gone.
    public func offered(_ id: String, _ action: String) -> (resource: Resource, action: ActionDescriptor)? {
        guard let r = find(id), let a = r.action(action) else { return nil }
        return (r, a)
    }

    /// Left out of a briefing: on a machine that is swapping hard these take tens of seconds to collect (Docker's
    /// API, walking cache folders, VM and service commands). The assistant asks for them when they matter.
    public static let slowPlugins: Set<String> = [ContainersPlugin.id, DiskPlugin.id, VMsPlugin.id, DevServicesPlugin.id]

    /// A compact picture of the machine for the assistant's first look: the status plus the resources that can be
    /// acted on, leftovers and running tasks first, so a question often needs no tool round at all.
    public func briefing(limit: Int = 30) -> [String: Any] {
        let collected = machine.collect(registry, Set(registry.plugins.map(\.manifest.id)).subtracting(Self.slowPlugins))
        var s = status(collected: collected)
        func rank(_ r: Resource) -> Int { r.plugin == "leftovers" ? 0 : r.plugin == "jobs" ? 1 : 2 }
        let ranked = collected.filter { $0.owner == .user && !$0.actions.isEmpty }
            .sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.cost.memory > $1.cost.memory }
        s["resources"] = ranked.prefix(limit).map(Self.summary)
        if ranked.count > limit { s["resources_not_shown"] = ranked.count - limit }
        s["not_in_briefing"] = "containers, disk caches, VMs, dev services: call list_resources with that plugin"
        return s
    }

    func request(_ id: String, _ action: String, reason: String?) -> [String: Any] {
        guard let r = find(id) else { return ["status": "refused", "message": "No resource \(id); call list_resources again."] }
        let o = broker.perform(ActionRequest(resourceID: id, action: action, origin: .agent(client)))
        if o.status == .needsConfirmation, let a = r.action(action) {
            let p = pending.add(PendingAction(resourceID: id, action: action, actionTitle: a.title, resourceTitle: r.title,
                                              risk: a.risk, agent: client, reason: reason))
            return ["status": "pending", "request_id": p.id,
                    "message": "Waiting for the user to approve this in Mopsy (the menu bar on a Mac, the tray icon on Linux and Windows). Tell them, then check get_request."]
        }
        return ["status": o.status.rawValue, "message": o.message, "freed_bytes": o.freedBytes]
    }

    // MARK: Shapes

    static func summary(_ r: Resource) -> [String: Any] {
        var d: [String: Any] = ["id": r.id, "plugin": r.plugin, "kind": r.kind.rawValue, "title": r.title,
                                "memory_bytes": r.cost.memory, "state": r.state.rawValue, "owner": r.owner.rawValue]
        if let cpu = r.cost.cpu { d["cpu_percent"] = (cpu * 10).rounded() / 10 }
        if let s = r.subtitle { d["subtitle"] = s }
        if let s = r.suggestion { d["suggestion"] = s.strength.rawValue }
        if !r.actions.isEmpty { d["actions"] = r.actions.map { ["id": $0.id, "risk": riskName($0.risk), "automatable": $0.automatable] } }
        return d
    }

    static func detail(_ r: Resource) -> [String: Any] {
        var d = summary(r)
        d["details"] = r.details
        if let s = r.suggestion { d["reasons"] = s.reasons; d["blockers"] = s.blockers; d["rule"] = s.rule }
        return d
    }

    static func task(_ t: AgentTask) -> [String: Any] {
        var d: [String: Any] = ["task_id": t.id, "name": t.name, "agent": t.agent, "priority": t.priority.rawValue,
                                "registered_at": ISO8601DateFormatter().string(from: t.registeredAt)]
        if let p = t.process { d["pid"] = Int(p.pid) }
        if let b = t.expectedBytes { d["expected_bytes"] = b }
        if let n = t.note { d["note"] = n }
        return d
    }

    static func request(_ p: PendingAction) -> [String: Any] {
        var d: [String: Any] = ["request_id": p.id, "status": p.status.rawValue, "id": p.resourceID, "action": p.action]
        if let o = p.outcome { d["message"] = o }
        return d
    }

    static func riskName(_ t: RiskTier) -> String { ["observe", "reversible", "restartable", "destructive"][t.rawValue] }

    private func encode(_ v: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(v),
              let data = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
