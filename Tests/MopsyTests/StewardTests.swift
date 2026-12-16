import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import MopsyKit
@testable import MopsyMCP
@testable import MopsySteward
@testable import MopsyCore

private func json(_ o: Any) -> Data { try! JSONSerialization.data(withJSONObject: o) }
private func body(_ r: URLRequest) -> [String: Any] { try! JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any] }

@Suite struct StewardTests {
    @Test func buildsBothWireFormatsFromTheBaseURLTheUserTyped() throws {
        let tools = [MCPServer.tool("status", "now", [:])]
        let msgs = [ChatMessage(role: .user, text: "hi"),
                    ChatMessage(role: .assistant, text: "", toolCalls: [ToolCall(id: "c1", name: "status", arguments: "{}")]),
                    ChatMessage(role: .tool, text: "{}", toolCallID: "c1")]

        let o = try LLMClient(format: .openai, baseURL: "http://localhost:11434/v1/", model: "qwen3", apiKey: "")
            .request(system: "sys", messages: msgs, tools: tools)
        #expect(o.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(o.value(forHTTPHeaderField: "Authorization") == nil)  // local servers need no key
        let ob = body(o)
        #expect((ob["messages"] as! [[String: Any]]).map { $0["role"] as! String } == ["system", "user", "assistant", "tool"])
        #expect(((ob["tools"] as! [[String: Any]])[0]["function"] as! [String: Any])["name"] as? String == "status")

        let a = try LLMClient(format: .anthropic, baseURL: "https://api.anthropic.com", model: "claude", apiKey: "k")
            .request(system: "sys", messages: msgs, tools: tools)
        #expect(a.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(a.value(forHTTPHeaderField: "x-api-key") == "k" && a.value(forHTTPHeaderField: "anthropic-version") != nil)
        let ab = body(a)
        #expect(ab["system"] as? String == "sys")
        let turns = ab["messages"] as! [[String: Any]]
        #expect(turns.map { $0["role"] as! String } == ["user", "assistant", "user"])
        #expect(((turns[2]["content"] as! [[String: Any]])[0]["type"] as? String) == "tool_result")
        #expect((ab["tools"] as! [[String: Any]])[0]["input_schema"] != nil)
    }

    @Test func anthropicGatewaysWithTheirOwnVersionPathKeepIt() throws {
        func url(_ base: String) -> String? { LLMClient(format: .anthropic, baseURL: base, model: "m", apiKey: "k").endpoint?.absoluteString }
        #expect(url("https://gw.example.com/proxy/claude/v2") == "https://gw.example.com/proxy/claude/v2/messages")
        #expect(url("https://gw.example.com/v1/") == "https://gw.example.com/v1/messages")
        #expect(url("https://gw.example.com/v1/messages") == "https://gw.example.com/v1/messages")
        #expect(url("https://gw.example.com/vertex") == "https://gw.example.com/vertex/v1/messages")
    }

    @Test func parsesToolCallsAndUsageFromBothFormats() throws {
        let o = try LLMClient(format: .openai, baseURL: "x", model: "m", apiKey: "").parse(json([
            "choices": [["message": ["content": NSNull(), "tool_calls": [["id": "t1", "type": "function", "function": ["name": "status", "arguments": "{}"]]]]]],
            "usage": ["total_tokens": 42]]))
        #expect(o.toolCalls == [ToolCall(id: "t1", name: "status", arguments: "{}")] && o.tokens == 42)
        let a = try LLMClient(format: .anthropic, baseURL: "x", model: "m", apiKey: "").parse(json([
            "content": [["type": "text", "text": "Looking"], ["type": "tool_use", "id": "u1", "name": "can_start", "input": ["expected_memory_mb": 100]]],
            "usage": ["input_tokens": 10, "output_tokens": 5]]))
        #expect(a.text == "Looking" && a.toolCalls.first?.name == "can_start" && a.tokens == 15)
        #expect(throws: LLMError.self) { try LLMClient(format: .openai, baseURL: "x", model: "m", apiKey: "").parse(json(["error": ["message": "bad key"]])) }
    }

