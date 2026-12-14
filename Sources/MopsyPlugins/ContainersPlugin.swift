import Foundation
import MopsyKit
import MopsyCore

/// Compose projects on any engine that speaks the Docker API (OrbStack, Docker Desktop, Colima).
/// Stopping is manual only; images and volumes are never touched.
public final class ContainersPlugin: ResourcePlugin {
    public static let id = "containers"
    public var manifest: PluginManifest { PluginManifest(
        id: Self.id, name: tr("容器", "Containers"),
        summary: tr("Docker 兼容引擎里的 compose 项目：内存、CPU、是否闲置", "Compose projects on Docker-compatible engines: memory, CPU, and whether they're idle"),
        kinds: [.containerGroup], audience: .developer,
        // Docker Desktop on Windows talks over a named pipe, which the engine client doesn't speak yet.
        capabilities: [.localNetwork, .readProcesses], platforms: [.macOS, .linux]) }

    /// Stopping keeps containers and volumes, so it is restartable; it is still never automatic.
    public static var stop: ActionDescriptor { ActionDescriptor(id: "stop", title: tr("停止", "Stop"), risk: .restartable, automatable: false) }

    private let lock = NSLock()
    private let monitor: DockerMonitor
    private var groups: [String: ContainerGroup] = [:]
    public private(set) var lastStatus: DockerStatus?

    /// `storeURL` nil: read-only, idle times are not recorded (the CLI).
    public init(storeURL: URL? = nil) { monitor = DockerMonitor(storeURL: storeURL) }

    public func capability(for action: String) -> Capability? { action == Self.stop.id ? .localNetwork : nil }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        guard ctx.settings.dockerEnabled else { return [] }
        lock.lock(); defer { lock.unlock() }
        guard let status = monitor.poll(procs: ctx.table, now: ctx.now) else { lastStatus = nil; groups = [:]; return [] }
        lastStatus = status
        groups = Dictionary(status.groups.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return status.groups.map { g in
            let idle = g.isIdle(after: ctx.settings.dockerIdleHours)
            var details = ["engine": status.engine, "containers": g.containers.map(\.name).joined(separator: ",")]
            if let w = g.workdir { details["cwd"] = w }
            if !g.ports.isEmpty { details["ports"] = g.ports.map(String.init).joined(separator: ",") }
            let suggestion = idle ? Suggestion(rule: "idle-containers", strength: .ask,
                                               reasons: g.idleFor.map { [tr("\(formatAge($0)) 没有来自本机的连接", "No connections from this Mac for \(formatAge($0))")] } ?? [],
                                               action: Self.stop.id) : nil
            return Resource(plugin: Self.id, localID: g.id, kind: .containerGroup, title: g.project,
                            subtitle: tr("\(g.containers.count) 个容器 · \(status.engine)", "\(plural(g.containers.count, "container", "containers")) · \(status.engine)"),
                            state: idle ? .idle : .running, cost: Cost(memory: g.memory, cpu: g.cpu),
                            actions: [Self.stop], suggestion: suggestion, details: details)
        }
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        lock.lock(); defer { lock.unlock() }
        guard action == Self.stop.id, let g = groups[r.localID] else { return ActionOutcome(.refused, tr("找不到这个项目，请重新扫描", "Can't find this project; scan again")) }
        let failures = monitor.stop(g)
        ctx.journal?.append(JournalEntry(stopped: g, failures: failures))
        if failures.isEmpty { return ActionOutcome(.done, tr("已停止 \(g.project)（\(g.containers.count) 个容器）", "Stopped \(g.project) (\(plural(g.containers.count, "container", "containers")))"), freedBytes: g.memory) }
        return ActionOutcome(.failed, failures.map { tr("\($0.key)：\($0.value)", "\($0.key): \($0.value)") }.joined(separator: tr("；", "; ")))
    }
}
