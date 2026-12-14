import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The two wire formats the assistant speaks. Between them they cover OpenAI, OpenRouter, DeepSeek, Qwen, Kimi, GLM,
/// company gateways and local servers (Ollama, LM Studio, llama.cpp) on one side, and Anthropic and its gateways on
/// the other. The user brings the endpoint, model and key.
public enum LLMFormat: String, Codable, CaseIterable {
    case openai, anthropic
}

/// One turn in a conversation, in a shape both formats can be built from.
public struct ChatMessage: Equatable {
    public enum Role: String { case user, assistant, tool }
    public var role: Role
    public var text: String
    /// Tool calls the assistant made in this turn.
    public var toolCalls: [ToolCall] = []
    /// For a tool result: which call it answers.
    public var toolCallID: String? = nil

    public init(role: Role, text: String, toolCalls: [ToolCall] = [], toolCallID: String? = nil) {
        self.role = role; self.text = text; self.toolCalls = toolCalls; self.toolCallID = toolCallID
    }
}

public struct ToolCall: Equatable {
    public let id: String
    public let name: String
    /// Arguments as a JSON object string.
    public let arguments: String
    public init(id: String, name: String, arguments: String) { self.id = id; self.name = name; self.arguments = arguments }
}

public struct LLMReply: Equatable {
    public let text: String
    public let toolCalls: [ToolCall]
    public let tokens: Int
}

public struct LLMError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

/// Builds requests for, and parses responses from, an OpenAI- or Anthropic-format endpoint.
public struct LLMClient {
    public let format: LLMFormat
    public let baseURL: String
    public let model: String
    public let apiKey: String
    /// Sends a request and returns (HTTP status, body). Injectable for tests.
    public typealias Transport = (URLRequest) throws -> (Int, Data)
    let transport: Transport

    public init(format: LLMFormat, baseURL: String, model: String, apiKey: String, transport: @escaping Transport = LLMClient.urlSession) {
        self.format = format; self.baseURL = baseURL; self.model = model; self.apiKey = apiKey; self.transport = transport
    }

    /// `base` is what the user typed: "https://api.openai.com/v1", "http://localhost:11434/v1", "https://api.anthropic.com".
    var endpoint: URL? {
        var base = baseURL.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        switch format {
        case .openai: return URL(string: base.hasSuffix("/chat/completions") ? base : base + "/chat/completions")
        case .anthropic:
            if base.hasSuffix("/messages") { return URL(string: base) }
            // A base that already ends in a version ("/v1", or a gateway's "/v2") only needs the resource.
            let last = base.split(separator: "/").last ?? ""
            let versioned = last.count > 1 && last.first == "v" && last.dropFirst().allSatisfy(\.isNumber)
            return URL(string: versioned ? base + "/messages" : base + "/v1/messages")
        }
    }

    /// True when the key would cross the network unencrypted: plain http to anything but this machine.
    public static func sendsKeyInPlaintext(_ baseURL: String) -> Bool {
        guard let u = URL(string: baseURL.trimmingCharacters(in: .whitespaces)), u.scheme?.lowercased() == "http" else { return false }
        return !["localhost", "127.0.0.1", "::1", "[::1]"].contains(u.host?.lowercased() ?? "")
    }