    @Test func runsToolsUntilTheModelAnswersAndRemembers() throws {
        var s = Settings()
        s.assistantEnabled = true
        s.assistantModel = "m"
        let settings = s
        var round = 0
        let transport: LLMClient.Transport = { _ in
            round += 1
            switch round {
            case 1: return (200, json(["choices": [["message": ["tool_calls": [
                ["id": "a", "type": "function", "function": ["name": "remember", "arguments": #"{"text":"cg-index runs nightly"}"#]],
                ["id": "b", "type": "function", "function": ["name": "list_tasks", "arguments": "{}"]]]]]], "usage": ["total_tokens": 100]]))
            default: return (200, json(["choices": [["message": ["content": "All good."]]], "usage": ["total_tokens": 50]]))
            }
        }
        let mcp = MCPServer(registry: PluginRegistry([]), settings: { settings }, journal: nil, tasks: AgentTaskStore(url: nil),
                            pending: PendingActionStore(url: nil), client: Steward.agentName)
        let steward = Steward(mcp: mcp, settings: { settings }, memoryURL: nil, usageURL: nil,
                              client: { _ in LLMClient(format: .openai, baseURL: "http://x/v1", model: "m", apiKey: "", transport: transport) })
        let answer = try steward.ask("why slow?")
        #expect(answer.text == "All good." && answer.tokens == 150)
        #expect(answer.steps.map { $0.split(separator: " ").first.map(String.init) } == ["remember", "list_tasks"])
        #expect(steward.memory.all.map(\.text) == ["cg-index runs nightly"])
        #expect(steward.tokensUsedToday() == 150)
        #expect(steward.systemPrompt(settings).contains("cg-index runs nightly"))
    }

    @Test func stopsAtTheDailyBudget() throws {
        var s = Settings()
        s.assistantEnabled = true
        s.assistantModel = "m"
        s.assistantDailyTokens = 1
        let settings = s
        let steward = Steward(mcp: MCPServer(registry: PluginRegistry([]), settings: { settings }, journal: nil, tasks: AgentTaskStore(url: nil),
                                             pending: PendingActionStore(url: nil)),
                              settings: { settings }, memoryURL: nil, usageURL: nil,
                              client: { _ in LLMClient(format: .openai, baseURL: "http://x", model: "m", apiKey: "", transport: { _ in throw LLMError("must not be called") }) })
        steward.record(tokens: 1)
        #expect(try steward.ask("hi").tokens == 0)
        // 0 means no limit.
        var unlimited = settings
        unlimited.assistantDailyTokens = 0
        #expect(steward.tokensLeft(unlimited) == .max)
    }

    @Test func budgetsReadTheWayPeopleTypeThem() {
        #expect(Steward.parseTokens("500k") == 500_000 && Steward.parseTokens("1.5M") == 1_500_000)
        #expect(Steward.parseTokens("2,000,000") == 2_000_000 && Steward.parseTokens("unlimited") == 0 && Steward.parseTokens("不限") == 0)
        #expect(Steward.parseTokens("-5") == nil && Steward.parseTokens("lots") == nil)
        #expect(Steward.tokenLabel(500_000) == "500k" && Steward.tokenLabel(1_500_000) == "1.5M" && Steward.tokenLabel(2_000_000) == "2M")
    }

    @Test func redactsSecretsHomeFoldersAndEmails() {
        let home = NSHomeDirectory()
        let s = Redactor.redact("\(home)/code/app token=abcd1234efgh sk-proj-ABCDEFGHIJKLMNOP me@example.com /Users/alice/x")
        #expect(!s.contains(home) && s.contains("~/code/app"))
        #expect(s.contains("token=<secret>") && s.contains("<secret>") && !s.contains("sk-proj"))
        #expect(s.contains("<email>") && !s.contains("alice"))
    }
}

@Suite struct StreamingTests {
    private func events(_ objects: [[String: Any]]) -> Data {
        let lines = objects.map { "data: " + String(decoding: try! JSONSerialization.data(withJSONObject: $0), as: UTF8.self) + "\n\n" }
        return Data((lines.joined() + "data: [DONE]\n\n").utf8)
    }

    @Test func openAIChunksBecomeTheSameReply() throws {
        let body = events([
            ["choices": [["delta": ["content": "Pausing "]]]],
            ["choices": [["delta": ["content": "helps."]]]],
            ["choices": [["delta": ["tool_calls": [["index": 0, "id": "c1", "function": ["name": "suggest_action", "arguments": #"{"id":"#]]]]]]],
            ["choices": [["delta": ["tool_calls": [["index": 0, "function": ["arguments": #""jobs:1","action":"pause"}"#]]]]]]],
            ["choices": [], "usage": ["total_tokens": 42]],
        ])
        var seen: [String] = []
        let client = LLMClient(format: .openai, baseURL: "http://x/v1", model: "m", apiKey: "", transport: { _ in throw LLMError("not streamed") },
                               streamTransport: { req, onData in
            #expect((try! JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any])["stream"] as? Bool == true)
            // In awkward pieces, as the network delivers them.
            var rest = body[...]
            while !rest.isEmpty { let n = min(37, rest.count); onData(Data(rest.prefix(n))); rest = rest.dropFirst(n) }
            return 200
        })
        let r = try client.send(system: "s", messages: [ChatMessage(role: .user, text: "q")], tools: [], onText: { seen.append($0) })
        #expect(r.text == "Pausing helps." && r.tokens == 42)
        #expect(r.toolCalls == [ToolCall(id: "c1", name: "suggest_action", arguments: #"{"id":"jobs:1","action":"pause"}"#)])
        #expect(seen.last == "Pausing helps.")
    }

    @Test func anthropicEventsBecomeTheSameReply() throws {
        let body = events([
            ["type": "message_start", "message": ["usage": ["input_tokens": 30]]],
            ["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]],
            ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "Looking."]],
            ["type": "content_block_start", "index": 1, "content_block": ["type": "tool_use", "id": "t1", "name": "status", "input": [String: Any]()]],
            ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": "{}"]],
            ["type": "message_delta", "usage": ["output_tokens": 12]],
        ])
        let client = LLMClient(format: .anthropic, baseURL: "https://api.anthropic.com", model: "m", apiKey: "k", transport: { _ in throw LLMError("not streamed") },
                               streamTransport: { _, onData in onData(body); return 200 })
        let r = try client.send(system: "s", messages: [ChatMessage(role: .user, text: "q")], tools: [], onText: { _ in })
        #expect(r.text == "Looking." && r.tokens == 42 && r.toolCalls == [ToolCall(id: "t1", name: "status", arguments: "{}")])
    }

    @Test func aGatewayThatDoesntStreamStillAnswers() throws {
        let plain = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": "ok"]]], "usage": ["total_tokens": 3]])
        // It ignores "stream" and sends the usual JSON…
        let ignores = LLMClient(format: .openai, baseURL: "http://x/v1", model: "m", apiKey: "", transport: { _ in throw LLMError("no second request") },
                                streamTransport: { _, onData in onData(plain); return 200 })
        #expect(try ignores.send(system: "s", messages: [], tools: [], onText: { _ in }).text == "ok")
        // …or refuses it, and the plain request follows.
        let refuses = LLMClient(format: .openai, baseURL: "http://x/v1", model: "m", apiKey: "", transport: { _ in (200, plain) },
                                streamTransport: { _, onData in onData(Data(#"{"error":{"message":"stream not supported"}}"#.utf8)); return 400 })
        #expect(try refuses.send(system: "s", messages: [], tools: [], onText: { _ in }).text == "ok")
    }
}
