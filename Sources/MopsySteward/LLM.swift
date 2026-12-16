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
    /// Sends a request and hands each chunk of the body over as it arrives; returns the HTTP status.
    public typealias StreamTransport = (URLRequest, @escaping (Data) -> Void) throws -> Int
    let transport: Transport
    let streamTransport: StreamTransport?

    public init(format: LLMFormat, baseURL: String, model: String, apiKey: String, transport: @escaping Transport = LLMClient.urlSession,
                streamTransport: StreamTransport? = nil) {
        self.format = format; self.baseURL = baseURL; self.model = model; self.apiKey = apiKey; self.transport = transport
        self.streamTransport = streamTransport
    }

    /// The live client: streams when it can.
    public static func live(format: LLMFormat, baseURL: String, model: String, apiKey: String) -> LLMClient {
        LLMClient(format: format, baseURL: baseURL, model: model, apiKey: apiKey, transport: urlSession, streamTransport: urlSessionStream)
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
    public func request(system: String, messages: [ChatMessage], tools: [[String: Any]], maxTokens: Int = 2000, stream: Bool = false) throws -> URLRequest {
        guard let url = endpoint else { throw LLMError("Invalid base URL") }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": model, "max_tokens": maxTokens]
        if stream {
            body["stream"] = true
            // Usage arrives in the last event only when asked for, and the daily budget needs it.
            if format == .openai { body["stream_options"] = ["include_usage": true] }
        }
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

    /// `onText` hears the reply's text so far as it streams in. Endpoints that refuse streaming get the plain request.
    public func send(system: String, messages: [ChatMessage], tools: [[String: Any]], onText: ((String) -> Void)? = nil) throws -> LLMReply {
        if let onText, let streamTransport {
            var parser = StreamParser(format: format)
            var raw = Data()
            let status = try streamTransport(try request(system: system, messages: messages, tools: tools, stream: true)) { chunk in
                raw.append(chunk)
                if parser.feed(chunk) { onText(parser.text) }
            }
            if (200..<300).contains(status) {
                if let e = parser.error { throw LLMError(e) }
                // A gateway that ignores "stream" answers with the usual JSON.
                return parser.sawEvents ? parser.reply : try parse(raw)
            }
            // 400 and friends: maybe the gateway doesn't stream (or doesn't know stream_options); ask once more plainly.
            if !(400..<500).contains(status) || status == 401 || status == 403 {
                let detail = (try? parse(raw)).map { _ in "" } ?? String(decoding: raw.prefix(300), as: UTF8.self)
                throw LLMError("HTTP \(status)" + (detail.isEmpty ? "" : ": " + detail))
            }
        }
        let (status, data) = try transport(try request(system: system, messages: messages, tools: tools))
        guard (200..<300).contains(status) else {
            let detail = (try? parse(data)).map { _ in "" } ?? String(decoding: data.prefix(300), as: UTF8.self)
            throw LLMError("HTTP \(status)" + (detail.isEmpty ? "" : ": " + detail))
        }
        return try parse(data)
    }

    public static let urlSessionStream: StreamTransport = { req, onData in
        final class Receiver: NSObject, URLSessionDataDelegate {
            let onData: (Data) -> Void
            var status = 0
            var failure: Error?
            let done = DispatchSemaphore(value: 0)
            init(_ onData: @escaping (Data) -> Void) { self.onData = onData }
            func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
                status = (response as? HTTPURLResponse)?.statusCode ?? 0
                completionHandler(.allow)
            }
            func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { onData(data) }
            func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
                failure = error
                done.signal()
            }
        }
        let r = Receiver(onData)
        let session = URLSession(configuration: .ephemeral, delegate: r, delegateQueue: nil)
        session.dataTask(with: req).resume()
        r.done.wait()
        session.finishTasksAndInvalidate()
        if let failure = r.failure { throw failure }
        return r.status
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

/// Server-sent events from either format, turned into the same reply a plain request gives: text, tool calls, tokens.
struct StreamParser {
    let format: LLMFormat
    private var buffer = Data()
    private(set) var text = ""
    private(set) var sawEvents = false
    private(set) var error: String?
    private var tokens = 0
    /// Tool calls being assembled: OpenAI by index, Anthropic by content block index.
    private var calls: [Int: (id: String, name: String, args: String)] = [:]

    init(format: LLMFormat) { self.format = format }

    var reply: LLMReply {
        let ordered = calls.keys.sorted().compactMap { calls[$0] }.filter { !$0.name.isEmpty }
        return LLMReply(text: text, toolCalls: ordered.map { ToolCall(id: $0.id.isEmpty ? UUID().uuidString : $0.id, name: $0.name, arguments: $0.args.isEmpty ? "{}" : $0.args) },
                        tokens: tokens)
    }

    /// Takes the next chunk; true when the text grew.
    mutating func feed(_ chunk: Data) -> Bool {
        buffer.append(chunk)
        let before = text.count
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            buffer.removeSubrange(buffer.startIndex...nl)
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { sawEvents = true; continue }
            guard let o = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else { continue }
            sawEvents = true
            handle(o)
        }
        return text.count != before
    }

    private mutating func handle(_ o: [String: Any]) {
        if let e = o["error"] as? [String: Any] { error = e["message"] as? String ?? "Error from the model provider"; return }
        switch format {
        case .openai:
            if let u = o["usage"] as? [String: Any], let t = u["total_tokens"] as? Int { tokens = t }
            guard let delta = ((o["choices"] as? [[String: Any]])?.first)?["delta"] as? [String: Any] else { return }
            if let t = delta["content"] as? String { text += t }
            for c in delta["tool_calls"] as? [[String: Any]] ?? [] {
                let i = c["index"] as? Int ?? 0
                var call = calls[i] ?? ("", "", "")
                if let id = c["id"] as? String { call.id = id }
                if let f = c["function"] as? [String: Any] {
                    if let n = f["name"] as? String { call.name += n }
                    if let a = f["arguments"] as? String { call.args += a }
                }
                calls[i] = call
            }
        case .anthropic:
            switch o["type"] as? String {
            case "message_start":
                tokens += ((o["message"] as? [String: Any])?["usage"] as? [String: Any])?["input_tokens"] as? Int ?? 0
            case "content_block_start":
                if let b = o["content_block"] as? [String: Any], b["type"] as? String == "tool_use" {
                    calls[o["index"] as? Int ?? calls.count] = (b["id"] as? String ?? "", b["name"] as? String ?? "", "")
                }
            case "content_block_delta":
                guard let d = o["delta"] as? [String: Any] else { return }
                if let t = d["text"] as? String { text += t }
                if let j = d["partial_json"] as? String, let i = o["index"] as? Int, var call = calls[i] { call.args += j; calls[i] = call }
            case "message_delta":
                tokens += (o["usage"] as? [String: Any])?["output_tokens"] as? Int ?? 0
            default: break
            }
        }
    }
}
