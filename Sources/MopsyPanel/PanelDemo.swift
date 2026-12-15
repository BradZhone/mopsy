import Foundation
import MopsyCore
import MopsyKit

/// `mopsy panel --demo`: the panel on a made-up machine, for screenshots. Nothing comes from this computer, and
/// actions only pretend.
public enum PanelDemo {
    private static let gb: UInt64 = 1 << 30, mb: UInt64 = 1 << 20

    final class Plugin: ResourcePlugin {
        let manifest: PluginManifest
        let resources: [Resource]
        init(_ id: String, _ name: String, _ resources: [Resource]) {
            manifest = PluginManifest(id: id, name: name, summary: "demo", kinds: [], audience: .everyone,
                                      capabilities: [.readProcesses], platforms: Set(MopsyKit.Platform.allCases))
            self.resources = resources
        }
        func capability(for action: String) -> Capability? { .readProcesses }
        func collect(_ ctx: CollectContext) throws -> [Resource] { resources }
        func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
            ActionOutcome(.done, tr("演示模式：没有真的执行「\(r.title)」", "Demo mode: nothing was done to “\(r.title)”"), freedBytes: r.cost.memory)
        }
    }

    static func r(_ plugin: String, _ id: String, _ kind: ResourceKind, _ title: String, _ subtitle: String, memory: UInt64 = 0,
                  cpu: Double? = nil, disk: UInt64? = nil, state: ResourceState = .running, actions: [ActionDescriptor] = [],
                  reasons: [String] = [], owner: Owner = .user) -> Resource {
        Resource(plugin: plugin, localID: id, kind: kind, title: title, subtitle: subtitle, owner: owner, state: state,
                 cost: Cost(memory: memory, cpu: cpu, disk: disk), actions: actions,
                 suggestion: reasons.isEmpty ? nil : Suggestion(rule: "demo", strength: .ask, reasons: reasons))
    }

    public static func registry() -> PluginRegistry {
        let end = ActionDescriptor(id: "end", title: tr("结束", "End"), risk: .restartable)
        let pause = ActionDescriptor(id: "pause", title: tr("暂停", "Pause"), risk: .reversible)
        let stop = ActionDescriptor(id: "stop", title: tr("停止", "Stop"), risk: .restartable, automatable: false)
        let unload = ActionDescriptor(id: "unload", title: tr("卸载", "Unload"), risk: .reversible)
        let clean = ActionDescriptor(id: "clean", title: tr("清理", "Clean"), risk: .restartable)
        let orphan = tr("父进程已退出", "Parent exited")
        return PluginRegistry([
            Plugin("leftovers", tr("残留进程", "Leftovers"), [
                r("leftovers", "41210", .processTree, "next dev -p 3000", "~/code/storefront · " + tr("6 个进程", "\(plural(6, "process", "processes"))"), memory: 1400 * mb, cpu: 0,
                  actions: [end], reasons: [orphan, tr("监听 :3000 但没有外部连接", "Listening on :3000 with no outside connections"), tr("日志 2 天没有更新", "Log not updated for 2 days")]),
                r("leftovers", "52877", .processTree, "playwright-mcp --headless", "~/code/agent-sandbox · " + tr("4 个进程", "\(plural(4, "process", "processes"))"), memory: 640 * mb, cpu: 0,
                  actions: [end], reasons: [orphan, tr("启动它的 Claude Code 会话已经结束", "The Claude Code session that started it has ended")]),
                r("leftovers", "60112", .processTree, "vitest --watch", "~/code/billing-api", memory: 610 * mb, cpu: 0.1,
                  actions: [end], reasons: [orphan, tr("测试跑完 5 小时没有退出", "Tests finished 5 hours ago but it never exited")]),
            ]),
            Plugin("jobs", tr("正在跑的任务", "Running tasks"), [
                r("jobs", "70410", .job, "webpack --mode production", "~/code/storefront · " + tr("运行 14 分钟", "running 14 min"), memory: 4 * gb + 300 * mb, cpu: 182, actions: [pause]),
                r("jobs", "70988", .job, "pytest -n 8", "~/code/billing-api · " + tr("运行 6 分钟", "running 6 min"), memory: 1600 * mb, cpu: 96, actions: [pause]),
            ]),
            Plugin("ai-agents", tr("AI agent 会话", "AI agent sessions"), [
                r("ai-agents", "claude", .agentSession, "Claude Code", tr("storefront · 14 个进程 · 4 个 MCP 服务", "storefront · 14 processes · 4 MCP servers"), memory: 1150 * mb, actions: [end]),
                r("ai-agents", "codex", .agentSession, "Codex", tr("billing-api · 5 个进程", "billing-api · 5 processes"), memory: 420 * mb, actions: [end]),
            ]),
            Plugin("local-models", tr("本地模型", "Local models"), [
                r("local-models", "qwen3", .model, "qwen3:8b", tr("Ollama · 4 分钟后自动卸载", "Ollama · unloads in 4 min"), memory: 5300 * mb, state: .idle, actions: [unload]),
            ]),
            Plugin("containers", tr("容器", "Containers"), [
                r("containers", "storefront", .containerGroup, "storefront", tr("5 个容器 · 6 小时没有连接", "5 containers · no connections for 6 h"), memory: 950 * mb, cpu: 0.3, actions: [stop]),
            ]),
            Plugin("disk", tr("开发缓存", "Developer caches"), [
                r("disk", "npm", .diskItem, tr("npm 缓存", "npm cache"), "~/.npm/_cacache", disk: 3 * gb + 200 * mb, actions: [clean]),
                r("disk", "pip", .diskItem, tr("pip 缓存", "pip cache"), "~/.cache/pip", disk: 1 * gb + 100 * mb, actions: [clean]),
            ]),
        ])
    }

    public static func machine(stats: SystemStats = Demo.stats, paging: Double = Demo.paging) -> Panel.Machine {
        // The demo plugins never read the context's process snapshot, so collecting takes no real scan.
        Panel.Machine(stats: { stats }, paging: { paging }, uptime: { 3 * 86400 },
                      collect: { registry, s, only in registry.collect(CollectContext(settings: s), only: only) })
    }

    /// Made-up servers for `mopsy panel --demo`: a GPU box running out of memory, a quiet CI runner, and one that
    /// can't be reached.
    public static func hub() -> RemoteHub {
        let store = RemoteHostStore(url: nil)
        for (name, target) in [("gpu-box", "me@gpu-box"), ("ci-runner", "ci@10.0.0.12"), ("staging", "deploy@staging")] {
            store.save(RemoteHost(name: name, target: target))
        }
        let gpu = Demo.gpuServer, ci = Demo.ciServer
        let panels: [String: Panel] = [
            "gpu-box": Panel(registry: registry(), settings: { Settings() }, journal: nil, pending: pending(), tasks: tasks(),
                             machine: machine(stats: gpu, paging: 90 * Double(mb)), version: "1.4.0"),
            "ci-runner": Panel(registry: PluginRegistry([]), settings: { Settings() }, journal: nil, pending: PendingActionStore(url: nil),
                               tasks: AgentTaskStore(url: nil), machine: machine(stats: ci, paging: 0), version: "1.4.0"),
        ]
        for p in panels.values { p.port = 1; p.waitForCollection() }
        return RemoteHub(store: store, refreshEvery: 5) { host in
            guard let p = panels[host.name] else { throw RemoteSession.Failure.ssh("ssh: connect to host staging port 22: Operation timed out") }
            return DemoConnection(p, platform: "linux")
        }
    }

    final class DemoConnection: HostConnection {
        let panel: Panel
        let platform: String
        init(_ panel: Panel, platform: String) { self.panel = panel; self.platform = platform }
        func call(_ path: String, body: [String: Any]?, timeout: TimeInterval) throws -> (Int, [String: Any]) {
            let data = body.flatMap { try? JSONSerialization.data(withJSONObject: $0) } ?? Data()
            var headers = ["host": "127.0.0.1:1", "x-mopsy-token": panel.token]
            if body != nil { headers["content-type"] = "application/json" }
            let r = panel.handle(HTTPRequest(method: body == nil ? "GET" : "POST", path: path, headers: headers, body: data))
            var o = (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:]
            if path == "/api/state" { o["platform"] = platform }
            return (r.status, o)
        }
    }

    public static func pending() -> PendingActionStore {
        let p = PendingActionStore(url: nil)
        _ = p.add(PendingAction(resourceID: "leftovers:41210", action: "end", actionTitle: tr("结束", "End"), resourceTitle: "next dev -p 3000",
                                risk: .restartable, agent: "Claude Code", reason: tr("要跑一次 6G 的构建，先腾内存", "about to run a 6 GB build; freeing memory first")))
        return p
    }

    public static func tasks() -> AgentTaskStore {
        let t = AgentTaskStore(url: nil)
        _ = t.register(AgentTask(name: tr("索引 storefront 代码库", "index the storefront repo"), agent: "Codex", expectedBytes: 3 * gb, priority: .low))
        return t
    }
}
