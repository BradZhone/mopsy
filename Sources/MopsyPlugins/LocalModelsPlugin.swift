import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import MopsyKit
import MopsyCore

/// Models loaded by local LLM runtimes. On a Mac they live in unified memory, so one idle 20B model can be the
/// biggest thing on the machine. Unloading keeps the server running and the model on disk: it is reversible.
///
/// APIs checked 2026-12-14: Ollama `GET /api/ps`, unload with `keep_alive: 0` (docs.ollama.com/faq);
/// LM Studio `GET /api/v1/models` (`loaded_instances`), `POST /api/v1/models/unload` (lmstudio.ai/docs/developer/rest).
/// Runtimes without an unload API (llama.cpp's single-model server, MLX, vLLM, Jan) are shown by process.
public final class LocalModelsPlugin: ResourcePlugin {
    public static let id = "local-models"
    public var manifest: PluginManifest { PluginManifest(
        id: Self.id, name: tr("本地模型", "Local models"),
        summary: tr("Ollama、LM Studio 等本地大模型占用的内存，可以一键卸载", "Memory used by local LLMs in Ollama, LM Studio and the like, unloadable in one click"),
        kinds: [.model], audience: .ai, capabilities: [.localNetwork, .readProcesses, .signalProcesses]) }

    public static var unload: ActionDescriptor { ActionDescriptor(id: "unload", title: tr("卸载模型", "Unload model"), risk: .reversible) }
    public static var stop: ActionDescriptor { ActionDescriptor(id: "stop", title: tr("结束服务", "Stop server"), risk: .restartable, automatable: false) }

    /// Local HTTP, injectable for tests. Returns nil when nothing answers.
    public typealias HTTP = (_ method: String, _ url: String, _ body: [String: Any]?) -> (status: Int, json: Any?)?
    private let http: HTTP

    public init(http: @escaping HTTP = LocalModelsPlugin.loopback) { self.http = http }

