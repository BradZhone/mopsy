import Foundation
import Testing
@testable import MopsyKit
@testable import MopsyMCP
@testable import MopsyCore
@testable import MopsySteward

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

@Suite struct MCPInstallTests {
    let exe = "/Users/demo/Applications/Mopsy.app/Contents/Resources/mopsy"

    @Test func onlyInstalledAgentsAreTargets() {
        let t = MCPInstall.targets(home: "/h", exe: exe, which: { $0 == "claude" ? "/bin/claude" : nil },
                                   exists: { ["/h/.cursor", "/h/.codex", "/h/.zcode/cli"].contains($0) })
        #expect(t.map(\.id) == ["claude", "codex", "cursor", "zcode"])
        #expect(t[0].method == .command(["/bin/claude", "mcp", "add", "--scope", "user", "mopsy", "--", exe, "mcp"]))
        #expect(t[1].method == .codexTOML(path: "/h/.codex/config.toml"))
    }

    @Test func jsonKeepsEverythingElseAndIsIdempotent() throws {
        let old = Data(#"{"mcp":{"servers":{"a":{"command":"npx"}}},"theme":"dark","n":1.5}"#.utf8)
        let merged = try #require(try MCPInstall.mergeJSON(old, keyPath: ["mcp", "servers"], extra: ["type": "stdio"], exe: exe))
        let o = try #require(try JSONSerialization.jsonObject(with: merged) as? [String: Any])
        #expect(o["theme"] as? String == "dark" && o["n"] as? Double == 1.5)
        let servers = try #require((o["mcp"] as? [String: Any])?["servers"] as? [String: Any])
        #expect(servers["a"] != nil)
        let m = try #require(servers["mopsy"] as? [String: Any])
        #expect(m["command"] as? String == exe && m["args"] as? [String] == ["mcp"] && m["type"] as? String == "stdio")
        #expect(try MCPInstall.mergeJSON(merged, keyPath: ["mcp", "servers"], extra: ["type": "stdio"], exe: exe) == nil)
        // A new file, and one that isn't an object (never replaced).
        #expect(try MCPInstall.mergeJSON(nil, keyPath: ["mcpServers"], extra: [:], exe: exe) != nil)
        #expect(throws: (any Error).self) { try MCPInstall.mergeJSON(Data("[1]".utf8), keyPath: ["mcpServers"], extra: [:], exe: exe) }
        #expect(throws: (any Error).self) { try MCPInstall.mergeJSON(Data("{oops".utf8), keyPath: ["mcpServers"], extra: [:], exe: exe) }
    }

    @Test func codexTableIsAddedOrReplaced() throws {
        let added = try #require(MCPInstall.mergeCodexTOML("model = \"o3\"\n\n[mcp_servers.other]\ncommand = \"x\"\n", exe: exe))
        #expect(added.hasSuffix("[mcp_servers.mopsy]\ncommand = \"\(exe)\"\nargs = [\"mcp\"]\n"))
        #expect(added.contains("[mcp_servers.other]\ncommand = \"x\""))
        #expect(MCPInstall.mergeCodexTOML(added, exe: exe) == nil)
        let moved = try #require(MCPInstall.mergeCodexTOML(added, exe: "/opt/mopsy"))
        #expect(moved.components(separatedBy: "[mcp_servers.mopsy]").count == 2)
        #expect(moved.contains("command = \"/opt/mopsy\"") && !moved.contains(exe))
        #expect(MCPInstall.mergeCodexTOML("", exe: #"C:\Users\demo\mopsy.exe"#)!.contains(#"command = "C:\\Users\\demo\\mopsy.exe""#))
    }
}

@Suite struct AssistantConversationTests {
    private func settings() -> Settings { var s = Settings(); s.assistantEnabled = true; s.assistantModel = "m"; return s }

