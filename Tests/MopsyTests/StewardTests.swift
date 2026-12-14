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