    public func capability(for action: String) -> Capability? {
        switch action {
        case Self.unload.id: return .localNetwork
        case Self.stop.id: return .signalProcesses
        default: return nil
        }
    }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        var out: [Resource] = []
        // Ollama
        if let r = http("GET", "http://127.0.0.1:11434/api/ps", nil), r.status == 200,
           let models = (r.json as? [String: Any])?["models"] as? [[String: Any]] {
            for m in models {
                guard let name = m["name"] as? String ?? m["model"] as? String else { continue }
                let size = (m["size"] as? NSNumber)?.uint64Value ?? 0
                var subtitle = "Ollama"
                if let exp = (m["expires_at"] as? String).flatMap(Self.parseDate) {
                    let left = exp.timeIntervalSince(ctx.now)
                    if left > 0 { subtitle += tr(" · \(formatAge(left)) 后自动卸载", " · unloads itself in \(formatAge(left))") }
                }
                out.append(Resource(plugin: Self.id, localID: "ollama/" + name, kind: .model, title: name, subtitle: subtitle,
                                    state: .idle, cost: Cost(memory: size), actions: [Self.unload],
                                    details: ["runtime": "ollama", "model": name]))
            }
        }
        // LM Studio
        if let r = http("GET", "http://127.0.0.1:1234/api/v1/models", nil) {
            if r.status == 200, let models = (r.json as? [String: Any])?["models"] as? [[String: Any]] {
                for m in models {
                    let size = (m["size_bytes"] as? NSNumber)?.uint64Value ?? 0
                    let display = m["display_name"] as? String ?? m["key"] as? String ?? "model"
                    for inst in m["loaded_instances"] as? [[String: Any]] ?? [] {
                        guard let id = inst["id"] as? String else { continue }
                        out.append(Resource(plugin: Self.id, localID: "lmstudio/" + id, kind: .model, title: display,
                                            subtitle: "LM Studio", state: .idle, cost: Cost(memory: size), actions: [Self.unload],
                                            details: ["runtime": "lmstudio", "instance": id]))
                    }
                }
            } else if r.status == 401 {
                out.append(Resource(plugin: Self.id, localID: "lmstudio/auth", kind: .model, title: "LM Studio",
                                    subtitle: tr("开启了 API 认证，看不到加载了哪些模型", "API authentication is on, so loaded models can't be seen"), state: .running,
                                    details: ["runtime": "lmstudio"]))
            }
        }
        // Runtimes without an unload API, found by their server process.
        let me = getuid()
        for p in ctx.table.procs.values where p.uid == me && !p.isZombie {
            guard let runtime = Self.serverRuntime(p) else { continue }
            let bytes = ctx.table.tree(p.pid).compactMap { ctx.table.procs[$0]?.footprint }.reduce(0, +)
            out.append(Resource(plugin: Self.id, localID: "process/" + p.identity.key, kind: .model, title: runtime,
                                subtitle: (projectLabel(p.cwd).map { $0 + " · " } ?? "") + tr("运行 \(formatAge(ctx.now.timeIntervalSince(p.startTime)))", "running \(formatAge(ctx.now.timeIntervalSince(p.startTime)))"),
                                cost: Cost(memory: bytes), actions: [Self.stop],
                                details: ["runtime": runtime, "command": p.commandLine]))
        }
        return out
    }

    /// llama.cpp, MLX, vLLM and Jan servers: they hold one model for as long as they run.
    static func serverRuntime(_ p: Proc) -> String? {
        let a0 = p.argv.first.map { ($0 as NSString).lastPathComponent } ?? p.name
        let cmd = p.commandLine
        if a0 == "llama-server" { return tr("llama.cpp 服务", "llama.cpp server") }
        if cmd.contains("mlx_lm.server") || cmd.contains("mlx_lm server") { return tr("MLX 服务", "MLX server") }
        if a0 == "vllm" && p.argv.dropFirst().first == "serve" { return tr("vLLM 服务", "vLLM server") }
        if a0 == "jan" || cmd.contains("cortex-server") { return tr("Jan 服务", "Jan server") }
        return nil
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        switch (action, r.details["runtime"]) {
        case (Self.unload.id, "ollama"?):
            guard let model = r.details["model"] else { break }
            guard let res = http("POST", "http://127.0.0.1:11434/api/generate", ["model": model, "keep_alive": 0]), res.status == 200 else {
                return ActionOutcome(.failed, tr("Ollama 没有响应", "Ollama isn't responding"))
            }
            return ActionOutcome(.done, tr("已卸载 \(model)", "Unloaded \(model)"), freedBytes: r.cost.memory)
        case (Self.unload.id, "lmstudio"?):
            guard let inst = r.details["instance"] else { break }
            guard let res = http("POST", "http://127.0.0.1:1234/api/v1/models/unload", ["instance_id": inst]) else {
                return ActionOutcome(.failed, tr("LM Studio 没有响应", "LM Studio isn't responding"))
            }
            if res.status == 401 { return ActionOutcome(.refused, tr("LM Studio 开启了 API 认证，请在 LM Studio 里卸载", "LM Studio has API authentication on; unload it in LM Studio")) }
            return res.status == 200 ? ActionOutcome(.done, tr("已卸载 \(r.title)", "Unloaded \(r.title)"), freedBytes: r.cost.memory)
                                     : ActionOutcome(.failed, tr("LM Studio 返回 \(res.status)", "LM Studio returned \(res.status)"))
        case (Self.stop.id, _):
            guard let key = r.localID.split(separator: "/").last.map(String.init), let id = ProcIdentity(key: key) else { break }
            let report = reap(id)
            if report.alreadyGone { return ActionOutcome(.gone, tr("\(r.title) 已经结束了", "\(r.title) has already ended")) }
            if let why = report.refused { return ActionOutcome(.refused, why) }
            return report.survivors.isEmpty ? ActionOutcome(.done, tr("已结束 \(r.title)", "Ended \(r.title)"), freedBytes: r.cost.memory)
                                            : ActionOutcome(.failed, tr("还有 \(report.survivors.count) 个进程没结束", "\(plural(report.survivors.count, "process", "processes")) still running"))
        default: break
        }
        return ActionOutcome(.refused, tr("不支持对「\(r.title)」执行「\(action)」", "“\(action)” isn't supported for “\(r.title)”"))
    }

    private static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    /// A short blocking request to a loopback port. Local runtimes answer in milliseconds; anything slower is treated
    /// as not running, so a hung server never stalls a scan.
    public static func loopback(_ method: String, _ url: String, _ body: [String: Any]?) -> (status: Int, json: Any?)? {
        guard let u = URL(string: url), u.host == "127.0.0.1" || u.host == "localhost" else { return nil }
        let timeout: TimeInterval = method == "GET" ? 0.8 : 10
        var req = URLRequest(url: u, timeoutInterval: timeout)
        req.httpMethod = method
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let done = DispatchSemaphore(value: 0)
        var result: (Int, Any?)?
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        #if os(macOS)
        config.connectionProxyDictionary = [:]  // never route loopback through a proxy
        #endif
        let session = URLSession(configuration: config)
        let task = session.dataTask(with: req) { data, response, _ in
            if let http = response as? HTTPURLResponse {
                result = (http.statusCode, data.flatMap { try? JSONSerialization.jsonObject(with: $0) })
            }
            done.signal()
        }
        task.resume()
        // On Windows a connection to a closed port can outlast the request timeout; never wait much longer than it.
        if done.wait(timeout: .now() + timeout + 0.5) == .timedOut {
            task.cancel()
            _ = done.wait(timeout: .now() + 1)
        }
        session.finishTasksAndInvalidate()
        return result.map { (status: $0.0, json: $0.1) }
    }
}
