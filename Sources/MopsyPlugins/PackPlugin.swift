import Foundation
import MopsyKit
import MopsyCore

/// A plugin written as data: a JSON file in `~/Library/Application Support/Mopsy/plugins/`. It finds processes by
/// command line (and optionally a listening port) and offers the actions the pack declares, nothing else:
///
///     {
///       "id": "acme.workers", "name": "Acme workers", "summary": "Background workers from the Acme monorepo",
///       "apiVersion": 1,
///       "processes": [
///         { "title": "Acme queue worker", "match": "node .*acme/worker\\.js", "stop": true }
///       ]
///     }
///
/// `stop` ends the matched process tree through the kernel (identity-checked, frozen first, journaled) and is always
/// manual. A pack cannot run commands, read files or reach the network.
public final class PackPlugin: ResourcePlugin {
    public struct Pack: Codable, Equatable {
        public struct ProcessRule: Codable, Equatable {
            public let title: String
            /// A regular expression matched against the full command line (case-insensitive).
            public let match: String
            /// Optional: also require that the process tree listens on this TCP port.
            public let port: Int?
            /// Offer a Stop action.
            public let stop: Bool?
        }
        public let id: String
        public let name: String
        public let summary: String?
        public let apiVersion: Int
        public let processes: [ProcessRule]
    }

    public let pack: Pack
    private let rules: [(Pack.ProcessRule, Pattern)]
    private let lock = NSLock()
    private var found: [String: ProcIdentity] = [:]

    public init(pack: Pack) {
        self.pack = pack
        rules = pack.processes.compactMap { r in Pattern(r.match).map { (r, $0) } }
    }

    public var manifest: PluginManifest {
        PluginManifest(id: "pack." + pack.id, name: pack.name, summary: pack.summary ?? tr("JSON 插件包", "JSON plugin pack"),
                       version: "pack", apiVersion: pack.apiVersion, kinds: [.processTree], audience: .developer,
                       capabilities: [.readProcesses, .signalProcesses])
    }

    public static var stop: ActionDescriptor { ActionDescriptor(id: "stop", title: tr("停止", "Stop"), risk: .restartable, automatable: false) }

    public func capability(for action: String) -> Capability? { action == Self.stop.id ? .signalProcesses : nil }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        let table = ctx.table, me = getuid()
        var out: [Resource] = [], ids: [String: ProcIdentity] = [:], covered = Set<pid_t>()
        // Outermost matching process only: a match's children are part of its tree.
        for p in table.procs.values.sorted(by: { $0.pid < $1.pid }) where p.uid == me && !p.isZombie && !covered.contains(p.pid) {
            guard let (rule, _) = rules.first(where: { $0.1.matches(p.commandLine) }) else { continue }
            if let parent = table.procs[p.ppid], rules.contains(where: { $0.1.matches(parent.commandLine) }) { continue }
            let tree = table.tree(p.pid)
            if let port = rule.port {
                let sockets = ctx.inputs.sockets.byPid
                guard tree.contains(where: { sockets[$0]?.listening.contains { $0.port == port } ?? false }) else { continue }
            }
            covered.formUnion(tree)
            let local = p.identity.key
            ids[local] = p.identity
            out.append(Resource(plugin: manifest.id, localID: local, kind: .processTree, title: rule.title,
                                subtitle: (projectLabel(p.cwd).map { $0 + " · " } ?? "") + tr("运行 \(formatAge(ctx.now.timeIntervalSince(p.startTime)))", "running \(formatAge(ctx.now.timeIntervalSince(p.startTime)))"),
                                cost: Cost(memory: tree.compactMap { table.procs[$0]?.footprint }.reduce(0, +)),
                                actions: rule.stop == true ? [Self.stop] : [],
                                details: ["command": p.commandLine, "cwd": p.cwd, "pack": pack.id]))
        }
        lock.lock(); found = ids; lock.unlock()
        return out
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        lock.lock(); let id = found[r.localID]; lock.unlock()
        guard action == Self.stop.id, let id else { return ActionOutcome(.refused, tr("找不到这一项，请重新扫描", "Not found; scan again")) }
        let report = reap(id)
        if report.alreadyGone { return ActionOutcome(.gone, tr("\(r.title) 已经结束了", "\(r.title) has already exited")) }
        if let why = report.refused { return ActionOutcome(.refused, why) }
        return report.survivors.isEmpty ? ActionOutcome(.done, tr("已停止 \(r.title)", "Stopped \(r.title)"), freedBytes: r.cost.memory)
                                        : ActionOutcome(.failed, tr("还有 \(report.survivors.count) 个进程没结束", "\(plural(report.survivors.count, "process", "processes")) still running"))
    }

    // MARK: Loading

    public static var directory: URL { Paths.supportDir.appendingPathComponent("plugins") }

    /// Every pack in the folder; one that doesn't parse is reported, not fatal.
    public static func load(from dir: URL = directory) -> (plugins: [ResourcePlugin], errors: [String: String]) {
        var plugins: [ResourcePlugin] = [], errors: [String: String] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            switch f.pathExtension {
            case "json":
                do {
                    let pack = try JSONDecoder().decode(Pack.self, from: Data(contentsOf: f))
                    let bad = pack.processes.filter { Pattern($0.match) == nil }.map(\.match)
                    if !bad.isEmpty { errors[f.lastPathComponent] = tr("正则写错了：", "Invalid pattern: ") + bad.joined(separator: ", ") }
                    plugins.append(PackPlugin(pack: pack))
                } catch {
                    errors[f.lastPathComponent] = String(describing: error)
                }
            case "plugin":
                // An executable speaking the external plugin protocol, made executable by the user on purpose.
                if FileManager.default.isExecutableFile(atPath: f.path) { plugins.append(ExternalPlugin(executable: f)) }
                else { errors[f.lastPathComponent] = tr("不是可执行文件（chmod +x 后才会加载）", "Not executable (chmod +x it to load it)") }
            default: continue
            }
        }
        return (plugins, errors)
    }
}