    @Test func suggestionsBecomeButtonsAndTheBriefingSavesARound() throws {
        let (mcp, _) = server()
        let s = settings()
        var requests: [[String: Any]] = []
        let transport: LLMClient.Transport = { req in
            requests.append(try! JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any])
            if requests.count == 1 {
                return (200, try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["tool_calls": [
                    ["id": "1", "type": "function", "function": ["name": "suggest_action", "arguments": #"{"id":"toy:a","action":"end","reason":"idle for days"}"#]],
                    ["id": "2", "type": "function", "function": ["name": "suggest_action", "arguments": #"{"id":"toy:gone","action":"end"}"#]]]]]],
                    "usage": ["total_tokens": 10]]))
            }
            return (200, try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": "End leftover a."]]], "usage": ["total_tokens": 5]]))
        }
        let steward = Steward(mcp: mcp, settings: { s }, memoryURL: nil, usageURL: nil,
                              client: { _ in LLMClient(format: .openai, baseURL: "http://x/v1", model: "m", apiKey: "", transport: transport) })
        var seen: [String] = []
        let a = try steward.ask("what can I free?", history: [ChatMessage(role: .user, text: "earlier"), ChatMessage(role: .assistant, text: "before")],
                                onStep: { seen.append($0.tool) })
        #expect(a.text == "End leftover a." && a.tokens == 15)
        #expect(seen == ["briefing", "suggest_action", "suggest_action"])
        #expect(a.suggestions.count == 1)
        #expect(a.suggestions.first?.title == "leftover a" && a.suggestions.first?.actionTitle == "End" && a.suggestions.first?.reason == "idle for days")
        // The briefing is in the system prompt, and the conversation so far comes before the question.
        let msgs = try #require(requests.first?["messages"] as? [[String: Any]])
        #expect((msgs.first?["content"] as? String)?.contains("leftover a") == true)
        #expect(msgs.dropFirst().compactMap { $0["content"] as? String } == ["earlier", "before", "what can I free?"])
    }

    @Test func stopsBetweenRoundsWhenCancelled() throws {
        let (mcp, _) = server()
        let s = settings()
        let steward = Steward(mcp: mcp, settings: { s }, memoryURL: nil, usageURL: nil,
                              client: { _ in LLMClient(format: .openai, baseURL: "http://x/v1", model: "m", apiKey: "", transport: { _ in throw LLMError("must not be called") }) })
        #expect(try steward.ask("hi", isCancelled: { true }).tokens == 0)
    }

    @Test func conversationsKeepContextWithoutErrorsOrToolOutput() {
        let store = ConversationStore(url: nil)
        let c = store.start("  why is it slow?\n")
        #expect(c.title == "why is it slow?")
        store.append(Turn(role: .user, text: "why is it slow?"), to: c.id)
        store.append(Turn(role: .assistant, text: "", error: "HTTP 500"), to: c.id)
        store.append(Turn(role: .assistant, text: "Paging hard.", steps: [Step(tool: "status", detail: "")]), to: c.id)
        let saved = try! #require(store.get(c.id))
        #expect(saved.history == [ChatMessage(role: .user, text: "why is it slow?"), ChatMessage(role: .assistant, text: "Paging hard.")])
        for i in 0..<(ConversationStore.maxTurns + 5) { store.append(Turn(role: .user, text: "\(i)"), to: c.id) }
        #expect(store.get(c.id)?.turns.count == ConversationStore.maxTurns)
        #expect(store.get(c.id)!.history.count == Conversation.contextTurns)
        store.delete(c.id)
        #expect(store.all.isEmpty)
    }
}

@Suite struct CoordinationTests {
    let session = AgentSessionRef(id: "4242@1.000000", agent: "Claude Code", pid: 4242, folder: "/Users/demo/code/app")

    @Test func heavyCommandsAreRecognisedWhereTheyStart() {
        #expect(HeavyCommand.match("cd app && npm run build") == "npm run build")
        #expect(HeavyCommand.match("NODE_ENV=production pnpm test --watch=false") == "pnpm test")
        #expect(HeavyCommand.match("time cargo test --all") == "cargo test")
        #expect(HeavyCommand.match("./gradlew assembleDebug") == "./gradlew")
        #expect(HeavyCommand.match("make -j8") == "make")
        #expect(HeavyCommand.match("ls -la") == nil)
        #expect(HeavyCommand.match("git commit -m 'fix the jest config and make it faster'") == nil)
        #expect(HeavyCommand.match("echo npm run build") == nil)
        #expect(HeavyCommand.match("cat Makefile") == nil)
    }

    @Test func memoryDecidesAndTheSettingSaysHowFar() {
        let log = StewardLog(url: nil), messages = AgentMessageStore(url: nil)
        let (calm, _) = server(paging: 0)
        #expect(calm.gate("npm run build", session: session, mode: .hold, log: log, messages: messages) == .allow)
        let (swamped, _) = server(paging: 100 * 1_048_576)
        #expect(swamped.gate("ls", session: session, mode: .hold, log: log, messages: messages) == .allow)
        guard case .hold(let reason) = swamped.gate("npm run build", session: session, mode: .hold, log: log, messages: messages) else {
            Issue.record("expected a hold"); return
        }
        #expect(reason.contains("npm run build") && reason.contains("paging"))
        #expect(log.recent().first?.kind == .held && log.recent().first?.session == session)
        // With nothing it may free, "free" holds too.
        if case .hold = swamped.gate("cargo test", session: session, mode: .free, log: log, messages: messages) {} else { Issue.record("expected a hold") }
        // "remind" lets it run and tells the agent, once in a while.
        if case .allowWithNote = swamped.gate("pnpm test", session: session, mode: .remind, log: log, messages: messages) {} else { Issue.record("expected a note") }
        #expect(swamped.gate("pnpm test", session: session, mode: .remind, log: log, messages: messages) == .allow)
        #expect(messages.take(for: session.id).count == 1)
    }

    @Test func aHeldSessionHearsWhenThereIsRoomAgain() {
        let log = StewardLog(url: nil), messages = AgentMessageStore(url: nil)
        let (swamped, _) = server(paging: 100 * 1_048_576)
        _ = swamped.gate("npm run build", session: session, mode: .hold, log: log, messages: messages)
        swamped.announceRoom(log: log, messages: messages)
        #expect(messages.take(for: session.id).isEmpty)  // still no room
        let (calm, _) = server(paging: 0)
        calm.announceRoom(log: log, messages: messages)
        let told = messages.take(for: session.id)
        #expect(told.count == 1 && told[0].text.contains("room again") && told[0].text.contains("npm run build"))
        calm.announceRoom(log: log, messages: messages)
        #expect(messages.take(for: session.id).isEmpty)  // once
        #expect(log.recent().first?.kind == .resumed)
    }

    @Test func messagesReachEachSessionOnce() {
        let m = AgentMessageStore(url: nil)
        m.post("hold off builds", to: "a")
        m.post("hold off builds", to: "a")  // the same news twice is one message
        m.post("everyone: memory is fine", to: "*")
        #expect(m.take(for: "a").map(\.text) == ["hold off builds", "everyone: memory is fine"])
        #expect(m.take(for: "a").isEmpty)
        #expect(m.take(for: "b").map(\.text) == ["everyone: memory is fine"])
    }

    @Test func toolRepliesCarryTheStewardsMessages() throws {
        let (mcp, _) = server()
        mcp.session = session
        mcp.messages = AgentMessageStore(url: nil)
        mcp.stewardLog = StewardLog(url: nil)
        mcp.messages?.post("Mopsy: there is room again.", to: session.id)
        let reply = try #require(mcp.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_tasks","arguments":{}}}"#))
        let o = try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
        let structured = try #require((o["result"] as? [String: Any])?["structuredContent"] as? [String: Any])
        #expect(structured["messages_from_mopsy"] as? [String] == ["Mopsy: there is room again."])
    }

    @Test func hooksAreMergedOnceAndRemovedCleanly() throws {
        let exe = "/Users/demo/.local/bin/mopsy"
        let theirs = Data(#"{"model":"opus","hooks":{"PreToolUse":[{"matcher":"Edit","hooks":[{"type":"command","command":"prettier"}]}]}}"#.utf8)
        let merged = try #require(try MCPInstall.mergeHooks(theirs, exe: exe, agent: "claude"))
        let o = try #require(try JSONSerialization.jsonObject(with: merged) as? [String: Any])
        #expect(o["model"] as? String == "opus")
        let hooks = try #require(o["hooks"] as? [String: Any])
        let pre = try #require(hooks["PreToolUse"] as? [[String: Any]])
        #expect(pre.count == 2 && pre[0]["matcher"] as? String == "Edit" && pre[1]["matcher"] as? String == "Bash")
        #expect(((pre[1]["hooks"] as? [[String: Any]])?.first?["command"] as? String) == exe + " hook claude")
        #expect(hooks["PostToolUse"] != nil && hooks["UserPromptSubmit"] != nil)
        #expect(try MCPInstall.mergeHooks(merged, exe: exe, agent: "claude") == nil)
        // A copy that moved replaces the old entry instead of adding a second.
        let moved = try #require(try MCPInstall.mergeHooks(merged, exe: "/opt/mopsy/mopsy", agent: "claude"))
        let pre2 = try #require(((try JSONSerialization.jsonObject(with: moved) as? [String: Any])?["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]])
        #expect(pre2.count == 2)
        let removed = try #require(try MCPInstall.mergeHooks(moved, exe: exe, agent: "claude", remove: true))
        let back = try #require(try JSONSerialization.jsonObject(with: removed) as? [String: Any])
        #expect(((back["hooks"] as? [String: Any])?.keys.sorted()) == ["PreToolUse"])
    }

    @Test func codexHooksAreTurnedOnInTheFeaturesTable() throws {
        #expect(MCPInstall.enableCodexHooks("model = \"o3\"\n") == "model = \"o3\"\n\n[features]\ncodex_hooks = true\n")
        let existing = "[features]\nweb_search = true\n\n[tools]\nx = 1\n"
        let on = try #require(MCPInstall.enableCodexHooks(existing))
        #expect(on == "[features]\ncodex_hooks = true\nweb_search = true\n\n[tools]\nx = 1\n")
        #expect(MCPInstall.enableCodexHooks(on) == nil)
        #expect(MCPInstall.enableCodexHooks("[features]\ncodex_hooks = false\n") == "[features]\ncodex_hooks = true\n")
    }
}
