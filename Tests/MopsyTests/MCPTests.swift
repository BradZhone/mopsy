import Foundation
import Testing
@testable import MopsyKit
@testable import MopsyMCP
@testable import MopsyCore

/// A plugin with two resources and no side effects.
private final class Toy: ResourcePlugin {
    var performed: [String] = []
    var manifest: PluginManifest {
        PluginManifest(id: "toy", name: "Toy", summary: "", kinds: [.processTree], audience: .everyone,
                       capabilities: [.signalProcesses], platforms: Set(Platform.allCases))
    }
    func capability(for action: String) -> Capability? { .signalProcesses }
    func collect(_ ctx: CollectContext) throws -> [Resource] {
        [Resource(plugin: "toy", localID: "a", kind: .processTree, title: "leftover a", cost: Cost(memory: 1 << 30),
                  actions: [ActionDescriptor(id: "pause", title: "Pause", risk: .reversible),
                            ActionDescriptor(id: "end", title: "End", risk: .restartable)],
                  suggestion: Suggestion(rule: "r", strength: .auto, reasons: ["parent exited"]))]
    }
    func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        performed.append(action)
        return ActionOutcome(.done, "did \(action)")
    }
}

private func stats(usedGB: UInt64, swapUsedGB: UInt64 = 1) -> SystemStats {
    SystemStats(totalMemory: 16 << 30, appMemory: usedGB << 30, wired: 0, compressed: 0,
                swapUsed: swapUsedGB << 30, swapTotal: 8 << 30, pressure: .normal, loadAverage: (0, 0, 0))
}

private func server(usedGB: UInt64 = 6, paging: Double = 0, autonomy: Int = 1) -> (MCPServer, Toy) {
    let toy = Toy()
    let registry = PluginRegistry([toy])
    var s = Settings()
    s.agentAutonomy = autonomy
    let settings = s
    let machine = MCPServer.Machine(
        stats: { stats(usedGB: usedGB) }, paging: { paging }, uptime: { 3600 },
        collect: { registry, only in
            let empty = ProcTable(procs: [])
            return registry.collect(CollectContext(settings: settings, table: empty, before: nil), only: only).resources
        })
    let mcp = MCPServer(registry: registry, settings: { settings }, journal: nil, tasks: AgentTaskStore(url: nil),
                        pending: PendingActionStore(url: nil), machine: machine, version: "test")
    return (mcp, toy)
}

private func call(_ mcp: MCPServer, _ id: Int, _ method: String, _ params: [String: Any] = [:]) -> [String: Any] {
    let msg: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
    let line = String(data: try! JSONSerialization.data(withJSONObject: msg), encoding: .utf8)!
    let reply = mcp.handle(line)!
    return try! JSONSerialization.jsonObject(with: reply.data(using: .utf8)!) as! [String: Any]
}

private func tool(_ mcp: MCPServer, _ name: String, _ args: [String: Any] = [:]) -> [String: Any] {
    let r = call(mcp, 9, "tools/call", ["name": name, "arguments": args])["result"] as! [String: Any]
    return r["structuredContent"] as? [String: Any] ?? ["error": (r["content"] as? [[String: Any]])?.first?["text"] ?? ""]
}

@Suite struct MCPTests {
    @Test func handshakeNegotiatesTheVersionAndListsTools() {
        let (mcp, _) = server()
        let r = call(mcp, 1, "initialize", ["protocolVersion": "2025-06-18", "clientInfo": ["name": "claude-code"]])["result"] as! [String: Any]
        #expect(r["protocolVersion"] as? String == "2025-06-18")
        let unknown = call(mcp, 2, "initialize", ["protocolVersion": "1999-01-01"])["result"] as! [String: Any]
        #expect(unknown["protocolVersion"] as? String == MCPServer.protocolVersions[1])
        #expect(mcp.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        let tools = (call(mcp, 3, "tools/list")["result"] as! [String: Any])["tools"] as! [[String: Any]]
        #expect(tools.contains { $0["name"] as? String == "can_start" })
        #expect((call(mcp, 4, "nope")["error"] as? [String: Any])?["code"] as? Int == -32601)
    }

    @Test func canStartSaysOkCautionOrWait() {
        #expect(tool(server(usedGB: 4).0, "can_start", ["expected_memory_mb": 2000])["verdict"] as? String == "ok")
        #expect(tool(server(usedGB: 13).0, "can_start", ["expected_memory_mb": 2000])["verdict"] as? String == "caution")
        #expect(tool(server(usedGB: 12).0, "can_start", ["expected_memory_mb": 20000])["verdict"] as? String == "wait")
        // Heavy paging means wait, whatever the numbers say.
        #expect(tool(server(usedGB: 4, paging: 40 * 1_048_576).0, "can_start", ["expected_memory_mb": 100])["verdict"] as? String == "wait")
    }

    @Test func agentsActWithinTheirAutonomyAndOtherwiseWaitForTheUser() {
        let (mcp, toy) = server(autonomy: 1)
        _ = tool(mcp, "list_resources")
        #expect(tool(mcp, "request_action", ["id": "toy:a", "action": "pause"])["status"] as? String == "done")
        let pending = tool(mcp, "request_action", ["id": "toy:a", "action": "end", "reason": "build finished"])
        #expect(pending["status"] as? String == "pending")
        #expect(toy.performed == ["pause"])  // the end request did not run
        let rid = pending["request_id"] as! String
        #expect(tool(mcp, "get_request", ["request_id": rid])["status"] as? String == "pending")
        // Asking again does not queue a duplicate.
        #expect(tool(mcp, "request_action", ["id": "toy:a", "action": "end"])["request_id"] as? String == rid)
        let unknown = tool(mcp, "request_action", ["id": "toy:zzz", "action": "end"])
        #expect(unknown["status"] as? String == "refused")
    }

    @Test func registeredTasksCanBeKeptAliveAndReleased() {
        let (mcp, _) = server()
        _ = call(mcp, 1, "initialize", ["clientInfo": ["name": "codex"]])
        let t = tool(mcp, "register_task", ["name": "index repo", "expected_memory_mb": 3000, "priority": "low"])
        let id = t["task_id"] as! String
        let listed = (tool(mcp, "list_tasks")["tasks"] as! [[String: Any]]).first
        #expect(listed?["name"] as? String == "index repo" && listed?["agent"] as? String == "codex" && listed?["priority"] as? String == "low")
        #expect(tool(mcp, "heartbeat", ["task_id": id])["ok"] as? Bool == true)
        #expect(tool(mcp, "release_task", ["task_id": id])["released"] as? Bool == true)
        #expect((tool(mcp, "list_tasks")["tasks"] as! [[String: Any]]).isEmpty)
    }

    @Test func pendingRequestsExpireAndAnsweredOnesAreRead() {
        let store = PendingActionStore(url: nil)
        let t0 = Date()
        let p = store.add(PendingAction(resourceID: "x:1", action: "end", actionTitle: "End", resourceTitle: "x", risk: .restartable,
                                        agent: "a", reason: nil, now: t0))
        #expect(store.all(now: t0.addingTimeInterval(60)).first?.status == .pending)
        #expect(store.all(now: t0.addingTimeInterval(PendingActionStore.expireAfter + 1)).first?.status == .expired)
        store.set(p.id, status: .done, outcome: "ok")
        #expect(store.get(p.id)?.outcome == "ok")
    }
}
