import Foundation
import MopsyKit
import MopsyCore

/// A plugin in any language: an executable named `*.plugin` in the plugins folder that answers newline-delimited
/// JSON-RPC 2.0 on stdin/stdout. Each call starts the executable, sends one request, reads one line, and stops it.
///
///   → {"jsonrpc":"2.0","id":1,"method":"describe"}
///   ← {"jsonrpc":"2.0","id":1,"result":{"id":"acme","name":"Acme","summary":"…","apiVersion":1}}
///   → {"jsonrpc":"2.0","id":1,"method":"collect"}
///   ← {"jsonrpc":"2.0","id":1,"result":{"resources":[{"id":"q1","title":"Queue worker","memory_bytes":123,
///        "subtitle":"…","pid":4242,"actions":["stop"]}]}}
///   → {"jsonrpc":"2.0","id":1,"method":"perform","params":{"id":"q1","action":"stop"}}
///
/// The plugin never signals anything itself through Mopsy: the only action it can offer is `stop`, which Mopsy
/// carries out on the reported pid after checking it belongs to the user and is the same process (start time) as when
/// it was listed. `perform` is sent first so the plugin can shut down gracefully; if the process is still there,
/// Mopsy ends it. A plugin that hangs is stopped after a few seconds and shows as failed.
public final class ExternalPlugin: ResourcePlugin {
    let executable: URL
    private var described: (id: String, name: String, summary: String, apiVersion: Int)?
    private let lock = NSLock()
    private var found: [String: ProcIdentity] = [:]

    public init(executable: URL) { self.executable = executable }

    private func describe() -> (id: String, name: String, summary: String, apiVersion: Int) {
        lock.lock(); defer { lock.unlock() }
        if let d = described { return d }
        let fallback = executable.deletingPathExtension().lastPathComponent
        var d = (id: fallback, name: fallback, summary: tr("外部插件", "External plugin"), apiVersion: pluginAPIVersion)
        if let r = call("describe") as? [String: Any] {
            d.id = (r["id"] as? String).map { $0.replacingOccurrences(of: ":", with: "-") } ?? d.id
            d.name = r["name"] as? String ?? d.name
            d.summary = r["summary"] as? String ?? d.summary
            d.apiVersion = (r["apiVersion"] as? Int) ?? d.apiVersion
        }
        described = d
        return d
    }

    public var manifest: PluginManifest {
        let d = describe()
        return PluginManifest(id: "ext." + d.id, name: d.name, summary: d.summary, version: "external", apiVersion: d.apiVersion,
                              kinds: [.service], audience: .developer, capabilities: [.readProcesses, .signalProcesses])
    }

    public func capability(for action: String) -> Capability? { action == "stop" ? .signalProcesses : nil }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        struct Failed: Error, CustomStringConvertible { let description: String }
        guard let r = call("collect") as? [String: Any], let items = r["resources"] as? [[String: Any]] else {
            throw Failed(description: tr("插件没有在时限内回应 collect", "The plugin didn’t answer collect in time"))
        }
        let me = getuid()
        var out: [Resource] = [], ids: [String: ProcIdentity] = [:]
        for item in items.prefix(200) {
            guard let local = item["id"] as? String, let title = item["title"] as? String else { continue }
            var actions: [ActionDescriptor] = []
            // A stop action only for a process of this user that exists right now; its identity is pinned here.
            if (item["actions"] as? [String])?.contains("stop") == true, let pid = (item["pid"] as? NSNumber).map({ pid_t($0.int32Value) }),
               let p = ctx.table.procs[pid], p.uid == me {
                ids[local] = p.identity
                actions = [ActionDescriptor(id: "stop", title: tr("停止", "Stop"), risk: .restartable, automatable: false)]
            }
            out.append(Resource(plugin: manifest.id, localID: local, kind: .service, title: String(title.prefix(120)),
                                subtitle: (item["subtitle"] as? String).map { String($0.prefix(200)) },
                                cost: Cost(memory: (item["memory_bytes"] as? NSNumber)?.uint64Value ?? 0), actions: actions))
        }
        lock.lock(); found = ids; lock.unlock()
        return out
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        lock.lock(); let id = found[r.localID]; lock.unlock()
        guard action == "stop", let id else { return ActionOutcome(.refused, tr("找不到这一项，请重新扫描", "Not found; scan again")) }
        // Let the plugin shut it down its own way first; then make sure.
        _ = call("perform", params: ["id": r.localID, "action": action], timeout: 15)
        let report = reap(id)
        if report.alreadyGone { return ActionOutcome(.done, tr("已停止 \(r.title)", "Stopped \(r.title)"), freedBytes: r.cost.memory) }
        if let why = report.refused { return ActionOutcome(.refused, why) }
        return report.survivors.isEmpty ? ActionOutcome(.done, tr("已停止 \(r.title)", "Stopped \(r.title)"), freedBytes: r.cost.memory)
                                        : ActionOutcome(.failed, tr("还有进程没结束", "Some processes are still running"))
    }

    /// One request, one line back. Nil on timeout, a crash or anything unreadable.
    func call(_ method: String, params: [String: Any] = [:], timeout: TimeInterval = 5) -> Any? {
        let p = Process()
        p.executableURL = executable
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let msg: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": method, "params": params]
        if let data = try? JSONSerialization.data(withJSONObject: msg) {
            input.fileHandleForWriting.write(data + Data("\n".utf8))
        }
        try? input.fileHandleForWriting.close()
        var line = Data()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            // Up to 1 MB, until the first newline.
            while line.count < 1 << 20 {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                line.append(chunk)
                if chunk.contains(0x0A) { break }
            }
            done.signal()
        }
        let timedOut = done.wait(timeout: .now() + timeout) == .timedOut
        if p.isRunning { p.terminate() }
        if timedOut { return nil }
        let first = line.split(separator: 0x0A).first.map { Data($0) } ?? line
        guard let o = try? JSONSerialization.jsonObject(with: first) as? [String: Any] else { return nil }
        return o["result"]
    }
}