    /// Tools in MCP's shape (name, description, inputSchema), converted per format.
    public func request(system: String, messages: [ChatMessage], tools: [[String: Any]], maxTokens: Int = 1200) throws -> URLRequest {
        guard let url = endpoint else { throw LLMError("Invalid base URL") }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": model, "max_tokens": maxTokens]
        switch format {
        case .openai:
            if !apiKey.isEmpty { req.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization") }
            var msgs: [[String: Any]] = [["role": "system", "content": system]]
            for m in messages {
                switch m.role {
                case .user: msgs.append(["role": "user", "content": m.text])
                case .assistant:
                    var a: [String: Any] = ["role": "assistant", "content": m.text]
                    if !m.toolCalls.isEmpty {
                        a["tool_calls"] = m.toolCalls.map { ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments]] }
                    }
                    msgs.append(a)
                case .tool: msgs.append(["role": "tool", "tool_call_id": m.toolCallID ?? "", "content": m.text])
                }
            }
            body["messages"] = msgs
            if !tools.isEmpty {
                body["tools"] = tools.map { ["type": "function", "function": ["name": $0["name"]!, "description": $0["description"] ?? "", "parameters": $0["inputSchema"] ?? ["type": "object"]]] }
            }
        case .anthropic:
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body["system"] = system
            var msgs: [[String: Any]] = []
            for m in messages {
                switch m.role {
                case .user: msgs.append(["role": "user", "content": m.text])
                case .assistant:
                    var blocks: [[String: Any]] = m.text.isEmpty ? [] : [["type": "text", "text": m.text]]
                    for c in m.toolCalls {
                        let input = (try? JSONSerialization.jsonObject(with: Data(c.arguments.utf8))) ?? [String: Any]()
                        blocks.append(["type": "tool_use", "id": c.id, "name": c.name, "input": input])
                    }
                    msgs.append(["role": "assistant", "content": blocks])
                case .tool:
                    // Consecutive tool results go into one user turn, as Anthropic expects.
                    let block: [String: Any] = ["type": "tool_result", "tool_use_id": m.toolCallID ?? "", "content": m.text]
                    if var last = msgs.last, last["role"] as? String == "user", var content = last["content"] as? [[String: Any]],
                       content.first?["type"] as? String == "tool_result" {
                        content.append(block); last["content"] = content; msgs[msgs.count - 1] = last
                    } else {
                        msgs.append(["role": "user", "content": [block]])
                    }
                }
            }
            body["messages"] = msgs
            if !tools.isEmpty {
                body["tools"] = tools.map { ["name": $0["name"]!, "description": $0["description"] ?? "", "input_schema": $0["inputSchema"] ?? ["type": "object"]] }
            }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    public func parse(_ data: Data) throws -> LLMReply {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw LLMError("Unreadable response") }
        if let err = o["error"] as? [String: Any] { throw LLMError(err["message"] as? String ?? "Error from the model provider") }
        switch format {
        case .openai:
            guard let msg = ((o["choices"] as? [[String: Any]])?.first)?["message"] as? [String: Any] else { throw LLMError("No reply in the response") }
            let calls = (msg["tool_calls"] as? [[String: Any]] ?? []).compactMap { c -> ToolCall? in
                guard let f = c["function"] as? [String: Any], let name = f["name"] as? String else { return nil }
                return ToolCall(id: c["id"] as? String ?? UUID().uuidString, name: name, arguments: f["arguments"] as? String ?? "{}")
            }
            let usage = o["usage"] as? [String: Any]
            return LLMReply(text: msg["content"] as? String ?? "", toolCalls: calls, tokens: (usage?["total_tokens"] as? Int) ?? 0)
        case .anthropic:
            let blocks = o["content"] as? [[String: Any]] ?? []
            let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n")
            let calls = blocks.filter { $0["type"] as? String == "tool_use" }.compactMap { b -> ToolCall? in
                guard let id = b["id"] as? String, let name = b["name"] as? String else { return nil }
                let args = (b["input"]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                return ToolCall(id: id, name: name, arguments: args)
            }
            let usage = o["usage"] as? [String: Any]
            return LLMReply(text: text, toolCalls: calls, tokens: ((usage?["input_tokens"] as? Int) ?? 0) + ((usage?["output_tokens"] as? Int) ?? 0))
        }
    }

    public func send(system: String, messages: [ChatMessage], tools: [[String: Any]]) throws -> LLMReply {
        let (status, data) = try transport(try request(system: system, messages: messages, tools: tools))
        guard (200..<300).contains(status) else {
            let detail = (try? parse(data)).map { _ in "" } ?? String(decoding: data.prefix(300), as: UTF8.self)
            throw LLMError("HTTP \(status)" + (detail.isEmpty ? "" : ": " + detail))
        }
        return try parse(data)
    }

    public static let urlSession: Transport = { req in
        let done = DispatchSemaphore(value: 0)
        var result: Result<(Int, Data), Error> = .failure(LLMError("No response"))
        URLSession(configuration: .ephemeral).dataTask(with: req) { data, response, error in
            if let error { result = .failure(error) }
            else { result = .success(((response as? HTTPURLResponse)?.statusCode ?? 0, data ?? Data())) }
            done.signal()
        }.resume()
        done.wait()
        return try result.get()
    }
}
